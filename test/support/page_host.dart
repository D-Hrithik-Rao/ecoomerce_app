import 'package:babli_fashion/common/bloc/theme/theme_cubit.dart';
import 'package:babli_fashion/core/configs/theme/app_theme.dart';
import 'package:babli_fashion/core/configs/theme/theme_preferences.dart';
import 'package:babli_fashion/presentation/admin/bloc/admin_nav_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_app.dart';

/// What the pushed page popped with.
class PageHost {
  bool popped = false;
  Object ? result;
}

/// Pushes [page] from a blank home screen (inside the app's theme setup, like
/// [pumpScreen]) so tests can check what it pops with. Phone-sized (360 dp
/// wide) unless [size] says otherwise.
Future<PageHost> pumpPushedPage(
  WidgetTester tester,
  Widget Function() page, {
  ThemeMode mode = ThemeMode.light,
  Size size = const Size(360, 780),
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({ThemePreferences.storageKey: mode.name});
  var preferences = ThemePreferences(await SharedPreferences.getInstance());
  var host = PageHost();

  await tester.pumpWidget(
    MultiBlocProvider(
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
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    host.result = await Navigator.of(context).push<Object?>(
                      MaterialPageRoute(builder: (_) => page()),
                    );
                    host.popped = true;
                  },
                  child: const Text('Open page'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open page'));
  await settle(tester);
  return host;
}
