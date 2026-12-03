import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_image.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/states.dart';
import '../../catalog/application/catalog_providers.dart';
import '../../catalog/domain/catalog_models.dart';
import '../application/merchant_providers.dart';
import '../data/merchant_repository.dart';
import 'merchant_products_screen.dart';

/// Client-side checks that mirror the backend's zod schema for products.
abstract final class ProductValidators {
  static String? name(String? v) {
    final t = v?.trim() ?? '';
    if (t.length < 2) return 'Enter a product name';
    if (t.length > 120) return 'Keep the name under 120 characters';
    return null;
  }

  static String? price(String? v) {
    final p = parseRupeesToPaise(v ?? '');
    if (p == null) return 'Enter a price like 45 or 45.50';
    if (p < 100) return 'Price must be at least ₹1';
    return null;
  }

  /// MRP is optional; when given it cannot be lower than the selling price.
  static String? mrp(String? v, String priceText) {
    if (v == null || v.trim().isEmpty) return null;
    final mrp = parseRupeesToPaise(v);
    if (mrp == null) return 'Enter an amount like 50';
    final price = parseRupeesToPaise(priceText);
    if (price != null && mrp < price) return 'MRP cannot be lower than the price';
    return null;
  }

  static String? wholeNumber(String? v, {int min = 0, int max = 100000}) {
    final n = int.tryParse(v?.trim() ?? '');
    if (n == null || n < min || n > max) return 'Enter a number from $min to $max';
    return null;
  }
}

class ProductFormScreen extends ConsumerWidget {
  const ProductFormScreen({super.key, this.productId});
  final String? productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (productId == null) return const _ProductForm(product: null);
    final async = ref.watch(merchantProductProvider(productId!));
    return async.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorView(error: e, onRetry: () => ref.invalidate(merchantProductProvider(productId!))),
      ),
      data: (p) => _ProductForm(product: p),
    );
  }
}

class _ProductForm extends ConsumerStatefulWidget {
  const _ProductForm({required this.product});
  final Product? product;

