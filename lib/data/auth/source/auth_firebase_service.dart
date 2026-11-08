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
    var email = (user.email ?? '').trim();
    UserCredential created;
    try {
      created = await _authInstance.createUserWithEmailAndPassword(
        email: email,
        password: user.password ?? ''
      );
    } on FirebaseAuthException catch (e) {
      return Left(signupMessage(e.code));
    } catch (e) {
      return const Left(signupFailed);
    }

    var account = created.user!;
    try {
      // validSignup compares this email with the token's email, and accepts
      // only an empty image (an email/password account has no photo).
      await _db.doc(_paths.user(account.uid)).set({
        'firstName' : user.firstName,
        'lastName' : user.lastName,
        'email' : account.email ?? email,
        'gender' : user.gender,
        'age' : user.age,
        'image' : null,
        'userId': account.uid
      }).timeout(const Duration(seconds: 20));
    } catch (e) {
      // An account without its profile can't shop and blocks a new signup
      // with the same email: remove the brand-new account again.
      try {
        await account.delete();
      } catch (_) {}
      try {
        await _authInstance.signOut();
      } catch (_) {}
      return const Left(profileFailed);
    }
    return const Right('Sign up was successfull');
  }

  static const signupFailed = 'Sign up failed. Please try again.';
  static const profileFailed = "Your account couldn't be set up. Check your connection and try again.";

  /// The user-facing message for a sign-up [code] of Firebase
  /// Authentication; never empty.
  static String signupMessage(String code) {
    switch (code) {
      case 'weak-password':
        return 'The password provided is too weak';
      case 'email-already-in-use':
        return 'An account already exists with that email.';
      case 'invalid-email':
        return 'Enter a valid email address.';
      case 'network-request-failed':
        return 'No internet connection. Please try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      case 'operation-not-allowed':
        return "Sign up isn't available for this store right now. Please contact support.";
      default:
        return signupFailed;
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

  /// True when the signed-in user is an admin of this business whose store
  /// is not locked ([SessionCheck.admin]). Roles come from documents
  /// (MULTI_BUSINESS_SPEC.md §0); [forceRefresh] also refreshes the ID token
  /// first, so a disabled or revoked account is not let in.
  @override
  Future<bool> isAdmin({bool forceRefresh = false}) async {
    if (forceRefresh) return await checkSession() == SessionCheck.admin;
    var currentUser = _authInstance.currentUser;
    if (currentUser == null || !inBuildTenant(currentUser)) return false;
    return await roleFromDocuments(currentUser.uid) == SessionCheck.admin;
  }

  /// Refreshes the ID token with the server (the only way to learn that the
  /// account was disabled, deleted or its sessions revoked), then decides
  /// the role from documents:
  /// - `PlatformAdmins/{uid}.active`: [SessionCheck.superAdminInStoreApp]
  /// - `Businesses/{bid}/Users/{uid}.role == 'admin'`: [SessionCheck.admin],
  ///   or [SessionCheck.adminLocked] while `Public/profile.status` is
  ///   'locked'
  /// - a shopper while the profile is locked with `lockMode` 'all':
  ///   [SessionCheck.storeUnavailable]
  /// - otherwise [SessionCheck.customer].
  /// Custom claims are ignored.
  @override
  Future<SessionCheck> checkSession() async {
    var currentUser = _authInstance.currentUser;
    if (currentUser == null) return SessionCheck.expired;
    // A session restored from another account pool (e.g. an install from
    // before the business moved to its own tenant) can read nothing here.
    if (!inBuildTenant(currentUser)) return SessionCheck.expired;
    try {
      await currentUser.getIdToken(true).timeout(const Duration(seconds: 6));
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'user-disabled':
          return SessionCheck.disabled;
        case 'user-not-found':
        case 'user-token-expired':
        case 'invalid-user-token':
          return SessionCheck.expired;
        default:
          // Server not reachable: the documents below come from the offline
          // copy when there is one. The rules check the same documents.
          break;
      }
    } catch (e) {
      // Offline or slow network (timeout).
    }
    return roleFromDocuments(currentUser.uid);
  }

  /// True when [user] belongs to this build's account pool (`TENANT_ID`;
  /// `''` is the project pool). Setting `FirebaseAuth.tenantId` only
  /// affects new sign-ins, not a user restored from the device.
  bool inBuildTenant(User user) => _tenantOf(user) == _paths.context.tenantId;

  static String _tenantOf(User user) {
    try {
      return user.tenantId ?? '';
    } catch (_) {
      // Test doubles without a tenant (the real getter never throws).
      return '';
    }
  }

  /// The role of [uid] from `PlatformAdmins/{uid}`, the business `Users`
  /// profile and `Public/profile`. A document that can't be read counts as
  /// missing, so the user is at most treated as a customer (the rules
  /// enforce the same documents server-side).
  Future<SessionCheck> roleFromDocuments(String uid) async {
    var results = await Future.wait([
      _readOrNull(_paths.platformAdmin(uid)),
      _readOrNull(_paths.user(uid)),
      _readOrNull(_paths.publicProfile),
    ]);
    var platformAdmin = results[0];
    var user = results[1];
    var profile = results[2];
    if (platformAdmin?['active'] == true) return SessionCheck.superAdminInStoreApp;
    var locked = profile?['status'] == 'locked';
    if (user?['role'] == 'admin') return locked ? SessionCheck.adminLocked : SessionCheck.admin;
    if (locked && profile?['lockMode'] == 'all') return SessionCheck.storeUnavailable;
    return SessionCheck.customer;
  }

  Future<Map<String, dynamic> ?> _readOrNull(String path) async {
    try {
      var doc = await _db.doc(path).get().timeout(const Duration(seconds: 6));
      return doc.data();
    } catch (e) {
      return null;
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