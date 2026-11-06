import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/auth/usecases/sign_out.dart';
import 'package:babli_fashion/presentation/auth/pages/siginin.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';

import 'settings_tile.dart';

class SignOutTile extends StatelessWidget {
  const SignOutTile({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      icon: Icons.logout_rounded,
      title: 'Sign out',
      color: context.palette.danger,
      trailing: const SizedBox.shrink(),
      onTap: () => _signOut(context),
    );
  }

  Future<void> _signOut(BuildContext context) async {
    var confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('You can sign back in at any time.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    var result = await sl<SignOutUseCase>().call();
    if (!context.mounted) return;
    result.fold(
      (error) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString()), behavior: SnackBarBehavior.floating)
        );
      },
      (_) => AppNavigator.pushAndRemove(context, SigninPage()),
    );
  }
}
