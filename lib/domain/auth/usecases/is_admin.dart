import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/domain/auth/repository/auth.dart';
import 'package:babli_fashion/service_locator.dart';

/// True for an admin of this business (`Users/{uid}.role`, store not
/// locked). Pass `params: true` to force an ID token
/// refresh (use it before entering the admin area).
class IsAdminUseCase implements UseCase<bool, bool> {

  @override
  Future<bool> call({bool ? params}) async {
    return await sl<AuthRepository>().isAdmin(forceRefresh: params ?? false);
  }

}
