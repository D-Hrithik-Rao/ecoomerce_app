import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:babli_fashion/domain/banner/repository/banner.dart';
import 'package:babli_fashion/presentation/all_categories/pages/all_categories.dart';
import 'package:babli_fashion/presentation/admin/banners/pages/admin_banner_editor.dart';
import 'package:babli_fashion/presentation/admin/banners/pages/admin_banners.dart';
import 'package:babli_fashion/presentation/category_products/pages/category_products.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:babli_fashion/presentation/home/widgets/promo_banners.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repositories.dart';
import '../support/sample_data.dart';
import '../support/test_app.dart';

void main() {
  setUpScreenTests();

  setUp(() async {
    await setUpFakeDependencies();
  });

  testWidgets('the home screen shows the active banners and a banner opens its category', (tester) async {
    await pumpScreen(tester, const HomePage(), mode: ThemeMode.light, name: 'customer/home_banners');

    expect(find.text('Summer Collection'), findsOneWidget);
    // The hidden sample banner is never shown.
    expect(find.text('Winter Sale'), findsNothing);

    await tester.tap(find.text('Shop Now'));
    await settle(tester);
    expect(find.byType(CategoryProductsPage), findsOneWidget);
    expect(find.text('Men'), findsWidgets);
  });

  testWidgets('no banner section when there are no active banners', (tester) async {
    (sl<BannerRepository>() as FakeBannerRepository).banners = const [];
    await pumpScreen(tester, const HomePage(), mode: ThemeMode.light, name: 'customer/home_no_banners');

    expect(find.byType(BannerCard), findsNothing);
    expect(find.text('Categories'), findsWidgets);
  });

  BannerEntity shopNow(String categoryId) => BannerEntity(
    bannerId: 'b-$categoryId',
    title: 'New Season',
    subtitle: 'Fresh styles',
    buttonText: 'Shop Now',
    image: '',
    categoryId: categoryId,
    active: true,
    order: 0,
  );

  for (var (name, categoryId) in [('no category', ''), ('a deleted category', 'gone')]) {
    testWidgets('"Shop Now" on a banner with $name opens all categories', (tester) async {
      (sl<BannerRepository>() as FakeBannerRepository).banners = [shopNow(categoryId)];
      await pumpScreen(tester, const HomePage(), mode: ThemeMode.light, name: 'customer/home_banner_all_categories');

      await tester.tap(find.text('Shop Now'));
      await settle(tester);
      expect(find.byType(AllCategoriesPage), findsOneWidget);
      expect(find.text('Shop by Categories'), findsOneWidget);
      // Opened on top of the home screen: back returns there.
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('admins see every banner and can hide one', (tester) async {
    await pumpScreen(tester, const AdminBannersPage(), mode: ThemeMode.light, name: 'admin/banners_toggle');

    expect(find.text('Summer Collection'), findsOneWidget);
    expect(find.text('Winter Sale'), findsOneWidget);
    expect(find.textContaining('2 of 3 banners are shown'), findsOneWidget);

    await tester.tap(find.byType(Switch).first);
    await settle(tester);
    expect(find.text('The banner is hidden from the store.'), findsOneWidget);
    expect(find.textContaining('1 of 3 banners are shown'), findsOneWidget);
  });

  testWidgets('the editor saves the banner with the typed text and chosen category', (tester) async {
    await pumpScreen(tester, AdminBannerEditorPage(banner: SampleData.banners.first), mode: ThemeMode.light,
      name: 'admin/banner_editor_save');

    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Festive Sale');
    await settle(tester);
    // The preview follows the form.
    expect(find.text('Festive Sale'), findsWidgets);

    await tester.tap(find.text('Save changes'));
    await settle(tester);
    var saved = (sl<AdminBannerRepository>() as FakeAdminBannerRepository).savedDrafts.single;
    expect(saved.bannerId, 'b1');
    expect(saved.title, 'Festive Sale');
    expect(saved.categoryId, 'men');
    expect(saved.image, SampleData.banners.first.image);
  });

  testWidgets('a new banner needs an image', (tester) async {
    await pumpScreen(tester, const AdminBannerEditorPage(), mode: ThemeMode.light, name: 'admin/banner_editor_needs_image');

    await tester.tap(find.text('Create banner'));
    await settle(tester);
    expect(find.text('Add a banner image.'), findsOneWidget);
    expect((sl<AdminBannerRepository>() as FakeAdminBannerRepository).savedDrafts, isEmpty);
  });
}
