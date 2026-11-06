import 'package:babli_fashion/domain/admin/entities/banner_draft.dart';
import 'package:babli_fashion/domain/admin/usecases/admin_usecases.dart';
import 'package:babli_fashion/domain/admin/usecases/banner_usecases.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/admin_image_picker.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/form_values.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class BannerEditorState {
  final BannerDraft draft;

  /// Categories the banner can open; null while loading, empty when they
  /// could not be loaded.
  final List<CategoryEntity> ? categories;
  final bool uploading;
  final bool saving;
  final bool dirty;
  final bool showErrors;

  const BannerEditorState({
    required this.draft,
    this.categories,
    this.uploading = false,
    this.saving = false,
    this.dirty = false,
    this.showErrors = false,
  });

  Map<String, String> get errors => BannerDraftValidator.validate(draft);

  String? errorFor(String field) => showErrors ? errors[field] : null;

  /// The banner as customers will see it (for the preview).
  BannerEntity get preview => BannerEntity(
    bannerId: draft.bannerId ?? 'preview',
    title: draft.title.trim(),
    subtitle: draft.subtitle.trim(),
    buttonText: draft.buttonText.trim(),
    image: draft.image.trim(),
    categoryId: draft.categoryId,
    active: draft.active,
    order: draft.order,
  );

  BannerEditorState copyWith({
    BannerDraft ? draft,
    List<CategoryEntity> ? categories,
    bool ? uploading,
    bool ? saving,
    bool ? dirty,
    bool ? showErrors,
  }) {
    return BannerEditorState(
      draft: draft ?? this.draft,
      categories: categories ?? this.categories,
      uploading: uploading ?? this.uploading,
      saving: saving ?? this.saving,
      dirty: dirty ?? this.dirty,
      showErrors: showErrors ?? this.showErrors,
    );
  }
}

/// Form state of the banner editor.
class BannerEditorCubit extends Cubit<BannerEditorState> {
  BannerEditorCubit({BannerEntity ? banner, int nextOrder = 0}) : super(BannerEditorState(
    draft: BannerDraft(
      bannerId: banner?.bannerId,
      title: banner?.title ?? '',
      subtitle: banner?.subtitle ?? '',
      buttonText: banner?.buttonText ?? (banner == null ? 'Shop Now' : ''),
      image: banner?.image ?? '',
      categoryId: banner?.categoryId ?? '',
      active: banner?.active ?? true,
      order: banner?.order ?? nextOrder,
    ),
  ));

  Future<void> loadCategories() async {
    var result = await sl<GetAdminCategoriesUseCase>().call();
    if (isClosed) return;
    emit(state.copyWith(categories: result.getOrElse(() => const [])));
  }

  void _update(BannerDraft Function(BannerDraft draft) change) {
    if (state.saving) return;
    emit(state.copyWith(draft: change(state.draft), dirty: true));
  }

  BannerDraft _with(BannerDraft d, {String ? title, String ? subtitle, String ? buttonText, String ? image,
      String ? categoryId, bool ? active, int ? order}) {
    return BannerDraft(
      bannerId: d.bannerId,
      title: title ?? d.title,
      subtitle: subtitle ?? d.subtitle,
      buttonText: buttonText ?? d.buttonText,
      image: image ?? d.image,
      categoryId: categoryId ?? d.categoryId,
      active: active ?? d.active,
      order: order ?? d.order,
    );
  }

  void setTitle(String value) => _update((d) => _with(d, title: value));
  void setSubtitle(String value) => _update((d) => _with(d, subtitle: value));
  void setButtonText(String value) => _update((d) => _with(d, buttonText: value));
  void setCategory(String categoryId) => _update((d) => _with(d, categoryId: categoryId));
  void setActive(bool value) => _update((d) => _with(d, active: value));
  void setOrder(int value) => _update((d) => _with(d, order: value));

  /// Returns an error message when [url] is not a usable image URL.
  String? setImageUrl(String url) {
    if (state.saving || state.uploading) return null;
    var error = validateImageUrl(url);
    if (error != null) return error;
    var normalized = normalizeImageUrl(url);
    if (!normalized.startsWith('https://')) return 'Use an image link that starts with https://.';
    _update((d) => _with(d, image: normalized));
    return null;
  }

  /// Uploads [image] and uses its URL. Returns an error message on failure.
  Future<String?> uploadImage(PickedImage image) async {
    if (state.saving || state.uploading) return null;
    emit(state.copyWith(uploading: true));
    Either<String, String> result;
    try {
      result = await sl<UploadBannerImageUseCase>().call(
        params: UploadBannerImageParams(bytes: image.bytes, fileName: image.fileName),
      );
    } catch (e) {
      result = Left('The upload failed: $e');
    }
    if (isClosed) return null;
    return result.fold(
      (error) {
        emit(state.copyWith(uploading: false));
        return error;
      },
      (url) {
        emit(state.copyWith(uploading: false, draft: _with(state.draft, image: url), dirty: true));
        return null;
      },
    );
  }

  /// Validates and saves. Returns null when validation failed (the form then
  /// shows the errors inline), otherwise the save result.
  Future<Either<String, BannerEntity>?> save() async {
    if (state.saving) return const Left('The banner is already being saved.');
    if (state.uploading) return const Left('Wait for the image upload to finish, then save.');
    if (state.errors.isNotEmpty) {
      emit(state.copyWith(showErrors: true));
      return null;
    }
    emit(state.copyWith(saving: true, showErrors: true));
    Either<String, BannerEntity> result;
    try {
      result = await sl<SaveBannerUseCase>().call(params: state.draft);
    } catch (e) {
      result = Left('Could not save the banner: $e');
    }
    if (isClosed) return result;
    emit(state.copyWith(saving: false, dirty: result.isRight() ? false : state.dirty));
    return result;
  }
}
