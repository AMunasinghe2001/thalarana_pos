import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../printer/data/printer_service.dart';
import '../../data/models/menu_models.dart';
import '../../data/repositories/menu_repository.dart';
import '../../data/repositories/order_repository.dart';
import '../bloc/cart_cubit.dart';
import '../../../inventory/presentation/inventory_page.dart';
import '../widgets/pos_workspace.dart';
import '../widgets/discount_dialog.dart';
import '../../../accounts/presentation/daily_summary_page.dart';
import '../../../accounts/presentation/accounts_page.dart';
import '../../../../core/widgets/admin_passcode_dialog.dart';
import '../../../orders/data/order_history_repository.dart';
import '../../../printer/presentation/printer_setup_dialog.dart';

class PosPage extends StatefulWidget {
  const PosPage({super.key});
  @override
  State<PosPage> createState() => _PosPageState();
}

class _PosPageState extends State<PosPage> {
  late final MenuRepository _menu = MenuRepository(Supabase.instance.client);
  late final OrderRepository _orders = OrderRepository(
    Supabase.instance.client,
  );
  final _printer = PrinterService();
  final _cartCubit = CartCubit();
  Map<String, ({MenuItem item, int quantity})> get _cart =>
      _cartCubit.state.lines;
  List<Category> _categories = [];
  List<MenuItem> _items = [];
  String? _categoryId;
  String _search = '';
  bool _loading = true;
  String? _loadError;
  bool _checkingOut = false;
  bool _adminNavigationPending = false;
  bool _cashDrawerNavigationPending = false;
  String _payment = 'cash';

  @override
  void dispose() {
    _cartCubit.close();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final values = await Future.wait([
        _menu.fetchCategories(),
        _menu.fetchAvailableItems(),
      ]);
      if (!mounted) {
        return;
      }
      setState(() {
        _categories = values[0] as List<Category>;
        _items = values[1] as List<MenuItem>;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError =
              'Could not load menu. Check connection and database setup.';
        });
      }
      _message('Could not load menu: $e');
    }
  }

  void _add(MenuItem item) {
    if (_checkingOut) return;
    if (!_cartCubit.add(item)) {
      _message('Only ${item.stockQuantity} available for ${item.name}.');
    }
  }

  void _change(String id, int delta) {
    if (_checkingOut) return;
    if (delta > 0) {
      _add(_cart[id]!.item);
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
    if (_cart.isEmpty || _checkingOut) return;
    setState(() => _checkingOut = true);
    try {
      final lines = _cart.values
          .map(
            (v) => CheckoutLine(
              itemId: v.item.id,
              quantity: v.quantity,
              unitPrice: v.item.price,
            ),
          )
          .toList();
      final orderType = _cartCubit.state.orderType;
      final discountCents = _cartCubit.state.discountCents;
      final number = await _orders.checkout(
        lines,
        _payment,
        orderType: orderType.name,
        discountCents: discountCents,
      );
      if (!mounted) return;
      _cartCubit.clear();
      await _load();
      try {
        final receipt = await OrderHistoryRepository(
          Supabase.instance.client,
        ).receipt(number: number);
        await _printer.printOrderReceipt(receipt);
        _message('Order #$number saved; receipt sent to printer.');
      } catch (e) {
        _message(
          'Order #$number saved. Receipt not sent: ${e is PostgrestException ? historyError(e) : 'check the printer and retry from Order History.'}',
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
    if (_checkingOut || _cart.isEmpty) return;
    final result = await showDialog<bool>(
      barrierDismissible: true,
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear current bill?'),
        content: const Text('All items and the discount will be removed.'),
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
    if (mounted && result == true) _cartCubit.clear();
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
      onDecrease: (id) => _change(id, -1),
      onRemove: _cartCubit.remove,
      onClear: _clearBill,
      onDiscount: _discount,
      onOrderType: _cartCubit.selectOrderType,
      onPayment: (value) => setState(() => _payment = value),
      onCheckout: _checkout,
      onPrinter: _choosePrinter,
      onRefresh: _load,
      onAdmin: () => _openAdmin((_) => const AccountsPage()),
      onCashDrawer: _openCashDrawer,
      onInventory: () =>
          _openAdmin((_) => const InventoryPage(), refreshMenu: true),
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
      if (mounted && opened && refreshMenu) await _load();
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
