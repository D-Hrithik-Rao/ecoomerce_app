import 'package:babli_fashion/domain/admin/entities/product_draft.dart';
import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/admin/products/pages/admin_product_editor.dart';
import 'package:babli_fashion/presentation/admin/products/widgets/editor/product_try_on_field.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_repositories.dart';
import '../../support/page_host.dart';
import '../../support/sample_data.dart';
import '../../support/test_app.dart';

// The product editor's try-on image (customers' "Try it on").

const _tallPhone = Size(360, 3000);
const _link = 'https://res.cloudinary.com/demo/image/upload/tryon/tshirt.png';

ProductEntity _withTryOn(ProductEntity p, String url) => ProductEntity(
  categoryId: p.categoryId,
  colors: p.colors,
  createdDate: p.createdDate,
  discountedPrice: p.discountedPrice,
  gender: p.gender,
  images: p.images,
  price: p.price,
  sizes: p.sizes,
  productId: p.productId,
  salesNumber: p.salesNumber,
  title: p.title,
  stock: p.stock,
  archived: p.archived,
  description: p.description,
  sku: p.sku,
  subcategoryId: p.subcategoryId,
  tryOnImage: url,
);

void main() {
  setUpScreenTests();

  late FakeAdminProductRepository repository;

  setUp(() async {
    await setUpFakeDependencies(admin: true);
    repository = sl<AdminProductRepository>() as FakeAdminProductRepository;
  });

  Finder tryOnSection() => find.byType(ProductTryOnField);

  Future<void> tapInSection(WidgetTester tester, String text) async {
    var target = find.descendant(of: tryOnSection(), matching: find.text(text));
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(target);
    await settle(tester);
  }

  Future<void> addLink(WidgetTester tester, String link) async {
    await tapInSection(tester, 'Add image URL');
    expect(find.text('Try-on image URL'), findsOneWidget);
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), link);
    await tester.pump();
    await tester.tap(find.text('Use image'));
    await settle(tester);
  }

  Future<ProductDraft> save(WidgetTester tester) async {
    var button = find.text('Save changes');
    await tester.tap(button);
    await settle(tester);
    return repository.savedDrafts.last;
  }

  testWidgets('a product without one shows the empty state; an https link is saved as its try-on image',
      (tester) async {
    await pumpPushedPage(tester, () => AdminProductEditorPage(product: SampleData.products.first), size: _tallPhone);
    expect(find.byKey(const Key('try-on-empty')), findsOneWidget);

    await addLink(tester, _link);
    expect(find.byKey(const Key('try-on-preview')), findsOneWidget);
    expect(find.byKey(const Key('try-on-empty')), findsNothing);

    var saved = await save(tester);
    expect(saved.tryOnImage, _link);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an http link is refused: customers only load https images', (tester) async {
    await pumpPushedPage(tester, () => AdminProductEditorPage(product: SampleData.products.first), size: _tallPhone);
    await addLink(tester, 'http://example.com/tryon.png');
    expect(find.text('Use an image link that starts with https://.'), findsOneWidget);
    expect(find.byKey(const Key('try-on-empty')), findsOneWidget);
  });

  testWidgets('an existing try-on image is shown and can be removed', (tester) async {
    await pumpPushedPage(
      tester,
      () => AdminProductEditorPage(product: _withTryOn(SampleData.products.first, _link)),
      size: _tallPhone,
    );
    expect(find.byKey(const Key('try-on-preview')), findsOneWidget);
    expect(find.text('Replace with PNG'), findsOneWidget);

    var remove = find.byTooltip('Remove try-on image');
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await settle(tester);
    expect(find.byKey(const Key('try-on-empty')), findsOneWidget);

    var saved = await save(tester);
    expect(saved.tryOnImage, '');
  });

  test('the validator accepts no link or an https link, and nothing else', () {
    var draft = ProductDraft.fromEntity(SampleData.products.first);
    expect(ProductDraftValidator.validate(draft.copyWith(tryOnImage: '')), isEmpty);
    expect(ProductDraftValidator.validate(draft.copyWith(tryOnImage: _link)), isEmpty);
    for (var bad in ['http://example.com/a.png', 'tryon.png', 'https://a b.png', 'https://x/${'a' * 2048}']) {
      expect(ProductDraftValidator.validate(draft.copyWith(tryOnImage: bad)),
        contains(ProductDraftValidator.fieldTryOnImage), reason: bad);
    }
  });
}
