import 'package:flutter/material.dart';
import '../../../core/widgets/pos_dialog.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/admin_passcode_dialog.dart';
import '../data/accounts_repository.dart';
import '../../admin/presentation/admin_dashboard.dart';

class FinanceCategoriesPage extends StatefulWidget {
  const FinanceCategoriesPage({super.key, this.repository, this.navigation});

  final AccountsRepository? repository;
  final Widget? navigation;

  @override
  State<FinanceCategoriesPage> createState() => FinanceCategoriesPageState();
}

class FinanceCategoriesPageState extends State<FinanceCategoriesPage> {
  AccountsRepository get _repository =>
      widget.repository ?? AccountsRepository(Supabase.instance.client);

  List<FinanceCategory> _categories = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _repository.fetchAllCategories();
      if (mounted) {
        setState(() {
          _categories = rows;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = accountsError(error);
          _loading = false;
        });
      }
    }
  }

  Future<void> _add(String type) async {
    final name = await showPosDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _CategoryNameDialog(
        title: 'Add ${type == 'income' ? 'income' : 'expense'} category',
        subtitle: 'Organize financial entries',
        submitLabel: 'Add category',
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    try {
      await _repository.saveCategory(type: type, name: name);
      await refresh();
    } catch (error) {
      if (mounted) setState(() => _error = accountsError(error));
    }
  }

  Future<void> _toggle(FinanceCategory category) async {
    try {
      await _repository.setCategoryActive(category.id, !category.isActive);
      await refresh();
    } catch (error) {
      if (mounted) setState(() => _error = accountsError(error));
    }
  }

  Future<void> _edit(FinanceCategory category) async {
    final name = await showPosDialog<String>(
      context: context,
      builder: (_) => _CategoryNameDialog(
        title: 'Edit category',
        subtitle: 'New entries use the updated category name',
        initialName: category.name,
        submitLabel: 'Save changes',
      ),
    );
    if (name == null || name == category.name || !mounted) return;
    try {
      final saved = await runAdminWriteWithPinRetry(
        context,
        () => _repository.renameCategory(id: category.id, name: name),
      );
      if (saved) await refresh();
    } catch (error) {
      if (mounted) {
        final message = error.toString().contains('23505')
            ? 'A category with that name already exists.'
            : error.toString().contains('system payment category')
            ? 'This category is linked to payment history and cannot be renamed.'
            : error.toString().contains('Asset purchase')
            ? 'Asset purchase is linked to automatic asset payments and cannot be renamed.'
            : accountsError(error);
        setState(() => _error = message);
      }
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.navigation != null) ...[
          widget.navigation!,
          const SizedBox(height: 20),
        ],
        Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Manage categories',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Create and organize the categories used for income and expense entries.',
                    style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final action in [
              ('income', Icons.add_circle_outline, 'Add income category'),
              ('expense', Icons.remove_circle_outline, 'Add expense category'),
            ])
              FilledButton.icon(
                // Match the compact 44px admin action controls rather than
                // reserving an oversized fixed-width button.
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: _loading ? null : () => _add(action.$1),
                icon: Icon(action.$2, size: 18),
                label: Text(action.$3),
              ),
          ],
        ),
        const SizedBox(height: 18),
        if (_error != null) ...[
          DashboardPanel(
            child: Row(
              children: [
                const Icon(Icons.cloud_off_outlined, color: Colors.orange),
                const SizedBox(width: 12),
                Expanded(child: Text(_error!)),
                TextButton(onPressed: refresh, child: const Text('Retry')),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (_loading)
          const DashboardPanel(
            child: SizedBox(
              height: 220,
              child: Center(child: CircularProgressIndicator()),
            ),
          )
        else
          for (final type in ['income', 'expense']) ...[
            _CategorySection(
              title: type == 'income'
                  ? 'Income categories'
                  : 'Expense categories',
              icon: type == 'income'
                  ? Icons.add_circle_outline
                  : Icons.remove_circle_outline,
              categories: _categories.where((c) => c.type == type).toList(),
              onToggle: _toggle,
              onEdit: _edit,
              emptyText: type == 'income'
                  ? 'No income categories yet.'
                  : 'No expense categories yet.',
            ),
            const SizedBox(height: 16),
          ],
      ],
    ),
  );
}

/// Owns its controller for the complete dialog route lifetime. Keeping it in
/// the page state caused Android's IME to update a disposed controller while
/// the dialog closing animation was still in progress.
class _CategoryNameDialog extends StatefulWidget {
  const _CategoryNameDialog({
    required this.title,
    required this.subtitle,
    required this.submitLabel,
    this.initialName = '',
  });

  final String title;
  final String subtitle;
  final String submitLabel;
  final String initialName;

  @override
  State<_CategoryNameDialog> createState() => _CategoryNameDialogState();
}

class _CategoryNameDialogState extends State<_CategoryNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, _controller.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: PosDialogHeader(
      icon: Icons.category_outlined,
      title: widget.title,
      subtitle: widget.subtitle,
      onClose: () => Navigator.pop(context),
    ),
    content: SizedBox(
      width: 420,
      child: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          autofocus: true,
          maxLength: 80,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => _submit(),
          decoration: const InputDecoration(labelText: 'Category name'),
          validator: (value) =>
              (value ?? '').trim().isEmpty ? 'Enter a category name.' : null,
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: Text(widget.submitLabel)),
    ],
  );
}

class _CategorySection extends StatelessWidget {
  const _CategorySection({
    required this.title,
    required this.icon,
    required this.categories,
    required this.onToggle,
    required this.onEdit,
    required this.emptyText,
  });

  final String title, emptyText;
  final IconData icon;
  final List<FinanceCategory> categories;
  final ValueChanged<FinanceCategory> onToggle;
  final ValueChanged<FinanceCategory> onEdit;

  @override
  Widget build(BuildContext context) => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, color: AppTheme.posGreen),
            const SizedBox(width: 10),
            Text(
              title,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
            const Spacer(),
            Text('${categories.where((c) => c.isActive).length} active'),
          ],
        ),
        const SizedBox(height: 10),
        if (categories.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 22),
            child: Text(
              emptyText,
              style: const TextStyle(color: Color(0xFF99A69B)),
            ),
          )
        else
          for (final category in categories)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                category.isActive
                    ? Icons.label_outline
                    : Icons.archive_outlined,
                color: category.isActive ? AppTheme.posGreen : Colors.grey,
              ),
              title: Text(category.name),
              subtitle: Text(
                category.isActive
                    ? 'Available in new entry forms'
                    : 'Archived · retained in existing history',
                style: const TextStyle(color: Color(0xFF99A69B), fontSize: 12),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (const {
                    'asset purchase',
                    'supplier payment',
                  }.contains(category.name.toLowerCase()))
                    const Tooltip(
                      message:
                          'This system category is linked to payment history and cannot be changed.',
                      child: Padding(
                        padding: EdgeInsets.all(10),
                        child: Icon(Icons.lock_outline, size: 18),
                      ),
                    )
                  else ...[
                    IconButton(
                      tooltip: 'Edit category name',
                      onPressed: () => onEdit(category),
                      icon: const Icon(Icons.edit_outlined, size: 19),
                    ),
                    Switch(
                      value: category.isActive,
                      onChanged: (_) => onToggle(category),
                    ),
                  ],
                ],
              ),
            ),
      ],
    ),
  );
}
