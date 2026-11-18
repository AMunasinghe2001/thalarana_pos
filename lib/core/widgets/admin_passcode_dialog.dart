import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../security/admin_pin_verifier.dart';
import '../theme/app_theme.dart';

Future<bool> showAdminPasscodeDialog(
  BuildContext context, {
  AdminPinVerifier? verifier,
}) async {
  return await showDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (_) =>
            AdminPasscodeDialog(verifier: verifier ?? adminPinVerifier),
      ) ??
      false;
}

/// Prompts on every entry; no persistent unlocked/admin session is created.
Future<bool> openAdminProtectedPage(
  BuildContext context, {
  required WidgetBuilder builder,
  AdminPinVerifier? verifier,
}) async {
  final allowed = await showAdminPasscodeDialog(context, verifier: verifier);
  if (!context.mounted || !allowed) return false;
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));
  return true;
}

class AdminPasscodeDialog extends StatefulWidget {
  const AdminPasscodeDialog({super.key, required this.verifier});
  final AdminPinVerifier verifier;
  @override
  State<AdminPasscodeDialog> createState() => _AdminPasscodeDialogState();
}

class _AdminPasscodeDialogState extends State<AdminPasscodeDialog> {
  final _pin = TextEditingController();
  final _focus = FocusNode();
  Timer? _ticker;
  String? _error;
  @override
  void initState() {
    super.initState();
    if (widget.verifier.remainingSeconds > 0) _startTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _pin.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {});
      if (widget.verifier.remainingSeconds == 0) {
        timer.cancel();
        _focus.requestFocus();
      }
    });
  }

  void _submit() {
    if (widget.verifier.remainingSeconds > 0) return;
    if (_pin.text.length != 4) {
      setState(() => _error = 'Enter your 4-digit passcode');
      return;
    }
    final result = widget.verifier.verify(_pin.text);
    if (result == AdminPinResult.accepted) {
      Navigator.pop(context, true);
      return;
    }
    _pin.clear();
    setState(
      () => _error = result == AdminPinResult.invalidConfiguration
          ? 'Admin PIN configuration is invalid. Contact the administrator.'
          : result == AdminPinResult.incorrect
          ? 'Incorrect Passcode'
          : null,
    );
    if (result == AdminPinResult.locked) {
      _startTicker();
    } else {
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final remaining = widget.verifier.remainingSeconds;
    return Theme(
      data: AppTheme.pos,
      child: AlertDialog(
        scrollable: true,
        title: const Row(
          children: [
            Icon(Icons.admin_panel_settings_outlined, color: Color(0xFFE87736)),
            SizedBox(width: 12),
            Expanded(child: Text('Admin access')),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Enter the admin passcode to open this page.',
                  style: TextStyle(color: Color(0xFFFFF3E4), height: 1.5),
                ),
                const SizedBox(height: 22),
                TextField(
                  controller: _pin,
                  focusNode: _focus,
                  autofocus: true,
                  enabled: remaining == 0,
                  obscureText: true,
                  obscuringCharacter: '●',
                  enableSuggestions: false,
                  autocorrect: false,
                  enableIMEPersonalizedLearning: false,
                  enableInteractiveSelection: false,
                  contextMenuBuilder: null,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 28, letterSpacing: 14),
                  decoration: InputDecoration(
                    labelText: '4-digit admin PIN',
                    prefixIcon: const Icon(Icons.lock_outline),
                    errorMaxLines: 3,
                    errorText: remaining > 0
                        ? 'Too many attempts. Try again in $remaining seconds.'
                        : _error,
                  ),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Inventory and admin accounts require a passcode.',
                  style: TextStyle(fontSize: 11, color: Color(0xFF99A69B)),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: remaining > 0 ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE87736),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.lock_open_rounded, size: 18),
            label: const Text('Unlock'),
          ),
        ],
      ),
    );
  }
}
