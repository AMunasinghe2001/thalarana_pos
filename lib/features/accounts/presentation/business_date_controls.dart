import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_date_picker.dart';
import '../data/business_report.dart';

/// Shared by the dashboard and ledger so calendar bounds and navigation agree.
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

  ReportRange _bounded(ReportRange value) => ReportRange(
    value.start,
    value.end.isAfter(BusinessDate.today()) ? BusinessDate.today() : value.end,
  );

  void _step(int direction) {
    final day = range.start;
    final next = switch (period) {
      ReportPeriod.day => day.add(Duration(days: direction)),
      ReportPeriod.week => day.add(Duration(days: 7 * direction)),
      ReportPeriod.month => DateTime.utc(day.year, day.month + direction),
      ReportPeriod.year => DateTime.utc(day.year + direction),
      ReportPeriod.custom => day,
    };
    final value = ReportRange.forPeriod(period, next);
    if (value.start.year < 2000 || value.start.isAfter(BusinessDate.today())) {
      return;
    }
    onChanged(period, _bounded(value));
  }

  Future<void> _pick(BuildContext context, {bool custom = false}) async {
    if (custom || period == ReportPeriod.custom) {
      final value = await showDateRangePicker(
        context: context,
        builder: AppTheme.datePickerBuilder,
        firstDate: DateTime(1999),
        lastDate: BusinessDate.calendarEnd,
        selectableDayPredicate: BusinessDate.selectableRangeDay,
        initialDateRange: DateTimeRange(start: range.start, end: range.end),
      );
      if (!context.mounted || value == null) return;
      if (value.end.difference(value.start).inDays > 3660) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Choose a period of 10 years or less.')),
        );
        return;
      }
      onChanged(ReportPeriod.custom, ReportRange(value.start, value.end));
    } else {
      final day = await showPosDatePicker(
        context: context,
        initialDate: range.start,
        firstDate: DateTime(1999),
        lastDate: BusinessDate.today(),
        helpText: 'Choose a date in the ${period.name}',
      );
      if (!context.mounted || day == null) return;
      onChanged(period, _bounded(ReportRange.forPeriod(period, day)));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final value in [
            ReportPeriod.day,
            ReportPeriod.week,
            ReportPeriod.month,
            ReportPeriod.year,
          ])
            ChoiceChip(
              label: Text(switch (value) {
                ReportPeriod.day => 'Today',
                ReportPeriod.week => 'This week',
                ReportPeriod.month => 'This month',
                _ => 'This year',
              }),
              selected: period == value,
              onSelected: (_) => onChanged(
                value,
                _bounded(ReportRange.forPeriod(value, BusinessDate.today())),
              ),
            ),
          OutlinedButton.icon(
            onPressed: () => _pick(context, custom: true),
            icon: const Icon(Icons.date_range),
            label: const Text('Custom range'),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (period != ReportPeriod.custom)
            IconButton(
              tooltip: 'Previous period',
              onPressed:
                  range.start.year >= 2000 &&
                      range.start.isAfter(DateTime.utc(2000))
                  ? () => _step(-1)
                  : null,
              icon: const Icon(Icons.chevron_left),
            ),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                BusinessDate.iso(range.start),
                style: TextStyle(
                  color: PosPalette.of(context).muted,
                  fontSize: 12,
                ),
              ),
              Icon(
                Icons.arrow_forward_rounded,
                size: 14,
                color: PosPalette.of(context).muted,
              ),
              Text(
                BusinessDate.iso(range.end),
                style: TextStyle(
                  color: PosPalette.of(context).muted,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          if (period != ReportPeriod.custom)
            IconButton(
              tooltip: 'Next period',
              onPressed: range.end.isBefore(BusinessDate.today())
                  ? () => _step(1)
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
          TextButton.icon(
            onPressed: () => _pick(context),
            icon: const Icon(Icons.edit_calendar),
            label: Text(
              period == ReportPeriod.custom
                  ? 'Edit range'
                  : 'Choose ${period.name}',
            ),
          ),
        ],
      ),
    ],
  );
}
