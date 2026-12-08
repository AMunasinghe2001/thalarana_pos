import 'package:flutter/material.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../../core/widgets/app_notice.dart';
import '../../../core/data/app_data_sync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../pos/data/models/menu_models.dart';
import '../../pos/data/repositories/menu_repository.dart';
import '../data/inventory_repository.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_select_field.dart';
import 'inventory_workspace.dart';
import 'stock_adjustment_dialog.dart';
import 'stock_adjustment_history_dialog.dart';
import 'stock_valuation_page.dart';
import '../../../core/presentation/category_icons.dart';
import '../../../core/presentation/category_symbol.dart';
import '../../../core/widgets/category_icon_picker.dart';
import '../../../core/widgets/cents_input_formatter.dart';

class InventoryPage extends StatefulWidget {
  const InventoryPage({
    super.key,
    this.repository,
    this.menuRepository,
    this.embedded = false,
    this.navigation,
    this.onViewAdjustments,
    this.onStockValuationChanged,
  });
  final bool embedded;
  final Widget? navigation;
  final VoidCallback? onViewAdjustments;
  final ValueChanged<bool>? onStockValuationChanged;
  final InventoryRepository? repository;
  final MenuRepository? menuRepository;
  @override
  State<InventoryPage> createState() => InventoryPageState();
}

class InventoryPageState extends State<InventoryPage> {
  late final AppAutoRefresh _autoRefresh;
  late final _repository =
      widget.repository ?? InventoryRepository(Supabase.instance.client);
  late final _menu =
      widget.menuRepository ?? MenuRepository(Supabase.instance.client);
  List<Category> _categories = [];
  List<MenuItem> _items = [];
  String? _error;
  bool _loading = true;
  bool _refreshing = false;
  bool _hasLoadedInventory = false;
  bool _showStockValuation = false;
  final _stockValuationKey = GlobalKey<StockValuationPageState>();
  int _loadRequest = 0;

  @override
  void initState() {
    super.initState();
    _autoRefresh = AppAutoRefresh(
      areas: {AppDataArea.menu, AppDataArea.orders},
      refresh: _load,
      canRefresh: () => mounted,
      canPoll: () => mounted && !_loading && !_refreshing,
    );
    _load();
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    super.dispose();
  }

  void refresh() {
    if (!mounted || _loading) return;
    if (_showStockValuation) {
      _stockValuationKey.currentState?.refresh();
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    if (_refreshing) return;
    _refreshing = true;
    final request = ++_loadRequest;
    setState(() {
      _loading = !_hasLoadedInventory;
      if (!_hasLoadedInventory) _error = null;
    });
    try {
      final categories = await _menu.fetchCategories();
      final items = await _repository.fetchItems();
      if (!mounted || request != _loadRequest) return;
      setState(() {
        _categories = categories;
        _items = items;
        _hasLoadedInventory = true;
        _error = null;
      });
    } catch (e) {
      if (mounted && request == _loadRequest) {
        setState(() {
          if (!_hasLoadedInventory) _error = 'Could not load inventory: $e';
        });
      }
    } finally {
      if (mounted && request == _loadRequest) {
        setState(() {
          _loading = false;
          _refreshing = false;
        });
      } else {
        _refreshing = false;
      }
    }
  }

  Future<void> _open(
    _FormMode mode, {
    MenuItem? item,
    Category? category,
  }) async {
    if (mode == _FormMode.stock &&
        (item == null || item.stockQuantity == null)) {
      return;
    }
    final saved = await showPosDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => Theme(
        data: Theme.of(context),
        child: _InventoryForm(
          mode: mode,
          item: item,
          editingCategory: category,
          categories: _categories,
          inventoryItems: _items,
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

  Future<void> _adjustStock(MenuItem item) async {
    if (item.stockQuantity == null) return;
    final saved = await showPosDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) =>
          StockAdjustmentDialog(item: item, repository: _repository),
    );
    if (!mounted || saved != true) return;
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Stock adjustment recorded')),
      );
    }
  }

