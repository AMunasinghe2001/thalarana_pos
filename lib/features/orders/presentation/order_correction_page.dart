import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/admin_passcode_dialog.dart';
import '../../pos/data/models/menu_models.dart';
import '../../pos/data/repositories/menu_repository.dart';
import '../../pos/data/repositories/order_repository.dart';
import '../../pos/presentation/bloc/cart_cubit.dart';
import '../../pos/presentation/widgets/discount_dialog.dart';
import '../../pos/presentation/widgets/pos_workspace.dart';
import '../../pos/presentation/widgets/modifier_picker_dialog.dart';
import '../../pos/presentation/widgets/cash_tender_dialog.dart';
import '../../printer/data/printer_service.dart';
import '../../printer/presentation/printer_setup_dialog.dart';
import '../data/order_history_repository.dart';

enum _SaveChoice { saveOnly, saveAndPrint }

class OrderCorrectionOutcome {
  const OrderCorrectionOutcome(this.message, {this.saved = true});
  final String message;
  final bool saved;
}

/// Full-screen correction using the same menu and bill layout as normal POS.
/// A separate cart keeps the cashier's in-progress order untouched.
class OrderCorrectionPage extends StatefulWidget {
  const OrderCorrectionPage({
    super.key,
    required this.receipt,
    required this.menuRepository,
    required this.orderRepository,
    required this.receiptRepository,
    this.printer,
  });
  final OrderReceipt receipt;
  final MenuRepository menuRepository;
  final OrderRepository orderRepository;
  final OrderHistoryRepository receiptRepository;
  final PrinterService? printer;

  @override
  State<OrderCorrectionPage> createState() => _OrderCorrectionPageState();
}

class _OrderCorrectionPageState extends State<OrderCorrectionPage> {
  final _cart = CartCubit();
  late final _printer = widget.printer ?? PrinterService();
  List<Category> _categories = [];
  List<MenuItem> _items = [];
  String? _categoryId, _loadError;
  String? _saveError;
  String _search = '', _payment = 'cash';
  bool _loading = true, _saving = false, _seeded = false;
  bool _saveAccepted = false;
  bool _allowPop = false;
  bool _leaving = false;
  String _discountReason = '', _discountEventId = '';

  @override
  void initState() {
    super.initState();
    _payment =
        const [
          'cash',
          'card',
          'transfer',
        ].contains(widget.receipt.order.payment)
        ? widget.receipt.order.payment
        : 'cash';
    _loadMenu();
  }

  @override
  void dispose() {
    _cart.close();
    super.dispose();
  }

