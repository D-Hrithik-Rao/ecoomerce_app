import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/constants/admin_config.dart';
import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/domain/product/product_gender.dart';
import 'package:babli_fashion/presentation/admin/bloc/admin_nav_cubit.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_app_bar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/product_editor_cubit.dart';
import '../bloc/product_editor_state.dart';
import '../helpers/admin_image_picker.dart';
import '../helpers/admin_nav_lookup.dart';
import '../helpers/form_values.dart';
import '../helpers/sku_input_formatter.dart';
import '../widgets/admin_form_theme.dart';
import '../widgets/editor/product_colors_field.dart';
import '../widgets/editor/product_images_field.dart';
import '../widgets/editor/product_sizes_field.dart';
import '../widgets/editor/product_try_on_field.dart';
import '../widgets/image_url_dialog.dart';

/// Creates a product ([product] == null, with a fresh id from
/// CreateProductDraftUseCase) or edits one. Pops `true` after a successful
/// save so the list that opened it can refresh.
///
/// Routes pushed from the admin shell do not inherit its [AdminNavCubit], so
/// push the page inside `BlocProvider.value(value: context.read<AdminNavCubit>(), ...)`;
/// without it the "Open Categories" link is hidden.
class AdminProductEditorPage extends StatelessWidget {
  final ProductEntity ? product;

  const AdminProductEditorPage({this.product, super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => ProductEditorCubit(product: product)..init(),
      child: _ProductEditorView(isNew: product == null),
    );
  }
}

class _ProductEditorView extends StatelessWidget {
  final bool isNew;

  const _ProductEditorView({required this.isNew});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ProductEditorCubit, ProductEditorState>(
      buildWhen: (previous, current) => previous.runtimeType != current.runtimeType,
      builder: (context, state) {
        if (state is ProductEditorReady) return _ProductForm(isNew: isNew);
        return Scaffold(
          appBar: AdminAppBar(
            title: isNew ? 'New product' : 'Edit product',
            showAccountMenu: false,
          ),
          body: state is ProductEditorLoadFailure
            ? AdminErrorView(
                message: state.errorMessage,
                onRetry: () => context.read<ProductEditorCubit>().init(),
              )
            : const AdminLoadingView(message: 'Preparing the editor…'),
        );
      },
    );
  }
}

class _ProductForm extends StatefulWidget {
  final bool isNew;

  const _ProductForm({required this.isNew});

