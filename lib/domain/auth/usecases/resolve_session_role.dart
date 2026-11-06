import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/domain/auth/entity/session_check.dart';
import 'package:babli_fashion/domain/auth/entity/session_role.dart';
import 'package:babli_fashion/domain/auth/repository/auth.dart';
import 'package:babli_fashion/service_locator.dart';

/// Decides where the signed-in user goes: the admin dashboard (verified
/// `admin` claim), the customer app, or back to sign in when the account has
/// been deactivated or the session is no longer valid (the user is signed
/// out in those cases).
class ResolveSessionRoleUseCase implements UseCase<SessionRole, dynamic> {

  @override
  Future<SessionRole> call({dynamic params}) async {
    var repository = sl<AuthRepository>();
    switch (await repository.checkSession()) {
      case SessionCheck.admin:
        return SessionRole.admin;
      case SessionCheck.disabled:
        await repository.signOut();
        return SessionRole.disabled;
      case SessionCheck.expired:
        await repository.signOut();
        return SessionRole.signedOut;
      case SessionCheck.customer:
        break;
    }
    var status = await repository.getAccountStatus();
    if (status == AccountStatus.disabled || status == AccountStatus.deleted) {
      await repository.signOut();
      return SessionRole.disabled;
    }
    return SessionRole.customer;
  }

}
