import 'package:dartz/dartz.dart';
import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/data/auth/models/user_creation_req.dart';
import 'package:babli_fashion/domain/auth/repository/auth.dart';
import 'package:babli_fashion/service_locator.dart';

class SignupUseCase implements UseCase<Either,UserCreationReq> {


  @override
  Future<Either> call({UserCreationReq ? params}) async {
    return await sl<AuthRepository>().signup(params!);
  }

  
}