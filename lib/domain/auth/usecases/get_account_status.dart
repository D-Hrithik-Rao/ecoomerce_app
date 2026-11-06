import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/domain/auth/repository/auth.dart';
import 'package:babli_fashion/service_locator.dart';

class GetAccountStatusUseCase implements UseCase<AccountStatus, dynamic> {

  @override
  Future<AccountStatus> call({dynamic params}) async {
    return await sl<AuthRepository>().getAccountStatus();
  }

}
