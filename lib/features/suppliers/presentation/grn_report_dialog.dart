import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/clearable_search_field.dart';
import '../../../core/widgets/pos_select_field.dart';
import '../../accounts/data/business_report.dart';
import '../../accounts/presentation/business_date_controls.dart';
import '../../admin/presentation/reports/report_widgets.dart';
import '../data/grn_repository.dart';

/// Full-page GRN sub-report within the Admin Reports workspace.
class GrnStockReportPage extends StatefulWidget {
  const GrnStockReportPage({
    super.key,
    this.navigation,
    this.subPage = false,
    this.onSelectorVisibilityChanged,
  });
  final Widget? navigation;
  final bool subPage;
  final ValueChanged<bool>? onSelectorVisibilityChanged;

  @override
  State<GrnStockReportPage> createState() => GrnStockReportPageState();
}

class GrnStockReportPageState extends State<GrnStockReportPage> {
  late final _repo = GrnRepository(Supabase.instance.client);
  DateTimeRange _dateRange = DateTimeRange(
    start: BusinessDate.today(),
    end: BusinessDate.today(),
  );
  AdminDatePreset _datePreset = AdminDatePreset.day;
  late Future<List<Map<String, dynamic>>> _history = _fetchHistory();
  String? _selectedId, _error;
  List<Map<String, dynamic>> _lines = const [];
  bool _loadingLines = false;
  bool _selectorVisible = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onSelectorVisibilityChanged?.call(_selectorVisible);
      }
    });
  }

  bool get selectorVisible => _selectorVisible;

  void _setSelectorVisible(bool visible) {
    if (!mounted || _selectorVisible == visible) return;
    setState(() => _selectorVisible = visible);
    widget.onSelectorVisibilityChanged?.call(visible);
  }

  void toggleSelector() => _setSelectorVisible(!_selectorVisible);

  void closeSelector() => _setSelectorVisible(false);

  Future<List<Map<String, dynamic>>> _fetchHistory() =>
      _repo.history(startDate: _dateRange.start, endDate: _dateRange.end);

  DateTimeRange _presetRange(AdminDatePreset preset) {
    final today = BusinessDate.today();
    if (preset == AdminDatePreset.lastSeven) {
      return DateTimeRange(
        start: today.subtract(const Duration(days: 6)),
        end: today,
      );
    }
    final period = switch (preset) {
      AdminDatePreset.week => ReportPeriod.week,
      AdminDatePreset.month => ReportPeriod.month,
      AdminDatePreset.year => ReportPeriod.year,
      _ => ReportPeriod.day,
    };
    final range = ReportRange.forPeriod(period, today);
    return DateTimeRange(
      start: range.start,
      end: range.end.isAfter(today) ? today : range.end,
    );
  }

  void _applyDateRange(AdminDatePreset preset, DateTimeRange range) {
    final normalized = DateTimeRange(
      start: BusinessDate.date(range.start),
      end: BusinessDate.date(range.end),
    );
    if (normalized.start == _dateRange.start &&
        normalized.end == _dateRange.end) {
      setState(() => _datePreset = preset);
      return;
    }
    setState(() {
      _datePreset = preset;
      _dateRange = normalized;
      _selectedId = null;
      _lines = const [];
      _loadingLines = false;
      _error = null;
      _history = _fetchHistory();
    });
  }

  Future<void> _chooseCustomRange() async {
    final today = BusinessDate.today();
    final initialRange = DateTimeRange(
      start: _dateRange.start.isAfter(today) ? today : _dateRange.start,
      end: _dateRange.end.isAfter(today) ? today : _dateRange.end,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    final range = await showAdminDateRangePicker(
      context: context,
      initialDateRange: initialRange,
      dateFieldLabel: 'GRN reports by received date',
      lastDate: BusinessDate.today(),
    );
    if (!mounted || range == null) return;
    _applyDateRange(AdminDatePreset.custom, range);
  }

  Future<void> _selectDatePreset(AdminDatePreset preset) async {
    if (preset == AdminDatePreset.custom) {
      await _chooseCustomRange();
      return;
    }
    _applyDateRange(preset, _presetRange(preset));
  }

  String _money(int cents) =>
      '${cents < 0 ? '-' : ''}Rs. ${cents.abs() ~/ 100}.${(cents.abs() % 100).toString().padLeft(2, '0')}';

  List<GrnReportLine> get _reportLines =>
      _lines.map(GrnReportLine.new).toList(growable: false);
  GrnReportSummary get _summary => GrnReportSummary(_reportLines);

  static const _headers = [
    'Item',
    'Received',
    'Accepted',
    'Damaged',
    'Short',
    'FOC',
    'Saleable*',
    'Batch',
    'Expiry',
    'Status',
    'Unit Cost',
    'Batch Profit',
  ];
  String _optional(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? '-' : text;
  }

  List<String> _cells(GrnReportLine line) => [
    line.sellable ? line.itemName : '${line.itemName} (Supply)',
    '${line.received}',
    '${line.accepted}',
    '${line.damaged}',
    '${line.short}',
    '${line.free}',
    line.sellable ? '${line.saleableUnits}' : 'Supply',
    _optional(line.source['batch_number']),
    _date(line.source['expiry_date']),
    line.status,
    line.cost == null
        ? line.purchaseCostCents == null
              ? 'Cost missing'
              : 'N/A (No unit conversion)'
        : 'Rs. ${line.cost!.effectiveUnitCost.toStringAsFixed(2)}',
    !line.sellable
        ? 'N/A (Non-sellable)'
        : line.expectedProfitCents == null
        ? 'N/A (Missing data)'
        : _money(line.expectedProfitCents!),
  ];
  String get _summaryText {
    final s = _summary;
    return 'Batch summary · Received ${s.received} · Accepted ${s.accepted} · '
        'Damaged ${s.damaged} · Short ${s.short} · FOC ${s.free} · '
        'Saleable estimate ${s.saleable} · Purchase cost (known) ${_money(s.knownPurchaseCost)} · '
        'Supply cost ${_money(s.supplyCost)} · Sellable expected retail '
        '${s.missingPrice > 0 ? 'N/A' : _money(s.sellableRetail)} · '
        'Sellable expected profit ${s.sellableProfit == null ? 'N/A' : _money(s.sellableProfit!)}';
  }

  String get _qualityNote {
    final s = _summary;
    return '${s.supplies} supply line(s); ${s.missingCost} line(s) missing purchase cost; '
        '${s.missingUnitCost} line(s) without unit conversion; '
        '${s.missingPrice} sellable line(s) missing price. '
        'Unlinked purchase lines are treated as supplies; verify legacy lines. '
        '*Saleable estimate = min(accepted, received - damaged - short). '
        'The invoice purchase cost includes all paid packs; FOC units lower effective unit cost. '
        'Damaged/short units reduce potential retail, but GRN quality fields do not change stock or invoice cost.';
  }

  void refresh() {
    setState(() {
      _history = _fetchHistory();
    });
  }

  String _date(Object? value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    return date == null
        ? '-'
        : '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  String _supplier(Map<String, dynamic> row) =>
      ((row['purchase'] as Map?)?['supplier'] as Map?)?['name']?.toString() ??
      'Supplier unavailable';

  String _invoice(Map<String, dynamic> row) =>
      ((row['purchase'] as Map?)?['supplier_invoice']
              ?.toString()
              .trim()
              .isNotEmpty ??
          false)
      ? (row['purchase'] as Map)['supplier_invoice'].toString()
      : '-';

  Future<void> _select(Map<String, dynamic> row) async {
    setState(() {
      _selectedId = row['id'] as String;
      _loadingLines = true;
      _error = null;
      _selectorVisible = false;
    });
    widget.onSelectorVisibilityChanged?.call(false);
    try {
      final lines = await _repo.lines(_selectedId!);
      if (mounted && _selectedId == row['id']) {
        setState(() => _lines = lines);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not load GRN lines: $error');
      }
    } finally {
      if (mounted && _selectedId == row['id']) {
        setState(() => _loadingLines = false);
      }
    }
  }

  Future<Uint8List> _pdf(Map<String, dynamic> grn) async {
    final settings = await ReportPresentationSettings.load();
    final logo = await reportPdfLogo(settings.showLogo);
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        build: (_) => [
          pw.Row(
            children: [
              if (logo != null) ...[
                reportPdfLogoBadge(logo),
                pw.SizedBox(width: 12),
              ],
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    settings.displayTitle,
                    style: pw.TextStyle(
                      fontSize: 20,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  if (settings.headerSubtitle.trim().isNotEmpty)
                    pw.Text(
                      settings.headerSubtitle,
                      style: const pw.TextStyle(fontSize: 10),
                    ),
                ],
              ),
            ],
          ),
          pw.Text(
            'GOODS RECEIVED NOTE / STOCK IN',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.Divider(),
          pw.Wrap(
            spacing: 25,
            runSpacing: 5,
            children: [
              pw.Text('GRN No: ${grn['grn_number']}'),
              pw.Text('Received: ${_date(grn['received_at'])}'),
              pw.Text('Supplier: ${_supplier(grn)}'),
              pw.Text('PO No: ${_optional(grn['po_number'])}'),
              pw.Text('Invoice: ${_invoice(grn)}'),
              pw.Text('Received by: ${_optional(grn['receiver_name'])}'),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Table.fromTextArray(
            headers: _headers,
            cellStyle: const pw.TextStyle(fontSize: 7),
            headerStyle: pw.TextStyle(
              fontSize: 7,
              fontWeight: pw.FontWeight.bold,
            ),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            rowDecoration: pw.BoxDecoration(color: reportPdfRowColor(0)),
            oddRowDecoration: pw.BoxDecoration(color: reportPdfRowColor(1)),
            data: _reportLines.map(_cells).toList(),
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            _summaryText,
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(_qualityNote, style: const pw.TextStyle(fontSize: 8)),
          pw.SizedBox(height: 14),
          pw.Text(
            'Quality / condition note',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(
            (grn['quality_note']?.toString().trim().isNotEmpty ?? false)
                ? grn['quality_note'].toString()
                : 'No note recorded.',
          ),
          if (settings.footerNote.trim().isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Divider(),
            pw.Text(
              settings.footerNote,
              style: const pw.TextStyle(fontSize: 9),
            ),
          ],
        ],
      ),
    );
    return doc.save();
  }

  Future<void> _export(Map<String, dynamic> grn) async {
    final path = await FilePicker.saveFile(
      dialogTitle: 'Save GRN PDF',
      fileName: 'GRN-${grn['grn_number']}.pdf',
      bytes: await _pdf(grn),
      mimeType: 'application/pdf',
    );
    if (mounted && path != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('PDF saved to $path')));
    }
  }

  Widget _preview(Map<String, dynamic> grn) => ValueListenableBuilder<int>(
    valueListenable: ReportPresentationSettings.revision,
    builder: (context, version, child) =>
        FutureBuilder<ReportPresentationSettings>(
          future: ReportPresentationSettings.load(),
          builder: (context, snapshot) => _previewContent(
            grn,
            snapshot.data ?? const ReportPresentationSettings(),
          ),
        ),
  );

  Widget _previewContent(
    Map<String, dynamic> grn,
    ReportPresentationSettings settings,
  ) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
    ),
    child: DefaultTextStyle(
      style: const TextStyle(color: Color(0xFF17211B)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (settings.showLogo) ...[
                const ReportHeaderLogo(),
                const SizedBox(width: 12),
              ],
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    settings.displayTitle,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (settings.headerSubtitle.trim().isNotEmpty)
                    Text(
                      settings.headerSubtitle,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black54,
                      ),
                    ),
                ],
              ),
            ],
          ),
          const Text(
            'GOODS RECEIVED NOTE / STOCK IN',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const Divider(height: 24, color: Color(0xFF17211B)),
          Wrap(
            spacing: 24,
            runSpacing: 6,
            children: [
              Text('GRN No: ${grn['grn_number']}'),
              Text('Received: ${_date(grn['received_at'])}'),
              Text('Supplier: ${_supplier(grn)}'),
              Text('PO No: ${_optional(grn['po_number'])}'),
              Text('Invoice: ${_invoice(grn)}'),
              Text('Received by: ${_optional(grn['receiver_name'])}'),
            ],
          ),
          const SizedBox(height: 18),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: 1500,
              child: Table(
                border: TableBorder.all(color: const Color(0xFF9BA59E)),
                columnWidths: const {0: FlexColumnWidth(2.5)},
                children: [
                  TableRow(
                    decoration: const BoxDecoration(color: Color(0xFFE5E9E5)),
                    children: [
                      for (final header in _headers) _Cell(header, bold: true),
                    ],
                  ),
                  for (final entry in _reportLines.asMap().entries)
                    TableRow(
                      decoration: BoxDecoration(
                        color: reportPreviewRowColor(entry.key),
                      ),
                      children: [
                        for (final cell in _cells(entry.value)) _Cell(cell),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _summaryText,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(_qualityNote, style: const TextStyle(fontSize: 10)),
          const SizedBox(height: 18),
          const Text(
            'Quality / condition note',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(
            (grn['quality_note']?.toString().trim().isNotEmpty ?? false)
                ? grn['quality_note'].toString()
                : 'No note recorded.',
          ),
          if (settings.footerNote.trim().isNotEmpty) ...[
            const Divider(height: 28, color: Color(0xFF17211B)),
            Text(
              settings.footerNote,
              style: const TextStyle(fontSize: 10, color: Colors.black54),
            ),
          ],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 900;
        return Padding(
          // On the embedded report page the selector drawer must reach the
          // workspace edges. The report content itself is inset below.
          padding: widget.subPage
              ? EdgeInsets.zero
              : EdgeInsets.all(wide ? 24 : 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.navigation != null) ...[
                if (widget.subPage)
                  Row(
                    children: [
                      IconButton(
                        tooltip: _selectorVisible
                            ? 'Hide GRN list'
                            : 'Show GRN list',
                        onPressed: toggleSelector,
                        icon: Icon(
                          _selectorVisible
                              ? Icons.view_sidebar_rounded
                              : Icons.view_sidebar_outlined,
                        ),
                      ),
                      Expanded(child: widget.navigation!),
                    ],
                  )
                else
                  widget.navigation!,
                const SizedBox(height: 18),
              ],
              if (!widget.subPage) ...[
                const Text(
                  'Reports',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Operational reports and printable records',
                  style: TextStyle(color: Color(0xFF99A69B)),
                ),
                const SizedBox(height: 20),
              ],
              Expanded(
                child: FutureBuilder<List<Map<String, dynamic>>>(
                  future: _history,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done &&
                        !snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError && !snapshot.hasData) {
                      return Center(
                        child: Text('Could not load GRNs: ${snapshot.error}'),
                      );
                    }
                    final rows = snapshot.data ?? const [];
                    final selected = rows
                        .where((row) => row['id'] == _selectedId)
                        .cast<Map<String, dynamic>>()
                        .firstOrNull;
                    final query = _query.trim().toLowerCase();
                    final filteredRows = query.isEmpty
                        ? rows
                        : rows
                              .where((row) {
                                final haystack = [
                                  row['grn_number'],
                                  _supplier(row),
                                  _invoice(row),
                                  row['po_number'],
                                  _date(row['received_at']),
                                ].join(' ').toLowerCase();
                                return haystack.contains(query);
                              })
                              .toList(growable: false);
                    final compactMenu =
                        MediaQuery.viewInsetsOf(context).bottom > 0 ||
                        box.maxHeight < 520;
                    final menu = Container(
                      width: wide ? 330 : null,
                      padding: EdgeInsets.all(compactMenu ? 7 : 12),
                      decoration: BoxDecoration(
                        color: PosPalette.of(context).panel,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: PosPalette.of(context).border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: EdgeInsets.all(compactMenu ? 6 : 10),
                            decoration: BoxDecoration(
                              color: PosPalette.of(context).tileTop,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: PosPalette.of(context).border,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: compactMenu ? 34 : 40,
                                  height: compactMenu ? 34 : 40,
                                  decoration: BoxDecoration(
                                    color: PosPalette.of(
                                      context,
                                    ).tileSelectedTop,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(
                                    Icons.inventory_2_outlined,
                                    color: AppTheme.posGreen,
                                    size: 20,
                                  ),
                                ),
                                SizedBox(width: compactMenu ? 7 : 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'GRN Stock Report',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      if (!compactMenu) ...[
                                        SizedBox(height: 2),
                                        Text(
                                          'Goods received / stock in',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                IconButton(
                                  visualDensity: compactMenu
                                      ? VisualDensity.compact
                                      : VisualDensity.standard,
                                  constraints: BoxConstraints.tightFor(
                                    width: compactMenu ? 36 : 48,
                                    height: compactMenu ? 36 : 48,
                                  ),
                                  tooltip: 'Close GRN list',
                                  onPressed: () {
                                    FocusManager.instance.primaryFocus
                                        ?.unfocus();
                                    _setSelectorVisible(false);
                                  },
                                  icon: const Icon(Icons.close_rounded),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(
                              top: compactMenu ? 6 : 10,
                              bottom: compactMenu ? 2 : 6,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: PosSelectField<AdminDatePreset>(
                                    label: 'Date range',
                                    value: _datePreset,
                                    onChanged: _selectDatePreset,
                                    options: const [
                                      PosSelectOption(
                                        AdminDatePreset.day,
                                        'Today',
                                        Icons.today_outlined,
                                      ),
                                      PosSelectOption(
                                        AdminDatePreset.lastSeven,
                                        'Last 7 days',
                                        Icons.date_range_outlined,
                                      ),
                                      PosSelectOption(
                                        AdminDatePreset.week,
                                        'This week',
                                        Icons.calendar_view_week_outlined,
                                      ),
                                      PosSelectOption(
                                        AdminDatePreset.month,
                                        'This month',
                                        Icons.calendar_month_outlined,
                                      ),
                                      PosSelectOption(
                                        AdminDatePreset.year,
                                        'This year',
                                        Icons.event_note_outlined,
                                      ),
                                      PosSelectOption(
                                        AdminDatePreset.custom,
                                        'Custom range',
                                        Icons.edit_calendar_outlined,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                IconButton(
                                  tooltip: 'Choose date range',
                                  onPressed: _chooseCustomRange,
                                  icon: const Icon(Icons.date_range_outlined),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                            child: Text(
                              businessDateRangeLabel(_dateRange),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: PosPalette.of(context).muted,
                              ),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              4,
                              compactMenu ? 6 : 14,
                              4,
                              compactMenu ? 4 : 8,
                            ),
                            child: Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'SELECT A GRN',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF99A69B),
                                    ),
                                  ),
                                ),
                                Text(
                                  '${filteredRows.length} records',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF99A69B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ClearableSearchField(
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search, size: 20),
                              hintText: 'Search GRN, supplier, invoice, date',
                              hintStyle: TextStyle(fontSize: 13),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              isDense: true,
                            ),
                            style: const TextStyle(fontSize: 13),
                            onChanged: (value) =>
                                setState(() => _query = value),
                          ),
                          SizedBox(height: compactMenu ? 4 : 8),
                          Expanded(
                            child: filteredRows.isEmpty
                                ? Center(
                                    child: Text(
                                      rows.isEmpty
                                          ? 'No GRNs in this date range'
                                          : 'No matching GRNs',
                                    ),
                                  )
                                : ListView.separated(
                                    itemCount: filteredRows.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 8),
                                    itemBuilder: (_, index) {
                                      final row = filteredRows[index];
                                      final isSelected =
                                          row['id'] == _selectedId;
                                      final palette = PosPalette.of(context);
                                      return Container(
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? palette.tileSelectedTop
                                              : palette.field,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          border: Border.all(
                                            color: isSelected
                                                ? palette.accent.withValues(
                                                    alpha: .55,
                                                  )
                                                : palette.border,
                                          ),
                                        ),
                                        child: ListTile(
                                          selected: isSelected,
                                          selectedTileColor: Colors.transparent,
                                          leading: Icon(
                                            isSelected
                                                ? Icons.check_circle_outline
                                                : Icons.receipt_long_outlined,
                                            color: palette.accent,
                                            size: 20,
                                          ),
                                          trailing: Icon(
                                            Icons.chevron_right_rounded,
                                            color: palette.muted,
                                          ),
                                          title: Text(
                                            'GRN #${row['grn_number']}',
                                          ),
                                          subtitle: Text(
                                            '${_supplier(row)}\n${_date(row['received_at'])} · PO ${_optional(row['po_number'])}',
                                          ),
                                          isThreeLine: true,
                                          onTap: () => _select(row),
                                        ),
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    );
                    final showSelector = _selectorVisible;
                    final detail = _selectedId == null || selected == null
                        ? const Center(
                            child: Text(
                              'Select a GRN to see the report preview.',
                            ),
                          )
                        : _loadingLines
                        ? const Center(child: CircularProgressIndicator())
                        : _error != null
                        ? Center(child: Text(_error!))
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'GRN Stock Report · #${selected['grn_number']}',
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  FilledButton.icon(
                                    onPressed: () => _export(selected),
                                    icon: const Icon(
                                      Icons.picture_as_pdf_outlined,
                                    ),
                                    label: const Text('Export PDF'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Expanded(
                                child: SingleChildScrollView(
                                  child: _preview(selected),
                                ),
                              ),
                            ],
                          );
                    final drawerWidth = box.maxWidth < 280
                        ? box.maxWidth
                        : (box.maxWidth * .88).clamp(280.0, 380.0).toDouble();
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: Padding(
                            padding: EdgeInsets.all(wide ? 24 : 16),
                            child: detail,
                          ),
                        ),
                        if (showSelector)
                          Positioned.fill(
                            top: -80,
                            bottom: 0,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: closeSelector,
                              child: ColoredBox(
                                color: Colors.black.withValues(alpha: .12),
                              ),
                            ),
                          ),
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          // Extend past the local report body so the drawer
                          // aligns with the surrounding workspace navigation.
                          top: -68,
                          right: showSelector ? 8 : -drawerWidth - 16,
                          bottom: 12,
                          width: drawerWidth,
                          child: IgnorePointer(
                            ignoring: !showSelector,
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 180),
                              opacity: showSelector ? 1 : 0,
                              child: Material(
                                color: PosPalette.of(context).panel,
                                elevation: 18,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: menu,
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _Cell extends StatelessWidget {
  const _Cell(this.text, {this.bold = false});
  final String text;
  final bool bold;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(7),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: bold ? FontWeight.w800 : FontWeight.w400,
      ),
    ),
  );
}
