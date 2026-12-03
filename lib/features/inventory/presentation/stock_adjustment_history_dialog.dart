import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../data/inventory_repository.dart';

class StockAdjustmentHistoryDialog extends StatefulWidget {
  const StockAdjustmentHistoryDialog({super.key, required this.repository});

  final InventoryRepository repository;

  @override
  State<StockAdjustmentHistoryDialog> createState() =>
      _StockAdjustmentHistoryDialogState();
}

class _StockAdjustmentHistoryDialogState
    extends State<StockAdjustmentHistoryDialog> {
  static const _pageSize = 50;
  final _search = TextEditingController();
  final List<Map<String, dynamic>> _rows = [];
  late final AppAutoRefresh _autoRefresh;
  Timer? _debounce;
  bool _loading = true;
  bool _hasLoaded = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _autoRefresh = AppAutoRefresh(
      areas: {AppDataArea.menu},
      refresh: () => _reload(preserveRows: true),
      canRefresh: () => mounted,
      canPoll: () => mounted && !_loading && !_loadingMore,
    );
    _reload();
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload({bool preserveRows = false}) async {
    final request = ++_request;
    setState(() {
      _loading = !preserveRows || !_hasLoaded;
      _loadingMore = false;
      if (!preserveRows || _rows.isEmpty) _error = null;
      if (!preserveRows) {
        _rows.clear();
        _hasMore = true;
      }
    });
    try {
      final rows = await widget.repository.stockAdjustmentLog(
        search: _search.text,
        limit: _pageSize,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _rows
          ..clear()
          ..addAll(rows);
        _hasMore = rows.length == _pageSize;
        _hasLoaded = true;
        _error = null;
      });
    } catch (error) {
      if (mounted && request == _request && _rows.isEmpty) {
        setState(
          () => _error = error.toString().contains('PGRST202')
              ? 'Stock history RPC is not installed. Run supabase/stock_adjustments.sql in Supabase.'
              : 'Could not load stock adjustment history: $error',
        );
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    final request = _request;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final rows = await widget.repository.stockAdjustmentLog(
        search: _search.text,
        offset: _rows.length,
        limit: _pageSize,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _rows.addAll(rows);
        _hasMore = rows.length == _pageSize;
      });
    } catch (error) {
      if (mounted && request == _request) {
        setState(() => _error = 'Could not load older adjustments: $error');
      }
    } finally {
      if (mounted && request == _request) {
        setState(() => _loadingMore = false);
      }
    }
  }

  String _reason(String reason) => switch (reason) {
    'damaged' => 'Damaged',
    'expired' => 'Expired',
    'lost' => 'Lost / missing',
    'supplier_return' => 'Supplier return',
    'supplier_purchase' => 'Supplier purchase',
    _ => 'Other',
  };

  IconData _reasonIcon(String reason) => switch (reason) {
    'damaged' => Icons.broken_image_outlined,
    'expired' => Icons.event_busy_outlined,
    'lost' => Icons.search_off_outlined,
    'supplier_return' => Icons.keyboard_return,
    'supplier_purchase' => Icons.inventory_outlined,
    _ => Icons.more_horiz,
  };

  String _date(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return 'Date unavailable';
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '${date.year}-$month-$day  $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    return Theme(
      data: Theme.of(context),
      child: Dialog(
        backgroundColor: PosPalette.of(context).panel,
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: SizedBox(
          width: screen.width < 820 ? screen.width - 40 : 760,
          height: screen.height < 700 ? screen.height - 40 : 620,
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.history, color: AppTheme.posGreen),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Stock adjustments & wastage',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh history',
                      onPressed: _loading ? null : _reload,
                      icon: const Icon(Icons.refresh),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                const Text(
                  'Damaged, expired, lost and other removals. For date filters, reason totals, estimated cost and PDF export, open Reports > Stock Wastage.',
                  style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _search,
                  onChanged: (_) {
                    _debounce?.cancel();
                    _debounce = Timer(
                      const Duration(milliseconds: 300),
                      _reload,
                    );
                  },
                  decoration: InputDecoration(
                    hintText: 'Search adjusted item, reason or note',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              _search.clear();
                              _reload();
                            },
                            icon: const Icon(Icons.close),
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                if (_loading && _rows.isEmpty)
                  const Expanded(
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null && _rows.isEmpty)
                  Expanded(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _reload,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (_rows.isEmpty)
                  const Expanded(
                    child: Center(
                      child: Text(
                        'No stock movements have been recorded.',
                        style: TextStyle(color: Color(0xFF99A69B)),
                      ),
                    ),
                  )
                else ...[
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${_rows.length}${_hasMore ? '+' : ''} wastage adjustments loaded',
                      style: const TextStyle(
                        color: Color(0xFF99A69B),
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Expanded(
                    child: ListView.separated(
                      itemCount: _rows.length + (_hasMore ? 1 : 0),
                      separatorBuilder: (_, _) => const SizedBox(height: 7),
                      itemBuilder: (context, index) {
                        if (index == _rows.length) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Center(
                              child: _loadingMore
                                  ? const CircularProgressIndicator()
                                  : OutlinedButton.icon(
                                      onPressed: _loadMore,
                                      icon: const Icon(Icons.expand_more),
                                      label: const Text(
                                        'Load older adjustments',
                                      ),
                                    ),
                            ),
                          );
                        }
                        final row = _rows[index];
                        final reason = row['reason'] as String? ?? 'other';
                        final received = reason == 'supplier_purchase';
                        return Card(
                          margin: EdgeInsets.zero,
                          color: PosPalette.of(context).panel,
                          child: ExpansionTile(
                            leading: Icon(
                              _reasonIcon(reason),
                              color: Colors.orangeAccent,
                            ),
                            title: Text(
                              row['item_name'] as String? ?? 'Menu item',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              '${_reason(reason)} · ${received ? '+' : '−'}${row['quantity']}  •  ${_date(row['created_at'])}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: Text(
                              '${row['stock_before']} → ${row['stock_after']}',
                              style: const TextStyle(
                                color: AppTheme.posGreen,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            childrenPadding: const EdgeInsets.fromLTRB(
                              60,
                              0,
                              16,
                              14,
                            ),
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  (row['note'] as String? ?? '').trim().isEmpty
                                      ? 'No additional note was entered.'
                                      : row['note'] as String,
                                  style: const TextStyle(
                                    color: Color(0xFFBAC5BC),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '${received ? 'Received' : 'Removed'} ${row['quantity']} unit(s) · ${row['stock_before']} before → ${row['stock_after']} after',
                                  style: const TextStyle(
                                    color: Color(0xFF99A69B),
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Colors.orangeAccent),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
