import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/data/super_admin/firestore_super_admin_repository.dart';
import 'package:babli_fashion/data/super_admin/super_admin_auth_service.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/super_admin/session/super_admin_session.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Registrations for the Super Admin app (lib/main_super_admin.dart). It
/// does not register the store app's data sources or pages. Tests pass
/// fakes for [firestore] and [auth] (and may pass an [authService]).
Future<void> initializeSuperAdminDependencies({
  FirebaseFirestore ? firestore,
  FirebaseAuth ? auth,
  SuperAdminAuthService ? authService,
}) async {
  var db = firestore ?? FirebaseFirestore.instance;
  // Project-level sign-in: the Super Admin app never sets a tenant.
  var firebaseAuth = auth ?? FirebaseAuth.instance;

  sl.registerSingleton<SuperAdminAuthService>(authService ?? SuperAdminAuthService(auth: firebaseAuth, firestore: db));
  sl.registerSingleton<SuperAdminRepository>(FirestoreSuperAdminRepository(firestore: db, auth: firebaseAuth));
  sl.registerSingleton<SuperAdminSession>(SuperAdminSession(sl<SuperAdminAuthService>()));
}
