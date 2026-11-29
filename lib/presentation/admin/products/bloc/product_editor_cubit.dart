import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:babli_fashion/domain/admin/usecases/admin_usecases.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/product/entities/color.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../helpers/admin_catalog_sync.dart';
import '../helpers/admin_image_picker.dart';
import '../helpers/form_values.dart';
import 'product_editor_state.dart';

/// Form state of the product editor. Methods that can be refused return the
/// message to show (null when the change was applied).
class ProductEditorCubit extends Cubit<ProductEditorState> {
  /// The product being edited; null when creating one.
  final ProductEntity ? product;

  ProductEditorCubit({this.product}) : super(ProductEditorLoading());

  /// Editing a product created before SKUs existed: it needs one before the
  /// changes can be saved.
  bool get needsSku => product != null && product!.sku.trim().isEmpty;

  Future<void> init() async {
    emit(ProductEditorLoading());
    var source = product;
    ProductDraft draft;
    try {
      draft = source != null
        ? ProductDraft.fromEntity(source)
        : await sl<CreateProductDraftUseCase>().call();
    } catch (e) {
      if (isClosed) return;
      emit(ProductEditorLoadFailure(errorMessage: 'Could not start a new product. $e'));
      return;
    }
    if (isClosed) return;
    emit(ProductEditorReady(draft: draft, categoriesLoading: true));
    await loadCategories();
  }

