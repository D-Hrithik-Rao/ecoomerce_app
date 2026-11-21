import 'package:babli_fashion/presentation/category_products/pages/category_products.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:babli_fashion/presentation/home/widgets/home_tab.dart';
import 'package:babli_fashion/presentation/settings/pages/my_favorites.dart';
import 'package:babli_fashion/presentation/settings/pages/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repositories.dart';
import '../support/sample_data.dart';
import '../support/test_app.dart';

int currentTab(WidgetTester tester) => tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar)).currentIndex;

void main() {
  setUpScreenTests();

  setUp(() async {
    await setUpFakeDependencies();
  });

  testWidgets('the bottom bar switches between Home, Categories, Favorites and Account', (tester) async {
    await pumpScreen(tester, const HomePage(), mode: ThemeMode.light, name: 'customer/home_navigation');

    expect(currentTab(tester), 0);
    expect(find.byType(HomeTab), findsOneWidget);

    await tester.tap(find.text('Categories').last);
    await settle(tester);
    expect(currentTab(tester), 1);
    expect(find.text('Shop by Categories'), findsOneWidget);
    // A tab has no back button; the bar is the way around.
    expect(find.byTooltip('Back'), findsNothing);

    await tester.tap(find.text('Favorites'));
    await settle(tester);
    expect(currentTab(tester), 2);
    expect(find.byType(MyFavoritesPage), findsOneWidget);

    await tester.tap(find.text('Account'));
    await settle(tester);
    expect(currentTab(tester), 3);
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);

    await tester.tap(find.text('Home'));
    await settle(tester);
    expect(currentTab(tester), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the rounded bottom bar works the same in dark mode', (tester) async {
    await pumpScreen(tester, const HomePage(), mode: ThemeMode.dark, name: 'customer/home_navigation_dark');
    expect(find.byKey(const Key('home-bottom-bar')), findsOneWidget);

    await tester.tap(find.text('Favorites'));
    await settle(tester);
    expect(currentTab(tester), 2);
    expect(find.byType(MyFavoritesPage), findsOneWidget);
    await tester.tap(find.text('Home'));
    await settle(tester);
    expect(currentTab(tester), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('back on another tab returns to Home instead of leaving the app', (tester) async {
    await pumpScreen(tester, const HomePage(), mode: ThemeMode.light, name: 'customer/home_navigation_back');

    await tester.tap(find.text('Account'));
    await settle(tester);
    expect(currentTab(tester), 3);

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(HomePage), findsOneWidget);
    expect(currentTab(tester), 0);
  });

  testWidgets('a category opened from the Categories tab has a back button to the tab', (tester) async {
    await pumpScreen(tester, const HomePage(), mode: ThemeMode.dark, name: 'customer/home_navigation_category');

    await tester.tap(find.text('Categories').last);
    await settle(tester);
    await tester.tap(find.text(SampleData.categories.first.title).last);
    await settle(tester);
    expect(find.byType(CategoryProductsPage), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(find.byType(CategoryProductsPage), findsNothing);
    expect(currentTab(tester), 1);
  });
}
