import 'package:babli_fashion/common/bloc/branding/branding_cubit.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/auth/entity/session_role.dart';
import 'package:babli_fashion/domain/business/entities/branding.dart';
import 'package:babli_fashion/domain/business/repository/business_repositories.dart';
import 'package:flutter/material.dart';

import 'blocked_state_view.dart';
import 'session_resolver.dart';

/// The store app's screen for a session that may not continue: a Super
/// Admin in the store app, an admin of a locked business, or a store that
/// is locked for everyone (also shown to visitors who are not signed in,
/// [signedIn] false, who get "Sign in" instead of "Sign out"). Offers
/// "Refresh access" and "Sign out".
class SessionBlockedPage extends StatefulWidget {
  static const adminLockedTitle = 'Admin account locked';
  static const storeUnavailableTitle = 'Store temporarily unavailable';

  final SessionRole role;
  final SessionResolver resolver;
  final bool signedIn;

  const SessionBlockedPage({
    required this.role,
    this.resolver = const SessionResolver(),
    this.signedIn = true,
    super.key
  });

  @override
  State<SessionBlockedPage> createState() => _SessionBlockedPageState();
}

class _SessionBlockedPageState extends State<SessionBlockedPage> {
  /// `Businesses/{bid}.lockReason` when the admin may read it.
  String ? _lockReason;

  @override
  void initState() {
    super.initState();
    if (widget.role == SessionRole.adminLocked) _loadLockReason();
  }

  Future<void> _loadLockReason() async {
    if (!sl.isRegistered<BrandingRepository>()) return;
    try {
      var reason = await sl<BrandingRepository>().getLockReason();
      if (mounted && reason != null) setState(() => _lockReason = reason);
    } catch (_) {
      // The reason is optional.
    }
  }

  Future<void> _openSignIn(BuildContext context) async => widget.resolver.afterSignOut(context);

  @override
  Widget build(BuildContext context) {
    return BrandingBuilder(
      builder: (context, branding) {
        var copy = _copyFor(widget.role, branding, _lockReason);
        return BlockedStateView(
          icon: copy.icon,
          title: copy.title,
          message: copy.message,
          onRefreshAccess: widget.resolver.refreshAccess,
          // Signed-out visitors may still sign in: an admin then learns why
          // their access is locked, a shopper sees this page again.
          onSignOut: widget.signedIn ? widget.resolver.signOut : _openSignIn,
          signOutLabel: widget.signedIn ? 'Sign out' : 'Sign in',
        );
      },
    );
  }

  static ({IconData icon, String title, String message}) _copyFor(
    SessionRole role,
    BrandingEntity branding,
    String ? lockReason,
  ) {
    switch (role) {
      case SessionRole.superAdminInStoreApp:
        return (
          icon: Icons.admin_panel_settings_outlined,
          title: 'Use the Super Admin app',
          message: 'This is a platform administrator account. Manage businesses in the Super Admin app, '
            'or sign out and sign in with a store account.',
        );
      case SessionRole.adminLocked:
        return (
          icon: Icons.lock_clock_outlined,
          title: SessionBlockedPage.adminLockedTitle,
          message: 'Your admin account is locked. Contact ${branding.platformSupport}.'
            '${lockReason == null ? '' : '\n\nReason: $lockReason'}',
        );
      case SessionRole.storeUnavailable:
        var contact = branding.storeContact;
        return (
          icon: Icons.storefront_outlined,
          title: SessionBlockedPage.storeUnavailableTitle,
          message: '${branding.businessName} is not taking orders right now. Please try again later.'
            '${contact.isEmpty ? '' : '\n\nContact: $contact'}',
        );
      default:
        return (
          icon: Icons.lock_outline_rounded,
          title: 'Access not available',
          message: 'This account cannot continue right now. Refresh access or sign out.',
        );
    }
  }
}
