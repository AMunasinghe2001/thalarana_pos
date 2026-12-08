import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/data/app_data_sync.dart';
import '../../../core/security/admin_pin_verifier.dart';
import '../../../core/widgets/admin_passcode_dialog.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../auth/presentation/pages/sign_in_page.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_date_picker.dart';
import '../../../core/widgets/restaurant_logo.dart';
import '../../../core/widgets/software_attribution.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../accounts/data/business_report.dart';
import '../../accounts/presentation/business_date_controls.dart';
import '../../accounts/presentation/income_expenses_panel.dart';
import '../../accounts/presentation/finance_categories_page.dart';
import '../../inventory/presentation/inventory_page.dart';
import '../../inventory/data/inventory_repository.dart';
import '../../pos/data/repositories/menu_repository.dart';
import '../../pos/data/repositories/pending_fulfillment_store.dart';
import '../../pos/data/repositories/unpaid_bill_repository.dart';
import '../../pos/presentation/widgets/pending_orders_dialog.dart';
import '../../orders/presentation/order_history_page.dart';
import '../../orders/data/order_history_repository.dart';
import 'admin_dashboard.dart';
import 'expiry_alerts_dialog.dart';
import 'audit_log_page.dart';
import 'daily_report_panel.dart';
import '../../suppliers/data/supplier_repository.dart';
import '../../suppliers/presentation/suppliers_page.dart';
import 'reports_page.dart';
import '../../accounts/presentation/cash_drawer_page.dart';
import '../../accounts/presentation/wallet_page.dart';
import '../../printer/presentation/receipt_design_page.dart';
import '../../printer/data/printer_service.dart';
import '../../printer/presentation/printer_setup_dialog.dart';
import 'admin_profile_page.dart';
import '../../assets/data/asset_repository.dart';
import '../../assets/presentation/asset_categories_page.dart';
import '../../assets/presentation/assets_page.dart';

/// Opened through the POS PIN gate; leaving for POS ends the admin visit.
class AdminHomePage extends StatefulWidget {
  const AdminHomePage({
    super.key,
    this.accountsBuilder,
    this.historyBuilder,
    this.inventoryBuilder,
    this.reportLoader,
    this.repository,
    this.historyRepository,
    this.inventoryRepository,
    this.menuRepository,
    this.supplierRepository,
    this.initialFinance = false,
    this.initialPeriod = ReportPeriod.day,
    this.onSignOut,
  });
  final WidgetBuilder? accountsBuilder, historyBuilder, inventoryBuilder;
  final Future<BusinessReport> Function(ReportRange)? reportLoader;
  final AccountsRepository? repository;
  final OrderHistoryRepository? historyRepository;
  final InventoryRepository? inventoryRepository;
  final MenuRepository? menuRepository;
  final SupplierRepository? supplierRepository;
  final bool initialFinance;
  final ReportPeriod initialPeriod;
  final VoidCallback? onSignOut;
  @override
  State<AdminHomePage> createState() => _AdminHomePageState();
}

