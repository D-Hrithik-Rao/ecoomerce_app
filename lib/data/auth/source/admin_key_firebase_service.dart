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
  Future<Either<String, String>> activate(AdminKeyActivationReq request);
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
  static const tooManyAttempts = 'Too many attempts. Please wait a moment and try again.';
  static const offline = 'No internet connection. Please try again.';
  static const refused = "The key couldn't be activated. The store may be locked, or the key was used meanwhile. "
    'Contact your platform provider.';
  static const generic = 'Activation failed. Please try again.';
  static const activated = 'Admin access activated.';
  static const alreadyAdmin = 'This account is already an admin of this store.';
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

  /// 1. Creates the account in this business (the app is already pointed at
  ///    its tenant) with the normal signup profile, or signs in when the
  ///    email already has an account here.
  /// 2. Reads `AdminKeys/{sha256}` to explain a key that is missing, used,
  ///    revoked, expired or bound to another email.
  /// 3. Commits the ONE batch the rules accept: the key marked used (with
  ///    the normalised key as `proof`), `Users/{uid}.role = 'admin'`,
  ///    `Admins/{uid}` and an `AuditLog` entry.
  @override
  Future<Either<String, String>> activate(AdminKeyActivationReq request) async {
    var keyError = AdminKey.formatError(request.key);
    if (keyError != null) return Left(keyError);
    var formError = request.validationError();
    if (formError != null) return Left(formError);

    var normalised = AdminKey.normalise(request.key);
    var keyId = AdminKey.hashOf(normalised);
    try {
      var user = await _signInOrCreate(request);
      var uid = user.uid;
      var email = (user.email ?? request.email).trim();
      var profile = await _ensureProfile(user, request, email);
      if (profile['role'] == 'admin') return const Right(AdminKeyMessages.alreadyAdmin);
      var status = profile['accountStatus'] ?? 'active';
      if (status == 'disabled' || status == 'deleted') return const Left(AdminKeyMessages.deactivated);
      if (status != 'active') return const Left(AdminKeyMessages.notActive);

      var keyRef = _db.doc(_paths.adminKey(keyId));
      var key = await _read(keyRef);
      var problem = keyProblem(key, email: email, now: _now());
      if (problem != null) return Left(problem);

      var batch = _db.batch();
      batch.update(keyRef, {
        'status': 'used',
        'usedBy': uid,
        'usedAt': FieldValue.serverTimestamp(),
        'proof': normalised,
      });
      batch.update(_db.doc(_paths.user(uid)), {'role': 'admin'});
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
      return const Right(AdminKeyMessages.activated);
    } on _ActivationFailure catch (e) {
      return Left(e.message);
    } on FirebaseException catch (e) {
      return Left(_firestoreMessage(e));
    } on TimeoutException {
      return const Left(AdminKeyMessages.offline);
    } catch (e) {
      return const Left(AdminKeyMessages.generic);
    }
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

  Future<User> _signInOrCreate(AdminKeyActivationReq request) async {
    var email = request.email.trim();
    try {
      var created = await _authInstance.createUserWithEmailAndPassword(email: email, password: request.password);
      return created.user!;
    } on FirebaseAuthException catch (e) {
      if (e.code != 'email-already-in-use') throw _ActivationFailure(_authMessage(e));
    }
    try {
      var signedIn = await _authInstance.signInWithEmailAndPassword(email: email, password: request.password);
      return signedIn.user!;
    } on FirebaseAuthException catch (e) {
      throw _ActivationFailure(_authMessage(e));
    }
  }

  /// The account's `Users` profile, written like the normal signup when it
  /// is missing (accounts made in the console, or a signup that failed half
  /// way). The rules need the profile before the role can change.
  Future<Map<String, dynamic>> _ensureProfile(User user, AdminKeyActivationReq request, String email) async {
    var ref = _db.doc(_paths.user(user.uid));
    var existing = await _read(ref);
    if (existing != null) return existing;
    var name = request.nameParts;
    var profile = <String, dynamic>{
      'firstName': name.firstName,
      'lastName': name.lastName,
      'email': email,
      // The key screen does not ask for these; 1 is the signup screen's
      // preselected gender and '' an unset age range.
      'gender': 1,
      'age': '',
      'image': null,
      'userId': user.uid,
    };
    await ref.set(profile).timeout(const Duration(seconds: 20));
    return profile;
  }

  Future<Map<String, dynamic> ?> _read(DocumentReference<Map<String, dynamic>> ref) async {
    var snapshot = await ref.get().timeout(const Duration(seconds: 15));
    return snapshot.data();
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

class _ActivationFailure implements Exception {
  final String message;
  const _ActivationFailure(this.message);
}
