import 'package:dartz/dartz.dart';

import '../../../core/di/locator.dart';
import '../../../core/usecase/usecase.dart';
import '../../../data/auth/models/admin_key_activation_req.dart';
import '../entity/session_role.dart';
import '../repository/admin_key_repository.dart';
import 'resolve_session_role.dart';

/// Activates a licence key, then resolves the session again (fresh ID
/// token, roles from documents) so the caller can open the screen the
/// account now leads to: normally the admin dashboard. Returns
/// `Right(SessionRole)` or `Left(message)`.
class ActivateAdminKeyUseCase implements UseCase<Either, AdminKeyActivationReq> {

  @override
  Future<Either> call({AdminKeyActivationReq ? params}) async {
    var result = await sl<AdminKeyRepository>().activate(params!);
    if (result.isLeft()) return result;

    var role = await sl<ResolveSessionRoleUseCase>().call();
    if (role == SessionRole.disabled) {
      return const Left('This account has been deactivated. Please contact support.');
    }
    if (role == SessionRole.signedOut) {
      return const Left('Your session could not be verified. Please sign in again.');
    }
    return Right(role);
  }
}