  Future<void> _loadMenu() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final categories = await widget.menuRepository.fetchCategories();
      final items = await widget.menuRepository.fetchAvailableItems();
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _items = items;
        _loading = false;
      });
      if (_seeded) {
        _cart.refreshCorrectionMenu(items);
      } else {
        final byId = {for (final item in items) item.id: item};
        final lines = <String, CartLine>{};
        final type =
            OrderType.values
                .where((value) => value.name == widget.receipt.order.type)
                .firstOrNull ??
            OrderType.takeaway;
        for (final line in widget.receipt.lines) {
          final id = line.itemId;
          if (id == null) continue;
          final item =
              byId[id] ??
              MenuItem(
                id: id,
                categoryId: '',
                name: line.name,
                price: line.unitCents / 100,
                isAvailable: false,
              );
          final modifiers = line.modifiers.where((m) => m.id != null).map((m) {
            final currentModifier = item.modifiers
                .where((current) => current.id == m.id)
                .firstOrNull;
            return SelectedModifier(
              modifier:
                  currentModifier ??
                  ItemModifier(
                    id: m.id!,
                    itemId: id,
                    name: m.name,
                    price: m.unitCents / 100,
                    isAvailable: false,
                  ),
              quantity: line.effectiveModifierQuantity(m),
            );
          }).toList();
          final baseUnitCents =
              line.unitCents -
              (type == OrderType.party
                  ? (item.partySurcharge * 100).round()
                  : 0);
          lines[CartCubit.lineKey(
            id,
            modifiers,
            stockBatchId: line.stockBatchId,
          )] = CartLine(
            item: item,
            quantity: line.quantity,
            modifiers: modifiers,
            stockBatchId: line.stockBatchId,
            baseUnitCents: baseUnitCents,
          );
        }
        _cart.loadCorrection(
          lines,
          orderType: type,
          discountCents: widget.receipt.order.discountCents,
        );
        _seeded = true;
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = 'Could not load menu. Check the connection and retry.';
        });
      }
    }
  }

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _add(MenuItem item, [List<SelectedModifier>? selected]) async {
    if (_saving || _saveAccepted) return;
    if (item.modifiers.isNotEmpty && selected == null) {
      selected = await showModifierPicker(context, item);
      if (!mounted || selected == null) return;
    }
    if (!_cart.add(item, modifiers: selected ?? const [])) {
      _message('Insufficient stock for ${item.name}.');
    }
  }

  void _addSelected(MenuItem item, List<SelectedModifier> modifiers) {
    _add(item, modifiers);
  }

  Future<void> _discount() async {
    if (_saving || _saveAccepted) return;
    final selection = await showDialog<DiscountSelection>(
      context: context,
      builder: (_) => DiscountDialog(
        subtotalCents: _cart.state.totalCents,
        discountCents: _cart.state.discountCents,
      ),
    );
    if (!mounted || selection == null) return;
    if (selection.cents == 0) {
      _cart.setDiscount(0);
      setState(() {
        _discountReason = '';
        _discountEventId = '';
      });
      return;
    }
    final allowed = await showAdminPasscodeDialog(context);
    if (!mounted || !allowed) return;
    _cart.setDiscount(selection.cents);
    setState(() {
      _discountReason = selection.reason;
      _discountEventId = const Uuid().v4();
    });
  }

  Widget _confirmation({
    required IconData icon,
    required String title,
    required Widget content,
    required List<Widget> actions,
  }) => Theme(
    data: Theme.of(context),
    child: AlertDialog(
      scrollable: true,
      backgroundColor: PosPalette.of(context).panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
      contentPadding: const EdgeInsets.fromLTRB(24, 10, 24, 16),
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      title: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppTheme.posGreen.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppTheme.posGreen),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: SizedBox(width: 440, child: content),
      actions: actions,
    ),
  );

  Future<void> _clear() async {
    if (_saving || _saveAccepted || _cart.state.lines.isEmpty) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => _confirmation(
        icon: Icons.delete_sweep_outlined,
        title: 'Clear correction items?',
        content: const Text(
          'Only this unsaved edit is cleared. The saved receipt is unchanged.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear items'),
          ),
        ],
      ),
    );
    if (mounted && yes == true) _cart.clear();
  }

  Future<void> _cancel() async {
    if (_saving || _leaving || _allowPop) return;
    _leaving = true;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => _confirmation(
        icon: Icons.point_of_sale_outlined,
        title: 'Leave this correction?',
        content: Text(
          _saveAccepted
              ? 'The correction was accepted, but its receipt could not be verified here. Return to POS and check Order History before making another change.'
              : 'Unsaved changes will be discarded. The saved receipt is unchanged.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Return to POS'),
          ),
        ],
      ),
    );
    if (mounted && yes == true) {
      _finish(const OrderCorrectionOutcome('', saved: false));
    }
    _leaving = false;
  }

  void _finish(OrderCorrectionOutcome outcome) {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, outcome);
    });
  }

  bool _matchesSavedReceipt(
    OrderReceipt receipt,
    CartState cart,
    int? cashReceivedCents,
  ) {
    final expected = {
      for (final line in cart.lines.values)
        CartCubit.lineKey(
          line.item.id,
          line.modifiers,
          stockBatchId: line.stockBatchId,
        ): cart.lines.values
            .where(
              (other) =>
                  CartCubit.lineKey(
                    other.item.id,
                    other.modifiers,
                    stockBatchId: other.stockBatchId,
                  ) ==
                  CartCubit.lineKey(
                    line.item.id,
                    line.modifiers,
                    stockBatchId: line.stockBatchId,
                  ),
            )
            .fold<int>(0, (sum, other) => sum + other.quantity),
    };
    final actual = <String, int>{};
    for (final line in receipt.lines) {
      if (line.itemId == null) return false;
      final modifierKey =
          line.modifiers
              .where((modifier) => modifier.id != null)
              .map((modifier) => '${modifier.id}:${modifier.quantity}')
              .toList()
            ..sort();
      final itemKey = line.stockBatchId == null
          ? line.itemId!
          : '${line.itemId}@${line.stockBatchId}';
      final key = modifierKey.isEmpty
          ? itemKey
          : '$itemKey|${modifierKey.join(',')}';
      actual.update(
        key,
        (quantity) => quantity + line.quantity,
        ifAbsent: () => line.quantity,
      );
    }
    return receipt.order.id == widget.receipt.order.id &&
        receipt.order.number == widget.receipt.order.number &&
        receipt.order.type == cart.orderType.name &&
        receipt.order.payment == _payment &&
        receipt.order.discountCents == cart.discountCents &&
        receipt.order.totalCents == cart.payableCents &&
        receipt.order.cashReceivedCents == cashReceivedCents &&
        _sameLines(actual, expected);
  }

  bool _sameLines(Map<String, int> a, Map<String, int> b) =>
      a.length == b.length &&
      a.entries.every((entry) => b[entry.key] == entry.value);

  Future<void> _save() async {
    if (_saving ||
        _saveAccepted ||
        _loading ||
        !_seeded ||
        _cart.state.lines.isEmpty) {
      return;
    }
    if (_cart.state.lines.values.any((line) => !line.item.isAvailable)) {
      _message('Remove unavailable menu items before saving.');
      return;
    }
    final choice = await showDialog<_SaveChoice>(
      context: context,
      builder: (context) => _confirmation(
        icon: Icons.receipt_long_outlined,
        title: 'Correct receipt #${widget.receipt.order.number}?',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The original sale and tracked stock will be updated. The previous receipt stays in the correction audit.',
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: PosPalette.of(context).field,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Expanded(child: Text('Corrected total')),
                  Text(
                    'Rs. ${(_cart.state.payableCents / 100).toStringAsFixed(2)}',
                    style: const TextStyle(
                      color: AppTheme.posGreen,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Choose Save & print to send the updated receipt to the connected printer.',
              style: TextStyle(fontSize: 12, color: Color(0xFF9CAB9F)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, _SaveChoice.saveOnly),
            child: const Text('Save only'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, _SaveChoice.saveAndPrint),
            icon: const Icon(Icons.print_outlined, size: 18),
            label: const Text('Save & print'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    final cashReceivedCents = _payment == 'cash'
        ? await showCashTenderDialog(
            context,
            _cart.state.payableCents,
            initialCents: widget.receipt.order.cashReceivedCents,
          )
        : null;
    if (!mounted || (_payment == 'cash' && cashReceivedCents == null)) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final state = _cart.state;
      final discountChanged =
          state.discountCents != widget.receipt.order.discountCents ||
          _discountEventId.isNotEmpty;
      if (discountChanged &&
          state.discountCents > 0 &&
          (_discountReason.trim().isEmpty || _discountEventId.isEmpty)) {
        throw StateError('Apply the discount again and enter its reason.');
      }
      await widget.orderRepository.correctIssuedOrder(
        widget.receipt.order.id,
        state.lines.values
            .map(
              (line) => CheckoutLine(
                itemId: line.item.id,
                quantity: line.quantity,
                unitPrice: line.unitCents / 100,
                stockBatchId: line.stockBatchId,
                partySurcharge: line.item.partySurcharge,
                modifiers: line.modifiers,
              ),
            )
            .toList(),
        _payment,
        orderType: state.orderType.name,
        discountCents: state.discountCents,
        cashReceivedCents: cashReceivedCents,
      );
      _saveAccepted = true;
      final updated = await widget.receiptRepository.receipt(
        id: widget.receipt.order.id,
      );
      if (!_matchesSavedReceipt(updated, state, cashReceivedCents)) {
        if (mounted) {
          setState(
            () => _saveError =
                'The correction was accepted, but the saved receipt does not match. '
                'Do not save again. Check the Order History RPC and reopen this bill.',
          );
        }
        return;
      }
      var message =
          'Bill corrected and saved. You can reprint it from Order History.';
      if (discountChanged && state.discountCents > 0) {
        try {
          await widget.orderRepository.logAppliedDiscount(
            orderNumber: updated.order.number,
            discountCents: state.discountCents,
            reason: _discountReason,
            eventId: _discountEventId,
          );
        } catch (error) {
          message += ' Discount audit could not be recorded: $error';
        }
      }
      if (choice == _SaveChoice.saveAndPrint) {
        try {
          if (!await _printer.isConnected) {
            message =
                'Bill corrected and saved. No printer is connected; reprint it from Order History later.';
          } else {
            await _printer.printOrderReceipt(updated);
            message = 'Bill corrected and sent to the printer.';
          }
        } catch (_) {
          message =
              'Bill corrected and saved, but printing could not be confirmed. Check the printer before reprinting.';
        }
      }
      if (mounted) _finish(OrderCorrectionOutcome(message));
    } catch (error) {
      final message = _saveAccepted
          ? 'The correction was accepted, but its receipt could not be reloaded. Do not save again. Open Order History to verify it: $error'
          : error.toString().contains('PGRST202')
          ? 'Correction function is missing. Apply correct_issued_order.sql in Supabase.'
          : error is PostgrestException &&
                error.code == '42501' &&
                error.message.contains('correct_issued_order')
          ? 'Correction access is missing. Run correct_issued_order_development.sql after correct_issued_order.sql in Supabase SQL Editor. The saved bill was not changed.'
          : 'Correction could not be confirmed: $error';
      if (mounted) setState(() => _saveError = message);
      _message(message);
      await _loadMenu();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<OrderCorrectionOutcome>(
    canPop: _allowPop,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _cancel();
    },
    child: Theme(
      data: Theme.of(context),
      child: BlocBuilder<CartCubit, CartState>(
        bloc: _cart,
        builder: (_, cart) => PosWorkspace(
          categories: _categories,
          items: _items,
          cart: cart,
          loading: _loading,
          busy: _saving || _loading,
          checkoutLocked: _saveAccepted,
          categoryId: _categoryId,
          search: _search,
          payment: _payment,
          error: _loadError,
          saveError: _saveError,
          onCategory: (id) => setState(() => _categoryId = id),
          onSearch: (value) => setState(() => _search = value),
          onAdd: _add,
          onAddSelection: _addSelected,
          onDecrease: (id) {
            if (!_saveAccepted) _cart.decrease(id);
          },
          onModifierQuantityChange: (lineId, modifierId, delta) {
            if (!_saveAccepted) {
              _cart.changeModifierQuantity(lineId, modifierId, delta);
            }
          },
          onRemove: (id) {
            if (!_saveAccepted) _cart.remove(id);
          },
          onClear: _clear,
          onDiscount: _discount,
          onOrderType: (type) {
            if (!_saveAccepted) _cart.selectOrderType(type);
          },
          onPayment: (value) {
            if (!_saveAccepted) setState(() => _payment = value);
          },
          onCheckout: _save,
          issuedNumber: widget.receipt.order.number,
          editingIssued: true,
          correctionMode: true,
          onCancelCorrection: _cancel,
          onPrinter: () => showPrinterSetupDialog(context, _printer),
          onRefresh: _loadMenu,
        ),
      ),
    ),
  );
}
