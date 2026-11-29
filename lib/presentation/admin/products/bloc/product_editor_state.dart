import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';

abstract class ProductEditorState {}

class ProductEditorLoading extends ProductEditorState {}

class ProductEditorLoadFailure extends ProductEditorState {
  final String errorMessage;
  ProductEditorLoadFailure({required this.errorMessage});
}

class ProductEditorReady extends ProductEditorState {
  final ProductDraft draft;

  /// Existing categories, sorted by title.
  final List<CategoryEntity> categories;
  final bool categoriesLoading;
  final String ? categoriesError;

  /// Number fields whose text is not a valid number, by validator field key.
  final Map<String, String> inputErrors;

  /// Inline errors are shown after the first save attempt.
  final bool showErrors;
  final int uploadsInProgress;

  /// The try-on image is being uploaded.
  final bool tryOnUploading;
  final bool saving;

  /// The admin changed something since the editor opened or last saved.
  final bool dirty;

  ProductEditorReady({
    required this.draft,
    this.categories = const [],
    this.categoriesLoading = false,
    this.categoriesError,
    this.inputErrors = const {},
    this.showErrors = false,
    this.uploadsInProgress = 0,
    this.tryOnUploading = false,
    this.saving = false,
    this.dirty = false,
  });

  /// A product image or the try-on image is still uploading.
  bool get uploading => uploadsInProgress > 0 || tryOnUploading;

  /// Validator errors plus number parsing errors (which take precedence).
  late final Map<String, String> errors = {
    ...ProductDraftValidator.validate(draft),
    ...inputErrors,
  };

  String? errorFor(String field) => showErrors ? errors[field] : null;

  int get imageSlotsLeft =>
    ProductDraftValidator.maxImages - draft.images.length - uploadsInProgress;

  ProductEditorReady copyWith({
    ProductDraft ? draft,
    List<CategoryEntity> ? categories,
    bool ? categoriesLoading,
    String ? Function() ? categoriesError,
    Map<String, String> ? inputErrors,
    bool ? showErrors,
    int ? uploadsInProgress,
    bool ? tryOnUploading,
    bool ? saving,
    bool ? dirty,
  }) {
    return ProductEditorReady(
      draft: draft ?? this.draft,
      categories: categories ?? this.categories,
      categoriesLoading: categoriesLoading ?? this.categoriesLoading,
      categoriesError: categoriesError != null ? categoriesError() : this.categoriesError,
      inputErrors: inputErrors ?? this.inputErrors,
      showErrors: showErrors ?? this.showErrors,
      uploadsInProgress: uploadsInProgress ?? this.uploadsInProgress,
      tryOnUploading: tryOnUploading ?? this.tryOnUploading,
      saving: saving ?? this.saving,
      dirty: dirty ?? this.dirty,
    );
  }
}
