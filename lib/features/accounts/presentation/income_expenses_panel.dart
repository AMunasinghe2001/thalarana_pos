import 'package:flutter/material.dart';
import '../../../core/widgets/pos_dialog.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../admin/presentation/admin_dashboard.dart';
import '../data/accounts_repository.dart';
import '../data/business_report.dart';
import 'finance_entry_dialog.dart';
import 'finance_analysis.dart';

class IncomeExpensesPanel extends StatefulWidget {
  const IncomeExpensesPanel({
    super.key,
    required this.report,
    required this.onChanged,
    required this.onManageCategories,
    required this.hourly,
    required this.monthly,
    this.repository,
  });
  final BusinessReport report;
  final VoidCallback onChanged;
  final VoidCallback onManageCategories;
  final bool hourly, monthly;
  final AccountsRepository? repository;
  @override
  State<IncomeExpensesPanel> createState() => _IncomeExpensesPanelState();
}

class _IncomeExpensesPanelState extends State<IncomeExpensesPanel> {
  String _type = 'all', _search = '';
  String? _selectedCategory;
  late final TextEditingController _searchController;
  bool _voiding = false;
  AccountsRepository get _repository =>
      widget.repository ?? AccountsRepository(Supabase.instance.client);

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: _search);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _add(String type) async {
    try {
      final categories = await _repository.fetchCategories(type);
      if (!mounted) return;
      if (categories.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Add a category first using Manage categories.'),
          ),
        );
        return;
      }
      await showPosDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (_) => FinanceEntryDialog(
          repository: _repository,
          type: type,
          categories: categories,
          onSaved: () {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Entry saved. Totals refreshed.')),
              );
              widget.onChanged();
            }
          },
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(accountsError(error))));
      }
    }
  }

  Future<void> _void(FinanceEntry entry) async {
    if (_voiding) return;
    final confirmed = await showPosDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: PosDialogHeader(
          icon: Icons.block_outlined,
          title: 'Void this entry?',
          subtitle: 'This action changes totals',
          accent: Colors.orangeAccent,
          onClose: () => Navigator.pop(context, false),
        ),
        content: Text(
          '${entry.category}: ${money(entry.amountCents)}\nThis entry stays in history but stops affecting totals.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Void entry'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _voiding = true);
    try {
      await _repository.voidEntry(entry.id);
      if (mounted) widget.onChanged();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(accountsError(error))));
      }
    } finally {
      if (mounted) setState(() => _voiding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final actionStyle = FilledButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 14),
    );
    final entries = report.entries
        .where(
          (entry) =>
              (_type == 'all' || entry.type == _type) &&
              '${entry.category} ${entry.note}'.toLowerCase().contains(
                _search.toLowerCase(),
              ),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final actions = Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton.icon(
                  style: actionStyle,
                  onPressed: _voiding ? null : () => _add('income'),
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  label: const Text('Other income'),
                ),
                FilledButton.icon(
                  style: actionStyle,
                  onPressed: _voiding ? null : () => _add('expense'),
                  icon: const Icon(Icons.remove_circle_outline, size: 18),
                  label: const Text('Add expense'),
                ),
              ],
            );
            final manage = OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: _voiding ? null : widget.onManageCategories,
              icon: const Icon(Icons.category_outlined, size: 18),
              label: const Text('Manage categories'),
            );
            return Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 10,
              runSpacing: 10,
              children: [actions, manage],
            );
          },
        ),
        const SizedBox(height: 18),
        FinanceAnalysis(
          report: report,
          hourly: widget.hourly,
          monthly: widget.monthly,
          selectedCategory: _selectedCategory,
          onSelectCategory: (cat) {
            setState(() {
              _selectedCategory = cat;
              _search = cat ?? '';
              _searchController.text = _search;
            });
          },
        ),
        const SizedBox(height: 18),
        DashboardPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Income & expense history',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                'Latest ${report.entries.length} of ${report.entryCount} entries in the selected period. Totals include all active entries.',
                style: const TextStyle(color: Color(0xFF99A69B), fontSize: 12),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _searchController,
                onChanged: (value) => setState(() {
                  _search = value;
                  if (_selectedCategory != null &&
                      value.toLowerCase() != _selectedCategory!.toLowerCase()) {
                    _selectedCategory = null;
                  }
                }),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _search.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          tooltip: 'Clear search',
                          onPressed: () {
                            setState(() {
                              _search = '';
                              _selectedCategory = null;
                              _searchController.clear();
                            });
                          },
                        )
                      : null,
                  hintText: 'Search loaded entries by category or note',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final type in ['all', 'income', 'expense'])
                    ChoiceChip(
                      label: Text(switch (type) {
                        'income' => 'Income',
                        'expense' => 'Expenses',
                        _ => 'All entries',
                      }),
                      selected: _type == type,
                      onSelected: (_) => setState(() => _type = type),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (entries.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No entries match this selection.'),
                ),
              for (final entry in entries)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: PosPalette.of(context).border),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        entry.voided
                            ? Icons.block
                            : entry.type == 'income'
                            ? Icons.add_circle_outline
                            : Icons.remove_circle_outline,
                        color: entry.voided
                            ? Colors.grey
                            : entry.type == 'income'
                            ? AppTheme.posGreen
                            : const Color(0xFFEAA263),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.category,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                decoration: entry.voided
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${BusinessDate.iso(entry.date)} · ${entry.type}${entry.voided ? ' · Voided' : ''}',
                              style: const TextStyle(
                                color: Color(0xFF99A69B),
                                fontSize: 11,
                              ),
                            ),
                            if (entry.note.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 5),
                                child: Text(
                                  entry.note,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            const SizedBox(height: 6),
                            Text(
                              money(entry.amountCents),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!entry.voided && entry.category != 'Supplier payment')
                        TextButton(
                          onPressed: _voiding ? null : () => _void(entry),
                          child: const Text('Void'),
                        )
                      else if (!entry.voided)
                        const Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: Tooltip(
                            message:
                                'Manage this payment from the supplier profile',
                            child: Text(
                              'Supplier payment',
                              style: TextStyle(
                                color: Color(0xFF99A69B),
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
