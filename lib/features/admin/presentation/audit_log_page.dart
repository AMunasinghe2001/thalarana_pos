import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/clearable_search_field.dart';
import '../../../core/presentation/business_time.dart';
import '../../accounts/data/business_report.dart';
import '../../accounts/presentation/business_date_controls.dart';

enum _AuditFilter {
  all(null, 'All events'),
  stock('stock_adjusted', 'Adjustments & wastage'),
  shifts('cash_shift', 'Cash shifts'),
  drawer('cash_drawer_movement', 'Cash movements'),
  suppliers('supplier_payment', 'Supplier payments'),
  voids('bill_voided', 'Voided bills');

  const _AuditFilter(this.query, this.label);
  final String? query;
  final String label;
}

Map<String, dynamic> auditLogPageParams({
  required ReportRange range,
  String? category,
  String search = '',
  Map<String, dynamic>? before,
}) => {
  'p_start': BusinessDate.iso(range.start),
  'p_end': BusinessDate.iso(range.end),
  'p_category': category,
  'p_search': search.trim(),
  'p_limit': 101,
  'p_before_event_at': before?['event_at'],
  'p_before_event_type': before?['event_type'],
  'p_before_id': before?['id'],
};

class AuditLogPage extends StatefulWidget {
  const AuditLogPage({
    super.key,
    this.client,
    this.embedded = false,
    this.navigation,
    this.stockOnly = false,
  });
  final SupabaseClient? client;
  final bool embedded;
  final Widget? navigation;
  final bool stockOnly;

  @override
  State<AuditLogPage> createState() => AuditLogPageState();
}

