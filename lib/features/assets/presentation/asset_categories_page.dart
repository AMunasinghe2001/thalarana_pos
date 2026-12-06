import 'package:flutter/material.dart';

import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../../core/widgets/admin_passcode_dialog.dart';
import '../../admin/presentation/admin_dashboard.dart';
import '../data/asset_record.dart';
import '../data/asset_repository.dart';

class AssetCategoriesPage extends StatefulWidget {
  const AssetCategoriesPage({
    super.key,
    required this.repository,
    this.navigation,
  });

  final AssetRepository repository;
  final Widget? navigation;

  @override
  State<AssetCategoriesPage> createState() => AssetCategoriesPageState();
}

class AssetCategoriesPageState extends State<AssetCategoriesPage> {
  late final AppAutoRefresh _autoRefresh;
  List<AssetCategory> _categories = const [];
  bool _loading = true;
  bool _refreshing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _autoRefresh = AppAutoRefresh(
      areas: {AppDataArea.assets},
      refresh: refresh,
      canRefresh: () => mounted,
      canPoll: () => mounted && !_loading,
    );
    refresh();
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.repository.fetchCategories();
      if (mounted) setState(() => _categories = rows);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      _refreshing = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addCategory() async {
    final controller = TextEditingController();
    final name = await showPosDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: PosDialogHeader(
          icon: Icons.category_outlined,
          title: 'Add asset category',
          subtitle: 'Organize restaurant equipment and fixed assets',
          onClose: () => Navigator.pop(context),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Category name *'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final value = controller.text.trim();
              if (value.isNotEmpty) Navigator.pop(context, value);
            },
            child: const Text('Add category'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || !mounted) return;
    try {
      final saved = await runAdminWriteWithPinRetry(
        context,
        () => widget.repository.saveCategory(name),
      );
      if (!saved) return;
      await refresh();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().contains('23505')
              ? 'That category already exists.'
              : error.toString();
        });
      }
    }
  }

  Future<void> _toggle(AssetCategory category) async {
    try {
      final saved = await runAdminWriteWithPinRetry(
        context,
        () => widget.repository.setCategoryActive(
          category.id,
          !category.isActive,
        ),
      );
      if (!saved) return;
      await refresh();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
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
                    'Manage asset categories',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Create and organize categories used for restaurant assets.',
                    style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Refresh categories',
              onPressed: _loading ? null : refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: _loading ? null : _addCategory,
            icon: const Icon(Icons.add_circle_outline, size: 18),
            label: const Text('Add asset category'),
          ),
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
              height: 180,
              child: Center(child: CircularProgressIndicator()),
            ),
          )
        else
          DashboardPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.category_outlined,
                      color: AppTheme.posGreen,
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'Asset categories',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${_categories.where((item) => item.isActive).length} active',
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_categories.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 22),
                    child: Text(
                      'No asset categories yet.',
                      style: TextStyle(color: Color(0xFF99A69B)),
                    ),
                  )
                else
                  for (final category in _categories)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        category.isActive
                            ? Icons.label_outline
                            : Icons.label_off_outlined,
                        color: category.isActive
                            ? AppTheme.posGreen
                            : const Color(0xFF99A69B),
                      ),
                      title: Text(category.name),
                      subtitle: Text(
                        category.isActive
                            ? 'Available in asset forms'
                            : 'Inactive · existing asset records are kept',
                      ),
                      trailing: Switch.adaptive(
                        value: category.isActive,
                        onChanged: (_) => _toggle(category),
                      ),
                    ),
              ],
            ),
          ),
      ],
    ),
  );
}
