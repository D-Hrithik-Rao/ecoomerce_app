import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:flutter/material.dart';

import '../pages/my_favorites.dart';
import 'settings_tile.dart';

class MyFavortiesTile extends StatelessWidget {
  const MyFavortiesTile({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      icon: Icons.favorite_outline_rounded,
      title: 'My Favorites',
      subtitle: 'Products you saved',
      onTap: (){
        AppNavigator.push(context, const MyFavoritesPage());
      },
    );
  }
}
