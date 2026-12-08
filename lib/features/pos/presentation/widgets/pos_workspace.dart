import 'package:flutter/material.dart';
import '../../data/models/menu_models.dart';
import '../bloc/cart_cubit.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/pos_select_field.dart';
import '../../../../core/widgets/clearable_search_field.dart';
import '../../../../core/widgets/height_safe_panel.dart';
import '../../../../core/widgets/restaurant_logo.dart';
import '../../../../core/widgets/software_attribution.dart';
import '../../../../core/presentation/category_icons.dart';
import '../../../../core/presentation/category_symbol.dart';

class PosWorkspace extends StatelessWidget {
  const PosWorkspace({
    super.key,
    required this.categories,
    required this.items,
    required this.cart,
    required this.loading,
    required this.busy,
    required this.categoryId,
    required this.search,
    required this.payment,
    this.onUnpaidBills,
    this.onInvoices,
    this.invoiceCount = 0,
    this.editingUnpaid = false,
    required this.onCategory,
    required this.onSearch,
    required this.onAdd,
    this.onAddSelection,
    required this.onDecrease,
    this.onModifierQuantityChange,
    required this.onRemove,
    required this.onClear,
    required this.onDiscount,
    required this.onOrderType,
    required this.onPayment,
    required this.onCheckout,
    this.onCheckoutAndPrint,
    this.onPrintUnpaidBill,
    this.onSaveUnpaidOrder,
    this.onIssueInvoiceOrder,
    this.onPrintIssuedBill,
    this.onPrintIssuedKot,
    this.issuedNumber,
    this.editingIssued = false,
    this.onCorrectIssued,
    this.correctionMode = false,
    this.onCancelCorrection,
    required this.onPrinter,
    required this.onRefresh,
    this.error,
    this.saveError,
    this.checkoutLocked = false,
    this.onAdmin,
    this.onCashDrawer,
    this.onSignOut,
    this.offlineMode = false,
    this.pendingSyncCount = 0,
    this.onPendingBills,
    this.onPendingOrders,
    this.pendingFulfillmentCount = 0,
    this.unpaidBillCount = 0,
    this.lowStockCount = 0,
    this.onLowStockAlerts,
    this.categoriesVisible = true,
    this.onToggleCategories,
  });
  final List<Category> categories;
  final List<MenuItem> items;
  final CartState cart;
  final bool loading, busy;
  final String? categoryId, error;
  final String? saveError;
  final bool checkoutLocked;
  final VoidCallback? onAdmin, onCashDrawer, onSignOut;
  final bool offlineMode;
  final int pendingSyncCount;
  final VoidCallback? onPendingBills;
  final VoidCallback? onPendingOrders;
  final int pendingFulfillmentCount;
  final int unpaidBillCount;
  final int lowStockCount;
  final VoidCallback? onLowStockAlerts;
  final bool categoriesVisible;
  final VoidCallback? onToggleCategories;
  final String search, payment;
  final VoidCallback? onUnpaidBills;
  final VoidCallback? onInvoices;
  final int invoiceCount;
  final bool editingUnpaid;
  final ValueChanged<String?> onCategory;
  final ValueChanged<String> onSearch, onRemove, onDecrease, onPayment;
  final void Function(String lineId, String modifierId, int delta)?
  onModifierQuantityChange;
  final ValueChanged<MenuItem> onAdd;
  final void Function(MenuItem, List<SelectedModifier>)? onAddSelection;
  final ValueChanged<OrderType> onOrderType;
  final VoidCallback onClear, onDiscount, onCheckout, onPrinter, onRefresh;
  final VoidCallback? onCheckoutAndPrint, onPrintIssuedBill, onPrintIssuedKot;
  final VoidCallback? onPrintUnpaidBill;
  final VoidCallback? onSaveUnpaidOrder;
  final VoidCallback? onIssueInvoiceOrder;
  final int? issuedNumber;
  final bool editingIssued;
  final VoidCallback? onCorrectIssued;
  final bool correctionMode;
  final VoidCallback? onCancelCorrection;

  String _itemIconKey(MenuItem item) => CategoryIcons.resolve(
    categories.where((c) => c.id == item.categoryId).firstOrNull?.iconKey,
  ).key;

  String _category(MenuItem item) =>
      categories.where((c) => c.id == item.categoryId).firstOrNull?.name ??
      'Menu';
  String _money(int cents) => 'Rs. ${(cents / 100).toStringAsFixed(2)}';

  void _increaseLine(CartLine line) {
    final addSelection = onAddSelection;
    if (addSelection != null) {
      addSelection(line.item, line.modifiers);
    } else {
      onAdd(line.item);
    }
  }

