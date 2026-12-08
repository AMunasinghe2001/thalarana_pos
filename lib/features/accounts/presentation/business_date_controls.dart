import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_date_picker.dart';
import '../data/business_report.dart';

/// Common calendar toolbar for admin, history and report screens.
enum AdminDatePreset { all, day, lastSeven, week, month, year, custom }

String businessDateRangeLabel(DateTimeRange? range) {
  if (range == null) return 'All dates';
  final start = BusinessDate.iso(range.start);
  final end = BusinessDate.iso(range.end);
  return start == end ? start : '$start → $end';
}

/// Shared custom range picker used by report date filters.
Future<DateTimeRange?> showAdminDateRangePicker({
  required BuildContext context,
  required DateTimeRange? initialDateRange,
  required String dateFieldLabel,
  DateTime? lastDate,
}) async {
  final range = await showDateRangePicker(
    context: context,
    builder: AppTheme.dateRangePickerBuilder,
    firstDate: DateTime(1999),
    lastDate: lastDate ?? BusinessDate.calendarEnd,
    selectableDayPredicate: lastDate == null
        ? BusinessDate.selectableRangeDay
        : null,
    initialDateRange: initialDateRange,
    helpText: 'Filter $dateFieldLabel',
  );
  if (!context.mounted || range == null) return null;
  if (range.end.difference(range.start).inDays > 3660) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Choose a period of 10 years or less.')),
    );
    return null;
  }
  return range;
}

class AdminDateFilterBar extends StatelessWidget {
  const AdminDateFilterBar({
    super.key,
    required this.preset,
    required this.range,
    required this.onChanged,
    this.showAllDates = false,
    this.showLastSeven = false,
    this.lastDate,
    this.dateFieldLabel = 'date',
  });

  final AdminDatePreset preset;
  final DateTimeRange? range;
  final void Function(AdminDatePreset, DateTimeRange?) onChanged;
  final bool showAllDates, showLastSeven;
  final DateTime? lastDate;
  final String dateFieldLabel;

  DateTime get _today => BusinessDate.today();
  DateTime get _last => lastDate ?? _today;

  DateTimeRange _rangeFor(AdminDatePreset value, DateTime anchor) {
    final day = BusinessDate.date(anchor);
    if (value == AdminDatePreset.lastSeven) {
      return DateTimeRange(
        start: day.subtract(const Duration(days: 6)),
        end: day,
      );
    }
    final period = switch (value) {
      AdminDatePreset.day => ReportPeriod.day,
      AdminDatePreset.week => ReportPeriod.week,
      AdminDatePreset.month => ReportPeriod.month,
      AdminDatePreset.year => ReportPeriod.year,
      _ => ReportPeriod.day,
    };
    final resolved = ReportRange.forPeriod(period, day);
    return DateTimeRange(start: resolved.start, end: resolved.end);
  }

  DateTimeRange _bounded(DateTimeRange value) => DateTimeRange(
    start: value.start,
    end: value.end.isAfter(_last) ? _last : value.end,
  );

  DateTimeRange? _stepped(int direction) {
    final current = range;
    if (current == null ||
        preset == AdminDatePreset.custom ||
        preset == AdminDatePreset.all) {
      return null;
    }
    final anchor = switch (preset) {
      AdminDatePreset.day => current.start.add(Duration(days: direction)),
      AdminDatePreset.lastSeven => current.end.add(
        Duration(days: 7 * direction),
      ),
      AdminDatePreset.week => current.start.add(Duration(days: 7 * direction)),
      AdminDatePreset.month => DateTime.utc(
        current.start.year,
        current.start.month + direction,
      ),
      AdminDatePreset.year => DateTime.utc(current.start.year + direction),
      _ => current.start,
    };
    final next = _rangeFor(preset, anchor);
    if (next.start.year < 2000 || next.start.isAfter(_last)) return null;
    return _bounded(next);
  }

