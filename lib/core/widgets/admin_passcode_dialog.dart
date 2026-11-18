import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../security/admin_pin_verifier.dart';
import '../theme/app_theme.dart';
import 'restaurant_logo.dart';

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
  bool _showPin = false;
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
    setState(() {
      _showPin = false;
      _error = result == AdminPinResult.invalidConfiguration
          ? 'Admin PIN configuration is invalid. Contact the administrator.'
          : result == AdminPinResult.incorrect
          ? 'Incorrect Passcode'
          : null;
    });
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
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
        contentPadding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
        actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        title: const Row(
          children: [
            RestaurantLogo(size: 56),
            SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Admin access',
                    style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Thalarana Restaurant',
                    style: TextStyle(fontSize: 12, color: Color(0xFF99A69B)),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Enter your 4-digit PIN to continue.',
                style: TextStyle(color: Color(0xFFB9C6BC), height: 1.5),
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
                  cursorColor: AppTheme.posGreen,
                  cursorHeight: 26,
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 8,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  decoration: InputDecoration(
                    hintText: '••••',
                    hintStyle: const TextStyle(color: Color(0xFF66796C)),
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
                          child: IconButton(
                            key: const Key('admin-pin-peek'),
                            onPressed: remaining > 0 ? null : () {},
                            icon: Icon(
                              _showPin
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 21,
                            ),
                            color: AppTheme.posGreen,
                          ),
                        ),
                      ),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFF405348)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                        color: AppTheme.posGreen,
                        width: 2,
                      ),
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
              const SizedBox(height: 16),
              const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 16,
                    color: Color(0xFF99A69B),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Protected access to inventory, accounts and order history.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF99A69B),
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
            onPressed: () => Navigator.pop(context, false),
            style: TextButton.styleFrom(minimumSize: const Size(88, 48)),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: remaining > 0 ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE87736),
              foregroundColor: Colors.white,
              minimumSize: const Size(132, 48),
            ),
            icon: const Icon(Icons.lock_open_rounded, size: 18),
            label: const Text('Unlock'),
          ),
        ],
      ),
    );
  }
}
