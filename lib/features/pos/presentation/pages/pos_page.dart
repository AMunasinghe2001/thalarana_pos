import 'package:flutter/material.dart';
import '../../../../core/data/app_data_sync.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../printer/data/printer_service.dart';
import '../../data/models/menu_models.dart';
import '../../data/repositories/menu_repository.dart';
import '../../data/repositories/order_repository.dart';
import '../bloc/cart_cubit.dart';
import '../widgets/pos_workspace.dart';
import '../widgets/discount_dialog.dart';
import '../../../accounts/presentation/daily_summary_page.dart';
import '../../../admin/presentation/admin_home_page.dart';
import '../../../../core/widgets/admin_passcode_dialog.dart';
import '../../../orders/data/order_history_repository.dart';
import '../../../printer/presentation/printer_setup_dialog.dart';
import '../widgets/modifier_picker_dialog.dart';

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
  final _printer = PrinterService();
  final _cartCubit = CartCubit();
  Map<String, CartLine> get _cart => _cartCubit.state.lines;
  List<Category> _categories = [];
  List<MenuItem> _items = [];
  String? _categoryId;
  String _search = '';
  bool _loading = true;
  int _loadRequest = 0;
  String? _loadError;
  bool _checkingOut = false;
  OrderReceipt? _issuedReceipt;
  int? _issuedNumber;
  bool _editingIssued = false;
  bool _adminNavigationPending = false;
  bool _cashDrawerNavigationPending = false;
  String _payment = 'cash';

  @override
  void dispose() {
    _autoRefresh.dispose();
    _cartCubit.close();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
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
          !_checkingOut &&
          (ModalRoute.of(context)?.isCurrent ?? true),
    );
    _load();
  }

  Future<void> _load() async {
    final request = ++_loadRequest;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final values = await Future.wait([
        _menu.fetchCategories(),
        _menu.fetchAvailableItems(),
      ]);
      if (!mounted || request != _loadRequest) {
        return;
      }
      setState(() {
        _categories = values[0] as List<Category>;
        _items = values[1] as List<MenuItem>;
        _loading = false;
      });
    } catch (e) {
      if (mounted && request == _loadRequest) {
        setState(() {
          _loading = false;
          _loadError =
              'Could not load menu. Check connection and database setup.';
        });
      }
      if (request == _loadRequest) _message('Could not load menu: $e');
    }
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

  Future<void> _checkout() async {
    if (_cart.isEmpty ||
        _checkingOut ||
        (_issuedNumber != null && !_editingIssued)) {
      return;
    }
    setState(() => _checkingOut = true);
    try {
      final lines = _cart.values
          .map(
            (v) => CheckoutLine(
              itemId: v.item.id,
              quantity: v.quantity,
              unitPrice: v.item.price,
              modifiers: v.modifiers,
            ),
          )
          .toList();
      final orderType = _cartCubit.state.orderType;
      final discountCents = _cartCubit.state.discountCents;
      final number = _editingIssued
          ? await _orders.correctIssuedOrder(
              _issuedReceipt!.order.id,
              lines,
              _payment,
              orderType: orderType.name,
              discountCents: discountCents,
            )
          : await _orders.checkout(
              lines,
              _payment,
              orderType: orderType.name,
              discountCents: discountCents,
            );
      if (!mounted) return;
      setState(() {
        _issuedNumber = number;
        _editingIssued = false;
      });
      await _load();
      try {
        final receipt = await OrderHistoryRepository(
          Supabase.instance.client,
        ).receipt(number: number);
        if (mounted) setState(() => _issuedReceipt = receipt);
        if (await _printer.isConnected) {
          await _printer.printOrderReceipt(receipt);
          _message('Bill #$number saved; receipt sent to printer.');
        } else {
          _message(
            'Bill #$number saved. Connect a printer later to reprint it from Order History.',
          );
        }
      } catch (e) {
        _message(
          'Bill #$number saved. Printing is optional; check printer or reprint from Order History. ${e is PostgrestException ? historyError(e) : ''}',
        );
      }
    } catch (e) {
      _message('Checkout could not be confirmed: $e');
      // Refresh stale stock/prices while preserving the cart for correction.
      await _load();
    } finally {
      if (mounted) setState(() => _checkingOut = false);
    }
  }

  Future<void> _discount() async {
    if (_issuedNumber != null && !_editingIssued) return;
    final cents = await showDialog<int>(
      barrierDismissible: true,
      context: context,
      builder: (_) => DiscountDialog(
        subtotalCents: _cartCubit.state.totalCents,
        discountCents: _cartCubit.state.discountCents,
      ),
    );
    if (mounted && cents != null) _cartCubit.setDiscount(cents);
  }

  Future<void> _clearBill() async {
    if (_checkingOut || (_cart.isEmpty && _issuedNumber == null)) return;
    final result = await showDialog<bool>(
      barrierDismissible: true,
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          _issuedNumber == null ? 'Clear current bill?' : 'Start a new order?',
        ),
        content: Text(
          _issuedNumber == null
              ? 'All items and the discount will be removed.'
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
      });
    }
  }

  Future<void> _correctIssued() async {
    if (_issuedNumber == null || _editingIssued || _checkingOut) return;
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
    _message('Edit bill #$_issuedNumber, then tap Save corrected bill.');
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<CartCubit, CartState>(
    bloc: _cartCubit,
    builder: (context, state) => PosWorkspace(
      categories: _categories,
      items: _items,
      cart: state,
      loading: _loading,
      busy: _checkingOut,
      categoryId: _categoryId,
      search: _search,
      payment: _payment,
      error: _loadError,
      onCategory: (id) => setState(() => _categoryId = id),
      onSearch: (text) => setState(() => _search = text),
      onAdd: _add,
      onAddSelection: _addSelected,
      onDecrease: (id) => _change(id, -1),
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
      onCheckout: _checkout,
      issuedNumber: _issuedNumber,
      editingIssued: _editingIssued,
      onCorrectIssued: _correctIssued,
      onPrinter: _choosePrinter,
      onRefresh: _load,
      onAdmin: () =>
          _openAdmin((_) => const AdminHomePage(), refreshMenu: true),
      onCashDrawer: _openCashDrawer,
    ),
  );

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
                .map((l) => '${l.itemId}:${l.quantity}:${l.unitCents}')
                .join('|');
            final newLines = latest.lines
                .map((l) => '${l.itemId}:${l.quantity}:${l.unitCents}')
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
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const DailySummaryPage()));
    } finally {
      _cashDrawerNavigationPending = false;
    }
  }
}
