import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/auth/usecases/is_admin.dart';
import 'package:babli_fashion/domain/auth/usecases/is_logged_in.dart';
import 'package:babli_fashion/domain/auth/usecases/sign_out.dart';
import 'package:babli_fashion/presentation/auth/pages/siginin.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';

/// Shows [child] only after re-verifying the `admin` custom claim with a fresh
/// ID token. This is a UX gate: Firestore/Storage rules and the Cloud
/// Functions independently reject non-admin requests.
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
        return const _AccessDenied();
      },
    );
  }
}

class _AccessDenied extends StatelessWidget {
  const _AccessDenied();

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline_rounded, size: 56, color: palette.textMuted),
                const SizedBox(height: 16),
                Text(
                  'Admin access required',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'This account is not an administrator. If admin access was granted recently, sign out and sign in again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.textMuted),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () async {
                    if (await sl<IsLoggedInUseCase>().call()) {
                      if (context.mounted) AppNavigator.pushAndRemove(context, const HomePage());
                    } else {
                      if (context.mounted) AppNavigator.pushAndRemove(context, SigninPage());
                    }
                  },
                  child: const Text('Go to the store'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () async {
                    await sl<SignOutUseCase>().call();
                    if (context.mounted) AppNavigator.pushAndRemove(context, SigninPage());
                  },
                  child: const Text('Sign in with another account'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
