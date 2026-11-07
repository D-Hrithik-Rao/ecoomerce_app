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
/// /loading; signed-out or refused accounts only reach /login; a Super Admin
/// never stays on /login. Both carry the page that was asked for as `?from=`
/// (an in-app path only), so a deep link opens after sign-in.
String ? superAdminRedirect(SuperAdminStatus status, Uri uri) {
  var path = uri.path;
  var onGate = path == SuperAdminRoutes.login || path == SuperAdminRoutes.loading;
  // Where the user was going: the gate page's `from`, or this page.
  var target = onGate ? (uri.queryParameters['from'] ?? '') : uri.toString();
  if (!_isSafeTarget(target)) target = '';

  if (status == SuperAdminStatus.initializing || status == SuperAdminStatus.checking) {
    if (path == SuperAdminRoutes.loading) return null;
    return _withFrom(SuperAdminRoutes.loading, target);
  }
  if (status != SuperAdminStatus.superAdmin) {
    if (path == SuperAdminRoutes.login) return null;
    return _withFrom(SuperAdminRoutes.login, target);
  }
  if (onGate) return target.isEmpty ? SuperAdminRoutes.dashboard : target;
  return null;
}

bool _isSafeTarget(String from) => from.startsWith('/') && !from.startsWith('//')
  && !from.startsWith(SuperAdminRoutes.login) && !from.startsWith(SuperAdminRoutes.loading);

String _withFrom(String gate, String target) =>
  target.isEmpty || target == SuperAdminRoutes.dashboard ? gate : '$gate?from=${Uri.encodeComponent(target)}';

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
