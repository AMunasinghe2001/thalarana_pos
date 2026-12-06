import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../../core/widgets/pos_select_field.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../accounts/data/business_report.dart';
import '../data/admin_profile_model.dart';
import '../data/admin_profile_repository.dart';
import '../services/daily_email_report_service.dart';

// Keep the email delivery UI available in code, but hidden until the cloud
// delivery setup is ready to be enabled for this installation.
const bool _showEmailReportControls = false;

class AdminProfilePage extends StatefulWidget {
  const AdminProfilePage({
    super.key,
    this.repository,
    this.accountsRepository,
    this.navigation,
  });

  final AdminProfileRepository? repository;
  final AccountsRepository? accountsRepository;
  final Widget? navigation;

  @override
  State<AdminProfilePage> createState() => AdminProfilePageState();
}

class AdminProfilePageState extends State<AdminProfilePage> {
  late final AdminProfileRepository _repo =
      widget.repository ?? AdminProfileRepository(Supabase.instance.client);
  late final AccountsRepository _accountsRepo =
      widget.accountsRepository ?? AccountsRepository(Supabase.instance.client);

  final _formKey = GlobalKey<FormState>();
  final _restaurantNameController = TextEditingController();
  final _ownerNameController = TextEditingController();
  final _ownerEmailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _reportEmailController = TextEditingController();
  final _reportTimeController = TextEditingController(text: '23:59');
  final _lowStockController = TextEditingController(text: '5');
  final _expiryDaysController = TextEditingController(text: '30');
  final _supplierCreditDaysController = TextEditingController(text: '3');
  final _adminPinController = TextEditingController();
  final _confirmAdminPinController = TextEditingController();
  final _currentAdminPinController = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _sendingTest = false;
  bool _dailyReportEnabled = true;
  bool _sendSales = true;
  bool _sendExpenses = true;
  bool _sendInventory = true;
  bool _customerHistoryEnabled = false;
  String _defaultOrderType = 'takeaway';
  String _defaultPaymentMethod = 'cash';
  bool _askCashTender = true;
  bool _autoPrintKot = true;
  bool _obscureAdminPin = true;
  bool _obscureConfirmPin = true;
  bool _obscureCurrentPin = true;
  bool _adminPinEnabled = false;
  bool _initialAdminPinEnabled = false;
  bool _editingAdminPin = false;
  bool _savingPin = false;
  String? _pinFeedback;
  bool _pinFeedbackIsError = false;
  String? _statusMessage;
  bool _statusIsError = false;

