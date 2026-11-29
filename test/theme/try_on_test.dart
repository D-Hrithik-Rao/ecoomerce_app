import 'dart:typed_data';

import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/product_detail/pages/product_detail.dart';
import 'package:babli_fashion/presentation/try_on/pages/try_on.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import '../support/fake_image_http.dart';
import '../support/fake_repositories.dart';
import '../support/sample_data.dart';
import '../support/test_app.dart';

// The free, on-phone "Try it on" (beta): the customer's photo with the
// product's try-on image placed over it.

const _tryOnUrl = 'https://res.cloudinary.com/demo/image/upload/tryon/tshirt.png';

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

  setUp(() async {
    await setUpFakeDependencies();
  });

  final product = _withTryOn(SampleData.products.first, _tryOnUrl);

  /// Picker calls, and what the next pick returns.
  late List<ImageSource> picks;
  Either<String, Uint8List> ? nextPick;

  Future<Either<String, Uint8List>?> fakePicker(ImageSource source) async {
    picks.add(source);
    return nextPick;
  }

  setUp(() {
    picks = [];
    nextPick = Right(solidPng('me'));
  });

  Offset garmentOffset(WidgetTester tester) {
    var move = tester.widget<Transform>(find.byKey(const Key('try-on-garment-position'))).transform.getTranslation();
    return Offset(move.x, move.y);
  }

  Future<void> pumpTryOn(WidgetTester tester, {ThemeMode mode = ThemeMode.light, String name = 'customer/try_on'}) =>
    pumpScreen(tester, TryOnPage(product: product, pickPhoto: fakePicker, cameraAvailable: true), mode: mode, name: name);

  testWidgets('the product page offers "Try it on" only for a product with a try-on image', (tester) async {
    await pumpScreen(tester, ProductDetailPage(productEntity: SampleData.products.first),
      mode: ThemeMode.light, name: 'customer/product_detail_no_try_on');
    expect(find.byKey(const Key('try-on-button')), findsNothing);

    await pumpScreen(tester, ProductDetailPage(productEntity: product),
      mode: ThemeMode.light, name: 'customer/product_detail_try_on');
    expect(find.text('Try it on'), findsOneWidget);
    await tester.tap(find.byKey(const Key('try-on-button')));
    await settle(tester);
    expect(find.byType(TryOnPage), findsOneWidget);
    expect(find.text('See Classic T-Shirt on you'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (var mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('the intro explains the steps and that the photo stays on the phone (${mode.name})', (tester) async {
      await pumpTryOn(tester, mode: mode, name: 'customer/try_on_intro');
      expect(find.byKey(const Key('try-on-privacy')), findsOneWidget);
      expect(find.textContaining('It is not uploaded or saved by the app.'), findsOneWidget);
      expect(find.text('Take a photo'), findsOneWidget);
      expect(find.text('Choose from gallery'), findsOneWidget);
      expect(find.byKey(const Key('try-on-intro-garment')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a chosen photo shows with the garment over it (${mode.name})', (tester) async {
      await pumpScreen(
        tester,
        TryOnPage(product: product, pickPhoto: fakePicker, cameraAvailable: true),
        mode: mode,
        name: 'customer/try_on_photo',
        interact: (tester) async {
          await tester.tap(find.text('Choose from gallery'));
        },
      );
      expect(picks, [ImageSource.gallery]);
      expect(find.byKey(const Key('try-on-photo')), findsOneWidget);
      expect(find.byKey(const Key('try-on-garment')), findsOneWidget);
      expect(find.text('Preview only: the real fit may look different.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('dragging moves the garment; Bigger, Smaller and Reset change its size', (tester) async {
    await pumpTryOn(tester);
    await tester.tap(find.text('Take a photo'));
    await settle(tester);
    expect(picks, [ImageSource.camera]);

    var start = garmentOffset(tester);
    // Part of the drag is the touch slop before the gesture starts.
    await tester.drag(find.byKey(const Key('try-on-canvas')), const Offset(80, 120));
    await settle(tester);
    var moved = garmentOffset(tester);
    expect(moved.dx, greaterThan(start.dx + 20));
    expect(moved.dy, greaterThan(start.dy + 40));

    double scale() => tester.widget<Transform>(find.ancestor(
      of: find.byKey(const Key('try-on-garment')),
      matching: find.byType(Transform),
    ).first).transform.storage[0];
    var size = scale();
    await tester.tap(find.byTooltip('Bigger'));
    await tester.pump();
    expect(scale(), closeTo(size * 1.1, 0.001));
    await tester.tap(find.byTooltip('Smaller'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(scale(), closeTo(size, 0.001));
    await tester.tap(find.byTooltip('Smaller'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(scale(), lessThan(size));

    await tester.tap(find.byTooltip('Reset'));
    await tester.pump();
    expect(garmentOffset(tester), start);
    expect(scale(), closeTo(size, 0.001));
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Change photo" asks camera or gallery; a picker error is shown and nothing changes', (tester) async {
    await pumpTryOn(tester);
    await tester.tap(find.text('Choose from gallery'));
    await settle(tester);

    nextPick = const Left('Camera access is turned off for this app.');
    await tester.tap(find.text('Change photo'));
    await settle(tester);
    await tester.tap(find.text('Take a photo').last);
    await settle(tester);
    expect(picks, [ImageSource.gallery, ImageSource.camera]);
    expect(find.text('Camera access is turned off for this app.'), findsOneWidget);
    expect(find.byKey(const Key('try-on-photo')), findsOneWidget);
  });

  testWidgets('cancelling the picker stays on the intro; without a camera only a photo can be chosen',
      (tester) async {
    nextPick = null;
    await pumpScreen(tester, TryOnPage(product: product, pickPhoto: fakePicker, cameraAvailable: false),
      mode: ThemeMode.light, name: 'customer/try_on_no_camera');
    expect(find.text('Take a photo'), findsNothing);
    await tester.tap(find.text('Choose a photo'));
    await settle(tester);
    expect(picks, [ImageSource.gallery]);
    expect(find.byKey(const Key('try-on-photo')), findsNothing);
    expect(find.byKey(const Key('try-on-privacy')), findsOneWidget);
  });
}
