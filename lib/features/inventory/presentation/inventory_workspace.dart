import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/clearable_search_field.dart';
import '../../../core/presentation/category_symbol.dart';
import '../../pos/data/models/menu_models.dart';

enum _StockFilter { all, tracked, low, soldOut, untracked }

class InventoryWorkspace extends StatefulWidget {
  const InventoryWorkspace({
    super.key,
    required this.items,
    required this.categories,
    required this.loading,
    required this.onRefresh,
    required this.onNewItem,
    required this.onNewCategory,
    required this.onAddStock,
    this.onAdjustStock,
    this.onEditItem,
    this.onViewAdjustments,
    this.onViewValuation,
    this.onManageCategories,
    this.onEditCategory,
    this.onManageModifiers,
    this.onEditPartySurcharge,
    this.error,
    this.embedded = false,
    this.categoriesOnRight = false,
    this.navigation,
  });
  final bool embedded, categoriesOnRight;
  final Widget? navigation;
  final List<MenuItem> items;
  final List<Category> categories;
  final bool loading;
  final String? error;
  final VoidCallback onRefresh, onNewItem, onNewCategory;
  final ValueChanged<MenuItem> onAddStock;
  final ValueChanged<MenuItem>? onAdjustStock;
  final ValueChanged<MenuItem>? onEditItem;
  final VoidCallback? onViewAdjustments;
  final VoidCallback? onViewValuation;
  final VoidCallback? onManageCategories;
  final ValueChanged<Category>? onEditCategory;
  final ValueChanged<MenuItem>? onManageModifiers;
  final ValueChanged<MenuItem>? onEditPartySurcharge;
  @override
  State<InventoryWorkspace> createState() => _InventoryWorkspaceState();
}

