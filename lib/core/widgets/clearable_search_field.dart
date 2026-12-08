import 'package:flutter/material.dart';

/// A search input that shows a one-tap clear action only when it has text.
class ClearableSearchField extends StatefulWidget {
  const ClearableSearchField({
    super.key,
    required this.decoration,
    this.controller,
    this.initialValue = '',
    this.style,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
    this.textInputAction,
  });

  final InputDecoration decoration;
  final TextEditingController? controller;
  final String initialValue;
  final TextStyle? style;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;
  final TextInputAction? textInputAction;

  @override
  State<ClearableSearchField> createState() => _ClearableSearchFieldState();
}

class _ClearableSearchFieldState extends State<ClearableSearchField> {
  late final TextEditingController _ownedController;

  TextEditingController get _controller =>
      widget.controller ?? _ownedController;

  @override
  void initState() {
    super.initState();
    _ownedController = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ownedController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: _controller,
        builder: (context, value, _) => TextField(
          controller: _controller,
          style: widget.style,
          focusNode: widget.focusNode,
          textInputAction: widget.textInputAction,
          onChanged: widget.onChanged,
          onSubmitted: widget.onSubmitted,
          decoration: widget.decoration.copyWith(
            suffixIcon: IconButton(
              tooltip: 'Clear search',
              icon: const Icon(Icons.close),
              onPressed: () {
                if (value.text.isEmpty) return;
                _controller.clear();
                widget.onChanged?.call('');
              },
            ),
          ),
        ),
      );
}
