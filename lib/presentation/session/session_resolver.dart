import 'package:babli_fashion/common/bloc/branding/branding_cubit.dart';
import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/domain/auth/entity/session_role.dart';
import 'package:babli_fashion/domain/auth/usecases/is_logged_in.dart';
import 'package:babli_fashion/domain/auth/usecases/resolve_session_role.dart';
import 'package:babli_fashion/domain/auth/usecases/sign_out.dart';
import 'package:babli_fashion/domain/business/repository/business_repositories.dart';
import 'package:babli_fashion/presentation/admin/pages/admin_shell.dart';
import 'package:babli_fashion/presentation/auth/pages/siginin.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';

import 'session_blocked_page.dart';

/// The outcome of resolving the session.
class SessionResolution {
  final SessionRole role;

  /// False when nobody was signed in. True when a stored session was found,
  /// even if it was then ended ([SessionRole.disabled] or
  /// [SessionRole.signedOut]), so the user is told why.
  final bool hadSession;

  const SessionResolution(this.role, {this.hadSession = true});

  @override
  bool operator ==(Object other) =>
    other is SessionResolution && other.role == role && other.hadSession == hadSession;

  @override
  int get hashCode => Object.hash(role, hadSession);

  @override
  String toString() => 'SessionResolution($role, hadSession: $hadSession)';
}

/// The one place that decides where the store app goes once the session is
/// known: after the splash, after sign-in, after sign-up, and when a signed-in
/// user moves between the store and the admin dashboard.
///
/// Resolving uses [IsLoggedInUseCase] and [ResolveSessionRoleUseCase]; both
/// can be replaced through the constructor. Later stages plug the
/// document-based role checks of the Spark mode (Users role, PlatformAdmins,
/// business lock) into [ResolveSessionRoleUseCase]; this class only maps
/// the resulting [SessionRole] to a screen.
class SessionResolver {
  static const deactivatedNotice = 'This account has been deactivated. Please contact support.';
  static const sessionEndedNotice = 'Your session has ended. Please sign in again.';

  final Future<bool> Function() ? _isLoggedIn;
  final Future<SessionRole> Function() ? _resolveRole;
  final Future<bool> Function() ? _isStoreClosed;

  const SessionResolver({
    Future<bool> Function() ? isLoggedIn,
    Future<SessionRole> Function() ? resolveRole,
    Future<bool> Function() ? isStoreClosed,
  }) : _isLoggedIn = isLoggedIn,
       _resolveRole = resolveRole,
       _isStoreClosed = isStoreClosed;

  // ------------------------------------------------------------- Resolving

  /// Resolves the stored session (at startup and for "Refresh access").
  /// Nobody signed in: [SessionRole.storeUnavailable] while the store is
  /// locked for everyone (`Public/profile`, readable before sign-in),
  /// otherwise [SessionRole.signedOut]; both without a session. Signed in:
  /// the verified role; the role check forces an ID token refresh and signs
  /// out deactivated and expired sessions.
  Future<SessionResolution> resolve() async {
    var loggedIn = await (_isLoggedIn ?? sl<IsLoggedInUseCase>().call)();
    if (!loggedIn) {
      if (await _storeClosed()) return const SessionResolution(SessionRole.storeUnavailable, hadSession: false);
      return const SessionResolution(SessionRole.signedOut, hadSession: false);
    }
    var role = await (_resolveRole ?? () => sl<ResolveSessionRoleUseCase>().call())();
    return SessionResolution(role);
  }

  Future<bool> _storeClosed() async {
    try {
      if (_isStoreClosed != null) return await _isStoreClosed();
      if (!sl.isRegistered<BrandingRepository>()) return false;
      return await sl<BrandingRepository>().isStoreClosedForEveryone();
    } catch (_) {
      // Unknown: let the visitor sign in; the rules still refuse orders.
      return false;
    }
  }

  /// The screen for [resolution]: like [destinationFor], and a signed-out
  /// visitor of a closed store gets the unavailable page without "Sign out".
  Widget destinationForResolution(SessionResolution resolution) {
    if (resolution.role == SessionRole.storeUnavailable && !resolution.hadSession) {
      return const SessionBlockedPage(role: SessionRole.storeUnavailable, signedIn: false);
    }
    return destinationFor(resolution.role);
  }