  Future<void> loadCategories() async {
    var current = state;
    if (current is! ProductEditorReady) return;
    emit(current.copyWith(categoriesLoading: true, categoriesError: () => null));
    Either<String, List<CategoryEntity>> result;
    try {
      result = await sl<GetAdminCategoriesUseCase>().call();
    } catch (e) {
      result = Left('Could not load categories: $e');
    }
    if (isClosed) return;
    var latest = state;
    if (latest is! ProductEditorReady) return;
    result.fold(
      (error) => emit(latest.copyWith(
        categoriesLoading: false,
        categoriesError: () => error,
      )),
      (categories) => emit(latest.copyWith(
        categoriesLoading: false,
        categoriesError: () => null,
        categories: List.of(categories)
          ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase())),
      )),
    );
  }

  // ------------------------------------------------------------- Fields

  void setTitle(String value) => _update((draft) => draft.copyWith(title: value));

  /// The field only lets SKU characters through; the value is normalised
  /// again when saving. Clears an "already used" message from the last save.
  void setSku(String value) => _update(
    (draft) => draft.copyWith(sku: value),
    field: ProductDraftValidator.fieldSku,
  );

  /// A new category clears the subcategory (it belonged to the old one).
  void setCategory(String categoryId) => _update((draft) => draft.copyWith(
    categoryId: categoryId,
    subcategoryId: categoryId == draft.categoryId ? null : '',
  ));

  /// '' for no subcategory.
  void setSubcategory(String subcategoryId) => _update((draft) => draft.copyWith(subcategoryId: subcategoryId));

  void setGender(int gender) => _update((draft) => draft.copyWith(gender: gender));

  void setDescription(String value) => _update((draft) => draft.copyWith(description: value));

  void setArchived(bool archived) => _update((draft) => draft.copyWith(archived: archived));

  void setPrice(String text) {
    var value = parseAmount(text);
    _update(
      (draft) => draft.copyWith(price: value ?? 0),
      field: ProductDraftValidator.fieldPrice,
      inputError: value == null ? 'Enter a valid amount, e.g. 499 or 499.50.' : null,
    );
  }

  void setDiscountedPrice(String text) {
    var value = parseAmount(text);
    _update(
      (draft) => draft.copyWith(discountedPrice: value ?? 0),
      field: ProductDraftValidator.fieldDiscountedPrice,
      inputError: value == null ? 'Enter a valid amount, or leave it empty for no discount.' : null,
    );
  }

  void setSalesNumber(String text) {
    var trimmed = text.trim();
    var value = trimmed.isEmpty ? 0 : int.tryParse(trimmed);
    _update(
      (draft) => draft.copyWith(salesNumber: value ?? 0),
      field: ProductDraftValidator.fieldSalesNumber,
      inputError: value == null ? 'Enter a whole number.' : null,
    );
  }

  /// Turns stock tracking on (using [stockText]) or off.
  void setTrackStock(bool track, String stockText) {
    if (track) {
      setStock(stockText);
    } else {
      _update(
        (draft) => draft.copyWith(stock: () => null),
        field: ProductDraftValidator.fieldStock,
      );
    }
  }

  void setStock(String text) {
    var trimmed = text.trim();
    var value = int.tryParse(trimmed);
    String ? error;
    if (trimmed.isEmpty) {
      error = 'Enter the units in stock (0 or more).';
    } else if (value == null) {
      error = 'Enter a whole number.';
    }
    _update(
      (draft) => draft.copyWith(stock: () => value ?? 0),
      field: ProductDraftValidator.fieldStock,
      inputError: error,
    );
  }

  // -------------------------------------------------------------- Sizes

  String? addSize(String value) {
    var current = state;
    if (current is! ProductEditorReady || current.saving) return null;
    var size = value.trim();
    if (size.isEmpty) return 'Enter a size.';
    if (size.length > ProductDraftValidator.maxSizeLength) {
      return 'Sizes can be at most ${ProductDraftValidator.maxSizeLength} characters.';
    }
    if (current.draft.sizes.any((existing) => existing.trim().toLowerCase() == size.toLowerCase())) {
      return '$size is already added.';
    }
    if (current.draft.sizes.length >= ProductDraftValidator.maxSizes) {
      return 'A product can have at most ${ProductDraftValidator.maxSizes} sizes.';
    }
    _update((draft) => draft.copyWith(sizes: [...draft.sizes, size]));
    return null;
  }

  void removeSize(int index) {
    _update((draft) {
      if (index < 0 || index >= draft.sizes.length) return draft;
      return draft.copyWith(sizes: [...draft.sizes]..removeAt(index));
    });
  }

  // ------------------------------------------------------------- Colors

  String? addColor(ProductColorEntity color) => _putColor(color, null);

  String? updateColor(int index, ProductColorEntity color) => _putColor(color, index);

  void removeColor(int index) {
    _update((draft) {
      if (index < 0 || index >= draft.colors.length) return draft;
      return draft.copyWith(colors: [...draft.colors]..removeAt(index));
    });
  }

  String? _putColor(ProductColorEntity color, int ? index) {
    var current = state;
    if (current is! ProductEditorReady || current.saving) return null;
    var colors = current.draft.colors;
    if (index != null && (index < 0 || index >= colors.length)) return null;
    var name = color.title.trim();
    if (name.isEmpty) return 'Enter a color name.';
    if (name.length > ProductDraftValidator.maxColorNameLength) {
      return 'Color names can be at most ${ProductDraftValidator.maxColorNameLength} characters.';
    }
    if (color.rgb.length != 3 || color.rgb.any((channel) => channel < 0 || channel > 255)) {
      return 'Red, green and blue must be whole numbers from 0 to 255.';
    }
    for (var i = 0; i < colors.length; i++) {
      if (i != index && colors[i].title.trim().toLowerCase() == name.toLowerCase()) {
        return '$name is already added.';
      }
    }
    if (index == null && colors.length >= ProductDraftValidator.maxColors) {
      return 'A product can have at most ${ProductDraftValidator.maxColors} colors.';
    }
    var cleaned = ProductColorEntity(title: name, rgb: List.of(color.rgb));
    _update((draft) {
      var updated = [...draft.colors];
      if (index == null) {
        updated.add(cleaned);
      } else {
        updated[index] = cleaned;
      }
      return draft.copyWith(colors: updated);
    });
    return null;
  }

  // ------------------------------------------------------------- Images

  String? addImageUrl(String url) {
    var current = state;
    if (current is! ProductEditorReady || current.saving) return null;
    var error = validateImageUrl(url);
    if (error != null) return error;
    var link = normalizeImageUrl(url);
    if (current.draft.images.contains(link)) return 'This image is already added.';
    if (current.imageSlotsLeft <= 0) {
      return 'A product can have at most ${ProductDraftValidator.maxImages} images.';
    }
    _update((draft) => draft.copyWith(images: [...draft.images, link]));
    return null;
  }

  void removeImage(int index) {
    _update((draft) {
      if (index < 0 || index >= draft.images.length) return draft;
      return draft.copyWith(images: [...draft.images]..removeAt(index));
    });
  }

  void moveImage(int from, int to) {
    _update((draft) {
      var count = draft.images.length;
      if (from < 0 || from >= count || to < 0 || to >= count || from == to) return draft;
      var images = [...draft.images];
      var image = images.removeAt(from);
      images.insert(to, image);
      return draft.copyWith(images: images);
    });
  }

  /// Uploads [image] to this product's Storage folder and appends its URL.
  /// Returns an error message when the upload failed.
  Future<String?> uploadImage(PickedImage image) async {
    var current = state;
    if (current is! ProductEditorReady || current.saving) return null;
    if (current.imageSlotsLeft <= 0) {
      return 'A product can have at most ${ProductDraftValidator.maxImages} images.';
    }
    emit(current.copyWith(uploadsInProgress: current.uploadsInProgress + 1));
    Either<String, String> result;
    try {
      result = await sl<UploadProductImageUseCase>().call(
        params: UploadProductImageParams(
          productId: current.draft.productId,
          bytes: image.bytes,
          fileName: image.fileName,
        ),
      );
    } catch (e) {
      result = Left('The upload failed: $e');
    }
    if (isClosed) return null;
    var latest = state;
    if (latest is! ProductEditorReady) return null;
    return result.fold(
      (error) {
        emit(latest.copyWith(uploadsInProgress: latest.uploadsInProgress - 1));
        return error;
      },
      (url) {
        emit(latest.copyWith(
          uploadsInProgress: latest.uploadsInProgress - 1,
          draft: latest.draft.copyWith(images: [...latest.draft.images, url]),
          dirty: true,
        ));
        return null;
      },
    );
  }

  // ----------------------------------------------------- Try-on image

  /// Sets the try-on image to [url] (an https link). Returns the message to
  /// show when the link is refused.
  String? setTryOnImageUrl(String url) {
    var current = state;
    if (current is! ProductEditorReady || current.saving || current.tryOnUploading) return null;
    var error = validateImageUrl(url);
    if (error != null) return error;
    var link = normalizeImageUrl(url);
    var rule = ProductDraftValidator.tryOnImageError(link);
    if (rule != null) return rule;
    _update((draft) => draft.copyWith(tryOnImage: link), field: ProductDraftValidator.fieldTryOnImage);
    return null;
  }

  void removeTryOnImage() =>
    _update((draft) => draft.copyWith(tryOnImage: ''), field: ProductDraftValidator.fieldTryOnImage);

  /// Uploads [image] to this product's folder and makes it the try-on image.
  /// Returns an error message when the upload failed.
  Future<String?> uploadTryOnImage(PickedImage image) async {
    var current = state;
    if (current is! ProductEditorReady || current.saving || current.tryOnUploading) return null;
    emit(current.copyWith(tryOnUploading: true));
    Either<String, String> result;
    try {
      result = await sl<UploadProductImageUseCase>().call(
        params: UploadProductImageParams(
          productId: current.draft.productId,
          bytes: image.bytes,
          fileName: image.fileName,
        ),
      );
    } catch (e) {
      result = Left('The upload failed: $e');
    }
    if (isClosed) return null;
    var latest = state;
    if (latest is! ProductEditorReady) return null;
    return result.fold(
      (error) {
        emit(latest.copyWith(tryOnUploading: false));
        return error;
      },
      (url) {
        var rule = ProductDraftValidator.tryOnImageError(url);
        if (rule != null) {
          emit(latest.copyWith(tryOnUploading: false));
          return rule;
        }
        emit(latest.copyWith(
          tryOnUploading: false,
          draft: latest.draft.copyWith(tryOnImage: url),
          inputErrors: {...latest.inputErrors}..remove(ProductDraftValidator.fieldTryOnImage),
          dirty: true,
        ));
        return null;
      },
    );
  }

  // --------------------------------------------------------------- Save

  /// Validates and saves the draft. Returns null when validation failed (the
  /// form then shows the errors inline), otherwise the save result. An SKU
  /// that another product already uses is also shown at the SKU field.
  Future<Either<String, ProductEntity>?> save() async {
    var ready = state;
    if (ready is! ProductEditorReady) return const Left('The product is not ready yet.');
    if (ready.saving) return const Left('The product is already being saved.');
    if (ready.uploading) {
      return const Left('Wait for the image uploads to finish, then save.');
    }
    // An "already used" SKU from the last save does not block saving: the
    // repository checks it again (the other product may have changed).
    var current = ready.inputErrors.containsKey(ProductDraftValidator.fieldSku)
      ? ready.copyWith(inputErrors: {...ready.inputErrors}..remove(ProductDraftValidator.fieldSku))
      : ready;
    if (current.errors.isNotEmpty) {
      emit(current.copyWith(showErrors: true));
      return null;
    }
    emit(current.copyWith(saving: true, showErrors: true));
    Either<String, ProductEntity> result;
    try {
      result = await sl<SaveProductUseCase>().call(params: _cleaned(current.draft));
    } catch (e) {
      result = Left('Could not save the product: $e');
    }
    if (isClosed) return result;
    var latest = state;
    if (latest is ProductEditorReady) {
      var skuInUse = result.fold<String?>(
        (error) => ProductDraftValidator.isSkuInUse(error) ? error : null,
        (_) => null,
      );
      emit(latest.copyWith(
        saving: false,
        dirty: result.isRight() ? false : latest.dirty,
        inputErrors: skuInUse == null ? null : {...latest.inputErrors, ProductDraftValidator.fieldSku: skuInUse},
      ));
    }
    if (result.isRight()) AdminCatalogSync.productsChanged();
    return result;
  }

  ProductDraft _cleaned(ProductDraft draft) {
    return draft.copyWith(
      title: draft.title.trim(),
      sku: ProductDraftValidator.normalizeSku(draft.sku),
      description: draft.description.trim(),
      sizes: [for (var size in draft.sizes) size.trim()],
      colors: [
        for (var color in draft.colors)
          ProductColorEntity(title: color.title.trim(), rgb: List.of(color.rgb)),
      ],
      images: [for (var image in draft.images) image.trim()],
      tryOnImage: draft.tryOnImage.trim(),
    );
  }

  void _update(
    ProductDraft Function(ProductDraft draft) change, {
    String ? field,
    String ? inputError,
  }) {
    var current = state;
    if (current is! ProductEditorReady || current.saving) return;
    Map<String, String> ? inputErrors;
    if (field != null) {
      inputErrors = {...current.inputErrors}..remove(field);
      if (inputError != null) inputErrors[field] = inputError;
    }
    emit(current.copyWith(
      draft: change(current.draft),
      inputErrors: inputErrors,
      dirty: true,
    ));
  }
}
