import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_date_picker.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../../core/widgets/pos_select_field.dart';
import '../../../core/widgets/admin_passcode_dialog.dart';
import '../../../core/widgets/clearable_search_field.dart';
import '../../admin/presentation/admin_dashboard.dart';
import '../../admin/presentation/reports/report_widgets.dart';
import '../../accounts/data/business_report.dart';
import '../data/asset_record.dart';
import '../data/asset_repository.dart';
import 'asset_category_icons.dart';

class AssetsPage extends StatefulWidget {
  const AssetsPage({
    super.key,
    this.repository,
    this.embedded = false,
    this.navigation,
  });

  final AssetRepository? repository;
  final bool embedded;
  final Widget? navigation;

  @override
  State<AssetsPage> createState() => AssetsPageState();
}

class AssetsPageState extends State<AssetsPage> {
  late final AppAutoRefresh _autoRefresh;
  late final AssetRepository _repository =
      widget.repository ?? AssetRepository(Supabase.instance.client);
  List<AssetRecord> _assets = const [];
  List<AssetCategory> _categories = const [];
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  String _query = '';
  String _category = 'All categories';
  String _status = 'all';
  final Set<String> _expandedAssetIds = {};

  List<String> get _allCategoryNames => {
    ..._categories.map((category) => category.name),
    ..._assets.map((asset) => asset.category),
  }.toList()..sort();

  @override
  void initState() {
    super.initState();
    _autoRefresh = AppAutoRefresh(
      areas: {AppDataArea.assets},
      refresh: refresh,
      canRefresh: () => mounted,
      canPoll: () => mounted && !_loading && !_refreshing,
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
      _loading = _assets.isEmpty;
      if (_assets.isEmpty) _error = null;
    });
    try {
      final results = await Future.wait([
        _repository.fetchAssets(),
        _repository.fetchCategories(),
      ]);
      if (!mounted) return;
      setState(() {
        _assets = results[0] as List<AssetRecord>;
        _categories = results[1] as List<AssetCategory>;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      _refreshing = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  List<AssetRecord> get _visibleAssets {
    final needle = _query.trim().toLowerCase();
    return _assets
        .where((asset) {
          final matchesSearch =
              needle.isEmpty ||
              asset.name.toLowerCase().contains(needle) ||
              asset.category.toLowerCase().contains(needle) ||
              (asset.assetCode ?? '').toLowerCase().contains(needle);
          final matchesCategory =
              _category == 'All categories' || asset.category == _category;
          final matchesStatus = switch (_status) {
            'active' => asset.status == AssetStatus.active,
            'under_repair' => asset.status == AssetStatus.underRepair,
            'damaged_disposed' =>
              asset.status == AssetStatus.damaged ||
                  asset.status == AssetStatus.disposed,
            _ => true,
          };
          return matchesSearch && matchesCategory && matchesStatus;
        })
        .toList(growable: false);
  }

  Future<void> _edit([AssetRecord? asset]) async {
    final saved = await showPosDialog<bool>(
      context: context,
      builder: (_) => _AssetFormDialog(
        repository: _repository,
        categories: _categories,
        asset: asset,
      ),
    );
    if (!mounted || saved != true) return;
    await refresh();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(asset == null ? 'Asset added.' : 'Asset updated.'),
        ),
      );
    }
  }

  Future<void> _changeStatus(AssetRecord asset, AssetStatus status) async {
    if (asset.status == status) return;
    try {
      final saved = await runAdminWriteWithPinRetry(
        context,
        () => _repository.setStatus(asset.id, status),
      );
      if (!saved) return;
      await refresh();
    } catch (error) {
      if (mounted) _showError(error.toString());
    }
  }

