import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

Future<DateTime?> showPosDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTime? currentDate,
  String? helpText,
}) => showDialog<DateTime>(
  context: context,
  builder: (context) => AppTheme.datePickerBuilder(
    context,
    PosDatePickerDialog(
      initialDate: DateUtils.dateOnly(initialDate),
      firstDate: DateUtils.dateOnly(firstDate),
      lastDate: DateUtils.dateOnly(lastDate),
      currentDate: DateUtils.dateOnly(currentDate ?? DateTime.now()),
      helpText: helpText,
    ),
  ),
);

/// Owns the calendar header so its hover surface can fit the label and have
/// rounded corners. Flutter's stock header exposes neither size nor shape.
class PosDatePickerDialog extends StatefulWidget {
  const PosDatePickerDialog({
    super.key,
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    required this.currentDate,
    this.helpText,
  });

  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime currentDate;
  final String? helpText;

  /// Future months stay browsable while [lastDate] still limits selection and
  /// typed input. Browsing a year/month never changes the selected bill date.
  DateTime get displayLastDate => DateTime(lastDate.year + 10, 12, 31);

  @override
  State<PosDatePickerDialog> createState() => _PosDatePickerDialogState();
}

class _PosDatePickerDialogState extends State<PosDatePickerDialog> {
  late DateTime _selected = widget.initialDate;
  late DateTime _month = DateTime(_selected.year, _selected.month);
  bool _years = false;
  bool _input = false;
  final _form = GlobalKey<FormState>();

  DateTime _clamp(DateTime date) => date.isBefore(widget.firstDate)
      ? widget.firstDate
      : date.isAfter(widget.displayLastDate)
      ? widget.displayLastDate
      : date;

  bool _canStep(int offset) {
    final next = DateTime(_month.year, _month.month + offset);
    return !DateTime(next.year, next.month + 1, 0).isBefore(widget.firstDate) &&
        !next.isAfter(widget.displayLastDate);
  }

  void _step(int offset) =>
      setState(() => _month = DateTime(_month.year, _month.month + offset));

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: 416,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.helpText ?? localizations.datePickerHelpText,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      localizations.formatMediumDate(_selected),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: _input
                        ? localizations.calendarModeButtonLabel
                        : localizations.inputDateModeButtonLabel,
                    onPressed: () => setState(() => _input = !_input),
                    icon: Icon(
                      _input ? Icons.calendar_month : Icons.edit_outlined,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (_input)
                Form(
                  key: _form,
                  child: InputDatePickerFormField(
                    initialDate: _selected,
                    firstDate: widget.firstDate,
                    lastDate: widget.lastDate,
                    autofocus: true,
                    onDateSaved: (date) => _selected = date,
                    onDateSubmitted: (date) => setState(() {
                      _selected = date;
                      _month = DateTime(date.year, date.month);
                      _input = false;
                    }),
                  ),
                )
              else ...[
                Row(
                  children: [
                    Flexible(
                      child: TextButton(
                        key: const ValueKey('calendar-month-year'),
                        style:
                            TextButton.styleFrom(
                              foregroundColor: AppTheme.posGreen,
                              backgroundColor: AppTheme.posGreen.withValues(
                                alpha: .04,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(
                                  color: AppTheme.posGreen.withValues(
                                    alpha: .18,
                                  ),
                                ),
                              ),
                            ).copyWith(
                              animationDuration: const Duration(
                                milliseconds: 180,
                              ),
                              overlayColor: WidgetStateProperty.resolveWith((
                                states,
                              ) {
                                if (states.contains(WidgetState.pressed)) {
                                  return AppTheme.posGreen.withValues(
                                    alpha: .22,
                                  );
                                }
                                if (states.contains(WidgetState.hovered) ||
                                    states.contains(WidgetState.focused)) {
                                  return AppTheme.posGreen.withValues(
                                    alpha: .12,
                                  );
                                }
                                return Colors.transparent;
                              }),
                            ),
                        onPressed: () => setState(() => _years = !_years),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                localizations.formatMonthYear(_month),
                              ),
                            ),
                            const SizedBox(width: 6),
                            AnimatedRotation(
                              turns: _years ? .5 : 0,
                              duration: const Duration(milliseconds: 180),
                              child: const Icon(Icons.expand_more, size: 20),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (!_years) ...[
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: localizations.previousMonthTooltip,
                        onPressed: _canStep(-1) ? () => _step(-1) : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      IconButton(
                        tooltip: localizations.nextMonthTooltip,
                        onPressed: _canStep(1) ? () => _step(1) : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 308,
                  child: _years
                      ? YearPicker(
                          firstDate: widget.firstDate,
                          lastDate: widget.displayLastDate,
                          currentDate: widget.currentDate,
                          selectedDate: _month,
                          onChanged: (date) => setState(() {
                            final next = _clamp(
                              DateTime(date.year, _month.month, 1),
                            );
                            _month = DateTime(next.year, next.month);
                            _years = false;
                          }),
                        )
                      : _days(context),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(localizations.cancelButtonLabel),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      if (_input) {
                        if (!_form.currentState!.validate()) return;
                        _form.currentState!.save();
                      }
                      Navigator.pop(context, _selected);
                    },
                    child: Text(localizations.okButtonLabel),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _days(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final firstWeekday = localizations.firstDayOfWeekIndex;
    final offset = (_month.weekday % 7 - firstWeekday + 7) % 7;
    final days = DateUtils.getDaysInMonth(_month.year, _month.month);
    return Column(
      children: [
        Row(
          children: List.generate(
            7,
            (index) => Expanded(
              child: Center(
                child: Text(
                  localizations.narrowWeekdays[(index + firstWeekday) % 7],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisExtent: 44,
            ),
            itemCount: 42,
            itemBuilder: (context, index) {
              final day = index - offset + 1;
              if (day < 1 || day > days) return const SizedBox.shrink();
              final date = DateTime(_month.year, _month.month, day);
              final enabled =
                  !date.isBefore(widget.firstDate) &&
                  !date.isAfter(widget.lastDate);
              final selected = DateUtils.isSameDay(date, _selected);
              final today = DateUtils.isSameDay(date, widget.currentDate);
              return Padding(
                padding: const EdgeInsets.all(2),
                child: Semantics(
                  selected: selected,
                  label: localizations.formatFullDate(date),
                  child: TextButton(
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      foregroundColor: selected
                          ? const Color(0xFF102418)
                          : today
                          ? AppTheme.posGreen
                          : const Color(0xFFE5ECE6),
                      backgroundColor: selected ? AppTheme.posGreen : null,
                      shape: CircleBorder(
                        side: today && !selected
                            ? const BorderSide(color: AppTheme.posGreen)
                            : BorderSide.none,
                      ),
                    ),
                    onPressed: enabled
                        ? () => setState(() => _selected = date)
                        : null,
                    child: Text(localizations.formatDecimal(day)),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
