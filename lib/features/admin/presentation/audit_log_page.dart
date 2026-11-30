import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/presentation/business_time.dart';

enum _AuditFilter {
  all(null, 'All events'),
  stock('stock_adjusted', 'Adjustments & wastage'),
  shifts('cash_shift', 'Cash shifts'),
  drawer('cash_drawer_movement', 'Cash movements'),
  suppliers('supplier_payment', 'Supplier payments');

  const _AuditFilter(this.query, this.label);
  final String? query;
  final String label;
}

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
  _AuditFilter _filter = _AuditFilter.all;
  bool _stockAdjustmentsOnly = false;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _filter = widget.stockOnly ? _AuditFilter.stock : _AuditFilter.all;
    _stockAdjustmentsOnly = widget.stockOnly;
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
      _loading = !_hasLoaded;
      if (_events.isEmpty) _error = null;
    });
    try {
      final result = await _client.rpc(
        'get_business_audit_log',
        params: {
          'p_search': _stockAdjustmentsOnly && _search.text.trim().isNotEmpty
              ? _search.text.trim()
              : _filter.query ?? _search.text.trim(),
          'p_limit': 200,
        },
      );
      if (mounted && request == _request) {
        setState(() {
          final events = (result as List).cast<Map<String, dynamic>>();
          _events = _stockAdjustmentsOnly
              ? events
                    .where((event) {
                      final reason = (event['details'] as Map?)?['reason'];
                      return const {
                        'damaged',
                        'expired',
                        'lost',
                        'other',
                      }.contains(reason);
                    })
                    .toList(growable: false)
              : events;
          _hasLoaded = true;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted && request == _request && _events.isEmpty) {
        setState(() => _error = _message(error));
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> refresh() => _load();

  Future<void> setSearch(String value) {
    _debounce?.cancel();
    setState(() {
      _filter = value == 'stock_adjusted'
          ? _AuditFilter.stock
          : _AuditFilter.all;
      _stockAdjustmentsOnly = value == 'stock_adjusted';
      _search.clear();
    });
    return _load();
  }

  String _message(Object error) {
    if (error is PostgrestException &&
        (error.code == 'PGRST202' || error.code == '42883')) {
      return 'Audit log setup is missing. Apply supabase/void_orders_audit.sql in Supabase.';
    }
    if (error is PostgrestException && error.code == '42501') {
      return 'Audit log access is denied. Check the staff SELECT policies.';
    }
    return 'Could not load the audit log. Check the connection and retry.';
  }

  void _searchChanged(String _) {
    if (_filter != _AuditFilter.all && !_stockAdjustmentsOnly) {
      setState(() => _filter = _AuditFilter.all);
    }
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _load);
  }

  String _date(Object? value) {
    if (value is! String) return 'Time unavailable';
    return sriLankaDateTime(DateTime.parse(value).toUtc());
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.pos,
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
          padding: EdgeInsets.all(widget.embedded ? 0 : 20),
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
              const SizedBox(height: 5),
              Text(
                _stockAdjustmentsOnly
                    ? 'All manually removed stock: damaged, expired, lost or other wastage.'
                    : 'Bills, stock, pricing, shifts, drawer movements and supplier payments.',
                style: TextStyle(color: Color(0xFF99A69B)),
              ),
              const SizedBox(height: 18),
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
              TextField(
                controller: _search,
                onChanged: _searchChanged,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search reason, item or audit event',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${_events.length} recent events',
                style: const TextStyle(color: Color(0xFF99A69B)),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _loading && _events.isEmpty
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
                        itemCount: _events.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) => _stockAdjustmentsOnly
                            ? _wastageCard(_events[index])
                            : _eventCard(_events[index]),
                      ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _wastageCard(Map<String, dynamic> event) {
    final details =
        (event['details'] as Map?)?.cast<String, dynamic>() ?? const {};
    final reason = details['reason']?.toString() ?? 'other';
    final quantity = (details['quantity'] as num?)?.toInt() ?? 0;
    final before = details['stock_before'] ?? '-';
    final after = details['stock_after'] ?? '-';
    final color = switch (reason) {
      'damaged' => Colors.orangeAccent,
      'expired' => Colors.amberAccent,
      'lost' => Colors.deepOrangeAccent,
      _ => AppTheme.posGreen,
    };
    final icon = switch (reason) {
      'damaged' => Icons.broken_image_outlined,
      'expired' => Icons.event_busy_outlined,
      'lost' => Icons.search_off_outlined,
      _ => Icons.more_horiz,
    };
    return Card(
      margin: EdgeInsets.zero,
      color: const Color(0xFF19211C),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (event['title'] as String? ?? 'Stock adjustment')
                        .replaceFirst(' stock adjusted', ''),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${_stockReason(reason)} · −$quantity · ${_date(event['event_at'])}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFBAC5BC),
                    ),
                  ),
                  if ((details['note'] as String?)?.trim().isNotEmpty == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        details['note'] as String,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF99A69B),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Text(
              '$before → $after',
              style: const TextStyle(
                color: AppTheme.posGreen,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _eventCard(Map<String, dynamic> event) {
    final type = event['event_type'] as String? ?? 'event';
    final details = (event['details'] as Map?)?.cast<String, dynamic>() ?? {};
    final stockReceived =
        type == 'stock_adjusted' && details['reason'] == 'supplier_purchase';
    final rawTitle = event['title'] as String? ?? 'Audit event';
    final title = stockReceived
        ? rawTitle.replaceFirst(' stock adjusted', ' stock received')
        : rawTitle;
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
    final icon = switch (type) {
      'bill_voided' => Icons.block_outlined,
      'price_changed' => Icons.price_change_outlined,
      'stock_adjusted' => Icons.inventory_2_outlined,
      'bill_corrected' => Icons.edit_note_outlined,
      'unpaid_bill_corrected' => Icons.edit_note_outlined,
      'cash_shift_opened' => Icons.lock_open_outlined,
      'cash_shift_closed' => Icons.lock_outline,
      'cash_drawer_movement' => Icons.point_of_sale_outlined,
      'supplier_payment' => Icons.storefront_outlined,
      _ => Icons.history,
    };
    final color = stockReceived
        ? AppTheme.posGreen
        : type == 'bill_voided' || type == 'stock_adjusted'
        ? Colors.orangeAccent
        : AppTheme.posGreen;
    return Card(
      color: AppTheme.posPanel,
      elevation: 0,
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
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(subtitle),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    '${_date(event['event_at'])}${event['actor_id'] == null ? '' : ' · Staff ${event['actor_id']}'}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF99A69B),
                    ),
                  ),
                ],
              ),
            ),
            if (type == 'bill_voided')
              Text(
                'Rs. ${(((details['total_cents'] as num?)?.toInt() ?? 0) / 100).toStringAsFixed(2)}',
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
          ],
        ),
      ),
    );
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