  AdminProfile _profile = const AdminProfile();

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    _restaurantNameController.dispose();
    _ownerNameController.dispose();
    _ownerEmailController.dispose();
    _phoneController.dispose();
    _reportEmailController.dispose();
    _reportTimeController.dispose();
    _lowStockController.dispose();
    _expiryDaysController.dispose();
    _supplierCreditDaysController.dispose();
    _adminPinController.dispose();
    _confirmAdminPinController.dispose();
    _currentAdminPinController.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    setState(() => _loading = true);
    try {
      final p = await _repo.fetchProfile();
      var pinEnabled = false;
      try {
        pinEnabled = await _repo.adminPinEnabled();
      } catch (_) {
        // Older installations can continue loading settings until migrated.
      }
      if (!mounted) return;
      setState(() {
        _profile = p;
        _restaurantNameController.text = p.restaurantName;
        _ownerNameController.text = p.ownerName;
        _ownerEmailController.text = p.ownerEmail;
        _phoneController.text = p.phone;
        _reportEmailController.text = p.reportRecipientEmail;
        _reportTimeController.text = p.dailyReportTime;
        _dailyReportEnabled = p.dailyReportEnabled;
        _sendSales = p.sendSales;
        _sendExpenses = p.sendExpenses;
        _sendInventory = p.sendInventory;
        _customerHistoryEnabled = p.customerHistoryEnabled;
        _lowStockController.text = '${p.lowStockThreshold}';
        _expiryDaysController.text = '${p.expiryWarningDays}';
        _supplierCreditDaysController.text = '${p.supplierCreditDays}';
        _defaultOrderType = p.defaultOrderType;
        _defaultPaymentMethod = p.defaultPaymentMethod;
        _askCashTender = p.askCashTender;
        _autoPrintKot = p.autoPrintKot;
        _adminPinController.text = p.adminPin;
        _confirmAdminPinController.clear();
        _currentAdminPinController.clear();
        _adminPinEnabled = pinEnabled;
        _initialAdminPinEnabled = pinEnabled;
        _editingAdminPin = !pinEnabled;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_savingPin) return;
    if (!_formKey.currentState!.validate()) return;
    if (_adminPinEnabled && !_initialAdminPinEnabled) {
      setState(() {
        _statusMessage = 'Save the new Admin PIN before saving settings.';
        _statusIsError = true;
      });
      return;
    }
    setState(() {
      _saving = true;
      _statusMessage = null;
    });

    final updated = _profile.copyWith(
      restaurantName: _restaurantNameController.text.trim(),
      ownerName: _ownerNameController.text.trim(),
      ownerEmail: _ownerEmailController.text.trim(),
      phone: _phoneController.text.trim(),
      reportRecipientEmail: _reportEmailController.text.trim(),
      dailyReportTime: _reportTimeController.text.trim(),
      dailyReportEnabled: _dailyReportEnabled,
      sendSales: _sendSales,
      sendExpenses: _sendExpenses,
      sendInventory: _sendInventory,
      customerHistoryEnabled: _customerHistoryEnabled,
      lowStockThreshold: int.tryParse(_lowStockController.text.trim()) ?? 5,
      expiryWarningDays: int.tryParse(_expiryDaysController.text.trim()) ?? 30,
      supplierCreditDays:
          int.tryParse(_supplierCreditDaysController.text.trim()) ?? 3,
      defaultOrderType: _defaultOrderType,
      defaultPaymentMethod: _defaultPaymentMethod,
      askCashTender: _askCashTender,
      autoPrintKot: _autoPrintKot,
      adminPin: '',
    );

    try {
      final saved = await _repo.saveProfile(updated);
      if (_initialAdminPinEnabled && !_adminPinEnabled) {
        await _repo.disableAdminPin();
      }
      if (!mounted) return;
      setState(() {
        _profile = saved;
        _initialAdminPinEnabled = _adminPinEnabled;
        _editingAdminPin = false;
        _adminPinController.clear();
        _confirmAdminPinController.clear();
        _currentAdminPinController.clear();
        _saving = false;
        _statusMessage = 'Profile & Email configurations saved successfully.';
        _statusIsError = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Settings saved successfully.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _statusMessage = 'Failed to save: $e';
        _statusIsError = true;
      });
    }
  }

  Future<void> _saveAdminPin() async {
    final pin = _adminPinController.text.trim();
    final confirmation = _confirmAdminPinController.text.trim();
    final currentPin = _currentAdminPinController.text.trim();
    if (!_adminPinEnabled) {
      setState(() {
        _pinFeedback = 'Enable Admin PIN protection first.';
        _pinFeedbackIsError = true;
      });
      return;
    }
    if (pin.length != 6 || !RegExp(r'^\d{6}$').hasMatch(pin)) {
      setState(() {
        _pinFeedback = 'Enter a 6-digit numeric PIN.';
        _pinFeedbackIsError = true;
      });
      return;
    }
    if (confirmation.length != 6 || pin != confirmation) {
      setState(() {
        _pinFeedback = 'Enter the same 6-digit PIN in both fields.';
        _pinFeedbackIsError = true;
      });
      return;
    }
    if (_initialAdminPinEnabled &&
        (currentPin.length != 6 || !RegExp(r'^\d{6}$').hasMatch(currentPin))) {
      setState(() {
        _pinFeedback = 'Enter the current 6-digit Admin PIN first.';
        _pinFeedbackIsError = true;
      });
      return;
    }

    setState(() {
      _savingPin = true;
      _pinFeedback = null;
    });
    try {
      await _repo.saveAdminPin(
        pin,
        currentPin: _initialAdminPinEnabled ? currentPin : null,
      );
      if (!mounted) return;
      setState(() {
        _adminPinEnabled = true;
        _initialAdminPinEnabled = true;
        _editingAdminPin = false;
        _savingPin = false;
        _adminPinController.clear();
        _confirmAdminPinController.clear();
        _currentAdminPinController.clear();
        _pinFeedback = 'Admin PIN saved and verified.';
        _pinFeedbackIsError = false;
      });
    } catch (error) {
      if (!mounted) return;
      final errorText = error.toString();
      if (errorText.toLowerCase().contains('verify the current admin pin')) {
        setState(() {
          _adminPinEnabled = true;
          _initialAdminPinEnabled = true;
          _editingAdminPin = true;
          _savingPin = false;
          _pinFeedback =
              'A PIN is already saved. Enter the current PIN to change it.';
          _pinFeedbackIsError = true;
        });
        return;
      }
      setState(() {
        _savingPin = false;
        _pinFeedback = errorText.toLowerCase().contains('incorrect')
            ? 'The current Admin PIN is incorrect.'
            : 'Could not save PIN: $errorText';
        _pinFeedbackIsError = true;
      });
    }
  }

  Widget _adminPinSavedView({required Key key}) {
    final palette = PosPalette.of(context);
    return Container(
      key: key,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: palette.tileSelectedBottom,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: palette.tileSelectedTop,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(Icons.verified_user_outlined, color: palette.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Admin PIN Enabled',
                  style: TextStyle(
                    color: palette.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '••••••',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    letterSpacing: 3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          TextButton.icon(
            onPressed: (_saving || _savingPin)
                ? null
                : () => setState(() {
                    _editingAdminPin = true;
                    _adminPinController.clear();
                    _confirmAdminPinController.clear();
                    _currentAdminPinController.clear();
                    _pinFeedback = null;
                  }),
            icon: const Icon(Icons.edit_outlined, size: 17),
            label: const Text('Change PIN'),
          ),
        ],
      ),
    );
  }

  Widget _adminPinEditor({required Key key}) {
    final palette = PosPalette.of(context);
    InputDecoration decoration(
      String label,
      int length, {
      required bool obscure,
      required VoidCallback onToggleVisibility,
    }) => InputDecoration(
      labelText: label,
      prefixIcon: const Icon(Icons.pin_outlined),
      counterText: '$length/6',
      counterStyle: TextStyle(color: palette.muted, fontSize: 11),
      suffixIcon: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: IconButton(
          tooltip: obscure ? 'Show PIN' : 'Hide PIN',
          style: IconButton.styleFrom(
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            splashFactory: NoSplash.splashFactory,
            hoverColor: Colors.transparent,
            focusColor: Colors.transparent,
          ),
          onPressed: (_saving || _savingPin) ? null : onToggleVisibility,
          icon: Icon(
            obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          ),
        ),
      ),
    );

    List<TextInputFormatter> digitsOnly() => [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ];

    return Container(
      key: key,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.field,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.password_rounded, color: palette.accent, size: 19),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _initialAdminPinEnabled
                      ? 'Change your 6-digit PIN'
                      : 'Create a 6-digit PIN',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (_initialAdminPinEnabled)
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                          _editingAdminPin = false;
                          _adminPinController.clear();
                          _confirmAdminPinController.clear();
                          _currentAdminPinController.clear();
                          _pinFeedback = null;
                        }),
                  child: const Text('Cancel'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_initialAdminPinEnabled) ...[
            TextFormField(
              controller: _currentAdminPinController,
              enabled: !_saving && !_savingPin,
              obscureText: _obscureCurrentPin,
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: digitsOnly(),
              decoration: decoration(
                'Current Admin PIN',
                _currentAdminPinController.text.length,
                obscure: _obscureCurrentPin,
                onToggleVisibility: () =>
                    setState(() => _obscureCurrentPin = !_obscureCurrentPin),
              ),
              onChanged: (_) => setState(() => _pinFeedback = null),
            ),
            const SizedBox(height: 4),
          ],
          TextFormField(
            controller: _adminPinController,
            enabled: !_saving && !_savingPin,
            obscureText: _obscureAdminPin,
            keyboardType: TextInputType.number,
            maxLength: 6,
            inputFormatters: digitsOnly(),
            decoration: decoration(
              'Admin PIN',
              _adminPinController.text.length,
              obscure: _obscureAdminPin,
              onToggleVisibility: () =>
                  setState(() => _obscureAdminPin = !_obscureAdminPin),
            ),
            onChanged: (_) => setState(() => _pinFeedback = null),
          ),
          const SizedBox(height: 4),
          TextFormField(
            controller: _confirmAdminPinController,
            enabled: !_saving && !_savingPin,
            obscureText: _obscureConfirmPin,
            keyboardType: TextInputType.number,
            maxLength: 6,
            inputFormatters: digitsOnly(),
            decoration: decoration(
              'Confirm PIN',
              _confirmAdminPinController.text.length,
              obscure: _obscureConfirmPin,
              onToggleVisibility: () =>
                  setState(() => _obscureConfirmPin = !_obscureConfirmPin),
            ),
            onChanged: (_) => setState(() => _pinFeedback = null),
          ),
          const SizedBox(height: 2),
          Text(
            'Your PIN is stored securely as a hash and is never shown again.',
            style: TextStyle(color: palette.muted, fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: (_saving || _savingPin) ? null : _saveAdminPin,
              icon: _savingPin
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined, size: 18),
              label: Text(_savingPin ? 'Saving PIN…' : 'Save PIN'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _previewReportDialog() async {
    final today = BusinessDate.today();
    final range = ReportRange(today, today);
    showPosDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: PosDialogHeader(
          icon: Icons.preview_outlined,
          title: 'Daily Report Preview',
          subtitle: BusinessDate.iso(today),
          onClose: () => Navigator.pop(ctx),
        ),
        content: SizedBox(
          width: 580,
          height: (MediaQuery.sizeOf(ctx).height * .55).clamp(180.0, 440.0),
          child: FutureBuilder<List<dynamic>>(
            future: Future.wait([
              _accountsRepo.fetch(range),
              _accountsRepo.fetchTopProducts(range),
            ]),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: Text('Error loading report: ${snapshot.error}'),
                );
              }
              final report = snapshot.data![0] as BusinessReport;
              final topProducts = snapshot.data![1] as List<ProductSales>;

              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.posGreen.withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppTheme.posGreen.withValues(alpha: .3),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _restaurantNameController.text.isNotEmpty
                                ? _restaurantNameController.text
                                : 'Thal Arana Restaurant',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Recipient: ${_reportEmailController.text.isNotEmpty ? _reportEmailController.text : _ownerEmailController.text}',
                            style: const TextStyle(
                              color: Color(0xFF99A69B),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _previewRow(
                      'Sales Total:',
                      money(report.sales),
                      Colors.greenAccent,
                    ),
                    _previewRow(
                      'Completed Orders:',
                      '${report.orderCount}',
                      Theme.of(context).colorScheme.onSurface,
                    ),
                    _previewRow(
                      'Total Expenses:',
                      money(report.expense),
                      const Color(0xFFEAA263),
                    ),
                    _previewRow(
                      'Other Income:',
                      money(report.income),
                      Colors.lightBlueAccent,
                    ),
                    _previewRow(
                      'Net Balance:',
                      money(report.net),
                      report.net >= 0 ? Colors.greenAccent : Colors.redAccent,
                    ),
                    const Divider(height: 28),
                    const Text(
                      'Top Items Today:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    if (topProducts.isEmpty)
                      const Text(
                        'No sales recorded yet today.',
                        style: TextStyle(color: Colors.grey, fontSize: 12),
                      )
                    else
                      ...topProducts
                          .take(5)
                          .map(
                            (p) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    p.name,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                  Text(
                                    '${p.quantity} sold · ${money(p.amountCents)}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _sendTestEmail();
            },
            icon: const Icon(Icons.send_rounded, size: 16),
            label: const Text('Send this now'),
          ),
        ],
      ),
    );
  }

  Widget _previewRow(String label, String value, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(color: Color(0xFFB0BEB4), fontSize: 13),
          ),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _sendTestEmail() async {
    final toEmail = _reportEmailController.text.trim().isNotEmpty
        ? _reportEmailController.text.trim()
        : _ownerEmailController.text.trim();

    if (toEmail.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter an Owner or Report Recipient email.'),
        ),
      );
      return;
    }

    setState(() => _sendingTest = true);
    try {
      final today = BusinessDate.today();
      final range = ReportRange(today, today);
      final report = await _accountsRepo.fetch(range);
      final products = await _accountsRepo.fetchTopProducts(range);

      final current = _profile.copyWith(
        restaurantName: _restaurantNameController.text.trim(),
        reportRecipientEmail: toEmail,
      );

      await DailyEmailReportService.sendReportEmail(
        profile: current,
        report: report,
        date: today,
        topProducts: products,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Daily Report successfully emailed to $toEmail!'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not send email: $e')));
    } finally {
      if (mounted) setState(() => _sendingTest = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.navigation != null) ...[
              widget.navigation!,
              const SizedBox(height: 20),
            ],
            const Text(
              'Business settings',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            const Text(
              'Manage business, POS, alerts, reports and workspace preferences.',
              style: TextStyle(color: Color(0xFF99A69B), fontSize: 13),
            ),
            const SizedBox(height: 24),

            if (_statusMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _statusIsError
                      ? Colors.red.withValues(alpha: .15)
                      : AppTheme.posGreen.withValues(alpha: .15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _statusMessage!,
                  style: TextStyle(
                    color: _statusIsError
                        ? Colors.redAccent
                        : AppTheme.posGreen,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 20),
            ],

            // Section 1: Business & Owner Profile
            _sectionCard(
              title: 'Owner & Restaurant Profile',
              icon: Icons.person_outline,
              child: Column(
                children: [
                  TextFormField(
                    controller: _restaurantNameController,
                    decoration: const InputDecoration(
                      labelText: 'Restaurant Name',
                      prefixIcon: Icon(Icons.storefront_outlined),
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _ownerNameController,
                          decoration: const InputDecoration(
                            labelText: 'Owner / Manager Name',
                            prefixIcon: Icon(Icons.badge_outlined),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: TextFormField(
                          controller: _phoneController,
                          decoration: const InputDecoration(
                            labelText: 'Contact Phone',
                            prefixIcon: Icon(Icons.phone_outlined),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _ownerEmailController,
                    decoration: const InputDecoration(
                      labelText: 'Owner Email Address',
                      prefixIcon: Icon(Icons.email_outlined),
                      hintText: 'e.g. owner@example.com',
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            _sectionCard(
              title: 'Alerts & Thresholds',
              icon: Icons.notifications_active_outlined,
              child: Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _lowStockController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Low Stock Threshold',
                        helperText: 'Default: 5 units',
                      ),
                      validator: (v) {
                        final n = int.tryParse(v ?? '');
                        if (n == null || n < 0) return 'Enter 0 or more';
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextFormField(
                      controller: _expiryDaysController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Expiry Warning Days',
                        helperText: 'Default: 30 days',
                      ),
                      validator: (v) {
                        final n = int.tryParse(v ?? '');
                        if (n == null || n < 1) return 'Enter 1 or more';
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextFormField(
                      controller: _supplierCreditDaysController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Supplier Credit Days',
                        helperText: 'Default: 3 days',
                      ),
                      validator: (v) {
                        final n = int.tryParse(v ?? '');
                        if (n == null || n < 1) return 'Enter 1 or more';
                        return null;
                      },
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            _sectionCard(
              title: 'POS & Checkout Settings',
              icon: Icons.point_of_sale_outlined,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: PosSelectField<String>(
                          label: 'Default Order Type',
                          value: _defaultOrderType,
                          options: const [
                            PosSelectOption(
                              'takeaway',
                              'Takeaway',
                              Icons.takeout_dining_outlined,
                            ),
                            PosSelectOption(
                              'dining',
                              'Dining',
                              Icons.restaurant_outlined,
                            ),
                            PosSelectOption(
                              'party',
                              'Party',
                              Icons.celebration_outlined,
                            ),
                          ],
                          onChanged: (v) {
                            setState(() => _defaultOrderType = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: PosSelectField<String>(
                          label: 'Default Payment Method',
                          value: _defaultPaymentMethod,
                          options: const [
                            PosSelectOption(
                              'cash',
                              'Cash',
                              Icons.payments_outlined,
                            ),
                            PosSelectOption(
                              'card',
                              'Card',
                              Icons.credit_card_outlined,
                            ),
                            PosSelectOption(
                              'transfer',
                              'Bank transfer',
                              Icons.account_balance_outlined,
                            ),
                          ],
                          onChanged: (v) {
                            setState(() => _defaultPaymentMethod = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Ask Cash Tender / Change Dialog',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Prompt for cash received and show change due on cash payments.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF99A69B)),
                    ),
                    value: _askCashTender,
                    activeThumbColor: AppTheme.posGreen,
                    onChanged: (value) =>
                        setState(() => _askCashTender = value),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Auto-print KOT',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Automatically print Kitchen Order Ticket when printing a paid bill.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF99A69B)),
                    ),
                    value: _autoPrintKot,
                    activeThumbColor: AppTheme.posGreen,
                    onChanged: (value) => setState(() => _autoPrintKot = value),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Enable customer history',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'When enabled, POS checkout can optionally save a customer phone number and link future orders.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF99A69B)),
                    ),
                    value: _customerHistoryEnabled,
                    activeThumbColor: AppTheme.posGreen,
                    onChanged: (value) =>
                        setState(() => _customerHistoryEnabled = value),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            _sectionCard(
              title: 'Workspace Appearance',
              icon: Icons.palette_outlined,
              child: ValueListenableBuilder<ThemeMode>(
                valueListenable: AppThemeMode.selected,
                builder: (context, mode, _) => PosSelectField<ThemeMode>(
                  label: 'App colour mode',
                  value: mode,
                  options: const [
                    PosSelectOption(
                      ThemeMode.system,
                      'Use device setting',
                      Icons.brightness_auto_outlined,
                    ),
                    PosSelectOption(
                      ThemeMode.light,
                      'Light',
                      Icons.light_mode_outlined,
                    ),
                    PosSelectOption(
                      ThemeMode.dark,
                      'Dark',
                      Icons.dark_mode_outlined,
                    ),
                  ],
                  onChanged: AppThemeMode.set,
                ),
              ),
            ),

            const SizedBox(height: 20),

            // Section 2: Automated Email Delivery Settings
            if (_showEmailReportControls)
              _sectionCard(
                title: 'End-of-Day Email Report',
                icon: Icons.mark_email_read_outlined,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Enable Daily Summary Email',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Cloud delivery at 23:59 Asia/Colombo, even when the POS is closed.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF99A69B),
                        ),
                      ),
                      value: _dailyReportEnabled,
                      activeThumbColor: AppTheme.posGreen,
                      onChanged: (v) => setState(() => _dailyReportEnabled = v),
                    ),
                    const Divider(height: 24),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextFormField(
                            controller: _reportEmailController,
                            decoration: const InputDecoration(
                              labelText: 'Recipient Email Address',
                              prefixIcon: Icon(Icons.forward_to_inbox_outlined),
                              hintText: 'Leave empty to use Owner Email',
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          flex: 1,
                          child: TextFormField(
                            controller: _reportTimeController,
                            readOnly: true,
                            decoration: const InputDecoration(
                              labelText: 'Cloud schedule',
                              prefixIcon: Icon(Icons.schedule_outlined),
                              hintText: '23:59',
                              helperText: 'Asia/Colombo',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.lock_outline),
                      title: Text('Email delivery credentials'),
                      subtitle: Text(
                        'Resend is configured as a server-side Supabase secret; it is never stored on this device.',
                      ),
                    ),
                    const Divider(height: 24),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Include Sales in Email Report',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      value: _sendSales,
                      activeThumbColor: AppTheme.posGreen,
                      onChanged: (v) => setState(() => _sendSales = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Include Expenses in Email Report',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      value: _sendExpenses,
                      activeThumbColor: AppTheme.posGreen,
                      onChanged: (v) => setState(() => _sendExpenses = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Include Inventory in Email Report',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      value: _sendInventory,
                      activeThumbColor: AppTheme.posGreen,
                      onChanged: (v) => setState(() => _sendInventory = v),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 20),

            _sectionCard(
              title: 'Security & Admin Access',
              icon: Icons.lock_outline,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Require Admin PIN for Admin access',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      _adminPinEnabled
                          ? 'A 6-digit PIN will be requested when opening Admin.'
                          : 'Admin opens directly until PIN protection is enabled.',
                    ),
                    value: _adminPinEnabled,
                    activeThumbColor: AppTheme.posGreen,
                    onChanged: (_saving || _savingPin)
                        ? null
                        : (value) => setState(() {
                            _adminPinEnabled = value;
                            _editingAdminPin =
                                value && !_initialAdminPinEnabled;
                            _statusMessage = null;
                            _pinFeedback = null;
                            if (!value) {
                              _adminPinController.clear();
                              _confirmAdminPinController.clear();
                              _currentAdminPinController.clear();
                            }
                          }),
                  ),
                  const SizedBox(height: 8),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 230),
                    curve: Curves.easeOutCubic,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeOutCubic,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, .04),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: !_adminPinEnabled
                          ? const SizedBox.shrink(key: ValueKey('pin-disabled'))
                          : _editingAdminPin
                          ? _adminPinEditor(key: const ValueKey('pin-editor'))
                          : _adminPinSavedView(
                              key: const ValueKey('pin-saved'),
                            ),
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeOutCubic,
                    child: _pinFeedback == null
                        ? const SizedBox.shrink(
                            key: ValueKey('pin-no-feedback'),
                          )
                        : Padding(
                            key: ValueKey(_pinFeedback),
                            padding: const EdgeInsets.only(top: 10, left: 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  _pinFeedbackIsError
                                      ? Icons.error_outline_rounded
                                      : Icons.check_circle_outline_rounded,
                                  size: 18,
                                  color: _pinFeedbackIsError
                                      ? Theme.of(context).colorScheme.error
                                      : PosPalette.of(context).accent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _pinFeedback!,
                                    style: TextStyle(
                                      color: _pinFeedbackIsError
                                          ? Theme.of(context).colorScheme.error
                                          : PosPalette.of(context).accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 28),

            // Action Buttons
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.posGreen,
                    foregroundColor: const Color(0xFF102418),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                  ),
                  onPressed: (_saving || _savingPin) ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(
                    _saving ? 'Saving...' : 'Save Profile & Settings',
                  ),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                  ),
                  onPressed: _previewReportDialog,
                  icon: const Icon(Icons.visibility_outlined),
                  label: const Text("Preview Today's Report"),
                ),
                if (_showEmailReportControls)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 16,
                      ),
                    ),
                    onPressed: _sendingTest ? null : _sendTestEmail,
                    icon: _sendingTest
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_outlined),
                    label: Text(
                      _sendingTest ? 'Sending...' : 'Send Test Email Now',
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PosPalette.of(context).panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PosPalette.of(context).border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: AppTheme.posGreen, size: 20),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          child,
        ],
      ),
    );
  }
}
