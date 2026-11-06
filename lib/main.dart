import 'package:babli_fashion/common/bloc/branding/branding_cubit.dart';
import 'package:babli_fashion/common/bloc/theme/theme_cubit.dart';
import 'package:babli_fashion/core/configs/theme/app_theme.dart';
import 'package:babli_fashion/core/configs/theme/theme_preferences.dart';
import 'package:babli_fashion/core/tenant/auth_tenant_configurator.dart';
import 'package:babli_fashion/presentation/splash/bloc/splash_cubit.dart';
import 'package:babli_fashion/presentation/splash/pages/splash.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform
  );
  await initializeDependencies();
  // Before any auth call: sign in to the business's tenant (no-op for the
  // default project-level pool).
  await sl<AuthTenantConfigurator>().configure();
  final themePreferences = await ThemePreferences.load();
  runApp(MyApp(themePreferences: themePreferences));
}

class MyApp extends StatelessWidget {
  final ThemePreferences themePreferences;
  const MyApp({
    required this.themePreferences,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (context) => SplashCubit()..appStarted()),
        BlocProvider(create: (context) => ThemeCubit(themePreferences)),
        // Business name, logo and copyright; the bundled ones until loaded.
        BlocProvider(create: (context) => BrandingCubit()..load()),
      ],
      child: BlocBuilder<ThemeCubit, ThemeMode>(
        builder: (context, themeMode) {
          return MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: themeMode,
            debugShowCheckedModeBanner: false,
            builder: (context, child) {
              // Screens without an AppBar (home, splash) still need status bar
              // icons that contrast with the current theme.
              final isDark = Theme.of(context).brightness == Brightness.dark;
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: isDark ? AppTheme.darkStatusBar : AppTheme.lightStatusBar,
                child: child ?? const SizedBox.shrink(),
              );
            },
            home: const SplashPage()
          );
        },
      ),
    );
  }
}
