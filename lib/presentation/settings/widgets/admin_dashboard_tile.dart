import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/domain/auth/usecases/is_admin.dart';
import 'package:babli_fashion/presentation/admin/pages/admin_shell.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';

import 'settings_tile.dart';

/// Shortcut back to the dashboard for admins browsing the store. Hidden for
/// customers; the dashboard itself re-verifies the admin claim.
class AdminDashboardTile extends StatefulWidget {
  const AdminDashboardTile({super.key});

  @override
  State<AdminDashboardTile> createState() => _AdminDashboardTileState();
}

class _AdminDashboardTileState extends State<AdminDashboardTile> {
  late final Future<bool> _isAdmin = sl<IsAdminUseCase>().call();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isAdmin,
      builder: (context, snapshot) {
        if (snapshot.data != true) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SettingsTile(
            icon: Icons.admin_panel_settings_outlined,
            title: 'Admin dashboard',
            subtitle: 'Manage products, orders and users',
            onTap: (){
              AppNavigator.pushAndRemove(context, const AdminShell());
            },
          ),
        );
      },
    );
  }
}