  Future<void> _recordPayment(AssetRecord asset) async {
    final saved = await showPosDialog<bool>(
      context: context,
      builder: (_) =>
          _AssetPaymentDialog(repository: _repository, asset: asset),
    );
    if (!mounted || saved != true) return;
    await refresh();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Payment recorded in expenses.')),
      );
    }
  }

  Future<void> _delete(AssetRecord asset) async {
    final confirmed = await showPosDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: PosDialogHeader(
          icon: Icons.delete_outline,
          title: 'Delete ${asset.name}?',
          subtitle: 'This removes the asset record permanently.',
          accent: Colors.redAccent,
          onClose: () => Navigator.pop(context, false),
        ),
        content: const Text('This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      final deleted = await runAdminWriteWithPinRetry(
        context,
        () => _repository.deleteAsset(asset.id),
      );
      if (!deleted) return;
      await refresh();
    } catch (error) {
      if (mounted) {
        final message = error is PostgrestException && error.code == '23503'
            ? 'This asset has recorded payments and cannot be deleted. Mark it Disposed instead.'
            : error.toString();
        _showError(message);
      }
    }
  }

  void _showError(String message) {
    setState(() => _error = message);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    final activeQuantity = _assets
        .where((asset) => asset.status == AssetStatus.active)
        .fold<int>(0, (sum, asset) => sum + asset.quantity);
    final repairDamagedQuantity = _assets
        .where(
          (asset) =>
              asset.status == AssetStatus.underRepair ||
              asset.status == AssetStatus.damaged,
        )
        .fold<int>(0, (sum, asset) => sum + asset.quantity);
    final activeCost = _assets
        .where((asset) => asset.status != AssetStatus.disposed)
        .fold<double>(0, (sum, asset) => sum + asset.purchaseCost);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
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
                      'Assets',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Track restaurant equipment and fixed assets separately from stock.',
                      style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () => _edit(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New asset'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                height: 140,
                child: ReportKpiCard(
                  label: 'Total assets',
                  value:
                      '${_assets.length} records · ${_assets.fold<int>(0, (sum, asset) => sum + asset.quantity)} qty',
                  icon: Icons.inventory_2_outlined,
                ),
              ),
              SizedBox(
                height: 140,
                child: ReportKpiCard(
                  label: 'Purchase value (excl. disposed)',
                  value: _money(activeCost),
                  icon: Icons.payments_outlined,
                  color: palette.accent,
                ),
              ),
              SizedBox(
                height: 140,
                child: ReportKpiCard(
                  label: 'Active / in use',
                  value: '$activeQuantity units',
                  icon: Icons.check_circle_outline,
                  color: palette.accent,
                ),
              ),
              SizedBox(
                height: 140,
                child: ReportKpiCard(
                  label: 'Repair / damaged',
                  value: '$repairDamagedQuantity units',
                  icon: Icons.build_outlined,
                  color: Colors.orange,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 360,
                child: ClearableSearchField(
                  onChanged: (value) => setState(() => _query = value),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search name, category or asset code',
                    isDense: true,
                  ),
                ),
              ),
              SizedBox(
                width: 220,
                child: PosSelectField<String>(
                  label: 'Category',
                  value: _category,
                  onChanged: (value) => setState(() => _category = value),
                  options: [
                    const PosSelectOption(
                      'All categories',
                      'All categories',
                      Icons.category_outlined,
                    ),
                    for (final category in _allCategoryNames)
                      PosSelectOption(
                        category,
                        category,
                        Icons.inventory_2_outlined,
                      ),
                  ],
                ),
              ),
              SizedBox(
                width: 220,
                child: PosSelectField<String>(
                  label: 'Status',
                  value: _status,
                  onChanged: (value) => setState(() => _status = value),
                  options: const [
                    PosSelectOption('all', 'All', Icons.filter_list),
                    PosSelectOption(
                      'active',
                      'Active',
                      Icons.check_circle_outline,
                    ),
                    PosSelectOption(
                      'under_repair',
                      'Under Repair',
                      Icons.build_outlined,
                    ),
                    PosSelectOption(
                      'damaged_disposed',
                      'Damaged / Disposed',
                      Icons.warning_amber_outlined,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: DashboardPanel(
                child: Row(
                  children: [
                    const Icon(Icons.cloud_off_outlined, color: Colors.orange),
                    const SizedBox(width: 12),
                    Expanded(child: Text(_error!)),
                    TextButton(onPressed: refresh, child: const Text('Retry')),
                  ],
                ),
              ),
            ),
          if (_loading && _assets.isEmpty)
            const DashboardPanel(
              child: SizedBox(
                height: 220,
                child: Center(child: CircularProgressIndicator()),
              ),
            )
          else if (_visibleAssets.isEmpty)
            DashboardPanel(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 36),
                child: Column(
                  children: [
                    Icon(
                      Icons.inventory_2_outlined,
                      size: 34,
                      color: palette.muted,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _assets.isEmpty
                          ? 'No assets recorded yet.'
                          : 'No assets match these filters.',
                    ),
                    if (_assets.isEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Add kitchen, dining and POS equipment here.',
                        style: TextStyle(color: palette.muted, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else ...[
            Text(
              '${_visibleAssets.length} assets shown',
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
            const SizedBox(height: 8),
            for (final asset in _visibleAssets) ...[
              _AssetCard(
                asset: asset,
                categoryIcon: _categoryIcon(asset.category),
                isExpanded: _expandedAssetIds.contains(asset.id),
                onTap: () => setState(() {
                  if (!_expandedAssetIds.add(asset.id)) {
                    _expandedAssetIds.remove(asset.id);
                  }
                }),
                onEdit: () => _edit(asset),
                onDelete: () => _delete(asset),
                onStatus: (status) => _changeStatus(asset, status),
                onPayment: () => _recordPayment(asset),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }

  IconData _categoryIcon(String categoryName) {
    final category = _categories
        .where((item) => item.name == categoryName)
        .firstOrNull;
    return assetCategoryIcon(
      category?.iconKey ?? defaultAssetCategoryIconKey(categoryName),
    );
  }
}

class _AssetCard extends StatelessWidget {
  const _AssetCard({
    required this.asset,
    required this.categoryIcon,
    required this.isExpanded,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
    required this.onStatus,
    required this.onPayment,
  });

  final AssetRecord asset;
  final IconData categoryIcon;
  final bool isExpanded;
  final VoidCallback onTap, onEdit, onDelete;
  final VoidCallback onPayment;
  final ValueChanged<AssetStatus> onStatus;

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    final identity = Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: palette.bar,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(categoryIcon, color: palette.accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                asset.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              Text(
                '${asset.category}${asset.assetCode == null ? '' : ' · ${asset.assetCode}'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
    final actions = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: const Text('Edit'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(90, 42)),
        ),
        _AssetStatusDropdown(value: asset.status, onChanged: onStatus),
        OutlinedButton.icon(
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline, size: 18),
          label: const Text('Delete'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(90, 42),
            foregroundColor: Colors.redAccent,
            side: BorderSide(color: Colors.redAccent.withValues(alpha: .5)),
          ),
        ),
        SizedBox(
          width: 90,
          height: 42,
          child: asset.outstandingAmount > 0
              ? Center(
                  child: OutlinedButton.icon(
                    onPressed: onPayment,
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: const Text('Pay'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(90, 42),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        IconButton(
          tooltip: isExpanded ? 'Collapse details' : 'Expand details',
          onPressed: onTap,
          icon: AnimatedRotation(
            turns: isExpanded ? .5 : 0,
            duration: const Duration(milliseconds: 180),
            child: Icon(Icons.expand_more_rounded, color: palette.muted),
          ),
          style: IconButton.styleFrom(
            minimumSize: const Size(42, 42),
            maximumSize: const Size(42, 42),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
      ],
    );
    return DashboardPanel(
      compact: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) => constraints.maxWidth >= 900
                  ? Row(
                      children: [
                        Expanded(child: identity),
                        const SizedBox(width: 16),
                        actions,
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [identity, const SizedBox(height: 12), actions],
                    ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _AssetMeta(
                  icon: Icons.inventory_outlined,
                  text: 'Qty ${asset.quantity}',
                ),
                Text(
                  _money(asset.purchaseCost),
                  style: TextStyle(
                    color: palette.accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              alignment: Alignment.topCenter,
              child: isExpanded
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 10),
                        Divider(height: 1, color: palette.border),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 18,
                          runSpacing: 8,
                          children: [
                            _AssetMeta(
                              icon: Icons.calendar_today_outlined,
                              text: 'Purchased ${_date(asset.purchaseDate)}',
                            ),
                            _AssetMeta(
                              icon: Icons.receipt_long_outlined,
                              text:
                                  'Total purchase cost ${_money(asset.purchaseCost)}',
                            ),
                            _AssetMeta(
                              icon: Icons.payments_outlined,
                              text: 'Paid ${_money(asset.paidAmount)}',
                            ),
                            _AssetMeta(
                              icon: Icons.account_balance_wallet_outlined,
                              text: 'Due ${_money(asset.outstandingAmount)}',
                            ),
                          ],
                        ),
                        if ((asset.notes ?? '').trim().isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            asset.notes!,
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

class _AssetStatusDropdown extends StatefulWidget {
  const _AssetStatusDropdown({required this.value, required this.onChanged});

  final AssetStatus value;
  final ValueChanged<AssetStatus> onChanged;

  @override
  State<_AssetStatusDropdown> createState() => _AssetStatusDropdownState();
}

class _AssetStatusDropdownState extends State<_AssetStatusDropdown> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    final radius = BorderRadius.circular(10);
    return SizedBox(
      width: 176,
      height: 42,
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: PopupMenuButton<AssetStatus>(
          tooltip: 'Status: ${widget.value.label}',
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          position: PopupMenuPosition.under,
          offset: const Offset(0, 6),
          constraints: const BoxConstraints(maxHeight: 340),
          color: palette.panel,
          surfaceTintColor: Colors.transparent,
          elevation: 12,
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: palette.border),
          ),
          onOpened: () => setState(() => _open = true),
          onCanceled: () => setState(() => _open = false),
          onSelected: (status) {
            setState(() => _open = false);
            widget.onChanged(status);
          },
          itemBuilder: (context) => [
            for (final status in AssetStatus.values)
              PopupMenuItem<AssetStatus>(
                value: status,
                height: 56,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: status == widget.value
                        ? palette.accent.withValues(alpha: .13)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _statusIcon(status),
                        size: 18,
                        color: status == widget.value
                            ? palette.accent
                            : palette.muted,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          status.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: status == widget.value
                                ? palette.accent
                                : Theme.of(context).colorScheme.onSurface,
                            fontWeight: status == widget.value
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (status == widget.value) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.check_rounded,
                          size: 17,
                          color: palette.accent,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
          child: Center(
            child: SizedBox(
              width: double.infinity,
              height: 36,
              child: Ink(
                decoration: BoxDecoration(
                  color: palette.field,
                  borderRadius: radius,
                  border: Border.all(
                    color: _open ? palette.accent : palette.border,
                    width: _open ? 1.5 : 1,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Icon(
                        _statusIcon(widget.value),
                        size: 18,
                        color: palette.accent,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          widget.value.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _open
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: palette.accent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AssetMeta extends StatelessWidget {
  const _AssetMeta({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 13, color: PosPalette.of(context).muted),
      const SizedBox(width: 5),
      Text(
        text,
        style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
      ),
    ],
  );
}

class _AssetFormDialog extends StatefulWidget {
  const _AssetFormDialog({
    required this.repository,
    required this.categories,
    this.asset,
  });
  final AssetRepository repository;
  final List<AssetCategory> categories;
  final AssetRecord? asset;

  @override
  State<_AssetFormDialog> createState() => _AssetFormDialogState();
}

class _AssetFormDialogState extends State<_AssetFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _createRequestId = const Uuid().v4();
  late final TextEditingController _name;
  late final TextEditingController _quantity;
  late final TextEditingController _cost;
  late final TextEditingController _paidNow;
  late final TextEditingController _code;
  late final TextEditingController _notes;
  late String _category;
  late AssetStatus _status;
  DateTime? _purchaseDate;
  DateTime _paymentDate = BusinessDate.today();
  String _paymentMethod = 'cash';
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final asset = widget.asset;
    _name = TextEditingController(text: asset?.name ?? '');
    _quantity = TextEditingController(text: '${asset?.quantity ?? 1}');
    _cost = TextEditingController(
      text: asset?.purchaseCost.toStringAsFixed(2) ?? '0.00',
    );
    _paidNow = TextEditingController();
    _code = TextEditingController(text: asset?.assetCode ?? '');
    _notes = TextEditingController(text: asset?.notes ?? '');
    _category =
        asset?.category ??
        widget.categories
            .where((category) => category.isActive)
            .firstOrNull
            ?.name ??
        'Other';
    _status = asset?.status ?? AssetStatus.active;
    _purchaseDate = asset?.purchaseDate ?? DateUtils.dateOnly(DateTime.now());
  }

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    _cost.dispose();
    _paidNow.dispose();
    _code.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final date = await showPosDatePicker(
      context: context,
      initialDate: _purchaseDate ?? DateUtils.dateOnly(DateTime.now()),
      firstDate: DateTime(1950),
      lastDate: DateTime(2100),
      helpText: 'Select asset purchase date',
    );
    if (date != null && mounted) setState(() => _purchaseDate = date);
  }

  Future<void> _choosePaymentDate() async {
    final selected = await showPosDatePicker(
      context: context,
      initialDate: _paymentDate,
      firstDate: DateTime(2000),
      lastDate: BusinessDate.today(),
      helpText: 'Select payment date',
    );
    if (selected != null && mounted) {
      setState(() => _paymentDate = BusinessDate.date(selected));
    }
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final values = {
        'name': _name.text.trim(),
        'category': _category,
        'quantity': int.parse(_quantity.text),
        'purchaseCost': double.parse(_cost.text),
        'paidNowCents': _nonNegativeMoneyCents(_paidNow.text) ?? 0,
        'status': _status,
        'purchaseDate': _purchaseDate,
        'assetCode': _code.text.trim().isEmpty ? null : _code.text.trim(),
        'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      };
      final saved = await runAdminWriteWithPinRetry(context, () async {
        if (widget.asset == null) {
          await widget.repository.createAsset(
            requestId: _createRequestId,
            name: values['name']! as String,
            category: values['category']! as String,
            quantity: values['quantity']! as int,
            purchaseCost: values['purchaseCost']! as double,
            paidNowCents: values['paidNowCents']! as int,
            paymentDate: _paymentDate,
            paymentMethod: _paymentMethod,
            status: values['status']! as AssetStatus,
            purchaseDate: values['purchaseDate'] as DateTime?,
            assetCode: values['assetCode'] as String?,
            notes: values['notes'] as String?,
          );
        } else {
          await widget.repository.updateAsset(
            id: widget.asset!.id,
            name: values['name']! as String,
            category: values['category']! as String,
            quantity: values['quantity']! as int,
            purchaseCost: values['purchaseCost']! as double,
            status: values['status']! as AssetStatus,
            purchaseDate: values['purchaseDate'] as DateTime?,
            assetCode: values['assetCode'] as String?,
            notes: values['notes'] as String?,
          );
        }
      });
      if (!saved) return;
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        final message = error.toString();
        setState(() {
          _error = message.contains('23505')
              ? 'That asset code is already in use. Enter a unique code or leave it blank.'
              : message;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    final viewportHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 540,
          maxHeight: (viewportHeight - 32).clamp(220.0, 760.0),
        ),
        child: SizedBox(
          width: 500,
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                  child: PosDialogHeader(
                    icon: Icons.inventory_2_outlined,
                    title: widget.asset == null ? 'New asset' : 'Edit asset',
                    subtitle: 'Restaurant equipment and fixed assets',
                    onClose: () => Navigator.pop(context, false),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _name,
                          autofocus: true,
                          maxLength: 160,
                          decoration: const InputDecoration(
                            labelText: 'Asset name *',
                            hintText: 'Commercial Gas Stove 2-Burner',
                          ),
                          validator: (value) => (value ?? '').trim().isEmpty
                              ? 'Enter an asset name.'
                              : null,
                        ),
                        const SizedBox(height: 8),
                        PosSelectField<String>(
                          label: 'Category',
                          value: _category,
                          onChanged: (value) =>
                              setState(() => _category = value),
                          options: [
                            for (final category in widget.categories.where(
                              (category) =>
                                  category.isActive ||
                                  category.name == _category,
                            ))
                              PosSelectOption(
                                category.name,
                                category.name,
                                assetCategoryIcon(category.iconKey),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final narrow = constraints.maxWidth < 400;
                            final quantity = TextFormField(
                              controller: _quantity,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(8),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Quantity *',
                              ),
                              validator: (value) {
                                final number = int.tryParse(value ?? '');
                                return number == null || number < 1
                                    ? 'Enter quantity of at least 1.'
                                    : null;
                              },
                            );
                            final cost = TextFormField(
                              controller: _cost,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'^\d{0,10}(?:\.\d{0,2})?$'),
                                ),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Total purchase cost (Rs.) *',
                              ),
                              validator: (value) {
                                final amount = double.tryParse(value ?? '');
                                return amount == null ||
                                        !amount.isFinite ||
                                        amount < (widget.asset?.paidAmount ?? 0)
                                    ? 'Enter a valid total at least equal to the amount already paid.'
                                    : null;
                              },
                            );
                            return narrow
                                ? Column(
                                    children: [
                                      quantity,
                                      const SizedBox(height: 10),
                                      cost,
                                    ],
                                  )
                                : Row(
                                    children: [
                                      Expanded(child: quantity),
                                      const SizedBox(width: 12),
                                      Expanded(child: cost),
                                    ],
                                  );
                          },
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            'Total cost for all units in this record.',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (widget.asset == null) ...[
                          _PaymentCaptureSection(
                            amount: _paidNow,
                            method: _paymentMethod,
                            paymentDate: _paymentDate,
                            saving: _saving,
                            onAmountChanged: (_) => setState(() {}),
                            onMethodChanged: (value) =>
                                setState(() => _paymentMethod = value),
                            onChooseDate: _choosePaymentDate,
                            validator: (value) {
                              if ((value ?? '').trim().isEmpty) return null;
                              final paid = _nonNegativeMoneyCents(value ?? '');
                              final total = _nonNegativeMoneyCents(_cost.text);
                              if (paid == null) return 'Enter a valid amount.';
                              if (total == null || paid > total) {
                                return 'Paid now cannot exceed the total cost.';
                              }
                              return null;
                            },
                          ),
                        ] else ...[
                          Text(
                            'Paid ${_money(widget.asset!.paidAmount)}  ·  Outstanding ${_money(widget.asset!.outstandingAmount)}. Record later payments from the asset actions menu.',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _saving ? null : _chooseDate,
                          icon: const Icon(
                            Icons.calendar_today_outlined,
                            size: 18,
                          ),
                          label: Text(
                            _purchaseDate == null
                                ? 'Purchase date (optional)'
                                : 'Purchase date · ${_date(_purchaseDate)}',
                          ),
                        ),
                        if (_purchaseDate != null)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: _saving
                                  ? null
                                  : () => setState(() => _purchaseDate = null),
                              icon: const Icon(Icons.close, size: 16),
                              label: const Text('Clear date'),
                            ),
                          ),
                        const SizedBox(height: 8),
                        PosSelectField<AssetStatus>(
                          label: 'Status',
                          value: _status,
                          onChanged: (value) => setState(() => _status = value),
                          options: [
                            for (final status in AssetStatus.values)
                              PosSelectOption(
                                status,
                                status.label,
                                _statusIcon(status),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _code,
                          maxLength: 60,
                          decoration: const InputDecoration(
                            labelText: 'Asset code / tag (optional)',
                            hintText: 'AST-001',
                          ),
                        ),
                        TextFormField(
                          controller: _notes,
                          maxLength: 1000,
                          minLines: 2,
                          maxLines: 4,
                          decoration: const InputDecoration(
                            labelText: 'Notes (optional)',
                            hintText: 'Warranty, vendor, or repair note',
                            alignLabelWithHint: true,
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _error!,
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                        ],
                        if (_saving) ...[
                          const SizedBox(height: 12),
                          LinearProgressIndicator(color: palette.accent),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(context, false),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: Icon(
                          widget.asset == null
                              ? Icons.save_outlined
                              : Icons.check,
                        ),
                        label: Text(
                          _saving
                              ? 'Saving…'
                              : widget.asset == null
                              ? 'Save asset'
                              : 'Save changes',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PaymentCaptureSection extends StatelessWidget {
  const _PaymentCaptureSection({
    required this.amount,
    required this.method,
    required this.paymentDate,
    required this.saving,
    required this.onAmountChanged,
    required this.onMethodChanged,
    required this.onChooseDate,
    required this.validator,
  });

  final TextEditingController amount;
  final String method;
  final DateTime paymentDate;
  final bool saving;
  final ValueChanged<String> onAmountChanged;
  final ValueChanged<String> onMethodChanged;
  final VoidCallback onChooseDate;
  final FormFieldValidator<String> validator;

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    final amountField = TextFormField(
      controller: amount,
      enabled: !saving,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'^\d{0,10}(?:\.\d{0,2})?$')),
      ],
      onChanged: onAmountChanged,
      decoration: const InputDecoration(labelText: 'Paid now (Rs.)'),
      validator: validator,
    );
    final methodField = PosSelectField<String>(
      label: 'Paid using',
      value: method,
      onChanged: saving ? null : onMethodChanged,
      options: const [
        PosSelectOption('cash', 'Cash', Icons.payments_outlined),
        PosSelectOption(
          'cash_drawer',
          'Cash - Cash drawer',
          Icons.point_of_sale_outlined,
        ),
        PosSelectOption('card', 'Card', Icons.credit_card_outlined),
        PosSelectOption(
          'bank_transfer',
          'Bank transfer',
          Icons.account_balance_outlined,
        ),
        PosSelectOption('other', 'Other', Icons.more_horiz_rounded),
      ],
    );
    final paid = _nonNegativeMoneyCents(amount.text) ?? 0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.bar,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Payment and expense',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) => constraints.maxWidth < 430
                ? Column(
                    children: [
                      amountField,
                      const SizedBox(height: 10),
                      methodField,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: amountField),
                      const SizedBox(width: 10),
                      Expanded(child: methodField),
                    ],
                  ),
          ),
          if (paid > 0) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: saving ? null : onChooseDate,
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text('Payment date · ${BusinessDate.iso(paymentDate)}'),
              ),
            ),
          ],
          const Text(
            'Only the amount paid is added to expenses. Record later payments from the asset actions menu.',
            style: TextStyle(fontSize: 11, color: Color(0xFF849487)),
          ),
        ],
      ),
    );
  }
}

class _AssetPaymentDialog extends StatefulWidget {
  const _AssetPaymentDialog({required this.repository, required this.asset});
  final AssetRepository repository;
  final AssetRecord asset;

  @override
  State<_AssetPaymentDialog> createState() => _AssetPaymentDialogState();
}

class _AssetPaymentDialogState extends State<_AssetPaymentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _requestId = const Uuid().v4();
  late final TextEditingController _amount;
  final _note = TextEditingController();
  DateTime _date = BusinessDate.today();
  String _method = 'cash';
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(
      text: widget.asset.outstandingAmount.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final selected = await showPosDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: BusinessDate.today(),
      helpText: 'Select payment date',
    );
    if (selected != null && mounted) {
      setState(() => _date = BusinessDate.date(selected));
    }
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final cents = _nonNegativeMoneyCents(_amount.text)!;
      final saved = await runAdminWriteWithPinRetry(context, () async {
        await widget.repository.recordPayment(
          assetId: widget.asset.id,
          amountCents: cents,
          paymentDate: _date,
          paymentMethod: _method,
          requestId: _requestId,
          note: _note.text,
        );
      });
      if (saved && mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 500,
          maxHeight: MediaQuery.sizeOf(context).height * .9,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: SizedBox(
            width: 460,
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PosDialogHeader(
                    icon: Icons.payments_outlined,
                    title: 'Record asset payment',
                    subtitle: widget.asset.name,
                    onClose: () => Navigator.pop(context, false),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Outstanding balance: ${_money(widget.asset.outstandingAmount)}',
                    style: TextStyle(color: palette.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _chooseDate,
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    label: Text('Payment date · ${BusinessDate.iso(_date)}'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _amount,
                    enabled: !_saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'^\d{0,10}(?:\.\d{0,2})?$'),
                      ),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Amount paid (Rs.)',
                    ),
                    validator: (value) {
                      final cents = _nonNegativeMoneyCents(value ?? '');
                      if (cents == null || cents <= 0) {
                        return 'Enter a positive amount.';
                      }
                      if (cents >
                          (widget.asset.outstandingAmount * 100).round()) {
                        return 'Amount cannot exceed the outstanding balance.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  PosSelectField<String>(
                    label: 'Paid using',
                    value: _method,
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _method = value),
                    options: const [
                      PosSelectOption('cash', 'Cash', Icons.payments_outlined),
                      PosSelectOption(
                        'cash_drawer',
                        'Cash - Cash drawer',
                        Icons.point_of_sale_outlined,
                      ),
                      PosSelectOption(
                        'card',
                        'Card',
                        Icons.credit_card_outlined,
                      ),
                      PosSelectOption(
                        'bank_transfer',
                        'Bank transfer',
                        Icons.account_balance_outlined,
                      ),
                      PosSelectOption(
                        'other',
                        'Other',
                        Icons.more_horiz_rounded,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _note,
                    enabled: !_saving,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: 'Note (optional)',
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(context, false),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(_saving ? 'Saving…' : 'Save payment'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

int? _nonNegativeMoneyCents(String value) {
  final text = value.trim();
  if (!RegExp(r'^\d{1,10}(?:\.\d{1,2})?$').hasMatch(text)) return null;
  final parts = text.split('.');
  return int.parse(parts[0]) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0')));
}

IconData _statusIcon(AssetStatus status) => switch (status) {
  AssetStatus.active => Icons.check_circle_outline,
  AssetStatus.underRepair => Icons.build_outlined,
  AssetStatus.damaged => Icons.warning_amber_outlined,
  AssetStatus.disposed => Icons.delete_outline,
};

String _money(double amount) => 'Rs. ${amount.toStringAsFixed(2)}';
String _date(DateTime? date) =>
    date == null ? 'No purchase date' : BusinessDate.iso(date);
