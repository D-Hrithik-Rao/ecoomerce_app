import 'package:babli_fashion/domain/product/product_gender.dart';

import 'entities/product_draft.dart';

/// Validation shared by the product form and the save use case. The customer
/// product page reads `sizes[selected]`, `colors[selected]` and `rgb[0..2]`,
/// so a saved product needs at least one size and one color. Photos are
/// optional (the store shows a placeholder until one is added).
class ProductDraftValidator {

  static const fieldTitle = 'title';
  static const fieldCategory = 'categoryId';
  static const fieldGender = 'gender';
  static const fieldPrice = 'price';
  static const fieldDiscountedPrice = 'discountedPrice';
  static const fieldSizes = 'sizes';
  static const fieldColors = 'colors';
  static const fieldImages = 'images';
  static const fieldSalesNumber = 'salesNumber';
  static const fieldStock = 'stock';
  static const fieldDescription = 'description';
  static const fieldSku = 'sku';
  static const fieldTryOnImage = 'tryOnImage';

  // Limits match firestore.rules (validProduct).
  static const maxTitleLength = 120;
  static const maxDescriptionLength = 2000;
  static const maxImages = 8;
  static const maxSizes = 60;
  static const maxSizeLength = 32;
  static const maxColors = 8;
  static const maxColorNameLength = 64;
  static const maxPrice = 10000000;
  static const maxSkuLength = 64;
  static const maxImageUrlLength = 2048;

  /// '' (no try-on image) or an https link without spaces, like the rules
  /// (urlOrEmpty) accept.
  static String ? tryOnImageError(String url) {
    var link = url.trim();
    if (link.isEmpty) return null;
    if (link.length > maxImageUrlLength) return 'This image link is too long.';
    var uri = Uri.tryParse(link);
    if (link.contains(RegExp(r'\s')) || uri == null || !link.startsWith('https://') || uri.host.isEmpty) {
      return 'Use an image link that starts with https://.';
    }
    return null;
  }

  /// Upper case, trimmed, inner whitespace removed: "tshirt blk 01 " ->
  /// "TSHIRTBLK01". SKUs are stored and compared in this form.
  static String normalizeSku(String sku) => sku.replaceAll(RegExp(r'\s+'), '').toUpperCase();

  static final _skuPattern = RegExp(r'^[A-Z0-9][A-Z0-9._/-]*$');

  /// Message when another product already has [sku]; [owner] names it, e.g.
  /// '"Denim Jacket"'. Uniqueness needs the other products, so the
  /// repository checks it when saving; the editor recognises the message
  /// with [isSkuInUse] and shows it at the SKU field.
  static String skuInUse(String sku, String owner) => 'SKU "$sku" is already used by $owner. Use a different SKU.';

  static final _skuInUse = RegExp(r'^SKU ".*" is already used by .+\. Use a different SKU\.$');

  static bool isSkuInUse(String message) => _skuInUse.hasMatch(message);

  /// Returns a message for every invalid field; empty when the draft is valid.
  static Map<String, String> validate(ProductDraft draft) {
    var errors = <String, String>{};

    var title = draft.title.trim();
    if (title.isEmpty) {
      errors[fieldTitle] = 'Enter a product title.';
    } else if (title.length > maxTitleLength) {
      errors[fieldTitle] = 'Keep the title under $maxTitleLength characters.';
    }

    if (draft.categoryId.trim().isEmpty) {
      errors[fieldCategory] = 'Choose a category.';
    }

    if (!ProductGender.isValid(draft.gender)) {
      errors[fieldGender] = 'Choose who the product is for: ${ProductGender.choices}.';
    }

    if (!draft.price.isFinite || draft.price <= 0) {
      errors[fieldPrice] = 'Price must be greater than 0.';
    } else if (draft.price > maxPrice) {
      errors[fieldPrice] = 'Price is too high.';
    }

    if (!draft.discountedPrice.isFinite || draft.discountedPrice < 0) {
      errors[fieldDiscountedPrice] = 'Discounted price cannot be negative.';
    } else if (draft.discountedPrice != 0 && draft.discountedPrice >= draft.price) {
      errors[fieldDiscountedPrice] = 'Discounted price must be lower than the price (use 0 for no discount).';
    }

    if (draft.sizes.where((size) => size.trim().isNotEmpty).isEmpty) {
      errors[fieldSizes] = 'Add at least one size.';
    } else if (draft.sizes.any((size) => size.trim().isEmpty)) {
      errors[fieldSizes] = 'Sizes cannot be empty.';
    } else if (draft.sizes.length > maxSizes) {
      errors[fieldSizes] = 'Use at most $maxSizes sizes.';
    } else if (draft.sizes.any((size) => size.trim().length > maxSizeLength)) {
      errors[fieldSizes] = 'Keep each size under $maxSizeLength characters.';
    }

    if (draft.colors.isEmpty) {
      errors[fieldColors] = 'Add at least one color.';
    } else if (draft.colors.length > maxColors) {
      errors[fieldColors] = 'Use at most $maxColors colors.';
    } else if (draft.colors.any((color) =>
        color.title.trim().isEmpty ||
        color.title.trim().length > maxColorNameLength ||
        color.rgb.length != 3 ||
        color.rgb.any((channel) => channel < 0 || channel > 255))) {
      errors[fieldColors] = 'Every color needs a name and an RGB value (0-255).';
    }

    if (draft.images.length > maxImages) {
      errors[fieldImages] = 'Use at most $maxImages images.';
    } else if (draft.images.any((url) => url.trim().isEmpty)) {
      errors[fieldImages] = 'Remove empty image entries.';
    }

    if (draft.salesNumber < 0) {
      errors[fieldSalesNumber] = 'Sales count cannot be negative.';
    }

    if (draft.stock != null && draft.stock! < 0) {
      errors[fieldStock] = 'Stock cannot be negative.';
    }

    // Required on every save (editor and bulk upload), so new products always
    // get one and an SKU can never be removed. Products created before SKUs
    // existed keep '' until an admin edits them.
    var sku = normalizeSku(draft.sku);
    if (sku.isEmpty) {
      errors[fieldSku] = 'Enter an SKU code, e.g. BF-TSHIRT-001.';
    } else if (sku.length > maxSkuLength) {
      errors[fieldSku] = 'Keep the SKU under $maxSkuLength characters.';
    } else if (!_skuPattern.hasMatch(sku)) {
      errors[fieldSku] = 'Use only letters, digits and - _ . / in the SKU, starting with a letter or digit.';
    }

    var tryOnError = tryOnImageError(draft.tryOnImage);
    if (tryOnError != null) errors[fieldTryOnImage] = tryOnError;

    if (draft.description.length > maxDescriptionLength) {
      errors[fieldDescription] = 'Keep the description under $maxDescriptionLength characters.';
    }

    return errors;
  }
}
