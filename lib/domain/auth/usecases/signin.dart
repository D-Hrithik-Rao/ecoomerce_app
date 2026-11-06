import 'package:dartz/dartz.dart';
import 'package:babli_fashion/core/usecase/usecase.dart';
import 'package:babli_fashion/data/auth/models/user_signin_req.dart';
import 'package:babli_fashion/domain/auth/repository/auth.dart';
import 'package:babli_fashion/service_locator.dart';

class SigninUseCase implements UseCase<Either,UserSigninReq> {

  @override
  Future<Either> call({UserSigninReq ? params}) async {
    return sl<AuthRepository>().signin(params!);
  }

}