class _AdminHomePageState extends State<AdminHomePage>
    with WidgetsBindingObserver {
  static const _adminIdleLimit = Duration(minutes: 5);
  static const _adminHeartbeatInterval = Duration(seconds: 45);
  late final AppAutoRefresh _autoRefresh;
  Timer? _adminIdleTimer;
  Timer? _adminSessionHeartbeat;
  DateTime _lastAdminActivity = DateTime.now();
  bool _adminPinProtected = false;
  bool _adminSessionLocked = false;
  bool _adminLockDialogShowing = false;
  bool _adminSessionRefreshInFlight = false;
  bool _opening = false, _loading = true, _refreshing = false;
  bool _navigationVisible = true;
  final List<String> _pageHistory = [];
  bool _restoringPage = false;
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  ReportPeriod _period = ReportPeriod.day;
  BusinessReport? _report;
  List<ProductSales> _topProducts = const [];
  String? _topProductsError;
  List<ProductSales> _itemMovement = const [], _categoryMovement = const [];
  String? _salesMovementError;
  String? _error;
  int _request = 0;
  late ReportRange _range;
  bool _finance = false;
  bool _wallet = false, _walletOpened = false;
  bool _dailyReport = false;
  bool _financeCategories = false;
  bool _history = false, _historyOpened = false;
  bool _inventory = false, _inventoryOpened = false;
  bool _assets = false, _assetsOpened = false;
  bool _assetCategories = false, _assetCategoriesOpened = false;
  bool _inventoryStockValuation = false;
  bool _suppliers = false, _suppliersOpened = false;
  String? _initialSupplierId;
  DateTime? _initialSupplierPurchaseDate;
  bool _audit = false, _auditOpened = false;
  bool _cashDrawer = false, _cashDrawerOpened = false;
  bool _receiptDesign = false, _receiptDesignOpened = false;
  bool _reports = false, _reportsOpened = false;
  bool _grnSelectorOpen = false;
  String? _reportsSection;
  bool _reportLowStockOnly = false;
  bool _profile = false, _profileOpened = false;
  bool _auditStockOnly = false;
  final _inventoryKey = GlobalKey<InventoryPageState>();
  final _assetsKey = GlobalKey<AssetsPageState>();
  final _assetCategoriesKey = GlobalKey<AssetCategoriesPageState>();
  final _historyKey = GlobalKey<OrderHistoryPageState>();
  final _suppliersKey = GlobalKey<SuppliersPageState>();
  final _auditKey = GlobalKey<AuditLogPageState>();
  final _cashDrawerKey = GlobalKey<CashDrawerPageState>();
  final _walletKey = GlobalKey<WalletPageState>();
  final _receiptDesignKey = GlobalKey<ReceiptDesignPageState>();
  final _profileKey = GlobalKey<AdminProfilePageState>();
  final _reportsKey = GlobalKey<ReportsPageState>();
  final _financeCategoriesKey = GlobalKey<FinanceCategoriesPageState>();
  final _printer = PrinterService();

  String get _activePage => _financeCategories
      ? 'financeCategories'
      : _finance
      ? 'finance'
      : _wallet
      ? 'wallet'
      : _dailyReport
      ? 'dailyReport'
      : _history
      ? 'history'
      : _inventoryStockValuation && _inventory
      ? 'stockValuation'
      : _inventory
      ? 'inventory'
      : _assetCategories
      ? 'assetCategories'
      : _assets
      ? 'assets'
      : _suppliers
      ? 'suppliers'
      : _audit
      ? 'audit'
      : _cashDrawer
      ? 'cashDrawer'
      : _receiptDesign
      ? 'receiptDesign'
      : _reports
      ? 'reports:${_reportsSection ?? ''}'
      : _profile
      ? 'profile'
      : 'dashboard';

  @override
  void setState(VoidCallback fn) {
    final previous = _activePage;
    super.setState(fn);
    if (!_restoringPage && mounted && previous != _activePage) {
      _pageHistory.add(previous);
    }
  }

  void _backToPreviousPage() {
    if (_pageHistory.isEmpty) return;
    final previous = _pageHistory.removeLast();
    _restoringPage = true;
    setState(() {
      _finance = previous == 'finance' || previous == 'financeCategories';
      _financeCategories = previous == 'financeCategories';
      _wallet = previous == 'wallet';
      _dailyReport = previous == 'dailyReport';
      _history = previous == 'history';
      _inventory = previous == 'inventory' || previous == 'stockValuation';
      _inventoryStockValuation = previous == 'stockValuation';
      _assetCategories = previous == 'assetCategories';
      _assets = previous == 'assets';
      _suppliers = previous == 'suppliers';
      _audit = previous == 'audit';
      _cashDrawer = previous == 'cashDrawer';
      _receiptDesign = previous == 'receiptDesign';
      _reports = previous.startsWith('reports:');
      _reportsSection = _reports && previous.substring(8).isNotEmpty
          ? previous.substring(8)
          : null;
      _profile = previous == 'profile';
    });
    _restoringPage = false;
    if (_inventory) {
      if (_inventoryStockValuation) {
        _inventoryKey.currentState?.showStockValuation();
      } else {
        _inventoryKey.currentState?.closeStockValuation();
      }
    }
    if (_reports) _reportsKey.currentState?.setSection(_reportsSection);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onAdminPointerEvent);
    HardwareKeyboard.instance.addHandler(_onAdminKeyEvent);
    _initializeAdminSessionGuard();
    _autoRefresh = AppAutoRefresh(
      areas: {AppDataArea.orders, AppDataArea.accounts},
      refresh: _load,
      canRefresh: () =>
          mounted &&
          !_history &&
          !_inventory &&
          !_assets &&
          !_assetCategories &&
          !_suppliers &&
          !_audit &&
          !_cashDrawer &&
          !_receiptDesign &&
          !_reports &&
          !_profile &&
          !_financeCategories &&
          !_wallet,
      canPoll: () =>
          mounted &&
          !_loading &&
          !_refreshing &&
          !_history &&
          !_inventory &&
          !_assets &&
          !_assetCategories &&
          !_suppliers &&
          !_audit &&
          !_cashDrawer &&
          !_receiptDesign &&
          !_reports &&
          !_profile &&
          !_financeCategories &&
          !_wallet,
    );
    _finance = widget.initialFinance;
    _period = widget.initialPeriod;
    final today = BusinessDate.today();
    _range = ReportRange(ReportRange.forPeriod(_period, today).start, today);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _onAdminPointerEvent,
    );
    HardwareKeyboard.instance.removeHandler(_onAdminKeyEvent);
    _adminIdleTimer?.cancel();
    _adminSessionHeartbeat?.cancel();
    _autoRefresh.dispose();
    super.dispose();
  }

  Future<void> _initializeAdminSessionGuard() async {
    final status = await adminPinVerifier.policyStatus();
    if (!mounted || status != AdminPinPolicyStatus.enabled) return;
    _adminPinProtected = true;
    _lastAdminActivity = DateTime.now();
    _startAdminSessionTimers();
  }

  void _onAdminPointerEvent(PointerEvent event) {
    if (event is PointerDownEvent ||
        event is PointerMoveEvent ||
        event is PointerSignalEvent) {
      _recordAdminActivity();
    }
  }

  bool _onAdminKeyEvent(KeyEvent event) {
    _recordAdminActivity();
    return false;
  }

  void _recordAdminActivity() {
    if (!_adminPinProtected || _adminSessionLocked) return;
    _lastAdminActivity = DateTime.now();
  }

  void _startAdminSessionTimers() {
    _adminIdleTimer?.cancel();
    _adminSessionHeartbeat?.cancel();
    _adminIdleTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_adminSessionLocked &&
          DateTime.now().difference(_lastAdminActivity) >= _adminIdleLimit) {
        _lockAdminSession();
      }
    });
    _adminSessionHeartbeat = Timer.periodic(
      _adminHeartbeatInterval,
      (_) => _refreshAdminSessionWhileActive(),
    );
  }

  Future<void> _refreshAdminSessionWhileActive() async {
    if (!_adminPinProtected ||
        _adminSessionLocked ||
        _adminSessionRefreshInFlight) {
      return;
    }
    if (DateTime.now().difference(_lastAdminActivity) >= _adminIdleLimit) {
      _lockAdminSession();
      return;
    }
    if (DateTime.now().difference(_lastAdminActivity) >
        _adminHeartbeatInterval + const Duration(seconds: 15)) {
      return;
    }
    _adminSessionRefreshInFlight = true;
    try {
      final active = await adminPinVerifier.refreshActiveSession();
      if (mounted && !active) _lockAdminSession();
    } catch (_) {
      // A transient network failure should not interrupt active work. The
      // next heartbeat retries; the server still enforces the five-minute TTL.
    } finally {
      _adminSessionRefreshInFlight = false;
    }
  }

  Future<void> _lockAdminSession() async {
    if (!_adminPinProtected || _adminLockDialogShowing || !mounted) return;
    _adminSessionLocked = true;
    _adminIdleTimer?.cancel();
    _adminSessionHeartbeat?.cancel();
    _adminLockDialogShowing = true;
    bool? unlocked;
    while (mounted && unlocked == null) {
      unlocked = await showAdminSessionLockDialog(context);
    }
    if (!mounted) return;
    if (unlocked == false) {
      _adminLockDialogShowing = false;
      _adminSessionLocked = false;
      Navigator.of(context).pop();
      return;
    }
    _adminLockDialogShowing = false;
    _adminSessionLocked = false;
    _lastAdminActivity = DateTime.now();
    _startAdminSessionTimers();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_adminPinProtected) return;
    if (DateTime.now().difference(_lastAdminActivity) >= _adminIdleLimit) {
      _lockAdminSession();
    } else {
      _refreshAdminSessionWhileActive();
    }
  }

  Future<void> _signOut() async {
    final confirmed = await showPosDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out of POS?'),
        content: const Text('You will return to the sign-in page.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // Leave Admin even if the local auth cleanup reports an error.
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const SignInPage()),
      (_) => false,
    );
  }

  Future<void> _load() async {
    _refreshing = true;
    final request = ++_request;
    setState(() {
      _loading = _report == null;
      if (_report == null) _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        if (widget.reportLoader != null) ...[
          widget.reportLoader!.call(_range),
          Future.value((const <ProductSales>[], null)),
          Future.value((const <ProductSales>[], const <ProductSales>[], null)),
        ] else ...[
          (widget.repository ?? AccountsRepository(Supabase.instance.client))
              .fetch(_range),
          _loadTopProducts(
            widget.repository ?? AccountsRepository(Supabase.instance.client),
          ),
          _loadSalesMovement(
            widget.repository ?? AccountsRepository(Supabase.instance.client),
          ),
        ],
      ]);
      final report = results[0] as BusinessReport;
      final (products, productsError) =
          results[1] as (List<ProductSales>, String?);
      final (itemMovement, categoryMovement, salesMovementError) =
          results[2] as (List<ProductSales>, List<ProductSales>, String?);
      if (mounted && request == _request) {
        setState(() {
          _report = report;
          _topProducts = products;
          _topProductsError = productsError;
          _itemMovement = itemMovement;
          _categoryMovement = categoryMovement;
          _salesMovementError = salesMovementError;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted && request == _request) {
        setState(() {
          if (_report == null) _error = accountsError(error);
          _loading = false;
        });
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<(List<ProductSales>, String?)> _loadTopProducts(
    AccountsRepository repository,
  ) async {
    try {
      return (await repository.fetchTopProducts(_range), null);
    } catch (error) {
      return (const <ProductSales>[], error.toString());
    }
  }

  Future<(List<ProductSales>, List<ProductSales>, String?)> _loadSalesMovement(
    AccountsRepository repository,
  ) async {
    try {
      final values = await Future.wait([
        repository.fetchItemSalesMovement(_range),
        repository.fetchCategorySalesMovement(_range),
      ]);
      return (values[0], values[1], null);
    } catch (error) {
      return (const <ProductSales>[], const <ProductSales>[], error.toString());
    }
  }

  Future<void> _open(WidgetBuilder builder) async {
    if (_opening) return;
    _opening = true;
    try {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: builder));
    } finally {
      _opening = false;
    }
    if (mounted) await _load();
  }

  void _openSuppliers({String? supplierId, DateTime? purchaseDate}) {
    final wasOpened = _suppliersOpened;
    setState(() {
      _dailyReport = false;
      _finance = false;
      _financeCategories = false;
      _wallet = false;
      _reports = false;
      _history = false;
      _inventory = false;
      _assets = false;
      _assetCategories = false;
      _audit = false;
      _cashDrawer = false;
      _receiptDesign = false;
      _profile = false;
      _suppliers = true;
      _suppliersOpened = true;
      if (!wasOpened) {
        _initialSupplierId = supplierId;
        _initialSupplierPurchaseDate = purchaseDate;
      }
    });
    if (wasOpened) {
      if (supplierId != null) {
        _suppliersKey.currentState?.selectSupplier(
          supplierId,
          includeDate: purchaseDate,
        );
      } else {
        _suppliersKey.currentState?.refresh();
      }
    }
  }

  void _openAssets() {
    final wasOpened = _assetsOpened;
    setState(() {
      _dailyReport = false;
      _finance = false;
      _financeCategories = false;
      _wallet = false;
      _history = false;
      _inventory = false;
      _inventoryStockValuation = false;
      _suppliers = false;
      _audit = false;
      _cashDrawer = false;
      _receiptDesign = false;
      _reports = false;
      _profile = false;
      _assets = true;
      _assetCategories = false;
      _assetsOpened = true;
    });
    if (wasOpened) _assetsKey.currentState?.refresh();
  }

  void _openAssetCategories() {
    final wasOpened = _assetCategoriesOpened;
    setState(() {
      _dailyReport = false;
      _finance = false;
      _financeCategories = false;
      _wallet = false;
      _history = false;
      _inventory = false;
      _inventoryStockValuation = false;
      _suppliers = false;
      _audit = false;
      _cashDrawer = false;
      _receiptDesign = false;
      _reports = false;
      _profile = false;
      _assets = false;
      _assetCategories = true;
      _assetCategoriesOpened = true;
    });
    if (wasOpened) _assetCategoriesKey.currentState?.refresh();
  }

  void _showAuditLog({bool stockOnly = false}) {
    final wasOpened = _auditOpened;
    setState(() {
      _dailyReport = false;
      _finance = false;
      _financeCategories = false;
      _wallet = false;
      _reports = false;
      _history = false;
      _inventory = false;
      _suppliers = false;
      _audit = true;
      _cashDrawer = false;
      _receiptDesign = false;
      _profile = false;
      _auditOpened = true;
      _auditStockOnly = stockOnly;
    });
    if (wasOpened) {
      _auditKey.currentState?.setSearch(stockOnly ? 'stock_adjusted' : '');
    }
  }

  void _openDashboardReport(String section, {bool lowStockOnly = false}) {
    setState(() {
      _dailyReport = false;
      _finance = false;
      _financeCategories = false;
      _wallet = false;
      _history = false;
      _inventory = false;
      _suppliers = false;
      _audit = false;
      _cashDrawer = false;
      _receiptDesign = false;
      _profile = false;
      _reports = true;
      _reportsOpened = true;
      _reportsSection = section;
      _reportLowStockOnly = lowStockOnly;
    });
    _reportsKey.currentState?.setSection(section);
  }

  void _openDashboardUnpaidBills() {
    setState(() {
      _dailyReport = false;
      _finance = false;
      _financeCategories = false;
      _wallet = false;
      _reports = false;
      _inventory = false;
      _suppliers = false;
      _audit = false;
      _cashDrawer = false;
      _receiptDesign = false;
      _profile = false;
      _history = true;
      _historyOpened = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _historyKey.currentState?.showUnpaidOnly();
    });
  }

  void _openDashboardCashDrawer() {
    setState(() {
      _dailyReport = false;
      _finance = false;
      _financeCategories = false;
      _wallet = false;
      _reports = false;
      _history = false;
      _inventory = false;
      _suppliers = false;
      _audit = false;
      _cashDrawer = true;
      _cashDrawerOpened = true;
      _receiptDesign = false;
      _profile = false;
    });
  }

  Future<void> _openDashboardPending() async {
    await showPendingOrdersDialog(
      context,
      PendingFulfillmentStore(),
      unpaidBills: UnpaidBillRepository(Supabase.instance.client),
      onChanged: _load,
    );
  }

  Future<void> _openDashboardVoidsDiscounts() async {
    await showPosDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: PosDialogHeader(
          icon: Icons.fact_check_outlined,
          title: 'Voids and discounts today',
          subtitle: 'Choose what to review',
          onClose: () => Navigator.pop(dialogContext),
        ),
        content: const Text('Choose what to review.'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              _showAuditLog();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _auditKey.currentState?.setSearch('bill_voided');
              });
            },
            child: const Text('Voided bills'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              _openDashboardReport('sales');
            },
            child: const Text('Sales and discounts'),
          ),
        ],
      ),
    );
  }

  bool _selected(String label) => _assetCategories
      ? label == 'Manage asset categories'
      : _assets
      ? label == 'Assets'
      : _inventory
      ? label == 'Inventory & Menu' ||
            (_inventoryStockValuation && label == 'Stock valuation')
      : _history
      ? label == 'Order History'
      : _suppliers
      ? label == 'Suppliers'
      : _audit
      ? label == 'Audit log'
      : _cashDrawer
      ? label == 'Cash drawer'
      : _wallet
      ? label == 'Wallet'
      : _receiptDesign
      ? label == 'Receipt design'
      : _reports
      ? (_reportsSection != null
            ? label == _reportLabel(_reportsSection!)
            : label == 'Reports')
      : _profile
      ? label == 'Business Profile & Reports'
      : _dailyReport
      ? label == 'Daily report'
      : _finance
      ? label == 'Income & Expenses' ||
            (_financeCategories && label == 'Manage categories')
      : label == 'Dashboard';

  static const _reportSubItems = [
    ('sales', 'Sales & Revenue', Icons.trending_up_rounded),
    (
      'finance',
      'Income & Expenses (P&L)',
      Icons.account_balance_wallet_outlined,
    ),
    ('inventory', 'Inventory & Valuation', Icons.inventory_2_outlined),
    ('suppliers', 'Supplier Dues', Icons.storefront_outlined),
    ('cash_drawer', 'Cashier Shifts', Icons.point_of_sale_outlined),
    ('cashier_comparison', 'Cashier Sales Comparison', Icons.groups_2_outlined),
    (
      'product_profitability',
      'Product & Category Profitability',
      Icons.query_stats_rounded,
    ),
    ('grn', 'GRN Stock Report', Icons.receipt_long_outlined),
    ('wastage', 'Stock Wastage', Icons.delete_sweep_outlined),
  ];

  String _reportLabel(String key) => _reportSubItems
      .firstWhere((e) => e.$1 == key, orElse: () => _reportSubItems.first)
      .$2;

  bool _isSubItem(String label) =>
      label == 'Manage categories' ||
      label == 'Manage asset categories' ||
      label == 'Stock valuation' ||
      _reportSubItems.any((e) => e.$2 == label);

  // Portrait and compact tablet layouts use the Scaffold drawer exclusively.
  // Inline navigation is only the fallback for a wide layout with its sidebar
  // manually hidden.
  Widget? _pageNavigation(bool wide) =>
      !wide || _navigationVisible ? null : _navigation(compact: true);

  Widget _navigation({required bool compact, bool closeOnSelect = false}) {
    final entries = [
      ('Dashboard', Icons.space_dashboard_outlined, null),
      ('Daily report', Icons.today_outlined, null),
      (
        'Income & Expenses',
        Icons.account_balance_wallet_outlined,
        widget.accountsBuilder,
      ),
      if (_finance || _financeCategories)
        ('Manage categories', Icons.category_outlined, null),
      ('Order History', Icons.history_rounded, widget.historyBuilder),
      ('Inventory & Menu', Icons.inventory_2_outlined, widget.inventoryBuilder),
      if (_inventory) ('Stock valuation', Icons.assessment_outlined, null),
      ('Assets', Icons.business_outlined, null),
      if (_assets || _assetCategories)
        ('Manage asset categories', Icons.category_outlined, null),
      ('Suppliers', Icons.storefront_outlined, null),
      ('Audit log', Icons.fact_check_outlined, null),
      ('Cash drawer', Icons.point_of_sale_outlined, null),
      ('Wallet', Icons.account_balance_wallet_outlined, null),
      ('Receipt design', Icons.receipt_long_outlined, null),
      ('Reports', Icons.assessment_outlined, null),
      if (_reports)
        for (final sub in _reportSubItems) (sub.$2, sub.$3, null),
      ('Business Profile & Reports', Icons.manage_accounts_outlined, null),
    ];
    final buttons = entries
        .map(
          (entry) => Padding(
            padding: EdgeInsets.only(
              left: _isSubItem(entry.$1) && !compact ? 18 : 0,
              bottom: compact ? 0 : 4,
            ),
            child: TextButton.icon(
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                minimumSize: Size(_isSubItem(entry.$1) ? 42 : 48, 44),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 9,
                ),
                foregroundColor: _selected(entry.$1)
                    ? PosPalette.of(context).accent
                    : Theme.of(context).colorScheme.onSurface,
                backgroundColor: _selected(entry.$1)
                    ? PosPalette.of(context).accent.withValues(alpha: .13)
                    : Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                FocusManager.instance.primaryFocus?.unfocus();
                if (closeOnSelect) Navigator.of(context).pop();
                if (entry.$1 == 'Wallet') {
                  setState(() {
                    _wallet = true;
                    _walletOpened = true;
                    _dailyReport = false;
                    _finance = false;
                    _financeCategories = false;
                    _history = false;
                    _inventory = false;
                    _suppliers = false;
                    _audit = false;
                    _cashDrawer = false;
                    _receiptDesign = false;
                    _reports = false;
                    _assets = false;
                    _assetCategories = false;
                    _profile = false;
                    _wallet = true;
                  });
                  _walletKey.currentState?.refresh();
                  return;
                }
                if (entry.$1 == 'Assets') {
                  _openAssets();
                  return;
                }
                if (entry.$1 == 'Manage asset categories') {
                  _openAssetCategories();
                  return;
                }
                if (_assets || _assetCategories) {
                  setState(() {
                    _assets = false;
                    _assetCategories = false;
                  });
                }
                if (entry.$1 == 'Dashboard') {
                  final wasElsewhere =
                      _dailyReport ||
                      _history ||
                      _inventory ||
                      _finance ||
                      _financeCategories ||
                      _suppliers ||
                      _audit ||
                      _cashDrawer ||
                      _receiptDesign ||
                      _profile;
                  setState(() {
                    _dailyReport = false;
                    _finance = false;
                    _financeCategories = false;
                    _wallet = false;
                    _history = false;
                    _inventory = false;
                    _suppliers = false;
                    _audit = false;
                    _cashDrawer = false;
                    _receiptDesign = false;
                    _reports = false;
                    _profile = false;
                  });
                  if (wasElsewhere) _load();
                } else if (entry.$1 == 'Daily report') {
                  final today = BusinessDate.today();
                  final nextRange = ReportRange(today, today);
                  final needsLoad =
                      !_dailyReport ||
                      _range.start != nextRange.start ||
                      _range.end != nextRange.end;
                  setState(() {
                    _dailyReport = true;
                    _finance = false;
                    _financeCategories = false;
                    _wallet = false;
                    _history = false;
                    _inventory = false;
                    _suppliers = false;
                    _audit = false;
                    _cashDrawer = false;
                    _receiptDesign = false;
                    _reports = false;
                    _profile = false;
                    _period = ReportPeriod.day;
                    _range = nextRange;
                  });
                  if (needsLoad) _load();
                } else if (entry.$1 == 'Income & Expenses' &&
                    entry.$3 == null) {
                  final wasElsewhere =
                      !_finance ||
                      _financeCategories ||
                      _history ||
                      _inventory ||
                      _suppliers ||
                      _audit ||
                      _cashDrawer ||
                      _receiptDesign ||
                      _profile;
                  setState(() {
                    _dailyReport = false;
                    _finance = true;
                    _financeCategories = false;
                    _wallet = false;
                    _history = false;
                    _inventory = false;
                    _suppliers = false;
                    _audit = false;
                    _cashDrawer = false;
                    _receiptDesign = false;
                    _reports = false;
                    _profile = false;
                  });
                  if (wasElsewhere) _load();
                } else if (entry.$1 == 'Order History' && entry.$3 == null) {
                  final wasOpened = _historyOpened;
                  setState(() {
                    _dailyReport = false;
                    _finance = false;
                    _financeCategories = false;
                    _wallet = false;
                    _reports = false;
                    _inventory = false;
                    _suppliers = false;
                    _audit = false;
                    _cashDrawer = false;
                    _receiptDesign = false;
                    _profile = false;
                    _history = true;
                    _historyOpened = true;
                  });
                  if (wasOpened) _historyKey.currentState?.refresh();
                } else if (entry.$1 == 'Inventory & Menu' && entry.$3 == null) {
                  final wasOpened = _inventoryOpened;
                  setState(() {
                    _dailyReport = false;
                    _finance = false;
                    _financeCategories = false;
                    _wallet = false;
                    _reports = false;
                    _history = false;
                    _suppliers = false;
                    _audit = false;
                    _cashDrawer = false;
                    _receiptDesign = false;
                    _profile = false;
                    _inventory = true;
                    _inventoryOpened = true;
                    _inventoryStockValuation = false;
                  });
                  if (wasOpened) {
                    _inventoryKey.currentState?.closeStockValuation();
                    _inventoryKey.currentState?.refresh();
                  }
                } else if (entry.$1 == 'Stock valuation') {
                  setState(() {
                    _inventory = true;
                    _inventoryOpened = true;
                    _inventoryStockValuation = true;
                  });
                  _inventoryKey.currentState?.showStockValuation();
                } else if (entry.$1 == 'Suppliers' && entry.$3 == null) {
                  _openSuppliers();
                } else if (entry.$1 == 'Manage categories') {
                  setState(() {
                    _dailyReport = false;
                    _reports = false;
                    _finance = true;
                    _financeCategories = true;
                    _history = false;
                    _inventory = false;
                    _suppliers = false;
                    _audit = false;
                    _cashDrawer = false;
                    _receiptDesign = false;
                    _profile = false;
                  });
                  _financeCategoriesKey.currentState?.refresh();
                } else if (entry.$1 == 'Audit log') {
                  _showAuditLog();
                } else if (entry.$1 == 'Cash drawer') {
                  setState(() {
                    _dailyReport = false;
                    _reports = false;
                    _finance = false;
                    _financeCategories = false;
                    _wallet = false;
                    _history = false;
                    _inventory = false;
                    _suppliers = false;
                    _audit = false;
                    _cashDrawer = true;
                    _receiptDesign = false;
                    _cashDrawerOpened = true;
                  });
                } else if (entry.$1 == 'Receipt design') {
                  setState(() {
                    _dailyReport = false;
                    _reports = false;
                    _finance = false;
                    _financeCategories = false;
                    _wallet = false;
                    _history = false;
                    _inventory = false;
                    _suppliers = false;
                    _audit = false;
                    _cashDrawer = false;
                    _receiptDesign = true;
                    _profile = false;
                    _receiptDesignOpened = true;
                  });
                } else if (entry.$1 == 'Reports') {
                  final wasOpened = _reportsOpened;
                  setState(() {
                    _dailyReport = false;
                    _finance = false;
                    _financeCategories = false;
                    _wallet = false;
                    _history = false;
                    _inventory = false;
                    _suppliers = false;
                    _audit = false;
                    _cashDrawer = false;
                    _receiptDesign = false;
                    _profile = false;
                    _reports = true;
                    _reportsOpened = true;
                    _reportsSection = null;
                    _reportLowStockOnly = false;
                  });
                  _reportsKey.currentState?.setSection(null);
                  if (wasOpened) _reportsKey.currentState?.refresh();
                } else if (_reportSubItems.any((e) => e.$2 == entry.$1)) {
                  final key = _reportSubItems
                      .firstWhere((e) => e.$2 == entry.$1)
                      .$1;
                  setState(() {
                    _dailyReport = false;
                    _finance = false;
                    _financeCategories = false;
                    _wallet = false;
                    _history = false;
                    _inventory = false;
                    _suppliers = false;
                    _audit = false;
                    _cashDrawer = false;
                    _receiptDesign = false;
                    _profile = false;
                    _reports = true;
                    _reportsOpened = true;
                    _reportsSection = key;
                    _reportLowStockOnly = false;
                  });
                  _reportsKey.currentState?.setSection(key);
                } else if (entry.$1 == 'Business Profile & Reports') {
                  setState(() {
                    _dailyReport = false;
                    _finance = false;
                    _financeCategories = false;
                    _wallet = false;
                    _reports = false;
                    _history = false;
                    _inventory = false;
                    _suppliers = false;
                    _audit = false;
                    _cashDrawer = false;
                    _receiptDesign = false;
                    _profile = true;
                    _profileOpened = true;
                  });
                  _profileKey.currentState?.refresh();
                } else {
                  _open(entry.$3!);
                }
              },
              icon: Icon(entry.$2, size: 21),
              label: Text(
                entry.$1,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        )
        .toList();
    return compact
        ? Wrap(spacing: 8, runSpacing: 8, children: buttons)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: buttons,
          );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final palette = PosPalette.of(context);
      final wide = box.maxWidth >= 1100;
      final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
      return PopScope(
        canPop: _pageHistory.isEmpty,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_scaffoldKey.currentState?.isDrawerOpen == true) {
            _scaffoldKey.currentState?.closeDrawer();
          } else {
            _backToPreviousPage();
          }
        },
        child: Theme(
          data: AppTheme.adminControls(Theme.of(context)),
          child: Scaffold(
            key: _scaffoldKey,
            // Supplier and GRN report pages contain their own scrollable
            // panels. Keep those pages steady behind keyboard-driven dialogs;
            // resizing the IndexedStack can force the panels into tiny heights.
            resizeToAvoidBottomInset:
                !_suppliers && !(_reports && _reportsSection == 'grn'),
            appBar: AppBar(
              backgroundColor: _grnSelectorOpen
                  ? Color.lerp(palette.panel, Colors.black, .12)
                  : null,
              systemOverlayStyle: _grnSelectorOpen
                  ? SystemUiOverlayStyle(
                      statusBarColor: Color.lerp(
                        palette.panel,
                        Colors.black,
                        .12,
                      ),
                      statusBarIconBrightness: Brightness.dark,
                      statusBarBrightness: Brightness.light,
                    )
                  : null,
              leading: wide
                  ? IconButton(
                      tooltip: _navigationVisible
                          ? 'Hide navigation'
                          : 'Show navigation',
                      onPressed: () => setState(
                        () => _navigationVisible = !_navigationVisible,
                      ),
                      icon: Icon(
                        _navigationVisible
                            ? Icons.menu_open_rounded
                            : Icons.menu_rounded,
                      ),
                    )
                  : Builder(
                      builder: (context) => IconButton(
                        tooltip: 'Open navigation',
                        onPressed: () => Scaffold.of(context).openDrawer(),
                        icon: const Icon(Icons.menu_rounded),
                      ),
                    ),
              title: Row(
                children: [
                  if (!wide) ...[
                    const RestaurantLogo(size: 36),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(
                      _profile
                          ? 'ADMIN · PROFILE & REPORTS'
                          : _assets
                          ? 'ADMIN · ASSETS'
                          : _assetCategories
                          ? 'ADMIN · ASSET CATEGORIES'
                          : _dailyReport
                          ? 'ADMIN · DAILY REPORT'
                          : _receiptDesign
                          ? 'ADMIN · RECEIPT DESIGN'
                          : _reports
                          ? (_reportsSection != null
                                ? 'ADMIN · ${_reportLabel(_reportsSection!).toUpperCase()}'
                                : 'ADMIN REPORTS')
                          : _suppliers
                          ? 'ADMIN · SUPPLIERS'
                          : _inventory
                          ? 'ADMIN · INVENTORY & MENU'
                          : _cashDrawer
                          ? 'ADMIN · CASH DRAWER'
                          : _wallet
                          ? 'ADMIN · WALLET'
                          : _history
                          ? 'ADMIN · ORDER HISTORY'
                          : _financeCategories
                          ? 'FINANCE CATEGORIES'
                          : _finance
                          ? 'ADMIN · INCOME & EXPENSES'
                          : 'ADMIN DASHBOARD',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                PopupMenuButton<ThemeMode>(
                  tooltip: 'Appearance',
                  icon: const Icon(Icons.brightness_6_outlined),
                  onSelected: AppThemeMode.set,
                  itemBuilder: (context) => [
                    for (final mode in ThemeMode.values)
                      PopupMenuItem(
                        value: mode,
                        child: Row(
                          children: [
                            Icon(
                              mode == AppThemeMode.selected.value
                                  ? Icons.check_circle_outline
                                  : Icons.circle_outlined,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Text(switch (mode) {
                              ThemeMode.system => 'System',
                              ThemeMode.light => 'Light',
                              ThemeMode.dark => 'Dark',
                            }),
                          ],
                        ),
                      ),
                  ],
                ),
                IconButton(
                  tooltip: _profile
                      ? 'Reload profile'
                      : _dailyReport
                      ? 'Refresh daily report'
                      : _cashDrawer
                      ? 'Refresh cash drawer'
                      : _wallet
                      ? 'Refresh wallet'
                      : _receiptDesign
                      ? 'Reload receipt design'
                      : _reports
                      ? 'Refresh reports'
                      : _assets
                      ? 'Refresh assets'
                      : _assetCategories
                      ? 'Refresh asset categories'
                      : _suppliers
                      ? 'Refresh suppliers'
                      : _audit
                      ? 'Refresh audit log'
                      : _inventory
                      ? 'Refresh inventory'
                      : _history
                      ? 'Refresh orders'
                      : _financeCategories
                      ? 'Refresh categories'
                      : _finance
                      ? 'Refresh entries'
                      : 'Refresh dashboard',
                  onPressed: _profile
                      ? () => _profileKey.currentState?.refresh()
                      : _cashDrawer
                      ? () => _cashDrawerKey.currentState?.refresh()
                      : _wallet
                      ? () => _walletKey.currentState?.refresh()
                      : _receiptDesign
                      ? () => _receiptDesignKey.currentState?.refresh()
                      : _reports
                      ? () => _reportsKey.currentState?.refresh()
                      : _assets
                      ? () => _assetsKey.currentState?.refresh()
                      : _assetCategories
                      ? () => _assetCategoriesKey.currentState?.refresh()
                      : _suppliers
                      ? () => _suppliersKey.currentState?.refresh()
                      : _audit
                      ? () => _auditKey.currentState?.refresh()
                      : _inventory
                      ? () => _inventoryKey.currentState?.refresh()
                      : _history
                      ? () => _historyKey.currentState?.refresh()
                      : _financeCategories
                      ? () => _financeCategoriesKey.currentState?.refresh()
                      : _loading || _refreshing
                      ? null
                      : _load,
                  icon: const Icon(Icons.refresh),
                ),
                IconButton(
                  tooltip: 'Printer setup',
                  onPressed: () => showPrinterSetupDialog(context, _printer),
                  icon: const Icon(Icons.print_outlined),
                ),
                IconButton(
                  tooltip: 'Back to POS',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.point_of_sale_outlined),
                ),
                IconButton(
                  tooltip: 'Sign out',
                  onPressed: widget.onSignOut ?? _signOut,
                  icon: const Icon(Icons.logout_rounded),
                ),
              ],
            ),
            drawer: wide
                ? null
                : Drawer(
                    child: SafeArea(
                      child: Column(
                        children: [
                          const Padding(
                            padding: EdgeInsets.fromLTRB(24, 24, 24, 16),
                            child: Row(
                              children: [
                                RestaurantLogo(size: 38),
                                SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'THAL ARANA',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1.4,
                                        ),
                                      ),
                                      SizedBox(height: 3),
                                      Text(
                                        'ADMIN WORKSPACE',
                                        style: TextStyle(
                                          fontSize: 10,
                                          letterSpacing: 1,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1),
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.all(12),
                              children: [
                                _navigation(
                                  compact: false,
                                  closeOnSelect: true,
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1),
                          const Padding(
                            padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
                            child: SoftwareAttribution(
                              centered: true,
                              fontSize: 9,
                              maxLines: 2,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: TextButton.icon(
                              onPressed: () => Navigator.pop(context),
                              icon: const Icon(Icons.point_of_sale),
                              label: const Text('Return to POS'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wide)
                  Stack(
                    children: [
                      AnimatedSize(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? const Duration(milliseconds: 1)
                            : const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.centerLeft,
                        child: _navigationVisible
                            ? Container(
                                width: 218,
                                margin: const EdgeInsets.fromLTRB(
                                  12,
                                  12,
                                  0,
                                  12,
                                ),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: palette.panel,
                                  border: Border.all(color: palette.border),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Column(
                                  children: [
                                    // During text entry, reserve the reduced height
                                    // for navigation instead of overflowing the panel.
                                    if (!keyboardOpen) ...[
                                      const Padding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 24,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            RestaurantLogo(size: 36),
                                            SizedBox(height: 9),
                                            Text(
                                              'THAL ARANA',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: 1.5,
                                              ),
                                            ),
                                            SizedBox(height: 4),
                                            Text(
                                              'ADMIN WORKSPACE',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 10,
                                                letterSpacing: 1,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                    ],
                                    Expanded(
                                      child: ListView(
                                        padding: EdgeInsets.zero,
                                        children: [_navigation(compact: false)],
                                      ),
                                    ),
                                    if (!keyboardOpen) ...[
                                      const Divider(height: 32),
                                      const Padding(
                                        padding: EdgeInsets.only(bottom: 10),
                                        child: SoftwareAttribution(
                                          centered: true,
                                          fontSize: 9,
                                          maxLines: 2,
                                        ),
                                      ),
                                      TextButton.icon(
                                        onPressed: () => Navigator.pop(context),
                                        icon: const Icon(Icons.point_of_sale),
                                        label: const Text('Return to POS'),
                                      ),
                                    ],
                                  ],
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                      if (_grnSelectorOpen && _navigationVisible)
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () =>
                                _reportsKey.currentState?.closeGrnSelector(),
                            child: ColoredBox(
                              color: Colors.black.withValues(alpha: .12),
                            ),
                          ),
                        ),
                    ],
                  ),
                Expanded(
                  child: IndexedStack(
                    index: _financeCategories
                        ? 4
                        : _wallet
                        ? 12
                        : _profile
                        ? 8
                        : _reports
                        ? 9
                        : _assets
                        ? 10
                        : _assetCategories
                        ? 11
                        : _receiptDesign
                        ? 7
                        : _inventory
                        ? 2
                        : _suppliers
                        ? 3
                        : _audit
                        ? 5
                        : _cashDrawer
                        ? 6
                        : _history
                        ? 1
                        : 0,
                    sizing: StackFit.expand,
                    children: [
                      SingleChildScrollView(
                        key: PageStorageKey(
                          _dailyReport
                              ? 'admin-daily-report'
                              : _finance
                              ? 'admin-ledger'
                              : 'admin-dashboard',
                        ),
                        padding: EdgeInsets.all(wide ? 20 : 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              _dailyReport
                                  ? 'Daily business report'
                                  : _finance
                                  ? 'Income & Expenses'
                                  : 'Your restaurant, at a glance.',
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Thal Arana Restaurant  •  ${BusinessDate.iso(_dailyReport ? _range.start : BusinessDate.today())}',
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 14),
                            if (_dailyReport)
                              _DailyReportDateControls(
                                date: _range.start,
                                onChanged: (date) {
                                  setState(() {
                                    _period = ReportPeriod.day;
                                    _range = ReportRange(date, date);
                                  });
                                  _load();
                                },
                              )
                            else
                              BusinessDateControls(
                                period: _period,
                                range: _range,
                                onChanged: (period, range) {
                                  setState(() {
                                    _period = period;
                                    _range = range;
                                  });
                                  _load();
                                },
                              ),
                            const SizedBox(height: 16),
                            if (_loading && _report == null)
                              const Padding(
                                padding: EdgeInsets.all(56),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              )
                            else if (_error != null)
                              DashboardPanel(
                                child: Column(
                                  children: [
                                    const Icon(
                                      Icons.cloud_off_outlined,
                                      color: Colors.orangeAccent,
                                      size: 32,
                                    ),
                                    const SizedBox(height: 16),
                                    Text(_error!, textAlign: TextAlign.center),
                                    TextButton.icon(
                                      onPressed: _load,
                                      icon: const Icon(Icons.refresh),
                                      label: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              )
                            else if (_report != null)
                              if (_finance)
                                IncomeExpensesPanel(
                                  report: _report!,
                                  repository: widget.repository,
                                  onChanged: _load,
                                  hourly: _range.bucket == 'hour',
                                  monthly: _range.bucket == 'month',
                                  onManageCategories: () {
                                    setState(() => _financeCategories = true);
                                  },
                                )
                              else if (_dailyReport)
                                DailyReportPanel(
                                  date: _range.start,
                                  report: _report!,
                                  topProducts: _salesMovementError == null
                                      ? _itemMovement
                                            .where((item) => item.quantity > 0)
                                            .toList()
                                      : _topProducts,
                                )
                              else
                                AdminDashboard(
                                  report: _report!,
                                  monthly: _range.bucket == 'month',
                                  hourly: _range.bucket == 'hour',
                                  topProducts: _topProducts,
                                  topProductsError: _topProductsError,
                                  itemMovement: _itemMovement,
                                  categoryMovement: _categoryMovement,
                                  salesMovementError: _salesMovementError,
                                  onOpenSuppliers: () => _openSuppliers(),
                                  onOpenSupplier: (supplierId, purchaseDate) =>
                                      _openSuppliers(
                                        supplierId: supplierId,
                                        purchaseDate: purchaseDate,
                                      ),
                                  onOpenLowStock: () => _openDashboardReport(
                                    'inventory',
                                    lowStockOnly: true,
                                  ),
                                  onOpenExpiry: (days) =>
                                      showExpiryAlertsDialog(
                                        context,
                                        Supabase.instance.client,
                                        days: days,
                                      ),
                                  onOpenWastage: () =>
                                      _openDashboardReport('wastage'),
                                  onOpenValuation: () =>
                                      _openDashboardReport('inventory'),
                                  onOpenUnpaidBills: _openDashboardUnpaidBills,
                                  onOpenCashDrawer: _openDashboardCashDrawer,
                                  onOpenVoidsDiscounts:
                                      _openDashboardVoidsDiscounts,
                                  onOpenPendingHandovers: _openDashboardPending,
                                  onOpenCashierComparison: () =>
                                      _openDashboardReport(
                                        'cashier_comparison',
                                      ),
                                ),
                          ],
                        ),
                      ),
                      if (_historyOpened)
                        OrderHistoryPage(
                          key: _historyKey,
                          embedded: true,
                          repository: widget.historyRepository,
                          navigation: _pageNavigation(wide),
                        )
                      else
                        const SizedBox.shrink(),
                      if (_inventoryOpened)
                        InventoryPage(
                          key: _inventoryKey,
                          embedded: true,
                          repository: widget.inventoryRepository,
                          menuRepository: widget.menuRepository,
                          onViewAdjustments: () =>
                              _showAuditLog(stockOnly: true),
                          onStockValuationChanged: (isOpen) {
                            if (mounted) {
                              setState(() => _inventoryStockValuation = isOpen);
                            }
                          },
                          navigation: _pageNavigation(wide),
                        )
                      else
                        const SizedBox.shrink(),
                      if (_suppliersOpened)
                        SuppliersPage(
                          key: _suppliersKey,
                          embedded: true,
                          repository: widget.supplierRepository,
                          inventoryRepository: widget.inventoryRepository,
                          initialSupplierId: _initialSupplierId,
                          initialPurchaseDate: _initialSupplierPurchaseDate,
                          navigation: _pageNavigation(wide),
                        )
                      else
                        const SizedBox.shrink(),
                      FinanceCategoriesPage(
                        key: _financeCategoriesKey,
                        repository: widget.repository,
                        navigation: _pageNavigation(wide),
                      ),
                      if (_auditOpened)
                        AuditLogPage(
                          key: _auditKey,
                          embedded: true,
                          stockOnly: _auditStockOnly,
                          navigation: _pageNavigation(wide),
                        )
                      else
                        const SizedBox.shrink(),
                      if (_cashDrawerOpened)
                        CashDrawerPage(
                          key: _cashDrawerKey,
                          adminView: true,
                          embedded: true,
                          navigation: _pageNavigation(wide),
                        )
                      else
                        const SizedBox.shrink(),
                      if (_receiptDesignOpened)
                        ReceiptDesignPage(
                          key: _receiptDesignKey,
                          navigation: _pageNavigation(wide),
                        )
                      else
                        const SizedBox.shrink(),
                      if (_profileOpened)
                        AdminProfilePage(
                          key: _profileKey,
                          navigation: _pageNavigation(wide),
                        )
                      else
                        const SizedBox.shrink(),
                      if (_reportsOpened)
                        ReportsPage(
                          key: _reportsKey,
                          selectedSection: _reportsSection,
                          inventoryLowStockOnly: _reportLowStockOnly,
                          onSelectSection: (sec) {
                            setState(() {
                              _reportsSection = sec;
                              if (sec != 'grn') _grnSelectorOpen = false;
                            });
                          },
                          onGrnSelectorVisibilityChanged: (isOpen) {
                            if (_grnSelectorOpen != isOpen && mounted) {
                              setState(() {
                                _grnSelectorOpen = isOpen;
                              });
                            }
                          },
                          navigation: _pageNavigation(wide),
                        )
                      else
                        const SizedBox.shrink(),
                      if (_assetsOpened)
                        AssetsPage(
                          key: _assetsKey,
                          repository: AssetRepository(Supabase.instance.client),
                          navigation: _pageNavigation(wide),
                        )
                      else
                        const SizedBox.shrink(),
                      if (_assetCategoriesOpened)
                        AssetCategoriesPage(
                          key: _assetCategoriesKey,
                          repository: AssetRepository(Supabase.instance.client),
                          navigation: _pageNavigation(wide),
                        )
                      else
                        const SizedBox.shrink(),
                      if (_walletOpened)
                        WalletPage(
                          key: _walletKey,
                          navigation: _pageNavigation(wide),
                        )
                      else
                        const SizedBox.shrink(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _DailyReportDateControls extends StatelessWidget {
  const _DailyReportDateControls({required this.date, required this.onChanged});

  final DateTime date;
  final ValueChanged<DateTime> onChanged;

  Future<void> _pick(BuildContext context) async {
    final selected = await showPosDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2000),
      lastDate: BusinessDate.today(),
      helpText: 'Choose a daily report',
    );
    if (context.mounted && selected != null) {
      onChanged(BusinessDate.date(selected));
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = BusinessDate.today();
    return DashboardPanel(
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Report business day',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 4),
              Text(
                'Sales, income and expenses recorded for one day',
                style: TextStyle(
                  fontSize: 11,
                  color: PosPalette.of(context).muted,
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                tooltip: 'Previous day',
                onPressed: date.isAfter(DateTime.utc(2000))
                    ? () => onChanged(date.subtract(const Duration(days: 1)))
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              OutlinedButton.icon(
                onPressed: () => _pick(context),
                icon: const Icon(Icons.calendar_month_outlined),
                label: Text(BusinessDate.iso(date)),
              ),
              IconButton(
                tooltip: 'Next day',
                onPressed: date.isBefore(today)
                    ? () => onChanged(date.add(const Duration(days: 1)))
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
              FilledButton.tonalIcon(
                onPressed: date == today ? null : () => onChanged(today),
                icon: const Icon(Icons.today_outlined),
                label: const Text('Today'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
