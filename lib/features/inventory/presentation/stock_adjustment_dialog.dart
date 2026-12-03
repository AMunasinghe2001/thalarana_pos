import 'package:flutter/material.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../data/inventory_repository.dart';
import '../../pos/data/models/menu_models.dart';

class StockAdjustmentDialog extends StatefulWidget {
  const StockAdjustmentDialog({
    super.key,
    required this.item,
    required this.repository,
  });

  final MenuItem item;
  final InventoryRepository repository;

  @override
  State<StockAdjustmentDialog> createState() => _StockAdjustmentDialogState();
}

class _StockAdjustmentDialogState extends State<StockAdjustmentDialog> {
  final _quantity = TextEditingController();
  final _note = TextEditingController();
  String _reason = 'damaged';
  List<Map<String, dynamic>> _history = const [];
  bool _loadingHistory = true, _saving = false;
  String? _error;

  static const _reasons = <(String, String, IconData)>[
    ('damaged', 'Damaged', Icons.broken_image_outlined),
    ('expired', 'Expired', Icons.event_busy_outlined),
    ('lost', 'Lost / missing', Icons.search_off_outlined),
    ('other', 'Other', Icons.more_horiz),
  ];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _quantity.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    try {
      final rows = await widget.repository.stockAdjustments(widget.item.id);
      if (mounted) setState(() => _history = rows);
    } catch (_) {
      // A missing history migration should not block a stock adjustment.
    } finally {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  Future<void> _save() async {
    final quantity = int.tryParse(_quantity.text.trim());
    final stock = widget.item.stockQuantity;
    if (_saving || stock == null) return;
    if (quantity == null || quantity <= 0 || quantity > stock) {
      setState(() => _error = 'Enter a quantity from 1 to $stock.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.adjustStock(
        itemId: widget.item.id,
        quantity: quantity,
        reason: _reason,
        note: _note.text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().contains('PGRST202')
              ? 'Stock adjustment is not installed. Run supabase/stock_adjustments.sql in Supabase.'
              : 'Adjustment could not be saved: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _reasonLabel(String reason) => switch (reason) {
    'damaged' => 'Damaged',
    'expired' => 'Expired',
    'lost' => 'Lost / missing',
    'supplier_return' => 'Supplier return',
    'supplier_purchase' => 'Supplier purchase',
    _ => 'Other',
  };

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: AlertDialog(
      scrollable: true,
      title: PosDialogHeader(
        icon: Icons.inventory_2_outlined,
        title: 'Adjust stock · ${widget.item.name}',
        subtitle: 'Record damaged, expired or missing units',
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Current stock: ${widget.item.stockQuantity}'),
            const SizedBox(height: 5),
            const Text(
              'Record damaged, expired or missing units. Stock cannot go below zero.',
              style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
            ),
            const SizedBox(height: 18),
            DropdownButtonFormField<String>(
              initialValue: _reason,
              decoration: const InputDecoration(
                labelText: 'Reason',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final reason in _reasons)
                  DropdownMenuItem(
                    value: reason.$1,
                    child: Row(
                      children: [
                        Icon(reason.$3, size: 19),
                        const SizedBox(width: 10),
                        Text(reason.$2),
                      ],
                    ),
                  ),
              ],
              onChanged: _saving
                  ? null
                  : (value) {
                      if (value != null) setState(() => _reason = value);
                    },
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _quantity,
              enabled: !_saving,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Quantity to remove',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _note,
              enabled: !_saving,
              maxLength: 240,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                hintText: 'For example: bottle broken during delivery',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: Colors.orangeAccent)),
            ],
            const SizedBox(height: 18),
            const Text(
              'Recent adjustments',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 7),
            if (_loadingHistory)
              const LinearProgressIndicator(minHeight: 2)
            else if (_history.isEmpty)
              const Text(
                'No recorded adjustments yet.',
                style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
              )
            else
              for (final row in _history.take(5))
                Builder(
                  builder: (context) {
                    final received = row['reason'] == 'supplier_purchase';
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Icon(
                            received
                                ? Icons.add_circle_outline
                                : Icons.remove_circle_outline,
                            color: Colors.orangeAccent,
                            size: 17,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${_reasonLabel(row['reason'] as String)} · ${received ? '+' : '−'}${row['quantity']}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                Text(
                                  _historyDescription(row),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFF99A69B),
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '${row['stock_before']} → ${row['stock_after']}',
                            style: const TextStyle(
                              color: Color(0xFF99A69B),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _saving ? null : _save,
          icon: const Icon(Icons.inventory_2_outlined, size: 18),
          label: Text(_saving ? 'Saving…' : 'Record adjustment'),
        ),
      ],
    ),
  );

  String _historyDescription(Map<String, dynamic> row) {
    final note = (row['note'] as String? ?? '').trim();
    final timestamp = DateTime.tryParse(row['created_at'] as String? ?? '');
    final date = timestamp == null
        ? ''
        : timestamp.toLocal().toString().substring(0, 16);
    if (note.isEmpty) return date;
    return date.isEmpty ? note : '$date · $note';
  }
}
