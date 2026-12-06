import 'dart:io';
import 'package:blue_thermal_printer/blue_thermal_printer.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_dialog.dart';
import 'package:serial_port_win32/serial_port_win32.dart' as windows_serial;
import '../data/printer_service.dart';

Future<void> showPrinterSetupDialog(
  BuildContext context,
  PrinterService service,
) async {
  await showPosDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _PrinterSetupDialog(service),
  );
}

class _PrinterSetupDialog extends StatefulWidget {
  const _PrinterSetupDialog(this.service);
  final PrinterService service;
  @override
  State<_PrinterSetupDialog> createState() => _PrinterSetupDialogState();
}

class _PrinterSetupDialogState extends State<_PrinterSetupDialog> {
  List<BluetoothDevice> _devices = [];
  List<windows_serial.PortInfo> _windowsPorts = [];
  bool _loading = true, _connecting = false;
  bool _testing = false;
  String? _connectedWindowsPort;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (Platform.isWindows) {
        final ports = widget.service.windowsBluetoothPorts();
        if (mounted) {
          setState(() {
            _windowsPorts = ports;
            _connectedWindowsPort = widget.service.connectedWindowsPortName;
          });
        }
      } else {
        final devices = await widget.service.pairedDevices();
        if (mounted) setState(() => _devices = devices);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = Platform.isWindows
              ? 'Could not read Bluetooth serial ports: $error'
              : 'Bluetooth is unavailable. Enable Bluetooth and allow printer permissions.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _connectWindows(windows_serial.PortInfo port) async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      await widget.service.connectWindowsPort(port.portName);
      if (mounted) setState(() => _connectedWindowsPort = port.portName);
    } catch (error) {
      if (mounted) {
        final details = error.toString();
        final accessDenied =
            details.contains('code is 5') || details.contains('error code 5');
        setState(
          () => _error = accessDenied
              ? 'Windows denied access to ${port.portName}. Close any other app using this printer (including another POS window), then tap Refresh and reconnect.'
              : 'Could not open ${port.portName}: $details',
        );
      }
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _test() async {
    if (_testing) return;
    setState(() {
      _testing = true;
      _error = null;
    });
    try {
      await widget.service.printTestPage();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Test bytes sent. Check the paper output.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Test print failed: $error');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _connect(BluetoothDevice device) async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      await widget.service.connect(device);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not connect. Check the printer and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: AlertDialog(
      title: PosDialogHeader(
        icon: Icons.print_outlined,
        title: Platform.isWindows
            ? 'Bluetooth receipt printer'
            : 'Paired Bluetooth printers',
        subtitle: 'Connect and test your receipt printer',
        accent: const Color(0xFF6477D2),
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: 420,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: _loading
              ? const SizedBox(
                  height: 80,
                  child: Center(child: CircularProgressIndicator()),
                )
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_error != null)
                        Text(
                          _error!,
                          style: const TextStyle(color: Colors.orangeAccent),
                        ),
                      if (Platform.isWindows &&
                          _windowsPorts.isEmpty &&
                          _error == null)
                        const Text(
                          'Pair the printer in Windows Bluetooth settings and make sure its outgoing serial (COM) port is available, then refresh.',
                        ),
                      if (!Platform.isWindows &&
                          _devices.isEmpty &&
                          _error == null)
                        const Text(
                          'Pair your printer in Android Bluetooth settings, then refresh this list.',
                        ),
                      if (_connecting) const LinearProgressIndicator(),
                      if (Platform.isWindows)
                        ..._windowsPorts.map(
                          (port) => PosDialogTile(
                            child: ListTile(
                              leading: Icon(
                                _connectedWindowsPort == port.portName
                                    ? Icons.check_circle_outline
                                    : Icons.print_outlined,
                                color: _connectedWindowsPort == port.portName
                                    ? PosPalette.of(context).accent
                                    : null,
                              ),
                              title: Text(
                                '${port.portName} · Bluetooth serial',
                              ),
                              subtitle: Text(
                                _connectedWindowsPort == port.portName
                                    ? 'Connected · ${port.friendlyName}'
                                    : port.friendlyName,
                              ),
                              enabled: !_connecting,
                              onTap: () => _connectWindows(port),
                            ),
                          ),
                        ),
                      ..._devices.map(
                        (device) => PosDialogTile(
                          child: ListTile(
                            leading: const Icon(Icons.print_outlined),
                            title: Text(device.name ?? 'Printer'),
                            subtitle: Text(device.address ?? ''),
                            enabled: !_connecting,
                            onTap: () => _connect(device),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
      actions: [
        if (Platform.isWindows)
          TextButton(
            onPressed: _connecting || _testing || _connectedWindowsPort == null
                ? null
                : _test,
            child: const Text('Test print'),
          ),
        TextButton(
          onPressed: _connecting ? null : _load,
          child: const Text('Refresh'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
