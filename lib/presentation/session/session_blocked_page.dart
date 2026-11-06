import 'package:babli_fashion/domain/auth/entity/session_role.dart';
import 'package:flutter/material.dart';

import 'blocked_state_view.dart';
import 'session_resolver.dart';

/// The store app's screen for a session that may not continue: a Super
/// Admin in the store app, an admin of a locked business, or a store that
/// is locked for everyone. Offers "Refresh access" and "Sign out".
class SessionBlockedPage extends StatelessWidget {
  final SessionRole role;
  final SessionResolver resolver;

  const SessionBlockedPage({
    required this.role,
    this.resolver = const SessionResolver(),
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var copy = _copyFor(role);
    return BlockedStateView(
      icon: copy.icon,
      title: copy.title,
      message: copy.message,
      onRefreshAccess: resolver.refreshAccess,
      onSignOut: resolver.signOut,
    );
  }

  static ({IconData icon, String title, String message}) _copyFor(SessionRole role) {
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
          title: 'Admin access is paused',
          message: "This store's admin access has been locked by the platform. "
            'Contact your platform provider, then refresh access.',
        );
      case SessionRole.storeUnavailable:
        return (
          icon: Icons.storefront_outlined,
          title: 'Store unavailable',
          message: 'This store is not available right now. Please try again later.',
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
