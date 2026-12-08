import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../../core/widgets/pos_select_field.dart';
import '../../pos/data/repositories/offline_order_store.dart';
import '../../printer/data/printer_service.dart';
import '../../printer/presentation/printer_setup_dialog.dart';
import '../data/business_report.dart';
import '../data/accounts_repository.dart';
import '../data/cashier_shift_repository.dart';
import 'business_date_controls.dart';

class CashDrawerPage extends StatefulWidget {
  const CashDrawerPage({
    super.key,
    this.repository,
    this.accountsRepository,
    this.offlineOrderStore,
    this.adminView = false,
    this.embedded = false,
    this.dialog = false,
    this.navigation,
  });
  final CashierShiftRepository? repository;
  final AccountsRepository? accountsRepository;
  final OfflineOrderStore? offlineOrderStore;

  /// Admins can inspect the tally and record cash movements. Cashiers only
  /// see the open/close actions and enter the amount being counted.
  final bool adminView;
  final bool embedded;
  final bool dialog;
  final Widget? navigation;

  @override
  State<CashDrawerPage> createState() => CashDrawerPageState();
}

class CashDrawerPageState extends State<CashDrawerPage> {
  late final CashierShiftRepository _repository =
      widget.repository ?? CashierShiftRepository(Supabase.instance.client);
  late final AccountsRepository _accountsRepository =
      widget.accountsRepository ?? AccountsRepository(_repository.client);
  late final PrinterService _printer = PrinterService();
  late final OfflineOrderStore _offlineOrders =
      widget.offlineOrderStore ?? OfflineOrderStore();
  late final AppAutoRefresh _autoRefresh;
  CashierShift? _shift;
  List<CashDrawerMovement> _movements = const [];
  List<CashierShift> _recentShifts = const [];
  int _movementLimit = 50, _shiftLimit = 20, _historyRequest = 0;
  ReportPeriod _historyPeriod = ReportPeriod.day;
  late ReportRange _historyRange = ReportRange.forPeriod(
    _historyPeriod,
    BusinessDate.today(),
  );
  bool _historyLoading = false;
  bool _historyLoaded = false;
  String? _historyError;
  int _pendingBills = 0;
  bool _loading = true, _busy = false;
  String? _error;
  (String, int, String, String?)? _pendingMovement;
  String? _pendingMovementRequestId;
  bool get _shiftUsedToday =>
      _shift != null &&
      !_shift!.isOpen &&
      BusinessDate.today(_shift!.openedAt) == BusinessDate.today();

  @override
  void initState() {
    super.initState();
    _autoRefresh = AppAutoRefresh(
      areas: {
        AppDataArea.shifts,
        AppDataArea.orders,
        AppDataArea.accounts,
        AppDataArea.suppliers,
      },
      refresh: () => _load(preserve: true),
      canRefresh: () => mounted,
      canPoll: () => mounted && !_loading && !_busy,
    );
    _load();
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    super.dispose();
  }

  Future<void> refresh() => _load();

