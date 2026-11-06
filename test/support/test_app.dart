import 'dart:io';

import 'package:babli_fashion/common/bloc/theme/theme_cubit.dart';
import 'package:babli_fashion/core/configs/theme/app_theme.dart';
import 'package:babli_fashion/core/configs/theme/theme_preferences.dart';
import 'package:babli_fashion/presentation/admin/bloc/admin_nav_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_image_http.dart';

/// Run with `flutter test --dart-define=SCREENSHOTS=true` to write PNGs of
/// every rendered screen to build/screenshots/ for visual review.
const screenshotsEnabled = bool.fromEnvironment('SCREENSHOTS');

const _shotKey = ValueKey('screenshot-root');

/// Loads the app's CircularStd font and the Material icon font so rendered
/// screens (and screenshots) use real glyphs instead of the test font.
Future<void> loadAppFonts() async {
  var circular = FontLoader('CircularStd');
  for (var weight in ['Regular', 'Medium', 'Bold', 'Black']) {
    circular.addFont(_fontFile('assets/fonts/CircularStd-$weight.ttf'));
  }
  await circular.load();

  var flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? 'C:/src/flutter';
  var iconFont = File('$flutterRoot/bin/cache/artifacts/material_fonts/materialicons-regular.otf');
  if (iconFont.existsSync()) {
    var icons = FontLoader('MaterialIcons')..addFont(_fontFile(iconFont.path));
    await icons.load();
  }
}

Future<ByteData> _fontFile(String path) async {
  var bytes = await File(path).readAsBytes();
  return ByteData.view(Uint8List.fromList(bytes).buffer);
}

/// Shared setup for screen tests: fonts, fake image HTTP, screenshot output.
void setUpScreenTests() {
  setUpAll(() async {
    await loadAppFonts();
    if (screenshotsEnabled) {
      goldenFileComparator = _ScreenshotWriter(Directory('build/screenshots'));
    }
  });
  setUp(() {
    HttpOverrides.global = FakeImageHttpOverrides();
  });
}

/// Pumps [screen] inside the app's theme setup (ThemeCubit + AdminNavCubit)
/// on a phone-sized surface, lets data and images load, and writes a
/// screenshot named [name] when screenshots are enabled.
Future<void> pumpScreen(
  WidgetTester tester,
  Widget screen, {
  required ThemeMode mode,
  required String name,
  Size size = const Size(390, 844),
  Future<void> Function(WidgetTester tester) ? interact,
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({ThemePreferences.storageKey: mode.name});
  var preferences = ThemePreferences(await SharedPreferences.getInstance());

  await tester.pumpWidget(
    RepaintBoundary(
      key: _shotKey,
      child: MultiBlocProvider(
        providers: [
          BlocProvider(create: (context) => ThemeCubit(preferences)),
          BlocProvider(create: (context) => AdminNavCubit()),
        ],
        child: BlocBuilder<ThemeCubit, ThemeMode>(
          builder: (context, themeMode) => MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: themeMode,
            debugShowCheckedModeBanner: false,
            home: screen,
          ),
        ),
      ),
    ),
  );
  await settle(tester);

  if (interact != null) {
    await interact(tester);
    await settle(tester);
  }

  if (screenshotsEnabled) {
    await expectLater(find.byKey(_shotKey), matchesGoldenFile('$name-${mode.name}.png'));
  }
}

/// Pumps frames and lets real async work (image decoding) complete. Avoids
/// pumpAndSettle, which never returns while a progress indicator animates.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
  }
  await tester.pump(const Duration(milliseconds: 400));
}

class _ScreenshotWriter extends GoldenFileComparator {
  final Directory directory;
  _ScreenshotWriter(this.directory);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    var file = File('${directory.path}/${golden.path}');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(imageBytes);
    return true;
  }

  @override
  Future<void> update(Uri golden, Uint8List imageBytes) async {
    await compare(imageBytes, golden);
  }
}

/// Theme modes every screen is rendered in.
const bothThemes = [ThemeMode.light, ThemeMode.dark];

/// Silences platform channels some widgets touch during tests.
void mockSystemChannels() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
    .setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
}
