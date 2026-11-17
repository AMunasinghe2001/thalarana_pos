import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../pos/data/models/menu_models.dart';
import '../../pos/data/repositories/menu_repository.dart';
import '../data/inventory_repository.dart';

class InventoryPage extends StatefulWidget {
  const InventoryPage({super.key});
  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> {
  late final _repository = InventoryRepository(Supabase.instance.client);
  late final _menu = MenuRepository(Supabase.instance.client);
  List<Category> _categories = [];
  List<MenuItem> _items = [];
  String _search = '';
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final categories = await _menu.fetchCategories();
      final items = await _repository.fetchItems();
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _items = items;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load inventory: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(_FormMode mode, [MenuItem? item]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _InventoryForm(
        mode: mode,
        item: item,
        categories: _categories,
        repository: _repository,
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Saved successfully')));
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _items
        .where(
          (item) => item.name.toLowerCase().contains(_search.toLowerCase()),
        )
        .toList();
    return Scaffold(
      backgroundColor: const Color(0xFFF7F5EF),
      appBar: AppBar(
        title: const Text('Inventory & menu'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                FilledButton.icon(
                  onPressed: _loading || _error != null
                      ? null
                      : () => _open(_FormMode.item),
                  icon: const Icon(Icons.add),
                  label: const Text('New item'),
                ),
                OutlinedButton.icon(
                  onPressed: _loading || _error != null
                      ? null
                      : () => _open(_FormMode.category),
                  icon: const Icon(Icons.create_new_folder_outlined),
                  label: const Text('New category'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Add menu items, then receive stock using Add stock. Food without stock tracking stays unlimited.',
              style: TextStyle(color: Color(0xFF67746A)),
            ),
            const SizedBox(height: 16),
            TextField(
              onChanged: (v) => setState(() => _search = v),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search inventory',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          TextButton(
                            onPressed: _load,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    )
                  : filtered.isEmpty
                  ? const Center(
                      child: Text(
                        'No items yet. Create a category, then add your first item.',
                      ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, index) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        final category =
                            _categories
                                .where((c) => c.id == item.categoryId)
                                .firstOrNull
                                ?.name ??
                            'Uncategorised';
                        return Card(
                          color: Colors.white,
                          elevation: 0,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: item.isSoldOut
                                        ? Colors.red.shade50
                                        : const Color(0xFFF0F2E8),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Icon(
                                    Icons.inventory_2_outlined,
                                    color: item.isSoldOut
                                        ? Colors.red
                                        : const Color(0xFF59734B),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.name,
                                        style: const TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        '$category · Rs. ${item.price.toStringAsFixed(2)}${item.isAvailable ? '' : ' · Unavailable'}',
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        item.stockQuantity == null
                                            ? 'Stock not tracked'
                                            : '${item.stockQuantity} in stock${item.isLowStock ? ' · Low stock' : ''}',
                                        style: TextStyle(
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
                                const SizedBox(width: 12),
                                FilledButton.tonalIcon(
                                  onPressed: () => _open(_FormMode.stock, item),
                                  icon: const Icon(Icons.add),
                                  label: const Text('Add stock'),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _FormMode { category, item, stock }

class _InventoryForm extends StatefulWidget {
  const _InventoryForm({
    required this.mode,
    required this.categories,
    required this.repository,
    this.item,
  });
  final _FormMode mode;
  final List<Category> categories;
  final InventoryRepository repository;
  final MenuItem? item;
  @override
  State<_InventoryForm> createState() => _InventoryFormState();
}

class _InventoryFormState extends State<_InventoryForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _quantity = TextEditingController();
  String? _category;
  bool _trackStock = false;
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      switch (widget.mode) {
        case _FormMode.category:
          await widget.repository.createCategory(_name.text);
        case _FormMode.item:
          await widget.repository.createItem(
            name: _name.text,
            categoryId: _category!,
            price: double.parse(_price.text.trim()),
            stock: _trackStock ? int.parse(_quantity.text.trim()) : null,
          );
        case _FormMode.stock:
          await widget.repository.addStock(
            widget.item!.id,
            int.parse(_quantity.text.trim()),
          );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error =
              'Save could not be confirmed: $e. Refresh inventory before retrying if the connection was interrupted.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stock = widget.mode == _FormMode.stock;
    final item = widget.mode == _FormMode.item;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(
          stock
              ? 'Add stock · ${widget.item!.name}'
              : item
              ? 'New menu item'
              : 'New category',
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!stock)
                    TextFormField(
                      controller: _name,
                      enabled: !_saving,
                      decoration: const InputDecoration(
                        labelText: 'Name',
                        border: OutlineInputBorder(),
                      ),
                      maxLength: 120,
                      validator: (v) =>
                          (v?.trim().isEmpty ?? true) ? 'Enter a name' : null,
                    ),
                  if (item) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _category,
                      decoration: const InputDecoration(
                        labelText: 'Category',
                        border: OutlineInputBorder(),
                      ),
                      items: widget.categories
                          .map(
                            (c) => DropdownMenuItem(
                              value: c.id,
                              child: Text(c.name),
                            ),
                          )
                          .toList(),
                      onChanged: _saving
                          ? null
                          : (v) => setState(() => _category = v),
                      validator: (v) => v == null
                          ? 'Create and select a category first'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _price,
                      enabled: !_saving,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Selling price (Rs.)',
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) {
                        final value = double.tryParse(v?.trim() ?? '');
                        return value == null ||
                                !value.isFinite ||
                                value < 0 ||
                                value > 99999999.99 ||
                                !RegExp(
                                  r'^\d+(\.\d{1,2})?$',
                                ).hasMatch(v!.trim())
                            ? 'Enter a valid price with up to 2 decimals'
                            : null;
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Track stock'),
                      subtitle: const Text(
                        'Enable for drinks, cigarettes and counted items',
                      ),
                      value: _trackStock,
                      onChanged: _saving
                          ? null
                          : (v) => setState(() => _trackStock = v),
                    ),
                  ],
                  if (stock) ...[
                    Text(
                      'Current stock: ${widget.item!.stockQuantity ?? 'Not tracked'}',
                    ),
                    const SizedBox(height: 12),
                    Text(
                      widget.item!.stockQuantity == null
                          ? 'Adding stock enables tracking for this item. Sales will deduct from this quantity.'
                          : 'This quantity is added to the current stock, not used as a replacement.',
                    ),
                    const SizedBox(height: 20),
                  ],
                  if (stock || (item && _trackStock))
                    TextFormField(
                      controller: _quantity,
                      enabled: !_saving,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: stock ? 'Quantity to add' : 'Opening stock',
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) {
                        final quantity = int.tryParse(v?.trim() ?? '');
                        return quantity == null ||
                                quantity < (stock ? 1 : 0) ||
                                quantity > 2147483647
                            ? 'Enter a whole number ${stock ? 'greater than zero' : 'zero or greater'}'
                            : null;
                      },
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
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
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(
              _saving
                  ? 'Saving…'
                  : stock
                  ? 'Add stock'
                  : 'Save',
            ),
          ),
        ],
      ),
    );
  }
}
