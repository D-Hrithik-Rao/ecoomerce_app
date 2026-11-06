import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/auth/usecases/is_admin.dart';
import 'package:babli_fashion/domain/auth/usecases/sign_out.dart';
import 'package:babli_fashion/presentation/session/blocked_state_view.dart';
import 'package:flutter/material.dart';

import 'admin_host.dart';

/// Shows [child] only after re-verifying the admin role
/// (`Businesses/{bid}/Users/{uid}.role == 'admin'`, business not locked)
/// with a fresh ID token. This is a UX gate: firestore.rules check the same
/// document and reject non-admin requests.
class AdminGuard extends StatefulWidget {
  final Widget child;
  const AdminGuard({required this.child, super.key});

  @override
  State<AdminGuard> createState() => _AdminGuardState();
}

class _AdminGuardState extends State<AdminGuard> {
  late Future<bool> _isAdmin;

  @override
  void initState() {
    super.initState();
    _isAdmin = sl<IsAdminUseCase>().call(params: true);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isAdmin,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            body: Center(child: CircularProgressIndicator(color: context.palette.primary)),
          );
        }
        if (snapshot.data == true) {
          return widget.child;
        }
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
