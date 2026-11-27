import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../accounts/data/business_report.dart';
import '../../accounts/presentation/business_date_controls.dart';
import '../../inventory/data/inventory_repository.dart';
import '../../pos/data/models/menu_models.dart';
import '../data/supplier_repository.dart';

class SuppliersPage extends StatefulWidget {
  const SuppliersPage({
    super.key,
    this.embedded = false,
    this.navigation,
    this.repository,
    this.inventoryRepository,
  });

  final bool embedded;
  final Widget? navigation;
  final SupplierRepository? repository;
  final InventoryRepository? inventoryRepository;

  @override
  State<SuppliersPage> createState() => SuppliersPageState();
}

class SuppliersPageState extends State<SuppliersPage> {
  late final SupplierRepository _repository =
      widget.repository ?? SupplierRepository(Supabase.instance.client);
  late final InventoryRepository _inventoryRepository =
      widget.inventoryRepository ?? InventoryRepository(Supabase.instance.client);
  late final AppAutoRefresh _autoRefresh;
  final _search = TextEditingController();
  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _purchases = [];
  String? _selectedId;
  bool _loading = true, _loadingPurchases = false, _refreshing = false;
  bool _hasLoadedSuppliers = false;
  bool _hasLoadedPurchases = false;
  String? _error, _purchaseError;
  int _request = 0;
  ReportPeriod _purchasePeriod = ReportPeriod.month;
  ReportRange _purchaseRange = ReportRange.forPeriod(
    ReportPeriod.month,
    BusinessDate.today(),
  );

