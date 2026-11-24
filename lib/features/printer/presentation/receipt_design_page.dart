import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/restaurant_logo.dart';
import '../../orders/data/order_history_repository.dart';
import '../data/printer_service.dart';
import '../data/receipt_settings.dart';
import 'printer_setup_dialog.dart';

class ReceiptDesignPage extends StatefulWidget {
  const ReceiptDesignPage({
    super.key,
    this.navigation,
    this.repository,
    this.printer,
  });

  final Widget? navigation;
  final ReceiptSettingsRepository? repository;
  final PrinterService? printer;

  @override
  State<ReceiptDesignPage> createState() => ReceiptDesignPageState();
}

class ReceiptDesignPageState extends State<ReceiptDesignPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _header = TextEditingController();
  final _footer = TextEditingController();
  ReceiptLayout _layout = ReceiptLayout.classic;
  bool _showLogo = false;
  bool _loading = true;
  bool _saving = false;
  bool _printing = false;
  String? _error;
  String? _notice;

  ReceiptSettingsRepository get _repository =>
      widget.repository ?? const ReceiptSettingsRepository();
  late final PrinterService _printer = widget.printer ?? PrinterService();

  @override
  void initState() {
    super.initState();
    refresh();
    for (final controller in [_name, _address, _phone, _header, _footer]) {
      controller.addListener(_rebuildPreview);
    }
  }

  void _rebuildPreview() {
    if (mounted) setState(() => _notice = null);
  }

  @override
  void dispose() {
    for (final controller in [_name, _address, _phone, _header, _footer]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _apply(await _repository.load());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _apply(ReceiptSettings settings) {
    _name.text = settings.storeName;
    _address.text = settings.address;
    _phone.text = settings.phone;
    _header.text = settings.header;
    _footer.text = settings.footer;
    if (mounted) {
      setState(() {
        _layout = settings.layout;
        _showLogo = settings.showLogo;
      });
    }
  }

  ReceiptSettings get _current => ReceiptSettings(
    storeName: _name.text.trim(),
    address: _address.text.trim(),
    phone: _phone.text.trim(),
    header: _header.text.trim(),
    footer: _footer.text.trim(),
    showLogo: _showLogo,
    layout: _layout,
  );

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      await _repository.save(_current);
      if (mounted) {
        setState(() => _notice = 'Receipt design saved on this device.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _printSample() async {
    if (!_formKey.currentState!.validate() || _printing) return;
    setState(() {
      _printing = true;
      _error = null;
      _notice = null;
    });
    try {
      await _printer.printReceipt(
        orderNumber: 0,
        orderLabel: 'SAMPLE RECEIPT - NOT A SALE',
        dateTime: DateTime.now(),
        lines: const [
          ReceiptLine(
            'Mixed Fried Rice',
            1,
            1150,
            modifiers: [
              ReceiptModifier(
                id: null,
                name: 'Meat portion',
                quantity: 1,
                unitCents: 50000,
              ),
            ],
          ),
          ReceiptLine('Chicken Koththu', 1, 850),
        ],
        subtotal: 2500,
        discount: 100,
        total: 2400,
        cashReceived: 3000,
        receiptSettings: _current,
      );
      if (mounted) {
        setState(
          () =>
              _notice = 'Sample receipt sent to printer. No sale was created.',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Sample print failed: $error');
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final sideBySide = constraints.maxWidth >= 980;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Receipt design',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            const Text(
              'Choose how new and reprinted customer bills look.',
              style: TextStyle(color: Color(0xFF9DAC9E)),
            ),
            if (widget.navigation != null) ...[
              const SizedBox(height: 20),
              widget.navigation!,
            ],
            const SizedBox(height: 20),
            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(40),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (sideBySide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _editor()),
                  const SizedBox(width: 20),
                  Expanded(child: _preview()),
                ],
              )
            else ...[
              _editor(),
              const SizedBox(height: 20),
              _preview(),
            ],
          ],
        ),
      );
    },
  );

  Widget _panel(Widget child) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: AppTheme.posPanel,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFF34433A)),
    ),
    child: child,
  );

  Widget _editor() => _panel(
    Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Printed details',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          const Text(
            'These settings are saved on this device and used for every receipt print.',
            style: TextStyle(color: Color(0xFF9DAC9E)),
          ),
          const SizedBox(height: 20),
          _field(_name, 'Business name', 48, required: true),
          const SizedBox(height: 12),
          _field(_address, 'Address or branch (optional)', 100),
          const SizedBox(height: 12),
          _field(_phone, 'Phone (optional)', 40),
          const SizedBox(height: 12),
          _field(_header, 'Short header message (optional)', 100),
          const SizedBox(height: 12),
          _field(_footer, 'Footer message', 100),
          const SizedBox(height: 16),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Print restaurant logo'),
            subtitle: const Text(
              'Uses the built in logo. Image printing depends on the printer.',
              style: TextStyle(fontSize: 12),
            ),
            value: _showLogo,
            onChanged: (value) => setState(() => _showLogo = value),
          ),
          const SizedBox(height: 14),
          const Text(
            'Bill layout',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _layoutButton(
                ReceiptLayout.classic,
                'Restaurant',
                Icons.receipt_long_outlined,
              ),
              _layoutButton(
                ReceiptLayout.itemized,
                'Itemized',
                Icons.table_rows_outlined,
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: const TextStyle(color: Colors.redAccent)),
          ],
          if (_notice != null) ...[
            const SizedBox(height: 16),
            Text(_notice!, style: const TextStyle(color: AppTheme.posGreen)),
          ],
          const SizedBox(height: 22),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: _saving || _printing
                    ? null
                    : () => _apply(const ReceiptSettings()),
                icon: const Icon(Icons.restart_alt),
                label: const Text('Restore defaults'),
              ),
              OutlinedButton.icon(
                onPressed: _printing
                    ? null
                    : () => showPrinterSetupDialog(context, _printer),
                icon: const Icon(Icons.print_outlined),
                label: const Text('Connect printer'),
              ),
              OutlinedButton.icon(
                onPressed: _saving || _printing ? null : _printSample,
                icon: const Icon(Icons.receipt_long_outlined),
                label: Text(_printing ? 'Printing...' : 'Print sample'),
              ),
              FilledButton.icon(
                onPressed: _saving || _printing ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save design'),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label,
    int maxLength, {
    bool required = false,
  }) => TextFormField(
    controller: controller,
    maxLength: maxLength,
    maxLines: 1,
    decoration: InputDecoration(labelText: label, counterText: ''),
    validator: (_) => required && controller.text.trim().isEmpty
        ? 'Enter the business name'
        : null,
  );

  Widget _layoutButton(ReceiptLayout layout, String label, IconData icon) {
    final selected = _layout == layout;
    return OutlinedButton.icon(
      onPressed: () => setState(() => _layout = layout),
      style: OutlinedButton.styleFrom(
        foregroundColor: selected ? AppTheme.posGreen : const Color(0xFFDDE5DD),
        backgroundColor: selected
            ? AppTheme.posGreen.withValues(alpha: .13)
            : null,
        side: BorderSide(
          color: selected ? AppTheme.posGreen : const Color(0xFF566359),
        ),
      ),
      icon: Icon(icon),
      label: Text(label),
    );
  }

  Widget _preview() {
    final settings = _current;
    const previewText = TextStyle(
      fontFamily: 'monospace',
      color: Color(0xFF27342C),
      fontSize: 12,
    );
    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Live preview',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          const Text(
            'Example bill. Paper width and image quality vary by printer.',
            style: TextStyle(color: Color(0xFF9DAC9E)),
          ),
          const SizedBox(height: 20),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 370),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 26,
                ),
                color: const Color(0xFFFFFCF3),
                child: DefaultTextStyle(
                  style: previewText,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (settings.showLogo) ...[
                        const Center(child: RestaurantLogo(size: 74)),
                        const SizedBox(height: 12),
                      ],
                      Text(
                        settings.storeName.isEmpty
                            ? 'Business name'
                            : settings.storeName,
                        textAlign: TextAlign.center,
                        style: previewText.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      for (final line in [
                        settings.address,
                        settings.phone,
                        settings.header,
                      ])
                        if (line.isNotEmpty)
                          Text(line, textAlign: TextAlign.center),
                      const SizedBox(height: 6),
                      const Text('Order #5225', textAlign: TextAlign.center),
                      const Text(
                        '2026-11-24 12:32',
                        textAlign: TextAlign.center,
                      ),
                      const Divider(color: Color(0xFF778076)),
                      const Text('Order type: TAKEAWAY'),
                      const Text('Payment: CASH'),
                      if (settings.layout == ReceiptLayout.itemized) ...[
                        const Divider(color: Color(0xFF778076)),
                        const _PreviewColumns(
                          item: 'NO ITEM',
                          qty: 'QTY',
                          price: 'PRICE',
                          amount: 'AMOUNT',
                        ),
                        const Divider(color: Color(0xFF778076)),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        settings.layout == ReceiptLayout.itemized
                            ? '1  Mixed Fried Rice'
                            : 'Mixed Fried Rice',
                      ),
                      const SizedBox(height: 4),
                      if (settings.layout == ReceiptLayout.itemized)
                        const _PreviewColumns(
                          qty: '1',
                          price: '1150.00',
                          amount: '1150.00',
                        )
                      else
                        const _PreviewRow('  1 x 1150.00', '1150.00'),
                      const _PreviewRow('  + Meat portion x1', '500.00'),
                      const SizedBox(height: 8),
                      Text(
                        settings.layout == ReceiptLayout.itemized
                            ? '2  Chicken Koththu'
                            : 'Chicken Koththu',
                      ),
                      if (settings.layout == ReceiptLayout.itemized)
                        const _PreviewColumns(
                          qty: '1',
                          price: '850.00',
                          amount: '850.00',
                        )
                      else
                        const _PreviewRow('  1 x 850.00', '850.00'),
                      const Divider(color: Color(0xFF778076)),
                      const _PreviewRow('Subtotal', '2,500.00'),
                      const _PreviewRow('Discount', '-100.00'),
                      const SizedBox(height: 5),
                      const _PreviewRow('TOTAL', '2,400.00', bold: true),
                      const _PreviewRow('Cash received', '3,000.00'),
                      const _PreviewRow('Change', '600.00'),
                      const SizedBox(height: 22),
                      Text(settings.footer, textAlign: TextAlign.center),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow(this.label, this.amount, {this.bold = false});
  final String label;
  final String amount;
  final bool bold;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
      Text(
        amount,
        style: TextStyle(
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    ],
  );
}

class _PreviewColumns extends StatelessWidget {
  const _PreviewColumns({
    this.item = '',
    this.qty = '',
    this.price = '',
    this.amount = '',
  });

  final String item, qty, price, amount;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      _column(item, 5, TextAlign.left),
      _column(qty, 1, TextAlign.right),
      _column(price, 3, TextAlign.right),
      _column(amount, 3, TextAlign.right),
    ],
  );

  Widget _column(String value, int flex, TextAlign align) => Expanded(
    flex: flex,
    child: Text(
      value,
      textAlign: align,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 10),
    ),
  );
}
