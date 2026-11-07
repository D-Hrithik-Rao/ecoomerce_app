import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/firestore/firestore_paths.dart';
import '../../../domain/auth/entity/admin_key.dart';
import '../models/admin_key_activation_req.dart';

/// Licence-key activation without Cloud Functions (Spark mode,
/// MULTI_BUSINESS_SPEC.md §0 and §0.1).
abstract class AdminKeyFirebaseService {
  /// Signs in (or creates the account), checks the key and commits the
  /// activation batch. A key bound to an email that is not verified yet
  /// sends a verification email instead
  /// ([AdminKeyActivation.verificationSent]) and keeps the account signed
  /// in. Any `Left` signs the account out again (a brand-new account is
  /// deleted), so a failed attempt never leaves a session behind.
  Future<Either<String, AdminKeyActivation>> activate(AdminKeyActivationReq request);

  /// "Continue" after the verification email: reloads the account, refreshes
  /// the ID token and activates once the email is verified. Keeps the
  /// session on failure, so the user can try again or cancel.
  Future<Either<String, AdminKeyActivation>> continueAfterVerification(AdminKeyActivationReq request);

  /// Sends the verification email again to the signed-in account.
  Future<Either<String, String>> resendVerificationEmail();

  /// Leaves the verification step: signs out.
  Future<void> cancel();
}

/// User-facing messages of the activation.
class AdminKeyMessages {
  static const notFound = 'This key was not found. Check it and try again. A key works only in the store it was made for.';
  static const used = 'This key has already been used. Ask your platform provider for a new key.';
  static const revoked = 'This key has been revoked. Ask your platform provider for a new key.';
  static const expired = 'This key has expired. Ask your platform provider for a new key.';
  static const otherEmail = 'This key was issued for a different email address. Sign up with that email.';
  static const wrongPassword = 'This email already has an account in this store. Enter its password.';
  static const weakPassword = 'The password is too weak. Use at least 6 characters.';
  static const invalidEmail = 'Enter a valid email address.';
  static const deactivated = 'This account has been deactivated. Please contact support.';
  static const notActive = "This account can't become an admin while it is restricted. Contact your platform provider.";
  static const platformAdmin = "Platform administrator accounts can't become store admins. Use the Super Admin app, "
    'or a separate account for this store.';
  static const storeLocked = "This store is locked, so admin access can't be activated now. Contact your platform provider.";
  static const tooManyAttempts = 'Too many attempts. Please wait a moment and try again.';
  static const offline = 'No internet connection. Please try again.';
  static const refused = "The key couldn't be activated. The store may be locked, or the key was used meanwhile. "
    'Contact your platform provider.';
  static const generic = 'Activation failed. Please try again.';
  static const activated = 'Admin access activated.';
  static const alreadyAdmin = 'This account is already an admin of this store.';
  static const notVerifiedYet = "Your email isn't verified yet. Open the link in the email we sent, then tap Continue.";
  static const verificationResent = 'Verification email sent again.';
}

class AdminKeyFirebaseServiceImpl implements AdminKeyFirebaseService {
  final FirebaseFirestore ? _firestore;
  final FirebaseAuth ? _auth;
  final FirestorePaths _paths;
  final DateTime Function() _now;

  /// Defaults are resolved on first use, so creating the service never
  /// touches Firebase. [now] is the device clock (tests pass a fixed one);
  /// the rules check the expiry with the server time.
  AdminKeyFirebaseServiceImpl({
    FirebaseFirestore ? firestore,
    FirebaseAuth ? auth,
    FirestorePaths ? paths,
    DateTime Function() ? now,
  }) : _firestore = firestore,
       _auth = auth,
       _paths = paths ?? const FirestorePaths.fromEnvironment(),
       _now = now ?? DateTime.now;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  FirebaseAuth get _authInstance => _auth ?? FirebaseAuth.instance;

  @override
  Future<Either<String, AdminKeyActivation>> activate(AdminKeyActivationReq request) =>
    _run(request, continuing: false);

  @override
  Future<Either<String, AdminKeyActivation>> continueAfterVerification(AdminKeyActivationReq request) =>
    _run(request, continuing: true);

  @override
  Future<Either<String, String>> resendVerificationEmail() async {
    var user = _authInstance.currentUser;
    if (user == null) return const Left(AdminKeyMessages.generic);
    try {
      await user.sendEmailVerification().timeout(const Duration(seconds: 20));
      return const Right(AdminKeyMessages.verificationResent);
    } on FirebaseAuthException catch (e) {
      return Left(_authMessage(e));
    } on TimeoutException {
      return const Left(AdminKeyMessages.offline);
    } catch (e) {
      return const Left(AdminKeyMessages.generic);
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await _authInstance.signOut();
    } catch (_) {
      // Nothing more to do; the next start resolves the session again.
    }
  }