  /// The screen for [role].
  Widget destinationFor(SessionRole role) {
    switch (role) {
      case SessionRole.customer:
        return const HomePage();
      case SessionRole.admin:
        return const AdminShell();
      case SessionRole.disabled:
      case SessionRole.signedOut:
        return SigninPage();
      case SessionRole.superAdminInStoreApp:
      case SessionRole.adminLocked:
      case SessionRole.storeUnavailable:
        return SessionBlockedPage(role: role);
    }
  }

  /// What to tell the user about a stored session that was ended, or null.
  String ? noticeFor(SessionResolution resolution) {
    if (!resolution.hadSession) return null;
    switch (resolution.role) {
      case SessionRole.disabled:
        return deactivatedNotice;
      case SessionRole.signedOut:
        return sessionEndedNotice;
      default:
        return null;
    }
  }

  // ------------------------------------------------------------ Navigating

  /// After the splash: replaces the splash screen.
  void afterSplash(BuildContext context, SessionResolution resolution) {
    _showNotice(context, resolution);
    AppNavigator.pushReplacement(context, destinationForResolution(resolution));
  }

  /// After a successful sign-in with the verified [role].
  void afterSignIn(BuildContext context, SessionRole role) {
    AppNavigator.pushAndRemove(context, destinationFor(role));
  }

  /// After sign-up (the new account is signed in): resolves the session like
  /// the splash does, so a store locked for everyone shows its page instead
  /// of the shop.
  Future<void> afterSignUp(BuildContext context) async {
    var resolution = await resolve();
    if (!context.mounted) return;
    _showNotice(context, resolution);
    AppNavigator.pushAndRemove(context, destinationForResolution(resolution));
  }

  /// After signing out (or to sign in with another account): sign in, or
  /// the unavailable page while the store is locked for everyone (like the
  /// splash).
  Future<void> afterSignOut(BuildContext context) async {
    var closed = await _storeClosed();
    if (!context.mounted) return;
    AppNavigator.pushAndRemove(context, destinationForResolution(
      SessionResolution(closed ? SessionRole.storeUnavailable : SessionRole.signedOut, hadSession: false),
    ));
  }

  /// The sign-in screen itself ("Sign in" on the unavailable page: an admin
  /// then learns why their access is locked).
  void openSignIn(BuildContext context) {
    AppNavigator.pushAndRemove(context, destinationFor(SessionRole.signedOut));
  }

  /// From the store's Settings into the admin dashboard (which re-verifies
  /// the admin role itself).
  void openAdminDashboard(BuildContext context) {
    AppNavigator.pushAndRemove(context, destinationFor(SessionRole.admin));
  }

  /// Leaves a screen the user may not use (the admin area) into the store.
  /// Resolves the session like the splash: an admin, locked or not, gets the
  /// shop, or the unavailable page while the store is locked for everyone;
  /// anyone else goes wherever the session leads.
  Future<void> openStoreFront(BuildContext context) async {
    var resolution = await resolve();
    var role = resolution.role;
    if (role == SessionRole.admin || role == SessionRole.adminLocked) {
      role = await _storeClosed() ? SessionRole.storeUnavailable : SessionRole.customer;
      resolution = SessionResolution(role);
    }
    if (!context.mounted) return;
    _showNotice(context, resolution);
    AppNavigator.pushAndRemove(context, destinationForResolution(resolution));
  }

  /// "Refresh access": checks the session again with a fresh ID token and
  /// goes wherever it now leads.
  Future<void> refreshAccess(BuildContext context) async {
    // A lock or rename by the Super Admin also changes the branding.
    BrandingCubit.maybeOf(context)?.load();
    var resolution = await resolve();
    if (!context.mounted) return;
    _showNotice(context, resolution);
    AppNavigator.pushAndRemove(context, destinationForResolution(resolution));
  }

  /// Signs out, then goes to sign in.
  Future<void> signOut(BuildContext context) async {
    await sl<SignOutUseCase>().call();
    if (context.mounted) await afterSignOut(context);
  }

  void _showNotice(BuildContext context, SessionResolution resolution) {
    var notice = noticeFor(resolution);
    if (notice == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(notice), behavior: SnackBarBehavior.floating),
    );
  }
}
