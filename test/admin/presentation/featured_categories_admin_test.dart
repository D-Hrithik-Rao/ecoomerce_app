import 'package:babli_fashion/domain/business/repository/business_repositories.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/category/entity/featured_categories.dart';
import 'package:babli_fashion/presentation/admin/categories/pages/admin_featured_categories.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_repositories.dart';
import '../../support/page_host.dart';
import '../../support/sample_data.dart';
import '../../support/test_app.dart';

const _tallPhone = Size(360, 2000);

final _polo = CategoryEntity(categoryId: 'polo', title: 'Polo', image: '', parentId: 'men');

void main() {
  setUpScreenTests();

  late FakeAdminSettingsRepository repository;

  setUp(() async {
    await setUpFakeDependencies(admin: true);
    repository = sl<AdminSettingsRepository>() as FakeAdminSettingsRepository;
  });

  Future<void> pumpEditor(WidgetTester tester) async {
    await pumpPushedPage(
      tester,
      () => AdminFeaturedCategoriesPage(categories: [...SampleData.categories, _polo]),
      size: _tallPhone,
    );
    await settle(tester);
  }

  testWidgets('the admin titles the section, adds a subcategory and a category, orders them and saves',
      (tester) async {
    await pumpEditor(tester);
    expect(find.textContaining('None chosen: the section shows all 4 main categories'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('featured-title')), 'Shop by School');
    await tester.tap(find.byKey(const Key('featured-add')));
    await settle(tester);
    // Subcategories are offered as "Parent › Sub".
    await tester.tap(find.text('Men › Polo'));
    await tester.tap(find.text('Shoes'));
    await settle(tester);
    await tester.tap(find.text('Add 2'));
    await settle(tester);

    expect(find.byKey(const ValueKey('featured-row-polo')), findsOneWidget);
    expect(find.byKey(const ValueKey('featured-row-shoes')), findsOneWidget);
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('featured-row-shoes')),
      matching: find.byTooltip('Move up'),
    ));
    await settle(tester);

    await tester.tap(find.text('Save'));
    await settle(tester);
    var saved = repository.savedFeatured.single;
    expect(saved.title, 'Shop by School');
    expect(saved.visible, isTrue);
    expect(saved.categoryIds, ['shoes', 'polo']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the section can be hidden, and a category removed', (tester) async {
    repository.featured = const FeaturedCategoriesEntity(title: 'Shop by School', categoryIds: ['polo', 'deleted']);
    await pumpEditor(tester);
    expect(find.text('Men › Polo'), findsOneWidget);
    expect(find.text('deleted (deleted)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('featured-visible')));
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('featured-row-deleted')),
      matching: find.byTooltip('Remove'),
    ));
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);
    var saved = repository.savedFeatured.single;
    expect(saved.visible, isFalse);
    expect(saved.categoryIds, ['polo']);
  });

  testWidgets('a save error is shown and nothing is lost', (tester) async {
    repository.saveError = 'Network problem';
    await pumpEditor(tester);
    await tester.enterText(find.byKey(const Key('featured-title')), 'Shop by School');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text('Network problem'), findsOneWidget);
    expect(find.byType(AdminFeaturedCategoriesPage), findsOneWidget);
  });
}