  /// 1. Creates the account in this business (the app is already pointed at
  ///    its tenant), or signs in when the email already has an account here.
  /// 2. Refuses project-pool platform administrators, inactive profiles and
  ///    a locked store, and reads `AdminKeys/{sha256}` to explain a key
  ///    that is missing, used, revoked, expired or bound to another email.
  ///    No profile is written before these checks pass.
  /// 3. A key bound to an email needs that email verified (the rules check
  ///    `email_verified`): sends the verification email and stops, or, when
  ///    [continuing], reloads the account and refreshes the token.
  /// 4. Writes the normal signup profile when it is missing, then commits
  ///    the ONE batch the rules accept: the key marked used (with the
  ///    normalised key as `proof`), `Users/{uid}.role = 'admin'`,
  ///    `Admins/{uid}` and an `AuditLog` entry.
  Future<Either<String, AdminKeyActivation>> _run(AdminKeyActivationReq request, {required bool continuing}) async {
    var keyError = AdminKey.formatError(request.key);
    if (keyError != null) return Left(keyError);
    var formError = request.validationError();
    if (formError != null) return Left(formError);

    var normalised = AdminKey.normalise(request.key);
    var keyId = AdminKey.hashOf(normalised);
    _SignedIn ? account;
    String message;
    try {
      account = await _signInOrCreate(request, reuseSession: continuing);
      return Right(await _activateSignedIn(account.user, request, normalised, keyId, continuing: continuing));
    } on _ActivationFailure catch (e) {
      message = e.message;
    } on FirebaseAuthException catch (e) {
      message = _authMessage(e);
    } on FirebaseException catch (e) {
      message = _firestoreMessage(e);
    } on TimeoutException {
      message = AdminKeyMessages.offline;
    } catch (e) {
      message = AdminKeyMessages.generic;
    }
    if (!continuing && account != null) await _discard(account);
    return Left(message);
  }

