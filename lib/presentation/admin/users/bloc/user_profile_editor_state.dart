class UserProfileEditorState {
  /// Values of the `Ages` collection, in their stored order; empty until
  /// loaded.
  final List<String> ageOptions;
  final bool loadingAges;

  /// Why the age options could not be loaded.
  final String ? agesError;
  final bool saving;

  /// Why the last save failed.
  final String ? saveError;

  const UserProfileEditorState({
    this.ageOptions = const [],
    this.loadingAges = false,
    this.agesError,
    this.saving = false,
    this.saveError,
  });
}
