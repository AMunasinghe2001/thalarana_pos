import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../printer/data/printer_service.dart';
import '../../data/models/menu_models.dart';
import '../../data/repositories/menu_repository.dart';
import '../../data/repositories/order_repository.dart';
import '../bloc/cart_cubit.dart';
import '../../../inventory/presentation/inventory_page.dart';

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
  bool _checkingOut = false;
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
      if (mounted) setState(() => _loading = false);
      _message('Could not load menu: $e');
    }
  }

  double get _total => _cartCubit.state.totalCents / 100;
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

  Future<void> _choosePrinter() async {
    try {
      final devices = await _printer.pairedDevices();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Paired Bluetooth printers'),
          content: SizedBox(
            width: 420,
            child: devices.isEmpty
                ? const Text(
                    'No paired devices. Pair your Xprinter in Android Bluetooth settings first.',
                  )
                : ListView(
                    shrinkWrap: true,
                    children: devices
                        .map(
                          (d) => ListTile(
                            leading: const Icon(Icons.print),
                            title: Text(d.name ?? 'Printer'),
                            subtitle: Text(d.address ?? ''),
                            onTap: () async {
                              Navigator.pop(context);
                              try {
                                await _printer.connect(d);
                                _message('Connected to ${d.name}');
                              } catch (e) {
                                _message('Printer connection failed: $e');
                              }
                            },
                          ),
                        )
                        .toList(),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      _message('Bluetooth unavailable: $e');
    }
  }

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
      final receiptLines = _cart.values
          .map((v) => ReceiptLine(v.item.name, v.quantity, v.item.price))
          .toList();
      final orderType = _cartCubit.state.orderType;
      final number = await _orders.checkout(
        lines,
        _payment,
        orderType: orderType.name,
      );
      if (!mounted) return;
      _cartCubit.clear();
      await _load();
      try {
        await _printer.printReceipt(
          orderNumber: number,
          dateTime: DateTime.now(),
          lines: receiptLines,
          total: _totalOf(receiptLines),
          orderType: orderType.name,
        );
        _message('Order #$number saved and printed.');
      } catch (e) {
        _message('Order #$number saved, but printing failed: $e');
      }
    } catch (e) {
      _message('Checkout could not be confirmed: $e');
      // Refresh stale stock/prices while preserving the cart for correction.
      await _load();
    } finally {
      if (mounted) setState(() => _checkingOut = false);
    }
  }

  double _totalOf(List<ReceiptLine> lines) =>
      lines.fold(0, (s, l) => s + l.subtotal);

  @override
  Widget build(BuildContext context) {
    final filtered = _items
        .where(
          (i) =>
              (_categoryId == null || i.categoryId == _categoryId) &&
              i.name.toLowerCase().contains(_search.toLowerCase()),
        )
        .toList();
    return BlocBuilder<CartCubit, CartState>(
      bloc: _cartCubit,
      builder: (context, state) => Scaffold(
        appBar: AppBar(
          title: const Text('Thalarana Rice & Koththu'),
          actions: [
            TextButton.icon(
              onPressed: _checkingOut
                  ? null
                  : () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const InventoryPage(),
                        ),
                      );
                      if (mounted) await _load();
                    },
              icon: const Icon(Icons.inventory_2_outlined),
              label: const Text('Inventory'),
            ),
            IconButton(
              tooltip: 'Printer setup',
              onPressed: _choosePrinter,
              icon: const Icon(Icons.print_outlined),
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              Expanded(
                flex: box.maxWidth < 850 ? 6 : 7,
                child: _menuPanel(filtered),
              ),
              const VerticalDivider(width: 1),
              SizedBox(
                width: box.maxWidth < 850 ? 340 : 390,
                child: _cartPanel(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menuPanel(List<MenuItem> items) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          onChanged: (v) => setState(() => _search = v),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Search menu',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: const Text('All'),
                  selected: _categoryId == null,
                  onSelected: (_) => setState(() => _categoryId = null),
                ),
              ),
              ..._categories.map(
                (c) => Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(c.name),
                    selected: _categoryId == c.id,
                    onSelected: (_) => setState(() => _categoryId = c.id),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
              ? const Center(child: Text('No menu items found'))
              : GridView.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 210,
                    mainAxisExtent: 150,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final item = items[i];
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: item.isSoldOut || _checkingOut
                            ? null
                            : () => _add(item),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                item.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16,
                                ),
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('Rs. ${item.price.toStringAsFixed(2)}'),
                                  const Icon(Icons.add_circle_outline),
                                ],
                              ),
                              if (item.stockQuantity != null)
                                Text(
                                  item.isSoldOut
                                      ? 'Sold out'
                                      : '${item.stockQuantity} left${item.isLowStock ? ' · Low stock' : ''}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: item.isSoldOut
                                        ? Colors.red
                                        : item.isLowStock
                                        ? Colors.orange.shade800
                                        : Colors.green.shade700,
                                  ),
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

  Widget _cartPanel() => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Current order',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _cart.isEmpty
              ? const Center(child: Text('Tap menu items to add them'))
              : ListView(
                  children: _cart.entries.map((entry) {
                    final item = entry.value.item;
                    final qty = entry.value.quantity;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        'Rs. ${(qty * item.price).toStringAsFixed(2)}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            onPressed: () => _change(item.id, -1),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          Text('$qty'),
                          IconButton(
                            onPressed: () => _change(item.id, 1),
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                          IconButton(
                            onPressed: () => _checkingOut
                                ? null
                                : _cartCubit.remove(item.id),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ),
        const Divider(),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Subtotal'),
            Text('Rs. ${_total.toStringAsFixed(2)}'),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Total',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            Text(
              'Rs. ${_total.toStringAsFixed(2)}',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<OrderType>(
          initialValue: _cartCubit.state.orderType,
          decoration: const InputDecoration(
            labelText: 'Order type',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(
              value: OrderType.takeaway,
              child: Text('Takeaway'),
            ),
            DropdownMenuItem(value: OrderType.dining, child: Text('Dining')),
            DropdownMenuItem(value: OrderType.party, child: Text('Party')),
          ],
          onChanged: _checkingOut
              ? null
              : (value) {
                  if (value != null) _cartCubit.selectOrderType(value);
                },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _payment,
          decoration: const InputDecoration(
            labelText: 'Payment method',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'cash', child: Text('Cash')),
            DropdownMenuItem(value: 'card', child: Text('Card')),
            DropdownMenuItem(value: 'transfer', child: Text('Bank transfer')),
          ],
          onChanged: _checkingOut
              ? null
              : (v) => setState(() => _payment = v ?? 'cash'),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: FilledButton.icon(
            onPressed: _cart.isEmpty || _checkingOut ? null : _checkout,
            icon: _checkingOut
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.receipt_long),
            label: Text(
              _checkingOut ? 'Saving order…' : 'Checkout / Print Bill',
            ),
          ),
        ),
      ],
    ),
  );
}
