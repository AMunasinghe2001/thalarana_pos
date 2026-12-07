import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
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

Future<bool?> showAdminSessionLockDialog(
  BuildContext context, {
  AdminPinVerifier? verifier,
}) => showPosDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) => AdminPasscodeDialog(
    verifier: verifier ?? adminPinVerifier,
    lockScreen: true,
  ),
);

/// Retries an Admin write once after the database reports an expired PIN
/// session. PIN-disabled setups continue through the normal database policy.
Future<bool> runAdminWriteWithPinRetry(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } on PostgrestException catch (error) {
    if (error.code != '42501') rethrow;
    final status = await adminPinVerifier.policyStatus();
    if (status != AdminPinPolicyStatus.enabled || !context.mounted) rethrow;
    final allowed = await showAdminPasscodeDialog(context);
    if (!allowed || !context.mounted) return false;
    await action();
    return true;
  }
}

/// Prompts on every entry; no persistent unlocked/admin session is created.
Future<bool> openAdminProtectedPage(
  BuildContext context, {
  required WidgetBuilder builder,
  AdminPinVerifier? verifier,
}) async {
  final pinVerifier = verifier ?? adminPinVerifier;
  final status = await pinVerifier.policyStatus();
  if (!context.mounted) return false;
  final allowed = status == AdminPinPolicyStatus.disabled
      ? true
      : await showAdminPasscodeDialog(context, verifier: pinVerifier);
  if (!context.mounted || !allowed) return false;
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));
  return true;
}

class AdminPasscodeDialog extends StatefulWidget {
  const AdminPasscodeDialog({
    super.key,
    required this.verifier,
    this.lockScreen = false,
  });
  final AdminPinVerifier verifier;
  final bool lockScreen;
  @override
  State<AdminPasscodeDialog> createState() => _AdminPasscodeDialogState();
}

class _AdminPasscodeDialogState extends State<AdminPasscodeDialog> {
  final _pin = TextEditingController();
  final _focus = FocusNode();
  Timer? _ticker;
  String? _error;
  bool _showPin = false;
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

  Future<void> _submit() async {
    if (_submitting || widget.verifier.remainingSeconds > 0) return;
    if (_pin.text.length != 6) {
      setState(() => _error = 'Enter your 6-digit Admin PIN');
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
      setState(
        () => _error =
            'Admin PIN protection is disabled. Enable it in Admin Settings.',
      );
    } else {
      setState(() {
        _showPin = false;
        _error = _messageFor(result);
      });
    }
    _pin.clear();
    if (result == AdminPinResult.locked) {
      setState(() => _error = 'Too many attempts. Wait before trying again.');
    } else {
      _focus.requestFocus();
    }
  }

  String _messageFor(AdminPinResult result) => switch (result) {
    AdminPinResult.notAdmin => 'An Admin account is required for this action.',
    AdminPinResult.invalidConfiguration =>
      'Could not save the Admin PIN. Contact the administrator.',
    AdminPinResult.incorrect => 'Incorrect Passcode',
    AdminPinResult.locked => 'Too many attempts. Wait before trying again.',
    AdminPinResult.notConfigured =>
      'Admin PIN protection is disabled. Enable it in Admin Settings.',
    AdminPinResult.accepted => '',
  };

  @override
  Widget build(BuildContext context) {
    final remaining = widget.verifier.remainingSeconds;
    final palette = PosPalette.of(context);
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Theme(
      data: Theme.of(context),
      child: AlertDialog(
        scrollable: true,
        // A tablet keyboard removes most of the vertical space. Use a denser
        // dialog then, so the PIN field and actions stay comfortably visible.
        insetPadding: EdgeInsets.symmetric(
          horizontal: 24,
          vertical: compact ? 12 : 20,
        ),
        titlePadding: EdgeInsets.fromLTRB(24, compact ? 16 : 24, 24, 0),
        contentPadding: EdgeInsets.fromLTRB(
          24,
          compact ? 14 : 24,
          24,
          compact ? 6 : 12,
        ),
        actionsPadding: EdgeInsets.fromLTRB(
          24,
          compact ? 4 : 8,
          24,
          compact ? 16 : 24,
        ),
        title: PosDialogHeader(
          icon: Icons.admin_panel_settings_outlined,
          title: widget.lockScreen ? 'Admin session locked' : 'Admin access',
          subtitle: widget.lockScreen
              ? 'Enter your Admin PIN to continue'
              : 'Protected access to Thal Arana Restaurant',
          accent: const Color(0xFFED7836),
          onClose: () => Navigator.pop(context, false),
          showCloseButton: !widget.lockScreen,
        ),
        content: SizedBox(
          width: compact ? 350 : 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.lockScreen
                    ? 'This Admin session locked after 5 minutes without activity.'
                    : 'Enter your 6-digit PIN to continue.',
                style: TextStyle(color: palette.muted, height: 1.5),
              ),
              SizedBox(height: compact ? 12 : 20),
              const Text(
                'Admin PIN',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              SizedBox(height: compact ? 8 : 10),
              Semantics(
                label: '6-digit admin PIN',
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
                    LengthLimitingTextInputFormatter(6),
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
                    hintText: '••••••',
                    hintStyle: TextStyle(color: palette.muted),
                    contentPadding: EdgeInsets.symmetric(
                      vertical: compact ? 14 : 20,
                    ),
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
                            if (remaining == 0) {
                              setState(() => _showPin = true);
                            }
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
                    if (_pin.text.length == 6 && !_submitting) {
                      _submit();
                    }
                  },
                  onSubmitted: (_) => _submit(),
                ),
              ),
              if (!compact) ...[
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.shield_outlined, size: 16, color: palette.muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Protected access to inventory, accounts and order history.',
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
            ],
          ),
        ),
        actions: [
          if (widget.lockScreen)
            TextButton.icon(
              onPressed: () => Navigator.pop(context, false),
              icon: const Icon(Icons.point_of_sale_outlined, size: 18),
              label: const Text('Return to POS'),
            )
          else
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              style: TextButton.styleFrom(
                minimumSize: Size(88, compact ? 44 : 48),
              ),
              child: const Text('Cancel'),
            ),
          FilledButton.icon(
            onPressed: remaining > 0 || _submitting ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE87736),
              foregroundColor: Colors.white,
              minimumSize: Size(132, compact ? 44 : 48),
            ),
            icon: Icon(Icons.lock_open_rounded, size: 18),
            label: const Text('Unlock'),
          ),
        ],
      ),
    );
  }
}