  Future<void> _pick(BuildContext context, {bool custom = false}) async {
    if (custom || preset == AdminDatePreset.custom) {
      final value = await showAdminDateRangePicker(
        context: context,
        initialDateRange: range == null || range!.end.isAfter(_last)
            ? null
            : range,
        dateFieldLabel: dateFieldLabel,
        lastDate: lastDate,
      );
      if (!context.mounted || value == null) return;
      onChanged(AdminDatePreset.custom, value);
      return;
    }
    final selected = await showPosDatePicker(
      context: context,
      initialDate: range?.start.isAfter(_last) == true
          ? _last
          : range?.start ?? _today,
      firstDate: DateTime(1999),
      lastDate: _last,
      helpText: 'Choose a date in the ${preset.name}',
    );
    if (!context.mounted || selected == null) return;
    final nextPreset = preset == AdminDatePreset.all
        ? AdminDatePreset.day
        : preset;
    onChanged(nextPreset, _bounded(_rangeFor(nextPreset, selected)));
  }

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    final presets = <(AdminDatePreset, String)>[
      if (showAllDates) (AdminDatePreset.all, 'All dates'),
      (AdminDatePreset.day, 'Today'),
      if (showLastSeven) (AdminDatePreset.lastSeven, 'Last 7 days'),
      (AdminDatePreset.week, 'This week'),
      (AdminDatePreset.month, 'This month'),
      (AdminDatePreset.year, 'This year'),
      (AdminDatePreset.custom, 'Custom range'),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          key: const ValueKey('admin_date_range_stepper'),
          height: 44,
          decoration: BoxDecoration(
            color: palette.panel,
            border: Border.all(color: palette.border),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Previous period',
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 40,
                ),
                padding: EdgeInsets.zero,
                iconSize: 20,
                onPressed: _stepped(-1) == null
                    ? null
                    : () => onChanged(preset, _stepped(-1)),
                icon: const Icon(Icons.chevron_left),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  child: Text(
                    businessDateRangeLabel(range),
                    key: ValueKey(businessDateRangeLabel(range)),
                    style: TextStyle(
                      color: palette.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next period',
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 40,
                ),
                padding: EdgeInsets.zero,
                iconSize: 20,
                onPressed: _stepped(1) == null
                    ? null
                    : () => onChanged(preset, _stepped(1)),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
        for (final entry in presets)
          SizedBox(
            key: ValueKey('admin_date_preset_${entry.$1.name}'),
            height: 44,
            child: ChoiceChip(
              label: Text(entry.$2, style: const TextStyle(fontSize: 13)),
              selected: preset == entry.$1,
              showCheckmark: true,
              checkmarkColor: palette.accent,
              backgroundColor: palette.panel,
              selectedColor: palette.accent.withValues(alpha: .15),
              side: BorderSide(
                color: preset == entry.$1
                    ? palette.accent.withValues(alpha: .4)
                    : palette.border,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              labelPadding: const EdgeInsets.symmetric(horizontal: 3),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onSelected: (_) {
                if (entry.$1 == AdminDatePreset.custom) {
                  _pick(context, custom: true);
                } else if (entry.$1 == AdminDatePreset.all) {
                  onChanged(AdminDatePreset.all, null);
                } else {
                  onChanged(entry.$1, _bounded(_rangeFor(entry.$1, _today)));
                }
              },
            ),
          ),
        SizedBox(
          key: const ValueKey('admin_date_picker'),
          height: 44,
          child: ChoiceChip(
            label: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.calendar_today_outlined, size: 16),
                SizedBox(width: 6),
                Text('Choose date', style: TextStyle(fontSize: 13)),
              ],
            ),
            selected: false,
            showCheckmark: false,
            backgroundColor: palette.panel,
            labelStyle: TextStyle(color: palette.muted),
            side: BorderSide(color: palette.border),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            labelPadding: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onSelected: (_) => _pick(context),
          ),
        ),
      ],
    );
  }
}

/// Adapter for pages that use the existing ReportPeriod/ReportRange state.
class BusinessDateControls extends StatelessWidget {
  const BusinessDateControls({
    super.key,
    required this.period,
    required this.range,
    required this.onChanged,
  });
  final ReportPeriod period;
  final ReportRange range;
  final void Function(ReportPeriod, ReportRange) onChanged;

  @override
  Widget build(BuildContext context) => AdminDateFilterBar(
    preset: switch (period) {
      ReportPeriod.day => AdminDatePreset.day,
      ReportPeriod.week => AdminDatePreset.week,
      ReportPeriod.month => AdminDatePreset.month,
      ReportPeriod.year => AdminDatePreset.year,
      ReportPeriod.custom => AdminDatePreset.custom,
    },
    range: DateTimeRange(start: range.start, end: range.end),
    onChanged: (preset, value) {
      if (value == null) return;
      onChanged(switch (preset) {
        AdminDatePreset.day => ReportPeriod.day,
        AdminDatePreset.week => ReportPeriod.week,
        AdminDatePreset.month => ReportPeriod.month,
        AdminDatePreset.year => ReportPeriod.year,
        _ => ReportPeriod.custom,
      }, ReportRange(value.start, value.end));
    },
  );
}
