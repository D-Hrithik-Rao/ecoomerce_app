import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/presentation/admin/products/bloc/product_editor_cubit.dart';
import 'package:babli_fashion/presentation/admin/products/bloc/product_editor_state.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/sku_input_formatter.dart';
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

const _skuRequired = 'Enter an SKU code, e.g. BF-TSHIRT-001.';
const _skuHelper = 'Unique product code, e.g. BF-TSHIRT-001';
const _legacyNote = 'This product has no SKU yet. Add one to save your changes.';

void main() {
  setUpScreenTests();

  late FakeAdminProductRepository repository;

  setUp(() async {
    await setUpFakeDependencies(admin: true);
    repository = sl<AdminProductRepository>() as FakeAdminProductRepository;
  });

  Finder skuField() => find.widgetWithText(TextField, 'SKU');

  String skuText(WidgetTester tester) => tester.widget<TextField>(skuField()).controller!.text;

  String ? skuError(WidgetTester tester) => tester.widget<TextField>(skuField()).decoration!.errorText;

  Future<void> tapText(WidgetTester tester, String text) async {
    var target = find.text(text).last;
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(target);
    await settle(tester);
  }

  testWidgets('a new product needs an SKU before it can be created', (tester) async {
    await pumpPushedPage(tester, () => const AdminProductEditorPage(), size: _tallPhone);

    expect(skuField(), findsOneWidget);
    expect(find.text(_skuHelper), findsOneWidget);
    expect(find.text(_skuRequired), findsNothing);
    expect(find.text(_legacyNote), findsNothing);

    await tapText(tester, 'Create product');
    expect(find.text(_skuRequired), findsOneWidget);
    expect(repository.savedDrafts, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the SKU helper fits on one line at 360 dp, so the example SKU is not split', (tester) async {
    await pumpPushedPage(tester, () => AdminProductEditorPage(product: SampleData.legacyProduct), size: _tallPhone);

    var helper = find.text(_skuHelper);
    var text = tester.widget<Text>(helper);
    var oneLine = TextPainter(
      text: TextSpan(text: text.data, style: DefaultTextStyle.of(tester.element(helper)).style.merge(text.style)),
      textDirection: TextDirection.ltr,
    )..layout();
    expect(tester.getSize(helper).height, lessThan(oneLine.height * 1.5));
    oneLine.dispose();
  });

  testWidgets('the SKU field upper-cases and keeps only SKU characters', (tester) async {
    await pumpPushedPage(tester, () => const AdminProductEditorPage(), size: _tallPhone);

    await tester.enterText(skuField(), 'bf tshirt#01/a.b_c');
    await tester.pump();
    expect(skuText(tester), 'BFTSHIRT01/A.B_C');

    await tester.enterText(skuField(), 'x' * 80);
    await tester.pump();
    expect(skuText(tester), 'X' * 64);
  });

  testWidgets('an existing SKU is shown and saving keeps it normalised', (tester) async {
    var host = await pumpPushedPage(
      tester,
      () => AdminProductEditorPage(product: SampleData.products.first),
      size: _tallPhone,
    );
    expect(skuText(tester), 'BF-TSHIRT-001');
    expect(find.text(_legacyNote), findsNothing);

    await tester.enterText(skuField(), 'bf-polo-007');
    await tester.pump();
    await tapText(tester, 'Save changes');

    expect(repository.savedDrafts.single.sku, 'BF-POLO-007');
    expect(host.result, isTrue);
  });

  testWidgets('save normalises the SKU in the saved draft', (tester) async {
    var cubit = ProductEditorCubit(product: SampleData.products.first);
    await cubit.init();
    cubit.setSku(' bf polo 7 ');
    var result = await cubit.save();

    expect(result?.isRight(), isTrue);
    expect(repository.savedDrafts.single.sku, 'BFPOLO7');
    await cubit.close();
  });

  testWidgets('an empty SKU blocks saving in the cubit too', (tester) async {
    var cubit = ProductEditorCubit(product: SampleData.legacyProduct);
    await cubit.init();
    expect(cubit.needsSku, isTrue);

    var result = await cubit.save();
    expect(result, isNull);
    var state = cubit.state as ProductEditorReady;
    expect(state.errorFor('sku'), _skuRequired);
    expect(repository.savedDrafts, isEmpty);
    await cubit.close();
  });

  testWidgets('a product without an SKU explains that it needs one to save', (tester) async {
    var host = await pumpPushedPage(
      tester,
      () => AdminProductEditorPage(product: SampleData.legacyProduct),
      size: _tallPhone,
    );
    expect(find.text(_legacyNote), findsOneWidget);
    expect(skuText(tester), isEmpty);

    await tapText(tester, 'Save changes');
    expect(find.text(_skuRequired), findsOneWidget);
    expect(repository.savedDrafts, isEmpty);
    expect(host.popped, isFalse);

    await tester.enterText(skuField(), 'bf-knit-004');
    await tester.pump();
    await tapText(tester, 'Save changes');
    expect(repository.savedDrafts.single.sku, 'BF-KNIT-004');
    expect(repository.savedDrafts.single.title, 'Knit Sweater');
    expect(host.result, isTrue);
  });

  testWidgets('an SKU that is already used is shown at the SKU field until it changes', (tester) async {
    // The message the repository returns (AdminProductRepositoryImpl.saveProduct).
    var message = ProductDraftValidator.skuInUse('BF-JACKET-002', '"Denim Jacket"');
    expect(message, 'SKU "BF-JACKET-002" is already used by "Denim Jacket". Use a different SKU.');
    repository.saveError = message;
    var host = await pumpPushedPage(
      tester,
      () => AdminProductEditorPage(product: SampleData.products.first),
      size: _tallPhone,
    );

    await tester.enterText(skuField(), 'BF-JACKET-002');
    await tester.pump();
    await tapText(tester, 'Save changes');

    expect(find.descendant(of: find.byType(SnackBar), matching: find.text(message)), findsOneWidget);
    expect(skuError(tester), message);
    expect(host.popped, isFalse);
    expect(find.byType(AdminProductEditorPage), findsOneWidget);

    // Typing another SKU clears the message, and that one saves.
    await tester.enterText(skuField(), 'BF-TSHIRT-011');
    await tester.pump();
    expect(skuError(tester), isNull);
    repository.saveError = null;
    ScaffoldMessenger.of(tester.element(skuField())).hideCurrentSnackBar();
    await settle(tester);
    await tapText(tester, 'Save changes');
    expect(repository.savedDrafts.map((draft) => draft.sku), ['BF-JACKET-002', 'BF-TSHIRT-011']);
    expect(host.result, isTrue);
  });

  testWidgets('saving again after an "already used" SKU asks the repository again', (tester) async {
    repository.saveError = ProductDraftValidator.skuInUse('BF-JACKET-002', '"Denim Jacket"');
    var cubit = ProductEditorCubit(product: SampleData.products.first);
    await cubit.init();
    cubit.setSku('BF-JACKET-002');

    var result = await cubit.save();
    expect(result?.isLeft(), isTrue);
    expect((cubit.state as ProductEditorReady).errorFor(ProductDraftValidator.fieldSku), repository.saveError);

    // Not blocked by the message: the other product may have changed meanwhile.
    repository.saveError = null;
    result = await cubit.save();
    expect(result?.isRight(), isTrue);
    expect(repository.savedDrafts, hasLength(2));
    expect((cubit.state as ProductEditorReady).errorFor(ProductDraftValidator.fieldSku), isNull);

    // Other save errors are not shown at the SKU field.
    repository.saveError = 'Could not reach the server. Check your connection and try again.';
    await cubit.save();
    expect((cubit.state as ProductEditorReady).errorFor(ProductDraftValidator.fieldSku), isNull);
    await cubit.close();
  });

  group('SkuInputFormatter', () {
    TextEditingValue format(String text, {int ? cursor}) {
      return SkuInputFormatter().formatEditUpdate(
        TextEditingValue.empty,
        TextEditingValue(text: text, selection: TextSelection.collapsed(offset: cursor ?? text.length)),
      );
    }

    test('keeps valid text as it is', () {
      var value = format('BF-001');
      expect(value.text, 'BF-001');
      expect(value.selection.baseOffset, 6);
    });

    test('upper-cases, drops other characters and keeps the cursor after the typed text', () {
      var value = format('bf 0é1x', cursor: 4);
      expect(value.text, 'BF01X');
      // "bf 0" -> "BF0": the cursor stays after the 0.
      expect(value.selection.baseOffset, 3);
    });
  });
}
