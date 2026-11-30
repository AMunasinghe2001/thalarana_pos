import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../suppliers/presentation/grn_report_dialog.dart';

/// Reports landing page. Each report gets its own sub-page from here.
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, this.navigation});
  final Widget? navigation;

  @override
  State<ReportsPage> createState() => ReportsPageState();
}

class ReportsPageState extends State<ReportsPage> {
  final _grnKey = GlobalKey<GrnStockReportPageState>();
  _ReportSection? _section;

  void refresh() {
    if (_section == _ReportSection.grn) _grnKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.pos,
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: _section == _ReportSection.grn
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextButton.icon(
                  onPressed: () => setState(() => _section = null),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Reports'),
                  style: TextButton.styleFrom(alignment: Alignment.centerLeft),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: GrnStockReportPage(key: _grnKey, subPage: true),
                ),
              ],
            )
          : _landing(context),
    ),
  );

  Widget _landing(BuildContext context) => Column(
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
        'Choose a report to review, print or export as a PDF.',
        style: TextStyle(color: Color(0xFF99A69B)),
      ),
      const SizedBox(height: 24),
      Expanded(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 390,
            child: Card(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => _section = _ReportSection.grn),
                child: const Padding(
                  padding: EdgeInsets.all(22),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.inventory_2_outlined,
                        color: AppTheme.posGreen,
                        size: 30,
                      ),
                      SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'GRN Stock Report',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(height: 6),
                            Text(
                              'Goods received notes, supplier batches, expiry dates and stock-in records.',
                              style: TextStyle(
                                color: Color(0xFF99A69B),
                                height: 1.4,
                              ),
                            ),
                            SizedBox(height: 14),
                            Text(
                              'Open report  ›',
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
            ),
          ),
        ),
      ),
    ],
  );
}

enum _ReportSection { grn }
