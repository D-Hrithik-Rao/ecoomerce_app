import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/widgets/theme/theme_mode_selector.dart';
import 'package:babli_fashion/core/configs/theme/app_theme.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/auth/usecases/sign_out.dart';
import 'package:babli_fashion/presentation/auth/pages/siginin.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';

import 'admin_feedback.dart';

/// App bar for admin screens: page [actions], then the theme toggle and (on
/// top-level sections) the account menu with "View store" and "Sign out".
class AdminAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final List<Widget> actions;
  final PreferredSizeWidget ? bottom;
  final bool showAccountMenu;

  const AdminAppBar({
    required this.title,
    this.actions = const [],
    this.bottom,
    this.showAccountMenu = true,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return AppBar(
      backgroundColor: palette.background,
      foregroundColor: palette.textEmphasis,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      systemOverlayStyle: context.isDarkMode ? AppTheme.darkStatusBar : AppTheme.lightStatusBar,
      title: Text(
        title,
        style: TextStyle(
          color: palette.textEmphasis,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      actions: [
        ...actions,
        const ThemeToggleButton(),
        if (showAccountMenu) const AdminAccountMenu(),
        const SizedBox(width: 4),
      ],
      bottom: bottom,
    );
  }

  @override
  Size get preferredSize => Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));
}

enum _AccountAction { viewStore, appearance, signOut }

class AdminAccountMenu extends StatelessWidget {
  const AdminAccountMenu({super.key});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_AccountAction>(
      tooltip: 'Account',
      icon: const Icon(Icons.account_circle_outlined),
      onSelected: (action) => _onSelected(context, action),
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: _AccountAction.viewStore,
          child: ListTile(
            leading: Icon(Icons.storefront_outlined),
            title: Text('View store'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: _AccountAction.appearance,
          child: ListTile(
            leading: Icon(Icons.palette_outlined),
            title: Text('Appearance'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: _AccountAction.signOut,
          child: ListTile(
            leading: Icon(Icons.logout_rounded),
            title: Text('Sign out'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }

  Future<void> _onSelected(BuildContext context, _AccountAction action) async {
    switch (action) {
      case _AccountAction.viewStore:
        AppNavigator.push(context, const HomePage());
        break;
      case _AccountAction.appearance:
        await showModalBottomSheet(
          context: context,
          showDragHandle: true,
          builder: (context) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Appearance',
                    style: TextStyle(
                      color: context.palette.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const ThemeModeSelector(),
                ],
              ),
            ),
          ),
        );
        break;
      case _AccountAction.signOut:
        var confirmed = await showConfirmDialog(
          context,
          title: 'Sign out?',
          message: 'You will need to sign in again to manage the store.',
          confirmLabel: 'Sign out',
        );
        if (!confirmed || !context.mounted) return;
        var result = await sl<SignOutUseCase>().call();
        if (!context.mounted) return;
        result.fold(
          (error) => showAdminMessage(context, error.toString(), isError: true),
          (_) => AppNavigator.pushAndRemove(context, SigninPage()),
        );
        break;
    }
  }
}
