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
  final _resendApiKeyController = TextEditingController();
  final _reportTimeController = TextEditingController(text: '23:59');
  final _lowStockController = TextEditingController(text: '5');
  final _expiryDaysController = TextEditingController(text: '30');
  final _supplierCreditDaysController = TextEditingController(text: '3');
  final _adminPinController = TextEditingController();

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
  bool _obscurePin = true;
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
    _resendApiKeyController.dispose();
    _reportTimeController.dispose();
    _lowStockController.dispose();
    _expiryDaysController.dispose();
    _supplierCreditDaysController.dispose();
    _adminPinController.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    setState(() => _loading = true);
    try {
      final p = await _repo.fetchProfile();
      if (!mounted) return;
      setState(() {
        _profile = p;
        _restaurantNameController.text = p.restaurantName;
        _ownerNameController.text = p.ownerName;
        _ownerEmailController.text = p.ownerEmail;
        _phoneController.text = p.phone;
        _reportEmailController.text = p.reportRecipientEmail;
        _resendApiKeyController.text = p.resendApiKey;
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
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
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
      resendApiKey: _resendApiKeyController.text.trim(),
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
      adminPin: _adminPinController.text.trim(),
    );

    try {
      final saved = await _repo.saveProfile(updated);
      if (!mounted) return;
      setState(() {
        _profile = saved;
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
                                : 'Thalarana Restaurant',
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

    final apiKey = _resendApiKeyController.text.trim();
    if (apiKey.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter your Resend API Key.')),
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
        resendApiKey: apiKey,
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
                      style: TextStyle(fontSize: 12, color: Color(0xFF99A69B)),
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
                  TextFormField(
                    controller: _resendApiKeyController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Resend Email API Key (re_...)',
                      prefixIcon: Icon(Icons.key_outlined),
                      hintText: 're_123456789...',
                      helperText:
                          'Used only by Send Test Email. Automated delivery uses the protected Supabase secret.',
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
              child: TextFormField(
                controller: _adminPinController,
                obscureText: _obscurePin,
                keyboardType: TextInputType.number,
                maxLength: 4,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Custom Admin PIN (4 digits)',
                  prefixIcon: const Icon(Icons.pin_outlined),
                  helperText:
                      'Leave blank to use default PIN (1234). Enter 4 digits to change.',
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _obscurePin = !_obscurePin),
                    icon: Icon(
                      _obscurePin ? Icons.visibility : Icons.visibility_off,
                    ),
                  ),
                ),
                validator: (v) {
                  final trimmed = v?.trim() ?? '';
                  if (trimmed.isNotEmpty && trimmed.length != 4) {
                    return 'PIN must be exactly 4 digits or left blank';
                  }
                  return null;
                },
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
                  onPressed: _saving ? null : _save,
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