class AuditLogPageState extends State<AuditLogPage>
    with WidgetsBindingObserver {
  late final SupabaseClient _client;
  late final AppAutoRefresh _autoRefresh;
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _events = const [];
  bool _loading = true;
  bool _hasLoaded = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  _AuditFilter _filter = _AuditFilter.all;
  bool _stockAdjustmentsOnly = false;
  ReportPeriod _period = ReportPeriod.day;
  late ReportRange _range;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _filter = widget.stockOnly ? _AuditFilter.stock : _AuditFilter.all;
    _stockAdjustmentsOnly = widget.stockOnly;
    _range = ReportRange.forPeriod(ReportPeriod.day, BusinessDate.today());
    _client = widget.client ?? Supabase.instance.client;
    _autoRefresh = AppAutoRefresh(
      areas: {
        AppDataArea.orders,
        AppDataArea.menu,
        AppDataArea.accounts,
        AppDataArea.suppliers,
        AppDataArea.shifts,
      },
      refresh: _load,
      canRefresh: () => mounted,
      canPoll: () => mounted && !_loading,
    );
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _autoRefresh.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      // Keep the current timeline visible during background refreshes.
      _loading = !_hasLoaded;
      _loadingMore = false;
      _error = null;
    });
    try {
      final events = await _fetchPage();
      if (mounted && request == _request) {
        setState(() {
          _hasMore = events.length > 100;
          _events = events.take(100).toList(growable: false);
          _hasLoaded = true;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted && request == _request) {
        setState(() {
          if (!_hasLoaded) {
            _events = const [];
            _hasMore = false;
          }
          _error = _message(error);
        });
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<List<Map<String, dynamic>>> _fetchPage({
    Map<String, dynamic>? before,
  }) async {
    final result = await _client.rpc(
      'get_business_audit_log_page',
      params: auditLogPageParams(
        range: _range,
        category: _filter.query,
        search: _search.text,
        before: before,
      ),
    );
    return (result as List).cast<Map<String, dynamic>>();
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _events.isEmpty) return;
    final request = _request;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final events = await _fetchPage(before: _events.last);
      if (mounted && request == _request) {
        setState(() {
          _hasMore = events.length > 100;
          _events = [..._events, ...events.take(100)];
        });
      }
    } catch (error) {
      if (mounted && request == _request) {
        setState(() => _error = _message(error));
      }
    } finally {
      if (mounted && request == _request) {
        setState(() => _loadingMore = false);
      }
    }
  }

  Future<void> refresh() => _load();

  Future<void> setSearch(String value) {
    _debounce?.cancel();
    setState(() {
      _filter = _AuditFilter.values.firstWhere(
        (filter) => filter.query == value,
        orElse: () => _AuditFilter.all,
      );
      _stockAdjustmentsOnly = value == 'stock_adjusted';
      _search.clear();
    });
    return _load();
  }

  String _message(Object error) {
    if (error is PostgrestException &&
        (error.code == 'PGRST202' || error.code == '42883')) {
      return 'Audit log paging setup is missing. Apply supabase/audit_log_paged.sql in Supabase.';
    }
    if (error is PostgrestException && error.code == '42501') {
      return 'Audit log access is denied. Check the staff SELECT policies.';
    }
    return 'Could not load the audit log. Check the connection and retry.';
  }

  void _searchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _load);
  }

  String _date(Object? value) {
    if (value is! String) return 'Time unavailable';
    return sriLankaDateTime(DateTime.parse(value).toUtc());
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              leading: IconButton(
                tooltip: 'Back to Admin',
                onPressed: () => Navigator.maybePop(context),
                icon: const Icon(Icons.arrow_back),
              ),
              title: const Text('ADMIN · AUDIT LOG'),
              actions: [
                IconButton(
                  tooltip: 'Refresh audit log',
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: widget.embedded ? 16 : 20,
            vertical: widget.embedded ? 12 : 20,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.navigation != null) ...[
                widget.navigation!,
                const SizedBox(height: 18),
              ],
              Text(
                _stockAdjustmentsOnly
                    ? 'Stock adjustments & wastage'
                    : 'Business audit log',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                _stockAdjustmentsOnly
                    ? 'All manually removed stock: damaged, expired, lost or other wastage.'
                    : 'Bills, stock, pricing, shifts, drawer movements and supplier payments.',
                style: TextStyle(color: PosPalette.of(context).muted),
              ),
              const SizedBox(height: 14),
              BusinessDateControls(
                period: _period,
                range: _range,
                onChanged: (period, range) {
                  setState(() {
                    _period = period;
                    _range = range;
                  });
                  _load();
                },
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _AuditFilter.values
                    .map(
                      (filter) => FilterChip(
                        label: Text(filter.label),
                        selected: _filter == filter,
                        onSelected: (_) {
                          setState(() {
                            _filter = filter;
                            _stockAdjustmentsOnly =
                                filter == _AuditFilter.stock;
                          });
                          _load();
                        },
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 10),
              ClearableSearchField(
                controller: _search,
                onChanged: _searchChanged,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search reason, item or audit event',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${_events.length} events loaded${_hasMore ? ' · More available' : ''}',
                style: TextStyle(color: PosPalette.of(context).muted),
              ),
              if (_error != null && _events.isNotEmpty)
                Text(
                  _error!,
                  style: const TextStyle(color: Colors.orangeAccent),
                ),
              const SizedBox(height: 8),
              Expanded(
                child: _loading && !_hasLoaded
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null && _events.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
                            TextButton.icon(
                              onPressed: _load,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      )
                    : _events.isEmpty
                    ? const Center(child: Text('No audit events found.'))
                    : ListView.separated(
                        itemCount: _events.length + (_hasMore ? 1 : 0),
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) => index < _events.length
                            ? _eventCard(_events[index])
                            : Center(
                                child: TextButton.icon(
                                  onPressed: _loadingMore ? null : _loadMore,
                                  icon: _loadingMore
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.expand_more),
                                  label: const Text('Load older events'),
                                ),
                              ),
                      ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _eventCard(Map<String, dynamic> event) {
    final type = event['event_type'] as String? ?? 'event';
    final details = (event['details'] as Map?)?.cast<String, dynamic>() ?? {};
    final stockReceived =
        type == 'stock_adjusted' && details['reason'] == 'supplier_purchase';
    final rawTitle = event['title'] as String? ?? 'Audit event';
    // All filters deliberately use the same compact layout as the stock
    // adjustment view: heading, one useful detail line and the time below.
    // This keeps the All events timeline easy to scan without losing detail.
    final title = _eventTitle(type, rawTitle, details, stockReceived);
    final String subtitle = switch (type) {
      'bill_voided' => [
        'Reason: ${details['reason'] ?? 'Not provided'}',
        if (details['tracked_stock_restocked'] == true)
          'Returned to stock: ${((details['restocked_stock'] as List?) ?? const []).map((row) => '${(row as Map)['item_name']} ×${row['quantity']}').join(', ')}'
        else
          'No tracked stock was returned',
      ].join(' · '),
      'price_changed' =>
        'Rs. ${details['old_price']} → Rs. ${details['new_price']}',
      'stock_adjusted' =>
        '${_stockReason(details['reason'])} · ${details['reason'] == 'supplier_purchase' ? '+' : '−'}${details['quantity'] ?? '?'} · ${details['stock_before']} → ${details['stock_after']}${(details['note'] as String?)?.isNotEmpty == true ? ' · ${details['note']}' : ''}',
      'bill_corrected' => 'Previous receipt retained for review',
      'unpaid_bill_corrected' =>
        'Changed from Unpaid bills · Rs. ${details['old_total']} → Rs. ${details['new_total']}\nBefore: ${_unpaidItems(details['previous_state'])}\nAfter: ${_unpaidItems(details['updated_state'])}',
      'cash_shift_opened' =>
        'Opening cash: ${_money(details['opening_cash_cents'])}',
      'cash_shift_closed' =>
        'Expected: ${_money(details['expected_cash_cents'])} · Actual: ${_money(details['actual_cash_cents'])} · Over / (short): ${_money(details['variance_cents'])}',
      'cash_drawer_movement' =>
        '${details['movement_type'] == 'paid_in' ? 'Paid in' : 'Paid out'}: ${_money(details['amount_cents'])} · ${details['reason'] ?? ''}',
      'supplier_payment' =>
        '${details['supplier_name'] ?? 'Supplier'} · Purchase #${details['purchase_number'] ?? '?'} · ${_money(details['amount_cents'])} · ${details['payment_method'] ?? ''}${(details['note'] as String?)?.isNotEmpty == true ? ' · ${details['note']}' : ''}',
      _ => '',
    };
    final icon = _eventIcon(type, details);
    final color = _eventColor(type, stockReceived, details);
    final eventTime = _date(event['event_at']);
    final primaryLine = _eventPrimaryLine(type, details, subtitle, eventTime);
    final noteLine = _eventNoteLine(type, details);
    final trailingValue = _eventTrailingValue(type, details);
    return Card(
      color: PosPalette.of(context).panel,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: PosPalette.of(context).border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (primaryLine.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(primaryLine),
                  ],
                  if (noteLine.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      noteLine,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF99A69B),
                      ),
                    ),
                  ],
                  if (event['actor_id'] != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${_date(event['event_at'])}${event['actor_id'] == null ? '' : ' · Staff ${event['actor_id']}'}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF99A69B),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailingValue.isNotEmpty) ...[
              const SizedBox(width: 16),
              Text(
                trailingValue,
                textAlign: TextAlign.right,
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _eventTitle(
    String type,
    String rawTitle,
    Map<String, dynamic> details,
    bool stockReceived,
  ) {
    if (type == 'stock_adjusted') {
      if (stockReceived) {
        return rawTitle.replaceFirst(' stock adjusted', ' stock received');
      }
      return rawTitle.replaceFirst(' stock adjusted', '');
    }
    return switch (type) {
      'bill_voided' => 'Bill voided',
      'price_changed' => 'Price updated',
      'bill_corrected' => 'Bill corrected',
      'unpaid_bill_corrected' => 'Unpaid bill corrected',
      'cash_shift_opened' => 'Cash shift opened',
      'cash_shift_closed' => 'Cash shift closed',
      'cash_drawer_movement' =>
        details['movement_type'] == 'paid_in'
            ? 'Cash paid in'
            : 'Cash paid out',
      _ => rawTitle,
    };
  }

  IconData _eventIcon(String type, Map<String, dynamic> details) {
    if (type == 'stock_adjusted') {
      return switch (details['reason']) {
        'damaged' => Icons.broken_image_outlined,
        'expired' => Icons.event_busy_outlined,
        'lost' => Icons.person_search_outlined,
        'other' => Icons.more_horiz_rounded,
        'supplier_purchase' => Icons.inventory_2_outlined,
        'supplier_return' => Icons.assignment_return_outlined,
        _ => Icons.inventory_2_outlined,
      };
    }
    return switch (type) {
      'bill_voided' => Icons.block_outlined,
      'price_changed' => Icons.price_change_outlined,
      'bill_corrected' || 'unpaid_bill_corrected' => Icons.edit_note_outlined,
      'cash_shift_opened' => Icons.lock_open_outlined,
      'cash_shift_closed' => Icons.lock_outline,
      'cash_drawer_movement' => Icons.point_of_sale_outlined,
      'supplier_payment' => Icons.storefront_outlined,
      _ => Icons.history,
    };
  }

  String _compactSubtitle(
    String type,
    Map<String, dynamic> details,
    String fallback,
  ) => switch (type) {
    'bill_voided' =>
      'Reason: ${details['reason'] ?? 'Not provided'}${details['tracked_stock_restocked'] == true ? ' - tracked stock returned' : ''}',
    'price_changed' =>
      'Rs. ${details['old_price'] ?? '?'} -> Rs. ${details['new_price'] ?? '?'}',
    'bill_corrected' => 'Previous receipt retained for review',
    'unpaid_bill_corrected' =>
      'Rs. ${details['old_total'] ?? '?'} -> Rs. ${details['new_total'] ?? '?'}',
    'cash_shift_opened' =>
      'Opening cash: ${_money(details['opening_cash_cents'])}',
    'cash_shift_closed' =>
      'Expected ${_money(details['expected_cash_cents'])} - Actual ${_money(details['actual_cash_cents'])} - Variance ${_money(details['variance_cents'])}',
    'cash_drawer_movement' =>
      '${details['movement_type'] == 'paid_in' ? 'Paid in' : 'Paid out'}: ${_money(details['amount_cents'])}${(details['reason'] as String?)?.isNotEmpty == true ? ' - ${details['reason']}' : ''}',
    'supplier_payment' =>
      '${details['supplier_name'] ?? 'Supplier'} - Purchase #${details['purchase_number'] ?? '?'} - ${_money(details['amount_cents'])}${(details['payment_method'] as String?)?.isNotEmpty == true ? ' - ${details['payment_method']}' : ''}',
    _ => fallback,
  };

  String _eventPrimaryLine(
    String type,
    Map<String, dynamic> details,
    String fallback,
    String eventTime,
  ) {
    if (type == 'stock_adjusted') {
      final sign = details['reason'] == 'supplier_purchase' ? '+' : '-';
      return '${_stockReason(details['reason'])} · $sign${details['quantity'] ?? '?'} · $eventTime';
    }
    return '${_compactSubtitle(type, details, fallback)} · $eventTime';
  }

  String _eventNoteLine(String type, Map<String, dynamic> details) {
    if (type == 'stock_adjusted') {
      return (details['note'] as String?)?.trim() ?? '';
    }
    if (type == 'bill_voided' && details['tracked_stock_restocked'] == true) {
      return 'Tracked stock returned to inventory';
    }
    return (details['note'] as String?)?.trim() ?? '';
  }

  String _eventTrailingValue(
    String type,
    Map<String, dynamic> details,
  ) => switch (type) {
    'stock_adjusted' =>
      '${details['stock_before'] ?? '?'} → ${details['stock_after'] ?? '?'}',
    'bill_voided' => _money(details['total_cents']),
    'price_changed' => 'Rs. ${details['new_price'] ?? '?'}',
    'cash_shift_opened' => _money(details['opening_cash_cents']),
    'cash_shift_closed' => _money(details['variance_cents']),
    'cash_drawer_movement' => _money(details['amount_cents']),
    'supplier_payment' => _money(details['amount_cents']),
    _ => '',
  };

  Color _eventColor(
    String type,
    bool stockReceived,
    Map<String, dynamic> details,
  ) {
    if (stockReceived || type == 'supplier_payment') return AppTheme.posGreen;
    if (type == 'stock_adjusted') {
      return switch (details['reason']) {
        'other' => AppTheme.posGreen,
        'expired' => Colors.amberAccent,
        'lost' => Colors.deepOrangeAccent,
        _ => Colors.orangeAccent,
      };
    }
    if (type == 'bill_voided') {
      return Colors.orangeAccent;
    }
    if (type == 'cash_drawer_movement' &&
        details['movement_type'] == 'paid_out') {
      return Colors.orangeAccent;
    }
    return AppTheme.posGreen;
  }

  String _stockReason(dynamic reason) => switch (reason) {
    'supplier_purchase' => 'Supplier purchase',
    'supplier_return' => 'Supplier return',
    'damaged' => 'Damaged',
    'expired' => 'Expired',
    'lost' => 'Lost / missing',
    _ => 'Stock adjustment',
  };

  String _money(Object? cents) =>
      'Rs. ${(((cents as num?)?.toInt() ?? 0) / 100).toStringAsFixed(2)}';

  String _unpaidItems(Object? snapshot) {
    if (snapshot is! Map) return 'Unavailable';
    final items = snapshot['display_items'];
    if (items is! List) return 'Unavailable';
    final lines = items
        .map((raw) {
          if (raw is! Map) return '?';
          return '${raw['name']} x${raw['quantity']}';
        })
        .join(', ');
    return '$lines · discount Rs. ${snapshot['discount_amount']}';
  }
}
