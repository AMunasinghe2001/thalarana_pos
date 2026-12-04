import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../data/inventory_repository.dart';

/// An Inventory & Menu sub-page, intentionally not a top-level admin route.
class StockValuationPage extends StatefulWidget {
  const StockValuationPage({
    super.key,
    required this.repository,
    this.navigation,
  });

  final InventoryRepository repository;
  final Widget? navigation;

  @override
  State<StockValuationPage> createState() => _StockValuationPageState();
}

class _StockValuationPageState extends State<StockValuationPage> {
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
    final palette = PosPalette.of(context);
    final retailColor = palette.dark
        ? Colors.lightBlueAccent
        : const Color(0xFF0879A6);
    final warning = palette.dark
        ? Colors.orangeAccent
        : const Color(0xFFD97706);

    return LayoutBuilder(
      builder: (context, box) => Padding(
        padding: EdgeInsets.all(box.maxWidth >= 800 ? 20 : 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.navigation != null) ...[
              widget.navigation!,
              const SizedBox(height: 16),
            ],
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Stock valuation',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Current tracked inventory value and recorded purchase costs.',
                      style: TextStyle(fontSize: 12, color: palette.muted),
                    ),
                  ],
                ),
                OutlinedButton.icon(
                  onPressed: lines == null ? null : _load,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Refresh'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? const Duration(milliseconds: 1)
                    : const Duration(milliseconds: 180),
                child: lines == null && _error == null
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? _errorState(palette)
                    : _content(
                        lines!,
                        cost: cost,
                        retail: retail,
                        unknown: unknown,
                        palette: palette,
                        retailColor: retailColor,
                        warning: warning,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorState(PosPalette palette) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: palette.field,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined, color: palette.muted, size: 28),
            const SizedBox(height: 10),
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _content(
    List<StockValuationLine> lines, {
    required double cost,
    required double retail,
    required int unknown,
    required PosPalette palette,
    required Color retailColor,
    required Color warning,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LayoutBuilder(
        builder: (context, box) {
          final columns = box.maxWidth >= 900
              ? 3
              : box.maxWidth >= 560
              ? 2
              : 1;
          const gap = 10.0;
          final width = (box.maxWidth - (columns - 1) * gap) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              _kpi(
                'Recorded cost value',
                _money(cost),
                palette.accent,
                width,
                palette,
              ),
              _kpi('Retail value', _money(retail), retailColor, width, palette),
              _kpi(
                'Potential margin on stock',
                unknown == 0 ? _money(retail - cost) : 'N/A',
                warning,
                width,
                palette,
              ),
            ],
          );
        },
      ),
      if (unknown > 0) ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: warning.withValues(alpha: palette.dark ? .14 : .09),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: warning.withValues(alpha: .35)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, color: warning, size: 20),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  '$unknown stock units have no known cost. Recorded cost includes known units only, so potential margin is unavailable.',
                  style: TextStyle(color: warning, fontSize: 12, height: 1.3),
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 16),
      Text(
        'CURRENT TRACKED STOCK',
        style: TextStyle(
          fontSize: 12,
          color: palette.muted,
          letterSpacing: 1.2,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: lines.isEmpty
            ? Center(
                child: Text(
                  'No tracked stock is currently on hand.',
                  style: TextStyle(color: palette.muted),
                ),
              )
            : ListView.separated(
                key: const PageStorageKey('stock-valuation-lines'),
                itemCount: lines.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) =>
                    _stockRow(lines[index], palette, retailColor, warning),
              ),
      ),
    ],
  );

  Widget _kpi(
    String label,
    String value,
    Color color,
    double width,
    PosPalette palette,
  ) => AnimatedContainer(
    duration: MediaQuery.disableAnimationsOf(context)
        ? const Duration(milliseconds: 1)
        : const Duration(milliseconds: 180),
    width: width,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color.withValues(alpha: palette.dark ? .15 : .09),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: color.withValues(alpha: .25)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: palette.muted)),
        const SizedBox(height: 5),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _stockRow(
    StockValuationLine line,
    PosPalette palette,
    Color retailColor,
    Color warning,
  ) {
    final missing = line.costUnknownQuantity > 0;
    final costLabel = !missing
        ? 'Cost ${_money(line.costValue)}'
        : line.costKnownQuantity == 0
        ? 'Cost missing'
        : 'Known cost ${_money(line.costValue)}';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: missing ? warning.withValues(alpha: .35) : palette.border,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final values = Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                costLabel,
                style: TextStyle(
                  color: missing ? warning : palette.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Retail ${_money(line.retailValue)}',
                style: TextStyle(
                  color: retailColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          );
          final details = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                line.itemName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${line.categoryName} · ${line.stockQuantity} in stock'
                '${missing ? ' · ${line.costUnknownQuantity} cost not recorded' : ''}',
                style: TextStyle(
                  fontSize: 12,
                  color: missing ? warning : palette.muted,
                ),
              ),
            ],
          );
          if (box.maxWidth < 540) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [details, const SizedBox(height: 10), values],
            );
          }
          return Row(
            children: [
              Expanded(child: details),
              const SizedBox(width: 16),
              values,
            ],
          );
        },
      ),
    );
  }
}
