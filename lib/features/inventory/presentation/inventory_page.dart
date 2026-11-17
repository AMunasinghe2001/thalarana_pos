import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../pos/data/models/menu_models.dart';
import '../../pos/data/repositories/menu_repository.dart';
import '../data/inventory_repository.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_select_field.dart';
import 'inventory_workspace.dart';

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
    if (mode == _FormMode.stock &&
        (item == null || item.stockQuantity == null)) {
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => Theme(
        data: AppTheme.pos,
        child: _InventoryForm(
          mode: mode,
          item: item,
          categories: _categories,
          repository: _repository,
          onSaved: () {
            if (mounted) _load();
          },
        ),
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Saved successfully')));
    }
  }

  @override
  Widget build(BuildContext context) => InventoryWorkspace(
    items: _items,
    categories: _categories,
    loading: _loading,
    error: _error,
    onRefresh: _load,
    onNewItem: () => _open(_FormMode.item),
    onNewCategory: () => _open(_FormMode.category),
    onAddStock: (item) => _open(_FormMode.stock, item),
  );
}

enum _FormMode { category, item, stock }

class _InventoryForm extends StatefulWidget {
  const _InventoryForm({
    required this.mode,
    required this.categories,
    required this.repository,
    required this.onSaved,
    this.item,
  });
  final _FormMode mode;
  final List<Category> categories;
  final InventoryRepository repository;
  final VoidCallback onSaved;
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
      widget.onSaved();
      if (mounted) Navigator.pop(context, true);
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(
          () => _error = e.code == 'PGRST202'
              ? 'Stock service is not installed in Supabase. Run supabase/inventory.sql in SQL Editor, then try again.'
              : e.code == '42501'
              ? 'Your account does not have permission to save inventory. Check Supabase access policies.'
              : e.message,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Save could not be confirmed. Refresh inventory before retrying.',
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
      canPop: true,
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
                    PosSelectField<String>(
                      value: _category,
                      label: 'Category',
                      hint: 'Select a category',
                      options: widget.categories
                          .map(
                            (c) => PosSelectOption(
                              c.id,
                              c.name,
                              Icons.restaurant_menu_rounded,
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
                    const SizedBox(height: 18),
                    Material(
                      color: const Color(0xFF151C18),
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: .10),
                        ),
                      ),
                      child: SwitchListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        title: const Text(
                          'Track stock',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: const Padding(
                          padding: EdgeInsets.only(top: 5),
                          child: Text(
                            'Enable for drinks, cigarettes and counted items',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: Color(0xFF99A69B),
                            ),
                          ),
                        ),
                        value: _trackStock,
                        onChanged: _saving
                            ? null
                            : (v) => setState(() => _trackStock = v),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (stock) ...[
                    Text(
                      'Current stock: ${widget.item!.stockQuantity ?? 'Not tracked'}',
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'This quantity is added to the current stock. Sales deduct from this tracked quantity.',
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
