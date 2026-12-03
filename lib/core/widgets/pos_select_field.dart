import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class PosSelectOption<T> {
  const PosSelectOption(this.value, this.label, this.icon, {this.leading});
  final T value;
  final String label;
  final IconData icon;
  final Widget? leading;
}

/// Controlled, form-aware tablet selector with an anchored, scrollable menu.
class PosSelectField<T> extends StatefulWidget {
  const PosSelectField({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
    this.validator,
    this.hint = 'Select option',
  });
  final String label, hint;
  final T? value;
  final List<PosSelectOption<T>> options;
  final ValueChanged<T>? onChanged;
  final FormFieldValidator<T>? validator;
  @override
  State<PosSelectField<T>> createState() => _PosSelectFieldState<T>();
}

class _PosSelectFieldState<T> extends State<PosSelectField<T>> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    final selected = widget.options
        .where((o) => o.value == widget.value)
        .firstOrNull;
    final enabled = widget.onChanged != null && widget.options.isNotEmpty;
    return TooltipVisibility(
      visible: false,
      child: FormField<T>(
        initialValue: widget.value,
        validator: (_) => widget.validator?.call(widget.value),
        builder: (field) => LayoutBuilder(
          builder: (context, box) => PopupMenuButton<T>(
            enabled: enabled,
            // The field already has a visible label and an accessible name.
            tooltip: '',
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            position: PopupMenuPosition.under,
            offset: const Offset(0, 6),
            constraints: BoxConstraints(
              minWidth: box.maxWidth,
              maxWidth: box.maxWidth,
              maxHeight: 340,
            ),
            color: palette.panel,
            surfaceTintColor: Colors.transparent,
            elevation: 12,
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: palette.border),
            ),
            onOpened: () => setState(() => _open = true),
            onCanceled: () => setState(() => _open = false),
            onSelected: (value) {
              setState(() => _open = false);
              field.didChange(value);
              widget.onChanged?.call(value);
            },
            itemBuilder: (context) => widget.options.map((option) {
              final active = option.value == widget.value;
              return PopupMenuItem<T>(
                value: option.value,
                height: 56,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: active
                        ? palette.accent.withValues(alpha: .13)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Row(
                    children: [
                      option.leading ??
                          Icon(
                            option.icon,
                            size: 18,
                            color: active ? palette.accent : palette.muted,
                          ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          option.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: active
                                ? palette.accent
                                : Theme.of(context).colorScheme.onSurface,
                            fontWeight: active
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (active) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.check_rounded,
                          size: 17,
                          color: palette.accent,
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }).toList(),
            child: Semantics(
              button: true,
              enabled: enabled,
              label: '${widget.label}: ${selected?.label ?? widget.hint}',
              child: InputDecorator(
                isEmpty: selected == null,
                isFocused: _open,
                decoration: InputDecoration(
                  labelText: widget.label,
                  errorText: field.errorText,
                  enabled: enabled,
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  contentPadding: const EdgeInsets.fromLTRB(12, 15, 10, 15),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: palette.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: palette.accent, width: 1.5),
                  ),
                ),
                child: Row(
                  children: [
                    if (box.maxWidth >= 180 && selected != null) ...[
                      selected.leading ??
                          Icon(
                            selected.icon,
                            size: 18,
                            color: enabled ? palette.accent : Colors.grey,
                          ),
                      const SizedBox(width: 9),
                    ],
                    Expanded(
                      child: Text(
                        selected?.label ?? widget.hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: !enabled
                              ? Colors.grey
                              : selected == null
                              ? palette.muted
                              : Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _open
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: enabled ? palette.accent : Colors.grey,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
