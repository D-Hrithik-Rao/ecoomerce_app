import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/category/entity/featured_categories.dart';
import 'package:babli_fashion/domain/category/repository/category.dart';
import 'package:babli_fashion/presentation/category_products/pages/category_products.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repositories.dart';
import '../support/sample_data.dart';
import '../support/test_app.dart';

// The home's featured categories section ("Shop by School").

final _polo = CategoryEntity(categoryId: 'polo', title: 'Polo', image: '', parentId: 'men');

class _Categories extends FakeCategoryRepository {
  String ? settingsError;

  @override
  Future<Either> getCategories() async => Right([...SampleData.categories, _polo]);

  @override
  Future<Either> getFeaturedCategories() async => settingsError != null ? Left(settingsError) : Right(featured);
}

void main() {
  setUpScreenTests();

  late _Categories categories;

  setUp(() async {
    await setUpFakeDependencies();
    categories = _Categories();
    sl.registerSingleton<CategoryRepository>(categories);
  });

  Future<void> pumpHome(WidgetTester tester) =>
    pumpScreen(tester, const HomePage(), mode: ThemeMode.light, name: 'customer/home_featured', size: const Size(390, 2400));

  Finder card(String id) => find.byKey(ValueKey('featured-category-$id'));

  CategoryEntity openedCategory(WidgetTester tester) =>
    tester.widget<CategoryProductsPage>(find.byType(CategoryProductsPage)).categoryEntity;

  testWidgets('by default it lists the top-level categories under "Shop by Category"; a tap opens one',
      (tester) async {
    await pumpHome(tester);

    expect(find.byKey(const Key('featured-categories')), findsOneWidget);
    expect(find.text(FeaturedCategoriesEntity.defaultTitle), findsOneWidget);
    // A horizontal list: the first cards are built, the rest on scrolling.
    for (var id in ['men', 'women', 'shoes']) {
      expect(card(id), findsOneWidget);
    }
    await tester.dragUntilVisible(card('bags'), card('shoes'), const Offset(-200, 0));
    expect(card('bags'), findsOneWidget);
    expect(card('polo'), findsNothing);
    await tester.dragUntilVisible(card('women'), card('bags'), const Offset(200, 0));

    await tester.tap(card('women'));
    await settle(tester);
    expect(openedCategory(tester).categoryId, 'women');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the admin\'s title and categories, in order; a subcategory opens with its chip chosen',
      (tester) async {
    categories.featured = const FeaturedCategoriesEntity(title: 'Shop by School', categoryIds: ['polo', 'gone', 'shoes']);
    await pumpHome(tester);

    expect(find.text('Shop by School'), findsOneWidget);
    expect(card('polo'), findsOneWidget);
    expect(card('shoes'), findsOneWidget);
    expect(card('men'), findsNothing);
    expect(tester.getTopLeft(card('polo')).dx, lessThan(tester.getTopLeft(card('shoes')).dx));

    await tester.tap(card('polo'));
    await settle(tester);
    expect(openedCategory(tester).categoryId, 'polo');
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Polo')).selected, isTrue);
  });

  testWidgets('a hidden section shows nothing', (tester) async {
    categories.featured = const FeaturedCategoriesEntity(title: 'Shop by School', visible: false);
    await pumpHome(tester);
    expect(find.byKey(const Key('featured-categories')), findsNothing);
    expect(find.text('Shop by School'), findsNothing);
    expect(find.text('Top Selling'), findsOneWidget);
  });

  testWidgets('when the settings can\'t be read, the default section shows', (tester) async {
    categories.settingsError = 'Please try again';
    await pumpHome(tester);
    expect(find.text(FeaturedCategoriesEntity.defaultTitle), findsOneWidget);
    expect(card('men'), findsOneWidget);
  });

  testWidgets('a category in the home\'s category row opens that category', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('home-category-shoes')));
    await settle(tester);
    expect(openedCategory(tester).categoryId, 'shoes');
  });

  test('settings are read tolerantly', () {
    var settings = FeaturedCategoriesEntity.fromMap({
      'featuredTitle': '  Shop by School ',
      'featuredVisible': 'yes',
      'featuredCategoryIds': ['a', 7, '', 'a', ' b '],
    });
    expect(settings.displayTitle, 'Shop by School');
    expect(settings.visible, isTrue);
    expect(settings.categoryIds, ['a', 'b']);
    expect(FeaturedCategoriesEntity.fromMap(null).displayTitle, 'Shop by Category');
    expect(const FeaturedCategoriesEntity(categoryIds: ['a', 'a']).problem, isNotNull);
    expect(FeaturedCategoriesEntity(title: 'x' * 61).problem, isNotNull);
  });
}
