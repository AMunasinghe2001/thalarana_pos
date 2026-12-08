import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cents_input_formatter.dart';
import '../../../core/widgets/pos_date_picker.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../../core/widgets/pos_select_field.dart';
import '../data/business_report.dart';
import 'business_date_controls.dart';
import '../../admin/presentation/admin_dashboard.dart';

class WalletPage extends StatefulWidget {
  const WalletPage({super.key, this.navigation});
  final Widget? navigation;

  @override
  State<WalletPage> createState() => WalletPageState();
}

class WalletPageState extends State<WalletPage> {
  final _client = Supabase.instance.client;
  List<Map<String, dynamic>> _entries = const [];
  int _balance = 0;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  bool _errorCanRetry = true;
  String _filter = 'all';
  AdminDatePreset _datePreset = AdminDatePreset.day;
  DateTimeRange? _dateRange = DateTimeRange(
    start: BusinessDate.today(),
    end: BusinessDate.today(),
  );

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh({bool force = false}) async {
    if (_saving && !force) return;
    setState(() {
      _loading = true;
      _error = null;
      _errorCanRetry = true;
    });
    try {
      final entries = await _client
          .from('wallet_entries')
          .select()
          .order('created_at', ascending: false)
          .limit(500);
      final balance = await _client.rpc('wallet_balance_cents');
      if (!mounted) return;
      setState(() {
        _entries = (entries as List)
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList(growable: false);
        _balance = (balance as num).toInt();
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _prepareCash() async {
    final selected = await showPosDatePicker(
      context: context,
      initialDate: _dateRange?.end ?? BusinessDate.today(),
      firstDate: DateTime(2000),
      lastDate: BusinessDate.today(),
      helpText: 'Choose the day for cash income',
    );
    if (!mounted || selected == null) return;
    await _run(
      () => _client.rpc(
        'prepare_wallet_cash_summary',
        params: {'p_date': BusinessDate.iso(selected)},
      ),
      cashSummaryDate: selected,
    );
  }

  Future<void> _topUp() async {
    final data = await showPosDialog<_TopUpData>(
      context: context,
      builder: (_) => const _TopUpDialog(),
    );
    if (!mounted || data == null) return;
    await _run(
      () => _client.rpc(
        'add_wallet_owner_top_up',
        params: {
          'p_amount_cents': data.cents,
          'p_source': data.source,
          'p_date': BusinessDate.iso(data.date),
          'p_note': data.note,
        },
      ),
    );
  }

  Future<void> _review(String id, bool accept) => _run(
    () => _client.rpc(
      'review_wallet_entry',
      params: {'p_id': id, 'p_accept': accept},
    ),
  );

  Future<void> _run(
    Future<dynamic> Function() action, {
    DateTime? cashSummaryDate,
  }) async {
    setState(() {
      _saving = true;
      _error = null;
      _errorCanRetry = true;
    });
    try {
      await action();
      await refresh(force: true);
    } catch (error) {
      if (mounted) {
        final noCashSales =
            cashSummaryDate != null &&
            error is PostgrestException &&
            error.code == 'P0001' &&
            error.message.toLowerCase().contains('no cash sales found');
        setState(() {
          _error = noCashSales
              ? 'No completed cash sales were found for ${BusinessDate.iso(cashSummaryDate)}. Nothing was added to the Wallet.'
              : error.toString();
          _errorCanRetry = !noCashSales;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static String _money(Object? value) {
    final cents = (value as num?)?.toInt() ?? 0;
    return 'Rs. ${(cents ~/ 100).toString()}.${(cents % 100).toString().padLeft(2, '0')}';
  }

  bool _isInSelectedDateRange(Map<String, dynamic> entry) {
    final range = _dateRange;
    if (range == null) return true;
    final rawDate = entry['event_date']?.toString();
    final date = rawDate == null ? null : DateTime.tryParse(rawDate);
    if (date == null) return false;
    final day = BusinessDate.date(date);
    return !day.isBefore(range.start) && !day.isAfter(range.end);
  }

  List<Map<String, dynamic>> get _dateFilteredEntries =>
      _entries.where(_isInSelectedDateRange).toList(growable: false);

  List<Map<String, dynamic>> get _visibleEntries => _dateFilteredEntries
      .where((entry) => _filter == 'all' || entry['status'] == _filter)
      .toList(growable: false);

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    final pending = _dateFilteredEntries
        .where((entry) => entry['status'] == 'pending')
        .length;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.navigation != null) ...[
            widget.navigation!,
            const SizedBox(height: 18),
          ],
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Wallet',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Review business inflows and expenses before updating the wallet balance.',
                      style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Filter wallet activity',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          AdminDateFilterBar(
            preset: _datePreset,
            range: _dateRange,
            showAllDates: true,
            showLastSeven: true,
            lastDate: BusinessDate.today(),
            dateFieldLabel: 'wallet entry date',
            onChanged: (preset, range) => setState(() {
              _datePreset = preset;
              _dateRange = range;
            }),
          ),
          const SizedBox(height: 6),
          Text(
            'The date filter changes the activity list and pending count. Wallet balance remains the current accepted total.',
            style: TextStyle(color: palette.muted, fontSize: 11),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _SummaryCard(
                label: 'Wallet balance',
                value: _money(_balance),
                color: palette.accent,
                icon: Icons.account_balance_wallet_outlined,
              ),
              _SummaryCard(
                label: 'Awaiting review',
                value: '$pending entries',
                color: Colors.orange.shade700,
                icon: Icons.pending_actions_outlined,
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Wallet actions',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: _saving ? null : _topUp,
                icon: const Icon(Icons.add),
                label: const Text('Owner top-up'),
              ),
              OutlinedButton.icon(
                onPressed: _saving ? null : _prepareCash,
                icon: const Icon(Icons.today_outlined),
                label: const Text('Prepare daily cash income'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'This creates a Pending entry from completed cash sales on one date. The balance changes only after you accept it.',
            style: TextStyle(color: palette.muted, fontSize: 11),
          ),
          const SizedBox(height: 12),
          PosSelectField<String>(
            label: 'Entry status',
            value: _filter,
            options: const [
              PosSelectOption('all', 'All entries', Icons.list_alt_outlined),
              PosSelectOption('pending', 'Pending', Icons.schedule_outlined),
              PosSelectOption(
                'accepted',
                'Accepted',
                Icons.check_circle_outline,
              ),
              PosSelectOption('rejected', 'Rejected', Icons.cancel_outlined),
            ],
            onChanged: (value) => setState(() => _filter = value),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            DashboardPanel(
              child: Row(
                children: [
                  Icon(
                    _errorCanRetry
                        ? Icons.error_outline
                        : Icons.info_outline_rounded,
                    color: Colors.deepOrange,
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_error!)),
                  TextButton(
                    onPressed: _errorCanRetry
                        ? refresh
                        : () => setState(() => _error = null),
                    child: Text(_errorCanRetry ? 'Retry' : 'Dismiss'),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          DashboardPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.receipt_long_outlined,
                      color: AppTheme.posGreen,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Wallet activity',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text('${_visibleEntries.length} entries'),
                  ],
                ),
                const SizedBox(height: 10),
                if (_loading)
                  const SizedBox(
                    height: 130,
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_visibleEntries.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 30),
                    child: Center(
                      child: Text('No wallet entries for this filter.'),
                    ),
                  )
                else
                  for (final entry in _visibleEntries)
                    _WalletEntryTile(
                      entry: entry,
                      saving: _saving,
                      onAccept: () => _review(entry['id'] as String, true),
                      onReject: () => _review(entry['id'] as String, false),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });
  final String label, value;
  final Color color;
  final IconData icon;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 230,
    child: DashboardPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 12),
          Text(
            label,
            style: const TextStyle(color: Color(0xFF99A69B), fontSize: 12),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    ),
  );
}

class _WalletEntryTile extends StatelessWidget {
  const _WalletEntryTile({
    required this.entry,
    required this.saving,
    required this.onAccept,
    required this.onReject,
  });
  final Map<String, dynamic> entry;
  final bool saving;
  final VoidCallback onAccept, onReject;
  @override
  Widget build(BuildContext context) {
    final status = entry['status'] as String;
    final type = entry['entry_type'] as String;
    final color = status == 'accepted'
        ? Colors.green
        : status == 'rejected'
        ? Colors.red
        : Colors.orange.shade800;
    final date = DateTime.tryParse(entry['event_date']?.toString() ?? '');
    final title = entry['title']?.toString() ?? 'Wallet entry';
    final reference = entry['reference']?.toString() ?? '';
    final note = entry['note']?.toString() ?? '';
    final createdAt = DateTime.tryParse(
      entry['created_at']?.toString() ?? '',
    )?.toLocal();
    final timeLabel = createdAt == null
        ? ''
        : '${createdAt.hour.toString().padLeft(2, '0')}:${createdAt.minute.toString().padLeft(2, '0')}';
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  type == 'inflow'
                      ? Icons.south_west_rounded
                      : Icons.north_east_rounded,
                  color: type == 'inflow' ? Colors.green : Colors.red,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          if (reference.isNotEmpty) reference,
                          if (date != null)
                            '${BusinessDate.iso(date)}${timeLabel.isEmpty ? '' : ' Â· $timeLabel'}',
                        ].join(' Â· '),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF52675A),
                        ),
                      ),
                      if (note.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            note,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF99A69B),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _WalletPageMoney.format(entry['amount_cents']),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: type == 'inflow'
                            ? Colors.green.shade800
                            : Colors.red.shade700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      status[0].toUpperCase() + status.substring(1),
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (status == 'pending') ...[
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: saving ? null : onReject,
                    icon: const Icon(Icons.close, size: 18),
                    label: const Text('Reject'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red,
                      side: const BorderSide(color: Colors.redAccent),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: saving ? null : onAccept,
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Accept'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _WalletPageMoney {
  static String format(Object? value) {
    final cents = (value as num?)?.toInt() ?? 0;
    return 'Rs. ${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
  }
}

class _TopUpData {
  const _TopUpData(this.cents, this.source, this.date, this.note);
  final int cents;
  final String source, note;
  final DateTime date;
}

class _TopUpDialog extends StatefulWidget {
  const _TopUpDialog();
  @override
  State<_TopUpDialog> createState() => _TopUpDialogState();
}

class _TopUpDialogState extends State<_TopUpDialog> {
  final _amount = TextEditingController(text: '0.00');
  final _note = TextEditingController();
  final _form = GlobalKey<FormState>();
  String _source = 'owner capital';
  DateTime _date = BusinessDate.today();
  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  int? get _cents => int.tryParse(_amount.text.replaceAll(RegExp(r'\D'), ''));
  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;
    final availableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    return AlertDialog(
      titlePadding: EdgeInsets.fromLTRB(24, compact ? 16 : 24, 24, 0),
      contentPadding: EdgeInsets.fromLTRB(
        24,
        compact ? 10 : 20,
        24,
        compact ? 4 : 12,
      ),
      actionsPadding: EdgeInsets.fromLTRB(
        24,
        compact ? 4 : 8,
        24,
        compact ? 12 : 24,
      ),
      title: PosDialogHeader(
        icon: Icons.add_card_outlined,
        title: 'Owner top-up',
        subtitle: 'Record funds added to the business',
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: compact ? 380 : 420,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: (availableHeight - 220).clamp(
              80.0,
              MediaQuery.sizeOf(context).height * .62,
            ),
          ),
          child: Form(
            key: _form,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!compact) const SizedBox(height: 14),
                  TextFormField(
                    controller: _amount,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [CentsInputFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'Amount (Rs.)',
                    ),
                    validator: (_) =>
                        (_cents ?? 0) <= 0 ? 'Enter a positive amount' : null,
                  ),
                  const SizedBox(height: 10),
                  PosSelectField<String>(
                    label: 'Source',
                    value: _source,
                    options: const [
                      PosSelectOption(
                        'owner capital',
                        'Owner capital',
                        Icons.person_outline,
                      ),
                      PosSelectOption('cash', 'Cash', Icons.payments_outlined),
                      PosSelectOption(
                        'bank',
                        'Bank transfer',
                        Icons.account_balance_outlined,
                      ),
                    ],
                    onChanged: (value) => setState(() => _source = value),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final value = await showPosDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(2000),
                        lastDate: BusinessDate.today(),
                      );
                      if (mounted && value != null) {
                        setState(() => _date = BusinessDate.date(value));
                      }
                    },
                    icon: const Icon(Icons.calendar_month),
                    label: Text('Date · ${BusinessDate.iso(_date)}'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _note,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Note (optional)',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: () {
            if (_form.currentState!.validate()) {
              Navigator.pop(
                context,
                _TopUpData(_cents!, _source, _date, _note.text.trim()),
              );
            }
          },
          icon: const Icon(Icons.save_outlined),
          label: const Text('Save pending'),
        ),
      ],
    );
  }
}