  Widget _modifierQuantityButton({
    required String tooltip,
    required IconData icon,
    required bool enabled,
    required VoidCallback onPressed,
  }) => IconButton(
    tooltip: tooltip,
    onPressed: enabled ? onPressed : null,
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    padding: EdgeInsets.zero,
    icon: Icon(icon, size: 17),
  );

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: Builder(
      builder: (context) => LayoutBuilder(
        builder: (context, box) {
          final compact = box.maxWidth < 950;
          final sidebar = box.maxWidth >= 1200;
          final palette = PosPalette.of(context);
          final reduceMotion =
              MediaQuery.maybeOf(context)?.disableAnimations == true;
          return DefaultTabController(
            length: 2,
            child: Scaffold(
              appBar: AppBar(
                backgroundColor: palette.bar,
                leading: sidebar && onToggleCategories != null
                    ? IconButton(
                        tooltip: categoriesVisible
                            ? 'Hide categories'
                            : 'Show categories',
                        onPressed: onToggleCategories,
                        icon: Icon(
                          categoriesVisible
                              ? Icons.menu_open_rounded
                              : Icons.menu_rounded,
                        ),
                      )
                    : null,
                title: const Row(
                  children: [
                    RestaurantLogo(size: 40),
                    SizedBox(width: 12),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'THAL ARANA POS',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1,
                            ),
                          ),
                          SoftwareAttribution(fontSize: 9),
                        ],
                      ),
                    ),
                  ],
                ),
                actions: [
                  if (lowStockCount > 0 && box.maxWidth >= 1200)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Tooltip(
                        message: '$lowStockCount item(s) are low in stock',
                        child: ActionChip(
                          onPressed: onLowStockAlerts,
                          avatar: const Icon(
                            Icons.warning_amber_rounded,
                            color: Colors.orangeAccent,
                            size: 18,
                          ),
                          label: Text('$lowStockCount low stock'),
                          backgroundColor: Colors.orange.withValues(alpha: .12),
                        ),
                      ),
                    ),
                  if (box.maxWidth >= 600 &&
                      box.maxWidth < 1200 &&
                      lowStockCount > 0)
                    IconButton(
                      tooltip: '$lowStockCount item(s) are low in stock',
                      onPressed: onLowStockAlerts,
                      icon: Badge(
                        label: Text('$lowStockCount'),
                        child: const Icon(Icons.warning_amber_rounded),
                      ),
                    ),
                  if (box.maxWidth < 600 && !correctionMode)
                    IconButton(
                      tooltip: 'New order',
                      onPressed: busy ? null : onClear,
                      icon: const Icon(Icons.add),
                    ),
                  if (box.maxWidth < 600)
                    PopupMenuButton<VoidCallback>(
                      tooltip: 'POS actions',
                      enabled: !busy,
                      onSelected: (action) => action(),
                      itemBuilder: (_) => [
                        if (correctionMode)
                          PopupMenuItem(
                            value: onCancelCorrection ?? onClear,
                            child: const Text('Back to POS'),
                          ),
                        if (onCashDrawer != null)
                          PopupMenuItem(
                            value: onCashDrawer,
                            child: const Text('Cash Drawer'),
                          ),
                        if (onAdmin != null)
                          PopupMenuItem(
                            value: onAdmin,
                            child: const Text('Admin'),
                          ),
                        if (onSignOut != null)
                          PopupMenuItem(
                            value: onSignOut,
                            child: const Text('Sign out'),
                          ),
                        if (onUnpaidBills != null)
                          PopupMenuItem(
                            value: onUnpaidBills,
                            child: Text('Unpaid bills ($unpaidBillCount)'),
                          ),
                        if (onInvoices != null)
                          PopupMenuItem(
                            value: onInvoices,
                            child: Text('Invoices ($invoiceCount)'),
                          ),
                        if (pendingSyncCount > 0)
                          PopupMenuItem(
                            value: onPendingBills!,
                            child: Text(
                              '$pendingSyncCount offline bill(s) to sync',
                            ),
                          ),
                        if (onPendingOrders != null)
                          PopupMenuItem(
                            value: onPendingOrders,
                            child: Text(
                              pendingFulfillmentCount > 0
                                  ? 'Pending orders ($pendingFulfillmentCount)'
                                  : 'Pending orders',
                            ),
                          ),
                        PopupMenuItem(
                          value: onLowStockAlerts,
                          enabled:
                              onLowStockAlerts != null && lowStockCount > 0,
                          child: Text('Low stock ($lowStockCount)'),
                        ),
                        PopupMenuItem(
                          value: onRefresh,
                          child: const Text('Refresh menu'),
                        ),
                        PopupMenuItem(
                          value: onPrinter,
                          child: const Text('Printer setup'),
                        ),
                      ],
                    )
                  else ...[
                    if (onUnpaidBills != null && box.maxWidth >= 1200)
                      TextButton.icon(
                        onPressed: busy ? null : onUnpaidBills,
                        icon: Badge(
                          isLabelVisible: unpaidBillCount > 0,
                          label: Text('$unpaidBillCount'),
                          child: const Icon(Icons.receipt_long_outlined),
                        ),
                        label: Text(
                          unpaidBillCount > 0
                              ? 'Unpaid bills ($unpaidBillCount)'
                              : 'Unpaid bills',
                        ),
                      ),
                    if (onUnpaidBills != null && box.maxWidth < 1200)
                      IconButton(
                        tooltip: 'Unpaid bills ($unpaidBillCount)',
                        onPressed: busy ? null : onUnpaidBills,
                        icon: Badge(
                          isLabelVisible: unpaidBillCount > 0,
                          label: Text('$unpaidBillCount'),
                          child: const Icon(Icons.receipt_long_outlined),
                        ),
                      ),
                    if (onInvoices != null && box.maxWidth >= 1200)
                      TextButton.icon(
                        onPressed: busy ? null : onInvoices,
                        icon: Badge(
                          isLabelVisible: invoiceCount > 0,
                          label: Text('$invoiceCount'),
                          child: const Icon(Icons.request_quote_outlined),
                        ),
                        label: const Text('Invoices'),
                      ),
                    if (onInvoices != null && box.maxWidth < 1200)
                      IconButton(
                        tooltip: 'Invoices ($invoiceCount)',
                        onPressed: busy ? null : onInvoices,
                        icon: Badge(
                          isLabelVisible: invoiceCount > 0,
                          label: Text('$invoiceCount'),
                          child: const Icon(Icons.request_quote_outlined),
                        ),
                      ),
                    if (offlineMode || pendingSyncCount > 0)
                      if (box.maxWidth > 950)
                        TextButton.icon(
                          onPressed: pendingSyncCount > 0
                              ? onPendingBills
                              : null,
                          icon: const Icon(
                            Icons.cloud_off_outlined,
                            color: Colors.orangeAccent,
                          ),
                          label: Text(
                            pendingSyncCount > 0
                                ? '$pendingSyncCount pending'
                                : 'Offline menu',
                            style: const TextStyle(color: Colors.orangeAccent),
                          ),
                        )
                      else
                        IconButton(
                          tooltip: pendingSyncCount > 0
                              ? '$pendingSyncCount offline bills waiting to sync'
                              : 'Using saved offline menu',
                          onPressed: pendingSyncCount > 0
                              ? onPendingBills
                              : null,
                          icon: const Icon(
                            Icons.cloud_off_outlined,
                            color: Colors.orangeAccent,
                          ),
                        ),
                    if (onPendingOrders != null && box.maxWidth >= 1200)
                      TextButton.icon(
                        onPressed: busy ? null : onPendingOrders,
                        icon: Badge(
                          isLabelVisible: pendingFulfillmentCount > 0,
                          label: Text('$pendingFulfillmentCount'),
                          child: const Icon(Icons.pending_actions),
                        ),
                        label: Text(
                          pendingFulfillmentCount > 0
                              ? 'Pending ($pendingFulfillmentCount)'
                              : 'Pending',
                        ),
                      ),
                    if (onPendingOrders != null && box.maxWidth < 1200)
                      IconButton(
                        tooltip: pendingFulfillmentCount > 0
                            ? '$pendingFulfillmentCount pending orders'
                            : 'Pending orders',
                        onPressed: busy ? null : onPendingOrders,
                        icon: Badge(
                          isLabelVisible: pendingFulfillmentCount > 0,
                          label: Text('$pendingFulfillmentCount'),
                          child: const Icon(Icons.pending_actions),
                        ),
                      ),
                    if (onCashDrawer != null && box.maxWidth >= 1200)
                      TextButton.icon(
                        onPressed: busy ? null : onCashDrawer,
                        icon: const Icon(Icons.point_of_sale_rounded),
                        label: const Text('Cash Drawer'),
                      ),
                    if (onCashDrawer != null && box.maxWidth < 1200)
                      IconButton(
                        tooltip: 'Cash Drawer',
                        onPressed: busy ? null : onCashDrawer,
                        icon: const Icon(Icons.point_of_sale_rounded),
                      ),
                    if (onAdmin != null && box.maxWidth >= 1200)
                      TextButton.icon(
                        onPressed: busy ? null : onAdmin,
                        icon: const Icon(Icons.admin_panel_settings_outlined),
                        label: const Text('Admin'),
                      ),
                    if (onAdmin != null && box.maxWidth < 1200)
                      IconButton(
                        tooltip: 'Admin',
                        onPressed: busy ? null : onAdmin,
                        icon: const Icon(Icons.admin_panel_settings_outlined),
                      ),
                    if (correctionMode && box.maxWidth > 950)
                      TextButton.icon(
                        onPressed: busy ? null : onCancelCorrection,
                        icon: const Icon(Icons.arrow_back),
                        label: const Text('Back to POS'),
                      )
                    else if (correctionMode)
                      IconButton(
                        tooltip: 'Back to POS',
                        onPressed: busy ? null : onCancelCorrection,
                        icon: const Icon(Icons.arrow_back),
                      )
                    else if (box.maxWidth >= 1350)
                      TextButton.icon(
                        onPressed: busy ? null : onClear,
                        icon: const Icon(Icons.add),
                        label: const Text('New order'),
                      )
                    else
                      IconButton(
                        tooltip: 'New order',
                        onPressed: busy ? null : onClear,
                        icon: const Icon(Icons.add),
                      ),
                    if (box.maxWidth >= 600)
                      IconButton(
                        tooltip: 'Refresh menu',
                        onPressed: busy ? null : onRefresh,
                        icon: const Icon(Icons.refresh),
                      ),
                    if (box.maxWidth >= 600)
                      IconButton(
                        tooltip: 'Printer setup',
                        onPressed: busy ? null : onPrinter,
                        icon: const Icon(Icons.print_outlined),
                      ),
                  ],
                  PopupMenuButton<ThemeMode>(
                    tooltip: 'Appearance',
                    icon: const Icon(Icons.brightness_6_outlined),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: PosPalette.of(context).border),
                    ),
                    color: Theme.of(context).cardColor,
                    elevation: 6,
                    popUpAnimationStyle: const AnimationStyle(
                      duration: Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                    ),
                    onSelected: AppThemeMode.set,
                    itemBuilder: (ctx) {
                      final p = PosPalette.of(ctx);
                      return [
                        for (final mode in ThemeMode.values)
                          PopupMenuItem(
                            value: mode,
                            padding: EdgeInsets.zero,
                            child: Container(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: mode == AppThemeMode.selected.value
                                    ? p.accent.withValues(alpha: .12)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    switch (mode) {
                                      ThemeMode.system =>
                                        Icons.brightness_auto_outlined,
                                      ThemeMode.light =>
                                        Icons.light_mode_outlined,
                                      ThemeMode.dark =>
                                        Icons.dark_mode_outlined,
                                    },
                                    size: 18,
                                    color: mode == AppThemeMode.selected.value
                                        ? p.accent
                                        : p.muted,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      switch (mode) {
                                        ThemeMode.system => 'System',
                                        ThemeMode.light => 'Light',
                                        ThemeMode.dark => 'Dark',
                                      },
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight:
                                            mode == AppThemeMode.selected.value
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color:
                                            mode == AppThemeMode.selected.value
                                            ? p.accent
                                            : null,
                                      ),
                                    ),
                                  ),
                                  if (mode == AppThemeMode.selected.value)
                                    Icon(
                                      Icons.check_rounded,
                                      size: 18,
                                      color: p.accent,
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ];
                    },
                  ),
                  if (onSignOut != null && box.maxWidth >= 600)
                    IconButton(
                      tooltip: 'Sign out',
                      onPressed: busy ? null : onSignOut,
                      icon: const Icon(Icons.logout_rounded),
                    ),
                ],
                bottom: compact
                    ? TabBar(
                        tabs: [
                          const Tab(text: 'Menu'),
                          Tab(text: 'Bill (${cart.lines.length})'),
                        ],
                      )
                    : null,
              ),
              drawer: !sidebar
                  ? Drawer(
                      child: SafeArea(
                        child: _categories(context, closeDrawer: true),
                      ),
                    )
                  : null,
              body: compact
                  ? TabBarView(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: _menu(context),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: _bill(),
                        ),
                      ],
                    )
                  : Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (sidebar)
                            AnimatedSize(
                              duration: Duration(
                                milliseconds: reduceMotion ? 1 : 220,
                              ),
                              curve: Curves.easeOutCubic,
                              alignment: Alignment.centerLeft,
                              child: categoriesVisible
                                  ? Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          width: 220,
                                          child: _surface(
                                            context,
                                            _categories(context),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                      ],
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          Expanded(child: _menu(context)),
                          const SizedBox(width: 12),
                          SizedBox(
                            // Keep the bill panel compact on landscape tablets
                            // so the menu grid has room for more products.
                            width: box.maxWidth < 1200 ? 330 : 380,
                            child: _bill(dense: true),
                          ),
                        ],
                      ),
                    ),
            ),
          );
        },
      ),
    ),
  );

  Widget _surface(BuildContext context, Widget child, {bool active = false}) =>
      AnimatedContainer(
        duration: Duration(
          milliseconds: MediaQuery.maybeOf(context)?.disableAnimations == true
              ? 1
              : 180,
        ),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: PosPalette.of(context).panel,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active
                ? PosPalette.of(context).accent.withValues(alpha: .6)
                : PosPalette.of(context).border,
          ),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: PosPalette.of(context).accent.withValues(alpha: .10),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: child,
      );

  Widget _categories(BuildContext context, {bool closeDrawer = false}) {
    // The drawer needs an inset so category tiles do not touch its edges.
    final horizontalInset = closeDrawer ? 12.0 : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.all(18),
          child: Text(
            'CATEGORIES',
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 1.5,
              color: PosPalette.of(context).muted,
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalInset),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            selected: categoryId == null,
            selectedTileColor: PosPalette.of(
              context,
            ).accent.withValues(alpha: .15),
            leading: const Icon(Icons.apps_rounded, size: 21),
            title: const Text(
              'All items',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            trailing: Text(
              '${items.length}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: PosPalette.of(context).muted,
              ),
            ),
            onTap: () {
              onCategory(null);
              if (closeDrawer) Navigator.pop(context);
            },
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              horizontalInset,
              6,
              horizontalInset,
              12,
            ),
            children: categories.map((category) {
              final children = items
                  .where((i) => i.categoryId == category.id)
                  .toList();
              return ExpansionTile(
                key: ValueKey('${category.id}-${categoryId == category.id}'),
                initiallyExpanded: categoryId == category.id,
                leading: CategorySymbol(iconKey: category.iconKey, size: 21),
                title: Text(
                  category.name,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                onExpansionChanged: (expanded) {
                  if (expanded) onCategory(category.id);
                },
                children: [
                  ListTile(
                    dense: true,
                    title: Text(
                      'View category',
                      style: TextStyle(
                        color: PosPalette.of(context).accent,
                        fontSize: 12,
                      ),
                    ),
                    onTap: () {
                      onCategory(category.id);
                      if (closeDrawer) Navigator.pop(context);
                    },
                  ),
                  ...children.map(
                    (item) => ListTile(
                      dense: true,
                      title: Text(
                        item.name,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(Icons.add, size: 16),
                      enabled: !busy && !item.isSoldOut,
                      onTap: () => onAdd(item),
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _menu(BuildContext context) {
    final filtered = items
        .where(
          (i) =>
              (categoryId == null || i.categoryId == categoryId) &&
              i.name.toLowerCase().contains(search.toLowerCase()),
        )
        .toList();
    return HeightSafePanel(
      minHeight: 260,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClearableSearchField(
            initialValue: search,
            onChanged: onSearch,
            decoration: const InputDecoration(
              hintText: 'Search food, drinks and more…',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    categoryId == null
                        ? 'All items'
                        : categories
                                  .where((c) => c.id == categoryId)
                                  .firstOrNull
                                  ?.name ??
                              'Menu',
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  '${filtered.length} items',
                  style: TextStyle(
                    color: PosPalette.of(context).muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(error!, textAlign: TextAlign.center),
                        TextButton(
                          onPressed: onRefresh,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  )
                : filtered.isEmpty
                ? const Center(
                    child: Text(
                      'No items found. Add items in Admin → Inventory & Menu.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : GridView.builder(
                    key: const PageStorageKey('pos-menu'),
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 230,
                      mainAxisExtent:
                          210 +
                          (MediaQuery.textScalerOf(context).scale(70) - 70),
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final item = filtered[index];
                      final count = cart.lines.values
                          .where((line) => line.item.id == item.id)
                          .fold<int>(0, (sum, line) => sum + line.quantity);
                      return _surface(
                        context,
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: busy || item.isSoldOut
                                ? null
                                : () => onAdd(item),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Container(
                                      width: double.infinity,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(10),
                                        gradient: LinearGradient(
                                          colors: item.isSoldOut
                                              ? [
                                                  PosPalette.of(
                                                    context,
                                                  ).tileTop,
                                                  PosPalette.of(
                                                    context,
                                                  ).tileBottom,
                                                ]
                                              : [
                                                  PosPalette.of(
                                                    context,
                                                  ).tileSelectedTop,
                                                  PosPalette.of(
                                                    context,
                                                  ).tileSelectedBottom,
                                                ],
                                        ),
                                      ),
                                      child: Stack(
                                        children: [
                                          Center(
                                            child: CategorySymbol(
                                              iconKey: _itemIconKey(item),
                                              size: 56,
                                              color: item.isSoldOut
                                                  ? Colors.grey
                                                  : PosPalette.of(
                                                      context,
                                                    ).accent,
                                            ),
                                          ),
                                          if (count > 0)
                                            Positioned(
                                              right: 6,
                                              top: 6,
                                              child: CircleAvatar(
                                                radius: 13,
                                                backgroundColor: PosPalette.of(
                                                  context,
                                                ).accent,
                                                child: Text(
                                                  '$count',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: PosPalette.of(
                                                      context,
                                                    ).onAccent,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    item.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Rs. ${item.price.toStringAsFixed(2)}',
                                    style: TextStyle(
                                      color: PosPalette.of(context).accent,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (cart.orderType == OrderType.party &&
                                      item.partySurcharge > 0)
                                    Text(
                                      'Party surcharge + Rs. ${item.partySurcharge.toStringAsFixed(2)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: Colors.deepOrange,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  Text(
                                    item.stockPriceBatches.length > 1
                                        ? '${item.stockPriceBatches.first.remainingQuantity} left at this price · Next Rs. ${item.stockPriceBatches[1].sellingPrice.toStringAsFixed(2)}'
                                        : item.modifiers.isNotEmpty
                                        ? '${item.isSoldOut
                                              ? 'Sold out'
                                              : item.stockQuantity == null
                                              ? _category(item)
                                              : '${item.stockQuantity} left'} · ${item.modifiers.length} extras'
                                        : item.isSoldOut
                                        ? 'Sold out'
                                        : item.stockQuantity == null
                                        ? _category(item)
                                        : '${item.stockQuantity} left${item.isLowStock ? ' · Low stock' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: item.isSoldOut
                                          ? Colors.redAccent
                                          : item.isLowStock
                                          ? Colors.orangeAccent
                                          : PosPalette.of(context).muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        active: count > 0,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _bill({bool dense = false}) => Builder(
    builder: (context) => HeightSafePanel(
      minHeight:
          (dense ? 430 : 480) +
          (MediaQuery.textScalerOf(context).scale(160) - 160),
      child: _surface(
        context,
        Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                14,
                dense ? 10 : 14,
                6,
                dense ? 3 : 6,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.receipt_long,
                    color: PosPalette.of(context).accent,
                  ),
                  SizedBox(width: dense ? 8 : 10),
                  Expanded(
                    child: Text(
                      correctionMode ? 'Correct bill' : 'Current bill',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Clear bill',
                    onPressed: busy || cart.lines.isEmpty ? null : onClear,
                    icon: const Icon(Icons.delete_sweep_outlined),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: dense ? 12 : 14),
              child: Row(
                children: [
                  Expanded(
                    child: PosSelectField<OrderType>(
                      value: cart.orderType,
                      label: 'Order type',
                      options: const [
                        PosSelectOption(
                          OrderType.takeaway,
                          'Takeaway',
                          Icons.takeout_dining_outlined,
                        ),
                        PosSelectOption(
                          OrderType.dining,
                          'Dining',
                          Icons.restaurant_outlined,
                        ),
                        PosSelectOption(
                          OrderType.party,
                          'Party',
                          Icons.celebration_outlined,
                        ),
                      ],
                      onChanged: busy
                          ? null
                          : (v) {
                              onOrderType(v);
                            },
                    ),
                  ),
                  SizedBox(width: dense ? 8 : 10),
                  Expanded(
                    child: PosSelectField<String>(
                      value: payment,
                      label: 'Payment',
                      options: const [
                        PosSelectOption(
                          'cash',
                          'Cash',
                          Icons.payments_outlined,
                        ),
                        PosSelectOption(
                          'card',
                          'Card',
                          Icons.credit_card_rounded,
                        ),
                        PosSelectOption(
                          'transfer',
                          'Transfer',
                          Icons.account_balance_outlined,
                        ),
                        PosSelectOption(
                          'split',
                          'Split payment',
                          Icons.call_split_rounded,
                        ),
                      ],
                      onChanged: busy
                          ? null
                          : (v) {
                              onPayment(v);
                            },
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: dense ? 7 : 12),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: dense ? 14 : 16,
                vertical: dense ? 4 : 8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'ITEM / PRICE',
                      style: TextStyle(fontSize: 10, color: Colors.grey),
                    ),
                  ),
                  Text(
                    'QTY       AMOUNT',
                    style: TextStyle(fontSize: 10, color: Colors.grey),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: cart.lines.isEmpty
                  ? const Center(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.shopping_basket_outlined,
                              size: 44,
                              color: Colors.grey,
                            ),
                            SizedBox(height: 12),
                            Text('Your bill is empty'),
                            SizedBox(height: 5),
                            Text(
                              'Tap an item to add it',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView(
                      key: const PageStorageKey('pos-cart'),
                      children: cart.lines.values
                          .map(
                            (line) => Container(
                              padding: EdgeInsets.fromLTRB(
                                dense ? 12 : 14,
                                dense ? 7 : 10,
                                6,
                                dense ? 7 : 10,
                              ),
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    color: PosPalette.of(context).border,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    line.item.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                  if (line.modifiers.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 5),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: line.modifiers.map((
                                          selected,
                                        ) {
                                          final lineId = CartCubit.lineKey(
                                            line.item.id,
                                            line.modifiers,
                                            stockBatchId: line.stockBatchId,
                                          );
                                          return Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 3,
                                            ),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    '+ ${selected.modifier.name} · Rs. ${selected.modifier.price.toStringAsFixed(2)} each',
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: PosPalette.of(
                                                        context,
                                                      ).accent,
                                                    ),
                                                  ),
                                                ),
                                                _modifierQuantityButton(
                                                  tooltip:
                                                      'Remove one ${selected.modifier.name}',
                                                  icon: Icons.remove,
                                                  enabled:
                                                      !busy &&
                                                      (onModifierQuantityChange !=
                                                          null),
                                                  onPressed: () =>
                                                      onModifierQuantityChange
                                                          ?.call(
                                                            lineId,
                                                            selected
                                                                .modifier
                                                                .id,
                                                            -1,
                                                          ),
                                                ),
                                                SizedBox(
                                                  width: 22,
                                                  child: Text(
                                                    '${selected.quantity}',
                                                    textAlign: TextAlign.center,
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                                _modifierQuantityButton(
                                                  tooltip:
                                                      'Add one ${selected.modifier.name}',
                                                  icon: Icons.add,
                                                  enabled:
                                                      !busy &&
                                                      selected.quantity < 100 &&
                                                      (onModifierQuantityChange !=
                                                          null),
                                                  onPressed: () =>
                                                      onModifierQuantityChange
                                                          ?.call(
                                                            lineId,
                                                            selected
                                                                .modifier
                                                                .id,
                                                            1,
                                                          ),
                                                ),
                                              ],
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                    ),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Rs. ${(line.unitCentsFor(cart.orderType) / 100).toStringAsFixed(2)} each',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Decrease quantity',
                                        onPressed: busy
                                            ? null
                                            : () => onDecrease(
                                                CartCubit.lineKey(
                                                  line.item.id,
                                                  line.modifiers,
                                                  stockBatchId:
                                                      line.stockBatchId,
                                                ),
                                              ),
                                        icon: const Icon(
                                          Icons.remove_circle_outline,
                                          size: 20,
                                        ),
                                      ),
                                      Text(
                                        '${line.quantity}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Increase quantity',
                                        onPressed: busy
                                            ? null
                                            : () => _increaseLine(line),
                                        icon: const Icon(
                                          Icons.add_circle_outline,
                                          size: 20,
                                        ),
                                      ),
                                      SizedBox(
                                        width: 70,
                                        child: Text(
                                          (line.subtotalCentsFor(
                                                    cart.orderType,
                                                  ) /
                                                  100)
                                              .toStringAsFixed(2),
                                          textAlign: TextAlign.right,
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Remove item',
                                        onPressed: busy
                                            ? null
                                            : () => onRemove(
                                                CartCubit.lineKey(
                                                  line.item.id,
                                                  line.modifiers,
                                                  stockBatchId:
                                                      line.stockBatchId,
                                                ),
                                              ),
                                        icon: const Icon(
                                          Icons.close,
                                          size: 18,
                                          color: Colors.redAccent,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
            ),
            Container(
              padding: EdgeInsets.all(dense ? 12 : 16),
              decoration: BoxDecoration(
                color: PosPalette.of(context).bar,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(14),
                ),
              ),
              child: Column(
                children: [
                  _amount(context, 'Subtotal', _money(cart.totalCents)),
                  SizedBox(height: dense ? 4 : 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Discount: ${_money(cart.discountCents)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: busy || cart.lines.isEmpty
                            ? null
                            : onDiscount,
                        icon: const Icon(Icons.percent, size: 16),
                        label: Text(
                          cart.discountCents > 0 ? 'Edit' : 'Add discount',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                  const Divider(),
                  _amount(
                    context,
                    'Grand total',
                    _money(cart.payableCents),
                    large: true,
                  ),
                  SizedBox(height: dense ? 10 : 16),
                  if (saveError != null) ...[
                    Text(
                      saveError!,
                      style: const TextStyle(
                        color: Colors.orangeAccent,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (issuedNumber != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: PosPalette.of(
                          context,
                        ).accent.withValues(alpha: .10),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            issuedNumber! < 0
                                ? 'Offline bill LOCAL-${issuedNumber!.abs()} · awaiting sync'
                                : editingIssued
                                ? 'Correcting bill #$issuedNumber'
                                : 'Bill #$issuedNumber issued',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: PosPalette.of(context).accent,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (correctionMode)
                            const Text(
                              'Use the menu to replace items. Current menu prices apply.',
                              style: TextStyle(fontSize: 11),
                            ),
                          if (!editingIssued && issuedNumber! > 0)
                            TextButton.icon(
                              onPressed: busy ? null : onCorrectIssued,
                              icon: const Icon(
                                Icons.admin_panel_settings_outlined,
                                size: 18,
                              ),
                              label: const Text('Admin PIN · Correct bill'),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (issuedNumber != null && !editingIssued) ...[
                    Row(
                      children: [
                        Expanded(
                          child: _billAction(
                            context,
                            label: 'Print bill',
                            icon: Icons.receipt_long_outlined,
                            onPressed: busy ? null : onPrintIssuedBill,
                            filled: true,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _billAction(
                            context,
                            label: 'Print KOT',
                            icon: Icons.soup_kitchen_outlined,
                            onPressed: busy ? null : onPrintIssuedKot,
                          ),
                        ),
                      ],
                    ),
                  ] else if (editingIssued)
                    onCheckoutAndPrint == null
                        ? _billAction(
                            context,
                            label: busy
                                ? 'Saving corrected bill…'
                                : 'Save corrected bill',
                            icon: Icons.save_outlined,
                            onPressed:
                                busy || checkoutLocked || cart.lines.isEmpty
                                ? null
                                : onCheckout,
                            filled: true,
                          )
                        : Row(
                            children: [
                              Expanded(
                                child: _billAction(
                                  context,
                                  label: busy ? 'Saving…' : 'Save correction',
                                  icon: Icons.save_outlined,
                                  onPressed:
                                      busy ||
                                          checkoutLocked ||
                                          cart.lines.isEmpty
                                      ? null
                                      : onCheckout,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _billAction(
                                  context,
                                  label: busy ? 'Saving…' : 'Save & print',
                                  icon: Icons.print_outlined,
                                  onPressed:
                                      busy ||
                                          checkoutLocked ||
                                          cart.lines.isEmpty
                                      ? null
                                      : onCheckoutAndPrint,
                                  filled: true,
                                ),
                              ),
                            ],
                          )
                  else if (cart.orderType != OrderType.takeaway) ...[
                    Row(
                      children: [
                        Expanded(
                          child: _billAction(
                            context,
                            label: editingUnpaid
                                ? 'Save changes'
                                : 'Place order (pay later)',
                            icon: Icons.check_circle_outline,
                            onPressed:
                                busy || checkoutLocked || cart.lines.isEmpty
                                ? null
                                : onSaveUnpaidOrder,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _billAction(
                            context,
                            label: editingUnpaid
                                ? 'Save & print updated bill'
                                : 'Save & print unpaid bill',
                            icon: Icons.receipt_long_outlined,
                            onPressed:
                                busy || checkoutLocked || cart.lines.isEmpty
                                ? null
                                : onPrintUnpaidBill,
                            filled: true,
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    Row(
                      children: [
                        Expanded(
                          child: _billAction(
                            context,
                            label: editingUnpaid
                                ? 'Save changes'
                                : 'Place order (pay later)',
                            icon: Icons.check_circle_outline,
                            onPressed:
                                busy || checkoutLocked || cart.lines.isEmpty
                                ? null
                                : onSaveUnpaidOrder,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _billAction(
                            context,
                            label: editingUnpaid
                                ? 'Save & print updated bill'
                                : busy
                                ? 'Saving order…'
                                : 'Pay & print bill',
                            icon: Icons.print_outlined,
                            onPressed:
                                busy || checkoutLocked || cart.lines.isEmpty
                                ? null
                                : editingUnpaid
                                ? onPrintUnpaidBill
                                : onCheckoutAndPrint,
                            filled: true,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (issuedNumber == null &&
                      !editingUnpaid &&
                      onIssueInvoiceOrder != null) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: busy || checkoutLocked || cart.lines.isEmpty
                          ? null
                          : onIssueInvoiceOrder,
                      icon: const Icon(Icons.request_quote_outlined),
                      label: const Text('Issue as customer invoice'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _billAction(
    BuildContext context, {
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
    bool filled = false,
  }) {
    final dense = MediaQuery.sizeOf(context).width >= 950;
    return SizedBox(
      width: double.infinity,
      height: dense ? 44 : 52,
      child: filled
          ? FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: PosPalette.of(context).accent,
                foregroundColor: PosPalette.of(context).onAccent,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: onPressed,
              child: _billActionContent(icon, label),
            )
          : OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: PosPalette.of(context).accent,
                side: BorderSide(color: PosPalette.of(context).accent),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: onPressed,
              child: _billActionContent(icon, label),
            ),
    );
  }

  Widget _billActionContent(IconData icon, String label) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Icon(icon, size: 16),
      const SizedBox(width: 4),
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    ],
  );

  Widget _amount(
    BuildContext context,
    String label,
    String amount, {
    bool large = false,
  }) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(
            fontSize: large ? 17 : 12,
            fontWeight: large ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
      ),
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: AnimatedSwitcher(
            duration: Duration(
              milliseconds:
                  MediaQuery.maybeOf(context)?.disableAnimations == true
                  ? 1
                  : 180,
            ),
            switchInCurve: Curves.easeOutCubic,
            child: Text(
              amount,
              key: ValueKey(amount),
              style: TextStyle(
                color: large ? PosPalette.of(context).accent : null,
                fontSize: large ? 23 : 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
