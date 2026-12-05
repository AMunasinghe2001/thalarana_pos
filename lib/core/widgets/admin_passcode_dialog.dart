import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../security/admin_pin_verifier.dart';
import '../theme/app_theme.dart';
import 'pos_dialog.dart';

Future<bool> showAdminPasscodeDialog(
  BuildContext context, {
  AdminPinVerifier? verifier,
}) async {
  return await showPosDialog<bool>(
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
  final _confirmPin = TextEditingController();
  final _focus = FocusNode();
  Timer? _ticker;
  String? _error;
  bool _showPin = false;
  bool _setupMode = false;
  bool _submitting = false;
  @override
  void initState() {
    super.initState();
    if (widget.verifier.remainingSeconds > 0) _startTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _pin.dispose();
    _confirmPin.dispose();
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

  Future<void> _showPinHelp() async {
    await showPosDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Need an Admin PIN?'),
        content: const Text(
          'Ask the restaurant administrator to set up the Admin PIN and '
          'share the 4-digit code with you. New installations do not have a '
          'default PIN such as 1234.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    if (_submitting || widget.verifier.remainingSeconds > 0) return;
    if (_setupMode) {
      await _saveInitialPin();
      return;
    }
    if (_pin.text.length != 4) {
      setState(() => _error = 'Enter your 4-digit passcode');
      return;
    }
    setState(() => _submitting = true);
    final result = await widget.verifier.verify(_pin.text);
    if (!mounted) return;
    setState(() => _submitting = false);
    if (result == AdminPinResult.accepted) {
      Navigator.pop(context, true);
      return;
    }
    if (result == AdminPinResult.notConfigured) {
      setState(() {
        _setupMode = true;
        _error = null;
        _pin.clear();
      });
      _focus.requestFocus();
      return;
    }
    _pin.clear();
    setState(() {
      _showPin = false;
      _error = _messageFor(result);
    });
    if (result == AdminPinResult.locked) {
      setState(() => _error = 'Too many attempts. Wait before trying again.');
    } else {
      _focus.requestFocus();
    }
  }

  Future<void> _saveInitialPin() async {
    if (_pin.text.length != 4) {
      setState(() => _error = 'Enter a 4-digit Admin PIN');
      return;
    }
    if (_confirmPin.text.length != 4 || _pin.text != _confirmPin.text) {
      setState(() => _error = 'The confirmation PIN does not match');
      return;
    }
    setState(() => _submitting = true);
    final result = await widget.verifier.configureInitialPin(_pin.text);
    if (!mounted) return;
    setState(() => _submitting = false);
    if (result == AdminPinResult.accepted) {
      Navigator.pop(context, true);
      return;
    }
    if (result == AdminPinResult.alreadyConfigured) {
      setState(() {
        _setupMode = false;
        _pin.clear();
        _confirmPin.clear();
        _error = 'An Admin PIN was set already. Enter the current PIN.';
      });
      _focus.requestFocus();
      return;
    }
    setState(() => _error = _messageFor(result));
  }

  String _messageFor(AdminPinResult result) => switch (result) {
    AdminPinResult.notAdmin => 'An Admin account is required for this action.',
    AdminPinResult.invalidConfiguration =>
      'Could not save the Admin PIN. Contact the administrator.',
    AdminPinResult.incorrect => 'Incorrect Passcode',
    AdminPinResult.locked => 'Too many attempts. Wait before trying again.',
    AdminPinResult.notConfigured =>
      'Admin PIN is not set up. Create one below to continue.',
    AdminPinResult.alreadyConfigured =>
      'An Admin PIN was set already. Enter the current PIN.',
    AdminPinResult.accepted => '',
  };

  @override
  Widget build(BuildContext context) {
    final remaining = widget.verifier.remainingSeconds;
    final palette = PosPalette.of(context);
    return Theme(
      data: Theme.of(context),
      child: AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
        contentPadding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
        actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        title: PosDialogHeader(
          icon: Icons.admin_panel_settings_outlined,
          title: _setupMode ? 'Set up Admin PIN' : 'Admin access',
          subtitle: _setupMode
              ? 'Create the first 4-digit PIN for this restaurant'
              : 'Protected access to Thalarana Restaurant',
          accent: const Color(0xFFED7836),
          onClose: () => Navigator.pop(context, false),
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _setupMode
                    ? 'Create and confirm a 4-digit Admin PIN to continue.'
                    : 'Enter your 4-digit PIN to continue.',
                style: TextStyle(color: palette.muted, height: 1.5),
              ),
              if (!_setupMode)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _showPinHelp,
                    icon: const Icon(Icons.help_outline_rounded, size: 17),
                    label: const Text('I don’t have an Admin PIN'),
                    style: TextButton.styleFrom(
                      foregroundColor: palette.accent,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              const Text(
                'Admin PIN',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              Semantics(
                label: '4-digit admin PIN',
                child: TextField(
                  controller: _pin,
                  focusNode: _focus,
                  autofocus: true,
                  enabled: remaining == 0,
                  obscureText: !_showPin,
                  obscuringCharacter: '•',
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
                  textAlignVertical: TextAlignVertical.center,
                  textDirection: TextDirection.ltr,
                  cursorColor: palette.accent,
                  cursorHeight: 26,
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 8,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  decoration: InputDecoration(
                    hintText: '••••',
                    hintStyle: TextStyle(color: palette.muted),
                    contentPadding: const EdgeInsets.symmetric(vertical: 20),
                    // Equal icon areas keep the entered digits centered.
                    prefixIconConstraints: const BoxConstraints.tightFor(
                      width: 56,
                      height: 56,
                    ),
                    suffixIconConstraints: const BoxConstraints.tightFor(
                      width: 56,
                      height: 56,
                    ),
                    prefixIcon: const Icon(
                      Icons.lock_outline_rounded,
                      size: 21,
                    ),
                    suffixIcon: Semantics(
                      button: true,
                      label: 'Hold to show PIN',
                      child: MouseRegion(
                        onExit: (_) {
                          if (_showPin) setState(() => _showPin = false);
                        },
                        child: Listener(
                          onPointerDown: (_) {
                            if (remaining == 0) setState(() => _showPin = true);
                          },
                          onPointerUp: (_) {
                            if (_showPin) setState(() => _showPin = false);
                          },
                          onPointerCancel: (_) {
                            if (_showPin) setState(() => _showPin = false);
                          },
                          child: Center(
                            child: SizedBox.square(
                              dimension: 40,
                              child: IconButton(
                                key: const Key('admin-pin-peek'),
                                padding: EdgeInsets.zero,
                                onPressed: remaining > 0 ? null : () {},
                                icon: Icon(
                                  _showPin
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 20,
                                ),
                                color: palette.accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: palette.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: palette.accent, width: 2),
                    ),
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
              ),
              if (_setupMode) ...[
                const SizedBox(height: 14),
                const Text(
                  'Confirm Admin PIN',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _confirmPin,
                  enabled: !_submitting,
                  obscureText: !_showPin,
                  enableSuggestions: false,
                  autocorrect: false,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 8,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  decoration: InputDecoration(
                    hintText: '••••',
                    contentPadding: const EdgeInsets.symmetric(vertical: 20),
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: palette.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: palette.accent, width: 2),
                    ),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.shield_outlined, size: 16, color: palette.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _setupMode
                          ? 'Only an Admin account can create the first PIN.'
                          : 'Protected access to inventory, accounts and order history.',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.muted,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _setupMode
                ? () => setState(() {
                    _setupMode = false;
                    _error = null;
                    _pin.clear();
                    _confirmPin.clear();
                  })
                : () => Navigator.pop(context, false),
            style: TextButton.styleFrom(minimumSize: const Size(88, 48)),
            child: Text(_setupMode ? 'Back' : 'Cancel'),
          ),
          FilledButton.icon(
            onPressed: remaining > 0 || _submitting ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE87736),
              foregroundColor: Colors.white,
              minimumSize: const Size(132, 48),
            ),
            icon: Icon(
              _setupMode ? Icons.save_rounded : Icons.lock_open_rounded,
              size: 18,
            ),
            label: Text(_setupMode ? 'Save PIN' : 'Unlock'),
          ),
        ],
      ),
    );
  }
}
