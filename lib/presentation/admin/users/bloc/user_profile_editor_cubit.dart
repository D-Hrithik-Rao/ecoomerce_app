import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/admin/usecases/admin_usecases.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'user_profile_editor_state.dart';

/// Age options and saving for the edit profile dialog.
class UserProfileEditorCubit extends Cubit<UserProfileEditorState> {
  final String userId;

  UserProfileEditorCubit({required this.userId})
    : super(const UserProfileEditorState(loadingAges: true));

  static const _agesError = 'Could not load the age ranges. Check your connection and try again.';
  static const _saveError = 'Could not save the profile. Check your connection and try again.';

  Future<void> loadAgeOptions() async {
    emit(UserProfileEditorState(
      ageOptions: state.ageOptions,
      loadingAges: true,
      saving: state.saving,
      saveError: state.saveError,
    ));

    Either<String, List<String>> result;
    try {
      result = await sl<GetAgeOptionsUseCase>().call();
    } catch (_) {
      result = const Left(_agesError);
    }
    if (isClosed) return;

    result.fold(
      (error) => emit(UserProfileEditorState(
        ageOptions: state.ageOptions,
        agesError: error,
        saving: state.saving,
        saveError: state.saveError,
      )),
      (options) => emit(UserProfileEditorState(
        // Distinct values: the dropdown needs exactly one item per value.
        ageOptions: options.toSet().toList(),
        saving: state.saving,
        saveError: state.saveError,
      )),
    );
  }

  /// Saves [update] (validated by [UpdateUserProfileUseCase]) and returns
  /// the saved user or a user-facing error, which also stays in the state.
  Future<Either<String, AdminUserEntity>> save(UserProfileUpdate update) async {
    if (state.saving) return const Left('The profile is already being saved.');
    emit(UserProfileEditorState(
      ageOptions: state.ageOptions,
      loadingAges: state.loadingAges,
      agesError: state.agesError,
      saving: true,
    ));

    Either<String, AdminUserEntity> result;
    try {
      result = await sl<UpdateUserProfileUseCase>().call(
        params: UpdateUserProfileParams(userId: userId, update: update),
      );
    } catch (_) {
      result = const Left(_saveError);
    }
    if (isClosed) return result;

    emit(UserProfileEditorState(
      ageOptions: state.ageOptions,
      loadingAges: state.loadingAges,
      agesError: state.agesError,
      saveError: result.fold((error) => error, (_) => null),
    ));
    return result;
  }
}