  Future<void> _viewStockAdjustments() async {
    if (widget.onViewAdjustments != null) {
      widget.onViewAdjustments!();
      return;
    }
    await showPosDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => StockAdjustmentHistoryDialog(repository: _repository),
    );
  }

  void showStockValuation() {
    if (_showStockValuation) return;
    setState(() => _showStockValuation = true);
    widget.onStockValuationChanged?.call(true);
  }

  void closeStockValuation() {
    if (!_showStockValuation) return;
    setState(() => _showStockValuation = false);
    widget.onStockValuationChanged?.call(false);
  }

  @override
  Widget build(BuildContext context) => _showStockValuation
      ? StockValuationPage(
          key: _stockValuationKey,
          repository: _repository,
          navigation: widget.navigation,
        )
      : InventoryWorkspace(
          embedded: widget.embedded,
          categoriesOnRight: widget.embedded,
          navigation: widget.navigation,
          items: _items,
          categories: _categories,
          loading: _loading,
          error: _error,
          onRefresh: _load,
          onNewItem: () => _open(_FormMode.item),
          onEditItem: (item) => _open(_FormMode.item, item: item),
          onNewCategory: () => _open(_FormMode.category),
          onAddStock: (item) => _open(_FormMode.stock, item: item),
          onAdjustStock: _adjustStock,
          onViewAdjustments: _viewStockAdjustments,
          onViewValuation: showStockValuation,
          onEditCategory: (category) =>
              _open(_FormMode.category, category: category),
          onManageModifiers: _manageModifiers,
          onEditPartySurcharge: _editPartySurcharge,
        );

  Future<void> _editPartySurcharge(MenuItem item) async {
    final controller =
        TextEditingController(text: item.partySurcharge.toStringAsFixed(2))
          ..selection = TextSelection.collapsed(
            offset: item.partySurcharge.toStringAsFixed(2).length,
          );
    final formKey = GlobalKey<FormState>();
    try {
      final amount = await showPosDialog<double>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => Theme(
          data: Theme.of(context),
          child: AlertDialog(
            title: PosDialogHeader(
              icon: Icons.celebration_outlined,
              title: 'Party surcharge',
              subtitle: item.name,
              onClose: () => Navigator.pop(dialogContext),
            ),
            content: SizedBox(
              width: 400,
              child: Form(
                key: formKey,
                child: TextFormField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [CentsInputFormatter()],
                  onTap: () => controller.selection = TextSelection(
                    baseOffset: 0,
                    extentOffset: controller.text.length,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Extra per item (Rs.)',
                    helperText: 'Enter 0 to remove the party surcharge.',
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    final amount = double.tryParse(text);
                    return amount == null ||
                            !amount.isFinite ||
                            amount < 0 ||
                            amount > 99999999.99 ||
                            !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)
                        ? 'Enter a valid amount with up to 2 decimals'
                        : null;
                  },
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
                  if (formKey.currentState!.validate()) {
                    Navigator.pop(
                      dialogContext,
                      double.parse(controller.text.trim()),
                    );
                  }
                },
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      );
      if (amount == null || !mounted) return;
      await _repository.setPartySurcharge(item.id, amount);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Party surcharge saved')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save party surcharge: $error')),
        );
      }
    } finally {
      controller.dispose();
    }
  }

  Future<void> _manageModifiers(MenuItem item) async {
    final name = TextEditingController();
    final price = TextEditingController();
    var modifiers = <ItemModifier>[];
    String? error;
    var busy = false;
    try {
      modifiers = await _repository.fetchModifiers(item.id);
    } catch (e) {
      error = 'Could not load add-ons: $e';
    }
    if (!mounted) return;
    await showPosDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => Theme(
          data: Theme.of(context),
          child: AlertDialog(
            scrollable: true,
            title: PosDialogHeader(
              icon: Icons.tune_rounded,
              title: 'Add-ons',
              subtitle: item.name,
              onClose: () => Navigator.pop(dialogContext),
            ),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Extras appear when this item is added to a bill. Their price is charged per item quantity.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: modifiers.isEmpty
                        ? 52
                        : (modifiers.length * 68.0).clamp(68.0, 204.0),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final modifier in modifiers)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(modifier.name),
                            subtitle: Text(
                              'Rs. ${modifier.price.toStringAsFixed(2)} · ${modifier.isAvailable ? 'Available' : 'Hidden from POS'}',
                            ),
                            trailing: IconButton(
                              tooltip: modifier.isAvailable
                                  ? 'Hide add-on'
                                  : 'Make available',
                              icon: Icon(
                                modifier.isAvailable
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed: busy
                                  ? null
                                  : () async {
                                      setDialogState(() => busy = true);
                                      try {
                                        await _repository.setModifierAvailable(
                                          modifier.id,
                                          !modifier.isAvailable,
                                        );
                                        modifiers = await _repository
                                            .fetchModifiers(item.id);
                                        error = null;
                                      } catch (e) {
                                        error = e.toString();
                                      }
                                      if (context.mounted) {
                                        setDialogState(() => busy = false);
                                      }
                                    },
                            ),
                          ),
                        if (modifiers.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(12),
                            child: Text('No add-ons configured yet.'),
                          ),
                      ],
                    ),
                  ),
                  const Divider(),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: name,
                          maxLength: 60,
                          decoration: const InputDecoration(
                            labelText: 'Add-on name',
                            counterText: '',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 140,
                        child: TextField(
                          controller: price,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Price (Rs.)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    AppNotice(tone: AppNoticeTone.error, message: error!),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(dialogContext),
                child: const Text('Done'),
              ),
              FilledButton.icon(
                onPressed: busy
                    ? null
                    : () async {
                        final parsedPrice = double.tryParse(price.text.trim());
                        if (name.text.trim().isEmpty ||
                            parsedPrice == null ||
                            parsedPrice < 0) {
                          setDialogState(
                            () => error =
                                'Enter an add-on name and a valid non-negative price.',
                          );
                          return;
                        }
                        setDialogState(() {
                          busy = true;
                          error = null;
                        });
                        try {
                          await _repository.addModifier(
                            item.id,
                            name.text,
                            parsedPrice,
                          );
                          modifiers = await _repository.fetchModifiers(item.id);
                          name.clear();
                          price.clear();
                          if (mounted) _load();
                        } catch (e) {
                          error = e.toString();
                        }
                        if (context.mounted) setDialogState(() => busy = false);
                      },
                icon: const Icon(Icons.add),
                label: const Text('Add add-on'),
              ),
            ],
          ),
        ),
      ),
    );
    name.dispose();
    price.dispose();
  }
}

