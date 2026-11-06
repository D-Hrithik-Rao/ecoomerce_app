import 'package:dartz/dartz.dart';
import 'package:babli_fashion/data/auth/models/user_creation_req.dart';

import '../../../data/auth/models/user_signin_req.dart';
import '../entity/account_status.dart';
import '../entity/session_check.dart';

abstract class AuthRepository {

  Future<Either> signup(UserCreationReq user);
  Future<Either> signin(UserSigninReq user);
  Future<Either> getAges();
  Future<Either> sendPasswordResetEmail(String email);
  Future<bool> isLoggedIn();
  Future<Either> getUser();
  Future<bool> isAdmin({bool forceRefresh = false});
  Future<SessionCheck> checkSession();
  Future<AccountStatus> getAccountStatus();
  Future<Either> signOut();
  String ? currentUserId();
}
