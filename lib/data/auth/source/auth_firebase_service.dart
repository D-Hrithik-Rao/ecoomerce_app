import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/firestore/firestore_paths.dart';
import '../../../domain/auth/entity/account_status.dart';
import '../../../domain/auth/entity/session_check.dart';
import '../models/user_creation_req.dart';
import '../models/user_signin_req.dart';

abstract class AuthFirebaseService {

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

class AuthFirebaseServiceImpl extends AuthFirebaseService {

  final FirebaseFirestore ? _firestore;
  final FirebaseAuth ? _auth;
  final FirestorePaths _paths;

  /// Defaults are resolved on first use, so creating the service (e.g. when
  /// it is registered in get_it) never touches Firebase.
  AuthFirebaseServiceImpl({
    FirebaseFirestore ? firestore,
    FirebaseAuth ? auth,
    FirestorePaths ? paths,
  }) : _firestore = firestore,
       _auth = auth,
       _paths = paths ?? const FirestorePaths.fromEnvironment();

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  FirebaseAuth get _authInstance => _auth ?? FirebaseAuth.instance;

  @override
  Future<Either> signup(UserCreationReq user) async {
    try {

      var returnedData = await _authInstance.createUserWithEmailAndPassword(
        email: user.email!,
        password: user.password!
      );

     await _db.doc(
        _paths.user(returnedData.user!.uid)
      ).set(
        {
          'firstName' : user.firstName,
          'lastName' : user.lastName,
          'email' : user.email,
          'gender' : user.gender,
          'age' : user.age,
          'image' :returnedData.user!.photoURL,
          'userId': returnedData.user!.uid
        }
      );

      return const Right(
        'Sign up was successfull'
      );

    } on FirebaseAuthException catch(e){
      String message = '';
      
      if(e.code == 'weak-password') {
        message = 'The password provided is too weak';
      } else if (e.code == 'email-already-in-use') {
        message = 'An account already exists with that email.';
      }
      return Left(message);
    }
  }
  
  @override
  Future<Either> getAges() async {
    try {
      var returnedData = await _db.collection(_paths.ages).get();
      return Right(
        returnedData.docs
      );
    } catch (e) {
      return const Left(
        'Please try again'
      );
    }
  }
  
  @override
  Future<Either> signin(UserSigninReq user) async {
     try {
       await _authInstance.signInWithEmailAndPassword(
        email: user.email!,
        password: user.password!
      );
      return const Right(
        'Sign in was successfull'
      );

    } on FirebaseAuthException catch(e){
      String message = '';
      
      if(e.code == 'invalid-email') {
        message = 'Not user found for this email';
      } else if (e.code == 'invalid-credential') {
        message = 'Wrong password provided for this user';
      } else if (e.code == 'user-disabled') {
        message = 'This account has been deactivated. Please contact support.';
      } else if (e.code == 'too-many-requests') {
        message = 'Too many attempts. Please wait a moment and try again.';
      } else if (e.code == 'network-request-failed') {
        message = 'No internet connection. Please try again.';
      } else {
        message = 'Sign in failed. Please try again.';
      }

      return Left(message);
    }
  }
  
  @override
  Future<Either> sendPasswordResetEmail(String email) async {
    try {
      await _authInstance.sendPasswordResetEmail(email: email);
      return const Right(
        'Password reset email is sent'
      );
    } catch (e){
      return const Left(
        'Please try again'
      );
    }
  }
  
  @override
  Future<bool> isLoggedIn() async {
    if (_authInstance.currentUser != null) {
      return true;
    } else {
      return false;
    }
  }
  
  @override
  Future<Either> getUser() async {
    try {
    var currentUser = _authInstance.currentUser;
    var userData = await _db.collection(_paths.users).doc(
      currentUser?.uid
    ).get().then((value) => value.data());
    return Right(
      userData
    );
    } catch(e) {
      return const Left(
        'Please try again'
      );
    }
  }

  @override
  Future<bool> isAdmin({bool forceRefresh = false}) async {
    if (forceRefresh) return await checkSession() == SessionCheck.admin;
    var currentUser = _authInstance.currentUser;
    if (currentUser == null) return false;
    try {
      var token = await currentUser.getIdTokenResult().timeout(const Duration(seconds: 3));
      return token.claims?['admin'] == true;
    } catch (e) {
      return false;
    }
  }

  @override
  Future<SessionCheck> checkSession() async {
    var currentUser = _authInstance.currentUser;
    if (currentUser == null) return SessionCheck.expired;
    try {
      // The admin claim can only be set server-side (Admin SDK). A forced
      // refresh picks up a claim granted after the current token was issued,
      // and fails when an admin disabled or revoked the account.
      var token = await currentUser.getIdTokenResult(true).timeout(const Duration(seconds: 6));
      return token.claims?['admin'] == true ? SessionCheck.admin : SessionCheck.customer;
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'user-disabled':
          return SessionCheck.disabled;
        case 'user-not-found':
        case 'user-token-expired':
        case 'invalid-user-token':
          return SessionCheck.expired;
        default:
          return _cachedSession();
      }
    } catch (e) {
      // Offline or slow network (timeout).
      return _cachedSession();
    }
  }

  /// Uses the cached token when the server cannot be reached. A revoked,
  /// expired or disabled session never keeps admin access this way: the
  /// SDK signs such users out when a refresh is rejected.
  Future<SessionCheck> _cachedSession() async {
    var currentUser = _authInstance.currentUser;
    if (currentUser == null) return SessionCheck.expired;
    try {
      var token = await currentUser.getIdTokenResult().timeout(const Duration(seconds: 3));
      return token.claims?['admin'] == true ? SessionCheck.admin : SessionCheck.customer;
    } catch (e) {
      return SessionCheck.customer;
    }
  }

  @override
  Future<AccountStatus> getAccountStatus() async {
    var currentUser = _authInstance.currentUser;
    if (currentUser == null) return AccountStatus.active;
    try {
      var userData = await _db.collection(_paths.users).doc(
        currentUser.uid
      ).get().timeout(const Duration(seconds: 6));
      return AccountStatus.fromValue(userData.data()?['accountStatus']);
    } catch (e) {
      // Security rules enforce the status server-side, so a failed lookup
      // (e.g. offline) must not lock the user out of browsing.
      return AccountStatus.active;
    }
  }

  @override
  Future<Either> signOut() async {
    try {
      await _authInstance.signOut();
      return const Right('Signed out');
    } catch (e) {
      return const Left('Could not sign out. Please try again.');
    }
  }

  @override
  String ? currentUserId() {
    return _authInstance.currentUser?.uid;
  }

}