enum _FormMode { category, item, stock }

class _InventoryForm extends StatefulWidget {
  const _InventoryForm({
    required this.mode,
    required this.categories,
    required this.inventoryItems,
    required this.repository,
    required this.onSaved,
    this.item,
    this.editingCategory,
  });
  final _FormMode mode;
  final List<Category> categories;
  final List<MenuItem> inventoryItems;
  final InventoryRepository repository;
  final VoidCallback onSaved;
  final MenuItem? item;
  final Category? editingCategory;
  @override
  State<_InventoryForm> createState() => _InventoryFormState();
}

class _InventoryFormState extends State<_InventoryForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _defaultCost = TextEditingController();
  final _partySurcharge = TextEditingController(text: '0.00');
  final _quantity = TextEditingController();
  final _stockUnitsPerSale = TextEditingController(text: '1');
  String? _category;
  String _iconKey = CategoryIcons.defaultKey;
  bool _trackStock = false;
  bool _useSharedStock = false;
  String? _stockSourceItemId;
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    final existingItem = widget.mode == _FormMode.item ? widget.item : null;
    _name.text = widget.editingCategory?.name ?? existingItem?.name ?? '';
    if (widget.mode == _FormMode.item && existingItem == null) {
      _price.text = '0.00';
    }
    if (existingItem != null) {
      _price.text = existingItem.price.toStringAsFixed(2);
      _defaultCost.text = existingItem.defaultCost?.toStringAsFixed(2) ?? '';
      _partySurcharge.text = existingItem.partySurcharge.toStringAsFixed(2);
      _category = existingItem.categoryId;
      _trackStock =
          existingItem.tracksStockDirectly || existingItem.usesSharedStock;
      _useSharedStock = existingItem.usesSharedStock;
      _stockSourceItemId = existingItem.stockSourceItemId;
      _stockUnitsPerSale.text = existingItem.stockUnitsPerSale.toString();
      if (!existingItem.tracksStockDirectly) _quantity.text = '0';
    }
    _iconKey = CategoryIcons.resolve(widget.editingCategory?.iconKey).key;
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _defaultCost.dispose();
    _partySurcharge.dispose();
    _quantity.dispose();
    _stockUnitsPerSale.dispose();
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
          if (widget.editingCategory != null) {
            await widget.repository.updateCategory(
              categoryId: widget.editingCategory!.id,
              name: _name.text,
              iconKey: _iconKey,
            );
          } else {
            await widget.repository.createCategory(
              _name.text,
              iconKey: _iconKey,
            );
          }
        case _FormMode.item:
          final existingItem = widget.item;
          final stock = _useSharedStock || !_trackStock
              ? null
              : existingItem?.tracksStockDirectly == true
              ? existingItem!.stockQuantity
              : int.parse(_quantity.text.trim());
          if (existingItem == null) {
            await widget.repository.createItem(
              name: _name.text,
              categoryId: _category!,
              price: double.parse(_price.text.trim()),
              defaultCost: _defaultCost.text.trim().isEmpty
                  ? null
                  : double.parse(_defaultCost.text.trim()),
              partySurcharge: double.parse(_partySurcharge.text.trim()),
              stock: stock,
              stockSourceItemId: _useSharedStock ? _stockSourceItemId : null,
              stockUnitsPerSale: _useSharedStock
                  ? int.parse(_stockUnitsPerSale.text.trim())
                  : 1,
            );
          } else {
            await widget.repository.updateItem(
              itemId: existingItem.id,
              name: _name.text,
              categoryId: _category!,
              price: double.parse(_price.text.trim()),
              defaultCost: _defaultCost.text.trim().isEmpty
                  ? null
                  : double.parse(_defaultCost.text.trim()),
              partySurcharge: double.parse(_partySurcharge.text.trim()),
              stock: stock,
              stockSourceItemId: _useSharedStock ? _stockSourceItemId : null,
              stockUnitsPerSale: _useSharedStock
                  ? int.parse(_stockUnitsPerSale.text.trim())
                  : 1,
            );
          }
        case _FormMode.stock:
          final enteredPrice = _price.text.trim();
          final parsedPrice = enteredPrice.isEmpty
              ? null
              : double.parse(enteredPrice);
          await widget.repository.addStock(
            widget.item!.id,
            int.parse(_quantity.text.trim()),
            newSellingPrice:
                parsedPrice != null && parsedPrice != widget.item!.price
                ? parsedPrice
                : null,
          );
      }
      widget.onSaved();
      if (mounted) Navigator.pop(context, true);
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(
          () => _error =
              (e.code == 'PGRST204' || e.code == '42703') &&
                  e.message.contains('icon_key')
              ? 'Category editing is not installed yet. Run supabase/category_icons.sql in Supabase SQL Editor.'
              : e.code == 'PGRST202'
              ? 'Stock service is not installed in Supabase. Run supabase/inventory.sql in SQL Editor, then try again.'
              : e.code == '42501'
              ? 'Admin access was denied. If an Admin PIN is configured, verify it again and retry. If this is the first setup, confirm that this account has the Admin role.'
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
    final editingItem = item && widget.item != null;
    final needsOpeningStock =
        item &&
        _trackStock &&
        !_useSharedStock &&
        (!editingItem || widget.item?.tracksStockDirectly != true);
    return PopScope(
      canPop: true,
      child: AlertDialog(
        title: PosDialogHeader(
          icon: stock ? Icons.inventory_2_outlined : Icons.edit_note_outlined,
          title: stock
              ? 'Add stock · ${widget.item!.name}'
              : item
              ? editingItem
                    ? 'Edit item · ${widget.item!.name}'
                    : 'New menu item'
              : widget.editingCategory != null
              ? 'Edit category'
              : 'New category',
          subtitle: stock
              ? 'Update available quantity'
              : 'Inventory and menu details',
          onClose: () => Navigator.pop(context),
        ),
        content: SizedBox(
          width: widget.mode == _FormMode.category ? 560 : 460,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight:
                  (MediaQuery.sizeOf(context).height -
                          MediaQuery.viewInsetsOf(context).bottom -
                          240)
                      .clamp(130.0, 620.0),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 12, bottom: 6),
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
                        decoration: InputDecoration(
                          labelText: item ? 'Food / item name' : 'Name',
                          border: OutlineInputBorder(),
                        ),
                        maxLength: 120,
                        validator: (v) =>
                            (v?.trim().isEmpty ?? true) ? 'Enter a name' : null,
                      ),
                    if (widget.mode == _FormMode.category) ...[
                      const SizedBox(height: 12),
                      CategoryIconPicker(
                        value: _iconKey,
                        onChanged: _saving
                            ? null
                            : (key) => setState(() => _iconKey = key),
                      ),
                    ],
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
                                CategoryIcons.resolve(c.iconKey).icon,
                                leading: CategorySymbol(
                                  iconKey: c.iconKey,
                                  size: 18,
                                  color: AppTheme.posGreen,
                                ),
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
                        keyboardType: TextInputType.number,
                        inputFormatters: const [CentsInputFormatter()],
                        onTap: () => _price.selection = TextSelection(
                          baseOffset: 0,
                          extentOffset: _price.text.length,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Selling price (Rs.)',
                          helperText: 'Enter the selling price for this item.',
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
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _defaultCost,
                        enabled: !_saving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Default / estimated unit cost (optional)',
                          helperText:
                              'Used when no supplier cost is available; for prepared items enter a recipe estimate.',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          final text = value?.trim() ?? '';
                          if (text.isEmpty) return null;
                          final amount = double.tryParse(text);
                          return amount == null ||
                                  !amount.isFinite ||
                                  amount < 0 ||
                                  amount > 99999999.99 ||
                                  !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)
                              ? 'Enter a valid cost with up to 2 decimals'
                              : null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _partySurcharge,
                        enabled: !_saving,
                        keyboardType: TextInputType.number,
                        inputFormatters: const [CentsInputFormatter()],
                        onTap: () => _partySurcharge.selection = TextSelection(
                          baseOffset: 0,
                          extentOffset: _partySurcharge.text.length,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Party surcharge per item (Rs.)',
                          helperText:
                              'Added only to party orders. Use 0 for none.',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          final text = value?.trim() ?? '';
                          final amount = double.tryParse(text);
                          return amount == null ||
                                  !amount.isFinite ||
                                  amount < 0 ||
                                  amount > 99999999.99 ||
                                  !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)
                              ? 'Enter a valid amount with up to 2 decimals'
                              : null;
                        },
                      ),
                      const SizedBox(height: 18),
                      Material(
                        color: PosPalette.of(context).field,
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: PosPalette.of(context).border,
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
                              'Enable for drinks, cigarettes and counted items. Shared items are tracked from their base stock.',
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
                              : (v) => setState(() {
                                  _trackStock = v;
                                  if (!v) {
                                    _useSharedStock = false;
                                    _stockSourceItemId = null;
                                  }
                                }),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Material(
                        color: PosPalette.of(context).field,
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: PosPalette.of(context).border,
                          ),
                        ),
                        child: SwitchListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          title: const Text(
                            'Sell from another item\'s stock',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Padding(
                            padding: EdgeInsets.only(top: 5),
                            child: Text(
                              'Use for packet/box products that consume a shared base stock.',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: Color(0xFF99A69B),
                              ),
                            ),
                          ),
                          value: _useSharedStock,
                          onChanged: _saving
                              ? null
                              : (v) => setState(() {
                                  _useSharedStock = v;
                                  // A shared item is still stock-tracked; its
                                  // quantity is derived from the selected base
                                  // item instead of owning a separate balance.
                                  if (v) _trackStock = true;
                                  if (!v) _stockSourceItemId = null;
                                }),
                        ),
                      ),
                      if (_useSharedStock) ...[
                        const SizedBox(height: 12),
                        PosSelectField<String>(
                          value: _stockSourceItemId,
                          label: 'Base stock item',
                          hint: 'Select the single-unit inventory item',
                          options: widget.inventoryItems
                              .where(
                                (candidate) =>
                                    candidate.tracksStockDirectly &&
                                    candidate.id != widget.item?.id,
                              )
                              .map(
                                (candidate) => PosSelectOption(
                                  candidate.id,
                                  '${candidate.name} · ${candidate.stockQuantity} base units',
                                  Icons.inventory_2_outlined,
                                ),
                              )
                              .toList(growable: false),
                          onChanged: _saving
                              ? null
                              : (value) =>
                                    setState(() => _stockSourceItemId = value),
                          validator: (value) => _useSharedStock && value == null
                              ? 'Select the base stock item'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _stockUnitsPerSale,
                          enabled: !_saving,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Base units used per sale',
                            helperText:
                                'Example: one cigarette packet uses 20 single cigarettes.',
                            border: OutlineInputBorder(),
                          ),
                          validator: (value) {
                            if (!_useSharedStock) return null;
                            final units = int.tryParse(value?.trim() ?? '');
                            return units == null || units <= 0
                                ? 'Enter a whole number greater than zero'
                                : null;
                          },
                        ),
                      ],
                      const SizedBox(height: 16),
                    ],
                    if (stock) ...[
                      Text(
                        'Current stock: ${widget.item!.stockQuantity ?? 'Not tracked'}',
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Current selling price: Rs. ${widget.item!.price.toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'This quantity is added to the current stock. Enter a new selling price only when it must change.',
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _price,
                        enabled: !_saving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'New selling price (optional)',
                          helperText: 'Leave blank to keep the current price.',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          final text = value?.trim() ?? '';
                          if (text.isEmpty) return null;
                          final amount = double.tryParse(text);
                          return amount == null ||
                                  !amount.isFinite ||
                                  amount < 0 ||
                                  amount > 99999999.99 ||
                                  !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)
                              ? 'Enter a valid price with up to 2 decimals'
                              : null;
                        },
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (editingItem && widget.item!.tracksStockDirectly) ...[
                      Text(
                        'Current stock: ${widget.item!.stockQuantity}. Use Add stock or Adjust to change this quantity.',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF99A69B),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (stock || needsOpeningStock)
                      TextFormField(
                        controller: _quantity,
                        enabled: !_saving,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: stock
                              ? 'Quantity to add'
                              : 'Opening stock',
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
                        child: AppNotice(
                          tone: AppNoticeTone.error,
                          message: _error!,
                        ),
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

class _StockValuationView extends StatefulWidget {
  const _StockValuationView({
    // ignore: unused_element_parameter
    super.key,
    required this.repository,
    required this.onBack,
    // ignore: unused_element_parameter
    this.navigation,
  });
  final InventoryRepository repository;
  final VoidCallback onBack;
  final Widget? navigation;

  @override
  State<_StockValuationView> createState() => _StockValuationViewState();
}

class _StockValuationViewState extends State<_StockValuationView> {
  List<StockValuationLine>? _lines;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _lines = null;
      _error = null;
    });
    try {
      final lines = await widget.repository.fetchStockValuation();
      if (mounted) setState(() => _lines = lines);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              'Could not load the stock valuation. Run '
              'supabase/stock_valuation_report.sql in Supabase SQL Editor, '
              'then try again.\n$error',
        );
      }
    }
  }

  String _money(double value) => 'Rs. ${value.toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    final cost =
        lines?.fold<double>(0, (sum, line) => sum + line.costValue) ?? 0;
    final retail =
        lines?.fold<double>(0, (sum, line) => sum + line.retailValue) ?? 0;
    final unknown =
        lines?.fold<int>(0, (sum, line) => sum + line.costUnknownQuantity) ?? 0;
    return AlertDialog(
      title: PosDialogHeader(
        icon: Icons.assessment_outlined,
        title: 'Stock valuation',
        subtitle: 'Current tracked inventory value',
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: 980,
        height: (MediaQuery.sizeOf(context).height * .62).clamp(190.0, 560.0),
        child: lines == null && _error == null
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _total(
                        'Cost value recorded',
                        _money(cost),
                        AppTheme.posGreen,
                      ),
                      _total(
                        'Retail value',
                        _money(retail),
                        Colors.lightBlueAccent,
                      ),
                      _total(
                        'Potential margin on stock',
                        unknown == 0 ? _money(retail - cost) : 'N/A',
                        Colors.orangeAccent,
                      ),
                    ],
                  ),
                  if (unknown > 0) ...[
                    const SizedBox(height: 14),
                    Text(
                      '$unknown stock units have no known cost. Cost value includes known units only; potential profit is unavailable.',
                      style: const TextStyle(
                        color: Colors.orangeAccent,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Text(
                    'CURRENT TRACKED STOCK',
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFF9CAB9F),
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: lines!.isEmpty
                        ? const Center(
                            child: Text(
                              'No tracked stock is currently on hand.',
                            ),
                          )
                        : ListView.separated(
                            itemCount: lines.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final line = lines[index];
                              return ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 4,
                                ),
                                title: Text(line.itemName),
                                subtitle: Text(
                                  '${line.categoryName} · ${line.stockQuantity} in stock'
                                  '${line.costUnknownQuantity == 0 ? '' : ' · ${line.costUnknownQuantity} cost not recorded'}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: line.costUnknownQuantity == 0
                                        ? const Color(0xFF99A69B)
                                        : Colors.orangeAccent,
                                  ),
                                ),
                                trailing: SizedBox(
                                  width: 205,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        line.costUnknownQuantity == 0
                                            ? 'Cost  ${_money(line.costValue)}'
                                            : line.costKnownQuantity == 0
                                            ? 'Cost missing'
                                            : 'Known cost  ${_money(line.costValue)}',
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        'Retail  ${_money(line.retailValue)}',
                                        style: const TextStyle(
                                          color: Colors.lightBlueAccent,
                                          fontWeight: FontWeight.w600,
                                        ),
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
      actions: [
        if (lines != null)
          TextButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: const Text('Refresh'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _total(String label, String value, Color color) => Container(
    width: 220,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Color(0xFF9CAB9F)),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    ),
  );
}
