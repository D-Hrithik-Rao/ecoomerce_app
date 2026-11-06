import 'package:dartz/dartz.dart';
import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/domain/auth/repository/auth.dart';
import 'package:babli_fashion/service_locator.dart';

class SignOutUseCase implements UseCase<Either, dynamic> {

  @override
  Future<Either> call({dynamic params}) async {
    return await sl<AuthRepository>().signOut();
  }

}
