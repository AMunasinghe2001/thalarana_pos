import 'package:flutter/material.dart';
import '../../../core/widgets/pos_dialog.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/data/app_data_sync.dart';
import '../../../core/widgets/admin_passcode_dialog.dart';
import '../../../core/widgets/clearable_search_field.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cents_input_formatter.dart';
import '../../../core/widgets/pos_select_field.dart';
import '../../accounts/data/business_report.dart';
import '../../accounts/presentation/business_date_controls.dart';
import '../../inventory/data/inventory_repository.dart';
import '../../pos/data/models/menu_models.dart';
import '../data/supplier_repository.dart';
import '../data/grn_repository.dart';
import 'supplier_activity_analysis.dart';

enum _SupplierHistoryView { purchases, returns }

class SuppliersPage extends StatefulWidget {
  const SuppliersPage({
    super.key,
    this.embedded = false,
    this.navigation,
    this.repository,
    this.inventoryRepository,
    this.initialSupplierId,
    this.initialPurchaseDate,
  });

  final bool embedded;
  final Widget? navigation;
  final SupplierRepository? repository;
  final InventoryRepository? inventoryRepository;
  final String? initialSupplierId;
  final DateTime? initialPurchaseDate;

  @override
  State<SuppliersPage> createState() => SuppliersPageState();
}

class SuppliersPageState extends State<SuppliersPage> {
  late final SupplierRepository _repository =
      widget.repository ?? SupplierRepository(Supabase.instance.client);
  late final InventoryRepository _inventoryRepository =
      widget.inventoryRepository ??
      InventoryRepository(Supabase.instance.client);
  late final GrnRepository _grnRepository = GrnRepository(
    Supabase.instance.client,
  );
  late final AppAutoRefresh _autoRefresh;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _purchases = [];
  List<Map<String, dynamic>> _returns = [];
  String? _selectedId;
  bool _loading = true, _loadingPurchases = false, _refreshing = false;
  bool _hasLoadedSuppliers = false;
  bool _hasLoadedPurchases = false;
  String? _error, _purchaseError;
  int _request = 0;
  _SupplierHistoryView _historyView = _SupplierHistoryView.purchases;
  ReportPeriod _purchasePeriod = ReportPeriod.day;
  ReportRange _purchaseRange = ReportRange.forPeriod(
    ReportPeriod.day,
    BusinessDate.today(),
  );

  @override
  void initState() {
    super.initState();
    _expandPurchaseRangeFor(widget.initialPurchaseDate);
    _autoRefresh = AppAutoRefresh(
      areas: {AppDataArea.suppliers},
      refresh: refresh,
      canRefresh: () => mounted,
      canPoll: () => mounted && !_loading && !_loadingPurchases && !_refreshing,
    );
    _load(selectId: widget.initialSupplierId);
  }

  void _expandPurchaseRangeFor(DateTime? includeDate) {
    if (includeDate == null) return;
    final day = BusinessDate.date(includeDate);
    if (day.isBefore(_purchaseRange.start)) {
      _purchasePeriod = ReportPeriod.custom;
      _purchaseRange = ReportRange(day, _purchaseRange.end);
    }
  }

