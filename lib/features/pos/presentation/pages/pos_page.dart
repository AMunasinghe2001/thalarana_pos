import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/data/app_data_sync.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../auth/presentation/pages/sign_in_page.dart';
import '../../../printer/data/printer_service.dart';
import '../../data/models/menu_models.dart';
import '../../data/models/pending_order_batch.dart';
import '../../data/repositories/menu_repository.dart';
import '../../data/repositories/order_repository.dart';
import '../../data/repositories/offline_order_store.dart';
import '../bloc/cart_cubit.dart';
import '../widgets/pos_workspace.dart';
import '../widgets/discount_dialog.dart';
import '../../../accounts/presentation/cash_drawer_page.dart';
import '../../../accounts/data/cashier_shift_repository.dart';
import '../../../accounts/data/business_report.dart';
import '../../../../core/presentation/business_time.dart';
import '../../../admin/data/admin_profile_repository.dart';
import '../../../admin/presentation/admin_home_page.dart';
import '../../../../core/widgets/admin_passcode_dialog.dart';
import '../../../orders/data/order_history_repository.dart';
import '../../../orders/data/customer_invoice_repository.dart';
import '../../../printer/presentation/printer_setup_dialog.dart';
import '../widgets/modifier_picker_dialog.dart';
import '../widgets/cash_tender_dialog.dart';
import '../widgets/split_payment_dialog.dart';
import '../widgets/pending_orders_dialog.dart';
import '../widgets/low_stock_alerts_dialog.dart';
import '../../data/repositories/pending_fulfillment_store.dart';
import '../../data/repositories/unpaid_bill_repository.dart';
import '../../data/repositories/customer_history_repository.dart';
import '../widgets/customer_phone_dialog.dart';
import '../../../../core/widgets/pos_dialog.dart';
import '../widgets/customer_invoice_details_dialog.dart';
import '../widgets/customer_invoices_dialog.dart';

class PosPage extends StatefulWidget {
  const PosPage({super.key});
  @override
  State<PosPage> createState() => _PosPageState();
}

class _PosPageState extends State<PosPage> {
  late final AppAutoRefresh _autoRefresh;
  late final MenuRepository _menu = MenuRepository(Supabase.instance.client);
  late final OrderRepository _orders = OrderRepository(
    Supabase.instance.client,
  );
  final _offlineOrders = OfflineOrderStore();
  final _fulfillmentStore = PendingFulfillmentStore();
  late final _unpaidBills = UnpaidBillRepository(Supabase.instance.client);
  late final _customerInvoices = CustomerInvoiceRepository(
    Supabase.instance.client,
  );
  late final _customers = CustomerHistoryRepository(Supabase.instance.client);
  int _pendingFulfillmentCount = 0;
  int _unpaidBillCount = 0;
  int _invoiceCount = 0;
  late final Timer _syncTimer;
  late final Timer _shiftRolloverTimer;
  final _printer = PrinterService();
  final _cartCubit = CartCubit();
  Map<String, CartLine> get _cart => _cartCubit.state.lines;
  List<Category> _categories = [];
  List<MenuItem> _items = [];
  String? _categoryId;
  bool _categoriesVisible = true;
  String _search = '';
  bool _loading = true;
  bool _hasLoadedCatalog = false;
  int _loadRequest = 0;
  String? _loadError;
  bool _checkingOut = false;
  bool _offlineMode = false, _syncingPending = false;
  bool _catalogRefreshing = false;
  int _pendingSyncCount = 0;
  OrderReceipt? _issuedReceipt;
  int? _issuedNumber;
  bool _printingIssued = false;
  bool _editingIssued = false;
  Map<String, dynamic>? _editingUnpaidBill;
  String _discountReason = '', _discountEventId = '';
  bool _adminNavigationPending = false;
  bool _cashDrawerNavigationPending = false;
  String _payment = 'cash';
  bool _askCashTender = true;
  bool _autoPrintKot = true;