  @override
  State<_ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<_ProductForm> {
  late final ProductEditorCubit _cubit = context.read<ProductEditorCubit>();

  late final TextEditingController _title;
  late final TextEditingController _sku;
  late final TextEditingController _price;
  late final TextEditingController _discount;
  late final TextEditingController _sales;
  late final TextEditingController _stock;
  late final TextEditingController _description;

  final GlobalKey _basicsKey = GlobalKey();
  final GlobalKey _pricingKey = GlobalKey();
  final GlobalKey _imagesKey = GlobalKey();
  final GlobalKey _tryOnKey = GlobalKey();
  final GlobalKey _sizesKey = GlobalKey();
  final GlobalKey _colorsKey = GlobalKey();
  final GlobalKey _inventoryKey = GlobalKey();
  final GlobalKey _descriptionKey = GlobalKey();

  static final _amountFormatters = <TextInputFormatter>[
    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
    LengthLimitingTextInputFormatter(11),
  ];

  @override
  void initState() {
    super.initState();
    var draft = (_cubit.state as ProductEditorReady).draft;
    _title = TextEditingController(text: draft.title);
    _sku = TextEditingController(text: draft.sku);
    _price = TextEditingController(text: formatAmountInput(draft.price));
    _discount = TextEditingController(text: formatAmountInput(draft.discountedPrice));
    _sales = TextEditingController(text: draft.salesNumber == 0 ? '' : '${draft.salesNumber}');
    _stock = TextEditingController(text: draft.stock?.toString() ?? '');
    _description = TextEditingController(text: draft.description);
  }

  @override
  void dispose() {
    for (var controller in [_title, _sku, _price, _discount, _sales, _stock, _description]) {
      controller.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------ Leaving

  Future<bool> _confirmDiscard(ProductEditorReady state) async {
    if (!state.dirty && !state.uploading) return true;
    return showConfirmDialog(
      context,
      title: 'Discard changes?',
      message: state.uploading
        ? 'An image is still uploading. If you leave now, the changes to this product will be lost.'
        : 'Your changes to this product have not been saved.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
      destructive: true,
    );
  }

  Future<void> _onPopBlocked() async {
    var state = _cubit.state;
    if (state is! ProductEditorReady) {
      Navigator.of(context).pop(false);
      return;
    }
    if (state.saving) {
      showAdminMessage(context, 'Saving the product, please wait.');
      return;
    }
    if (await _confirmDiscard(state) && mounted) Navigator.of(context).pop(false);
  }

  Future<void> _openCategories() async {
    var nav = maybeAdminNav(context);
    var state = _cubit.state;
    if (state is ProductEditorReady) {
      if (state.saving) return;
      if (!await _confirmDiscard(state) || !mounted) return;
    }
    Navigator.of(context).pop(false);
    nav?.select(AdminTab.categories);
  }

  // ------------------------------------------------------------ Actions

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    var result = await _cubit.save();
    if (!mounted) return;
    if (result == null) {
      showAdminMessage(context, 'Some fields need attention. Check the highlighted fields.', isError: true);
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToFirstError());
      return;
    }
    result.fold(
      (error) {
        showAdminMessage(context, error, isError: true);
        // An SKU used by another product is also shown at the SKU field.
        if (ProductDraftValidator.isSkuInUse(error)) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToFirstError());
        }
      },
      (saved) {
        var name = saved.title.trim().isEmpty ? 'The product' : '"${saved.title.trim()}"';
        var visibility = saved.archived
          ? 'It is archived, so customers will not see it until you restore it.'
          : 'It is now visible in the store.';
        showAdminMessage(
          context,
          widget.isNew ? '$name was created. $visibility' : 'Changes to $name were saved. $visibility',
        );
        Navigator.of(context).pop(true);
      },
    );
  }

  void _scrollToFirstError() {
    var state = _cubit.state;
    if (!mounted || state is! ProductEditorReady) return;
    var sections = <(String, GlobalKey)>[
      (ProductDraftValidator.fieldTitle, _basicsKey),
      (ProductDraftValidator.fieldSku, _basicsKey),
      (ProductDraftValidator.fieldCategory, _basicsKey),
      (ProductDraftValidator.fieldGender, _basicsKey),
      (ProductDraftValidator.fieldPrice, _pricingKey),
      (ProductDraftValidator.fieldDiscountedPrice, _pricingKey),
      (ProductDraftValidator.fieldImages, _imagesKey),
      (ProductDraftValidator.fieldTryOnImage, _tryOnKey),
      (ProductDraftValidator.fieldSizes, _sizesKey),
      (ProductDraftValidator.fieldColors, _colorsKey),
      (ProductDraftValidator.fieldStock, _inventoryKey),
      (ProductDraftValidator.fieldSalesNumber, _inventoryKey),
      (ProductDraftValidator.fieldDescription, _descriptionKey),
    ];
    for (var (field, key) in sections) {
      if (!state.errors.containsKey(field)) continue;
      var target = key.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
          alignment: 0.05,
        );
      }
      return;
    }
  }

  Future<void> _uploadImage() async {
    var picked = await pickAdminImage();
    if (picked == null || !mounted) return;
    var image = picked.fold<PickedImage?>(
      (error) {
        showAdminMessage(context, error, isError: true);
        return null;
      },
      (image) => image,
    );
    if (image == null) return;
    var error = await _cubit.uploadImage(image);
    if (!mounted) return;
    if (error == null) {
      showAdminMessage(context, 'Image uploaded. Save the product to keep it.');
    } else {
      showAdminMessage(context, withUrlFallbackHint(error, 'You can still add images by URL.'), isError: true);
    }
  }

  Future<void> _uploadTryOnImage() async {
    var picked = await pickAdminImage(keepOriginal: true);
    if (picked == null || !mounted) return;
    var image = picked.fold<PickedImage?>(
      (error) {
        showAdminMessage(context, error, isError: true);
        return null;
      },
      (image) => image,
    );
    if (image == null) return;
    var error = await _cubit.uploadTryOnImage(image);
    if (!mounted) return;
    if (error == null) {
      showAdminMessage(context, 'Try-on image uploaded. Save the product to keep it.');
    } else {
      showAdminMessage(context, withUrlFallbackHint(error, 'You can still add the image by URL.'), isError: true);
    }
  }

  Future<void> _addTryOnImageUrl() async {
    var url = await showImageUrlDialog(
      context,
      title: 'Try-on image URL',
      message: 'A PNG of only the garment on a transparent background. The link must start with https://.',
      confirmLabel: 'Use image',
    );
    if (url == null || !mounted) return;
    var error = _cubit.setTryOnImageUrl(url);
    if (error != null) showAdminMessage(context, error, isError: true);
  }

  Future<void> _addImageUrl() async {
    var url = await showImageUrlDialog(context);
    if (url == null || !mounted) return;
    var error = _cubit.addImageUrl(url);
    if (error != null) showAdminMessage(context, error, isError: true);
  }

  Future<void> _addColor() async {
    var state = _cubit.state;
    if (state is! ProductEditorReady) return;
    var color = await showAddColorSheet(context, existing: state.draft.colors);
    if (color == null || !mounted) return;
    var error = _cubit.addColor(color);
    if (error != null) showAdminMessage(context, error, isError: true);
  }

  Future<void> _editColor(int index) async {
    var state = _cubit.state;
    if (state is! ProductEditorReady || index >= state.draft.colors.length) return;
    var color = await showColorDialog(context, initial: state.draft.colors[index]);
    if (color == null || !mounted) return;
    var error = _cubit.updateColor(index, color);
    if (error != null) showAdminMessage(context, error, isError: true);
  }

  // -------------------------------------------------------------- Build

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ProductEditorCubit, ProductEditorState>(
      builder: (context, state) {
        if (state is! ProductEditorReady) return const SizedBox.shrink();
        var canLeave = !state.dirty && !state.uploading && !state.saving;
        return PopScope(
          canPop: canLeave,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) _onPopBlocked();
          },
          child: Scaffold(
            appBar: AdminAppBar(
              title: widget.isNew ? 'New product' : 'Edit product',
              showAccountMenu: false,
            ),
            body: AdminFormTheme(
              child: AbsorbPointer(
                absorbing: state.saving,
                child: _form(state),
              ),
            ),
            bottomNavigationBar: _saveBar(state),
          ),
        );
      },
    );
  }

  Widget _form(ProductEditorReady state) {
    var palette = context.palette;
    var draft = state.draft;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_cubit.needsSku) ...[
                AdminNotice(
                  icon: Icons.info_outline_rounded,
                  color: palette.info,
                  message: 'This product has no SKU yet. Add one to save your changes.',
                ),
                const SizedBox(height: 16),
              ],
              if (draft.archived) ...[
                AdminNotice(
                  icon: Icons.visibility_off_outlined,
                  color: palette.warning,
                  message: 'This product is archived: it is hidden from the store listings and search. '
                    'Turn off "Hidden from store" below to list it again.',
                ),
                const SizedBox(height: 16),
              ],
              AdminSection(
                key: _basicsKey,
                title: 'Basics',
                child: _basics(state),
              ),
              const SizedBox(height: 16),
              AdminSection(
                key: _pricingKey,
                title: 'Pricing',
                child: _pricing(state),
              ),
              const SizedBox(height: 16),
              AdminSection(
                key: _imagesKey,
                title: 'Images (optional)',
                trailing: _counter(draft.images.length, ProductDraftValidator.maxImages),
                child: ProductImagesField(
                  images: draft.images,
                  uploadsInProgress: state.uploadsInProgress,
                  errorText: state.errorFor(ProductDraftValidator.fieldImages),
                  onUpload: _uploadImage,
                  onAddUrl: _addImageUrl,
                  onRemove: _cubit.removeImage,
                  onMove: _cubit.moveImage,
                ),
              ),
              const SizedBox(height: 16),
              AdminSection(
                key: _tryOnKey,
                title: 'Try-on image (optional)',
                child: ProductTryOnField(
                  url: draft.tryOnImage,
                  uploading: state.tryOnUploading,
                  errorText: state.errorFor(ProductDraftValidator.fieldTryOnImage),
                  onUpload: _uploadTryOnImage,
                  onAddUrl: _addTryOnImageUrl,
                  onRemove: _cubit.removeTryOnImage,
                ),
              ),
              const SizedBox(height: 16),
              AdminSection(
                key: _sizesKey,
                title: 'Sizes',
                trailing: _counter(draft.sizes.length, ProductDraftValidator.maxSizes),
                child: ProductSizesField(
                  sizes: draft.sizes,
                  errorText: state.errorFor(ProductDraftValidator.fieldSizes),
                  onAdd: _cubit.addSize,
                  onRemove: _cubit.removeSize,
                ),
              ),
              const SizedBox(height: 16),
              AdminSection(
                key: _colorsKey,
                title: 'Colors',
                trailing: _counter(draft.colors.length, ProductDraftValidator.maxColors),
                child: ProductColorsField(
                  colors: draft.colors,
                  errorText: state.errorFor(ProductDraftValidator.fieldColors),
                  onAdd: _addColor,
                  onEdit: _editColor,
                  onRemove: _cubit.removeColor,
                ),
              ),
              const SizedBox(height: 16),
              AdminSection(
                key: _inventoryKey,
                title: 'Inventory & sales',
                child: _inventory(state),
              ),
              const SizedBox(height: 16),
              AdminSection(
                key: _descriptionKey,
                title: 'Description',
                child: _descriptionField(state),
              ),
              const SizedBox(height: 16),
              AdminSection(
                title: 'Visibility',
                child: _switchTile(
                  title: 'Hidden from store (archived)',
                  subtitle: draft.archived
                    ? 'Hidden from the store listings and search; customers who already have it in their bag '
                      'or favorites can still order it. It stays in your catalog and past orders are not affected.'
                    : 'The product is listed in the store.',
                  value: draft.archived,
                  onChanged: _cubit.setArchived,
                ),
              ),
              if (!widget.isNew) ...[
                const SizedBox(height: 16),
                AdminSection(
                  title: 'Details',
                  child: Column(
                    children: [
                      AdminInfoRow(label: 'Product ID', value: draft.productId),
                      AdminInfoRow(
                        label: 'Created',
                        value: AdminFormat.dateTime(draft.createdDate?.toDate()),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _counter(int count, int max) {
    return Text(
      '$count/$max',
      style: TextStyle(color: context.palette.textMuted, fontSize: 13),
    );
  }

  Widget _label(String text) {
    return Text(
      text,
      style: TextStyle(
        color: context.palette.textMuted,
        fontSize: 13,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  Widget _switchTile({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    var palette = context.palette;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle, style: TextStyle(color: palette.textMuted, fontSize: 13)),
      value: value,
      onChanged: onChanged,
    );
  }

  Widget _basics(ProductEditorReady state) {
    var palette = context.palette;
    var draft = state.draft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _title,
          maxLength: ProductDraftValidator.maxTitleLength,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          style: TextStyle(color: palette.textPrimary),
          decoration: InputDecoration(
            labelText: 'Title',
            hintText: 'e.g. Cotton casual shirt',
            errorText: state.errorFor(ProductDraftValidator.fieldTitle),
          ),
          onChanged: _cubit.setTitle,
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _sku,
          // No character counter, and a helper short enough for one line at
          // 360 dp, so the example SKU is not split at one of its hyphens.
          inputFormatters: [
            SkuInputFormatter(),
            LengthLimitingTextInputFormatter(ProductDraftValidator.maxSkuLength),
          ],
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.next,
          style: TextStyle(color: palette.textPrimary),
          decoration: InputDecoration(
            labelText: 'SKU',
            helperText: 'Unique product code, e.g. BF-TSHIRT-001',
            errorText: state.errorFor(ProductDraftValidator.fieldSku),
          ),
          onChanged: _cubit.setSku,
        ),
        // The helper (or an error) can wrap with large text; keep it clear of
        // the next label.
        const SizedBox(height: 14),
        _categoryField(state),
        if (_subcategoryField(state) case var subcategory?) ...[
          const SizedBox(height: 14),
          subcategory,
        ],
        const SizedBox(height: 16),
        _label('Gender'),
        const SizedBox(height: 8),
        // Six options do not fit one segmented row at phone width.
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var code in ProductGender.values)
              ChoiceChip(
                label: Text(ProductGender.label(code)),
                selected: draft.gender == code,
                onSelected: (_) => _cubit.setGender(code),
              ),
          ],
        ),
        AdminFieldError(state.errorFor(ProductDraftValidator.fieldGender)),
      ],
    );
  }

  Widget _categoryField(ProductEditorReady state) {
    var palette = context.palette;
    var error = state.errorFor(ProductDraftValidator.fieldCategory);

    if (state.categories.isEmpty) {
      if (state.categoriesLoading) {
        return InputDecorator(
          decoration: const InputDecoration(labelText: 'Category'),
          child: Row(
            children: [
              const AdminSpinner(size: 16),
              const SizedBox(width: 12),
              Text('Loading categories…', style: TextStyle(color: palette.textMuted)),
            ],
          ),
        );
      }
      if (state.categoriesError != null) {
        return AdminNotice(
          icon: Icons.error_outline_rounded,
          color: palette.danger,
          message: 'Categories could not be loaded. ${state.categoriesError}',
          action: TextButton.icon(
            onPressed: _cubit.loadCategories,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Try again'),
          ),
        );
      }
      var nav = maybeAdminNav(context);
      return AdminNotice(
        icon: Icons.category_outlined,
        color: error != null ? palette.danger : palette.warning,
        message: 'There are no categories yet. Customers browse the store by category, so every '
          'product needs one. Create a category in the Categories section first.',
        action: nav == null
          ? null
          : TextButton.icon(
              onPressed: _openCategories,
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: const Text('Open Categories'),
            ),
      );
    }

    var categoryId = state.draft.categoryId.trim();
    var value = categoryId.isEmpty ? null : state.draft.categoryId;
    var seen = <String>{};
    var items = <DropdownMenuItem<String>>[
      for (var category in CategoryTree.topLevel(state.categories))
        if (seen.add(category.categoryId))
          DropdownMenuItem(
            value: category.categoryId,
            child: Text(category.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
    ];
    var missing = value != null && !seen.contains(value);
    if (missing) {
      items.insert(0, DropdownMenuItem(
        value: value,
        child: Text('Missing category ($value)', maxLines: 1, overflow: TextOverflow.ellipsis),
      ));
    }

    return InputDecorator(
      decoration: InputDecoration(
        labelText: 'Category',
        errorText: error,
        helperText: missing
          ? 'This category no longer exists. Choose another one so customers can find the product by category.'
          : null,
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          hint: Text('Choose a category', style: TextStyle(color: palette.hint)),
          dropdownColor: adminMenuColor(context),
          borderRadius: BorderRadius.circular(10),
          iconEnabledColor: palette.icon,
          style: context.textTheme.titleMedium?.copyWith(color: palette.textPrimary, fontSize: 16),
          items: items,
          onChanged: (id) {
            if (id != null) _cubit.setCategory(id);
          },
        ),
      ),
    );
  }

  /// Subcategories of the chosen category; null when it has none (and the
  /// product has none).
  Widget ? _subcategoryField(ProductEditorReady state) {
    var palette = context.palette;
    var draft = state.draft;
    var children = CategoryTree.childrenOf(draft.categoryId, state.categories);
    var current = draft.subcategoryId.trim();
    if (children.isEmpty && current.isEmpty) return null;
    var items = <DropdownMenuItem<String>>[
      DropdownMenuItem(value: '', child: Text('None', style: TextStyle(color: palette.textMuted))),
      for (var category in children)
        DropdownMenuItem(
          value: category.categoryId,
          child: Text(category.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
    ];
    var missing = current.isNotEmpty && !children.any((category) => category.categoryId == current);
    if (missing) {
      items.add(DropdownMenuItem(
        value: current,
        child: Text('Missing subcategory ($current)', maxLines: 1, overflow: TextOverflow.ellipsis),
      ));
    }
    return InputDecorator(
      decoration: InputDecoration(
        labelText: 'Subcategory (optional)',
        helperText: missing
          ? 'This subcategory is not in the chosen category any more. Choose another one or None.'
          : null,
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: const Key('product-subcategory'),
          value: current,
          isExpanded: true,
          dropdownColor: adminMenuColor(context),
          borderRadius: BorderRadius.circular(10),
          iconEnabledColor: palette.icon,
          style: context.textTheme.titleMedium?.copyWith(color: palette.textPrimary, fontSize: 16),
          items: items,
          onChanged: (id) => _cubit.setSubcategory(id ?? ''),
        ),
      ),
    );
  }

  Widget _pricing(ProductEditorReady state) {
    var palette = context.palette;
    var draft = state.draft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _price,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: _amountFormatters,
          textInputAction: TextInputAction.next,
          style: TextStyle(color: palette.textPrimary),
          decoration: InputDecoration(
            labelText: 'Price',
            prefixText: '₹ ',
            hintText: '0',
            errorText: state.errorFor(ProductDraftValidator.fieldPrice),
          ),
          onChanged: _cubit.setPrice,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _discount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: _amountFormatters,
          textInputAction: TextInputAction.next,
          style: TextStyle(color: palette.textPrimary),
          decoration: InputDecoration(
            labelText: 'Discounted price',
            prefixText: '₹ ',
            hintText: 'No discount',
            helperText: 'Leave empty (or 0) for no discount. It must be lower than the price.',
            errorText: state.errorFor(ProductDraftValidator.fieldDiscountedPrice),
          ),
          onChanged: _cubit.setDiscountedPrice,
        ),
        if (draft.price.isFinite && draft.price > 0) ...[
          const SizedBox(height: 12),
          _pricePreview(draft.price, draft.discountedPrice),
        ],
      ],
    );
  }

  Widget _pricePreview(num price, num discountedPrice) {
    var palette = context.palette;
    var discounted = discountedPrice > 0 && discountedPrice < price;
    var percent = discounted ? ((1 - discountedPrice / price) * 100).round() : 0;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Customers pay', style: TextStyle(color: palette.textMuted, fontSize: 13)),
        Text(
          AdminFormat.currency(discounted ? discountedPrice : price),
          style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w700),
        ),
        if (discounted)
          Text(
            AdminFormat.currency(price),
            style: TextStyle(
              color: palette.textMuted,
              fontSize: 13,
              decoration: TextDecoration.lineThrough,
              decorationColor: palette.textMuted,
            ),
          ),
        if (discounted && percent > 0)
          StatusPill(label: '$percent% off', color: palette.success),
      ],
    );
  }

  Widget _inventory(ProductEditorReady state) {
    var palette = context.palette;
    var tracked = state.draft.stock != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _switchTile(
          title: 'Track stock',
          subtitle: 'Keep a count of the units you have for this product.',
          value: tracked,
          onChanged: (track) {
            if (track && _stock.text.trim().isEmpty) _stock.text = '0';
            _cubit.setTrackStock(track, _stock.text);
          },
        ),
        if (tracked) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _stock,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(7),
            ],
            textInputAction: TextInputAction.next,
            style: TextStyle(color: palette.textPrimary),
            decoration: InputDecoration(
              labelText: 'Units in stock',
              helperText: 'Flagged as low stock at ${AdminConfig.lowStockThreshold} units or fewer.',
              errorText: state.errorFor(ProductDraftValidator.fieldStock),
            ),
            onChanged: _cubit.setStock,
          ),
        ],
        const SizedBox(height: 12),
        const AdminHint(
          'Stock is for inventory tracking only: the store\'s checkout does not block purchases when stock runs out.',
          icon: Icons.info_outline_rounded,
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _sales,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(9),
          ],
          textInputAction: TextInputAction.next,
          style: TextStyle(color: palette.textPrimary),
          decoration: InputDecoration(
            labelText: 'Sales count',
            hintText: '0',
            helperText: 'Products with 20 or more sales appear in Top Selling.',
            errorText: state.errorFor(ProductDraftValidator.fieldSalesNumber),
          ),
          onChanged: _cubit.setSalesNumber,
        ),
      ],
    );
  }

  Widget _descriptionField(ProductEditorReady state) {
    var palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _description,
          minLines: 4,
          maxLines: 10,
          maxLength: ProductDraftValidator.maxDescriptionLength,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(color: palette.textPrimary),
          decoration: InputDecoration(
            labelText: 'Description (optional)',
            hintText: 'Fabric, fit, care instructions…',
            alignLabelWithHint: true,
            errorText: state.errorFor(ProductDraftValidator.fieldDescription),
          ),
          onChanged: _cubit.setDescription,
        ),
        const SizedBox(height: 4),
        const AdminHint('Shown on the product page when filled in.'),
      ],
    );
  }

  Widget _saveBar(ProductEditorReady state) {
    var palette = context.palette;
    var busy = state.saving || state.uploading;
    String label;
    if (state.saving) {
      label = 'Saving…';
    } else if (state.uploading) {
      label = 'Waiting for uploads…';
    } else {
      label = widget.isNew ? 'Create product' : 'Save changes';
    }
    return Material(
      color: palette.background,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: palette.border)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  onPressed: busy ? null : _save,
                  icon: busy ? const AdminSpinner() : const Icon(Icons.check_rounded),
                  label: Text(label),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
