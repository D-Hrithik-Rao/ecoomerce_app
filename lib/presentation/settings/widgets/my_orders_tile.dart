import 'package:babli_fashion/presentation/settings/pages/my_orders.dart';
import 'package:flutter/material.dart';

import '../../../common/helper/navigator/app_navigator.dart';
import 'settings_tile.dart';

class MyOrdersTile extends StatelessWidget {
  const MyOrdersTile({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      icon: Icons.receipt_long_outlined,
      title: 'My Orders',
      subtitle: 'Track and review your orders',
      onTap: (){
        AppNavigator.push(context, const MyOrdersPage());
      },
    );
  }
}
