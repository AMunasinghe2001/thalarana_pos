import 'package:blue_thermal_printer/blue_thermal_printer.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../data/printer_service.dart';

Future<void> showPrinterSetupDialog(
  BuildContext context,
  PrinterService service,
) async {
  await showDialog<void>(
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
  bool _loading = true, _connecting = false;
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
      final devices = await widget.service.pairedDevices();
      if (mounted) setState(() => _devices = devices);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Bluetooth is unavailable. Use an Android device, enable Bluetooth and allow printer permissions.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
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
    data: AppTheme.pos,
    child: AlertDialog(
      title: const Text('Paired Bluetooth printers'),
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
                      if (_devices.isEmpty && _error == null)
                        const Text(
                          'Pair your Xprinter in Android Bluetooth settings, then refresh this list.',
                        ),
                      if (_connecting) const LinearProgressIndicator(),
                      ..._devices.map(
                        (device) => ListTile(
                          leading: const Icon(Icons.print_outlined),
                          title: Text(device.name ?? 'Printer'),
                          subtitle: Text(device.address ?? ''),
                          enabled: !_connecting,
                          onTap: () => _connect(device),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
      actions: [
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
