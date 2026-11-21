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

  /// A rounded bar floating above the bottom edge; the selected tab sits in
  /// a pill (lavender in light mode, a glowing primary pill in dark mode).
  /// Only the look: the same BottomNavigationBar, tabs and taps as before.
  Widget _bottomBar(BuildContext context) {
    var palette = context.palette;
    var dark = context.isDarkMode;
    var radius = BorderRadius.circular(28);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        child: DecoratedBox(
          key: const Key('home-bottom-bar'),
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: radius,
            border: Border.all(color: dark ? palette.border.withValues(alpha: 0.7) : palette.divider),
            boxShadow: [
              BoxShadow(
                color: dark ? Colors.black.withValues(alpha: 0.45) : const Color(0x1F2A1650),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            // The SafeArea above keeps the bar clear of the system bar, so
            // the bar itself adds no bottom inset inside the pill.
            child: MediaQuery.removePadding(
              context: context,
              removeBottom: true,
              child: BottomNavigationBar(
                currentIndex: _index,
                onTap: _select,
                type: BottomNavigationBarType.fixed,
                backgroundColor: Colors.transparent,
                elevation: 0,
                selectedFontSize: 12,
                unselectedFontSize: 12,
                selectedItemColor: dark ? palette.textEmphasis : palette.primary,
                unselectedItemColor: palette.textMuted,
                selectedLabelStyle: const TextStyle(fontFamily: 'CircularStd', fontSize: 12, fontWeight: FontWeight.w700),
                unselectedLabelStyle: const TextStyle(fontFamily: 'CircularStd', fontSize: 12, fontWeight: FontWeight.w400),
                items: const [
                  BottomNavigationBarItem(
                    icon: _NavIcon(Icons.home_outlined),
                    activeIcon: _NavIcon(Icons.home_rounded, selected: true),
                    label: 'Home',
                  ),
                  BottomNavigationBarItem(
                    icon: _NavIcon(Icons.grid_view_outlined),
                    activeIcon: _NavIcon(Icons.grid_view_rounded, selected: true),
                    label: 'Categories',
                  ),
                  BottomNavigationBarItem(
                    icon: _NavIcon(Icons.favorite_outline_rounded),
                    activeIcon: _NavIcon(Icons.favorite_rounded, selected: true),
                    label: 'Favorites',
                  ),
                  BottomNavigationBarItem(
                    icon: _NavIcon(Icons.person_outline_rounded),
                    activeIcon: _NavIcon(Icons.person_rounded, selected: true),
                    label: 'Account',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A bottom bar icon. Every icon has the same size, so the tabs stay level;
/// the selected one gets the pill.
class _NavIcon extends StatelessWidget {
  final IconData icon;
  final bool selected;

  const _NavIcon(this.icon, {this.selected = false});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var dark = context.isDarkMode;
    BoxDecoration ? pill;
    if (selected) {
      pill = dark
        ? BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              colors: [palette.primary, Color.lerp(palette.primary, Colors.black, 0.25)!],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [BoxShadow(color: palette.primary.withValues(alpha: 0.45), blurRadius: 12)],
          )
        : BoxDecoration(color: palette.primarySoft, borderRadius: BorderRadius.circular(16));
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      decoration: pill,
      child: Icon(
        icon,
        size: 24,
        color: selected ? (dark ? palette.onPrimary : palette.primary) : null,
      ),
    );
  }
}
