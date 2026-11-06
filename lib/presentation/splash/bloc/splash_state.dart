import 'package:babli_fashion/domain/auth/entity/session_role.dart';
import 'package:babli_fashion/presentation/session/session_resolver.dart';

abstract class SplashState {}

class DisplaySplash extends SplashState {}

/// The session is known; SplashPage hands [resolution] to SessionResolver,
/// which decides the screen.
abstract class SplashResolved extends SplashState {
  SessionRole get role;

  /// False only when nobody was signed in ([UnAuthenticated]).
  bool get hadSession => true;

  SessionResolution get resolution => SessionResolution(role, hadSession: hadSession);

  /// The state for [resolution].
  static SplashResolved of(SessionResolution resolution) {
    switch (resolution.role) {
      case SessionRole.customer:
        return Authenticated();
      case SessionRole.admin:
        return AdminAuthenticated();
      case SessionRole.disabled:
        return AccountDisabled();
      case SessionRole.signedOut:
        return resolution.hadSession ? SessionExpired() : UnAuthenticated();
      case SessionRole.superAdminInStoreApp:
        return SuperAdminInStoreApp();
      case SessionRole.adminLocked:
        return AdminLocked();
      case SessionRole.storeUnavailable:
        return StoreUnavailable(hadSession: resolution.hadSession);
    }
  }
}

class Authenticated extends SplashResolved {
  @override
  SessionRole get role => SessionRole.customer;
}

/// Signed in as a verified admin of this business (Users role).
class AdminAuthenticated extends SplashResolved {
  @override
  SessionRole get role => SessionRole.admin;
}

/// Nobody is signed in.
class UnAuthenticated extends SplashResolved {
  @override
  SessionRole get role => SessionRole.signedOut;

  @override
  bool get hadSession => false;
}

/// The stored session belonged to a deactivated account; it was signed out.
class AccountDisabled extends UnAuthenticated {
  @override
  SessionRole get role => SessionRole.disabled;

  @override
  bool get hadSession => true;
}

/// The stored session is no longer valid (account deleted or sessions
/// revoked); it was signed out.
class SessionExpired extends UnAuthenticated {
  @override
  bool get hadSession => true;
}

/// A platform Super Admin opened the store app.
class SuperAdminInStoreApp extends SplashResolved {
  @override
  SessionRole get role => SessionRole.superAdminInStoreApp;
}

/// An admin of a locked business.
class AdminLocked extends SplashResolved {
  @override
  SessionRole get role => SessionRole.adminLocked;
}

/// The store is locked for everyone.
class StoreUnavailable extends SplashResolved {
  /// False for a visitor who is not signed in (checked before sign-in).
  @override
  final bool hadSession;

  StoreUnavailable({this.hadSession = true});

  @override
  SessionRole get role => SessionRole.storeUnavailable;
}
