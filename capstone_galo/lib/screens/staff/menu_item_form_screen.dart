import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/food_item.dart';
import '../../services/menu_service.dart';

/// Highest price staff can enter; anything above is almost surely a typo.
const maxPrice = 10000;

// Plain pesos with up to 2 decimals (rejects NaN, Infinity and 1e9).
final _priceFormat = RegExp(r'^\d+(\.\d{1,2})?$');

/// The existing spelling of [typed] if it matches a known category ignoring
/// case ("meals" → "Meals"), so typos don't split one category into two.
String matchCategory(String typed, Iterable<String> known) {
  final t = typed.trim();
  return known.firstWhere(
    (c) => c.toLowerCase() == t.toLowerCase(),
    orElse: () => t,
  );
}

/// Form validator for a menu price in pesos.
String? validatePrice(String? value) {
  final text = value?.trim() ?? '';
  final price = _priceFormat.hasMatch(text) ? double.parse(text) : null;
  if (price == null || price <= 0) return 'Enter a price like 45 or 45.50';
  if (price > maxPrice) return 'Price must be ₱$maxPrice or less';
  return null;
}

/// Form validator for the optional photo link.
String? validateImageUrl(String? value) {
  final url = value?.trim() ?? '';
  if (url.isEmpty) return null;
  final uri = Uri.tryParse(url);
  final ok =
      uri != null &&
      uri.host.isNotEmpty &&
      (uri.isScheme('https') || uri.isScheme('http'));
  return ok ? null : 'Paste a link that starts with https://';
}

/// Add a new menu item (when [item] is null) or edit an existing one.
class MenuItemFormScreen extends StatefulWidget {
  const MenuItemFormScreen({super.key, this.item});

  final FoodItem? item;

  @override
  State<MenuItemFormScreen> createState() => _MenuItemFormScreenState();
}

class _MenuItemFormScreenState extends State<MenuItemFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item?.name);
  late final _price = TextEditingController(
    text: widget.item == null ? '' : widget.item!.price.toStringAsFixed(2),
  );
  late final _category = TextEditingController(
    text: widget.item?.category ?? 'Meals',
  );
  late final _imageUrl = TextEditingController(text: widget.item?.imageUrl);
  late final _description = TextEditingController(
    text: widget.item?.description,
  );
  final _categoryFocus = FocusNode();
  late bool _available = widget.item?.available ?? true;
  bool _saving = false;

  /// True once anything was edited, so Back asks before throwing it away.
  bool _dirty = false;

  /// Categories already on the menu, suggested while typing.
  List<String> _categories = const [];

  bool get _isEdit => widget.item != null;

  @override
  void initState() {
    super.initState();
    context.read<MenuService>().watchMenu().first.then(
      (items) {
        if (!mounted) return;
        setState(
          () =>
              _categories = {for (final i in items) i.category}.toList()
                ..sort(),
        );
      },
      // Suggestions are optional; the field still works without them.
      onError: (Object e) => debugPrint('No category suggestions: $e'),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _category.dispose();
    _categoryFocus.dispose();
    _imageUrl.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final service = context.read<MenuService>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final url = _imageUrl.text.trim();
    final description = _description.text.trim();
    final item = FoodItem(
      id: widget.item?.id ?? '',
      name: _name.text.trim(),
      price: double.parse(_price.text.trim()),
      category: matchCategory(_category.text, _categories),
      imageUrl: url.isEmpty ? null : url,
      description: description.isEmpty ? null : description,
      available: _available,
    );
    setState(() => _saving = true);
    try {
      _isEdit
          ? await service.updateItem(
              item,
              keepAvailability: _available == widget.item!.available,
            )
          : await service.addItem(item);
      messenger.showSnackBar(
        SnackBar(content: Text(_isEdit ? 'Saved.' : 'Added ${item.name}.')),
      );
      navigator.pop();
    } catch (_) {
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't save. Please try again.")),
      );
    }
  }

  Future<void> _delete() async {
    final service = context.read<MenuService>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final name = widget.item!.name;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_outline),
        title: const Text('Delete item?'),
        content: Text(
          '"$name" will be removed from the menu. '
          'Past orders are not affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await service.deleteItem(widget.item!.id);
      messenger.showSnackBar(SnackBar(content: Text('Deleted $name.')));
      navigator.pop();
    } catch (_) {
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't delete. Please try again.")),
      );
    }
  }

  /// Back with unsaved edits: ask first.
  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your edits to this item will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    // Navigator.pop skips the PopScope check, so no need to reset _dirty.
    if (discard == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isEdit ? 'Edit Item' : 'Add Item'),
          actions: [
            if (_isEdit)
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline),
                onPressed: _saving ? null : _delete,
              ),
          ],
        ),
        body: Form(
          key: _formKey,
          onChanged: () {
            if (!_dirty) setState(() => _dirty = true);
          },
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Name'),
                textCapitalization: TextCapitalization.words,
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _price,
                decoration: const InputDecoration(
                  labelText: 'Price',
                  prefixText: '₱ ',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: validatePrice,
              ),
              const SizedBox(height: 16),
              Autocomplete<String>(
                textEditingController: _category,
                focusNode: _categoryFocus,
                optionsBuilder: (value) {
                  final typed = value.text.trim().toLowerCase();
                  return _categories.where(
                    (c) => c.toLowerCase().contains(typed),
                  );
                },
                fieldViewBuilder: (context, controller, focusNode, onSubmit) =>
                    TextFormField(
                      controller: controller,
                      focusNode: focusNode,
                      decoration: const InputDecoration(
                        labelText: 'Category',
                        helperText: 'Pick one or type a new category',
                      ),
                      textCapitalization: TextCapitalization.words,
                      onFieldSubmitted: (_) => onSubmit(),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _imageUrl,
                decoration: const InputDecoration(
                  labelText: 'Image URL (optional)',
                ),
                keyboardType: TextInputType.url,
                validator: validateImageUrl,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _description,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                ),
                textCapitalization: TextCapitalization.sentences,
                minLines: 2,
                maxLines: 4,
                maxLength: 200,
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                title: const Text('Available'),
                subtitle: const Text('Turn off to show as sold out'),
                value: _available,
                onChanged: (v) => setState(() {
                  _available = v;
                  _dirty = true;
                }),
              ),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : Text(_isEdit ? 'Save changes' : 'Add to menu'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
