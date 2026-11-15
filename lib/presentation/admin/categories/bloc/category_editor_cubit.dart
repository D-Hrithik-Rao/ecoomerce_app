import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/admin/usecases/admin_usecases.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/admin_catalog_sync.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/admin_image_picker.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/form_values.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'category_editor_state.dart';

/// Form state of the category editor.
class CategoryEditorCubit extends Cubit<CategoryEditorState> {
  /// The category being edited; null when creating one.
  final CategoryEntity ? category;

  CategoryEditorCubit({this.category, String parentId = ''}) : super(CategoryEditorState(
    title: category?.title ?? '',
    image: category?.image ?? '',
    parentId: category?.parentId.trim() ?? parentId,
  ));

  void setTitle(String value) {
    if (state.saving) return;
    emit(state.copyWith(title: value, dirty: true));
  }

  /// '' makes it a top-level category.
  void setParent(String parentId) {
    if (state.saving || parentId == state.parentId) return;
    emit(state.copyWith(parentId: parentId, dirty: true));
  }

  /// Returns an error message when [url] is not a usable image URL.
  String? setImageUrl(String url) {
    if (state.saving || state.uploading) return null;
    var error = validateImageUrl(url);
    if (error != null) return error;
    emit(state.copyWith(image: normalizeImageUrl(url), dirty: true));
    return null;
  }

  /// Uploads [image] to the categories' Storage folder and uses its URL.
  /// Returns an error message when the upload failed.
  Future<String?> uploadImage(PickedImage image) async {
    if (state.saving || state.uploading) return null;
    emit(state.copyWith(uploading: true));
    Either<String, String> result;
    try {
      result = await sl<UploadCategoryImageUseCase>().call(
        params: UploadCategoryImageParams(bytes: image.bytes, fileName: image.fileName),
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
        emit(state.copyWith(uploading: false, image: url, dirty: true));
        return null;
      },
    );
  }

  /// Validates and saves. Returns null when validation failed (the form then
  /// shows the errors inline), otherwise the save result.
  Future<Either<String, CategoryEntity>?> save() async {
    if (state.saving) return const Left('The category is already being saved.');
    if (state.uploading) return const Left('Wait for the image upload to finish, then save.');
    if (!state.isValid) {
      emit(state.copyWith(showErrors: true));
      return null;
    }
    emit(state.copyWith(saving: true, showErrors: true));
    Either<String, CategoryEntity> result;
    try {
      result = await sl<SaveCategoryUseCase>().call(
        params: CategoryDraft(
          categoryId: category?.categoryId,
          title: state.title.trim(),
          image: state.image.trim(),
          parentId: state.parentId,
        ),
      );
    } catch (e) {
      result = Left('Could not save the category: $e');
    }
    if (isClosed) return result;
    emit(state.copyWith(saving: false, dirty: result.isRight() ? false : state.dirty));
    if (result.isRight()) AdminCatalogSync.categoriesChanged();
    return result;
  }
}
