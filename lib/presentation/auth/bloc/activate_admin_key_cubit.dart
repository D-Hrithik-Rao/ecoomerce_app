import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/di/locator.dart';
import '../../../data/auth/models/admin_key_activation_req.dart';
import '../../../domain/auth/entity/admin_key.dart';
import '../../../domain/auth/entity/session_role.dart';
import '../../../domain/auth/usecases/activate_admin_key.dart';

class ActivateAdminKeyState {
  final bool submitting;

  /// Message of the last failed attempt.
  final String ? error;

  /// Where the account leads once activated (normally [SessionRole.admin]).
  final SessionRole ? role;

  /// Set while the key waits for this email address to be verified: the
  /// screen shows "verify your email, then tap Continue".
  final String ? verifyEmail;

  /// A neutral note on the verification step (e.g. "email sent again").
  final String ? info;

  const ActivateAdminKeyState({this.submitting = false, this.error, this.role, this.verifyEmail, this.info});

  bool get verifying => verifyEmail != null;
}

/// Runs [ActivateAdminKeyUseCase] for the "Activate with key" screen.
class ActivateAdminKeyCubit extends Cubit<ActivateAdminKeyState> {
  static const genericError = 'Activation failed. Please try again.';

  final ActivateAdminKeyUseCase _activate;

  /// The request waiting for the email verification.
  AdminKeyActivationReq ? _pending;

  ActivateAdminKeyCubit({ActivateAdminKeyUseCase ? activate})
    : _activate = activate ?? (sl.isRegistered<ActivateAdminKeyUseCase>() ? sl<ActivateAdminKeyUseCase>() : ActivateAdminKeyUseCase()),
      super(const ActivateAdminKeyState());

  Future<void> submit(AdminKeyActivationReq request) async {
    if (state.submitting) return;
    _emit(const ActivateAdminKeyState(submitting: true));
    await _handle(request, () => _activate(params: request), verifying: false);
  }

  /// "Continue" after opening the verification link.
  Future<void> continueAfterVerification() async {
    var request = _pending;
    if (state.submitting || request == null) return;
    _emit(ActivateAdminKeyState(submitting: true, verifyEmail: state.verifyEmail));
    await _handle(request, () => _activate.continueAfterVerification(request), verifying: true);
  }

  /// "Resend email" on the verification step.
  Future<void> resendVerificationEmail() async {
    if (state.submitting || !state.verifying) return;
    var email = state.verifyEmail;
    _emit(ActivateAdminKeyState(submitting: true, verifyEmail: email));
    try {
      var result = await _activate.resendVerificationEmail();
      result.fold(
        (error) => _emit(ActivateAdminKeyState(verifyEmail: email, error: error)),
        (message) => _emit(ActivateAdminKeyState(verifyEmail: email, info: message)),
      );
    } catch (_) {
      _emit(ActivateAdminKeyState(verifyEmail: email, error: genericError));
    }
  }

  /// Leaves the verification step: signs out and shows the form again.
  Future<void> cancelVerification() async {
    _pending = null;
    try {
      await _activate.cancel();
    } catch (_) {
      // Signed out or not, the form is shown again.
    }
    _emit(const ActivateAdminKeyState());
  }

  Future<void> _handle(AdminKeyActivationReq request, Future<dynamic> Function() run, {required bool verifying}) async {
    var email = request.email.trim();
    try {
      var result = await run();
      result.fold(
        (error) => _emit(ActivateAdminKeyState(error: error.toString(), verifyEmail: verifying ? email : null)),
        (value) {
          if (value is AdminKeyActivation) {
            _pending = request;
            _emit(ActivateAdminKeyState(
              verifyEmail: email,
              error: value == AdminKeyActivation.stillUnverified ? _notVerifiedYet : null,
            ));
            return;
          }
          _pending = null;
          _emit(ActivateAdminKeyState(role: value is SessionRole ? value : SessionRole.customer));
        },
      );
    } catch (e) {
      _emit(ActivateAdminKeyState(error: genericError, verifyEmail: verifying ? email : null));
    }
  }

  static const _notVerifiedYet = "Your email isn't verified yet. Open the link in the email we sent, then tap Continue.";

  /// The screen may be closed while a request runs; its result is then
  /// dropped instead of throwing.
  void _emit(ActivateAdminKeyState next) {
    if (!isClosed) emit(next);
  }
}
