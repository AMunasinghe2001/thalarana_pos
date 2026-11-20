import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../data/accounts_repository.dart';

class FinanceCategoriesDialog extends StatefulWidget {
  const FinanceCategoriesDialog({super.key, required this.repository});
  final AccountsRepository repository;

  @override
  State<FinanceCategoriesDialog> createState() =>
      _FinanceCategoriesDialogState();
}

class _FinanceCategoriesDialogState extends State<FinanceCategoriesDialog> {
  List<FinanceCategory> _categories = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.repository.fetchAllCategories();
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
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Add ${type == 'income' ? 'income' : 'expense'} category'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Category name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Add category'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    try {
      await widget.repository.saveCategory(type: type, name: name);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = accountsError(error));
    }
  }

  Future<void> _toggle(FinanceCategory category) async {
    try {
      await widget.repository.setCategoryActive(
        category.id,
        !category.isActive,
      );
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = accountsError(error));
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.pos,
    child: AlertDialog(
      title: const Text('Income & expense categories'),
      content: SizedBox(
        width: 620,
        height: 480,
        child: _loading
            ? const SizedBox(
                height: 140,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Colors.orangeAccent),
                      ),
                    ),
                  Flexible(
                    child: _categories.isEmpty
                        ? const Center(
                            child: Text(
                              'No categories found. Add categories to use them in entry forms.',
                            ),
                          )
                        : ListView(
                            shrinkWrap: true,
                            children: [
                              for (final type in ['income', 'expense']) ...[
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    type == 'income' ? 'INCOME' : 'EXPENSES',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.2,
                                      color: AppTheme.posGreen,
                                    ),
                                  ),
                                ),
                                for (final category in _categories.where(
                                  (c) => c.type == type,
                                ))
                                  ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(
                                      type == 'income'
                                          ? Icons.add_circle_outline
                                          : Icons.remove_circle_outline,
                                      color: category.isActive
                                          ? AppTheme.posGreen
                                          : Colors.grey,
                                    ),
                                    title: Text(category.name),
                                    subtitle: Text(
                                      category.isActive
                                          ? 'Available in entry forms'
                                          : 'Archived · hidden from new entries',
                                    ),
                                    trailing: Switch(
                                      value: category.isActive,
                                      onChanged: (_) => _toggle(category),
                                    ),
                                  ),
                              ],
                            ],
                          ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _add('income'),
                        icon: const Icon(Icons.add),
                        label: const Text('Add income category'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _add('expense'),
                        icon: const Icon(Icons.add),
                        label: const Text('Add expense category'),
                      ),
                    ],
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}
