import 'package:babli_fashion/data/auth/models/user_creation_req.dart';
import 'package:babli_fashion/data/auth/models/user_signin_req.dart';
import 'package:babli_fashion/presentation/all_categories/pages/all_categories.dart';
import 'package:babli_fashion/presentation/auth/pages/enter_password.dart';
import 'package:babli_fashion/presentation/auth/pages/forgot_password.dart';
import 'package:babli_fashion/presentation/auth/pages/gender_and_age_selection.dart';
import 'package:babli_fashion/presentation/auth/pages/password_reset_email.dart';
import 'package:babli_fashion/presentation/auth/pages/siginin.dart';
import 'package:babli_fashion/presentation/auth/pages/signup.dart';
import 'package:babli_fashion/presentation/cart/pages/cart.dart';
import 'package:babli_fashion/presentation/cart/pages/checkout.dart';
import 'package:babli_fashion/presentation/cart/pages/order_placed.dart';
import 'package:babli_fashion/presentation/category_products/pages/category_products.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:babli_fashion/presentation/product_detail/pages/product_detail.dart';
import 'package:babli_fashion/presentation/product_detail/widgets/selected_size.dart';
import 'package:babli_fashion/presentation/search/pages/search.dart';
import 'package:babli_fashion/presentation/settings/pages/my_favorites.dart';
import 'package:babli_fashion/presentation/settings/pages/my_orders.dart';
import 'package:babli_fashion/presentation/settings/pages/order_detail.dart';
import 'package:babli_fashion/presentation/settings/pages/order_items.dart';
import 'package:babli_fashion/presentation/settings/pages/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_repositories.dart';
import '../support/sample_data.dart';
import '../support/test_app.dart';

class _Screen {
  final String name;
  final Widget Function() build;
  final Future<void> Function(WidgetTester tester) ? interact;
  const _Screen(this.name, this.build, {this.interact});
}

final _screens = [
  _Screen('signin', () => SigninPage()),
  _Screen('enter_password', () => EnterPasswordPage(signinReq: UserSigninReq(email: 'asha@example.com'))),
  _Screen('signup', () => SignupPage()),
  _Screen('gender_age', () => GenderAndAgeSelectionPage(
    userCreationReq: UserCreationReq(firstName: 'Asha', email: 'asha@example.com', lastName: 'Verma', password: 'secret123'),
  )),
  _Screen('forgot_password', () => ForgotPasswordPage()),
  _Screen('password_reset_email', () => const PasswordResetEmailPage()),
  _Screen('home', () => const HomePage()),
  _Screen('home_tab_categories', () => const HomePage(),
    interact: (tester) async => tester.tap(find.text('Categories').last)),
  _Screen('home_tab_favorites', () => const HomePage(),
    interact: (tester) async => tester.tap(find.text('Favorites'))),
  _Screen('home_tab_account', () => const HomePage(),
    interact: (tester) async => tester.tap(find.text('Account'))),
  _Screen('search', () => const SearchPage()),
  _Screen('all_categories', () => const AllCategoriesPage()),
  _Screen('category_products', () => CategoryProductsPage(categoryEntity: SampleData.categories.first)),
  _Screen('product_detail', () => ProductDetailPage(productEntity: SampleData.products.first)),
  // Sizes and colors are chosen inline: pick size L and the second color.
  _Screen('product_detail_size_selected', () => ProductDetailPage(productEntity: SampleData.products.first),
    interact: (tester) async {
      await tester.tap(find.descendant(of: find.byType(SelectedSize), matching: find.text('L')));
      await tester.pump();
      await tester.tap(find.byTooltip(SampleData.products.first.colors[1].title));
    }),
  _Screen('cart', () => const CartPage()),
  _Screen('checkout', () => CheckOutPage(products: SampleData.cart)),
  _Screen('order_placed', () => const OrderPlacedPage()),
  _Screen('settings', () => const SettingsPage()),
  _Screen('settings_sign_out_dialog', () => const SettingsPage(),
    interact: (tester) async {
      await tester.tap(find.text('Sign out'));
    }),
  _Screen('my_orders', () => const MyOrdersPage()),
  _Screen('order_detail', () => OrderDetailPage(orderEntity: SampleData.customerOrders.first)),
  _Screen('order_items', () => OrderItemsPage(products: SampleData.customerOrders.first.products)),
  _Screen('my_favorites', () => const MyFavoritesPage()),
];

void main() {
  setUpScreenTests();

  setUp(() async {
    await setUpFakeDependencies();
  });

  for (var screen in _screens) {
    for (var mode in bothThemes) {
      testWidgets('${screen.name} renders in the ${mode.name} theme', (tester) async {
        await pumpScreen(tester, screen.build(), mode: mode, name: 'customer/${screen.name}', interact: screen.interact);
        expect(tester.takeException(), isNull);
        var context = tester.element(find.byType(Scaffold).first);
        expect(Theme.of(context).brightness, mode == ThemeMode.dark ? Brightness.dark : Brightness.light);
      });
    }
  }
}