  Future<void> _load({bool preserve = false}) async {
    if (!mounted) return;
    setState(() {
      _loading = !preserve;
      if (!preserve) _error = null;
    });
    try {
      final results = await Future.wait([
        _repository.current(),
        _offlineOrders.pending(),
      ]);
      if (!mounted) return;
      setState(() {
        _shift = results[0] as CashierShift?;
        _pendingBills = (results[1] as List).length;
        _error = null;
      });
      if (widget.adminView) await _loadHistory();
    } catch (error) {
      if (mounted) {
        setState(() {
          _shift = null;
          _error = shiftError(error);
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadHistory() async {
    final request = ++_historyRequest;
    setState(() => _historyLoading = true);
    try {
      final results = await Future.wait<Object>([
        _repository.movements(limit: _movementLimit, range: _historyRange),
        _repository.recentShifts(limit: _shiftLimit, range: _historyRange),
      ]);
      if (!mounted || request != _historyRequest) return;
      setState(() {
        _movements = results[0] as List<CashDrawerMovement>;
        _recentShifts = results[1] as List<CashierShift>;
        _historyLoaded = true;
        _historyError = null;
      });
    } catch (error) {
      if (mounted && request == _historyRequest) {
        setState(() => _historyError = shiftError(error));
      }
    } finally {
      if (mounted && request == _historyRequest) {
        setState(() => _historyLoading = false);
      }
    }
  }

  Future<void> _openShift(BuildContext pageContext) async {
    if (_shiftUsedToday) {
      _toast('Today\'s cash shift is closed. Open the next shift tomorrow.');
      return;
    }
    final cents = await _amountDialog(
      pageContext: pageContext,
      title: 'Open cash shift',
      message: 'Count the cash float placed in the drawer before service.',
      amountLabel: 'Opening cash (Rs.)',
      allowZero: true,
    );
    if (cents == null || !mounted) return;
    if (_pendingBills > 0) {
      _toast('Sync the $_pendingBills offline bill(s) before opening a shift.');
      return;
    }
    final saved = await _perform(() => _repository.open(cents));
    if (saved && widget.dialog && pageContext.mounted) {
      Navigator.of(pageContext).pop();
    }
  }

  Future<void> _closeShift(BuildContext pageContext) async {
    final cents = await _amountDialog(
      pageContext: pageContext,
      title: 'Close cash shift',
      message:
          'Expected cash in drawer: ${_money(_shift?.expectedCents ?? 0)}. '
          'Count the cash currently in the drawer. This saves the tally and variance.',
      amountLabel: 'Actual cash counted (Rs.)',
      allowZero: true,
    );
    if (cents == null || !mounted) return;
    if (_pendingBills > 0) {
      _toast(
        'Sync the $_pendingBills offline bill(s) before closing this shift.',
      );
      return;
    }
    final saved = await _perform(() async {
      await _repository.close(cents);
    });
    if (saved && widget.dialog && pageContext.mounted) {
      Navigator.of(pageContext).pop();
    }
  }

  Future<void> _movement(BuildContext pageContext, String type) async {
    List<FinanceCategory> categories;
    try {
      categories = (await _accountsRepository.fetchCategories(
        type == 'paid_in' ? 'income' : 'expense',
      )).where((category) => category.isActive).toList();
    } catch (error) {
      if (mounted) _toast(accountsError(error));
      return;
    }
    if (!mounted || !pageContext.mounted) return;
    final result = await _movementDialog(pageContext, type, categories);
    if (result == null || !mounted) return;
    final details = (type, result.$1, result.$2, result.$3);
    if (_pendingMovement != details) {
      _pendingMovement = details;
      _pendingMovementRequestId = const Uuid().v4();
    }
    final saved = await _perform(
      () => _repository.recordMovement(
        type: type,
        cents: result.$1,
        reason: result.$2,
        financeCategory: result.$3,
        requestId: _pendingMovementRequestId,
      ),
    );
    if (saved) {
      _pendingMovement = null;
      _pendingMovementRequestId = null;
    }
  }

  Future<bool> _perform(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (!widget.dialog) await _load(preserve: true);
      return true;
    } catch (error) {
      if (mounted) setState(() => _error = shiftError(error));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<int?> _amountDialog({
    required BuildContext pageContext,
    required String title,
    required String message,
    required String amountLabel,
    required bool allowZero,
  }) {
    final form = GlobalKey<FormState>();
    int? cents;
    return showPosDialog<int>(
      context: pageContext,
      barrierDismissible: true,
      builder: (dialogContext) {
        void submit() {
          final state = form.currentState;
          if (ModalRoute.of(dialogContext)?.isCurrent != true ||
              state == null ||
              !state.validate()) {
            return;
          }
          state.save();
          Navigator.pop(dialogContext, cents);
        }

        return AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 16,
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
          actionsPadding: const EdgeInsets.fromLTRB(24, 4, 24, 18),
          title: PosDialogHeader(
            icon: Icons.point_of_sale_outlined,
            title: title,
            subtitle: message,
            onClose: () => Navigator.pop(dialogContext),
          ),
          content: SizedBox(
            width: 400,
            child: Form(
              key: form,
              child: TextFormField(
                onSaved: (value) => cents = parseMoneyCents(value ?? ''),
                autofocus: true,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => submit(),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(labelText: amountLabel),
                validator: (value) {
                  final cents = parseMoneyCents(value ?? '');
                  if (cents == null || cents < (allowZero ? 0 : 1)) {
                    return 'Enter a valid amount';
                  }
                  return null;
                },
              ),
            ),
          ),
          actionsOverflowDirection: VerticalDirection.up,
          actionsOverflowAlignment: OverflowBarAlignment.end,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              style: TextButton.styleFrom(minimumSize: const Size(88, 44)),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: submit,
              style: FilledButton.styleFrom(minimumSize: const Size(126, 44)),
              child: const Text('Continue'),
            ),
          ],
        );
      },
    );
  }

  Future<(int, String, String?)?> _movementDialog(
    BuildContext pageContext,
    String type,
    List<FinanceCategory> categories,
  ) {
    final form = GlobalKey<FormState>();
    int? cents;
    String? reason;
    String mode = 'transfer';
    String? categoryId;
    bool categoryMissing = false;
    return showPosDialog<(int, String, String?)>(
      context: pageContext,
      barrierDismissible: true,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) {
          void submit() {
            final state = form.currentState;
            if (ModalRoute.of(dialogContext)?.isCurrent != true ||
                state == null ||
                !state.validate()) {
              return;
            }
            if (mode == 'accounts' && categoryId == null) {
              updateDialog(() => categoryMissing = true);
              return;
            }
            state.save();
            final selected = mode == 'accounts'
                ? categories.firstWhere((c) => c.id == categoryId).name
                : null;
            Navigator.pop(dialogContext, (cents!, reason!, selected));
          }

          return AlertDialog(
            title: PosDialogHeader(
              icon: type == 'paid_in'
                  ? Icons.add_circle_outline
                  : Icons.remove_circle_outline,
              title: type == 'paid_in' ? 'Cash paid in' : 'Cash paid out',
              subtitle: 'Record a drawer movement with a reason',
              onClose: () => Navigator.pop(dialogContext),
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Form(
                  key: form,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        type == 'paid_in'
                            ? 'Record cash added to the drawer outside of sales.'
                            : 'Record cash removed from the drawer.',
                      ),
                      const SizedBox(height: 16),
                      PosSelectField<String>(
                        label: 'Record as',
                        hint: 'Select how to record this movement',
                        value: mode,
                        options: [
                          const PosSelectOption(
                            'transfer',
                            'Cash transfer only',
                            Icons.swap_horiz_rounded,
                          ),
                          PosSelectOption(
                            'accounts',
                            type == 'paid_in'
                                ? 'Other income + cash in'
                                : 'Expense + cash out',
                            type == 'paid_in'
                                ? Icons.trending_up_rounded
                                : Icons.receipt_long_outlined,
                          ),
                        ],
                        onChanged: (value) => updateDialog(() {
                          mode = value;
                          categoryId = null;
                          categoryMissing = false;
                        }),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        mode == 'transfer'
                            ? 'For a float or bank transfer. Changes drawer cash only.'
                            : 'Creates one linked ${type == 'paid_in' ? 'income' : 'expense'} entry in Income & Expenses. Drawer cash changes once.',
                        style: TextStyle(
                          fontSize: 12,
                          color: PosPalette.of(context).muted,
                        ),
                      ),
                      if (mode == 'accounts') ...[
                        const SizedBox(height: 14),
                        PosSelectField<String>(
                          key: ValueKey('cash-category-$type'),
                          label: 'Category',
                          hint: 'Select a category',
                          value: categoryId,
                          options: [
                            for (final category in categories)
                              PosSelectOption(
                                category.id,
                                category.name,
                                Icons.category_outlined,
                              ),
                          ],
                          onChanged: categories.isEmpty
                              ? null
                              : (value) => updateDialog(() {
                                  categoryId = value;
                                  categoryMissing = false;
                                }),
                        ),
                        if (categoryMissing)
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Text(
                              'Select a category',
                              style: TextStyle(color: Colors.orangeAccent),
                            ),
                          ),
                        if (categories.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(
                              'Add an active category in Admin > Manage categories first.',
                              style: TextStyle(color: Colors.orangeAccent),
                            ),
                          ),
                      ],
                      const SizedBox(height: 14),
                      TextFormField(
                        onSaved: (value) =>
                            cents = parseMoneyCents(value ?? ''),
                        textInputAction: TextInputAction.next,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Amount (Rs.)',
                        ),
                        validator: (value) =>
                            (parseMoneyCents(value ?? '') ?? 0) <= 0
                            ? 'Enter a positive amount'
                            : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        onSaved: (value) => reason = value?.trim(),
                        maxLength: 120,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => submit(),
                        decoration: const InputDecoration(
                          labelText: 'Reason (required)',
                        ),
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Enter a reason for the audit trail'
                            : null,
                      ),
                      Text(
                        'For a supplier invoice, record the Cash payment in Suppliers > Pay. It automatically updates Supplier cash paid here; do not record it again as Cash paid out.',
                        style: TextStyle(
                          fontSize: 12,
                          color: PosPalette.of(context).muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actionsOverflowDirection: VerticalDirection.up,
            actionsOverflowAlignment: OverflowBarAlignment.end,
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(onPressed: submit, child: const Text('Record')),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openPhysicalDrawer() async {
    try {
      if (!await _printer.isConnected) {
        if (mounted) await showPrinterSetupDialog(context, _printer);
      }
      if (!await _printer.isConnected) return;
      await _printer.openCashDrawer();
      if (mounted) _toast('Cash drawer pulse sent to the connected printer.');
    } catch (error) {
      if (mounted) _toast('Could not open the physical drawer: $error');
    }
  }

  void _toast(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: Builder(
      builder: (pageContext) => widget.dialog
          ? _cashierDialog(pageContext)
          : Scaffold(
              appBar: widget.embedded
                  ? null
                  : AppBar(
                      title: const Text(
                        'CASH DRAWER',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                        ),
                      ),
                      actions: [
                        IconButton(
                          tooltip: 'Refresh shift',
                          onPressed: _loading ? null : () => _load(),
                          icon: const Icon(Icons.refresh),
                        ),
                      ],
                    ),
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1100),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Shift & cash drawer',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          widget.adminView
                              ? 'Review shift totals and cash movements, or record a counted open/close amount.'
                              : 'Enter the counted opening float to start service, then enter the drawer count when closing.',
                          style: TextStyle(color: PosPalette.of(context).muted),
                        ),
                        const SizedBox(height: 14),
                        if (widget.navigation != null) ...[
                          widget.navigation!,
                          const SizedBox(height: 16),
                        ],
                        if (_pendingBills > 0)
                          _notice(
                            '$_pendingBills offline bill(s) are waiting to sync. Sync them before opening or closing a shift so cash is counted in the right shift.',
                            Colors.orangeAccent,
                          ),
                        if (_error != null) _notice(_error!, Colors.redAccent),
                        if (_loading && _shift == null)
                          const Padding(
                            padding: EdgeInsets.all(56),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (_shift == null ||
                            (!_shift!.isOpen && !widget.adminView))
                          _closedPanel(pageContext)
                        else if (_shift!.isOpen)
                          _openPanel(_shift!, pageContext),
                        if (widget.adminView &&
                            _shift != null &&
                            !_shift!.isOpen) ...[
                          _closedSummary(_shift!),
                          const SizedBox(height: 14),
                          _closedPanel(pageContext),
                        ],
                        if (widget.adminView) ...[
                          const SizedBox(height: 20),
                          _history(),
                        ],
                        if (widget.adminView) ...[
                          const SizedBox(height: 20),
                          Text(
                            'Expected cash = opening float + cash sales + cash paid in − cash paid out − cash expenses − cash supplier payments.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: PosPalette.of(context).muted,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        if (widget.adminView)
                          Text(
                            'Only cash movements affect the drawer. Card and bank payments are excluded. Older manual expenses without a payment method are not included in cash calculations.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: PosPalette.of(context).muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    ),
  );

  Widget _cashierDialog(BuildContext pageContext) => Dialog(
    backgroundColor: PosPalette.of(pageContext).panel,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 520,
        maxHeight: MediaQuery.sizeOf(pageContext).height * .85,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            PosDialogHeader(
              icon: Icons.point_of_sale_rounded,
              title: 'Cash shift',
              subtitle: 'Opening float and drawer reconciliation',
              onClose: () => Navigator.of(pageContext).pop(),
            ),
            const SizedBox(height: 8),
            Text(
              _shift?.isOpen == true
                  ? 'Count the cash in the drawer when service ends.'
                  : _shiftUsedToday
                  ? 'Today\'s shift is closed. The next shift can open tomorrow.'
                  : 'Enter the counted opening cash to start service.',
              style: TextStyle(color: PosPalette.of(context).muted),
            ),
            const SizedBox(height: 20),
            if (_pendingBills > 0)
              _notice(
                'Sync $_pendingBills pending offline bill(s) before changing the shift.',
                Colors.orangeAccent,
              ),
            if (_error != null) _notice(_error!, Colors.redAccent),
            if (_loading && _shift == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_shift?.isOpen == true) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: PosPalette.of(context).accent.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Expanded(child: Text('Expected cash in drawer')),
                    Text(
                      _money(_shift!.expectedCents),
                      style: TextStyle(
                        color: PosPalette.of(context).accent,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _busy || _pendingBills > 0 || _error != null
                    ? null
                    : () => _closeShift(pageContext),
                icon: const Icon(Icons.lock_outline),
                label: const Text('Close shift · enter counted cash'),
              ),
            ] else if (!_shiftUsedToday)
              FilledButton.icon(
                onPressed: _busy || _pendingBills > 0 || _error != null
                    ? null
                    : () => _openShift(pageContext),
                icon: const Icon(Icons.lock_open),
                label: const Text('Open shift · enter opening cash'),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _closedPanel(BuildContext pageContext) => Card(
    child: Padding(
      padding: const EdgeInsets.all(26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.point_of_sale,
            color: PosPalette.of(context).accent,
            size: 34,
          ),
          const SizedBox(height: 12),
          const Text(
            'No shift is open',
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            _shiftUsedToday
                ? 'Today\'s shift is closed. Only one shift can be opened per Sri Lanka business day.'
                : widget.adminView
                ? 'Count the opening cash before starting service. Card and bank transactions are not part of the physical drawer.'
                : 'Enter the counted opening float to start taking orders.',
            style: TextStyle(color: PosPalette.of(context).muted),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (!_shiftUsedToday)
                FilledButton.icon(
                  onPressed: _busy || _pendingBills > 0 || _error != null
                      ? null
                      : () => _openShift(pageContext),
                  icon: const Icon(Icons.lock_open),
                  label: Text(_busy ? 'Saving…' : 'Open shift'),
                ),
              if (widget.adminView)
                OutlinedButton.icon(
                  onPressed: _openPhysicalDrawer,
                  icon: const Icon(Icons.point_of_sale),
                  label: const Text('Open physical drawer'),
                ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _openPanel(CashierShift shift, BuildContext pageContext) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Card(
        color: PosPalette.of(context).panel,
        surfaceTintColor: Colors.transparent,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: PosPalette.of(context).accent.withValues(alpha: .42),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.lock_open, color: PosPalette.of(context).accent),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'SHIFT IN PROGRESS',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  Text(
                    'Opened ${_dateTime(shift.openedAt)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: PosPalette.of(context).muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  if (widget.adminView)
                    _metric(
                      'Opening cash',
                      shift.openingCents,
                      Icons.savings_outlined,
                      Colors.lightBlueAccent,
                    ),
                  if (widget.adminView)
                    _metric(
                      'Cash sales',
                      shift.cashSalesCents,
                      Icons.payments_outlined,
                      PosPalette.of(context).accent,
                    ),
                  if (widget.adminView)
                    _metric(
                      'Cash paid in',
                      shift.paidInCents,
                      Icons.add_circle_outline,
                      PosPalette.of(context).accent,
                    ),
                  if (widget.adminView)
                    _metric(
                      'Cash paid out',
                      shift.paidOutCents,
                      Icons.remove_circle_outline,
                      Colors.orangeAccent,
                    ),
                  if (widget.adminView)
                    _metric(
                      'Cash expenses',
                      shift.expenseCashOutCents,
                      Icons.receipt_long_outlined,
                      Colors.orangeAccent,
                    ),
                  if (widget.adminView)
                    _metric(
                      'Supplier cash paid',
                      shift.supplierCashOutCents,
                      Icons.storefront_outlined,
                      Colors.orangeAccent,
                    ),
                ],
              ),
              if (widget.adminView) const SizedBox(height: 20),
              if (widget.adminView)
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: PosPalette.of(context).accent.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: PosPalette.of(
                        context,
                      ).accent.withValues(alpha: .35),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Expected cash in drawer',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Text(
                        _money(shift.expectedCents),
                        style: TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                          color: PosPalette.of(context).accent,
                        ),
                      ),
                    ],
                  ),
                ),
              if (widget.adminView) const SizedBox(height: 8),
              if (widget.adminView)
                Text(
                  '${shift.orderCount} cash sale(s) in this shift',
                  style: TextStyle(color: PosPalette.of(context).muted),
                ),
              if (widget.adminView) const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (widget.adminView)
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _movement(pageContext, 'paid_in'),
                      icon: const Icon(Icons.add),
                      label: const Text('Cash paid in'),
                    ),
                  if (widget.adminView)
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _movement(pageContext, 'paid_out'),
                      icon: const Icon(Icons.remove),
                      label: const Text('Cash paid out'),
                    ),
                  if (widget.adminView)
                    OutlinedButton.icon(
                      onPressed: _openPhysicalDrawer,
                      icon: const Icon(Icons.point_of_sale),
                      label: const Text('Open physical drawer'),
                    ),
                  FilledButton.icon(
                    onPressed: _busy || _pendingBills > 0
                        ? null
                        : () => _closeShift(pageContext),
                    icon: const Icon(Icons.lock_outline),
                    label: Text(_busy ? 'Saving…' : 'Close shift & tally'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _history() {
    final earlierShifts = _recentShifts
        .where((shift) => shift.id != _shift?.id)
        .toList();
    final palette = PosPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'History by date',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 5),
        Text(
          'Cash movements use their recorded date; shift tallies use the opening date (Sri Lanka time).',
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        BusinessDateControls(
          period: _historyPeriod,
          range: _historyRange,
          onChanged: (period, range) {
            setState(() {
              _historyPeriod = period;
              _historyRange = range;
              _movementLimit = 50;
              _shiftLimit = 20;
              _movements = const [];
              _recentShifts = const [];
            });
            _loadHistory();
          },
        ),
        const SizedBox(height: 16),
        if (_historyError != null) _notice(_historyError!, Colors.orangeAccent),
        Card(
          color: palette.panel,
          surfaceTintColor: Colors.transparent,
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: palette.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Cash movement history',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 5),
                Text(
                  'Manual cash paid in and paid out, with reason, time and linked Accounts entries.',
                  style: TextStyle(
                    color: PosPalette.of(context).muted,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 14),
                if (_historyLoading && !_historyLoaded)
                  const Center(child: CircularProgressIndicator())
                else if (_movements.isEmpty)
                  const Text('No cash movements in this date range.')
                else
                  for (final movement in _movements) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            movement.type == 'paid_out'
                                ? Icons.remove_circle_outline
                                : Icons.add_circle_outline,
                            color: movement.type == 'paid_out'
                                ? Colors.orangeAccent
                                : PosPalette.of(context).accent,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  movement.type == 'paid_out'
                                      ? 'Cash paid out'
                                      : 'Cash paid in',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                Text(movement.reason),
                                if (movement.financeEntryId != null)
                                  Text(
                                    movement.type == 'paid_in'
                                        ? 'Linked to Income & Expenses · Income'
                                        : 'Linked to Income & Expenses · Expense',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: PosPalette.of(context).accent,
                                    ),
                                  ),
                                Text(
                                  _dateTime(movement.createdAt),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: PosPalette.of(context).muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '${movement.type == 'paid_out' ? '−' : '+'}${_money(movement.amountCents)}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: movement.type == 'paid_out'
                                  ? Colors.orangeAccent
                                  : PosPalette.of(context).accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                  ],
                if (_movements.length >= _movementLimit)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _historyLoading
                          ? null
                          : () {
                              _movementLimit += 50;
                              _loadHistory();
                            },
                      child: const Text('Show older movements'),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          color: palette.panel,
          surfaceTintColor: Colors.transparent,
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: palette.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Earlier shift tallies',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                if (_historyLoading && !_historyLoaded)
                  const Center(child: CircularProgressIndicator())
                else if (earlierShifts.isEmpty)
                  const Text('No earlier shifts in this date range.')
                else
                  for (final shift in earlierShifts) ...[
                    _shiftTallyCard(shift),
                  ],
                if (_recentShifts.length >= _shiftLimit)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _historyLoading
                          ? null
                          : () {
                              _shiftLimit += 20;
                              _loadHistory();
                            },
                      child: const Text('Show earlier shifts'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _shiftTallyCard(CashierShift shift) {
    final palette = PosPalette.of(context);
    final statusColor = shift.closedAt == null
        ? palette.accent
        : shift.autoClosed
        ? Colors.orangeAccent
        : Colors.lightBlueAccent;
    final status = shift.closedAt == null
        ? 'Open'
        : shift.autoClosed
        ? 'Not counted'
        : _money(shift.actualCents ?? 0);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: statusColor.withValues(alpha: .055),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: statusColor.withValues(alpha: .28)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          collapsedShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            'Opened ${_dateTime(shift.openedAt)}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            shift.closedAt == null
                ? 'In progress'
                : '${shift.autoClosed ? 'Auto-closed' : 'Closed'} ${_dateTime(shift.closedAt!)}',
            style: TextStyle(fontSize: 12, color: palette.muted),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: .13),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: statusColor,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.expand_more),
            ],
          ),
          children: [
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: palette.panel,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: palette.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _summaryRow('Opening cash', shift.openingCents),
                  if (shift.closedAt != null) ...[
                    _summaryRow('Expected cash', shift.expectedCents),
                    if (shift.autoClosed)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          'Cash was not counted at automatic close.',
                          style: TextStyle(color: Colors.orangeAccent),
                        ),
                      )
                    else ...[
                      _summaryRow('Actual cash', shift.actualCents ?? 0),
                      const Divider(height: 18),
                      _summaryRow(
                        'Over / (short)',
                        shift.varianceCents ?? 0,
                        highlight: true,
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _closedSummary(CashierShift shift) => Container(
    decoration: BoxDecoration(
      color: PosPalette.of(context).panel,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: PosPalette.of(context).border),
    ),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Last shift tally',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          _summaryRow('Opening cash', shift.openingCents),
          _summaryRow('Expected cash', shift.expectedCents),
          if (shift.autoClosed)
            const Text(
              'Automatically closed after 24 hours; cash was not counted.',
            )
          else ...[
            _summaryRow('Actual cash counted', shift.actualCents ?? 0),
            const Divider(height: 22),
            _summaryRow(
              'Over / (short)',
              shift.varianceCents ?? 0,
              highlight: true,
            ),
          ],
          if (shift.closedAt != null)
            Text(
              'Closed ${_dateTime(shift.closedAt!)}',
              style: TextStyle(
                fontSize: 12,
                color: PosPalette.of(context).muted,
              ),
            ),
        ],
      ),
    ),
  );

  Widget _metric(String label, int cents, IconData icon, Color color) =>
      SizedBox(
        width: 170,
        child: Card(
          color: PosPalette.of(context).panel,
          surfaceTintColor: Colors.transparent,
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: color.withValues(alpha: .48)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: color),
                const SizedBox(height: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: PosPalette.of(context).muted,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _money(cents),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _summaryRow(String label, int cents, {bool highlight = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Text(
              _money(cents),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: highlight
                    ? (cents < 0
                          ? Colors.orangeAccent
                          : PosPalette.of(context).accent)
                    : null,
              ),
            ),
          ],
        ),
      );

  Widget _notice(String text, Color color) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: TextStyle(color: color)),
        ),
      ],
    ),
  );

  String _money(int cents) => 'Rs. ${(cents / 100).toStringAsFixed(2)}';
  String _dateTime(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}