  Future<AdminKeyActivation> _activateSignedIn(
    User user,
    AdminKeyActivationReq request,
    String normalised,
    String keyId, {
    required bool continuing,
  }) async {
    var uid = user.uid;
    var email = (user.email ?? request.email).trim();

    // The rules never let a project-pool account with a PlatformAdmins
    // record be a business admin (§0.1): say so before writing anything.
    if (!_paths.context.hasTenant && await _readOrNull(_db.doc(_paths.platformAdmin(uid))) != null) {
      throw const _ActivationFailure(AdminKeyMessages.platformAdmin);
    }

    var userRef = _db.doc(_paths.user(uid));
    var existing = await _read(userRef);
    if (existing?['role'] == 'admin') return AdminKeyActivation.alreadyAdmin;
    var status = existing?['accountStatus'] ?? 'active';
    if (status == 'disabled' || status == 'deleted') throw const _ActivationFailure(AdminKeyMessages.deactivated);
    if (status != 'active') throw const _ActivationFailure(AdminKeyMessages.notActive);

    // Public/profile mirrors the lock; the batch needs an active business.
    var publicProfile = await _readOrNull(_db.doc(_paths.publicProfile));
    if (publicProfile?['status'] == 'locked') throw const _ActivationFailure(AdminKeyMessages.storeLocked);

    var keyRef = _db.doc(_paths.adminKey(keyId));
    var key = await _read(keyRef);
    var problem = keyProblem(key, email: email, now: _now());
    if (problem != null) throw _ActivationFailure(problem);

    if (isBound(key) && !await _emailVerified(user)) {
      if (continuing) return AdminKeyActivation.stillUnverified;
      await user.sendEmailVerification().timeout(const Duration(seconds: 20));
      return AdminKeyActivation.verificationSent;
    }

    if (existing == null) await _writeSignupProfile(userRef, user, request, email);

    var batch = _db.batch();
    batch.update(keyRef, {
      'status': 'used',
      'usedBy': uid,
      'usedAt': FieldValue.serverTimestamp(),
      'proof': normalised,
    });
    batch.update(userRef, {'role': 'admin'});
    batch.set(_db.doc(_paths.admin(uid)), {
      'uid': uid,
      'email': email,
      'name': request.name.trim(),
      'keyId': keyId,
      'activatedAt': FieldValue.serverTimestamp(),
      'status': 'active',
    });
    batch.set(_db.collection(_paths.auditLog).doc(), {
      'action': 'admin.activate',
      'actorUid': uid,
      'actorRole': 'admin',
      'businessId': _paths.businessId,
      'target': {'type': 'admin', 'id': uid},
      'details': {'keyLast4': AdminKey.last4(normalised), 'email': email},
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit().timeout(const Duration(seconds: 20));
    return AdminKeyActivation.activated;
  }

  /// Why the key document [key] can't be activated by [email] at [now], or
  /// null when it can. Null [key]: no such key in this business.
  static String ? keyProblem(Map<String, dynamic> ? key, {required String email, required DateTime now}) {
    if (key == null) return AdminKeyMessages.notFound;
    switch (key['status']) {
      case 'unused':
        break;
      case 'used':
        return AdminKeyMessages.used;
      case 'revoked':
        return AdminKeyMessages.revoked;
      default:
        return AdminKeyMessages.notFound;
    }
    var expiresAt = key['expiresAt'];
    if (expiresAt is Timestamp && !now.isBefore(expiresAt.toDate())) return AdminKeyMessages.expired;
    var boundEmail = key['boundEmail'];
    if (boundEmail is String && boundEmail.trim().isNotEmpty
        && boundEmail.trim().toLowerCase() != email.trim().toLowerCase()) {
      return AdminKeyMessages.otherEmail;
    }
    return null;
  }

  /// True when the key is issued for one email address (`boundEmail`).
  static bool isBound(Map<String, dynamic> ? key) {
    var boundEmail = key?['boundEmail'];
    return boundEmail is String && boundEmail.trim().isNotEmpty;
  }

  /// True once [user]'s email is verified. Reloads the account and forces
  /// a new ID token, so the token the rules see carries `email_verified`.
  Future<bool> _emailVerified(User user) async {
    if (!user.emailVerified) {
      await user.reload().timeout(const Duration(seconds: 15));
      var fresh = _authInstance.currentUser ?? user;
      if (!fresh.emailVerified) return false;
      user = fresh;
    }
    await user.getIdToken(true).timeout(const Duration(seconds: 15));
    return true;
  }

  Future<_SignedIn> _signInOrCreate(AdminKeyActivationReq request, {required bool reuseSession}) async {
    var email = request.email.trim();
    var current = _authInstance.currentUser;
    if (reuseSession && current != null && (current.email ?? '').toLowerCase() == email.toLowerCase()) {
      return _SignedIn(current, created: false);
    }
    try {
      var created = await _authInstance.createUserWithEmailAndPassword(email: email, password: request.password);
      return _SignedIn(created.user!, created: true);
    } on FirebaseAuthException catch (e) {
      if (e.code != 'email-already-in-use') throw _ActivationFailure(_authMessage(e));
    }
    try {
      var signedIn = await _authInstance.signInWithEmailAndPassword(email: email, password: request.password);
      return _SignedIn(signedIn.user!, created: false);
    } on FirebaseAuthException catch (e) {
      throw _ActivationFailure(_authMessage(e));
    }
  }

  /// After a failed attempt: deletes an account this attempt created (it
  /// has no role and nothing else uses it), and always signs out, so the
  /// next start does not open the shop with a stray session.
  Future<void> _discard(_SignedIn account) async {
    if (account.created) {
      try {
        await account.user.delete().timeout(const Duration(seconds: 10));
      } catch (_) {
        // Signing out below is enough; the account can be reused later.
      }
    }
    await cancel();
  }

  /// The normal signup profile, for an account without one (new, made in
  /// the console, or a signup that failed half way). The rules need the
  /// profile before the role can change.
  Future<void> _writeSignupProfile(
    DocumentReference<Map<String, dynamic>> ref,
    User user,
    AdminKeyActivationReq request,
    String email,
  ) async {
    var name = request.nameParts;
    await ref.set({
      'firstName': name.firstName,
      'lastName': name.lastName,
      'email': email,
      // The key screen does not ask for these; 1 is the signup screen's
      // preselected gender and '' an unset age range.
      'gender': 1,
      'age': '',
      'image': null,
      'userId': user.uid,
    }).timeout(const Duration(seconds: 20));
  }

  Future<Map<String, dynamic> ?> _read(DocumentReference<Map<String, dynamic>> ref) async {
    var snapshot = await ref.get().timeout(const Duration(seconds: 15));
    return snapshot.data();
  }

  /// Like [_read], but a document that can't be read counts as missing (the
  /// rules decide again at commit).
  Future<Map<String, dynamic> ?> _readOrNull(DocumentReference<Map<String, dynamic>> ref) async {
    try {
      return await _read(ref);
    } catch (_) {
      return null;
    }
  }

  static String _authMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'wrong-password':
      case 'invalid-credential':
      case 'invalid-login-credentials':
        return AdminKeyMessages.wrongPassword;
      case 'weak-password':
        return AdminKeyMessages.weakPassword;
      case 'invalid-email':
        return AdminKeyMessages.invalidEmail;
      case 'user-disabled':
        return AdminKeyMessages.deactivated;
      case 'too-many-requests':
        return AdminKeyMessages.tooManyAttempts;
      case 'network-request-failed':
        return AdminKeyMessages.offline;
      default:
        return AdminKeyMessages.generic;
    }
  }

  static String _firestoreMessage(FirebaseException e) {
    switch (e.code) {
      case 'permission-denied':
        return AdminKeyMessages.refused;
      case 'unavailable':
      case 'deadline-exceeded':
        return AdminKeyMessages.offline;
      default:
        return AdminKeyMessages.generic;
    }
  }
}

class _SignedIn {
  final User user;
  final bool created;
  const _SignedIn(this.user, {required this.created});
}

class _ActivationFailure implements Exception {
  final String message;
  const _ActivationFailure(this.message);
}
