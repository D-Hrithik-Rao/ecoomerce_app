import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/product/product_gender.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/product_filters.dart';
import 'package:babli_fashion/presentation/admin/products/pages/admin_product_editor.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_repositories.dart';
import '../../support/page_host.dart';
import '../../support/sample_data.dart';
import '../../support/test_app.dart';

/// Tall enough to build the whole form; still phone width.
const _tallPhone = Size(360, 2600);

void main() {
  setUpScreenTests();

  late FakeAdminProductRepository repository;

  setUp(() async {
    await setUpFakeDependencies(admin: true);
    repository = sl<AdminProductRepository>() as FakeAdminProductRepository;
  });

  test('product gender codes and labels (1 and 2 keep their meaning)', () {
    expect(ProductGender.values, [1, 2, 3, 4, 5, 6]);
    expect([for (var code in ProductGender.values) genderLabel(code)], ['Men', 'Women', 'Unisex', 'Boys', 'Girls', 'Kids']);
    expect(genderLabel(0), 'No gender');
    expect(ProductGender.isValid(7), isFalse);
  });

  testWidgets('the editor offers every gender and saves the chosen code', (tester) async {
    await pumpPushedPage(tester, () => AdminProductEditorPage(product: SampleData.products.first), size: _tallPhone);
    for (var label in ['Men', 'Women', 'Unisex', 'Boys', 'Girls', 'Kids']) {
      expect(find.widgetWithText(ChoiceChip, label), findsOneWidget, reason: label);
    }
    var girls = find.widgetWithText(ChoiceChip, 'Girls');
    await tester.ensureVisible(girls);
    await tester.tap(girls);
    await settle(tester);
    expect(tester.widget<ChoiceChip>(girls).selected, isTrue);

    var save = find.text('Save changes').last;
    await tester.ensureVisible(save);
    await tester.tap(save);
    await settle(tester);
    expect(repository.savedDrafts.single.gender, ProductGender.girls);
    expect(tester.takeException(), isNull);
  });
}
