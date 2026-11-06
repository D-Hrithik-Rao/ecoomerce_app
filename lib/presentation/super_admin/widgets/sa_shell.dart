import 'package:babli_fashion/common/widgets/theme/theme_mode_selector.dart';
import 'package:babli_fashion/core/configs/theme/app_theme.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../session/super_admin_session.dart';

class _Destination {
  final String path;
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  const _Destination(this.path, this.label, this.icon, this.selectedIcon);
}

const _destinations = [
  _Destination('/', 'Dashboard', Icons.space_dashboard_outlined, Icons.space_dashboard_rounded),
  _Destination('/businesses', 'Businesses', Icons.storefront_outlined, Icons.storefront_rounded),
  _Destination('/activity', 'Activity', Icons.history_rounded, Icons.history_rounded),
  _Destination('/settings', 'Settings', Icons.tune_outlined, Icons.tune_rounded),
];

int _indexFor(String location) {
  for (var i = _destinations.length - 1; i > 0; i--) {
    if (location.startsWith(_destinations[i].path)) return i;
  }
  return 0;
}

/// Navigation around every signed-in page: a rail on wide screens, a bottom
/// bar on phones, and the platform footer.
class SuperAdminShell extends StatelessWidget {
  final String location;
  final Widget child;

  const SuperAdminShell({required this.location, required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    var index = _indexFor(location);
    var wide = MediaQuery.sizeOf(context).width >= 1000;
    var palette = context.palette;
    var content = Column(
      children: [
        Expanded(child: child),
        const PlatformFooter(),
      ],
    );
    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              extended: true,
              minExtendedWidth: 200,
              backgroundColor: palette.secondBackground,
              selectedIndex: index,
              onDestinationSelected: (i) => context.go(_destinations[i].path),
              leading: const Padding(
                padding: EdgeInsets.fromLTRB(8, 12, 8, 20),
                child: _RailTitle(),
              ),
              destinations: [
                for (var d in _destinations)
                  NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: Text(d.label)),
              ],
            ),
            VerticalDivider(width: 1, color: palette.divider),
            Expanded(child: content),
          ],
        ),
      );
    }
    return Scaffold(
      body: content,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => context.go(_destinations[i].path),
        destinations: [
          for (var d in _destinations)
            NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: d.label),
        ],
      ),
    );
  }
}

class _RailTitle extends StatelessWidget {
  const _RailTitle();

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.admin_panel_settings_rounded, color: palette.textEmphasis),
        const SizedBox(width: 10),
        Text('Super Admin', style: TextStyle(color: palette.textEmphasis, fontWeight: FontWeight.w700, fontSize: 18)),
      ],
    );
  }
}

/// "© {copyrightText} · Powered by {platformName}" from
/// `PlatformSettings/branding`.
class PlatformFooter extends StatefulWidget {
  const PlatformFooter({super.key});

  @override
  State<PlatformFooter> createState() => _PlatformFooterState();
}

class _PlatformFooterState extends State<PlatformFooter> {
  late final Stream<PlatformBranding> _branding = sl<SuperAdminRepository>().watchBranding();

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return StreamBuilder<PlatformBranding>(
      stream: _branding,
      builder: (context, snapshot) {
        var branding = snapshot.data ?? const PlatformBranding();
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: palette.divider))),
          child: Text(
            branding.footer,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: palette.textMuted, fontSize: 12),
          ),
        );
      },
    );
  }
}

/// Page scaffold with the title bar, theme toggle and account menu.
class SaPage extends StatelessWidget {
  final String title;
  final Widget body;
  final List<Widget> actions;
  final PreferredSizeWidget ? bottom;
  final Widget ? floatingActionButton;

  const SaPage({
    required this.title,
    required this.body,
    this.actions = const [],
    this.bottom,
    this.floatingActionButton,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: palette.background,
        foregroundColor: palette.textEmphasis,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        systemOverlayStyle: context.isDarkMode ? AppTheme.darkStatusBar : AppTheme.lightStatusBar,
        title: Text(title, style: TextStyle(color: palette.textEmphasis, fontSize: 20, fontWeight: FontWeight.w700)),
        actions: [
          ...actions,
          const ThemeToggleButton(),
          const SaAccountMenu(),
          const SizedBox(width: 4),
        ],
        bottom: bottom,
      ),
      body: body,
      floatingActionButton: floatingActionButton,
    );
  }
}

enum _AccountAction { appearance, signOut }

class SaAccountMenu extends StatelessWidget {
  const SaAccountMenu({super.key});

  @override
  Widget build(BuildContext context) {
    var session = sl<SuperAdminSession>();
    return PopupMenuButton<_AccountAction>(
      tooltip: 'Account',
      icon: const Icon(Icons.account_circle_outlined),
      onSelected: (action) => _onSelected(context, action),
      itemBuilder: (context) => [
        PopupMenuItem(
          enabled: false,
          child: Text(session.email.isEmpty ? 'Super Admin' : session.email),
        ),
        const PopupMenuItem(
          value: _AccountAction.appearance,
          child: ListTile(leading: Icon(Icons.palette_outlined), title: Text('Appearance'), contentPadding: EdgeInsets.zero),
        ),
        const PopupMenuItem(
          value: _AccountAction.signOut,
          child: ListTile(leading: Icon(Icons.logout_rounded), title: Text('Sign out'), contentPadding: EdgeInsets.zero),
        ),
      ],
    );
  }

  Future<void> _onSelected(BuildContext context, _AccountAction action) async {
    switch (action) {
      case _AccountAction.appearance:
        await showModalBottomSheet(
          context: context,
          showDragHandle: true,
          builder: (context) => const SafeArea(
            child: Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 24), child: ThemeModeSelector()),
          ),
        );
        break;
      case _AccountAction.signOut:
        var confirmed = await showConfirmDialog(
          context,
          title: 'Sign out?',
          message: 'You will need to sign in again to manage businesses.',
          confirmLabel: 'Sign out',
        );
        if (confirmed) await sl<SuperAdminSession>().signOut();
        break;
    }
  }
}
