import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../accounts/presentation/accounts_page.dart';
import '../../inventory/presentation/inventory_page.dart';
import '../../orders/presentation/order_history_page.dart';

/// Entered through the POS PIN gate. Each section returns here on Back;
/// leaving this page ends the admin visit and requires a PIN on re-entry.
class AdminHomePage extends StatefulWidget {
  const AdminHomePage({
    super.key,
    this.accountsBuilder,
    this.historyBuilder,
    this.inventoryBuilder,
  });

  final WidgetBuilder? accountsBuilder, historyBuilder, inventoryBuilder;

  @override
  State<AdminHomePage> createState() => _AdminHomePageState();
}

class _AdminHomePageState extends State<AdminHomePage> {
  bool _opening = false;

  Future<void> _open(WidgetBuilder builder) async {
    if (_opening) return;
    _opening = true;
    try {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: builder));
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.pos,
    child: Builder(
      builder: (context) => Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back to POS',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back),
          ),
          title: const Text(
            'ADMIN HOME',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          actions: const [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Icon(
                Icons.admin_panel_settings_outlined,
                color: AppTheme.posGreen,
              ),
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, box) {
            final padding = box.maxWidth >= 900 ? 32.0 : 20.0;
            final width = box.maxWidth - padding * 2;
            final columns = width >= 1000
                ? 3
                : width >= 650
                ? 2
                : 1;
            final cardWidth = (width - (columns - 1) * 16) / columns;
            return SingleChildScrollView(
              padding: EdgeInsets.all(padding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF3E4),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.space_dashboard_outlined,
                          color: Color(0xFFE87736),
                          size: 30,
                        ),
                        SizedBox(height: 16),
                        Text(
                          'Manage your restaurant',
                          style: TextStyle(
                            color: Color(0xFF26362E),
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Choose a section to get started.',
                          style: TextStyle(color: Color(0xFF637268)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  const Text(
                    'YOUR WORKSPACE',
                    style: TextStyle(
                      color: Color(0xFF99A69B),
                      fontSize: 12,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      _section(
                        cardWidth,
                        'Sales & Accounts',
                        'View business performance and manage other income and expenses.',
                        Icons.bar_chart_rounded,
                        AppTheme.posGreen,
                        widget.accountsBuilder ?? (_) => const AccountsPage(),
                      ),
                      _section(
                        cardWidth,
                        'Order History',
                        'Find past bills, view order details and reprint receipts.',
                        Icons.history_rounded,
                        const Color(0xFFEAA263),
                        widget.historyBuilder ??
                            (_) => const OrderHistoryPage(),
                      ),
                      _section(
                        cardWidth,
                        'Inventory & Menu',
                        'Manage categories, menu items, category icons and stock.',
                        Icons.inventory_2_outlined,
                        Colors.lightBlueAccent,
                        widget.inventoryBuilder ?? (_) => const InventoryPage(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Cash Drawer remains available directly from the POS for cashiers.',
                    style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );

  Widget _section(
    double width,
    String title,
    String description,
    IconData icon,
    Color color,
    WidgetBuilder builder,
  ) => SizedBox(
    width: width,
    child: Material(
      color: AppTheme.posPanel,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.white.withValues(alpha: .08)),
      ),
      child: InkWell(
        onTap: () => _open(builder),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 28),
              ),
              const SizedBox(height: 22),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                description,
                style: const TextStyle(
                  color: Color(0xFF99A69B),
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Text(
                    'Open section',
                    style: TextStyle(color: color, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  Icon(Icons.arrow_forward_rounded, color: color, size: 20),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
