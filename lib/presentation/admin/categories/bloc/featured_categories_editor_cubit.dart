import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/locator.dart';
import '../../../../domain/business/repository/business_repositories.dart';
import '../../../../domain/category/entity/featured_categories.dart';

class FeaturedCategoriesEditorState {
  final bool loading;
  final String ? loadError;

  /// What the admin is editing.
  final FeaturedCategoriesEntity settings;

  /// What is stored; null until loaded.
  final FeaturedCategoriesEntity ? stored;
  final bool saving;

  const FeaturedCategoriesEditorState({
    this.loading = false,
    this.loadError,
    this.settings = const FeaturedCategoriesEntity(),
    this.stored,
    this.saving = false,
  });

  bool get dirty {
    var before = stored;
    if (before == null) return false;
    return before.title.trim() != settings.title.trim()
      || before.visible != settings.visible
      || before.categoryIds.join('\u001F') != settings.categoryIds.join('\u001F');
  }

  FeaturedCategoriesEditorState copyWith({FeaturedCategoriesEntity ? settings, bool ? saving}) =>
    FeaturedCategoriesEditorState(
      settings: settings ?? this.settings,
      stored: stored,
      saving: saving ?? this.saving,
    );
}

/// Admin → Categories → Home section: the title, visibility and categories
/// of the store home's featured categories section (`Settings/home`).
class FeaturedCategoriesEditorCubit extends Cubit<FeaturedCategoriesEditorState> {
  FeaturedCategoriesEditorCubit() : super(const FeaturedCategoriesEditorState(loading: true));

  AdminSettingsRepository get _repository => sl<AdminSettingsRepository>();

  Future<void> load() async {
    emit(const FeaturedCategoriesEditorState(loading: true));
    var result = await _repository.getFeaturedCategories();
    if (isClosed) return;
    result.fold(
      (error) => emit(FeaturedCategoriesEditorState(loadError: error)),
      (settings) => emit(FeaturedCategoriesEditorState(settings: settings, stored: settings)),
    );
  }

  void _edit(FeaturedCategoriesEntity settings) => emit(state.copyWith(settings: settings));

  void setTitle(String title) => _edit(state.settings.copyWith(title: title));

  void setVisible(bool visible) => _edit(state.settings.copyWith(visible: visible));

  /// Adds [ids] after the chosen ones (skipping ones already chosen), up to
  /// the limit.
  void add(List<String> ids) {
    var chosen = [...state.settings.categoryIds];
    for (var id in ids) {
      if (chosen.length >= FeaturedCategoriesEntity.maxCategories) break;
      if (!chosen.contains(id)) chosen.add(id);
    }
    _edit(state.settings.copyWith(categoryIds: chosen));
  }

  void remove(String id) =>
    _edit(state.settings.copyWith(categoryIds: [...state.settings.categoryIds]..remove(id)));

  /// Moves [id] one place up ([by] -1) or down ([by] 1).
  void move(String id, int by) {
    var chosen = [...state.settings.categoryIds];
    var from = chosen.indexOf(id);
    var to = from + by;
    if (from < 0 || to < 0 || to >= chosen.length) return;
    chosen
      ..removeAt(from)
      ..insert(to, id);
    _edit(state.settings.copyWith(categoryIds: chosen));
  }

  /// Saves; returns the error message, or null.
  Future<String ?> save() async {
    emit(state.copyWith(saving: true));
    var result = await _repository.saveFeaturedCategories(state.settings);
    if (isClosed) return null;
    return result.fold(
      (error) {
        emit(state.copyWith(saving: false));
        return error;
      },
      (saved) {
        emit(FeaturedCategoriesEditorState(settings: saved, stored: saved));
        return null;
      },
    );
  }
}