  void selectSupplier(String supplierId, {DateTime? includeDate}) {
    if (!mounted) return;
    setState(() {
      _historyView = _SupplierHistoryView.purchases;
      _expandPurchaseRangeFor(includeDate);
    });
    if (_hasLoadedSuppliers && _suppliers.any((s) => s['id'] == supplierId)) {
      setState(() => _selectedId = supplierId);
      _loadPurchases(supplierId);
    } else {
      _refreshing = false;
      _load(keepSelection: true, selectId: supplierId);
    }
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void refresh() {
    if (mounted && !_loading) _load(keepSelection: true);
  }

  Future<void> _load({bool keepSelection = true, String? selectId}) async {
    if (_refreshing) return;
    _refreshing = true;
    final request = ++_request;
    setState(() {
      _loading = !_hasLoadedSuppliers;
      if (!_hasLoadedSuppliers) _error = null;
    });
    try {
      final rows = await _repository.fetchSuppliers();
      if (!mounted || request != _request) return;
      final requestedId = selectId ?? _selectedId;
      final selected =
          (keepSelection || selectId != null) &&
              rows.any((r) => r['id'] == requestedId)
          ? requestedId
          : (rows.isEmpty ? null : rows.first['id'] as String);
      setState(() {
        _suppliers = rows;
        _selectedId = selected;
        _hasLoadedSuppliers = true;
        _error = null;
      });
      if (selected == null) {
        setState(() {
          _purchases = [];
          _returns = [];
          _hasLoadedPurchases = false;
        });
      } else {
        await _loadPurchases(
          selected,
          request: request,
          preserveExisting:
              keepSelection && selectId == null && selected == requestedId,
        );
      }
    } catch (error) {
      if (mounted && request == _request) {
        setState(() {
          if (!_hasLoadedSuppliers) _error = _setupError(error);
        });
      }
    } finally {
      if (mounted && request == _request) {
        setState(() {
          _loading = false;
          _refreshing = false;
        });
      } else {
        _refreshing = false;
      }
    }
  }

  String _setupError(Object error) => error.toString().contains('PGRST202')
      ? 'Supplier database setup is missing. Run supabase/suppliers.sql in Supabase.'
      : 'Could not load suppliers: $error';

  Future<void> _loadPurchases(
    String supplierId, {
    int? request,
    bool preserveExisting = false,
  }) async {
    final currentRequest = request ?? ++_request;
    setState(() {
      _loadingPurchases = !preserveExisting || !_hasLoadedPurchases;
      _purchaseError = null;
      if (!preserveExisting) {
        _purchases = [];
        _returns = [];
        _hasLoadedPurchases = false;
      }
    });
    try {
      final results = await Future.wait([
        _repository.fetchPurchases(supplierId, range: _purchaseRange),
        _repository.fetchReturns(supplierId, range: _purchaseRange),
      ]);
      if (!mounted || currentRequest != _request || supplierId != _selectedId) {
        return;
      }
      setState(() {
        _purchases = results[0];
        _returns = results[1];
        _hasLoadedPurchases = true;
      });
    } catch (error) {
      if (mounted && currentRequest == _request) {
        setState(() => _purchaseError = _setupError(error));
      }
    } finally {
      if (mounted && currentRequest == _request) {
        setState(() => _loadingPurchases = false);
      }
    }
  }

  void _selectSupplier(String id) {
    if (_selectedId == id) return;
    setState(() {
      _selectedId = id;
      _purchases = [];
      _returns = [];
      _hasLoadedPurchases = false;
    });
    _loadPurchases(id);
  }

  void _setPurchaseRange(ReportPeriod period, ReportRange range) {
    setState(() {
      _purchasePeriod = period;
      _purchaseRange = range;
    });
    final supplierId = _selectedId;
    if (supplierId != null) {
      _loadPurchases(supplierId, preserveExisting: true);
    }
  }

  Map<String, dynamic>? get _selected =>
      _suppliers.where((supplier) => supplier['id'] == _selectedId).firstOrNull;

  bool _isInPurchaseRange(dynamic rawDate) {
    final parsed = DateTime.tryParse(rawDate?.toString() ?? '');
    if (parsed == null) return false;
    final day = BusinessDate.date(parsed);
    return !day.isBefore(_purchaseRange.start) &&
        !day.isAfter(_purchaseRange.end);
  }

  List<Map<String, dynamic>> get _purchasesInRange => _purchases
      .where((purchase) => _isInPurchaseRange(purchase['purchase_date']))
      .toList();

  int get _purchasedInRangeCents => _purchasesInRange.fold<int>(
    0,
    (sum, purchase) => sum + (purchase['total_cents'] as num).toInt(),
  );

  int get _paidInRangeCents => _purchases.fold<int>(0, (sum, purchase) {
    final payments = (purchase['payments'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    return sum +
        payments.fold<int>(
          0,
          (paid, payment) => paid + (payment['amount_cents'] as num).toInt(),
        );
  });

  int get _returnedInRangeCents => _returns.fold<int>(
    0,
    (sum, supplierReturn) =>
        sum + (supplierReturn['total_cents'] as num? ?? 0).toInt(),
  );

  int get _appliedReturnCents => _returns.fold<int>(
    0,
    (sum, supplierReturn) =>
        sum + (supplierReturn['applied_cents'] as num? ?? 0).toInt(),
  );

  int get _pendingReturnCents => _returns.fold<int>(
    0,
    (sum, supplierReturn) =>
        sum + (supplierReturn['remaining_cents'] as num? ?? 0).toInt(),
  );

  int get _outstandingOnShownInvoicesCents {
    final balance = _purchases.fold<int>(
      0,
      (sum, purchase) => sum + (purchase['balance_cents'] as num).toInt(),
    );
    return balance < 0 ? 0 : balance;
  }

  Future<void> _editSupplier([Map<String, dynamic>? supplier]) async {
    final savedId = await showPosDialog<String>(
      context: context,
      builder: (_) =>
          SupplierProfileDialog(repository: _repository, supplier: supplier),
    );
    if (savedId != null && mounted) {
      await _load(keepSelection: true, selectId: savedId);
    }
  }

  Future<void> _addPurchase() async {
    final supplier = _selected;
    if (supplier == null || supplier['is_active'] != true) return;
    late final List<MenuItem> trackedItems;
    late final List<Map<String, dynamic>> pendingReturnItems;
    try {
      final results = await Future.wait<Object>([
        _inventoryRepository.fetchItems(),
        _repository.fetchPendingReturnItems(supplier['id'] as String),
      ]);
      trackedItems = (results[0] as List<MenuItem>)
          .where((item) => item.tracksStockDirectly)
          .toList(growable: false);
      pendingReturnItems = results[1] as List<Map<String, dynamic>>;
    } catch (error) {
      if (mounted) {
        _message(
          'Purchase form setup could not be loaded: $error',
          error: true,
        );
      }
      return;
    }
    if (!mounted) return;
    final purchase = await showPosDialog<_PurchaseDraft>(
      context: context,
      builder: (_) => SupplierPurchaseDialog(
        trackedItems: trackedItems,
        pendingReturnItems: pendingReturnItems,
      ),
    );
    if (purchase == null || !mounted) return;
    try {
      final purchaseId = await _repository.recordPurchase(
        clientPurchaseId: purchase.clientPurchaseId,
        supplierId: supplier['id'] as String,
        purchaseDate: purchase.date,
        invoiceReference: purchase.invoice,
        note: purchase.note,
        lines: purchase.lines,
      );
      await _grnRepository.completeReceipt(
        purchaseId: purchaseId,
        poNumber: purchase.poNumber,
        receiverName: purchase.receiverName,
        qualityNote: purchase.qualityNote,
        lines: purchase.lines,
      );
      if (mounted) {
        await _load(keepSelection: true);
        _message(
          'GRN saved and verified quantities were added to tracked stock.',
        );
      }
    } catch (error) {
      if (mounted) _message('Purchase could not be saved: $error', error: true);
    }
  }

  Future<void> _payPurchase(Map<String, dynamic> purchase) async {
    final payment = await showPosDialog<_SupplierPaymentDraft>(
      context: context,
      builder: (_) => SupplierPaymentDialog(
        outstandingCents: (purchase['balance_cents'] as num).toInt(),
      ),
    );
    if (payment == null || !mounted) return;
    try {
      final saved = await runAdminWriteWithPinRetry(
        context,
        () => _repository.recordPayment(
          purchaseId: purchase['id'] as String,
          amountCents: payment.cents,
          paymentMethod: payment.method,
          paymentDate: payment.date,
          note: payment.note,
        ),
      );
      if (!saved) return;
      if (mounted && _selectedId != null) {
        await _load(keepSelection: true);
        _message('Payment recorded and added to Income & Expenses.');
      }
    } catch (error) {
      if (mounted) _message('Payment could not be saved: $error', error: true);
    }
  }

  Future<void> _addReturn() async {
    final supplier = _selected;
    if (supplier == null) return;
    late final List<Map<String, dynamic>> stock;
    try {
      stock = await _repository.fetchReturnableStock(supplier['id'] as String);
    } catch (error) {
      if (mounted) {
        _message('Supplier stock could not be loaded: $error', error: true);
      }
      return;
    }
    if (!mounted) return;
    if (stock.isEmpty) {
      _message('This supplier has no tracked stock available to return.');
      return;
    }
    final supplierReturn = await showPosDialog<_SupplierReturnDraft>(
      context: context,
      builder: (_) => SupplierStockReturnDialog(items: stock),
    );
    if (supplierReturn == null || !mounted) return;
    try {
      await _repository.recordStockReturn(
        clientReturnId: supplierReturn.clientReturnId,
        supplierId: supplier['id'] as String,
        returnDate: supplierReturn.date,
        note: supplierReturn.note,
        lines: supplierReturn.lines,
      );
      if (mounted) {
        await _load(keepSelection: true);
        setState(() => _historyView = _SupplierHistoryView.returns);
        _message(
          'Supplier return saved, deducted from the selected price batch, and held as credit for the next matching-item purchase.',
        );
      }
    } catch (error) {
      if (mounted) {
        _message('Supplier return could not be saved: $error', error: true);
      }
    }
  }

  void _message(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? Colors.red.shade800 : null,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  String _money(dynamic cents) {
    final amount = cents is num ? cents.toInt() : 0;
    return 'Rs. ${amount ~/ 100}.${amount.remainder(100).abs().toString().padLeft(2, '0')}';
  }

  String _supplierBalance(dynamic cents) {
    final amount = cents is num ? cents.toInt() : 0;
    return amount < 0 ? 'Credit ${_money(amount.abs())}' : _money(amount);
  }

  String _date(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return 'Date unavailable';
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 850;
        final filtered = _suppliers.where((supplier) {
          final text =
              '${supplier['name']} ${supplier['contact_name']} ${supplier['phone']}'
                  .toLowerCase();
          return text.contains(_search.text.trim().toLowerCase());
        }).toList();
        final header = _header();
        final listPanel = _supplierList(filtered, wide: wide);
        final compactDetail = constraints.maxHeight < 820;
        // The keyboard shrinks the admin page behind modal forms. Keep the
        // selected supplier panel out of that tiny background viewport so
        // purchase cards cannot be laid out at only a few pixels high.
        final detail = _selected == null
            ? _emptyDetail()
            : _supplierDetail(_selected!, compact: compactDetail);

        return Padding(
          padding: EdgeInsets.all(wide ? 20 : 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.navigation != null) ...[
                widget.navigation!,
                const SizedBox(height: 16),
              ],
              header,
              const SizedBox(height: 14),
              BusinessDateControls(
                period: _purchasePeriod,
                range: _purchaseRange,
                onChanged: _setPurchaseRange,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                _errorPanel(_error!),
              ],
              const SizedBox(height: 14),
              if (_loading && _suppliers.isEmpty)
                const Expanded(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (wide)
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 270, child: listPanel),
                      const SizedBox(width: 12),
                      Expanded(child: detail),
                    ],
                  ),
                )
              else
                Expanded(
                  child: Column(
                    children: [
                      SizedBox(height: 220, child: listPanel),
                      const SizedBox(height: 12),
                      Expanded(child: detail),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );

  Widget _header() => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    runSpacing: 10,
    children: [
      const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Suppliers',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 4),
          Text(
            'Supplier profiles, purchase history and amounts payable',
            style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
          ),
        ],
      ),
      FilledButton.icon(
        onPressed: () => _editSupplier(),
        icon: const Icon(Icons.person_add_alt_1_outlined),
        label: const Text('New supplier'),
      ),
    ],
  );

  Widget _supplierList(
    List<Map<String, dynamic>> rows, {
    required bool wide,
  }) => Container(
    decoration: _panelDecoration(),
    padding: const EdgeInsets.all(12),
    child: Column(
      children: [
        ClearableSearchField(
          controller: _search,
          focusNode: _searchFocus,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'Search suppliers',
            prefixIcon: Icon(Icons.search),
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    _suppliers.isEmpty ? 'No suppliers yet' : 'No matches',
                    style: const TextStyle(color: Color(0xFF99A69B)),
                  ),
                )
              : ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 5),
                  itemBuilder: (context, index) {
                    final supplier = rows[index];
                    final selected = supplier['id'] == _selectedId;
                    return Material(
                      color: selected
                          ? AppTheme.posGreen.withValues(alpha: .12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _selectSupplier(supplier['id'] as String),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 19,
                                backgroundColor: AppTheme.posGreen.withValues(
                                  alpha: .12,
                                ),
                                child: Text(
                                  (supplier['name'] as String).trim().isEmpty
                                      ? '?'
                                      : (supplier['name'] as String)
                                            .trim()[0]
                                            .toUpperCase(),
                                  style: const TextStyle(
                                    color: AppTheme.posGreen,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      supplier['name'] as String,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      _supplierBalance(
                                        supplier['balance_cents'],
                                      ),
                                      style: TextStyle(
                                        color:
                                            (supplier['balance_cents'] as num)
                                                    .toInt() >
                                                0
                                            ? Colors.orangeAccent
                                            : const Color(0xFF99A69B),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (supplier['is_active'] != true)
                                const Icon(
                                  Icons.pause_circle_outline,
                                  size: 18,
                                  color: Color(0xFF99A69B),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    ),
  );

  Widget _emptyDetail() => Container(
    decoration: _panelDecoration(),
    alignment: Alignment.center,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.storefront_outlined,
          size: 42,
          color: Color(0xFF99A69B),
        ),
        const SizedBox(height: 10),
        Text(
          _suppliers.isEmpty
              ? 'Add your first supplier profile'
              : 'Select a supplier to view account details',
        ),
        if (_suppliers.isEmpty) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _editSupplier(),
            icon: const Icon(Icons.add),
            label: const Text('New supplier'),
          ),
        ],
      ],
    ),
  );

  Widget _supplierDetail(
    Map<String, dynamic> supplier, {
    required bool compact,
  }) => Container(
    decoration: _panelDecoration(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            compact ? 12 : 18,
            14,
            compact ? 8 : 12,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      supplier['name'] as String,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      [
                            supplier['contact_name'],
                            supplier['phone'],
                            supplier['email'],
                          ]
                          .whereType<String>()
                          .where((v) => v.trim().isNotEmpty)
                          .join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF99A69B),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Edit supplier',
                onPressed: () => _editSupplier(supplier),
                icon: const Icon(Icons.edit_outlined),
              ),
              PopupMenuButton<String>(
                tooltip: 'Supplier status',
                onSelected: (value) async {
                  try {
                    await _repository.setSupplierActive(
                      supplier['id'] as String,
                      value == 'activate',
                    );
                    if (mounted) await _load(keepSelection: true);
                  } catch (error) {
                    if (mounted) {
                      _message(
                        'Could not update supplier: $error',
                        error: true,
                      );
                    }
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: supplier['is_active'] == true
                        ? 'deactivate'
                        : 'activate',
                    child: Text(
                      supplier['is_active'] == true
                          ? 'Mark inactive'
                          : 'Reactivate supplier',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if ((supplier['address'] as String? ?? '').trim().isNotEmpty ||
            (supplier['note'] as String? ?? '').trim().isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(18, 0, 18, compact ? 6 : 12),
            child: Text(
              [supplier['address'], supplier['note']]
                  .whereType<String>()
                  .where((v) => v.trim().isNotEmpty)
                  .join(' · '),
              maxLines: compact ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFBAC5BC), fontSize: 12),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!compact)
                Text(
                  'Summary · ${BusinessDate.iso(_purchaseRange.start)} → ${BusinessDate.iso(_purchaseRange.end)}',
                  style: const TextStyle(
                    color: Color(0xFF99A69B),
                    fontSize: 11,
                  ),
                ),
              if (!compact) const SizedBox(height: 8),
              Wrap(
                spacing: 9,
                runSpacing: 9,
                children: _historyView == _SupplierHistoryView.purchases
                    ? [
                        _metric(
                          'Purchases in period',
                          '${_purchasesInRange.length}',
                          AppTheme.posGreen,
                          compact: compact,
                        ),
                        _metric(
                          'Invoiced in period',
                          _money(_purchasedInRangeCents),
                          const Color(0xFF41C8FF),
                          compact: compact,
                        ),
                        _metric(
                          'Paid in period',
                          _money(_paidInRangeCents),
                          AppTheme.posGreen,
                          compact: compact,
                        ),
                        _metric(
                          'Still due (shown invoices)',
                          _money(_outstandingOnShownInvoicesCents.abs()),
                          Colors.orangeAccent,
                          compact: compact,
                        ),
                      ]
                    : [
                        _metric(
                          'Returned in period',
                          _money(_returnedInRangeCents),
                          Colors.orangeAccent,
                          compact: compact,
                        ),
                        _metric(
                          'Applied to supplier bills',
                          _money(_appliedReturnCents),
                          AppTheme.posGreen,
                          compact: compact,
                        ),
                        _metric(
                          'Pending for next purchase',
                          _money(_pendingReturnCents),
                          Colors.orangeAccent,
                          compact: compact,
                        ),
                      ],
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, compact ? 8 : 14, 16, 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final actions = Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _loadingPurchases
                        ? null
                        : () => showPosDialog<void>(
                            context: context,
                            builder: (_) => SupplierActivityAnalysisDialog(
                              supplierName: supplier['name'] as String,
                              range: _purchaseRange,
                              purchases: _purchases,
                              returns: _returns,
                            ),
                          ),
                    icon: const Icon(Icons.analytics_outlined, size: 18),
                    label: const Text('View analysis'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  if (_historyView == _SupplierHistoryView.returns)
                    FilledButton.icon(
                      onPressed: supplier['is_active'] == true
                          ? _addReturn
                          : null,
                      icon: const Icon(Icons.keyboard_return, size: 18),
                      label: const Text('Return goods'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        visualDensity: VisualDensity.compact,
                      ),
                    )
                  else
                    FilledButton.icon(
                      onPressed: supplier['is_active'] == true
                          ? _addPurchase
                          : null,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Record purchase'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ],
              );
              final selector = SegmentedButton<_SupplierHistoryView>(
                segments: const [
                  ButtonSegment(
                    value: _SupplierHistoryView.purchases,
                    icon: Icon(Icons.inventory_2_outlined),
                    label: Text('Purchased stock'),
                  ),
                  ButtonSegment(
                    value: _SupplierHistoryView.returns,
                    icon: Icon(Icons.keyboard_return),
                    label: Text('Returned stock'),
                  ),
                ],
                selected: {_historyView},
                onSelectionChanged: (selection) =>
                    setState(() => _historyView = selection.first),
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 10),
                  ),
                ),
              );
              if (constraints.maxWidth >= 900) {
                return FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [actions, const SizedBox(width: 10), selector],
                  ),
                );
              }
              return Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [actions, selector],
              );
            },
          ),
        ),
        if (!compact)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              _historyView == _SupplierHistoryView.purchases
                  ? 'Purchased stock, invoices, payments and outstanding balances.'
                  : 'Returns are linked to the selected old/new purchase batch. Credit waits for the next purchase of the same item.',
              style: const TextStyle(color: Color(0xFF99A69B), fontSize: 12),
            ),
          ),
        if (_purchaseError != null && _purchases.isEmpty && _returns.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: _errorPanel(_purchaseError!),
          )
        else if (_loadingPurchases && _purchases.isEmpty && _returns.isEmpty)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (_historyView == _SupplierHistoryView.purchases &&
            _purchases.isEmpty)
          const Expanded(
            child: Center(
              child: Text(
                'No purchases recorded for this supplier yet.',
                style: TextStyle(color: Color(0xFF99A69B)),
              ),
            ),
          )
        else if (_historyView == _SupplierHistoryView.returns &&
            _returns.isEmpty)
          const Expanded(
            child: Center(
              child: Text(
                'No goods have been returned to this supplier in this period.',
                style: TextStyle(color: Color(0xFF99A69B)),
              ),
            ),
          )
        else ...[
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              itemCount: _historyView == _SupplierHistoryView.purchases
                  ? _purchases.length
                  : _returns.length,
              separatorBuilder: (_, _) => const SizedBox(height: 7),
              itemBuilder: (context, index) =>
                  _historyView == _SupplierHistoryView.purchases
                  ? _purchaseCard(_purchases[index])
                  : _returnCard(_returns[index]),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _purchaseCard(Map<String, dynamic> purchase) {
    final lines = (purchase['lines'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    final payments = (purchase['payments'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    final balance = (purchase['balance_cents'] as num).toInt();
    return Card(
      margin: EdgeInsets.zero,
      color: PosPalette.of(context).panel,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: PosPalette.of(context).border),
      ),
      child: ExpansionTile(
        title: Text(
          'Purchase #${purchase['purchase_number']}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${_date(purchase['purchase_date'])}${(purchase['supplier_invoice'] as String? ?? '').isEmpty ? '' : ' · Invoice ${purchase['supplier_invoice']}'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 132,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _money(purchase['total_cents']),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    balance < 0
                        ? 'Credit ${_money(balance.abs())}'
                        : 'Due ${_money(balance)}',
                    style: TextStyle(
                      fontSize: 11,
                      color: balance > 0
                          ? Colors.orangeAccent
                          : AppTheme.posGreen,
                    ),
                  ),
                ],
              ),
            ),
            if (balance > 0) ...[
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: () => _payPurchase(purchase),
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: const Text('Pay'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(90, 42),
                ),
              ),
            ],
            const SizedBox(width: 8),
            const Icon(Icons.expand_more),
          ],
        ),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
        children: [
          for (final line in lines) _purchaseLine(line),
          const Divider(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Paid ${_money(purchase['paid_cents'])} · Outstanding ${_money(balance)}',
                ),
              ),
            ],
          ),
          if ((purchase['note'] as String? ?? '').trim().isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Note: ${purchase['note']}',
                  style: const TextStyle(color: Color(0xFF99A69B)),
                ),
              ),
            ),
          if (payments.isNotEmpty) ...[
            const Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text(
                  'Payments',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            for (final payment in payments)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${_date(payment['payment_date'])} · ${_paymentMethod(payment['payment_method'] as String)} · ${_money(payment['amount_cents'])}${(payment['note'] as String? ?? '').isEmpty ? '' : ' · ${payment['note']}'}',
                    style: const TextStyle(
                      color: Color(0xFF99A69B),
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _returnCard(Map<String, dynamic> supplierReturn) {
    final lines = (supplierReturn['lines'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    final applications = (supplierReturn['applications'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    final applied = (supplierReturn['applied_cents'] as num? ?? 0).toInt();
    final remaining = (supplierReturn['remaining_cents'] as num? ?? 0).toInt();
    return Card(
      margin: EdgeInsets.zero,
      color: PosPalette.of(context).panel,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: PosPalette.of(context).border),
      ),
      child: ExpansionTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0x3328C77B),
          child: Icon(Icons.keyboard_return, color: AppTheme.posGreen),
        ),
        title: Text(
          'Return #${supplierReturn['return_number']}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${_date(supplierReturn['return_date'])}${supplierReturn['purchase_number'] == null ? ' · Price-batch stock return' : ' · Purchase #${supplierReturn['purchase_number']}'}',
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _money(supplierReturn['total_cents']),
              style: const TextStyle(
                color: Colors.orangeAccent,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              remaining > 0 ? 'Pending ${_money(remaining)}' : 'Fully applied',
              style: TextStyle(
                color: remaining > 0 ? Colors.orangeAccent : AppTheme.posGreen,
                fontSize: 11,
              ),
            ),
          ],
        ),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(line['item_name'] as String? ?? 'Inventory item'),
                        Text(
                          '${line['quantity']} ${_purchaseUnitLabel(line['purchase_unit'] as String?)} · −${line['stock_units']} stock units',
                          style: const TextStyle(
                            color: Color(0xFF99A69B),
                            fontSize: 11,
                          ),
                        ),
                        if (line['stock_source'] == 'selected purchase batch')
                          Text(
                            'From purchase #${line['source_purchase_number']} · ${_date(line['source_purchase_date'])} · Selling price ${_money(line['source_selling_price_cents'])}',
                            style: const TextStyle(
                              color: AppTheme.posGreen,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          )
                        else if (line['stock_source'] == 'legacy pooled')
                          Text(
                            line['stock_before'] != null &&
                                    line['stock_after'] != null
                                ? 'Pooled current stock: ${line['stock_before']} → ${line['stock_after']}'
                                : 'Pooled current stock (not linked to a delivery)',
                            style: const TextStyle(
                              color: AppTheme.posGreen,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    _money(line['subtotal_cents']),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          const Divider(height: 20),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Applied ${_money(applied)} · Pending for next stock ${_money(remaining)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          for (final application in applications)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  'Applied ${_money(application['amount_cents'])} to Purchase #${application['purchase_number']} on ${_date(application['purchase_date'])}',
                  style: const TextStyle(
                    color: AppTheme.posGreen,
                    fontSize: 11,
                  ),
                ),
              ),
            ),
          if ((supplierReturn['note'] as String? ?? '').trim().isNotEmpty) ...[
            const Divider(height: 20),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Reason: ${supplierReturn['note']}',
                style: const TextStyle(color: Color(0xFF99A69B)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _purchaseLine(Map<String, dynamic> line) {
    final unit = line['purchase_unit'] as String?;
    final stockUnits = (line['stock_units'] as num?)?.toInt();
    final unitsInside = (line['units_per_purchase_unit'] as num?)?.toInt();
    final innerPackages = (line['inner_units_per_purchase_unit'] as num?)
        ?.toInt();
    final basePerInner = (line['base_units_per_inner_unit'] as num?)?.toInt();
    final freeStockUnits = (line['free_stock_units'] as num?)?.toInt() ?? 0;
    final paidStockUnits = stockUnits == null
        ? null
        : stockUnits - freeStockUnits;
    final conversion = stockUnits == null || unitsInside == null
        ? null
        : innerPackages != null && basePerInner != null
        ? '${line['quantity']} ${_purchaseUnitLabel(unit)} × $innerPackages packs × $basePerInner = +$paidStockUnits paid${freeStockUnits > 0 ? ' + $freeStockUnits free' : ''} = +$stockUnits stock'
        : '${line['quantity']} ${_purchaseUnitLabel(unit)} × $unitsInside = +$paidStockUnits paid${freeStockUnits > 0 ? ' + $freeStockUnits free' : ''} = +$stockUnits stock';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line['description'] as String),
                if (conversion != null)
                  Text(
                    conversion,
                    style: const TextStyle(
                      color: Color(0xFF99A69B),
                      fontSize: 11,
                    ),
                  ),
              ],
            ),
          ),
          Text('${line['quantity']} × ${_money(line['unit_cost_cents'])}  '),
          Text(
            _money(line['subtotal_cents']),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  String _purchaseUnitLabel(String? unit) => switch (unit) {
    'pack' => 'packs',
    'case' => 'cases',
    'carton' => 'cartons',
    'crate' => 'crates',
    _ => 'units',
  };

  String _paymentMethod(String method) => switch (method) {
    'bank_transfer' => 'Bank transfer',
    'card' => 'Card',
    'cash_drawer' => 'Cash - Cash drawer',
    _ => 'Cash',
  };

  Widget _metric(
    String label,
    String value,
    Color color, {
    bool compact = false,
  }) => Container(
    constraints: BoxConstraints(minWidth: compact ? 112 : 125),
    padding: EdgeInsets.symmetric(horizontal: 12, vertical: compact ? 7 : 10),
    decoration: BoxDecoration(
      color: PosPalette.of(context).panel,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: PosPalette.of(context).border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 11),
        ),
        SizedBox(height: compact ? 2 : 4),
        Text(
          value,
          style: TextStyle(color: color, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );

  BoxDecoration _panelDecoration() => BoxDecoration(
    color: PosPalette.of(context).panel,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: PosPalette.of(context).border),
  );

  Widget _errorPanel(String message) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.red.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Colors.redAccent.withValues(alpha: .3)),
    ),
    child: Text(message, style: const TextStyle(color: Color(0xFFFFB4A9))),
  );
}

class SupplierProfileDialog extends StatefulWidget {
  const SupplierProfileDialog({
    super.key,
    required this.repository,
    this.supplier,
  });
  final SupplierRepository repository;
  final Map<String, dynamic>? supplier;

  @override
  State<SupplierProfileDialog> createState() => _SupplierProfileDialogState();
}

class _SupplierProfileDialogState extends State<SupplierProfileDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: widget.supplier?['name'] as String? ?? '',
  );
  late final _contact = TextEditingController(
    text: widget.supplier?['contact_name'] as String? ?? '',
  );
  late final _phone = TextEditingController(
    text: widget.supplier?['phone'] as String? ?? '',
  );
  late final _email = TextEditingController(
    text: widget.supplier?['email'] as String? ?? '',
  );
  late final _address = TextEditingController(
    text: widget.supplier?['address'] as String? ?? '',
  );
  late final _note = TextEditingController(
    text: widget.supplier?['note'] as String? ?? '',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _phone.dispose();
    _email.dispose();
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = await widget.repository.saveSupplier(
        id: widget.supplier?['id'] as String?,
        name: _name.text,
        contactName: _contact.text,
        phone: _phone.text,
        email: _email.text,
        address: _address.text,
        note: _note.text,
      );
      if (mounted) Navigator.pop(context, id);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save supplier: $error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: PosDialogHeader(
      icon: Icons.storefront_outlined,
      title: widget.supplier == null ? 'New supplier' : 'Edit supplier',
      subtitle: 'Supplier details',
      onClose: () => Navigator.pop(context),
    ),
    content: SizedBox(
      width: 500,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: _supplierDialogContentHeight(context),
        ),
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  enabled: !_saving,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: 'Supplier / business name',
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Enter a supplier name'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _contact,
                  enabled: !_saving,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: 'Contact person (optional)',
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _phone,
                  enabled: !_saving,
                  keyboardType: TextInputType.phone,
                  maxLength: 32,
                  decoration: const InputDecoration(labelText: 'Phone'),
                  validator: (value) {
                    final phone = value?.trim() ?? '';
                    if (phone.isEmpty) return null;
                    if (!RegExp(r'^[0-9+().\s-]+$').hasMatch(phone) ||
                        phone.replaceAll(RegExp(r'\D'), '').length < 7 ||
                        phone.replaceAll(RegExp(r'\D'), '').length > 15) {
                      return 'Enter a valid phone number';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _email,
                  enabled: !_saving,
                  keyboardType: TextInputType.emailAddress,
                  maxLength: 254,
                  decoration: const InputDecoration(labelText: 'Email'),
                  validator: (value) {
                    final email = value?.trim() ?? '';
                    if (email.isEmpty) return null;
                    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)
                        ? null
                        : 'Enter a valid email address';
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _address,
                  enabled: !_saving,
                  maxLines: 2,
                  maxLength: 500,
                  decoration: const InputDecoration(labelText: 'Address'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _note,
                  enabled: !_saving,
                  maxLines: 2,
                  maxLength: 500,
                  decoration: const InputDecoration(labelText: 'Notes'),
                ),
                if (_error != null)
                  Text(
                    _error!,
                    style: const TextStyle(color: Colors.orangeAccent),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton.icon(
        onPressed: _saving ? null : _save,
        icon: const Icon(Icons.save_outlined),
        label: Text(_saving ? 'Saving…' : 'Save supplier'),
      ),
    ],
  );
}

double _supplierDialogContentHeight(BuildContext context) {
  final availableHeight =
      MediaQuery.sizeOf(context).height -
      MediaQuery.viewInsetsOf(context).bottom;
  return (availableHeight - 220).clamp(100.0, 560.0);
}

class _PurchaseDraft {
  const _PurchaseDraft(
    this.clientPurchaseId,
    this.date,
    this.invoice,
    this.poNumber,
    this.receiverName,
    this.qualityNote,
    this.note,
    this.lines,
  );
  final String clientPurchaseId;
  final DateTime date;
  final String invoice, poNumber, receiverName, qualityNote, note;
  final List<Map<String, dynamic>> lines;
}

class _PurchaseLineControllers {
  final key = UniqueKey();
  final quantity = TextEditingController(text: '1');
  final freeStockUnits = TextEditingController(text: '0');
  final unitCost = TextEditingController(text: '0.00');
  final newSellingPrice = TextEditingController();
  final unitsPerPurchase = TextEditingController(text: '1');
  final unitsPerInnerPackage = TextEditingController(text: '1');
  final batchNumber = TextEditingController();
  DateTime? expiryDate;
  MenuItem? item;
  String purchaseUnit = 'unit';
  bool nestedPackaging = false;

  void dispose() {
    quantity.dispose();
    freeStockUnits.dispose();
    unitCost.dispose();
    newSellingPrice.dispose();
    unitsPerPurchase.dispose();
    unitsPerInnerPackage.dispose();
    batchNumber.dispose();
  }
}

class SupplierPurchaseDialog extends StatefulWidget {
  const SupplierPurchaseDialog({
    super.key,
    required this.trackedItems,
    this.pendingReturnItems = const [],
  });

  final List<MenuItem> trackedItems;
  final List<Map<String, dynamic>> pendingReturnItems;

  @override
  State<SupplierPurchaseDialog> createState() => _SupplierPurchaseDialogState();
}

class _SupplierPurchaseDialogState extends State<SupplierPurchaseDialog> {
  static const _purchaseUnits = {
    'unit': 'Single units',
    'pack': 'Pack',
    'case': 'Case',
    'carton': 'Carton',
    'crate': 'Crate',
  };
  final _invoice = TextEditingController();
  final _form = GlobalKey<FormState>();
  final _poNumber = TextEditingController();
  final _receiver = TextEditingController();
  final _qualityNote = TextEditingController();
  final _note = TextEditingController();
  final _formScroll = ScrollController();
  final _lines = <_PurchaseLineControllers>[_PurchaseLineControllers()];
  DateTime _date = DateTime.now();
  String? _error;

  List<MenuItem> get _trackedItems => widget.trackedItems
      .where((item) => item.tracksStockDirectly)
      .toList(growable: false);

  @override
  void dispose() {
    _invoice.dispose();
    _poNumber.dispose();
    _receiver.dispose();
    _qualityNote.dispose();
    _note.dispose();
    _formScroll.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  double get _total => _lines.fold(0, (sum, line) {
    final quantity = double.tryParse(line.quantity.text) ?? 0;
    final cost = double.tryParse(line.unitCost.text) ?? 0;
    return sum + quantity * cost;
  });

  String? _wholeNumberError(String? value, String label, {int minimum = 1}) {
    final parsed = int.tryParse(value?.trim() ?? '');
    return parsed == null || parsed < minimum || parsed > 1000000
        ? 'Enter a whole $label (${minimum == 0 ? '0 or more' : 'at least $minimum'})'
        : null;
  }

  String? _moneyError(String? value, String label, {bool optional = false}) {
    final text = value?.trim() ?? '';
    if (optional && text.isEmpty) return null;
    final amount = double.tryParse(text);
    return amount == null ||
            !amount.isFinite ||
            amount < 0 ||
            amount > 99999999.99 ||
            !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text) ||
            (!optional && amount == 0)
        ? 'Enter a valid $label${optional ? ' or leave blank' : ' greater than zero'}'
        : null;
  }

  Map<String, dynamic>? _pendingReturnFor(MenuItem? item) {
    if (item == null) return null;
    for (final pending in widget.pendingReturnItems) {
      if (pending['item_id'] == item.id) return pending;
    }
    return null;
  }

  String _returnCredit(Map<String, dynamic> pending) {
    final cents = (pending['pending_credit_cents'] as num? ?? 0).toInt();
    return 'Rs. ${cents ~/ 100}.${cents.remainder(100).abs().toString().padLeft(2, '0')}';
  }

  int? _paidStockUnits(_PurchaseLineControllers line) {
    final quantity = double.tryParse(line.quantity.text.trim());
    final packages = int.tryParse(line.unitsPerPurchase.text.trim());
    final unitsPerPackage = line.nestedPackaging
        ? int.tryParse(line.unitsPerInnerPackage.text.trim())
        : 1;
    if (quantity == null ||
        quantity <= 0 ||
        quantity != quantity.roundToDouble() ||
        packages == null ||
        packages <= 0 ||
        unitsPerPackage == null ||
        unitsPerPackage <= 0) {
      return null;
    }
    return quantity.toInt() * packages * unitsPerPackage;
  }

  int? _freeStockUnits(_PurchaseLineControllers line) {
    final free = int.tryParse(line.freeStockUnits.text.trim());
    if (free == null || free < 0 || free > 1000000) return null;
    return free;
  }

  int? _stockUnits(_PurchaseLineControllers line) {
    final paid = _paidStockUnits(line);
    final free = _freeStockUnits(line);
    if (paid == null || free == null) return null;
    return paid + free;
  }

  int? _unitsPerPurchase(_PurchaseLineControllers line) {
    final packages = int.tryParse(line.unitsPerPurchase.text.trim());
    final unitsPerPackage = line.nestedPackaging
        ? int.tryParse(line.unitsPerInnerPackage.text.trim())
        : 1;
    if (packages == null ||
        packages <= 0 ||
        unitsPerPackage == null ||
        unitsPerPackage <= 0) {
      return null;
    }
    return packages * unitsPerPackage;
  }

  double? _baseUnitCost(_PurchaseLineControllers line) {
    final cost = double.tryParse(line.unitCost.text.trim());
    final quantity = int.tryParse(line.quantity.text.trim());
    final stockUnits = _stockUnits(line);
    if (cost == null ||
        cost <= 0 ||
        quantity == null ||
        quantity <= 0 ||
        stockUnits == null ||
        stockUnits <= 0) {
      return null;
    }
    return cost * quantity / stockUnits;
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (selected != null) setState(() => _date = selected);
  }

  String _isoDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Future<void> _chooseExpiry(_PurchaseLineControllers line) async {
    final selected = await showDatePicker(
      context: context,
      initialDate:
          line.expiryDate ?? DateTime.now().add(const Duration(days: 365)),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected != null) setState(() => line.expiryDate = selected);
  }

  void _submit() {
    if (!_form.currentState!.validate()) {
      setState(() => _error = null);
      return;
    }
    final lines = <Map<String, dynamic>>[];
    for (final line in _lines) {
      final item = line.item;
      final quantity = double.tryParse(line.quantity.text.trim());
      final unitCost = double.tryParse(line.unitCost.text.trim());
      final enteredSellingPrice = line.newSellingPrice.text.trim();
      final sellingPrice = enteredSellingPrice.isEmpty
          ? item?.price
          : double.tryParse(enteredSellingPrice);
      final validSellingPriceText =
          enteredSellingPrice.isEmpty ||
          RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(enteredSellingPrice);
      final unitsPerPurchase = _unitsPerPurchase(line);
      final freeStockUnits = _freeStockUnits(line);
      final stockUnits = _stockUnits(line);
      if (item == null ||
          quantity == null ||
          quantity <= 0 ||
          quantity != quantity.roundToDouble() ||
          unitsPerPurchase == null ||
          unitsPerPurchase <= 0 ||
          freeStockUnits == null ||
          stockUnits == null ||
          unitCost == null ||
          unitCost <= 0 ||
          sellingPrice == null ||
          !sellingPrice.isFinite ||
          sellingPrice < 0 ||
          sellingPrice > 99999999.99 ||
          !validSellingPriceText) {
        setState(
          () => _error =
              'Select a tracked item and enter valid quantities, cost, and a selling price with up to 2 decimals.',
        );
        return;
      }
      lines.add({
        'description': item.name,
        'item_id': item.id,
        'quantity': quantity,
        'purchase_unit': line.purchaseUnit,
        'units_per_purchase_unit': unitsPerPurchase,
        'inner_unit': line.nestedPackaging ? 'pack' : null,
        'inner_units_per_purchase_unit': line.nestedPackaging
            ? int.parse(line.unitsPerPurchase.text.trim())
            : null,
        'base_units_per_inner_unit': line.nestedPackaging
            ? int.parse(line.unitsPerInnerPackage.text.trim())
            : null,
        'stock_units': stockUnits,
        'free_stock_units': freeStockUnits,
        'unit_cost_cents': (unitCost * 100).round(),
        // Always send the effective printed selling price. This lets the
        // database create a deterministic FIFO price batch even when the
        // optional field is left blank.
        'selling_price_cents': (sellingPrice * 100).round(),
        'batch_number': line.batchNumber.text.trim(),
        'expiry_date': line.expiryDate == null
            ? null
            : _isoDate(line.expiryDate!),
      });
    }
    if (_total <= 0) {
      setState(() => _error = 'Purchase total must be greater than zero.');
      return;
    }
    Navigator.pop(
      context,
      _PurchaseDraft(
        const Uuid().v4(),
        _date,
        _invoice.text.trim(),
        _poNumber.text.trim(),
        _receiver.text.trim(),
        _qualityNote.text.trim(),
        _note.text.trim(),
        lines,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: PosDialogHeader(
      icon: Icons.inventory_2_outlined,
      title: 'Record GRN / Stock In',
      subtitle: 'Supplier purchase and received stock',
      onClose: () => Navigator.pop(context),
    ),
    content: SizedBox(
      width: 620,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: _supplierDialogContentHeight(context),
        ),
        child: Scrollbar(
          controller: _formScroll,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _formScroll,
            padding: const EdgeInsets.only(right: 14, bottom: 12),
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: _chooseDate,
                    icon: const Icon(Icons.calendar_today_outlined),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.centerLeft,
                    ),
                    label: Text(
                      'Purchase date · ${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _invoice,
                    maxLength: 100,
                    decoration: const InputDecoration(
                      labelText: 'Supplier invoice / reference (optional)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (var i = 0; i < _lines.length; i++)
                    Container(
                      key: _lines[i].key,
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: PosPalette.of(context).border,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: PosSelectField<String>(
                                  label: 'Tracked inventory item',
                                  hint: _trackedItems.isEmpty
                                      ? 'No tracked items available'
                                      : 'Select an item',
                                  value: _lines[i].item?.id,
                                  options: _trackedItems
                                      .map(
                                        (item) => PosSelectOption(
                                          item.id,
                                          item.name,
                                          Icons.inventory_2_outlined,
                                        ),
                                      )
                                      .toList(growable: false),
                                  onChanged: _trackedItems.isEmpty
                                      ? null
                                      : (itemId) => setState(() {
                                          final item = _trackedItems.firstWhere(
                                            (candidate) =>
                                                candidate.id == itemId,
                                          );
                                          _lines[i].item = item;
                                          _lines[i].newSellingPrice.clear();
                                          _error = null;
                                        }),
                                  validator: (value) => value == null
                                      ? 'Select a tracked item'
                                      : null,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Remove line',
                                onPressed: _lines.length == 1
                                    ? null
                                    : () => setState(() {
                                        _lines.removeAt(i).dispose();
                                      }),
                                icon: const Icon(
                                  Icons.close,
                                  color: Colors.redAccent,
                                ),
                              ),
                            ],
                          ),
                          if (_lines[i].item case final item?) ...[
                            const SizedBox(height: 8),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: InputDecorator(
                                    decoration: const InputDecoration(
                                      labelText: 'Current selling price',
                                    ),
                                    child: Text(
                                      'Rs. ${item.price.toStringAsFixed(2)}',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: TextFormField(
                                    controller: _lines[i].newSellingPrice,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: const InputDecoration(
                                      labelText:
                                          'New selling price Rs. (optional)',
                                      helperText:
                                          'Leave blank to keep the current price for this stock.',
                                    ),
                                    validator: (value) => _moneyError(
                                      value,
                                      'selling price',
                                      optional: true,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 2,
                                child: PosSelectField<String>(
                                  label: 'Purchase as',
                                  value: _lines[i].purchaseUnit,
                                  options: _purchaseUnits.entries
                                      .map(
                                        (entry) => PosSelectOption(
                                          entry.key,
                                          entry.value,
                                          Icons.inventory_2_outlined,
                                        ),
                                      )
                                      .toList(growable: false),
                                  onChanged: (value) => setState(() {
                                    _lines[i].purchaseUnit = value;
                                    if (value == 'unit') {
                                      _lines[i].unitsPerPurchase.text = '1';
                                      _lines[i].nestedPackaging = false;
                                    }
                                  }),
                                ),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: TextFormField(
                                  controller: _lines[i].quantity,
                                  onChanged: (_) => setState(() {}),
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Qty bought',
                                  ),
                                  validator: (value) =>
                                      _wholeNumberError(value, 'quantity'),
                                ),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: TextFormField(
                                  controller: _lines[i].unitsPerPurchase,
                                  enabled: _lines[i].purchaseUnit != 'unit',
                                  onChanged: (_) => setState(() {}),
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: _lines[i].nestedPackaging
                                        ? 'Packs inside'
                                        : 'Items inside',
                                  ),
                                  validator: (value) => _wholeNumberError(
                                    value,
                                    'items per purchase unit',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                flex: 2,
                                child: TextFormField(
                                  controller: _lines[i].unitCost,
                                  onChanged: (_) => setState(() {}),
                                  keyboardType: TextInputType.number,
                                  inputFormatters: const [
                                    CentsInputFormatter(),
                                  ],
                                  decoration: const InputDecoration(
                                    labelText: 'Cost per purchase unit Rs.',
                                  ),
                                  validator: (value) =>
                                      _moneyError(value, 'unit cost'),
                                ),
                              ),
                            ],
                          ),
                          if (const {
                            'case',
                            'carton',
                            'crate',
                          }.contains(_lines[i].purchaseUnit))
                            Theme(
                              data: Theme.of(context).copyWith(
                                splashColor: Colors.transparent,
                                highlightColor: Colors.transparent,
                                hoverColor: Colors.transparent,
                                focusColor: Colors.transparent,
                              ),
                              child: SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                hoverColor: Colors.transparent,
                                title: const Text(
                                  'Contains inner packs / boxes',
                                ),
                                subtitle: const Text(
                                  'Enable for conversions such as carton → packets → singles.',
                                ),
                                value: _lines[i].nestedPackaging,
                                onChanged: (value) => setState(() {
                                  _lines[i].nestedPackaging = value;
                                  if (value &&
                                      _lines[i].unitsPerPurchase.text.trim() ==
                                          '1') {
                                    _lines[i].unitsPerPurchase.clear();
                                  }
                                }),
                              ),
                            ),
                          if (_lines[i].nestedPackaging) ...[
                            const SizedBox(height: 7),
                            TextFormField(
                              controller: _lines[i].unitsPerInnerPackage,
                              onChanged: (_) => setState(() {}),
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText:
                                    'Single items inside each pack / box',
                                helperText:
                                    'Example: 20 cigarettes inside one packet.',
                              ),
                              validator: (value) => _wholeNumberError(
                                value,
                                'items per inner pack',
                              ),
                            ),
                          ],
                          const SizedBox(height: 7),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _lines[i].batchNumber,
                                  maxLength: 100,
                                  decoration: const InputDecoration(
                                    labelText: 'Batch / lot number (optional)',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: TextFormField(
                                  key: ValueKey(_lines[i].expiryDate),
                                  initialValue: _lines[i].expiryDate == null
                                      ? null
                                      : _isoDate(_lines[i].expiryDate!),
                                  readOnly: true,
                                  showCursor: false,
                                  onTap: () => _chooseExpiry(_lines[i]),
                                  decoration: const InputDecoration(
                                    labelText: 'Expiry date (optional)',
                                    contentPadding: EdgeInsets.fromLTRB(
                                      12,
                                      12,
                                      10,
                                      12,
                                    ),
                                    prefixIcon: Icon(
                                      Icons.event_outlined,
                                      size: 18,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _lines[i].freeStockUnits,
                            onChanged: (_) => setState(() {}),
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Free individual items',
                              helperText:
                                  'Enter free bottles/singles added to stock. Use 0 if none.',
                            ),
                            validator: (value) => _wholeNumberError(
                              value,
                              'free item quantity',
                              minimum: 0,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _stockUnits(_lines[i]) == null
                                ? 'Enter the pack conversion to calculate stock.'
                                : 'Stock to add · ${_paidStockUnits(_lines[i])} paid + ${_freeStockUnits(_lines[i])} free = ${_stockUnits(_lines[i])} individual items',
                            style: const TextStyle(
                              color: Color(0xFF99A69B),
                              fontSize: 11,
                            ),
                          ),
                          if (_baseUnitCost(_lines[i]) case final baseCost?)
                            Text(
                              'Effective supplier cost per stocked item · Rs. ${baseCost.toStringAsFixed(2)}',
                              style: const TextStyle(
                                color: AppTheme.posGreen,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          if (_pendingReturnFor(_lines[i].item)
                              case final pending?)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.orangeAccent.withValues(
                                    alpha: .10,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: Colors.orangeAccent.withValues(
                                      alpha: .35,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  'Previous return awaiting this item · ${pending['pending_stock_units']} individual items · Credit ${_returnCredit(pending)}. The available credit is automatically deducted when this purchase is saved.',
                                  style: const TextStyle(
                                    color: Colors.orangeAccent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _lines.length >= 100
                          ? null
                          : () => setState(
                              () => _lines.add(_PurchaseLineControllers()),
                            ),
                      icon: const Icon(Icons.add),
                      label: const Text('Add purchase line'),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _poNumber,
                          maxLength: 100,
                          decoration: const InputDecoration(
                            labelText: 'PO number (optional)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _receiver,
                          maxLength: 120,
                          decoration: const InputDecoration(
                            labelText: 'Received by (optional)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _qualityNote,
                    maxLength: 500,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Quality / condition note (optional)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _note,
                    maxLines: 2,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Purchase total · Rs. ${_total.toStringAsFixed(2)}',
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Saving records the invoice and adds the converted individual quantities to tracked stock.',
                    style: TextStyle(color: Color(0xFF99A69B), fontSize: 11),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Colors.orangeAccent),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton.icon(
        onPressed: _submit,
        icon: const Icon(Icons.save_outlined),
        label: const Text('Save purchase'),
      ),
    ],
  );
}

class _SupplierReturnDraft {
  const _SupplierReturnDraft(
    this.clientReturnId,
    this.date,
    this.note,
    this.lines,
  );
  final String clientReturnId;
  final DateTime date;
  final String note;
  final List<Map<String, dynamic>> lines;
}

class _SupplierReturnLineControllers {
  _SupplierReturnLineControllers(this.source) {
    purchaseUnit = source['purchase_unit'] as String? ?? 'unit';
    unitsInside.text =
        ((source['units_per_purchase_unit'] as num?)?.toInt() ?? 1).toString();
    final cents =
        (source['unit_credit_cents'] as num?)?.toInt() ??
        (source['unit_cost_cents'] as num?)?.toInt();
    if (cents != null) credit.text = (cents / 100).toStringAsFixed(2);
  }
  final Map<String, dynamic> source;
  late String purchaseUnit;
  final quantity = TextEditingController();
  final unitsInside = TextEditingController();
  final credit = TextEditingController();
  void dispose() {
    quantity.dispose();
    unitsInside.dispose();
    credit.dispose();
  }
}

class SupplierStockReturnDialog extends StatefulWidget {
  const SupplierStockReturnDialog({super.key, required this.items});

  final List<Map<String, dynamic>> items;

  @override
  State<SupplierStockReturnDialog> createState() =>
      _SupplierStockReturnDialogState();
}

class _SupplierStockReturnDialogState extends State<SupplierStockReturnDialog> {
  late final List<_SupplierReturnLineControllers> _items = widget.items
      .where((item) => (item['stock_quantity'] as num? ?? 0) > 0)
      .map(_SupplierReturnLineControllers.new)
      .toList(growable: false);
  String? _selectedItemId;
  int? _selectedIndex;
  final _itemSearchController = TextEditingController();
  final _itemSearchFocus = FocusNode();
  bool _showItemOptions = false;
  final _note = TextEditingController();
  DateTime _date = DateTime.now();
  String? _error;

  List<_SupplierReturnLineControllers> get _itemOptions {
    final seen = <String>{};
    return _items
        .where((item) => seen.add(item.source['item_id'] as String))
        .toList(growable: false);
  }

  List<MapEntry<int, _SupplierReturnLineControllers>> get _selectedBatches =>
      _items.indexed
          .where((entry) => entry.$2.source['item_id'] == _selectedItemId)
          .map((entry) => MapEntry(entry.$1, entry.$2))
          .toList(growable: false);

  @override
  void dispose() {
    _itemSearchController.dispose();
    _itemSearchFocus.dispose();
    _note.dispose();
    for (final item in _items) {
      item.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (selected != null) setState(() => _date = selected);
  }

  int get _stockUnits {
    if (_selectedIndex == null) return 0;
    final item = _items[_selectedIndex!];
    return (int.tryParse(item.quantity.text.trim()) ?? 0) *
        (int.tryParse(item.unitsInside.text.trim()) ?? 0);
  }

  int get _creditCents {
    if (_selectedIndex == null) return 0;
    final item = _items[_selectedIndex!];
    final quantity = int.tryParse(item.quantity.text.trim()) ?? 0;
    final credit = _parseCredit(item.credit.text) ?? 0;
    return quantity * credit;
  }

  int? _parseCredit(String value) {
    final amount = double.tryParse(value.trim());
    if (amount == null || !amount.isFinite || amount <= 0) return null;
    return (amount * 100).round();
  }

  String _money(int cents) =>
      'Rs. ${cents ~/ 100}.${cents.remainder(100).abs().toString().padLeft(2, '0')}';

  String _unitName(String unit) => switch (unit) {
    'pack' => 'Pack',
    'case' => 'Case',
    'carton' => 'Carton',
    'crate' => 'Crate',
    _ => 'Single units',
  };

  String _batchLabel(Map<String, dynamic> source) {
    final purchase = source['purchase_number'];
    final date = source['purchase_date'] ?? '';
    final invoice = (source['supplier_invoice'] as String? ?? '').trim();
    final cost = _money((source['unit_credit_cents'] as num? ?? 0).toInt());
    final selling = _money(
      (source['selling_price_cents'] as num? ?? 0).toInt(),
    );
    final remaining = source['batch_stock_quantity'] ?? 0;
    final inferred = source['supplier_source_inferred'] == true
        ? ' · Legacy link'
        : '';
    return 'Purchase #$purchase · $date${invoice.isEmpty ? '' : ' · $invoice'}$inferred · Cost $cost · Sell $selling · $remaining items left';
  }

  void _changeReturnUnit(_SupplierReturnLineControllers item, String value) {
    final sourceUnit = item.source['purchase_unit'] as String? ?? 'unit';
    final sourceUnits =
        (item.source['units_per_purchase_unit'] as num?)?.toInt() ?? 1;
    final sourceCredit =
        (item.source['unit_credit_cents'] as num?)?.toInt() ?? 0;
    final sourceInnerUnit = item.source['inner_unit'] as String?;
    final innerPackages =
        (item.source['inner_units_per_purchase_unit'] as num?)?.toInt() ?? 0;
    final baseUnitsPerInner =
        (item.source['base_units_per_inner_unit'] as num?)?.toInt() ?? 0;
    if (value == sourceUnit) {
      item.unitsInside.text = sourceUnits.toString();
      item.credit.text = (sourceCredit / 100).toStringAsFixed(2);
    } else if (value == sourceInnerUnit &&
        innerPackages > 0 &&
        baseUnitsPerInner > 0) {
      item.unitsInside.text = baseUnitsPerInner.toString();
      item.credit.text = (sourceCredit / innerPackages / 100).toStringAsFixed(
        2,
      );
    } else if (value == 'unit') {
      final parsedUnits = int.tryParse(item.unitsInside.text.trim()) ?? 1;
      final currentUnits = parsedUnits > 0 ? parsedUnits : 1;
      final currentCredit = _parseCredit(item.credit.text) ?? sourceCredit;
      item.unitsInside.text = '1';
      item.credit.text = (currentCredit / currentUnits / 100).toStringAsFixed(
        2,
      );
    }
    item.purchaseUnit = value;
    _error = null;
  }

  void _submit() {
    if (_selectedIndex == null) {
      setState(
        () => _error =
            'Select an item and the exact old/new purchase batch being returned.',
      );
      return;
    }
    final lines = <Map<String, dynamic>>[];
    final item = _items[_selectedIndex!];
    final quantity = int.tryParse(item.quantity.text.trim());
    final available =
        (item.source['batch_stock_quantity'] as num?)?.toInt() ?? 0;
    final unitsInside = int.tryParse(item.unitsInside.text.trim()) ?? 0;
    final stockUnits = (quantity ?? 0) * unitsInside;
    final credit = _parseCredit(item.credit.text) ?? 0;
    if (quantity == null ||
        quantity <= 0 ||
        unitsInside <= 0 ||
        stockUnits > available ||
        credit <= 0) {
      setState(
        () => _error =
            'Check the package quantity and items inside. Converted stock cannot exceed current stock.',
      );
      return;
    }
    lines.add({
      'purchase_item_id': item.source['purchase_item_id'],
      'stock_price_batch_id': item.source['stock_price_batch_id'],
      'item_id': item.source['item_id'],
      'quantity': quantity,
      'purchase_unit': item.purchaseUnit,
      'units_per_purchase_unit': unitsInside,
      'stock_units': stockUnits,
    });
    Navigator.pop(
      context,
      _SupplierReturnDraft(const Uuid().v4(), _date, _note.text.trim(), lines),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: PosDialogHeader(
      icon: Icons.keyboard_return_outlined,
      title: 'Return goods from current stock',
      subtitle: 'Review items before saving',
      onClose: () => Navigator.pop(context),
    ),
    content: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: _supplierDialogContentHeight(context),
      ),
      child: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Select the exact purchase batch being returned. Its supplier cost calculates the credit automatically, and stock is removed from that old/new price batch.',
                style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _chooseDate,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(
                  'Return date · ${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _itemSearchController,
                focusNode: _itemSearchFocus,
                onTap: () => setState(() => _showItemOptions = true),
                onChanged: (value) => setState(() {
                  final selectedName = _selectedItemId == null
                      ? null
                      : _items
                            .firstWhere(
                              (item) =>
                                  item.source['item_id'] == _selectedItemId,
                            )
                            .source['item_name'];
                  if (selectedName != value) {
                    _selectedItemId = null;
                    _selectedIndex = null;
                  }
                  _showItemOptions = true;
                  _error = null;
                }),
                decoration: InputDecoration(
                  labelText: 'Item supplied by this supplier',
                  hintText: 'Type to search or open the list',
                  prefixIcon: const Icon(Icons.inventory_2_outlined),
                  suffixIcon: IconButton(
                    onPressed: () =>
                        setState(() => _showItemOptions = !_showItemOptions),
                    icon: Icon(
                      _showItemOptions
                          ? Icons.arrow_drop_up
                          : Icons.arrow_drop_down,
                    ),
                  ),
                ),
              ),
              if (_showItemOptions) ...[
                const SizedBox(height: 4),
                Builder(
                  builder: (context) {
                    final query = _itemSearchController.text
                        .trim()
                        .toLowerCase();
                    final matches = _itemOptions
                        .where(
                          (item) => (item.source['item_name'] as String)
                              .toLowerCase()
                              .contains(query),
                        )
                        .take(30)
                        .toList(growable: false);
                    final palette = PosPalette.of(context);
                    return Container(
                      constraints: const BoxConstraints(maxHeight: 192),
                      decoration: BoxDecoration(
                        color: palette.panel,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: palette.border),
                      ),
                      child: matches.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('No matching items'),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              padding: const EdgeInsets.all(5),
                              itemCount: matches.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 2),
                              itemBuilder: (context, index) {
                                final item = matches[index];
                                final selected =
                                    item.source['item_id'] == _selectedItemId;
                                return ListTile(
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  selected: selected,
                                  leading: const Icon(
                                    Icons.inventory_2_outlined,
                                    size: 18,
                                  ),
                                  title: Text(
                                    item.source['item_name'] as String,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: selected
                                      ? const Icon(
                                          Icons.check_rounded,
                                          size: 18,
                                        )
                                      : null,
                                  onTap: () => setState(() {
                                    _selectedItemId =
                                        item.source['item_id'] as String;
                                    _itemSearchController.text =
                                        item.source['item_name'] as String;
                                    _showItemOptions = false;
                                    final batches = _selectedBatches;
                                    _selectedIndex = batches.length == 1
                                        ? batches.single.key
                                        : null;
                                    _error = null;
                                  }),
                                );
                              },
                            ),
                    );
                  },
                ),
              ],
              const SizedBox(height: 10),
              if (_selectedItemId != null) ...[
                PosSelectField<int>(
                  label: 'Purchase batch (old / new stock)',
                  hint: 'Select purchase batch',
                  value: _selectedIndex,
                  options: _selectedBatches
                      .map(
                        (entry) => PosSelectOption<int>(
                          entry.key,
                          _batchLabel(entry.value.source),
                          Icons.inventory_2_outlined,
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (value) => setState(() {
                    _selectedIndex = value;
                    _error = null;
                  }),
                ),
                const SizedBox(height: 10),
              ],
              for (final item in _items.where(
                (item) =>
                    _selectedIndex != null &&
                    identical(item, _items[_selectedIndex!]),
              ))
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.source['item_name'] as String,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        'Current total stock · ${item.source['stock_quantity']} · Selected batch remaining · ${item.source['batch_stock_quantity']} items',
                        style: const TextStyle(
                          color: Color(0xFF99A69B),
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 3,
                            child: PosSelectField<String>(
                              label: 'Return as',
                              value: item.purchaseUnit,
                              options:
                                  const [
                                        'unit',
                                        'pack',
                                        'case',
                                        'carton',
                                        'crate',
                                      ]
                                      .map(
                                        (unit) => PosSelectOption<String>(
                                          unit,
                                          unit == 'unit'
                                              ? 'Single units'
                                              : '${unit[0].toUpperCase()}${unit.substring(1)}',
                                          Icons.assignment_return_outlined,
                                        ),
                                      )
                                      .toList(),
                              onChanged: (value) => setState(
                                () => _changeReturnUnit(item, value),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: item.quantity,
                              onChanged: (_) => setState(() => _error = null),
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Return qty',
                                floatingLabelBehavior:
                                    FloatingLabelBehavior.always,
                                contentPadding: EdgeInsets.fromLTRB(
                                  12,
                                  12,
                                  10,
                                  12,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: item.unitsInside,
                              enabled: item.purchaseUnit != 'unit',
                              onChanged: (_) => setState(() => _error = null),
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Items inside',
                                floatingLabelBehavior:
                                    FloatingLabelBehavior.always,
                                contentPadding: EdgeInsets.fromLTRB(
                                  12,
                                  12,
                                  10,
                                  12,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: item.credit,
                              readOnly: true,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                labelText:
                                    'Credit per ${_unitName(item.purchaseUnit)} Rs.',
                                floatingLabelBehavior:
                                    FloatingLabelBehavior.always,
                                contentPadding: const EdgeInsets.fromLTRB(
                                  12,
                                  12,
                                  10,
                                  12,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Stock to remove · ${(int.tryParse(item.quantity.text) ?? 0) * (int.tryParse(item.unitsInside.text) ?? 0)} individual items',
                        style: const TextStyle(
                          color: Color(0xFF99A69B),
                          fontSize: 11,
                        ),
                      ),
                      Text(
                        'Selected batch after return · ${((item.source['batch_stock_quantity'] as num?)?.toInt() ?? 0) - ((int.tryParse(item.quantity.text) ?? 0) * (int.tryParse(item.unitsInside.text) ?? 0))} items',
                        style: const TextStyle(
                          color: AppTheme.posGreen,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              TextField(
                controller: _note,
                maxLength: 300,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Return reason / note',
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Stock decrease · $_stockUnits items',
                textAlign: TextAlign.end,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                'Supplier credit · ${_money(_creditCents)}',
                textAlign: TextAlign.end,
                style: const TextStyle(
                  color: Colors.orangeAccent,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.orangeAccent),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton.icon(
        onPressed: _submit,
        icon: const Icon(Icons.keyboard_return),
        label: const Text('Save return'),
      ),
    ],
  );
}

class SupplierReturnPurchaseDialog extends StatelessWidget {
  const SupplierReturnPurchaseDialog({
    super.key,
    required this.purchases,
    required this.money,
    required this.date,
  });

  final List<Map<String, dynamic>> purchases;
  final String Function(dynamic cents) money;
  final String Function(dynamic value) date;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: PosDialogHeader(
      icon: Icons.keyboard_return_outlined,
      title: 'Return goods',
      subtitle: 'Supplier stock return',
      onClose: () => Navigator.pop(context),
    ),
    content: SizedBox(
      width: 680,
      height: 460,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Choose the purchase that supplied the goods being returned.',
            style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: ListView.separated(
              itemCount: purchases.length,
              separatorBuilder: (_, _) => const SizedBox(height: 7),
              itemBuilder: (context, index) {
                final purchase = purchases[index];
                final lines = (purchase['lines'] as List? ?? [])
                    .cast<Map<String, dynamic>>()
                    .where(
                      (line) => (line['returnable_quantity'] as num? ?? 0) > 0,
                    )
                    .toList();
                return Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    title: Text(
                      'Purchase #${purchase['purchase_number']} · ${date(purchase['purchase_date'])}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      lines
                          .map(
                            (line) =>
                                '${line['description']} (${line['returnable_quantity']} available)',
                          )
                          .join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(money(purchase['total_cents'])),
                        const SizedBox(width: 8),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    onTap: () => Navigator.pop(context, purchase),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  );
}

class SupplierReturnDialog extends StatefulWidget {
  const SupplierReturnDialog({
    super.key,
    required this.purchaseNumber,
    required this.lines,
  });
  final int purchaseNumber;
  final List<Map<String, dynamic>> lines;

  @override
  State<SupplierReturnDialog> createState() => _SupplierReturnDialogState();
}

class _SupplierReturnDialogState extends State<SupplierReturnDialog> {
  late final List<_SupplierReturnLineControllers> _lines = widget.lines
      .where(
        (line) =>
            line['purchase_item_id'] != null &&
            (line['returnable_quantity'] as num? ?? 0) > 0,
      )
      .map(_SupplierReturnLineControllers.new)
      .toList(growable: false);
  final _note = TextEditingController();
  DateTime _date = DateTime.now();
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (selected != null) setState(() => _date = selected);
  }

  int get _stockUnits => _lines.fold<int>(0, (sum, line) {
    final quantity = int.tryParse(line.quantity.text.trim()) ?? 0;
    final units =
        (line.source['units_per_purchase_unit'] as num?)?.toInt() ?? 0;
    return sum + quantity * units;
  });

  int get _creditCents => _lines.fold<int>(0, (sum, line) {
    final quantity = int.tryParse(line.quantity.text.trim()) ?? 0;
    final cost = (line.source['unit_cost_cents'] as num?)?.toInt() ?? 0;
    return sum + quantity * cost;
  });

  String _unit(String? value) => switch (value) {
    'pack' => 'packs',
    'case' => 'cases',
    'carton' => 'cartons',
    'crate' => 'crates',
    _ => 'units',
  };

  String _money(int cents) =>
      'Rs. ${cents ~/ 100}.${cents.remainder(100).abs().toString().padLeft(2, '0')}';

  void _submit() {
    final returned = <Map<String, dynamic>>[];
    for (final line in _lines) {
      final raw = line.quantity.text.trim();
      if (raw.isEmpty) continue;
      final quantity = int.tryParse(raw);
      final available =
          (line.source['returnable_quantity'] as num?)?.toInt() ?? 0;
      final units =
          (line.source['units_per_purchase_unit'] as num?)?.toInt() ?? 0;
      if (quantity == null ||
          quantity <= 0 ||
          quantity > available ||
          units <= 0) {
        setState(
          () => _error =
              'Enter a whole return quantity that does not exceed the available quantity.',
        );
        return;
      }
      returned.add({
        'purchase_item_id': line.source['purchase_item_id'],
        'quantity': quantity,
        'stock_units': quantity * units,
      });
    }
    if (returned.isEmpty) {
      setState(() => _error = 'Enter a return quantity for at least one item.');
      return;
    }
    Navigator.pop(
      context,
      _SupplierReturnDraft(
        const Uuid().v4(),
        _date,
        _note.text.trim(),
        returned,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: PosDialogHeader(
      icon: Icons.keyboard_return_outlined,
      title: 'Return goods · Purchase #${widget.purchaseNumber}',
      subtitle: 'Select received items to return',
      onClose: () => Navigator.pop(context),
    ),
    content: SizedBox(
      width: 620,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              onPressed: _chooseDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(
                'Return date · ${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
              ),
            ),
            const SizedBox(height: 10),
            for (final line in _lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            line.source['description'] as String,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            'Available ${line.source['returnable_quantity']} ${_unit(line.source['purchase_unit'] as String?)} · ${(line.source['units_per_purchase_unit'] as num?)?.toInt() ?? 0} items each',
                            style: const TextStyle(
                              color: Color(0xFF99A69B),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 140,
                      child: TextField(
                        controller: line.quantity,
                        onChanged: (_) => setState(() => _error = null),
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Return qty',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            TextField(
              controller: _note,
              maxLength: 300,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Return reason / note',
              ),
            ),
            Text(
              'Stock decrease · $_stockUnits items',
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(
              'Supplier credit · ${_money(_creditCents)}',
              textAlign: TextAlign.end,
              style: const TextStyle(
                color: Colors.orangeAccent,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.orangeAccent),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton.icon(
        onPressed: _submit,
        icon: const Icon(Icons.keyboard_return),
        label: const Text('Save return'),
      ),
    ],
  );
}

class _SupplierPaymentDraft {
  const _SupplierPaymentDraft(this.cents, this.method, this.date, this.note);
  final int cents;
  final String method, note;
  final DateTime date;
}

class SupplierPaymentDialog extends StatefulWidget {
  const SupplierPaymentDialog({super.key, required this.outstandingCents});
  final int outstandingCents;
  @override
  State<SupplierPaymentDialog> createState() => _SupplierPaymentDialogState();
}

class _SupplierPaymentDialogState extends State<SupplierPaymentDialog> {
  final _amount = TextEditingController(text: '0.00');
  final _note = TextEditingController();
  String _method = 'cash';
  DateTime _date = DateTime.now();
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (date != null) setState(() => _date = date);
  }

  void _submit() {
    final amount = double.tryParse(_amount.text.trim());
    final cents = amount == null ? 0 : (amount * 100).round();
    if (cents <= 0 || cents > widget.outstandingCents) {
      setState(
        () => _error =
            'Enter an amount up to the outstanding balance of Rs. ${(widget.outstandingCents / 100).toStringAsFixed(2)}.',
      );
      return;
    }
    Navigator.pop(
      context,
      _SupplierPaymentDraft(cents, _method, _date, _note.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: PosDialogHeader(
      icon: Icons.payments_outlined,
      title: 'Record supplier payment',
      subtitle: 'Allocate payment to this purchase',
      onClose: () => Navigator.pop(context),
    ),
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Outstanding · Rs. ${(widget.outstandingCents / 100).toStringAsFixed(2)}',
            style: const TextStyle(color: Colors.orangeAccent),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: const [CentsInputFormatter()],
            decoration: const InputDecoration(labelText: 'Amount paid (Rs.)'),
          ),
          const SizedBox(height: 10),
          PosSelectField<String>(
            label: 'Payment method',
            value: _method,
            options: const [
              PosSelectOption('cash', 'Cash', Icons.payments_outlined),
              PosSelectOption(
                'cash_drawer',
                'Cash - Cash drawer',
                Icons.point_of_sale_outlined,
              ),
              PosSelectOption(
                'bank_transfer',
                'Bank transfer',
                Icons.account_balance_outlined,
              ),
              PosSelectOption('card', 'Card', Icons.credit_card_outlined),
            ],
            onChanged: (value) => setState(() => _method = value),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _chooseDate,
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(
              'Payment date · ${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _note,
            maxLength: 300,
            decoration: const InputDecoration(
              labelText: 'Reference / note (optional)',
            ),
          ),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.orangeAccent)),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton.icon(
        onPressed: _submit,
        icon: const Icon(Icons.payments_outlined),
        label: const Text('Save payment'),
      ),
    ],
  );
}