class _InventoryWorkspaceState extends State<InventoryWorkspace> {
  String _search = '';
  String? _category;
  _StockFilter _stock = _StockFilter.all;
  bool _matches(MenuItem item) => switch (_stock) {
    _StockFilter.all => true,
    _StockFilter.tracked => item.stockQuantity != null,
    _StockFilter.low => item.isLowStock,
    _StockFilter.soldOut => item.isSoldOut,
    _StockFilter.untracked => item.stockQuantity == null,
  };
  String _categoryName(MenuItem item) =>
      widget.categories
          .where((c) => c.id == item.categoryId)
          .firstOrNull
          ?.name ??
      'Uncategorised';
  Widget _panel(Widget child) => Container(
    decoration: BoxDecoration(
      color: PosPalette.of(context).panel,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: PosPalette.of(context).border),
    ),
    child: child,
  );

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: Builder(
      builder: (context) => LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 950;
          final filtered = widget.items
              .where(
                (i) =>
                    (_category == null || i.categoryId == _category) &&
                    _matches(i) &&
                    '${i.name} ${_categoryName(i)}'.toLowerCase().contains(
                      _search.toLowerCase(),
                    ),
              )
              .toList();
          final categoryPanel = SizedBox(
            width: 232,
            child: _panel(
              ListView(
                children: [
                  const Padding(
                    padding: EdgeInsets.all(18),
                    child: Text(
                      'CATEGORIES',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF9CAB9F),
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                  _categoryTile(null, 'All items'),
                  ...widget.categories.map((c) => _categoryTile(c.id, c.name)),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: OutlinedButton.icon(
                      onPressed: widget.onNewCategory,
                      icon: const Icon(
                        Icons.create_new_folder_outlined,
                        size: 18,
                      ),
                      label: const Text('New category'),
                    ),
                  ),
                ],
              ),
            ),
          );
          final content = Padding(
            padding: EdgeInsets.all(wide ? 16 : 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wide && !widget.categoriesOnRight) ...[
                  categoryPanel,
                  const SizedBox(width: 16),
                ],
                Expanded(
                  child: CustomScrollView(
                    key: const PageStorageKey('inventory-workspace'),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (widget.navigation != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 20),
                                child: widget.navigation,
                              ),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Your inventory',
                                      style: TextStyle(
                                        fontSize: 25,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    SizedBox(height: 5),
                                    Text(
                                      'Manage your menu and receive new stock.',
                                      style: TextStyle(
                                        color: Color(0xFF99A69B),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    if (widget.onViewAdjustments != null)
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 44),
                                        ),
                                        onPressed: widget.loading
                                            ? null
                                            : widget.onViewAdjustments,
                                        icon: const Icon(
                                          Icons.history,
                                          size: 18,
                                        ),
                                        label: const Text(
                                          'Adjustments & wastage',
                                        ),
                                      ),
                                    if (widget.onViewValuation != null)
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 44),
                                        ),
                                        onPressed: widget.loading
                                            ? null
                                            : widget.onViewValuation,
                                        icon: const Icon(
                                          Icons.assessment_outlined,
                                          size: 18,
                                        ),
                                        label: const Text('Stock valuation'),
                                      ),
                                    if (!wide)
                                      OutlinedButton.icon(
                                        onPressed: widget.onNewCategory,
                                        icon: const Icon(
                                          Icons.create_new_folder_outlined,
                                          size: 18,
                                        ),
                                        label: const Text('New category'),
                                      ),
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(0, 44),
                                      ),
                                      onPressed:
                                          widget.loading || widget.error != null
                                          ? null
                                          : widget.onNewItem,
                                      icon: const Icon(Icons.add),
                                      label: const Text('New item'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                _stat(
                                  'Total items',
                                  widget.items.length,
                                  Icons.inventory_2_outlined,
                                  AppTheme.posGreen,
                                ),
                                _stat(
                                  'Tracked',
                                  widget.items
                                      .where((i) => i.stockQuantity != null)
                                      .length,
                                  Icons.track_changes,
                                  Colors.lightBlueAccent,
                                ),
                                _stat(
                                  'Low stock',
                                  widget.items
                                      .where((i) => i.isLowStock)
                                      .length,
                                  Icons.warning_amber_rounded,
                                  Colors.orangeAccent,
                                ),
                                _stat(
                                  'Sold out',
                                  widget.items.where((i) => i.isSoldOut).length,
                                  Icons.remove_shopping_cart_outlined,
                                  Colors.redAccent,
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            ClearableSearchField(
                              initialValue: _search,
                              onChanged: (value) =>
                                  setState(() => _search = value),
                              decoration: const InputDecoration(
                                prefixIcon: Icon(Icons.search),
                                hintText: 'Search items or categories…',
                              ),
                            ),
                            const SizedBox(height: 10),
                            if (!wide)
                              Row(
                                children: [
                                  Expanded(
                                    child: SizedBox(
                                      height: 48,
                                      child: ListView(
                                        scrollDirection: Axis.horizontal,
                                        children: [
                                          _categoryChip(null, 'All items'),
                                          ...widget.categories.map(
                                            (c) => _categoryChip(c.id, c.name),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            SizedBox(
                              height: 48,
                              child: ListView(
                                scrollDirection: Axis.horizontal,
                                children: _StockFilter.values
                                    .map(
                                      (filter) => Padding(
                                        padding: const EdgeInsets.only(
                                          right: 8,
                                        ),
                                        child: ChoiceChip(
                                          label: Text(switch (filter) {
                                            _StockFilter.all => 'All stock',
                                            _StockFilter.tracked => 'Tracked',
                                            _StockFilter.low => 'Low stock',
                                            _StockFilter.soldOut => 'Sold out',
                                            _StockFilter.untracked =>
                                              'Not tracked',
                                          }),
                                          selected: _stock == filter,
                                          onSelected: (_) =>
                                              setState(() => _stock = filter),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                '${filtered.length} items shown',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF9CAB9F),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.loading ||
                          widget.error != null ||
                          filtered.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: widget.loading
                              ? const Center(child: CircularProgressIndicator())
                              : widget.error != null
                              ? Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        widget.error!,
                                        textAlign: TextAlign.center,
                                      ),
                                      TextButton(
                                        onPressed: widget.onRefresh,
                                        child: const Text('Retry'),
                                      ),
                                    ],
                                  ),
                                )
                              : filtered.isEmpty
                              ? Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.inventory_2_outlined,
                                        size: 44,
                                        color: Colors.grey,
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        widget.items.isEmpty
                                            ? 'Create your first category and menu item.'
                                            : 'No items match these filters.',
                                      ),
                                    ],
                                  ),
                                )
                              : const SizedBox.shrink(),
                        )
                      else
                        SliverList.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, index) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, index) => _itemRow(
                            filtered[index],
                            wide && box.maxWidth >= 1200,
                          ),
                        ),
                    ],
                  ),
                ),
                if (wide && widget.categoriesOnRight) ...[
                  const SizedBox(width: 16),
                  categoryPanel,
                ],
              ],
            ),
          );
          if (widget.embedded) return content;
          return Scaffold(
            appBar: AppBar(
              title: const Text(
                'INVENTORY & MENU',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
              actions: [
                if (box.maxWidth > 650)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Center(
                      child: Text(
                        'THAL ARANA POS',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF8F9E94),
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: 'Refresh inventory',
                  onPressed: widget.loading ? null : widget.onRefresh,
                  icon: const Icon(Icons.refresh),
                ),
                const SizedBox(width: 12),
              ],
            ),
            body: content,
          );
        },
      ),
    ),
  );

  Widget _categoryTile(String? id, String name) => ListTile(
    minTileHeight: 48,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
    horizontalTitleGap: 8,
    selected: _category == id,
    selectedColor: AppTheme.posGreen,
    selectedTileColor: AppTheme.posGreen.withValues(alpha: .12),
    leading: id == null
        ? const Icon(Icons.apps, size: 20)
        : CategorySymbol(
            iconKey: widget.categories
                .where((c) => c.id == id)
                .firstOrNull
                ?.iconKey,
            size: 20,
          ),
    title: Text(name, style: const TextStyle(fontSize: 13)),
    trailing: SizedBox(
      width: 64,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            '${id == null ? widget.items.length : widget.items.where((i) => i.categoryId == id).length}',
            style: const TextStyle(fontSize: 10),
          ),
          if (id != null && widget.onEditCategory != null) ...[
            const SizedBox(width: 1),
            IconButton(
              tooltip: 'Edit $name',
              constraints: const BoxConstraints.tightFor(width: 40, height: 44),
              padding: EdgeInsets.zero,
              iconSize: 18,
              onPressed: () {
                final category = widget.categories
                    .where((category) => category.id == id)
                    .firstOrNull;
                if (category != null) widget.onEditCategory!(category);
              },
              icon: const Icon(Icons.edit_outlined),
            ),
          ] else
            const SizedBox(width: 40),
        ],
      ),
    ),
    onTap: () => setState(() => _category = id),
  );
  Widget _categoryChip(String? id, String name) {
    final selected = _category == id;
    final canEdit = id != null && selected && widget.onEditCategory != null;
    final palette = PosPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: selected
            ? AppTheme.posGreen.withValues(alpha: .16)
            : palette.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected
                ? AppTheme.posGreen.withValues(alpha: .45)
                : palette.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _category = id),
              child: Padding(
                padding: EdgeInsets.fromLTRB(canEdit ? 12 : 16, 6, 12, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (selected) ...[
                      const Icon(Icons.check, size: 17),
                      const SizedBox(width: 6),
                    ],
                    Text(name),
                  ],
                ),
              ),
            ),
            if (canEdit)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Semantics(
                  button: true,
                  label: 'Edit $name',
                  child: GestureDetector(
                    key: const ValueKey('edit-selected-category'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      final category = widget.categories
                          .where((category) => category.id == id)
                          .firstOrNull;
                      if (category != null) widget.onEditCategory!(category);
                    },
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: palette.panel.withValues(alpha: .82),
                        border: Border.all(
                          color: AppTheme.posGreen.withValues(alpha: .3),
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.edit_outlined,
                        size: 17,
                        color: AppTheme.posGreen,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, int count, IconData icon, Color color) => _panel(
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$count',
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                label,
                style: const TextStyle(color: Color(0xFF99A69B), fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _itemRow(MenuItem item, bool wide) {
    final color = item.isSoldOut
        ? Colors.redAccent
        : item.isLowStock
        ? Colors.orangeAccent
        : AppTheme.posGreen;
    final stock = item.stockQuantity == null
        ? 'Not tracked'
        : item.isSoldOut
        ? 'Sold out'
        : item.usesSharedStock
        ? '${item.stockQuantity} sellable · ${item.stockUnitsPerSale} ${item.stockSourceName ?? 'base'} each'
        : '${item.stockQuantity} in stock';
    return _panel(
      Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            if (wide) ...[
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: CategorySymbol(
                  iconKey: widget.categories
                      .where((c) => c.id == item.categoryId)
                      .firstOrNull
                      ?.iconKey,
                  color: color,
                ),
              ),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${_categoryName(item)}${item.isAvailable ? '' : ' · Unavailable'}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF99A69B),
                    ),
                  ),
                  if (!wide) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Rs. ${item.price.toStringAsFixed(2)} · $stock',
                      style: TextStyle(fontSize: 12, color: color),
                    ),
                  ],
                  if (item.partySurcharge > 0) ...[
                    const SizedBox(height: 3),
                    Text(
                      'Party + Rs. ${item.partySurcharge.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.orangeAccent,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (wide) ...[
              SizedBox(
                width: 110,
                child: Text(
                  'Rs. ${item.price.toStringAsFixed(2)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              SizedBox(
                width: 120,
                child: Text(
                  stock,
                  style: TextStyle(color: color, fontSize: 12),
                ),
              ),
            ],
            const SizedBox(width: 8),
            if (widget.onEditItem != null)
              IconButton(
                tooltip: 'Edit item',
                onPressed: () => widget.onEditItem?.call(item),
                icon: const Icon(Icons.edit_outlined),
              ),
            if (widget.onManageModifiers != null)
              IconButton(
                tooltip: 'Manage add-ons',
                onPressed: () => widget.onManageModifiers?.call(item),
                icon: const Icon(Icons.tune, color: AppTheme.posGreen),
              ),
            if (widget.onEditPartySurcharge != null)
              IconButton(
                tooltip: 'Set party surcharge',
                onPressed: () => widget.onEditPartySurcharge?.call(item),
                icon: const Icon(
                  Icons.celebration_outlined,
                  color: Colors.orangeAccent,
                ),
              ),
            FilledButton.tonalIcon(
              onPressed: !item.tracksStockDirectly
                  ? null
                  : () => widget.onAddStock(item),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.posGreen.withValues(alpha: .12),
                foregroundColor: AppTheme.posGreen,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                minimumSize: const Size(44, 44),
              ),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add stock'),
            ),
            if (widget.onAdjustStock != null) ...[
              const SizedBox(width: 4),
              FilledButton.tonalIcon(
                // Keep the action in every item row.  A disabled button makes
                // it clear that non-tracked items cannot be adjusted while
                // preserving the same visual action alignment.
                onPressed: item.tracksStockDirectly
                    ? () => widget.onAdjustStock?.call(item)
                    : null,
                style: FilledButton.styleFrom(
                  foregroundColor: Colors.orangeAccent,
                  backgroundColor: Colors.orangeAccent.withValues(alpha: .10),
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                icon: const Icon(Icons.remove_circle_outline, size: 18),
                label: const Text('Adjust'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
