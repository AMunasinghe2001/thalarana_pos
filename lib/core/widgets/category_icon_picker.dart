import 'package:flutter/material.dart';
import '../presentation/category_icons.dart';
import '../presentation/category_symbol.dart';
import '../theme/app_theme.dart';

class CategoryIconPicker extends StatefulWidget {
  const CategoryIconPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final String value;
  final ValueChanged<String>? onChanged;
  @override
  State<CategoryIconPicker> createState() => _CategoryIconPickerState();
}

class _CategoryIconPickerState extends State<CategoryIconPicker> {
  String _search = '';
  String _group = 'All';
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final choices = CategoryIcons.choices
        .where(
          (choice) =>
              (_group == 'All' || choice.group == _group) &&
              '${choice.label} ${choice.key} ${choice.keywords}'
                  .toLowerCase()
                  .contains(_search.toLowerCase().trim()),
        )
        .toList();
    final selectedChoice = CategoryIcons.resolve(widget.value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            CategorySymbol(
              iconKey: selectedChoice.key,
              color: AppTheme.posGreen,
              size: 22,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                'Selected: ${selectedChoice.label}',
                style: const TextStyle(color: AppTheme.posGreen, fontSize: 12),
              ),
            ),
            Text(
              '${CategoryIcons.choices.length} icons',
              style: const TextStyle(color: Color(0xFF99A69B), fontSize: 11),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          enabled: widget.onChanged != null,
          onChanged: (text) => setState(() {
            _search = text;
            _page = 0;
          }),
          decoration: InputDecoration(
            prefixIcon: Icon(Icons.search),
            suffixIcon: IconButton(
              tooltip: 'Clear search',
              onPressed: () => setState(() {
                _search = '';
                _page = 0;
              }),
              icon: const Icon(Icons.close),
            ),
            hintText: 'Search rice, koththu, drinks…',
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children:
              ['All', 'Meals', 'Bakery & snacks', 'Drinks', 'Sweets', 'Other']
                  .map(
                    (group) => ChoiceChip(
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      label: Text(group, style: const TextStyle(fontSize: 11)),
                      selected: _group == group,
                      onSelected: widget.onChanged == null
                          ? null
                          : (_) => setState(() {
                              _group = group;
                              _page = 0;
                            }),
                    ),
                  )
                  .toList(),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            final columns = ((box.maxWidth - 12) / 100).floor().clamp(2, 5);
            final perPage = columns * 2;
            final pages = (choices.length / perPage).ceil().clamp(1, 100);
            final page = _page.clamp(0, pages - 1);
            final visible = choices.skip(page * perPage).take(perPage).toList();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Whole rows only, no inner scroll viewport cutting through cards.
                SizedBox(
                  // Keep the two icon rows compact enough for the category
                  // form to fit a tablet viewport without a form scrollbar.
                  height: 154,
                  child: visible.isEmpty
                      ? const Center(child: Text('No icons match your search.'))
                      : GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                mainAxisExtent: 72,
                                mainAxisSpacing: 6,
                                crossAxisSpacing: 8,
                              ),
                          itemCount: visible.length,
                          itemBuilder: (context, index) =>
                              _tile(visible[index]),
                        ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        choices.isEmpty
                            ? '0 matches'
                            : '${page * perPage + 1}–${page * perPage + visible.length} of ${choices.length}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF99A69B),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Previous icons',
                      onPressed: widget.onChanged == null || page == 0
                          ? null
                          : () => setState(() => _page = page - 1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Text(
                      '${page + 1} / $pages',
                      style: const TextStyle(fontSize: 12),
                    ),
                    IconButton(
                      tooltip: 'Next icons',
                      onPressed: widget.onChanged == null || page + 1 >= pages
                          ? null
                          : () => setState(() => _page = page + 1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _tile(CategoryIconChoice choice) {
    final selected = CategoryIcons.resolve(widget.value).key == choice.key;
    final palette = PosPalette.of(context);
    return Semantics(
      selected: selected,
      button: true,
      label: choice.label,
      child: Material(
        color: selected
            ? AppTheme.posGreen.withValues(alpha: .12)
            : palette.field,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? AppTheme.posGreen : palette.border,
          ),
        ),
        child: InkWell(
          onTap: widget.onChanged == null
              ? null
              : () => widget.onChanged!(choice.key),
          child: Stack(
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CategorySymbol(
                        iconKey: choice.key,
                        size: 22,
                        color: selected
                            ? AppTheme.posGreen
                            : palette.dark
                            ? const Color(0xFFBCD2BE)
                            : palette.accent,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        choice.label,
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9,
                          color: selected ? AppTheme.posGreen : palette.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (selected)
                const Positioned(
                  right: 5,
                  top: 5,
                  child: Icon(
                    Icons.check_circle,
                    size: 14,
                    color: AppTheme.posGreen,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
