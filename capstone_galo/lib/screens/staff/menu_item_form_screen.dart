import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/food_item.dart';
import '../../services/menu_service.dart';

/// Highest price staff can enter; anything above is almost surely a typo.
const maxPrice = 10000;

// Plain pesos with up to 2 decimals (rejects NaN, Infinity and 1e9).
final _priceFormat = RegExp(r'^\d+(\.\d{1,2})?$');

/// Form validator for a menu price in pesos.
String? validatePrice(String? value) {
  final text = value?.trim() ?? '';
  final price = _priceFormat.hasMatch(text) ? double.parse(text) : null;
  if (price == null || price <= 0) return 'Enter a price like 45 or 45.50';
  if (price > maxPrice) return 'Price must be ₱$maxPrice or less';
  return null;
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
  late bool _available = widget.item?.available ?? true;
  bool _saving = false;

  bool get _isEdit => widget.item != null;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _category.dispose();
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
      category: _category.text.trim(),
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete item?'),
        content: Text(
          '"${widget.item!.name}" will be removed from the menu. '
          'Past orders are not affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await service.deleteItem(widget.item!.id);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
            TextFormField(
              controller: _category,
              decoration: const InputDecoration(
                labelText: 'Category',
                helperText: 'e.g. Meals, Snacks, Drinks',
              ),
              textCapitalization: TextCapitalization.words,
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _imageUrl,
              decoration: const InputDecoration(
                labelText: 'Image URL (optional)',
              ),
              keyboardType: TextInputType.url,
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
              onChanged: (v) => setState(() => _available = v),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: _saving ? null : _save,
              child: Text(_isEdit ? 'Save changes' : 'Add to menu'),
            ),
          ],
        ),
      ),
    );
  }
}
