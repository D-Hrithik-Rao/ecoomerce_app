import 'package:dartz/dartz.dart';
import 'package:babli_fashion/data/auth/models/user.dart';
import 'package:babli_fashion/data/auth/models/user_creation_req.dart';
import 'package:babli_fashion/data/auth/models/user_signin_req.dart';
import 'package:babli_fashion/data/auth/source/auth_firebase_service.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/domain/auth/entity/session_check.dart';
import 'package:babli_fashion/domain/auth/repository/auth.dart';
import 'package:babli_fashion/service_locator.dart';

class AuthRepositoryImpl extends AuthRepository {

  
  @override
  Future<Either> signup(UserCreationReq user) async {
    return await sl<AuthFirebaseService>().signup(user);
  }
  
  @override
  Future<Either> getAges() async {
    return await sl<AuthFirebaseService>().getAges();
  }

  @override
  Future<Either> signin(UserSigninReq user) async {
     return await sl<AuthFirebaseService>().signin(user);
  }
  
  @override
  Future<Either> sendPasswordResetEmail(String email) async {
    return await sl<AuthFirebaseService>().sendPasswordResetEmail(email);
  }
  
  @override
  Future<bool> isLoggedIn() async {
    return await sl<AuthFirebaseService>().isLoggedIn();
  }
  
  @override
  Future < Either > getUser() async {
    var user = await sl < AuthFirebaseService > ().getUser();
    return user.fold(
      (error) {
        return Left(error);
      },
      (data) {
        // Accounts created outside the app (e.g. in the console) may have no
        // profile document.
        if (data == null) {
          return const Left('Profile not found');
        }
        try {
          return Right(
            UserModel.fromMap(data).toEntity()
          );
        } catch (e) {
          return const Left('Profile data is incomplete');
        }
      }
    );
  }

  @override
  Future<bool> isAdmin({bool forceRefresh = false}) async {
    return await sl<AuthFirebaseService>().isAdmin(forceRefresh: forceRefresh);
  }

  @override
  Future<SessionCheck> checkSession() async {
    return await sl<AuthFirebaseService>().checkSession();
  }

  @override
  Future<AccountStatus> getAccountStatus() async {
    return await sl<AuthFirebaseService>().getAccountStatus();
  }

  @override
  Future<Either> signOut() async {
    return await sl<AuthFirebaseService>().signOut();
  }

  @override
  String ? currentUserId() {
    return sl<AuthFirebaseService>().currentUserId();
  }

}