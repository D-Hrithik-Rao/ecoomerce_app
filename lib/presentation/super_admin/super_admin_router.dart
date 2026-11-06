import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'pages/activity_log_page.dart';
import 'pages/business_detail_page.dart';
import 'pages/businesses_page.dart';
import 'pages/create_business_page.dart';
import 'pages/dashboard_page.dart';
import 'pages/login_page.dart';
import 'pages/platform_settings_page.dart';
import 'session/super_admin_session.dart';
import 'widgets/sa_shell.dart';

class SuperAdminRoutes {
  SuperAdminRoutes._();

  static const login = '/login';
  static const loading = '/loading';
  static const dashboard = '/';
  static const businesses = '/businesses';
  static const createBusiness = '/businesses/new';
  static const activity = '/activity';
  static const settings = '/settings';

  static String business(String bid, {String ? tab}) =>
    tab == null ? '$businesses/$bid' : '$businesses/$bid?tab=$tab';
}

/// The route guard: while the session is being resolved everything waits on
/// /loading (remembering where it was going); signed-out or refused
/// accounts only reach /login; a Super Admin never stays on /login.
String ? superAdminRedirect(SuperAdminStatus status, Uri uri) {
  var path = uri.path;
  if (status == SuperAdminStatus.initializing || status == SuperAdminStatus.checking) {
    if (path == SuperAdminRoutes.loading) return null;
    var from = path == SuperAdminRoutes.login ? '' : '?from=${Uri.encodeComponent(uri.toString())}';
    return '${SuperAdminRoutes.loading}$from';
  }
  if (status != SuperAdminStatus.superAdmin) {
    return path == SuperAdminRoutes.login ? null : SuperAdminRoutes.login;
  }
  if (path == SuperAdminRoutes.login || path == SuperAdminRoutes.loading) {
    var from = uri.queryParameters['from'] ?? '';
    var safe = from.startsWith('/') && !from.startsWith('//')
      && !from.startsWith(SuperAdminRoutes.login) && !from.startsWith(SuperAdminRoutes.loading);
    return safe ? from : SuperAdminRoutes.dashboard;
  }
  return null;
}

GoRouter buildSuperAdminRouter(SuperAdminSession session, {String initialLocation = SuperAdminRoutes.dashboard}) {
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: session,
    redirect: (context, state) => superAdminRedirect(session.status, state.uri),
    routes: [
      GoRoute(path: SuperAdminRoutes.login, builder: (context, state) => const SuperAdminLoginPage()),
      GoRoute(path: SuperAdminRoutes.loading, builder: (context, state) => const _LoadingPage()),
      ShellRoute(
        builder: (context, state, child) => SuperAdminShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(path: SuperAdminRoutes.dashboard, builder: (context, state) => const DashboardPage()),
          GoRoute(
            path: SuperAdminRoutes.businesses,
            builder: (context, state) => const BusinessesPage(),
            routes: [
              GoRoute(path: 'new', builder: (context, state) => const CreateBusinessPage()),
              GoRoute(
                path: ':bid',
                builder: (context, state) => BusinessDetailPage(
                  businessId: state.pathParameters['bid']!,
                  initialTab: state.uri.queryParameters['tab'],
                ),
              ),
            ],
          ),
          GoRoute(path: SuperAdminRoutes.activity, builder: (context, state) => const ActivityLogPage()),
          GoRoute(path: SuperAdminRoutes.settings, builder: (context, state) => const PlatformSettingsPage()),
        ],
      ),
    ],
  );
}

class _LoadingPage extends StatelessWidget {
  const _LoadingPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(child: CircularProgressIndicator(color: context.palette.primary)),
    );
  }
}
