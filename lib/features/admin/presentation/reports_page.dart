import 'package:flutter/material.dart';

import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../suppliers/presentation/grn_report_dialog.dart';
import 'reports/cash_drawer_report_page.dart';
import 'reports/finance_report_page.dart';
import 'reports/inventory_report_page.dart';
import 'reports/product_profitability_report_page.dart';
import 'reports/sales_report_page.dart';
import 'reports/supplier_report_page.dart';
import 'reports/report_settings_panel.dart';
import 'reports/wastage_report_page.dart';

/// Reports landing page. Each report gets its own sub-page from here.
class ReportsPage extends StatefulWidget {
  const ReportsPage({
    super.key,
    this.navigation,
    this.selectedSection,
    this.onSelectSection,
    this.onGrnSelectorVisibilityChanged,
    this.inventoryLowStockOnly = false,
  });
  final Widget? navigation;
  final String? selectedSection;
  final ValueChanged<String?>? onSelectSection;
  final ValueChanged<bool>? onGrnSelectorVisibilityChanged;
  final bool inventoryLowStockOnly;

  @override
  State<ReportsPage> createState() => ReportsPageState();
}

class ReportsPageState extends State<ReportsPage> {
  late final AppAutoRefresh _autoRefresh;
  final _grnKey = GlobalKey<GrnStockReportPageState>();
  final _salesKey = GlobalKey<SalesReportPageState>();
  final _financeKey = GlobalKey<FinanceReportPageState>();
  final _inventoryKey = GlobalKey<InventoryReportPageState>();
  final _supplierKey = GlobalKey<SupplierReportPageState>();
  final _cashDrawerKey = GlobalKey<CashDrawerReportPageState>();
  final _wastageKey = GlobalKey<WastageReportPageState>();
  final _cashierComparisonKey = GlobalKey<CashDrawerReportPageState>();
  final _productProfitabilityKey =
      GlobalKey<ProductProfitabilityReportPageState>();
  String? _internalSection;
  final Set<String> _openedSections = <String>{};

  void closeGrnSelector() => _grnKey.currentState?.closeSelector();

  // Older navigation may still request the former settings sub-page.
  // Settings now live at the top of the Reports landing page.
  String? get section {
    final selected = widget.selectedSection ?? _internalSection;
    return selected == 'settings' ? null : selected;
  }

  void setSection(String? sec) {
    final target = sec == 'settings' ? null : sec;
    if (target != null) _openedSections.add(target);
    if (widget.onSelectSection != null) {
      widget.onSelectSection!(target);
    } else {
      setState(() => _internalSection = target);
    }
  }

  @override
  void initState() {
    super.initState();
    _autoRefresh = AppAutoRefresh(
      areas: {
        AppDataArea.orders,
        AppDataArea.menu,
        AppDataArea.accounts,
        AppDataArea.suppliers,
        AppDataArea.shifts,
      },
      refresh: refresh,
      canRefresh: () => mounted && section != null,
      canPoll: () => false,
    );
    final initial = widget.selectedSection;
    if (initial != null && initial != 'settings') _openedSections.add(initial);
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ReportsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = widget.selectedSection;
    if (selected != null && selected != 'settings') {
      _openedSections.add(selected);
    }
  }

  void refresh() {
    switch (section) {
      case 'grn':
        _grnKey.currentState?.refresh();
      case 'sales':
        _salesKey.currentState?.refresh();
      case 'finance':
        _financeKey.currentState?.refresh();
      case 'inventory':
        _inventoryKey.currentState?.refresh();
      case 'suppliers':
        _supplierKey.currentState?.refresh();
      case 'cash_drawer':
        _cashDrawerKey.currentState?.refresh();
      case 'wastage':
        _wastageKey.currentState?.refresh();
      case 'cashier_comparison':
        _cashierComparisonKey.currentState?.refresh();
      case 'product_profitability':
        _productProfitabilityKey.currentState?.refresh();
    }
  }

