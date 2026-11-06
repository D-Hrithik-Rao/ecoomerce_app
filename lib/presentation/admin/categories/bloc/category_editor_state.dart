/// Longest category name SaveCategoryUseCase accepts.
const maxCategoryTitleLength = 40;

class CategoryEditorState {
  final String title;

  /// Image URL (Storage download URL or other http URL) or a legacy Storage
  /// file name from older categories.
  final String image;
  final bool uploading;
  final bool saving;

  /// The admin changed something since the editor opened.
  final bool dirty;

  /// Inline errors are shown after the first save attempt.
  final bool showErrors;

  const CategoryEditorState({
    required this.title,
    required this.image,
    this.uploading = false,
    this.saving = false,
    this.dirty = false,
    this.showErrors = false,
  });

  String? get titleError {
    var trimmed = title.trim();
    if (trimmed.isEmpty) return 'Enter a category name.';
    if (trimmed.length > maxCategoryTitleLength) {
      return 'Keep the category name under $maxCategoryTitleLength characters.';
    }
    return null;
  }

  /// The image is optional: the store shows a placeholder without one.
  String? get imageError => null;

  bool get isValid => titleError == null && imageError == null;

  CategoryEditorState copyWith({
    String ? title,
    String ? image,
    bool ? uploading,
    bool ? saving,
    bool ? dirty,
    bool ? showErrors,
  }) {
    return CategoryEditorState(
      title: title ?? this.title,
      image: image ?? this.image,
      uploading: uploading ?? this.uploading,
      saving: saving ?? this.saving,
      dirty: dirty ?? this.dirty,
      showErrors: showErrors ?? this.showErrors,
    );
  }
}
