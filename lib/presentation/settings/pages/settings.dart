import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/presentation/settings/widgets/about_tile.dart';
import 'package:babli_fashion/presentation/settings/widgets/admin_dashboard_tile.dart';
import 'package:babli_fashion/presentation/settings/widgets/appearance_tile.dart';
import 'package:babli_fashion/presentation/settings/widgets/my_orders_tile.dart';
import 'package:babli_fashion/presentation/settings/widgets/sign_out_tile.dart';
import 'package:flutter/material.dart';

import '../widgets/my_favorties_tile.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({this.embedded = false, super.key});

  /// True when shown as a tab of the home screen: no back button.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BasicAppbar(
        hideBack: embedded,
        title: Text(
          embedded ? 'Account' : 'Settings'
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: const [
          MyFavortiesTile(),
          SizedBox(height: 12,),
          MyOrdersTile(),
          SizedBox(height: 12,),
          AppearanceTile(),
          AdminDashboardTile(),
          SizedBox(height: 12,),
          AboutTile(),
          SizedBox(height: 24,),
          SignOutTile()
        ],
      ),
    );
  }
}
