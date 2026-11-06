import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/all_categories/pages/all_categories.dart';
import 'package:babli_fashion/presentation/settings/pages/my_favorites.dart';
import 'package:babli_fashion/presentation/settings/pages/settings.dart';
import 'package:flutter/material.dart';

import '../widgets/home_tab.dart';

/// The customer app's main screen: Home, Categories, Favorites and Account
/// tabs with a bottom navigation bar. Every route that opens the store
/// (splash, sign-in, sign-up, order placed, "View store") lands here on the
/// Home tab.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _home = 0;
  static const _favorites = 2;

  int _index = _home;

  /// Tabs are built the first time they are opened and then kept.
  final Set<int> _opened = {_home};

  /// Favorites reloads every time its tab is opened, so a product saved on
  /// a product page shows up straight away.
  int _favoritesVisit = 0;

  void _select(int index) {
    setState(() {
      if (index == _favorites && index != _index) _favoritesVisit++;
      _index = index;
      _opened.add(index);
    });
  }

  Widget _tab(int index) {
    if (!_opened.contains(index)) return const SizedBox.shrink();
    return switch (index) {
      0 => const HomeTab(),
      1 => const AllCategoriesPage(embedded: true),
      2 => MyFavoritesPage(key: ValueKey('favorites-$_favoritesVisit'), embedded: true),
      _ => const SettingsPage(embedded: true),
    };
  }

  @override
  Widget build(BuildContext context) {
    // Back on another tab returns to Home first.
    return PopScope(
      canPop: _index == _home,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _select(_home);
      },
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: [for (var i = 0; i < 4; i++) _tab(i)],
        ),
        bottomNavigationBar: _bottomBar(context),
      ),
    );
  }

  Widget _bottomBar(BuildContext context) {
    var palette = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.card,
        border: Border(top: BorderSide(color: context.isDarkMode ? palette.border : palette.divider)),
      ),
      child: BottomNavigationBar(
        currentIndex: _index,
        onTap: _select,
        type: BottomNavigationBarType.fixed,
        backgroundColor: palette.card,
        elevation: 0,
        selectedItemColor: context.isDarkMode ? palette.textEmphasis : palette.primary,
        unselectedItemColor: palette.textMuted,
        selectedLabelStyle: const TextStyle(fontFamily: 'CircularStd', fontSize: 12, fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontFamily: 'CircularStd', fontSize: 12, fontWeight: FontWeight.w400),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.grid_view_outlined),
            activeIcon: Icon(Icons.grid_view_rounded),
            label: 'Categories',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.favorite_outline_rounded),
            activeIcon: Icon(Icons.favorite_rounded),
            label: 'Favorites',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline_rounded),
            activeIcon: Icon(Icons.person_rounded),
            label: 'Account',
          ),
        ],
      ),
    );
  }
}
