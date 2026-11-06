import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'super_admin_paths.dart';

/// Project-level sign-in for the Super Admin app. It never sets
/// `FirebaseAuth.tenantId` (MULTI_BUSINESS_SPEC.md §2).
class SuperAdminAuthService {
  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  SuperAdminAuthService({required FirebaseAuth auth, required FirebaseFirestore firestore})
    : _auth = auth,
      _db = firestore;

  Stream<User?> authStateChanges() => _auth.authStateChanges();

  User ? get currentUser => _auth.currentUser;

  Future<void> signIn(String email, String password) async {
    await _auth.signInWithEmailAndPassword(email: email.trim(), password: password);
  }

  Future<void> signOut() => _auth.signOut();

  /// The account's tenant, or '' for project-level users. (Some test fakes
  /// do not implement `tenantId`; they count as project-level.)
  static String tenantOf(User user) {
    try {
      return user.tenantId ?? '';
    } catch (_) {
      return '';
    }
  }

  /// True when `PlatformAdmins/{uid}.active == true` (each user may read
  /// their own record) and the account is not inside a business tenant.
  Future<bool> isActiveSuperAdmin(User user) async {
    if (tenantOf(user).isNotEmpty) return false;
    var snap = await _db.doc(SuperAdminPaths.platformAdmin(user.uid)).get();
    return snap.exists && snap.data()?['active'] == true;
  }
}
