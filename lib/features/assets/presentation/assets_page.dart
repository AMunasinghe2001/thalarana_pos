import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_date_picker.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../../core/widgets/pos_select_field.dart';
import '../../../core/widgets/admin_passcode_dialog.dart';
import '../../admin/presentation/admin_dashboard.dart';
import '../../admin/presentation/reports/report_widgets.dart';
import '../../accounts/data/business_report.dart';
import '../data/asset_record.dart';
import '../data/asset_repository.dart';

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

  Future<void> _showDetails(AssetRecord asset) => showPosDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: PosDialogHeader(
        icon: Icons.inventory_2_outlined,
        title: asset.name,
        subtitle: '${asset.category} · ${asset.status.label}',
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _detailLine('Quantity', '${asset.quantity}'),
            _detailLine('Total purchase cost', _money(asset.purchaseCost)),
            _detailLine('Purchase date', _date(asset.purchaseDate)),
            _detailLine('Asset code / tag', _empty(asset.assetCode)),
            _detailLine('Notes', _empty(asset.notes)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          onPressed: () {
            Navigator.pop(context);
            _edit(asset);
          },
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Edit asset'),
        ),
      ],
    ),
  );

  Widget _detailLine(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 150,
          child: Text(
            label,
            style: TextStyle(color: PosPalette.of(context).muted),
          ),
        ),
        Expanded(child: Text(value)),
      ],
    ),
  );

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
      if (mounted) _showError(error.toString());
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
                      'Assets',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      'Track restaurant equipment and fixed assets separately from stock.',
                      style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh assets',
                onPressed: _loading ? null : refresh,
                icon: const Icon(Icons.refresh),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () => _edit(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New asset'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              ReportKpiCard(
                label: 'Total assets',
                value:
                    '${_assets.length} records · ${_assets.fold<int>(0, (sum, asset) => sum + asset.quantity)} qty',
                icon: Icons.inventory_2_outlined,
              ),
              ReportKpiCard(
                label: 'Purchase value (excl. disposed)',
                value: _money(activeCost),
                icon: Icons.payments_outlined,
                color: palette.accent,
              ),
              ReportKpiCard(
                label: 'Active / in use',
                value: '$activeQuantity units',
                icon: Icons.check_circle_outline,
                color: palette.accent,
              ),
              ReportKpiCard(
                label: 'Repair / damaged',
                value: '$repairDamagedQuantity units',
                icon: Icons.build_outlined,
                color: Colors.orange,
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
                child: TextField(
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
                onTap: () => _showDetails(asset),
                onEdit: () => _edit(asset),
                onDelete: () => _delete(asset),
                onStatus: (status) => _changeStatus(asset, status),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }
}

class _AssetCard extends StatelessWidget {
  const _AssetCard({
    required this.asset,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
    required this.onStatus,
  });

  final AssetRecord asset;
  final VoidCallback onTap, onEdit, onDelete;
  final ValueChanged<AssetStatus> onStatus;

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    final statusColor = switch (asset.status) {
      AssetStatus.active => palette.accent,
      AssetStatus.underRepair => Colors.orange,
      AssetStatus.damaged => Colors.deepOrange,
      AssetStatus.disposed => palette.muted,
    };
    return DashboardPanel(
      compact: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: palette.bar,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    _assetIcon(asset.category),
                    color: palette.accent,
                  ),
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
                const SizedBox(width: 8),
                PopupMenuButton<String>(
                  tooltip: 'Asset actions',
                  onSelected: (value) {
                    if (value == 'edit') onEdit();
                    if (value == 'delete') onDelete();
                    final selected = AssetStatus.values
                        .where((status) => status.databaseValue == value)
                        .firstOrNull;
                    if (selected != null) onStatus(selected);
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: Text('Edit asset'),
                    ),
                    const PopupMenuItem(
                      value: 'status_heading',
                      enabled: false,
                      child: Text('Change status'),
                    ),
                    for (final status in AssetStatus.values)
                      PopupMenuItem(
                        value: status.databaseValue,
                        child: Text(status.label),
                      ),
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete asset'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _AssetMeta(
                  icon: Icons.inventory_outlined,
                  text: 'Qty ${asset.quantity}',
                ),
                _AssetMeta(
                  icon: Icons.calendar_today_outlined,
                  text: _date(asset.purchaseDate),
                ),
                _AssetMeta(
                  icon: Icons.circle,
                  text: asset.status.label,
                  color: statusColor,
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
            if ((asset.notes ?? '').trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                asset.notes!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AssetMeta extends StatelessWidget {
  const _AssetMeta({required this.icon, required this.text, this.color});
  final IconData icon;
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 13, color: color ?? PosPalette.of(context).muted),
      const SizedBox(width: 5),
      Text(
        text,
        style: TextStyle(
          color: color ?? PosPalette.of(context).muted,
          fontSize: 12,
        ),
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
  late final TextEditingController _name;
  late final TextEditingController _quantity;
  late final TextEditingController _cost;
  late final TextEditingController _code;
  late final TextEditingController _notes;
  late String _category;
  late AssetStatus _status;
  DateTime? _purchaseDate;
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
        'status': _status,
        'purchaseDate': _purchaseDate,
        'assetCode': _code.text.trim().isEmpty ? null : _code.text.trim(),
        'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      };
      final saved = await runAdminWriteWithPinRetry(context, () async {
        if (widget.asset == null) {
          await widget.repository.createAsset(
            name: values['name']! as String,
            category: values['category']! as String,
            quantity: values['quantity']! as int,
            purchaseCost: values['purchaseCost']! as double,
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
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 540,
          maxHeight: MediaQuery.sizeOf(context).height * .9,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: SizedBox(
            width: 500,
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PosDialogHeader(
                    icon: Icons.inventory_2_outlined,
                    title: widget.asset == null ? 'New asset' : 'Edit asset',
                    subtitle: 'Restaurant equipment and fixed assets',
                    onClose: () => Navigator.pop(context, false),
                  ),
                  const SizedBox(height: 14),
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
                    onChanged: (value) => setState(() => _category = value),
                    options: [
                      for (final category in widget.categories.where(
                        (category) =>
                            category.isActive || category.name == _category,
                      ))
                        PosSelectOption(
                          category.name,
                          category.name,
                          _assetIcon(category.name),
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
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'^\d{0,10}(?:\.\d{0,2})?$'),
                          ),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Total purchase cost (Rs.) *',
                          helperText: 'Total cost for this quantity.',
                        ),
                        validator: (value) {
                          final amount = double.tryParse(value ?? '');
                          return amount == null ||
                                  !amount.isFinite ||
                                  amount < 0
                              ? 'Enter a valid non-negative amount.'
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
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _chooseDate,
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

IconData _assetIcon(String category) => switch (category) {
  'Kitchenware' => Icons.soup_kitchen_outlined,
  'Appliances' => Icons.kitchen_outlined,
  'Furniture' => Icons.chair_outlined,
  'POS & Electronics' => Icons.point_of_sale_outlined,
  _ => Icons.inventory_2_outlined,
};

IconData _statusIcon(AssetStatus status) => switch (status) {
  AssetStatus.active => Icons.check_circle_outline,
  AssetStatus.underRepair => Icons.build_outlined,
  AssetStatus.damaged => Icons.warning_amber_outlined,
  AssetStatus.disposed => Icons.delete_outline,
};

String _money(double amount) => 'Rs. ${amount.toStringAsFixed(2)}';
String _date(DateTime? date) =>
    date == null ? 'No purchase date' : BusinessDate.iso(date);
String _empty(String? value) =>
    value == null || value.trim().isEmpty ? '—' : value.trim();
