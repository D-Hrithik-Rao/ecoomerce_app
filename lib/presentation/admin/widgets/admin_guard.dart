import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/auth/entity/session_role.dart';
import 'package:babli_fashion/domain/auth/usecases/is_admin.dart';
import 'package:babli_fashion/domain/auth/usecases/resolve_session_role.dart';
import 'package:babli_fashion/domain/auth/usecases/sign_out.dart';
import 'package:babli_fashion/presentation/session/blocked_state_view.dart';
import 'package:flutter/material.dart';

import 'admin_host.dart';

/// Shows [child] only after re-verifying the admin role
/// (`Businesses/{bid}/Users/{uid}.role == 'admin'`, business not locked)
/// with a fresh ID token. This is a UX gate: firestore.rules check the same
/// document and reject non-admin requests.
///
/// A refused session shows the host's screen for its role
/// ([AdminHost.refusedView], e.g. "Admin account locked" with the reason),
/// otherwise a generic "Admin access required" with "Refresh access".
class AdminGuard extends StatefulWidget {
  final Widget child;
  const AdminGuard({required this.child, super.key});

  @override
  State<AdminGuard> createState() => _AdminGuardState();
}

class _AdminGuardState extends State<AdminGuard> {
  late Future<SessionRole> _role;

  @override
  void initState() {
    super.initState();
    _role = _check();
  }

  static Future<SessionRole> _check() async {
    if (sl.isRegistered<ResolveSessionRoleUseCase>()) return sl<ResolveSessionRoleUseCase>().call();
    return await sl<IsAdminUseCase>().call(params: true) ? SessionRole.admin : SessionRole.customer;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<SessionRole>(
      future: _role,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            body: Center(child: CircularProgressIndicator(color: context.palette.primary)),
          );
        }
        var role = snapshot.data ?? SessionRole.customer;
        if (role == SessionRole.admin) {
          return widget.child;
        }
        var hosted = AdminHost.current.refusedView?.call(context, role);
        if (hosted != null) return hosted;
        return BlockedStateView(
          icon: Icons.lock_outline_rounded,
          title: 'Admin access required',
          message: 'This account is not an administrator of this store, or the store is locked.',
          actions: [
            BlockedStateAction(
              label: 'Go to the store',
              onPressed: (context) async => AdminHost.current.leaveAdmin(context),
            ),
          ],
          onRefreshAccess: (context) async {
            var next = _check();
            setState(() => _role = next);
            await next;
          },
          signOutLabel: 'Sign in with another account',
          onSignOut: (context) async {
            await sl<SignOutUseCase>().call();
            if (context.mounted) AdminHost.current.signedOut(context);
          },
        );
      },
    );
  }
}
