import 'dart:async';

import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/presentation/admin/banners/pages/admin_banner_editor.dart';
import 'package:babli_fashion/presentation/admin/banners/pages/admin_banners.dart';
import 'package:babli_fashion/presentation/admin/categories/pages/admin_categories.dart';
import 'package:babli_fashion/presentation/admin/orders/pages/admin_order_detail.dart';
import 'package:babli_fashion/presentation/admin/orders/pages/admin_orders.dart';
import 'package:babli_fashion/presentation/admin/pages/admin_shell.dart';
import 'package:babli_fashion/presentation/admin/products/pages/admin_product_editor.dart';
import 'package:babli_fashion/presentation/admin/products/pages/admin_product_import.dart';
import 'package:babli_fashion/presentation/admin/products/pages/admin_products.dart';
import 'package:babli_fashion/presentation/admin/users/pages/admin_user_detail.dart';
import 'package:babli_fashion/presentation/admin/users/pages/admin_users.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:dartz/dartz.dart' show Right;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/erp_samples.dart';
import '../support/fake_import.dart';
import '../support/fake_repositories.dart';
import '../support/sample_data.dart';
import '../support/test_app.dart';

class _Screen {
  final String name;
  final Widget Function() build;
  final Size size;

  /// Extra fakes registered before the screen is pumped.
  final void Function() ? prepare;
  final Future<void> Function(WidgetTester tester) ? interact;
  const _Screen(this.name, this.build, {this.size = const Size(390, 844), this.prepare, this.interact});
}

const _phone360 = Size(360, 780);
const _tablet = Size(1280, 800);

Widget _importPage() => const AdminProductImportPage();

