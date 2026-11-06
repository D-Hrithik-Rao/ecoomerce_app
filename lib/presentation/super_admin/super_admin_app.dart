import 'package:babli_fashion/common/bloc/theme/theme_cubit.dart';
import 'package:babli_fashion/core/configs/theme/app_theme.dart';
import 'package:babli_fashion/core/configs/theme/theme_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'session/super_admin_session.dart';
import 'super_admin_router.dart';

/// The Super Admin app (Android and web). Uses the shared light and dark
/// themes; the router guards every page behind [session].
class SuperAdminApp extends StatefulWidget {
  final SuperAdminSession session;
  final ThemePreferences themePreferences;
  final String initialLocation;

  const SuperAdminApp({
    required this.session,
    required this.themePreferences,
    this.initialLocation = SuperAdminRoutes.dashboard,
    super.key
  });

  @override
  State<SuperAdminApp> createState() => _SuperAdminAppState();
}

class _SuperAdminAppState extends State<SuperAdminApp> {
  late final GoRouter _router = buildSuperAdminRouter(widget.session, initialLocation: widget.initialLocation);

  @override
  void initState() {
    super.initState();
    widget.session.start();
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => ThemeCubit(widget.themePreferences),
      child: BlocBuilder<ThemeCubit, ThemeMode>(
        builder: (context, themeMode) => MaterialApp.router(
          title: 'Super Admin',
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: themeMode,
          debugShowCheckedModeBanner: false,
          routerConfig: _router,
          builder: (context, child) {
            var isDark = Theme.of(context).brightness == Brightness.dark;
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: isDark ? AppTheme.darkStatusBar : AppTheme.lightStatusBar,
              child: child ?? const SizedBox.shrink(),
            );
          },
        ),
      ),
    );
  }
}
