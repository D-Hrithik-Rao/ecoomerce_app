import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/di/locator.dart';
import '../../../data/auth/models/admin_key_activation_req.dart';
import '../../../domain/auth/entity/session_role.dart';
import '../../../domain/auth/usecases/activate_admin_key.dart';

class ActivateAdminKeyState {
  final bool submitting;

  /// Message of the last failed attempt.
  final String ? error;

  /// Where the account leads once activated (normally [SessionRole.admin]).
  final SessionRole ? role;

  const ActivateAdminKeyState({this.submitting = false, this.error, this.role});
}

/// Runs [ActivateAdminKeyUseCase] for the "Activate with key" screen.
class ActivateAdminKeyCubit extends Cubit<ActivateAdminKeyState> {
  final ActivateAdminKeyUseCase _activate;

  ActivateAdminKeyCubit({ActivateAdminKeyUseCase ? activate})
    : _activate = activate ?? (sl.isRegistered<ActivateAdminKeyUseCase>() ? sl<ActivateAdminKeyUseCase>() : ActivateAdminKeyUseCase()),
      super(const ActivateAdminKeyState());

  Future<void> submit(AdminKeyActivationReq request) async {
    if (state.submitting) return;
    emit(const ActivateAdminKeyState(submitting: true));
    try {
      var result = await _activate(params: request);
      result.fold(
        (error) => emit(ActivateAdminKeyState(error: error.toString())),
        (role) => emit(ActivateAdminKeyState(role: role is SessionRole ? role : SessionRole.customer)),
      );
    } catch (e) {
      emit(const ActivateAdminKeyState(error: 'Activation failed. Please try again.'));
    }
  }
}
