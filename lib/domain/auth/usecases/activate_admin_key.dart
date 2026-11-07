import 'package:dartz/dartz.dart';

import '../../../core/di/locator.dart';
import '../../../core/usecase/usecase.dart';
import '../../../data/auth/models/admin_key_activation_req.dart';
import '../entity/admin_key.dart';
import '../entity/session_role.dart';
import '../repository/admin_key_repository.dart';
import 'resolve_session_role.dart';

/// Activates a licence key, then resolves the session again (fresh ID
/// token, roles from documents) so the caller can open the screen the
/// account now leads to: normally the admin dashboard.
///
/// Returns `Left(message)`, `Right(SessionRole)` once activated, or
/// `Right(AdminKeyActivation.verificationSent / stillUnverified)` while a
/// key bound to the account's email waits for that email to be verified.
class ActivateAdminKeyUseCase implements UseCase<Either, AdminKeyActivationReq> {

  @override
  Future<Either> call({AdminKeyActivationReq ? params}) async {
    return _finish(await sl<AdminKeyRepository>().activate(params!));
  }

  /// "Continue" on the verification step.
  Future<Either> continueAfterVerification(AdminKeyActivationReq request) async {
    return _finish(await sl<AdminKeyRepository>().continueAfterVerification(request));
  }

  /// "Resend email" on the verification step: `Right(message)` or
  /// `Left(message)`.
  Future<Either<String, String>> resendVerificationEmail() => sl<AdminKeyRepository>().resendVerificationEmail();

  /// "Cancel" on the verification step: signs out.
  Future<void> cancel() => sl<AdminKeyRepository>().cancel();

  Future<Either> _finish(Either<String, AdminKeyActivation> result) async {
    if (result.isLeft()) return result;
    var outcome = result.getOrElse(() => AdminKeyActivation.activated);
    if (outcome == AdminKeyActivation.verificationSent || outcome == AdminKeyActivation.stillUnverified) {
      return Right(outcome);
    }

    var role = await sl<ResolveSessionRoleUseCase>().call();
    if (role == SessionRole.disabled) {
      return const Left('This account has been deactivated. Please contact support.');
    }
    if (role == SessionRole.signedOut) {
      return const Left('Your session could not be verified. Please sign in again.');
    }
    // The role is read right after the commit; a read that timed out counts
    // as "customer". The account is an admin now, so open the dashboard:
    // AdminGuard verifies again and offers "Refresh access".
    if (role == SessionRole.customer) return const Right(SessionRole.admin);
    return Right(role);
  }
}
