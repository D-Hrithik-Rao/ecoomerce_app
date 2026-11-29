import 'dart:math' as math;

import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:babli_fashion/presentation/product_detail/pages/product_detail.dart';
import 'package:babli_fashion/presentation/try_on/helpers/try_on_fit.dart';
import 'package:babli_fashion/presentation/try_on/helpers/try_on_photo_picker.dart';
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
  Either<String, TryOnPhoto> ? nextPick;

  Future<Either<String, TryOnPhoto>?> fakePicker(ImageSource source) async {
    picks.add(source);
    return nextPick;
  }

  /// Paths given to the shoulder finder, and what it finds.
  late List<String> detections;
  TryOnBody ? nextBody;

  Future<TryOnBody?> fakeDetector(String path) async {
    detections.add(path);
    return nextBody;
  }

  setUp(() {
    picks = [];
    // A 24 x 24 photo.
    nextPick = Right(TryOnPhoto(bytes: solidPng('me'), path: 'cache/me.jpg'));
    detections = [];
    nextBody = null;
  });

  Positioned garment(WidgetTester tester) => tester.widget<Positioned>(find.byKey(const Key('try-on-garment-position')));

  /// The garment's collar (top center).
  Offset garmentOffset(WidgetTester tester) {
    var box = garment(tester);
    return Offset(box.left! + box.width! / 2, box.top!);
  }

  double scale(WidgetTester tester) =>
    tester.widget<Transform>(find.byKey(const Key('try-on-garment-scale'))).transform.storage[0];

  double rotation(WidgetTester tester) {
    var m = tester.widget<Transform>(find.byKey(const Key('try-on-garment-rotation'))).transform.storage;
    return math.atan2(m[1], m[0]);
  }

  String status(WidgetTester tester) => tester.widget<Text>(find.descendant(
    of: find.byKey(const Key('try-on-status')),
    matching: find.byType(Text),
  )).data!;

  Future<void> pumpTryOn(WidgetTester tester, {ThemeMode mode = ThemeMode.light, String name = 'customer/try_on',
      bool autoFit = false}) =>
    pumpScreen(
      tester,
      TryOnPage(product: product, pickPhoto: fakePicker, cameraAvailable: true, autoFit: autoFit,
        detectBody: fakeDetector),
      mode: mode,
      name: name,
    );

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
        TryOnPage(product: product, pickPhoto: fakePicker, cameraAvailable: true, autoFit: false),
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

    double scale() => tester.widget<Transform>(find.byKey(const Key('try-on-garment-scale'))).transform.storage[0];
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

  group('auto-fit', () {
    // Person's left shoulder on the right of the photo, as in a front photo.
    const body = TryOnBody(leftShoulder: Offset(18, 10), rightShoulder: Offset(6, 10));

    for (var mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('the garment is placed on the shoulders found in the photo (${mode.name})', (tester) async {
        nextBody = body;
        await pumpScreen(
          tester,
          TryOnPage(product: product, pickPhoto: fakePicker, cameraAvailable: true, autoFit: true,
            detectBody: fakeDetector),
          mode: mode,
          name: 'customer/try_on_auto_fit',
          interact: (tester) async {
            await tester.tap(find.text('Take a photo'));
          },
        );
        expect(detections, ['cache/me.jpg']);
        expect(status(tester), 'Placed on your shoulders. Adjust it if needed.');

        var area = tester.getSize(find.byKey(const Key('try-on-canvas')));
        var expected = TryOnFit.place(body: body, image: const Size(24, 24), area: area);
        expect(garmentOffset(tester).dx, closeTo(expected.anchor.dx, 0.01));
        expect(garmentOffset(tester).dy, closeTo(expected.anchor.dy, 0.01));
        expect(scale(tester), closeTo(expected.scale, 0.001));
        expect(rotation(tester), closeTo(0, 0.001));
        // The photo is shown 390 wide, so the shoulders are 12 x 16.25 apart
        // and the garment 1.9 times that.
        expect(garment(tester).width! * scale(tester), closeTo(12 * 390 / 24 * TryOnFit.garmentPerShoulder, 0.5));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('after adjusting, Reset puts it back on the shoulders', (tester) async {
      nextBody = body;
      await pumpTryOn(tester, autoFit: true);
      await tester.tap(find.text('Choose from gallery'));
      await settle(tester);
      var fitted = garmentOffset(tester);
      var fittedScale = scale(tester);

      await tester.drag(find.byKey(const Key('try-on-canvas')), const Offset(-80, 120));
      await tester.tap(find.byTooltip('Bigger'));
      await settle(tester);
      expect(garmentOffset(tester), isNot(fitted));
      expect(status(tester), 'Preview only: the real fit may look different.');

      await tester.tap(find.byTooltip('Reset'));
      await settle(tester);
      expect(garmentOffset(tester).dx, closeTo(fitted.dx, 0.01));
      expect(garmentOffset(tester).dy, closeTo(fitted.dy, 0.01));
      expect(scale(tester), closeTo(fittedScale, 0.001));
      expect(status(tester), 'Placed on your shoulders. Adjust it if needed.');
    });

    testWidgets('no shoulders found: the garment starts in the middle and the customer places it', (tester) async {
      await pumpTryOn(tester, autoFit: true);
      await tester.tap(find.text('Choose from gallery'));
      await settle(tester);
      expect(detections, hasLength(1));
      expect(status(tester), 'Could not find your shoulders. Drag the garment into place.');
      var area = tester.getSize(find.byKey(const Key('try-on-canvas')));
      expect(garmentOffset(tester), TryOnFit.start(area).anchor);
      expect(scale(tester), 1);
    });

    testWidgets('shoulders outside the photo are not used', (tester) async {
      nextBody = const TryOnBody(leftShoulder: Offset(300, 10), rightShoulder: Offset(6, 10));
      await pumpTryOn(tester, autoFit: true);
      await tester.tap(find.text('Choose from gallery'));
      await settle(tester);
      expect(status(tester), 'Could not find your shoulders. Drag the garment into place.');
    });

    testWidgets('without auto-fit the shoulders are not looked for', (tester) async {
      nextBody = body;
      await pumpTryOn(tester);
      await tester.tap(find.text('Choose from gallery'));
      await settle(tester);
      expect(detections, isEmpty);
      expect(status(tester), 'Preview only: the real fit may look different.');
    });

    testWidgets('a photo without a file (e.g. on the web) is placed by hand', (tester) async {
      nextBody = body;
      await pumpTryOn(tester, autoFit: true);
      nextPick = Right(TryOnPhoto(bytes: solidPng('me')));
      await tester.tap(find.text('Choose from gallery'));
      await settle(tester);
      expect(detections, isEmpty);
      expect(status(tester), 'Preview only: the real fit may look different.');
    });

    test('placement: collar above the middle of the shoulders, 1.9 times their width, turned with them', () {
      // A 100 x 200 photo shown twice as big in a 200 x 400 area.
      const image = Size(100, 200);
      const area = Size(200, 400);
      var level = TryOnFit.place(
        body: const TryOnBody(leftShoulder: Offset(70, 60), rightShoulder: Offset(30, 60)),
        image: image,
        area: area,
      );
      // Shoulders 80 apart on screen: the garment is 152 wide, its start is
      // 120 wide.
      expect(level.scale, closeTo(152 / 120, 1e-9));
      expect(level.rotation, 0);
      expect(level.anchor.dx, closeTo(100, 1e-9));
      expect(level.anchor.dy, closeTo(120 - 0.1 * 152, 1e-9));

      // The person facing away (or a mirrored photo) gives the same fit.
      var mirrored = TryOnFit.place(
        body: const TryOnBody(leftShoulder: Offset(30, 60), rightShoulder: Offset(70, 60)),
        image: image,
        area: area,
      );
      expect(mirrored.anchor, level.anchor);
      expect(mirrored.scale, level.scale);
      expect(mirrored.rotation, level.rotation);

      var tilted = TryOnFit.place(
        body: const TryOnBody(leftShoulder: Offset(70, 70), rightShoulder: Offset(30, 60)),
        image: image,
        area: area,
      );
      expect(tilted.rotation, closeTo(math.atan2(20, 80), 1e-9));
      // The collar is moved up along the turned garment.
      expect(tilted.anchor.dx, greaterThan(100));
    });

    test('check: shoulders must be inside the photo, apart and not too tilted', () {
      const image = Size(100, 200);
      expect(TryOnFit.check(const TryOnBody(leftShoulder: Offset(70, 60), rightShoulder: Offset(30, 60)), image),
        isNotNull);
      expect(TryOnFit.check(const TryOnBody(leftShoulder: Offset(170, 60), rightShoulder: Offset(30, 60)), image),
        isNull);
      expect(TryOnFit.check(const TryOnBody(leftShoulder: Offset(52, 60), rightShoulder: Offset(48, 60)), image),
        isNull);
      expect(TryOnFit.check(const TryOnBody(leftShoulder: Offset(40, 120), rightShoulder: Offset(30, 60)), image),
        isNull);
      expect(TryOnFit.check(const TryOnBody(leftShoulder: Offset(70, 60), rightShoulder: Offset(30, 60)), Size.zero),
        isNull);
    });
  });
}
