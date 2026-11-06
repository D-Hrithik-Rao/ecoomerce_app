import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/domain/auth/repository/auth.dart';
import 'package:babli_fashion/service_locator.dart';

/// Uid of the signed-in user, or null when signed out.
class GetCurrentUserIdUseCase implements UseCase<String?, dynamic> {

  @override
  Future<String?> call({dynamic params}) async {
    return sl<AuthRepository>().currentUserId();
  }

}