final _screens = [
  _Screen('shell_overview', () => const AdminShell()),
  _Screen('shell_overview_tablet', () => const AdminShell(), size: _tablet),
  _Screen('orders', () => const AdminOrdersPage()),
  _Screen('order_detail_shipped', () => AdminOrderDetailPage(order: SampleData.adminOrders[2])),
  _Screen('order_detail_placed', () => AdminOrderDetailPage(order: SampleData.adminOrders[0])),
  _Screen('order_detail_cancel_dialog', () => AdminOrderDetailPage(order: SampleData.adminOrders[0]),
    interact: (tester) => _tapText(tester, 'Cancel order')),
  _Screen('order_detail_cancelled', () => AdminOrderDetailPage(order: SampleData.adminOrders[4])),
  _Screen('products', () => const AdminProductsPage()),
  _Screen('products_360', () => const AdminProductsPage(), size: _phone360),
  _Screen('products_320', () => const AdminProductsPage(), size: const Size(320, 640)),
  _Screen('products_inventory', () => const AdminProductsPage(),
    interact: (tester) => _tapText(tester, 'Inventory')),
  _Screen('product_editor_edit', () => AdminProductEditorPage(product: SampleData.products.first)),
  _Screen('product_editor_new', () => const AdminProductEditorPage()),
  _Screen('product_editor_new_sku_error', () => const AdminProductEditorPage(),
    interact: (tester) => _tapText(tester, 'Create product')),
  _Screen('product_editor_legacy_no_sku', () => AdminProductEditorPage(product: SampleData.legacyProduct),
    size: _phone360),
  _Screen('product_editor_sku_in_use', () => AdminProductEditorPage(product: SampleData.products.first),
    size: _phone360,
    prepare: () => (sl<AdminProductRepository>() as FakeAdminProductRepository).saveError =
      ProductDraftValidator.skuInUse('BF-TSHIRT-001', '"Linen Shirt"'),
    interact: (tester) => _tapText(tester, 'Save changes')),
  const _Screen('product_import_start', _importPage),
  _Screen('product_import_start_columns', _importPage, size: _phone360,
    interact: (tester) => _tapText(tester, 'Columns')),
  const _Screen('product_import_start_tablet', _importPage, size: _tablet),
  _Screen('product_import_preview', _importPage, prepare: setUpFakeImport,
    interact: (tester) => _tapText(tester, 'Choose file')),
  _Screen('product_import_preview_360', _importPage, size: _phone360, prepare: setUpFakeImport,
    interact: (tester) => _tapText(tester, 'Choose file')),
  _Screen('product_import_preview_errors', _importPage, prepare: setUpFakeImport,
    interact: (tester) => _tapAll(tester, ['Choose file', 'Errors (2)'])),
  _Screen('product_import_preview_warnings', _importPage, size: _phone360, prepare: setUpFakeImport,
    interact: (tester) => _tapAll(tester, ['Choose file', 'New (3)'])),
  _Screen('product_import_preview_tablet', _importPage, size: _tablet, prepare: setUpFakeImport,
    interact: (tester) => _tapText(tester, 'Choose file')),
  _Screen('product_import_row_details', _importPage, prepare: setUpFakeImport,
    interact: (tester) => _tapAll(tester, ['Choose file', 'Row 2 · BF-POLO-010 · Pique Polo Shirt'])),
  _Screen('product_import_row_details_update', _importPage, size: _phone360, prepare: setUpFakeImport,
    interact: (tester) => _tapAll(tester, ['Choose file', 'Updates (1)', 'Row 3 · BF-TSHIRT-001 · Classic T-Shirt'])),
  _Screen('product_import_row_details_error', _importPage, prepare: setUpFakeImport,
    interact: (tester) => _tapAll(tester, ['Choose file', 'Errors (2)', 'Row 5 · BF-SCARF-011 · Silk Scarf'])),
  _Screen('product_import_file_errors', _importPage,
    prepare: () => setUpFakeImport(read: const Right(ImportSamples.fileErrorTable)),
    interact: (tester) => _tapText(tester, 'Choose file')),
  _Screen('product_import_mapping', _importPage,
    prepare: () => setUpFakeImport(read: Right(ErpSamples.table)),
    interact: (tester) => _tapText(tester, 'Choose file')),
  _Screen('product_import_mapping_360', _importPage, size: _phone360,
    prepare: () => setUpFakeImport(read: Right(ErpSamples.table)),
    interact: (tester) => _tapText(tester, 'Choose file')),
  _Screen('product_import_mapping_tablet', _importPage, size: _tablet,
    prepare: () => setUpFakeImport(read: Right(ErpSamples.table)),
    interact: (tester) => _tapText(tester, 'Choose file')),
  _Screen('product_import_mapped_preview', _importPage, size: _phone360,
    prepare: () => setUpFakeImport(read: Right(ErpSamples.table)).mappings.saved = ErpSamples.mapping,
    interact: (tester) => _tapText(tester, 'Choose file')),
  _Screen('product_import_opening', _importPage, size: _phone360,
    prepare: () => setUpFakeImport().files.opening = Completer<void>(),
    interact: (tester) => _tapText(tester, 'Choose file')),
  _Screen('product_import_saving', _importPage, size: _phone360,
    prepare: () => setUpFakeImport().repository.holdBeforeProgress = Completer<void>(),
    interact: (tester) => _tapAll(tester, ['Choose file', 'Import 4 products', 'Import'])),
  _Screen('product_import_importing', _importPage,
    prepare: () => setUpFakeImport().repository.hold = Completer<void>(),
    interact: (tester) => _tapAll(tester, ['Choose file', 'Import 4 products', 'Import'])),
  _Screen('product_import_result', _importPage,
    prepare: () => setUpFakeImport().repository.failures = {
      8: 'BF-DRESS-013 was added by someone else while you were importing. Check the file again.',
    },
    interact: (tester) => _tapAll(tester, ['Choose file', 'Import 4 products', 'Import'])),
  _Screen('product_import_result_360', _importPage, size: _phone360, prepare: setUpFakeImport,
    interact: (tester) => _tapAll(tester, ['Choose file', 'Import 4 products', 'Import'])),
  // The connection was lost while saving: rows 7 and 8 share one entry. Tall
  // enough to show every entry.
  _Screen('product_import_result_stopped', _importPage, size: const Size(360, 1200),
    prepare: () => setUpFakeImport().repository.failures = {
      3: "Firebase didn't respond in time. If you're offline, a change you made is kept on this device and "
        'sent when you\'re back online. Refresh to check.',
      for (var row in [7, 8]) row: 'Not imported: Firebase stopped responding. Check your connection and upload '
        'the file again. Products already saved are matched by their SKU, so nothing is created twice.',
    },
    interact: (tester) => _tapAll(tester, ['Choose file', 'Import 4 products', 'Import'])),
  _Screen('product_import_error', _importPage,
    prepare: () => setUpFakeImport().repository.productsError =
      'Could not load products. Check your internet connection and try again.',
    interact: (tester) => _tapText(tester, 'Choose file')),
  _Screen('categories', () => const AdminCategoriesPage()),
  _Screen('banners', () => const AdminBannersPage()),
  _Screen('banner_editor_edit', () => AdminBannerEditorPage(banner: SampleData.banners.first)),
  _Screen('banner_editor_image_only', () => AdminBannerEditorPage(banner: SampleData.banners[1])),
  _Screen('banner_editor_new_errors', () => const AdminBannerEditorPage(),
    interact: (tester) async => tester.tap(find.text('Create banner'))),
  _Screen('users', () => const AdminUsersPage()),
  _Screen('user_detail', () => AdminUserDetailPage(user: SampleData.adminUsers[1])),
  _Screen('user_detail_edit_dialog', () => AdminUserDetailPage(user: SampleData.adminUsers[1]),
    interact: (tester) => _tapText(tester, 'Edit profile')),
  _Screen('user_detail_restricted', () => AdminUserDetailPage(user: SampleData.adminUsers[2])),
];

Future<void> _tapText(WidgetTester tester, String text) async {
  var target = find.text(text).first;
  await tester.ensureVisible(target);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(target);
}

/// Taps each text in turn, letting the screen settle in between.
Future<void> _tapAll(WidgetTester tester, List<String> texts) async {
  for (var text in texts) {
    await _tapText(tester, text);
    await settle(tester);
  }
}

void main() {
  setUpScreenTests();

  setUp(() async {
    await setUpFakeDependencies(admin: true);
  });

  for (var screen in _screens) {
    for (var mode in bothThemes) {
      testWidgets('admin ${screen.name} renders in the ${mode.name} theme', (tester) async {
        screen.prepare?.call();
        await pumpScreen(tester, screen.build(),
          mode: mode, name: 'admin/${screen.name}', size: screen.size, interact: screen.interact);
        expect(tester.takeException(), isNull);
        var context = tester.element(find.byType(Scaffold).first);
        expect(Theme.of(context).brightness, mode == ThemeMode.dark ? Brightness.dark : Brightness.light);
      });
    }
  }
}