  @override
  ConsumerState<_ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends ConsumerState<_ProductForm> {
  final _form = GlobalKey<FormState>();
  late Product? _product = widget.product;
  late final _name = TextEditingController(text: _product?.name);
  late final _description = TextEditingController(text: _product?.description);
  late final _unit = TextEditingController(text: _product?.unitLabel ?? '1 pc');
  late final _price = TextEditingController(text: _product == null ? '' : paiseToInput(_product!.pricePaise));
  late final _mrp = TextEditingController(text: _product == null ? '' : paiseToInput(_product!.mrpPaise));
  late final _stock = TextEditingController(text: '${_product?.stockQuantity ?? 0}');
  late final _lowStock = TextEditingController(text: '${_product?.lowStockThreshold ?? 5}');
  late final _maxPerOrder = TextEditingController(text: '${_product?.maxPerOrder ?? 10}');
  late int? _categoryId = _product?.categoryId;
  late bool _active = _product?.isActive ?? true;
  late bool _featured = _product?.isFeatured ?? false;
  bool _saving = false;
  // Validate on submit first, then live, so a fixed field clears its error as the user types.
  bool _submitted = false;
  bool _uploading = false;
  Map<String, String> _serverErrors = const {};

  bool get _editing => _product != null;

  @override
  void dispose() {
    for (final c in [_name, _description, _unit, _price, _mrp, _stock, _lowStock, _maxPerOrder]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _serverErrors = const {};
      _submitted = true;
    });
    if (!_form.currentState!.validate()) return;
    final price = parseRupeesToPaise(_price.text)!;
    final mrp = _mrp.text.trim().isEmpty ? price : parseRupeesToPaise(_mrp.text)!;
    final fields = <String, Object?>{
      'category_id': _categoryId,
      'name': _name.text.trim(),
      'description': _description.text.trim(),
      'unit_label': _unit.text.trim(),
      'price_paise': price,
      'mrp_paise': mrp,
      'low_stock_threshold': int.parse(_lowStock.text),
      'max_per_order': int.parse(_maxPerOrder.text),
      'is_active': _active,
      'is_featured': _featured,
      if (!_editing) 'stock_quantity': int.parse(_stock.text),
    };
    setState(() => _saving = true);
    final repo = ref.read(merchantRepositoryProvider);
    try {
      final saved = _editing ? await repo.updateProduct(_product!.id, fields) : await repo.createProduct(fields);
      invalidateCatalogue(ref);
      if (!mounted) return;
      if (_editing) {
        showAppSnack(context, 'Saved');
        context.pop();
      } else {
        // Photos can only be attached to a saved product, so continue on the edit screen.
        showAppSnack(context, 'Product added. Now add a photo.');
        context.pushReplacement('/merchant/products/${saved.id}/edit');
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _serverErrors = e.fieldErrors);
      if (e.fieldErrors.isEmpty) showAppSnack(context, e.message, error: true);
      _form.currentState!.validate();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addPhoto(ImageSource source) async {
    final picked = await ImagePicker().pickImage(source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
    if (picked == null) return;
    setState(() => _uploading = true);
    try {
      final updated = await ref.read(merchantRepositoryProvider).uploadImage(_product!.id, picked.path);
      invalidateCatalogue(ref);
      if (mounted) setState(() => _product = updated);
    } on ApiException catch (e) {
      if (mounted) showAppSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _removePhoto(ProductImage image) async {
    try {
      final updated = await ref.read(merchantRepositoryProvider).deleteImage(_product!.id, image.id);
      invalidateCatalogue(ref);
      if (mounted) setState(() => _product = updated);
    } on ApiException catch (e) {
      if (mounted) showAppSnack(context, e.message, error: true);
    }
  }

  String? _server(String field, String? local) => local ?? _serverErrors[field];

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    final p = _product;

    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit product' : 'New product')),
      body: Form(
        key: _form,
        autovalidateMode: _submitted ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
        child: ListView(
          padding: const EdgeInsets.all(Space.md),
          children: [
            if (_editing) ...[
              const _Section('Photos'),
              SizedBox(
                height: 96,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final img in p!.images)
                      Padding(
                        padding: const EdgeInsets.only(right: Space.xs),
                        child: Stack(
                          children: [
                            SizedBox(
                              width: 96,
                              height: 96,
                              child: AppImage(url: img.url, borderRadius: BorderRadius.circular(Radii.sm)),
                            ),
                            Positioned(
                              top: 2,
                              right: 2,
                              child: IconButton.filledTonal(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Remove photo',
                                onPressed: () => _removePhoto(img),
                                icon: const Icon(Icons.close_rounded, size: 16),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (p.images.length < 6)
                      _AddPhotoTile(uploading: _uploading, onPick: (source) => _addPhoto(source)),
                  ],
                ),
              ),
              const SizedBox(height: Space.xs),
              const Text('JPEG, PNG or WebP up to 5 MB. The first photo is shown in the shop.', style: AppText.caption),
            ],
            const _Section('Details'),
            TextFormField(
              key: const Key('product-name'),
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Product name'),
              validator: (v) => _server('name', ProductValidators.name(v)),
            ),
            const SizedBox(height: Space.sm),
            DropdownButtonFormField<int>(
              key: const Key('product-category'),
              initialValue: _categoryId,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [for (final c in categories) DropdownMenuItem(value: c.id, child: Text(c.name))],
              onChanged: (v) => setState(() => _categoryId = v),
              validator: (v) => _server('category_id', v == null ? 'Choose a category' : null),
            ),
            const SizedBox(height: Space.sm),
            TextFormField(
              controller: _unit,
              decoration: const InputDecoration(labelText: 'Pack size', hintText: 'e.g. 500 g, 1 L, 6 pcs'),
              validator: (v) => _server('unit_label', (v?.trim().isEmpty ?? true) ? 'Enter the pack size' : null),
            ),
            const SizedBox(height: Space.sm),
            TextFormField(
              controller: _description,
              maxLines: 3,
              maxLength: 1000,
              decoration: const InputDecoration(labelText: 'Description (optional)'),
            ),
            const _Section('Pricing'),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    key: const Key('product-price'),
                    controller: _price,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Selling price', prefixText: '₹ '),
                    validator: (v) => _server('price_paise', ProductValidators.price(v)),
                  ),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: TextFormField(
                    controller: _mrp,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'MRP (optional)', prefixText: '₹ '),
                    validator: (v) => _server('mrp_paise', ProductValidators.mrp(v, _price.text)),
                  ),
                ),
              ],
            ),
            const _Section('Inventory'),
            if (_editing)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: Text('${p!.stockQuantity} in stock', style: AppText.bodyStrong),
                  subtitle: const Text('Stock is updated separately so it can\'t clash with live orders'),
                  trailing: TextButton(
                    onPressed: () async {
                      final updated = await showStockSheet(context, ref, p);
                      if (updated != null) {
                        invalidateCatalogue(ref);
                        setState(() => _product = updated);
                      }
                    },
                    child: const Text('Update'),
                  ),
                ),
              )
            else
              TextFormField(
                key: const Key('product-stock'),
                controller: _stock,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Opening stock'),
                validator: (v) => _server('stock_quantity', ProductValidators.wholeNumber(v)),
              ),
            const SizedBox(height: Space.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _lowStock,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'Low-stock alert at'),
                    validator: (v) => _server('low_stock_threshold', ProductValidators.wholeNumber(v, max: 1000)),
                  ),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: TextFormField(
                    controller: _maxPerOrder,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'Max per order'),
                    validator: (v) => _server('max_per_order', ProductValidators.wholeNumber(v, min: 1, max: 100)),
                  ),
                ),
              ],
            ),
            const _Section('Visibility'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _active,
              onChanged: (v) => setState(() => _active = v),
              title: const Text('Show in shop'),
              subtitle: const Text('Hidden products can\'t be ordered'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _featured,
              onChanged: (v) => setState(() => _featured = v),
              title: const Text('Feature on the home screen'),
            ),
            const SizedBox(height: Space.md),
            PrimaryButton(
              key: const Key('save-product'),
              label: _editing ? 'Save changes' : 'Add product',
              loading: _saving,
              onPressed: _saving ? null : _save,
            ),
            const SizedBox(height: Space.xl),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.lg, bottom: Space.sm),
    child: Text(title.toUpperCase(), style: AppText.overline),
  );
}

class _AddPhotoTile extends StatelessWidget {
  const _AddPhotoTile({required this.uploading, required this.onPick});
  final bool uploading;
  final ValueChanged<ImageSource> onPick;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 96,
      height: 96,
      child: Material(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(Radii.sm),
        child: InkWell(
          key: const Key('add-photo'),
          borderRadius: BorderRadius.circular(Radii.sm),
          onTap: uploading
              ? null
              : () async {
                  final source = await showModalBottomSheet<ImageSource>(
                    context: context,
                    builder: (c) => SafeArea(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ListTile(
                            leading: const Icon(Icons.photo_library_outlined),
                            title: const Text('Choose from gallery'),
                            onTap: () => Navigator.pop(c, ImageSource.gallery),
                          ),
                          ListTile(
                            leading: const Icon(Icons.photo_camera_outlined),
                            title: const Text('Take a photo'),
                            onTap: () => Navigator.pop(c, ImageSource.camera),
                          ),
                        ],
                      ),
                    ),
                  );
                  if (source != null) onPick(source);
                },
          child: Center(
            child: uploading
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_a_photo_outlined, color: AppColors.brand),
                      SizedBox(height: 4),
                      Text('Add photo', style: AppText.caption),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
