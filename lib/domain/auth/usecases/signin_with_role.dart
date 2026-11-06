import 'package:dartz/dartz.dart';
import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/data/auth/models/user_signin_req.dart';
import 'package:babli_fashion/domain/auth/entity/session_role.dart';
import 'package:babli_fashion/domain/auth/repository/auth.dart';
import 'package:babli_fashion/domain/auth/usecases/resolve_session_role.dart';
import 'package:babli_fashion/service_locator.dart';

/// Signs in with the existing email/password flow, then resolves the role so
/// the UI can route admins to the dashboard. Returns `Right(SessionRole)`.
class SigninWithRoleUseCase implements UseCase<Either, UserSigninReq> {

  @override
  Future<Either> call({UserSigninReq ? params}) async {
    var result = await sl<AuthRepository>().signin(params!);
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