  @override
  void initState() {
    super.initState();
    _autoRefresh = AppAutoRefresh(
      areas: {AppDataArea.suppliers},
      refresh: refresh,
      canRefresh: () => mounted,
      canPoll: () => mounted && !_loading && !_loadingPurchases && !_refreshing,
    );
    _load();
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    _search.dispose();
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
        _hasLoadedPurchases = false;
      }
    });
    try {
      final rows = await _repository.fetchPurchases(
        supplierId,
        range: _purchaseRange,
      );
      if (!mounted || currentRequest != _request || supplierId != _selectedId) {
        return;
      }
      setState(() {
        _purchases = rows;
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

  int get _returnedOnShownInvoicesCents => _purchases.fold<int>(0, (
    sum,
    purchase,
  ) {
    final lines = (purchase['lines'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    return sum +
        lines.fold<int>(
          0,
          (returned, line) =>
              returned + (line['returned_value_cents'] as num? ?? 0).toInt(),
        );
  });

  int get _outstandingOnShownInvoicesCents => _purchases.fold<int>(
    0,
    (sum, purchase) => sum + (purchase['balance_cents'] as num).toInt(),
  );

  Future<void> _editSupplier([Map<String, dynamic>? supplier]) async {
    final savedId = await showDialog<String>(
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
    try {
      trackedItems = (await _inventoryRepository.fetchItems())
          .where((item) => item.stockQuantity != null)
          .toList(growable: false);
    } catch (error) {
      if (mounted) {
        _message('Tracked inventory items could not be loaded: $error', error: true);
      }
      return;
    }
    if (!mounted) return;
    final purchase = await showDialog<_PurchaseDraft>(
      context: context,
      builder: (_) => SupplierPurchaseDialog(trackedItems: trackedItems),
    );
    if (purchase == null || !mounted) return;
    try {
      await _repository.recordPurchase(
        clientPurchaseId: purchase.clientPurchaseId,
        supplierId: supplier['id'] as String,
        purchaseDate: purchase.date,
        invoiceReference: purchase.invoice,
        note: purchase.note,
        lines: purchase.lines,
      );
      if (mounted) {
        await _load(keepSelection: true);
        _message(
          'Purchase saved and verified quantities were added to tracked stock.',
        );
      }
    } catch (error) {
      if (mounted) _message('Purchase could not be saved: $error', error: true);
    }
  }

  Future<void> _payPurchase(Map<String, dynamic> purchase) async {
    final payment = await showDialog<_SupplierPaymentDraft>(
      context: context,
      builder: (_) => SupplierPaymentDialog(
        outstandingCents: (purchase['balance_cents'] as num).toInt(),
      ),
    );
    if (payment == null || !mounted) return;
    try {
      await _repository.recordPayment(
        purchaseId: purchase['id'] as String,
        amountCents: payment.cents,
        paymentMethod: payment.method,
        paymentDate: payment.date,
        note: payment.note,
      );
      if (mounted && _selectedId != null) {
        await _load(keepSelection: true);
        _message('Payment recorded and added to Income & Expenses.');
      }
    } catch (error) {
      if (mounted) _message('Payment could not be saved: $error', error: true);
    }
  }

  Future<void> _returnPurchase(Map<String, dynamic> purchase) async {
    final supplierReturn = await showDialog<_SupplierReturnDraft>(
      context: context,
      builder: (_) => SupplierReturnDialog(
        purchaseNumber: (purchase['purchase_number'] as num).toInt(),
        lines: (purchase['lines'] as List? ?? [])
            .cast<Map<String, dynamic>>(),
      ),
    );
    if (supplierReturn == null || !mounted) return;
    try {
      await _repository.recordReturn(
        clientReturnId: supplierReturn.clientReturnId,
        purchaseId: purchase['id'] as String,
        returnDate: supplierReturn.date,
        note: supplierReturn.note,
        lines: supplierReturn.lines,
      );
      if (mounted) {
        await _load(keepSelection: true);
        _message(
          'Supplier return saved. Stock and the invoice balance were updated.',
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
    data: AppTheme.pos,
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
        final detail = _selected == null
            ? _emptyDetail()
            : _supplierDetail(_selected!);

        return Padding(
          padding: EdgeInsets.all(wide ? 22 : 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.navigation != null) ...[
                widget.navigation!,
                const SizedBox(height: 16),
              ],
              header,
              if (_error != null) ...[
                const SizedBox(height: 12),
                _errorPanel(_error!),
              ],
              const SizedBox(height: 16),
              if (_loading && _suppliers.isEmpty)
                const Expanded(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (wide)
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 300, child: listPanel),
                      const SizedBox(width: 16),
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
        TextField(
          controller: _search,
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

  Widget _supplierDetail(Map<String, dynamic> supplier) => Container(
    decoration: _panelDecoration(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 14, 12),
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
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Text(
              [supplier['address'], supplier['note']]
                  .whereType<String>()
                  .where((v) => v.trim().isNotEmpty)
                  .join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFBAC5BC), fontSize: 12),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Summary · ${BusinessDate.iso(_purchaseRange.start)} → ${BusinessDate.iso(_purchaseRange.end)}',
                style: const TextStyle(color: Color(0xFF99A69B), fontSize: 11),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 9,
                runSpacing: 9,
                children: [
                  _metric(
                    'Purchases in period',
                    '${_purchasesInRange.length}',
                    AppTheme.posGreen,
                  ),
                  _metric(
                    'Invoiced in period',
                    _money(_purchasedInRangeCents),
                    const Color(0xFF41C8FF),
                  ),
                  _metric(
                    'Paid in period',
                    _money(_paidInRangeCents),
                    AppTheme.posGreen,
                  ),
                  _metric(
                    'Returned (shown invoices)',
                    _money(_returnedOnShownInvoicesCents),
                    Colors.orangeAccent,
                  ),
                  _metric(
                    _outstandingOnShownInvoicesCents < 0
                        ? 'Supplier credit'
                        : 'Still due (shown invoices)',
                    _money(_outstandingOnShownInvoicesCents.abs()),
                    _outstandingOnShownInvoicesCents < 0
                        ? AppTheme.posGreen
                        : Colors.orangeAccent,
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Purchase history',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              FilledButton.icon(
                onPressed: supplier['is_active'] == true ? _addPurchase : null,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Record purchase'),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Invoices stay payable until paid. Returns reduce stock and the related invoice balance.',
            style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: BusinessDateControls(
            period: _purchasePeriod,
            range: _purchaseRange,
            onChanged: _setPurchaseRange,
          ),
        ),
        if (_purchaseError != null && _purchases.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: _errorPanel(_purchaseError!),
          )
        else if (_loadingPurchases && _purchases.isEmpty)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (_purchases.isEmpty)
          const Expanded(
            child: Center(
              child: Text(
                'No purchases recorded for this supplier yet.',
                style: TextStyle(color: Color(0xFF99A69B)),
              ),
            ),
          )
        else ...[
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              itemCount: _purchases.length,
              separatorBuilder: (_, _) => const SizedBox(height: 7),
              itemBuilder: (context, index) => _purchaseCard(_purchases[index]),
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
    final canReturn = lines.any(
      (line) =>
          line['purchase_item_id'] != null &&
          (line['returnable_quantity'] as num? ?? 0) > 0,
    );
    return Card(
      margin: EdgeInsets.zero,
      color: const Color(0xFF19211C),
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
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: canReturn ? () => _returnPurchase(purchase) : null,
              icon: const Icon(Icons.keyboard_return, size: 18),
              label: Text(
                canReturn ? 'Return goods' : 'Nothing available to return',
              ),
            ),
          ),
          const SizedBox(height: 6),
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

  Widget _purchaseLine(Map<String, dynamic> line) {
    final unit = line['purchase_unit'] as String?;
    final stockUnits = (line['stock_units'] as num?)?.toInt();
    final unitsInside = (line['units_per_purchase_unit'] as num?)?.toInt();
    final returnedQuantity = (line['returned_quantity'] as num?)?.toInt() ?? 0;
    final returnedStock = (line['returned_stock_units'] as num?)?.toInt() ?? 0;
    final conversion = stockUnits == null || unitsInside == null
        ? null
        : '${line['quantity']} ${_purchaseUnitLabel(unit)} × $unitsInside = +$stockUnits stock';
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
                if (returnedQuantity > 0)
                  Text(
                    'Returned · $returnedQuantity ${_purchaseUnitLabel(unit)} · −$returnedStock stock',
                    style: const TextStyle(
                      color: Colors.orangeAccent,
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
    _ => 'Cash',
  };

  Widget _metric(String label, String value, Color color) => Container(
    constraints: const BoxConstraints(minWidth: 125),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFF19211C),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Colors.white.withValues(alpha: .06)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: Color(0xFF99A69B), fontSize: 11),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(color: color, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );

  BoxDecoration _panelDecoration() => BoxDecoration(
    color: AppTheme.posPanel,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: Colors.white.withValues(alpha: .07)),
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
    title: Text(widget.supplier == null ? 'New supplier' : 'Edit supplier'),
    content: SizedBox(
      width: 500,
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
                decoration: const InputDecoration(
                  labelText: 'Contact person (optional)',
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _phone,
                enabled: !_saving,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _email,
                enabled: !_saving,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _address,
                enabled: !_saving,
                maxLines: 2,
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

class _PurchaseDraft {
  const _PurchaseDraft(
    this.clientPurchaseId,
    this.date,
    this.invoice,
    this.note,
    this.lines,
  );
  final String clientPurchaseId;
  final DateTime date;
  final String invoice, note;
  final List<Map<String, dynamic>> lines;
}

class _PurchaseLineControllers {
  final key = UniqueKey();
  final quantity = TextEditingController(text: '1');
  final unitCost = TextEditingController();
  final unitsPerPurchase = TextEditingController(text: '1');
  MenuItem? item;
  String purchaseUnit = 'unit';

  void dispose() {
    quantity.dispose();
    unitCost.dispose();
    unitsPerPurchase.dispose();
  }
}

class SupplierPurchaseDialog extends StatefulWidget {
  const SupplierPurchaseDialog({
    super.key,
    required this.trackedItems,
  });

  final List<MenuItem> trackedItems;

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
  final _note = TextEditingController();
  final _lines = <_PurchaseLineControllers>[_PurchaseLineControllers()];
  DateTime _date = DateTime.now();
  String? _error;

  List<MenuItem> get _trackedItems => widget.trackedItems
      .where((item) => item.stockQuantity != null)
      .toList(growable: false);

  @override
  void dispose() {
    _invoice.dispose();
    _note.dispose();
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

  int? _stockUnits(_PurchaseLineControllers line) {
    final quantity = double.tryParse(line.quantity.text.trim());
    final units = int.tryParse(line.unitsPerPurchase.text.trim());
    if (quantity == null ||
        quantity <= 0 ||
        quantity != quantity.roundToDouble() ||
        units == null ||
        units <= 0) {
      return null;
    }
    return quantity.toInt() * units;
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

  void _submit() {
    final lines = <Map<String, dynamic>>[];
    for (final line in _lines) {
      final item = line.item;
      final quantity = double.tryParse(line.quantity.text.trim());
      final unitCost = double.tryParse(line.unitCost.text.trim());
      final unitsPerPurchase = int.tryParse(
        line.unitsPerPurchase.text.trim(),
      );
      final stockUnits = _stockUnits(line);
      if (item == null ||
          quantity == null ||
          quantity <= 0 ||
          quantity != quantity.roundToDouble() ||
          unitsPerPurchase == null ||
          unitsPerPurchase <= 0 ||
          stockUnits == null ||
          unitCost == null ||
          unitCost <= 0) {
        setState(
          () => _error =
              'Select a tracked item and enter whole purchase quantities, units inside each purchase unit, and its cost.',
        );
        return;
      }
      lines.add({
        'description': item.name,
        'item_id': item.id,
        'quantity': quantity,
        'purchase_unit': line.purchaseUnit,
        'units_per_purchase_unit': unitsPerPurchase,
        'stock_units': stockUnits,
        'unit_cost_cents': (unitCost * 100).round(),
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
        _note.text.trim(),
        lines,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Record supplier purchase'),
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
                'Purchase date · ${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
              ),
            ),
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
                  border: Border.all(color: const Color(0xFF445248)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Autocomplete<MenuItem>(
                            displayStringForOption: (item) => item.name,
                            optionsBuilder: (value) {
                              final query = value.text.trim().toLowerCase();
                              if (query.isEmpty) return _trackedItems;
                              return _trackedItems.where(
                                (item) => item.name.toLowerCase().contains(query),
                              );
                            },
                            onSelected: (item) => setState(() {
                              _lines[i].item = item;
                              _error = null;
                            }),
                            fieldViewBuilder:
                                (context, controller, focusNode, onSubmitted) =>
                                    TextField(
                                      controller: controller,
                                      focusNode: focusNode,
                                      onChanged: (value) => setState(() {
                                        if (_lines[i].item?.name != value) {
                                          _lines[i].item = null;
                                        }
                                      }),
                                      onSubmitted: (_) => onSubmitted(),
                                      decoration: InputDecoration(
                                        labelText: 'Tracked inventory item',
                                        hintText: _trackedItems.isEmpty
                                            ? 'No tracked items available'
                                            : 'Type to search',
                                        suffixIcon: const Icon(
                                          Icons.arrow_drop_down,
                                        ),
                                      ),
                                    ),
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
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            initialValue: _lines[i].purchaseUnit,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Purchase as',
                            ),
                            items: _purchaseUnits.entries
                                .map(
                                  (entry) => DropdownMenuItem(
                                    value: entry.key,
                                    child: Text(entry.value),
                                  ),
                                )
                                .toList(growable: false),
                            onChanged: (value) => setState(() {
                              if (value == null) return;
                              _lines[i].purchaseUnit = value;
                              if (value == 'unit') {
                                _lines[i].unitsPerPurchase.text = '1';
                              }
                            }),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: TextField(
                            controller: _lines[i].quantity,
                            onChanged: (_) => setState(() {}),
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Qty bought',
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: TextField(
                            controller: _lines[i].unitsPerPurchase,
                            enabled: _lines[i].purchaseUnit != 'unit',
                            onChanged: (_) => setState(() {}),
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Items inside',
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _lines[i].unitCost,
                            onChanged: (_) => setState(() {}),
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                            decoration: const InputDecoration(
                              labelText: 'Cost per purchase unit Rs.',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _stockUnits(_lines[i]) == null
                          ? 'Enter the pack conversion to calculate stock.'
                          : 'Stock to add · ${_stockUnits(_lines[i])} individual items',
                      style: const TextStyle(
                        color: Color(0xFF99A69B),
                        fontSize: 11,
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
            TextField(
              controller: _note,
              maxLines: 2,
              maxLength: 500,
              decoration: const InputDecoration(labelText: 'Notes (optional)'),
            ),
            const SizedBox(height: 8),
            Text(
              'Purchase total · Rs. ${_total.toStringAsFixed(2)}',
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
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
  _SupplierReturnLineControllers(this.source);
  final Map<String, dynamic> source;
  final quantity = TextEditingController();
  void dispose() => quantity.dispose();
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
      if (quantity == null || quantity <= 0 || quantity > available || units <= 0) {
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
    title: Text('Return goods · Purchase #${widget.purchaseNumber}'),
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
  final _amount = TextEditingController();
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
    title: const Text('Record supplier payment'),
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
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Amount paid (Rs.)'),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _method,
            decoration: const InputDecoration(labelText: 'Payment method'),
            items: const [
              DropdownMenuItem(value: 'cash', child: Text('Cash')),
              DropdownMenuItem(
                value: 'bank_transfer',
                child: Text('Bank transfer'),
              ),
              DropdownMenuItem(value: 'card', child: Text('Card')),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _method = value);
            },
          ),
          OutlinedButton.icon(
            onPressed: _chooseDate,
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(
              'Payment date · ${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
            ),
          ),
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
