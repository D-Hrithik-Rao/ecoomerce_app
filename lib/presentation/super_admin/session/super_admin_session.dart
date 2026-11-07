import 'dart:async';

import 'package:babli_fashion/data/super_admin/super_admin_auth_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// [checkFailed]: signed in, but the Super Admin record could not be read
/// (offline, server error). Nothing is shown; the login page offers Retry
/// and Sign out.
enum SuperAdminStatus { initializing, signedOut, checking, checkFailed, superAdmin }

/// Who is signed in to the Super Admin app. The router listens to it and
/// guards every route except the login page.
///
/// A signed-in account that is not an active Super Admin (no
/// `PlatformAdmins/{uid}` with `active: true`, a business-tenant account, or
/// a permission-denied read) is signed out again and [message] says "Not a
/// Super Admin". Any other error while reading the record (e.g. offline)
/// keeps the account signed in with [SuperAdminStatus.checkFailed].
class SuperAdminSession extends ChangeNotifier {
  static const notSuperAdminMessage =
    'Not a Super Admin. This account has no active Super Admin access, so it was signed out.';
  static const checkFailedMessage =
    'Your Super Admin access could not be checked. Check the connection and retry.';

  /// Error codes that are a definite "no" from the server.
  static const _refusalCodes = {'permission-denied', 'unauthenticated'};

  final SuperAdminAuthService _auth;
  StreamSubscription<User?> ? _subscription;

  SuperAdminStatus _status = SuperAdminStatus.initializing;
  String ? _message;
  String _email = '';
  String _uid = '';
  int _generation = 0;

  SuperAdminSession(this._auth);

  SuperAdminStatus get status => _status;
  bool get isSuperAdmin => _status == SuperAdminStatus.superAdmin;
  bool get isResolving => _status == SuperAdminStatus.initializing || _status == SuperAdminStatus.checking;

  /// Why the last account was refused (shown on the login page), or null.
  String ? get message => _message;
  String get email => _email;
  String get uid => _uid;

  void start() {
    _subscription ??= _auth.authStateChanges().listen(_onUser, onError: (Object error) {
      _set(SuperAdminStatus.signedOut, message: 'Sign-in failed: $error');
    });
  }

  Future<void> _onUser(User ? user) async {
    var generation = ++_generation;
    if (user == null) {
      _uid = '';
      _email = '';
      _set(SuperAdminStatus.signedOut, message: _message);
      return;
    }
    if (_status == SuperAdminStatus.superAdmin && user.uid == _uid) return;
    _set(SuperAdminStatus.checking, message: null);
    bool allowed;
    String ? refusal = notSuperAdminMessage;
    try {
      allowed = await _auth.isActiveSuperAdmin(user);
    } on FirebaseException catch (error) {
      if (!_refusalCodes.contains(error.code)) {
        _checkFailed(generation, user, error);
        return;
      }
      allowed = false;
      refusal = '$notSuperAdminMessage ($error)';
    } catch (error) {
      _checkFailed(generation, user, error);
      return;
    }
    if (generation != _generation) return;
    if (allowed) {
      _uid = user.uid;
      _email = user.email ?? '';
      _set(SuperAdminStatus.superAdmin, message: null);
      return;
    }
    _message = refusal;
    await _auth.signOut();
    // The sign-out event moves the status to signedOut and keeps [message].
    if (generation == _generation && _status == SuperAdminStatus.checking) {
      _set(SuperAdminStatus.signedOut, message: refusal);
    }
  }

  /// A transient failure: no access is granted, but the account stays signed
  /// in (a persisted session must not end because the device is offline).
  void _checkFailed(int generation, User user, Object error) {
    if (generation != _generation) return;
    _uid = '';
    _email = user.email ?? '';
    _set(SuperAdminStatus.checkFailed, message: '$checkFailedMessage ($error)');
  }

  /// Checks the signed-in account again after [SuperAdminStatus.checkFailed].
  Future<void> retry() async {
    var user = _auth.currentUser;
    if (user == null) {
      _set(SuperAdminStatus.signedOut, message: null);
      return;
    }
    await _onUser(user);
  }

  /// Signs in with email and password; the auth listener then checks the
  /// Super Admin record. Throws [FirebaseAuthException] on bad credentials.
  Future<void> signIn(String email, String password) async {
    _message = null;
    notifyListeners();
    await _auth.signIn(email, password);
  }

  Future<void> signOut() async {
    _message = null;
    await _auth.signOut();
  }

  void _set(SuperAdminStatus status, {required String ? message}) {
    _status = status;
    _message = message;
    notifyListeners();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