  @override
  void dispose() {
    _autoRefresh.dispose();
    _syncTimer.cancel();
    _shiftRolloverTimer.cancel();
    _cartCubit.close();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadAdminSettings();
    _shiftRolloverTimer = Timer.periodic(const Duration(minutes: 1), (_) async {
      try {
        await CashierShiftRepository(Supabase.instance.client).current();
      } catch (_) {
        // The next poll or cash transaction retries after connectivity returns.
      }
    });
    _autoRefresh = AppAutoRefresh(
      areas: {AppDataArea.orders, AppDataArea.menu},
      refresh: _load,
      canRefresh: () =>
          mounted &&
          !_checkingOut &&
          (ModalRoute.of(context)?.isCurrent ?? true),
      canPoll: () =>
          mounted &&
          !_loading &&
          !_catalogRefreshing &&
          !_checkingOut &&
          (ModalRoute.of(context)?.isCurrent ?? true),
    );
    _syncTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _syncPendingOrders();
    });
    _load();
    _refreshFulfillmentCount();
  }

  Future<void> _loadAdminSettings() async {
    try {
      final profile = await AdminProfileRepository(
        Supabase.instance.client,
      ).fetchProfile();
      if (!mounted) return;
      setState(() {
        _askCashTender = profile.askCashTender;
        _autoPrintKot = profile.autoPrintKot;
        if (_cart.isEmpty &&
            _issuedNumber == null &&
            _editingUnpaidBill == null) {
          _payment = profile.defaultPaymentMethod;
          _cartCubit.selectOrderType(switch (profile.defaultOrderType) {
            'dining' => OrderType.dining,
            'party' => OrderType.party,
            _ => OrderType.takeaway,
          });
        }
      });
    } catch (_) {
      // Missing migration or offline startup must never block POS.
    }
  }

  Future<void> _load() async {
    if (_catalogRefreshing) return;
    _catalogRefreshing = true;
    final request = ++_loadRequest;
    setState(() {
      _loading = !_hasLoadedCatalog;
      if (!_hasLoadedCatalog) _loadError = null;
    });
    try {
      if (!_hasLoadedCatalog) {
        final cached = await _menu.readCachedCatalog();
        if (!mounted || request != _loadRequest) return;
        if (cached != null &&
            (cached.categories.isNotEmpty || cached.items.isNotEmpty)) {
          final pending = await _offlineOrders.pending();
          if (!mounted || request != _loadRequest) return;
          setState(() {
            _categories = cached.categories;
            _items = _applyPendingStock(cached.items, pending);
            _hasLoadedCatalog = true;
            _offlineMode = true;
            _loadError = null;
            _loading = false;
            _pendingSyncCount = pending.length;
          });
        }
      }

      final catalog = await _menu.refreshCatalog().timeout(
        const Duration(seconds: 12),
      );
      if (!mounted || request != _loadRequest) {
        return;
      }
      final pending = await _offlineOrders.pending();
      final availableItems = _applyPendingStock(catalog.items, pending);
      setState(() {
        _categories = catalog.categories;
        _items = availableItems;
        _hasLoadedCatalog = true;
        _offlineMode = false;
        _loadError = null;
        _loading = false;
      });
      if (mounted) setState(() => _pendingSyncCount = pending.length);
      await _refreshFulfillmentCount();
      unawaited(_syncPendingOrders());
    } catch (e) {
      if (mounted && request == _loadRequest) {
        setState(() {
          _loading = false;
          _offlineMode = true;
          _loadError = _hasLoadedCatalog
              ? null
              : 'Could not load menu. Check connection and database setup.';
        });
      }
      if (request == _loadRequest && !_hasLoadedCatalog) {
        _message('Could not load menu: $e');
      }
    } finally {
      _catalogRefreshing = false;
    }
  }

  List<MenuItem> _applyPendingStock(
    List<MenuItem> source,
    List<PendingOfflineOrder> queued,
  ) {
    final byId = {for (final item in source) item.id: item};
    final deductions = <String, int>{};
    final batchDeductions = <String, int>{};
    for (final order in queued) {
      for (final line in order.items) {
        final id = line['item_id'] as String;
        final item = byId[id];
        final stockBatchId = line['stock_batch_id'] as String?;
        if (stockBatchId != null) {
          final quantity = (line['quantity'] as num).toInt();
          batchDeductions.update(
            stockBatchId,
            (value) => value + quantity,
            ifAbsent: () => quantity,
          );
        }
        final sourceId = item?.effectiveStockSourceId;
        if (item == null || sourceId == null) continue;
        final required =
            (line['quantity'] as num).toInt() * item.stockUnitsPerSale;
        deductions.update(
          sourceId,
          (quantity) => quantity + required,
          ifAbsent: () => required,
        );
      }
    }
    return source
        .map((item) {
          final sourceId = item.effectiveStockSourceId;
          if (sourceId == null || !deductions.containsKey(sourceId)) {
            return item;
          }
          final remainingBase =
              ((item.availableBaseStock ?? 0) - deductions[sourceId]!)
                  .clamp(0, 1 << 30)
                  .toInt();
          final remainingBatches = item.stockPriceBatches
              .map(
                (batch) => StockPriceBatch(
                  id: batch.id,
                  sellingPrice: batch.sellingPrice,
                  remainingQuantity:
                      (batch.remainingQuantity -
                              (batchDeductions[batch.id] ?? 0))
                          .clamp(0, 1 << 30)
                          .toInt(),
                ),
              )
              .where((batch) => batch.remainingQuantity > 0)
              .toList(growable: false);
          return MenuItem(
            id: item.id,
            categoryId: item.categoryId,
            name: item.name,
            price: item.price,
            partySurcharge: item.partySurcharge,
            stockQuantity: remainingBase ~/ item.stockUnitsPerSale,
            stockSourceItemId: item.stockSourceItemId,
            stockSourceName: item.stockSourceName,
            stockUnitsPerSale: item.stockUnitsPerSale,
            sourceStockQuantity: item.usesSharedStock ? remainingBase : null,
            stockPriceBatches: remainingBatches,
            isAvailable: item.isAvailable,
            modifiers: item.modifiers,
          );
        })
        .toList(growable: false);
  }

  Future<void> _add(MenuItem item, [List<SelectedModifier>? selected]) async {
    if (_checkingOut) return;
    if (_issuedNumber != null && !_editingIssued) {
      _message(
        'Use Admin PIN to correct this issued bill, or start a new order.',
      );
      return;
    }
    if (item.modifiers.isNotEmpty && selected == null) {
      final chosen = await showModifierPicker(context, item);
      if (!mounted || chosen == null) return;
      selected = chosen;
    }
    if (!_cartCubit.add(item, modifiers: selected ?? const [])) {
      _message('Only ${item.stockQuantity} available for ${item.name}.');
    }
  }

  void _addSelected(MenuItem item, List<SelectedModifier> modifiers) {
    _add(item, modifiers);
  }

  void _change(String id, int delta) {
    if (_checkingOut) return;
    if (_issuedNumber != null && !_editingIssued) return;
    if (delta > 0) {
      final line = _cart[id]!;
      if (!_cartCubit.add(line.item, modifiers: line.modifiers)) {
        _message(
          'Only ${line.item.stockQuantity} available for ${line.item.name}.',
        );
      }
    } else {
      _cartCubit.decrease(id);
    }
  }

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _choosePrinter() => showPrinterSetupDialog(context, _printer);

  Future<void> _saveUnpaidBill({
    required bool printBill,
    CustomerInvoiceDetails? invoice,
  }) async {
    if (_cart.isEmpty ||
        _checkingOut ||
        _printingIssued ||
        _issuedNumber != null) {
      return;
    }
    setState(() => _printingIssued = true);
    try {
      final wantsPrint = printBill || (invoice?.printKot ?? false);
      final canPrint = wantsPrint && await _printer.isConnected;
      if (printBill && !canPrint && invoice == null) {
        _message('Connect a receipt printer before printing.');
        return;
      }
      final cart = _cartCubit.state;
      final editing = _editingUnpaidBill;
      final billId = editing?['id'] as String? ?? const Uuid().v4();
      final String? discountEventId = cart.discountCents > 0
          ? (_discountEventId.isEmpty ? const Uuid().v4() : _discountEventId)
          : null;
      if (cart.discountCents > 0 && _discountReason.trim().isEmpty) {
        _message(
          'Apply the discount again and enter its reason before saving.',
        );
        return;
      }
      final payload = <String, dynamic>{
        'order_type': cart.orderType.name,
        'items': cart.lines.values
            .map(
              (line) => CheckoutLine(
                itemId: line.item.id,
                quantity: line.quantity,
                unitPrice: line.unitCents / 100,
                stockBatchId: line.stockBatchId,
                partySurcharge: line.item.partySurcharge,
                modifiers: line.modifiers,
              ).toJson(),
            )
            .toList(),
        'display_items': cart.lines.values
            .map(
              (line) => {
                'name': line.item.name,
                'quantity': line.quantity,
                'unit_price': line.unitCentsFor(cart.orderType) / 100,
                'subtotal': line.subtotalCentsFor(cart.orderType) / 100,
                'modifiers': line.modifiers
                    .map(
                      (selected) => {
                        'id': selected.modifier.id,
                        'name': selected.modifier.name,
                        'quantity': selected.quantity,
                        'unit_cents': selected.unitCents,
                      },
                    )
                    .toList(),
              },
            )
            .toList(),
        'discount_amount': cart.discountCents / 100,
        'discount_reason': cart.discountCents > 0 ? _discountReason : '',
        'discount_event_id': discountEventId,
        'total_amount': cart.payableCents / 100,
      };
      final now = DateTime.now().toUtc();
      final currentLines = payload['display_items'] as List<dynamic>;
      var hasPreparationChange = editing == null;
      if (editing == null) {
        payload['pending_batches'] = [
          PendingOrderBatch.initial(currentLines, now),
        ];
      } else {
        final batches = List<dynamic>.from(editing['pending_batches'] as List);
        final change = PendingOrderBatch.difference(
          editing['display_items'] as List<dynamic>,
          currentLines,
          now,
        );
        hasPreparationChange = change != null;
        if (change != null) batches.add(change);
        payload['pending_batches'] = batches;
      }
      final int orderNumber;
      String? invoiceNumber;
      if (editing == null) {
        if (invoice != null) {
          final result = await _unpaidBills.saveCustomerInvoice(
            bill: {'id': billId, ...payload},
            customerName: invoice.customerName,
            customerContact: invoice.contact,
            dueDate: invoice.dueDate,
            invoiceNote: invoice.note,
          );
          orderNumber = (result['order_number'] as num).toInt();
          invoiceNumber = result['invoice_number'] as String;
        } else {
          orderNumber = await _unpaidBills.save({'id': billId, ...payload});
        }
      } else {
        orderNumber = (editing['order_number'] as num).toInt();
        await _unpaidBills.update(
          billId,
          (editing['revision'] as num).toInt(),
          payload,
        );
      }
      _cartCubit.clear();
      _editingUnpaidBill = null;
      _discountReason = '';
      _discountEventId = '';
      await _refreshFulfillmentCount();
      String? printError;
      if (canPrint) {
        try {
          final receiptLines = cart.lines.values
              .map(
                (line) => ReceiptLine(
                  line.item.name,
                  line.quantity,
                  line.unitCentsFor(cart.orderType) / 100,
                  storedSubtotal: line.subtotalCentsFor(cart.orderType) / 100,
                  modifiers: line.modifiers
                      .map(
                        (selected) => ReceiptModifier(
                          id: selected.modifier.id,
                          name: selected.modifier.name,
                          quantity: selected.quantity,
                          unitCents: selected.unitCents,
                        ),
                      )
                      .toList(),
                ),
              )
              .toList();
          if (invoiceNumber == null) {
            await _printer.printReceipt(
              orderNumber: orderNumber,
              orderLabel: 'ORDER #$orderNumber - UNPAID',
              dateTime: DateTime.now(),
              lines: receiptLines,
              total: cart.payableCents / 100,
              subtotal: cart.totalCents / 100,
              discount: cart.discountCents / 100,
              orderType: cart.orderType.name,
              paymentMethod: 'pending',
            );
          } else if (printBill) {
            await _printer.printInvoice(
              orderNumber: orderNumber,
              dateTime: DateTime.now(),
              lines: receiptLines,
              total: cart.payableCents / 100,
              subtotal: cart.totalCents / 100,
              discount: cart.discountCents / 100,
              orderType: cart.orderType.name,
              paymentMethod: 'pending',
              invoiceNumber: invoiceNumber,
              customerName: invoice?.customerName,
              customerContact: invoice?.contact,
              dueDate: invoice == null
                  ? null
                  : BusinessDate.iso(invoice.dueDate),
              invoiceNote: invoice?.note,
              paymentStatus: 'UNPAID',
              printKotAlso: invoice?.printKot ?? false,
            );
          } else {
            await _printer.printKot(
              orderNumber: orderNumber,
              dateTime: DateTime.now(),
              lines: receiptLines,
              orderType: cart.orderType.name,
            );
          }
        } catch (error) {
          printError = error.toString();
        }
      }
      _message(
        invoiceNumber != null
            ? printError != null
                  ? 'Invoice $invoiceNumber saved, but printing failed: $printError'
                  : printBill && canPrint
                  ? 'Invoice $invoiceNumber issued and printed.'
                  : wantsPrint && !canPrint
                  ? 'Invoice $invoiceNumber saved. Printer is not connected.'
                  : invoice?.printKot == true
                  ? 'Invoice $invoiceNumber saved and KOT printed.'
                  : 'Invoice $invoiceNumber saved. Record its payment from Invoices.'
            : printError != null
            ? 'Unpaid order #$orderNumber saved, but printing failed: $printError'
            : printBill
            ? editing == null
                  ? 'Order #$orderNumber saved and printed as unpaid.'
                  : hasPreparationChange
                  ? 'Order #$orderNumber updated and printed. New changes are in Pending.'
                  : 'Order #$orderNumber updated and printed.'
            : editing == null
            ? 'Order #$orderNumber saved as unpaid.'
            : hasPreparationChange
            ? 'Order #$orderNumber updated. New changes are in Pending.'
            : 'Order #$orderNumber updated.',
      );
    } catch (error) {
      _message(
        invoice == null
            ? 'Could not complete unpaid bill: $error. Check Unpaid bills before retrying.'
            : 'Could not issue customer invoice: $error. Check Invoices before retrying.',
      );
    } finally {
      if (mounted) setState(() => _printingIssued = false);
    }
  }

  Future<void> _issueCustomerInvoice() async {
    if (_cart.isEmpty ||
        _checkingOut ||
        _printingIssued ||
        _issuedNumber != null) {
      return;
    }
    final details = await showCustomerInvoiceDetailsDialog(context);
    if (!mounted || details == null) return;
    await _saveUnpaidBill(printBill: details.printAfterSave, invoice: details);
  }

  Future<void> _showInvoices() async {
    await showCustomerInvoicesDialog(context, onChanged: _refreshInvoiceCount);
  }

  Future<void> _refreshInvoiceCount() async {
    try {
      final count = await _customerInvoices.unpaidCount();
      if (mounted) setState(() => _invoiceCount = count);
    } catch (_) {
      // Keep the last count if the invoice table is temporarily unavailable.
    }
  }

  Future<void> _showUnpaidBills() async {
    if (_editingUnpaidBill != null) {
      _message(
        'Save or clear the current unpaid order before opening the list.',
      );
      return;
    }
    try {
      final allBills = await _unpaidBills.pending();
      Set<String> invoiceIds = {};
      try {
        invoiceIds = (await _customerInvoices.unpaidInvoices())
            .map((invoice) => invoice['unpaid_bill_id'] as String?)
            .whereType<String>()
            .toSet();
      } catch (_) {
        // Keep the standard unpaid-bill flow available before migration.
      }
      final bills = allBills
          .where((bill) => !invoiceIds.contains(bill['id']))
          .toList();
      if (!mounted) return;
      await showPosDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, refresh) => AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 16,
            ),
            title: PosDialogHeader(
              icon: Icons.receipt_long_outlined,
              title: 'Unpaid bills',
              subtitle: '${bills.length} bills awaiting payment',
              onClose: () => Navigator.pop(dialogContext),
            ),
            content: SizedBox(
              width: 500,
              height: posDialogListHeight(
                context,
                rowCount: bills.length,
                estimatedRowHeight: 152,
                maxHeight: 390,
              ),
              child: bills.isEmpty
                  ? const Text('No unpaid bills.')
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: bills.length,
                      itemBuilder: (context, index) {
                        final bill = bills[index];
                        final id = bill['id'] as String;
                        final orderNumber = (bill['order_number'] as num)
                            .toInt();
                        final total = (bill['total_amount'] as num).toDouble();
                        final orderedAt = DateTime.parse(
                          bill['created_at'] as String,
                        );
                        return PosDialogTile(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ListTile(
                                title: Text(
                                  'Order #$orderNumber · ${bill['order_type']}',
                                ),
                                subtitle: Text(
                                  '${sriLankaDateTime(orderedAt)} · ${(bill['display_items'] as List).map((item) {
                                    final line = item as Map<String, dynamic>;
                                    return '${line['name']} x${line['quantity']}';
                                  }).join(', ')}\nRs. ${total.toStringAsFixed(2)}',
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                                child: Wrap(
                                  alignment: WrapAlignment.end,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 4,
                                  children: [
                                    IconButton(
                                      tooltip: 'Edit unpaid order',
                                      icon: const Icon(Icons.edit_outlined),
                                      onPressed: () async {
                                        final allowed =
                                            await showAdminPasscodeDialog(
                                              context,
                                            );
                                        if (!mounted ||
                                            !dialogContext.mounted ||
                                            !allowed) {
                                          return;
                                        }
                                        if (_editUnpaidBill(bill)) {
                                          Navigator.pop(dialogContext);
                                        }
                                      },
                                    ),
                                    IconButton(
                                      tooltip: 'Reprint unpaid bill',
                                      icon: const Icon(Icons.print_outlined),
                                      onPressed: () async {
                                        try {
                                          final lines =
                                              (bill['display_items'] as List)
                                                  .cast<Map<String, dynamic>>();
                                          await _printer.printReceipt(
                                            orderNumber: orderNumber,
                                            orderLabel:
                                                'ORDER #$orderNumber - UNPAID',
                                            dateTime: DateTime.parse(
                                              bill['created_at'] as String,
                                            ),
                                            lines: lines
                                                .map(
                                                  (line) => ReceiptLine(
                                                    line['name'] as String,
                                                    (line['quantity'] as num)
                                                        .toInt(),
                                                    (line['unit_price'] as num)
                                                        .toDouble(),
                                                    storedSubtotal:
                                                        (line['subtotal']
                                                                as num)
                                                            .toDouble(),
                                                    modifiers: (line['modifiers'] as List).map((
                                                      raw,
                                                    ) {
                                                      final modifier =
                                                          raw
                                                              as Map<
                                                                String,
                                                                dynamic
                                                              >;
                                                      return ReceiptModifier(
                                                        id:
                                                            modifier['id']
                                                                as String?,
                                                        name:
                                                            modifier['name']
                                                                as String,
                                                        quantity:
                                                            (modifier['quantity']
                                                                    as num)
                                                                .toInt(),
                                                        unitCents:
                                                            (modifier['unit_cents']
                                                                    as num)
                                                                .toInt(),
                                                      );
                                                    }).toList(),
                                                  ),
                                                )
                                                .toList(),
                                            total: total,
                                            subtotal:
                                                total +
                                                (bill['discount_amount'] as num)
                                                    .toDouble(),
                                            discount:
                                                (bill['discount_amount'] as num)
                                                    .toDouble(),
                                            orderType:
                                                bill['order_type'] as String,
                                            paymentMethod: 'pending',
                                          );
                                          _message(
                                            'Unpaid bill sent to printer.',
                                          );
                                        } catch (error) {
                                          _message('Reprint failed: $error');
                                        }
                                      },
                                    ),
                                    PopupMenuButton<bool>(
                                      tooltip: 'Record payment',
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        side: BorderSide(
                                          color: Theme.of(
                                            dialogContext,
                                          ).dividerColor.withValues(alpha: .2),
                                        ),
                                      ),
                                      color: Theme.of(dialogContext).cardColor,
                                      elevation: 6,
                                      popUpAnimationStyle: const AnimationStyle(
                                        duration: Duration(milliseconds: 180),
                                        curve: Curves.easeOutCubic,
                                      ),
                                      onSelected: (printReceipt) async {
                                        final number =
                                            await _recordUnpaidPayment(
                                              bill,
                                              printReceipt: printReceipt,
                                            );
                                        if (number == null ||
                                            !dialogContext.mounted) {
                                          return;
                                        }
                                        bills.removeWhere(
                                          (entry) => entry['id'] == id,
                                        );
                                        refresh(() {});
                                      },
                                      itemBuilder: (_) => const [
                                        PopupMenuItem(
                                          value: false,
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.payments_outlined,
                                                size: 18,
                                              ),
                                              SizedBox(width: 10),
                                              Text('Record payment only'),
                                            ],
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: true,
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.print_outlined,
                                                size: 18,
                                              ),
                                              SizedBox(width: 10),
                                              Text('Pay & print receipt'),
                                            ],
                                          ),
                                        ),
                                      ],
                                      child: const Padding(
                                        padding: EdgeInsets.all(8),
                                        child: Text('Record payment ▾'),
                                      ),
                                    ),
                                  ],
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
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      );
    } catch (error) {
      _message('Could not load unpaid bills: $error');
    }
  }

  bool _editUnpaidBill(Map<String, dynamic> bill) {
    if (_cart.isNotEmpty || _issuedNumber != null) {
      _message('Start a new empty cart before editing an unpaid order.');
      return false;
    }
    final catalog = {for (final item in _items) item.id: item};
    final lines = <String, CartLine>{};
    for (final raw in bill['items'] as List) {
      final saved = raw as Map<String, dynamic>;
      final item = catalog[saved['item_id'] as String];
      if (item == null) {
        _message('This item is no longer in the menu. Refresh and retry.');
        return false;
      }
      final modifiersById = {
        for (final modifier in item.modifiers) modifier.id: modifier,
      };
      final modifiers = <SelectedModifier>[];
      for (final rawModifier in saved['modifiers'] as List) {
        final selected = rawModifier as Map<String, dynamic>;
        final modifier = modifiersById[selected['modifier_id'] as String];
        if (modifier == null) {
          _message(
            'A saved extra is no longer in the menu. Refresh and retry.',
          );
          return false;
        }
        modifiers.add(
          SelectedModifier(
            modifier: modifier,
            quantity: (selected['quantity'] as num).toInt(),
          ),
        );
      }
      final stockBatchId = saved['stock_batch_id'] as String?;
      final savedUnitPrice = (saved['unit_price'] as num?)?.toDouble();
      lines[CartCubit.lineKey(
        item.id,
        modifiers,
        stockBatchId: stockBatchId,
      )] = CartLine(
        item: item,
        quantity: (saved['quantity'] as num).toInt(),
        modifiers: modifiers,
        stockBatchId: stockBatchId,
        baseUnitCents: savedUnitPrice == null
            ? null
            : (savedUnitPrice * 100).round(),
      );
    }
    _cartCubit.loadUnpaid(
      lines,
      orderType: OrderType.values.byName(bill['order_type'] as String),
      discountCents: ((bill['discount_amount'] as num).toDouble() * 100)
          .round(),
    );
    _discountReason = bill['discount_reason'] as String? ?? '';
    _discountEventId = bill['discount_event_id'] as String? ?? '';
    setState(() => _editingUnpaidBill = bill);
    _message(
      'Editing order #${bill['order_number']}. Save changes before taking payment.',
    );
    return true;
  }

  Future<int?> _recordUnpaidPayment(
    Map<String, dynamic> bill, {
    required bool printReceipt,
  }) async {
    if (printReceipt && !await _printer.isConnected) {
      _message(
        'Connect a receipt printer before choosing Pay & print receipt.',
      );
      return null;
    }
    if (!mounted) return null;
    final payment = await showPosDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: PosDialogHeader(
          icon: Icons.payments_outlined,
          title: 'Payment method',
          subtitle: 'Record how this unpaid bill was settled',
          onClose: () => Navigator.pop(dialogContext),
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final method in ['cash', 'card', 'transfer'])
                PosDialogTile(
                  onTap: () => Navigator.pop(dialogContext, method),
                  child: ListTile(
                    leading: Icon(switch (method) {
                      'cash' => Icons.payments_outlined,
                      'card' => Icons.credit_card_outlined,
                      _ => Icons.account_balance_outlined,
                    }),
                    title: Text(method.toUpperCase()),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (payment == null || !mounted) return null;
    final total = (bill['total_amount'] as num).toDouble();
    final cash = payment == 'cash'
        ? await showCashTenderDialog(context, (total * 100).round())
        : null;
    if (!mounted || (payment == 'cash' && cash == null)) return null;

    late final int number;
    try {
      final discountCents =
          (((bill['discount_amount'] as num?)?.toDouble() ?? 0) * 100).round();
      var discountReason = (bill['discount_reason'] as String? ?? '').trim();
      var discountEventId = bill['discount_event_id'] as String? ?? '';
      if (discountCents > 0 && discountReason.isEmpty) {
        final legacyReason = await _requestDiscountReason();
        if (!mounted || legacyReason == null) return null;
        if (!await showAdminPasscodeDialog(context) || !mounted) return null;
        discountReason = legacyReason;
        discountEventId = const Uuid().v4();
      }
      number = await _unpaidBills.settle(bill['id'] as String, payment, cash);
      if (discountCents > 0) {
        try {
          await _orders.logAppliedDiscount(
            orderNumber: number,
            discountCents: discountCents,
            reason: discountReason,
            eventId: discountEventId.isEmpty
                ? const Uuid().v4()
                : discountEventId,
          );
        } catch (error) {
          _message(
            'Payment was saved, but the discount audit could not be recorded: $error',
          );
        }
      }
    } catch (error) {
      _message('Payment could not be recorded: $error');
      return null;
    }

    if (bill['issued_at'] == null) {
      try {
        final batches = bill['pending_batches'] as List;
        for (var index = 0; index < batches.length; index++) {
          final batch = batches[index] as Map;
          if (batch['issued_at'] != null) continue;
          await _fulfillmentStore.add(
            PendingFulfillment(
              orderNumber: number,
              orderType: bill['order_type'] as String,
              totalCents: (total * 100).round(),
              createdAt: DateTime.parse(batch['at'] as String).toUtc(),
              itemSummary: (batch['changes'] as List).map((raw) {
                final change = raw as Map;
                final action = change['kind'] == 'remove'
                    ? 'Cancel'
                    : 'Prepare';
                return '$action ${change['name']} x${change['quantity']}';
              }).toList(),
              batchId: '${bill['id']}:$index',
              isUpdate: batch['source'] == 'update',
            ),
          );
        }
      } catch (error) {
        _message('Payment saved, but Pending could not update: $error');
      }
    }
    if (payment == 'cash') {
      try {
        if (await _printer.isConnected) await _printer.openCashDrawer();
      } catch (error) {
        _message('Cash drawer did not open: $error');
      }
    }
    if (printReceipt) {
      try {
        final receipt = await OrderHistoryRepository(
          Supabase.instance.client,
        ).receipt(number: number);
        // The food was already sent to the kitchen when the unpaid order was
        // placed. Settling it later only needs a customer receipt.
        await _printer.printOrderReceipt(receipt, printKot: false);
        _message('Bill #$number paid; receipt sent to printer.');
      } catch (error) {
        _message(
          'Bill #$number paid. Receipt printing failed: $error. Reprint from Order History.',
        );
      }
    } else {
      _message('Bill #$number paid and saved. No receipt printed.');
    }
    await _load();
    return number;
  }

  Future<String?> _requestDiscountReason() async {
    final controller = TextEditingController();
    try {
      return await showPosDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Discount reason'),
          content: SizedBox(
            width: 360,
            child: TextField(
              controller: controller,
              autofocus: true,
              maxLength: 160,
              minLines: 1,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Reason for discount',
                hintText: 'Required to settle this discounted bill',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final reason = controller.text.trim();
                if (reason.isNotEmpty) Navigator.pop(dialogContext, reason);
              },
              child: const Text('Continue'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _checkout({bool printBill = false}) async {
    if (_cart.isEmpty ||
        _checkingOut ||
        (_issuedNumber != null && !_editingIssued)) {
      return;
    }
    final wasCorrection = _editingIssued;
    String? customerPhone;
    if (!wasCorrection) {
      try {
        final customerHistoryEnabled = await _customers.isEnabled();
        if (!mounted) return;
        if (customerHistoryEnabled) {
          customerPhone = await showCustomerPhoneDialog(context);
          if (!mounted) return;
        }
      } catch (_) {
        // Customer history is optional; a missing migration must never block a sale.
      }
    }
    if (!mounted) return;
    final cashReceivedCents = _payment == 'cash' && _askCashTender
        ? await showCashTenderDialog(
            context,
            _cartCubit.state.payableCents,
            initialCents: wasCorrection
                ? _issuedReceipt?.order.cashReceivedCents
                : null,
          )
        : null;
    if (!mounted) return;
    final splitPayments = _payment == 'split'
        ? await showSplitPaymentDialog(context, _cartCubit.state.payableCents)
        : null;
    if (!mounted ||
        (_payment == 'cash' && _askCashTender && cashReceivedCents == null) ||
        (_payment == 'split' && splitPayments == null)) {
      return;
    }
    final discountAuditRequired =
        _cartCubit.state.discountCents > 0 && _discountEventId.isNotEmpty;
    if (discountAuditRequired &&
        (_discountReason.trim().isEmpty || _discountEventId.isEmpty)) {
      _message(
        'Apply the discount again and enter its reason before checkout.',
      );
      return;
    }
    setState(() => _checkingOut = true);
    try {
      final clientOrderId = const Uuid().v4();
      final lines = _cart.values
          .map(
            (v) => CheckoutLine(
              itemId: v.item.id,
              quantity: v.quantity,
              unitPrice: v.unitCents / 100,
              stockBatchId: v.stockBatchId,
              partySurcharge: v.item.partySurcharge,
              modifiers: v.modifiers,
            ),
          )
          .toList();
      final orderType = _cartCubit.state.orderType;
      final discountCents = _cartCubit.state.discountCents;
      final discountReason = _discountReason.trim();
      final discountEventId = _discountEventId;
      var offlineReceipt = false;
      late final int number;
      if (_editingIssued) {
        if (_payment == 'split') {
          throw StateError('Split payment is available for new bills only.');
        }
        number = await _orders.correctIssuedOrder(
          _issuedReceipt!.order.id,
          lines,
          _payment,
          orderType: orderType.name,
          discountCents: discountCents,
          cashReceivedCents: cashReceivedCents,
        );
      } else {
        try {
          number = _payment == 'split'
              ? await _orders.checkoutSplit(
                  lines,
                  splitPayments!,
                  orderType: orderType.name,
                  discountCents: discountCents,
                  clientOrderId: clientOrderId,
                )
              : await _orders.checkout(
                  lines,
                  _payment,
                  orderType: orderType.name,
                  discountCents: discountCents,
                  clientOrderId: clientOrderId,
                  cashReceivedCents: cashReceivedCents,
                );
        } catch (error) {
          if (!OrderRepository.isNetworkFailure(error)) rethrow;
          final now = DateTime.now().toUtc();
          final pending = await _offlineOrders.enqueue({
            'client_order_id': clientOrderId,
            'local_number': -now.millisecondsSinceEpoch,
            'created_at': now.toIso8601String(),
            'order_type': orderType.name,
            'payment_method': _payment,
            'discount_cents': discountCents,
            'discount_reason': discountReason,
            'discount_event_id': discountEventId,
            'total_cents': _cartCubit.state.payableCents,
            'cash_received_cents': cashReceivedCents,
            'items': _cart.values
                .map(
                  (line) => {
                    'item_id': line.item.id,
                    if (line.stockBatchId != null)
                      'stock_batch_id': line.stockBatchId,
                    'name': line.item.name,
                    'quantity': line.quantity,
                    'unit_price_cents': line.unitCentsFor(orderType),
                    'base_unit_price_cents': line.unitCents,
                    'party_surcharge_cents': (line.item.partySurcharge * 100)
                        .round(),
                    'subtotal_cents': line.subtotalCentsFor(orderType),
                    'modifiers': line.modifiers
                        .map(
                          (selected) => {
                            'modifier_id': selected.modifier.id,
                            'name': selected.modifier.name,
                            'quantity': selected.quantity,
                            'unit_price_cents': selected.unitCents,
                          },
                        )
                        .toList(),
                  },
                )
                .toList(),
          });
          number = pending.localNumber;
          offlineReceipt = true;
          if (mounted) {
            setState(() {
              _offlineMode = true;
              _pendingSyncCount++;
              _issuedReceipt = pending.receipt;
            });
          }
        }
      }
      if (!mounted) return;
      String? discountAuditWarning;
      if (!offlineReceipt && discountAuditRequired) {
        try {
          await _orders.logAppliedDiscount(
            orderNumber: number,
            discountCents: discountCents,
            reason: discountReason,
            eventId: discountEventId,
          );
        } catch (error) {
          discountAuditWarning =
              ' Discount audit could not be recorded: $error';
        }
      }
      setState(() {
        _issuedNumber = number;
        _editingIssued = false;
        _editingUnpaidBill = null;
      });
      if (!wasCorrection) {
        await _addToFulfillment(number);
        if (!offlineReceipt &&
            customerPhone != null &&
            customerPhone.isNotEmpty) {
          try {
            await _customers.linkOrder(number, customerPhone);
          } catch (error) {
            _message(
              'Bill #$number saved, but customer history was not linked: $error',
            );
          }
        }
      }
      await _load();
      String? drawerWarning;
      if (!offlineReceipt && !wasCorrection && _payment == 'cash') {
        try {
          if (await _printer.isConnected) await _printer.openCashDrawer();
        } catch (error) {
          drawerWarning = ' Cash drawer did not open: $error';
        }
      }
      try {
        final receipt = offlineReceipt
            ? _issuedReceipt!
            : await OrderHistoryRepository(
                Supabase.instance.client,
              ).receipt(number: number);
        if (mounted) setState(() => _issuedReceipt = receipt);
        if (printBill && await _printer.isConnected) {
          await _printer.printOrderReceipt(receipt, printKot: _autoPrintKot);
          _message(
            offlineReceipt
                ? 'Offline bill ${receipt.order.displayNumber} saved on this tablet and printed. It will sync when the internet returns.'
                : 'Bill #$number saved; receipt sent to printer.${drawerWarning ?? ''}${discountAuditWarning ?? ''}',
          );
        } else {
          _message(
            offlineReceipt
                ? 'Offline bill ${receipt.order.displayNumber} saved on this tablet and awaiting sync.${printBill ? ' Connect a printer to print it.' : ''}'
                : 'Bill #$number saved.${printBill ? ' Connect a printer to print it.' : ''}${drawerWarning ?? ''}${discountAuditWarning ?? ''}',
          );
        }
      } catch (e) {
        _message(
          'Bill #$number saved. Printing is optional; check printer or reprint from Order History. ${e is PostgrestException ? historyError(e) : ''}${drawerWarning ?? ''}',
        );
      }
    } catch (e) {
      if (wasCorrection &&
          e is PostgrestException &&
          e.code == '42501' &&
          e.message.contains('correct_issued_order')) {
        _message(
          'Correction access is missing. Run supabase/correct_issued_order_development.sql in Supabase SQL Editor after correct_issued_order.sql, then retry. The saved bill was not changed.',
        );
      } else {
        _message('Checkout could not be confirmed: $e');
      }
      // Refresh stale stock/prices while preserving the cart for correction.
      await _load();
    } finally {
      if (mounted) setState(() => _checkingOut = false);
    }
  }

  Future<void> _printIssued({required bool kot}) async {
    if (_issuedNumber == null ||
        _editingIssued ||
        _checkingOut ||
        _printingIssued) {
      return;
    }
    setState(() => _printingIssued = true);
    try {
      final receipt =
          _issuedReceipt ??
          await OrderHistoryRepository(
            Supabase.instance.client,
          ).receipt(number: _issuedNumber);
      if (mounted) setState(() => _issuedReceipt = receipt);
      if (!await _printer.isConnected) {
        _message('Connect a receipt printer before printing.');
        return;
      }
      if (kot) {
        await _printer.printOrderKot(receipt);
      } else {
        await _printer.printOrderReceipt(receipt, printKot: _autoPrintKot);
      }
      _message(kot ? 'KOT sent to printer.' : 'Bill sent to printer.');
    } catch (error) {
      _message('Printing failed: $error');
    } finally {
      if (mounted) setState(() => _printingIssued = false);
    }
  }

  Future<void> _syncPendingOrders({bool showResult = false}) async {
    if (_syncingPending || !mounted) return;
    _syncingPending = true;
    try {
      final queued = await _offlineOrders.pending();
      if (mounted && queued.length != _pendingSyncCount) {
        setState(() => _pendingSyncCount = queued.length);
      }
      for (final pending in queued) {
        try {
          final serverNumber = await _orders.syncOfflineOrder(pending);
          if (pending.discountCents > 0) {
            await _orders.logAppliedDiscount(
              orderNumber: serverNumber,
              discountCents: pending.discountCents,
              reason: pending.discountReason,
              eventId: pending.discountEventId,
            );
          }
          await _offlineOrders.remove(pending.clientOrderId);
          if (!mounted) return;
          setState(
            () => _pendingSyncCount = (_pendingSyncCount - 1)
                .clamp(0, 1 << 30)
                .toInt(),
          );
          if (_issuedReceipt?.order.id == pending.clientOrderId) {
            try {
              final syncedReceipt = await OrderHistoryRepository(
                Supabase.instance.client,
              ).receipt(number: serverNumber);
              if (mounted &&
                  _issuedReceipt?.order.id == pending.clientOrderId) {
                setState(() {
                  _issuedNumber = serverNumber;
                  _issuedReceipt = syncedReceipt;
                });
              }
            } catch (_) {
              // The sale is committed; keep the local receipt if history read fails.
            }
          }
          if (showResult) {
            _message('Offline bill #$serverNumber synced successfully.');
          }
        } catch (error) {
          await _offlineOrders.recordFailure(pending.clientOrderId, error);
          if (showResult) _message('Offline bills remain queued: $error');
          break;
        }
      }
      if (mounted) {
        final remaining = await _offlineOrders.pending();
        setState(() => _pendingSyncCount = remaining.length);
      }
    } finally {
      _syncingPending = false;
    }
  }

  Future<void> _refreshFulfillmentCount() async {
    await _fulfillmentStore.clearOld();
    final orders = await _fulfillmentStore.pending();
    var unpaidCount = _unpaidBillCount;
    var unpaidPendingCount = 0;
    var invoiceCount = _invoiceCount;
    Set<String> invoiceBillIds = {};
    try {
      final invoices = await _customerInvoices.unpaidInvoices();
      invoiceCount = invoices.length;
      invoiceBillIds = invoices
          .map((invoice) => invoice['unpaid_bill_id'] as String?)
          .whereType<String>()
          .toSet();
    } catch (_) {
      // Invoice counts are refreshed when the feature migration is installed.
    }
    try {
      final unpaid = await _unpaidBills.pending();
      unpaidCount = unpaid
          .where((bill) => !invoiceBillIds.contains(bill['id']))
          .length;
      unpaidPendingCount = unpaid.fold<int>(0, (count, bill) {
        if (bill['issued_at'] != null) return count;
        return count +
            (bill['pending_batches'] as List)
                .where((batch) => (batch as Map)['issued_at'] == null)
                .length;
      });
    } catch (_) {
      // Retain the local handover count when offline.
    }
    if (mounted) {
      setState(() {
        _unpaidBillCount = unpaidCount;
        _invoiceCount = invoiceCount;
        _pendingFulfillmentCount = orders.length + unpaidPendingCount;
      });
    }
  }

  Future<void> _addToFulfillment(int orderNumber) async {
    final summary = _cart.values
        .map((line) => '${line.item.name} x${line.quantity}')
        .toList();
    await _fulfillmentStore.add(
      PendingFulfillment(
        orderNumber: orderNumber,
        orderType: _cartCubit.state.orderType.name,
        totalCents: _cartCubit.state.payableCents,
        createdAt: DateTime.now().toUtc(),
        itemSummary: summary,
      ),
    );
    await _refreshFulfillmentCount();
  }

  Future<void> _showPendingOrders() async {
    if (!mounted) return;
    await showPendingOrdersDialog(
      context,
      _fulfillmentStore,
      unpaidBills: _unpaidBills,
      onChanged: () => _refreshFulfillmentCount(),
    );
  }

  Future<void> _showPendingBills() async {
    final pending = await _offlineOrders.pending();
    if (!mounted) return;
    await showPosDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: PosDialogHeader(
          icon: Icons.cloud_off_outlined,
          title: 'Offline bills',
          subtitle: '${pending.length} bills waiting to sync',
          onClose: () => Navigator.pop(dialogContext),
        ),
        content: SizedBox(
          width: 560,
          height: posDialogListHeight(
            dialogContext,
            rowCount: pending.length,
            estimatedRowHeight: 92,
            maxHeight: 380,
          ),
          child: pending.isEmpty
              ? const Center(child: Text('No bills are waiting to sync.'))
              : ListView.separated(
                  itemCount: pending.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (context, index) {
                    final bill = pending[index];
                    return PosDialogTile(
                      child: ListTile(
                        title: Text(
                          '${bill.localLabel} · Rs. ${(bill.totalCents / 100).toStringAsFixed(2)}',
                        ),
                        subtitle: Text(
                          '${bill.createdAt.toLocal()} · ${bill.orderType} · ${bill.lastError.isEmpty ? 'Waiting for connection' : bill.lastError}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          tooltip: 'Print local receipt',
                          onPressed: () async {
                            try {
                              await _printer.printOrderReceipt(bill.receipt);
                            } catch (error) {
                              if (mounted) {
                                _message('Could not print local bill: $error');
                              }
                            }
                          },
                          icon: const Icon(Icons.print_outlined),
                        ),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(dialogContext);
              await _syncPendingOrders(showResult: true);
            },
            icon: const Icon(Icons.sync),
            label: const Text('Sync now'),
          ),
        ],
      ),
    );
  }

  Future<void> _discount() async {
    if (_issuedNumber != null && !_editingIssued) return;
    final selection = await showPosDialog<DiscountSelection>(
      barrierDismissible: true,
      context: context,
      builder: (_) => DiscountDialog(
        subtotalCents: _cartCubit.state.totalCents,
        discountCents: _cartCubit.state.discountCents,
      ),
    );
    if (!mounted || selection == null) return;
    if (selection.cents == 0) {
      _cartCubit.setDiscount(0);
      setState(() {
        _discountReason = '';
        _discountEventId = '';
      });
      return;
    }
    final allowed = await showAdminPasscodeDialog(context);
    if (!mounted || !allowed) return;
    _cartCubit.setDiscount(selection.cents);
    final eventId = const Uuid().v4();
    setState(() {
      _discountReason = selection.reason;
      _discountEventId = eventId;
    });
  }

  Future<void> _clearBill() async {
    if (_checkingOut ||
        (_cart.isEmpty &&
            _issuedNumber == null &&
            _editingUnpaidBill == null)) {
      return;
    }
    final result = await showPosDialog<bool>(
      barrierDismissible: true,
      context: context,
      builder: (context) => AlertDialog(
        title: PosDialogHeader(
          icon: Icons.delete_sweep_outlined,
          title: _issuedNumber == null
              ? 'Clear current bill?'
              : 'Start a new order?',
          subtitle: 'Review before changing the current cart',
          onClose: () => Navigator.pop(context, false),
        ),
        content: Text(
          _issuedNumber == null
              ? 'All items and the discount will be removed.'
              : _issuedNumber! < 0
              ? 'Offline bill LOCAL-${_issuedNumber!.abs()} remains on this tablet and will sync when the internet returns.'
              : 'Bill #$_issuedNumber stays saved. You can find it later in Order History.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear bill'),
          ),
        ],
      ),
    );
    if (mounted && result == true) {
      _cartCubit.clear();
      setState(() {
        _issuedReceipt = null;
        _issuedNumber = null;
        _editingIssued = false;
        _editingUnpaidBill = null;
        _discountReason = '';
        _discountEventId = '';
      });
    }
  }

  Future<void> _correctIssued() async {
    if (_issuedNumber == null ||
        _issuedNumber! < 0 ||
        _editingIssued ||
        _checkingOut) {
      return;
    }
    final allowed = await showAdminPasscodeDialog(context);
    if (!mounted || !allowed) return;
    if (_issuedReceipt == null) {
      try {
        final receipt = await OrderHistoryRepository(
          Supabase.instance.client,
        ).receipt(number: _issuedNumber);
        if (!mounted) return;
        _issuedReceipt = receipt;
      } catch (e) {
        _message(
          'Could not load issued bill for correction: ${historyError(e)}',
        );
        return;
      }
    }
    setState(() => _editingIssued = true);
    _message('Edit bill #$_issuedNumber, then save it or save and print it.');
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<CartCubit, CartState>(
    bloc: _cartCubit,
    builder: (context, state) => PosWorkspace(
      categories: _categories,
      items: _items,
      cart: state,
      loading: _loading,
      busy: _checkingOut || _printingIssued,
      categoryId: _categoryId,
      categoriesVisible: _categoriesVisible,
      onToggleCategories: () =>
          setState(() => _categoriesVisible = !_categoriesVisible),
      search: _search,
      payment: _payment,
      onUnpaidBills: _showUnpaidBills,
      onInvoices: _showInvoices,
      invoiceCount: _invoiceCount,
      onIssueInvoiceOrder: _issueCustomerInvoice,
      editingUnpaid: _editingUnpaidBill != null,
      unpaidBillCount: _unpaidBillCount,
      error: _loadError,
      offlineMode: _offlineMode,
      pendingSyncCount: _pendingSyncCount,
      onPendingBills: _showPendingBills,
      onPendingOrders: _showPendingOrders,
      pendingFulfillmentCount: _pendingFulfillmentCount,
      onCategory: (id) => setState(() => _categoryId = id),
      onSearch: (text) => setState(() => _search = text),
      onAdd: _add,
      onAddSelection: _addSelected,
      onDecrease: (id) => _change(id, -1),
      onModifierQuantityChange: (lineId, modifierId, delta) =>
          _cartCubit.changeModifierQuantity(lineId, modifierId, delta),
      onRemove: (id) {
        if (_issuedNumber == null || _editingIssued) _cartCubit.remove(id);
      },
      onClear: _clearBill,
      onDiscount: _discount,
      onOrderType: (type) {
        if (_issuedNumber == null || _editingIssued) {
          _cartCubit.selectOrderType(type);
        }
      },
      onPayment: (value) {
        if (_issuedNumber == null || _editingIssued) {
          setState(() => _payment = value);
        }
      },
      onCheckout: () => _checkout(),
      onCheckoutAndPrint: () => _checkout(printBill: true),
      onPrintUnpaidBill: () => _saveUnpaidBill(printBill: true),
      onSaveUnpaidOrder: () => _saveUnpaidBill(printBill: false),
      onPrintIssuedBill: () => _printIssued(kot: false),
      onPrintIssuedKot: () => _printIssued(kot: true),
      issuedNumber: _issuedNumber,
      editingIssued: _editingIssued,
      onCorrectIssued: _correctIssued,
      onPrinter: _choosePrinter,
      onRefresh: _load,
      onAdmin: () => _openAdmin(
        (_) => AdminHomePage(onSignOut: _signOut),
        refreshMenu: true,
      ),
      onCashDrawer: _openCashDrawer,
      onSignOut: _signOut,
      lowStockCount: _items
          .where((item) => item.isLowStock || item.isSoldOut)
          .length,
      onLowStockAlerts: _showLowStockAlerts,
    ),
  );

  Future<void> _showLowStockAlerts() => showPosDialog<void>(
    context: context,
    builder: (_) => LowStockAlertsDialog(items: _items),
  );

  Future<void> _signOut() async {
    if (_checkingOut ||
        _adminNavigationPending ||
        _cashDrawerNavigationPending) {
      return;
    }
    final shouldSignOut = await showPosDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out of POS?'),
        content: const Text(
          'You will return to the sign-in page. Any unsaved items in the '
          'current bill will be cleared.',
        ),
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
    if (!mounted || shouldSignOut != true) return;
    try {
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // Still leave POS; a later sign-in will refresh the local auth state.
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const SignInPage()),
      (_) => false,
    );
  }

  Future<void> _openAdmin(
    WidgetBuilder builder, {
    bool refreshMenu = false,
  }) async {
    if (_checkingOut ||
        _adminNavigationPending ||
        _cashDrawerNavigationPending) {
      return;
    }
    _adminNavigationPending = true;
    try {
      final opened = await openAdminProtectedPage(context, builder: builder);
      if (mounted && opened && refreshMenu) {
        await _load();
        // Admin history can correct the same receipt while this POS keeps its
        // issued bill on screen. Never leave that local copy editable/stale.
        final before = _issuedReceipt;
        if (before != null) {
          try {
            final latest = await OrderHistoryRepository(
              Supabase.instance.client,
            ).receipt(id: before.order.id);
            if (!mounted) return;
            final oldLines = before.lines
                .map(
                  (l) =>
                      '${l.itemId}:${l.quantity}:${l.unitCents}:${l.modifiers.map((m) => '${m.id}:${m.quantity}:${m.unitCents}').join(',')}',
                )
                .join('|');
            final newLines = latest.lines
                .map(
                  (l) =>
                      '${l.itemId}:${l.quantity}:${l.unitCents}:${l.modifiers.map((m) => '${m.id}:${m.quantity}:${m.unitCents}').join(',')}',
                )
                .join('|');
            if (oldLines != newLines ||
                before.order.totalCents != latest.order.totalCents ||
                before.order.discountCents != latest.order.discountCents ||
                before.order.type != latest.order.type ||
                before.order.payment != latest.order.payment) {
              _cartCubit.clear();
              setState(() {
                _issuedReceipt = null;
                _issuedNumber = null;
                _editingIssued = false;
              });
              _message(
                'The issued bill was corrected in Admin. Start a fresh order.',
              );
            }
          } catch (_) {
            // Keep the issued bill locked if its refreshed state is unknown.
          }
        }
      }
    } finally {
      _adminNavigationPending = false;
    }
  }

  Future<void> _openCashDrawer() async {
    if (_checkingOut ||
        _cashDrawerNavigationPending ||
        _adminNavigationPending) {
      return;
    }
    _cashDrawerNavigationPending = true;
    try {
      await showPosDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (_) => const CashDrawerPage(dialog: true),
      );
    } finally {
      _cashDrawerNavigationPending = false;
    }
  }
}
