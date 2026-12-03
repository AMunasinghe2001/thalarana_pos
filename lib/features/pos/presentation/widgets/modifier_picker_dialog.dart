import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/pos_dialog.dart';
import '../../data/models/menu_models.dart';

Future<List<SelectedModifier>?> showModifierPicker(
  BuildContext context,
  MenuItem item,
) => showPosDialog<List<SelectedModifier>>(
  context: context,
  barrierDismissible: true,
  builder: (_) => _ModifierPicker(item: item),
);

class _ModifierPicker extends StatefulWidget {
  const _ModifierPicker({required this.item});
  final MenuItem item;
  @override
  State<_ModifierPicker> createState() => _ModifierPickerState();
}

class _ModifierPickerState extends State<_ModifierPicker> {
  final Map<String, int> _quantities = {};
  @override
  Widget build(BuildContext context) {
    final addOnCents = widget.item.modifiers.fold<int>(
      0,
      (sum, m) => sum + (m.price * 100).round() * (_quantities[m.id] ?? 0),
    );
    final unitPrice = ((widget.item.price * 100).round() + addOnCents) / 100;
    final theme = Theme.of(context);
    final palette = PosPalette.of(context);
    return Theme(
      data: theme,
      child: AlertDialog(
        scrollable: true,
        title: PosDialogHeader(
          icon: Icons.tune_rounded,
          title: 'Customize ${widget.item.name}',
          subtitle: 'Choose extras and portions',
          onClose: () => Navigator.pop(context),
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Choose extra portions. Their quantity is independent of the number of rice dishes.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              const SizedBox(height: 12),
              ...widget.item.modifiers.map((modifier) {
                final quantity = _quantities[modifier.id] ?? 0;
                return PosDialogTile(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                modifier.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '+ Rs. ${modifier.price.toStringAsFixed(2)} each',
                                style: TextStyle(
                                  color: palette.accent,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: quantity == 0
                              ? null
                              : () => setState(
                                  () => _quantities[modifier.id] = quantity - 1,
                                ),
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        SizedBox(
                          width: 22,
                          child: Text('$quantity', textAlign: TextAlign.center),
                        ),
                        IconButton(
                          onPressed: () => setState(
                            () => _quantities[modifier.id] = quantity + 1,
                          ),
                          icon: Icon(
                            Icons.add_circle_outline,
                            color: palette.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Expanded(child: Text('Base price')),
                  Text('Rs. ${widget.item.price.toStringAsFixed(2)}'),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Expanded(child: Text('Extras')),
                  Text('Rs. ${(addOnCents / 100).toStringAsFixed(2)}'),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, [
              for (final m in widget.item.modifiers)
                if ((_quantities[m.id] ?? 0) > 0)
                  SelectedModifier(modifier: m, quantity: _quantities[m.id]!),
            ]),
            icon: const Icon(Icons.add_shopping_cart),
            label: Text('Add · Rs. ${unitPrice.toStringAsFixed(2)}'),
          ),
        ],
      ),
    );
  }
}