  Widget _reportShell(Widget page) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          TextButton.icon(
            onPressed: () => setSection(null),
            icon: const Icon(Icons.arrow_back),
            label: const Text('Reports'),
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.centerLeft,
            ),
          ),
          const Spacer(),
          if (section == 'grn')
            IconButton(
              tooltip: _grnKey.currentState?.selectorVisible == true
                  ? 'Hide GRN list'
                  : 'Show GRN list',
              onPressed: () {
                _grnKey.currentState?.toggleSelector();
                setState(() {});
              },
              icon: Icon(
                _grnKey.currentState?.selectorVisible == true
                    ? Icons.view_sidebar_rounded
                    : Icons.view_sidebar_outlined,
              ),
              color: const Color(0xFF087C50),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Expanded(child: page),
    ],
  );

  int get _pageIndex => switch (section) {
    'sales' => 1,
    'finance' => 2,
    'inventory' => 3,
    'suppliers' => 4,
    'cash_drawer' => 5,
    'wastage' => 6,
    'grn' => 7,
    'cashier_comparison' => 8,
    'product_profitability' => 9,
    _ => 0,
  };

  Widget _keptPage(String id, Widget page) => _openedSections.contains(id)
      ? _reportShell(page)
      : const SizedBox.shrink();

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context),
      child: Padding(
        padding: EdgeInsets.only(
          left: section == 'grn'
              ? 0
              : (MediaQuery.sizeOf(context).width < 900 ? 16 : 24),
          right: section == 'grn'
              ? 0
              : (MediaQuery.sizeOf(context).width < 900 ? 16 : 24),
          top: MediaQuery.sizeOf(context).width < 900 ? 16 : 24,
          bottom: section == 'grn'
              ? 0
              : (MediaQuery.sizeOf(context).width < 900 ? 16 : 24),
        ),
        child: IndexedStack(
          index: _pageIndex,
          children: [
            _landing(context),
            _keptPage('sales', SalesReportPage(key: _salesKey)),
            _keptPage('finance', FinanceReportPage(key: _financeKey)),
            _keptPage(
              'inventory',
              InventoryReportPage(
                key: _inventoryKey,
                initialLowStockOnly: widget.inventoryLowStockOnly,
              ),
            ),
            _keptPage('suppliers', SupplierReportPage(key: _supplierKey)),
            _keptPage('cash_drawer', CashDrawerReportPage(key: _cashDrawerKey)),
            _keptPage('wastage', WastageReportPage(key: _wastageKey)),
            _keptPage(
              'grn',
              GrnStockReportPage(
                key: _grnKey,
                subPage: true,
                onSelectorVisibilityChanged:
                    widget.onGrnSelectorVisibilityChanged,
              ),
            ),
            _keptPage(
              'cashier_comparison',
              CashDrawerReportPage(
                key: _cashierComparisonKey,
                cashierComparison: true,
              ),
            ),
            _keptPage(
              'product_profitability',
              ProductProfitabilityReportPage(key: _productProfitabilityKey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _landing(BuildContext context) {
    const cards = [
      (
        'sales',
        'Sales & Revenue Report',
        'Net sales, order counts, payment & service mix charts, and top-selling items table.',
        Icons.trending_up_rounded,
      ),
      (
        'finance',
        'Income & Expenses (P&L)',
        'Profit & loss summary, expense category charts, and detailed ledger entries table.',
        Icons.account_balance_wallet_outlined,
      ),
      (
        'inventory',
        'Inventory & Stock Valuation',
        'Stock levels, low-stock alerts, cost & retail valuation charts and full item table.',
        Icons.inventory_2_outlined,
      ),
      (
        'suppliers',
        'Supplier Dues & Purchases',
        '3-day payment schedule, overdue/due-today breakdown, and unpaid invoices table.',
        Icons.storefront_outlined,
      ),
      (
        'cash_drawer',
        'Cashier Shifts & Drawer',
        'Shift-by-shift opening float, expected vs actual cash, and variance reconciliation.',
        Icons.point_of_sale_outlined,
      ),
      (
        'cashier_comparison',
        'Cashier Sales Comparison',
        'Compare completed orders, gross sales, discounts, net sales and payment methods by cashier.',
        Icons.groups_2_outlined,
      ),
      (
        'product_profitability',
        'Product & Category Profitability',
        'Compare units, net sales, saved sale-time cost, and gross profit by item or category.',
        Icons.query_stats_rounded,
      ),
      (
        'grn',
        'GRN Stock Report',
        'Goods received notes, supplier batches, expiry dates and stock-in records.',
        Icons.receipt_long_outlined,
      ),
      (
        'wastage',
        'Stock Wastage Report',
        'Damaged, expired, lost and other stock removals, with cost estimates and PDF export.',
        Icons.delete_sweep_outlined,
      ),
    ];

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.navigation != null) ...[
            widget.navigation!,
            const SizedBox(height: 18),
          ],
          const Text(
            'Reports',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 5),
          const Text(
            'Choose a report to review charts, tables, print or export as a PDF.',
            style: TextStyle(color: Color(0xFF99A69B)),
          ),
          const SizedBox(height: 24),
          const ReportSettingsPanel(),
          const SizedBox(height: 28),
          const Text(
            'Available reports',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 1100
                  ? 3
                  : constraints.maxWidth >= 720
                  ? 2
                  : 1;
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: cards.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: 210,
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 16,
                ),
                itemBuilder: (context, index) {
                  final card = cards[index];
                  return Container(
                    decoration: BoxDecoration(
                      color: PosPalette.of(context).panel,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: PosPalette.of(context).border),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => setSection(card.$1),
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppTheme.posGreen.withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                card.$4,
                                color: AppTheme.posGreen,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    card.$2,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Expanded(
                                    child: Text(
                                      card.$3,
                                      maxLines: 4,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFF99A69B),
                                        height: 1.4,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                  const Text(
                                    'Open report  ?',
                                    style: TextStyle(
                                      color: AppTheme.posGreen,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}
