import 'package:flutter/material.dart';

import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../../core/widgets/admin_passcode_dialog.dart';
import '../../admin/presentation/admin_dashboard.dart';
import '../data/asset_record.dart';
import '../data/asset_repository.dart';
import 'asset_category_icons.dart';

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
    final formKey = GlobalKey<FormState>();
    var iconKey = 'category';
    final draft = await showPosDialog<_AssetCategoryDraft>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: PosDialogHeader(
            icon: Icons.category_outlined,
            title: 'Add asset category',
            subtitle: 'Choose the icon shown beside this category',
            onClose: () => Navigator.pop(context),
          ),
          content: SizedBox(
            width: 460,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: _categoryFormContentHeight(context),
              ),
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: controller,
                        autofocus: true,
                        maxLength: 80,
                        decoration: const InputDecoration(
                          labelText: 'Category name *',
                        ),
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Enter a category name.'
                            : null,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Choose an icon',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: MediaQuery.viewInsetsOf(context).bottom > 0
                            ? 124
                            : 222,
                        child: GridView.builder(
                          itemCount: assetCategoryIconOptions.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 4,
                                mainAxisSpacing: 8,
                                crossAxisSpacing: 8,
                                childAspectRatio: 1.15,
                              ),
                          itemBuilder: (context, index) {
                            final option = assetCategoryIconOptions[index];
                            final selected = option.key == iconKey;
                            return InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () =>
                                  setDialogState(() => iconKey = option.key),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AppTheme.posGreen.withValues(alpha: .12)
                                      : Theme.of(context).colorScheme.surface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: selected
                                        ? AppTheme.posGreen
                                        : const Color(0xFFD5E0D7),
                                    width: selected ? 1.5 : 1,
                                  ),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      option.icon,
                                      size: 21,
                                      color: AppTheme.posGreen,
                                    ),
                                    const SizedBox(height: 4),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 3,
                                      ),
                                      child: Text(
                                        option.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 10),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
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
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(
                  context,
                  _AssetCategoryDraft(controller.text.trim(), iconKey),
                );
              },
              child: const Text('Add category'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (draft == null || !mounted) return;
    try {
      var iconSaved = true;
      final saved = await runAdminWriteWithPinRetry(context, () async {
        iconSaved = await widget.repository.saveCategory(
          draft.name,
          draft.iconKey,
        );
      });
      if (!saved) return;
      await refresh();
      if (!iconSaved && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Category saved. Run asset_category_icons.sql to save its selected icon.',
            ),
          ),
        );
      }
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

  Future<void> _editCategory(AssetCategory category) async {
    final draft = await showPosDialog<_AssetCategoryDraft>(
      context: context,
      builder: (context) => _AssetCategoryEditor(category: category),
    );
    if (draft == null || !mounted) return;
    try {
      var iconSaved = true;
      final saved = await runAdminWriteWithPinRetry(context, () async {
        iconSaved = await widget.repository.updateCategory(
          id: category.id,
          name: draft.name,
          iconKey: draft.iconKey,
        );
      });
      if (saved) await refresh();
      if (saved && !iconSaved && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Category name saved. Run asset_category_icons.sql to save its selected icon.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().contains('23505')
              ? 'That category name already exists. Choose another name.'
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
                        assetCategoryIcon(category.iconKey),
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
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Edit category name and icon',
                            onPressed: () => _editCategory(category),
                            icon: const Icon(Icons.edit_outlined, size: 19),
                          ),
                          Switch.adaptive(
                            value: category.isActive,
                            onChanged: (_) => _toggle(category),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _AssetCategoryDraft {
  const _AssetCategoryDraft(this.name, this.iconKey);
  final String name;
  final String iconKey;
}

class _AssetCategoryEditor extends StatefulWidget {
  const _AssetCategoryEditor({required this.category});
  final AssetCategory category;

  @override
  State<_AssetCategoryEditor> createState() => _AssetCategoryEditorState();
}

class _AssetCategoryEditorState extends State<_AssetCategoryEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late String _iconKey;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.category.name);
    _iconKey = widget.category.iconKey;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: PosDialogHeader(
      icon: Icons.category_outlined,
      title: 'Edit asset category',
      subtitle: 'Update the category name and icon',
      onClose: () => Navigator.pop(context),
    ),
    content: SizedBox(
      width: 460,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: _categoryFormContentHeight(context),
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: 'Category name *',
                  ),
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Enter a category name.'
                      : null,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Choose an icon',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: MediaQuery.viewInsetsOf(context).bottom > 0
                      ? 124
                      : 222,
                  child: GridView.builder(
                    itemCount: assetCategoryIconOptions.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 1.15,
                        ),
                    itemBuilder: (context, index) {
                      final option = assetCategoryIconOptions[index];
                      final selected = option.key == _iconKey;
                      return InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() => _iconKey = option.key),
                        child: Container(
                          decoration: BoxDecoration(
                            color: selected
                                ? AppTheme.posGreen.withValues(alpha: .12)
                                : Theme.of(context).colorScheme.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: selected
                                  ? AppTheme.posGreen
                                  : const Color(0xFFD5E0D7),
                              width: selected ? 1.5 : 1,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                option.icon,
                                size: 21,
                                color: AppTheme.posGreen,
                              ),
                              const SizedBox(height: 4),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                child: Text(
                                  option.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 10),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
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
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          Navigator.pop(
            context,
            _AssetCategoryDraft(_name.text.trim(), _iconKey),
          );
        },
        child: const Text('Save changes'),
      ),
    ],
  );
}

double _categoryFormContentHeight(BuildContext context) {
  final availableHeight =
      MediaQuery.sizeOf(context).height -
      MediaQuery.viewInsetsOf(context).bottom;
  return (availableHeight - 200).clamp(100.0, 440.0);
}
