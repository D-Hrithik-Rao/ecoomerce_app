import 'package:babli_fashion/core/configs/theme/theme_preferences.dart';
import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/presentation/super_admin/session/super_admin_session.dart';
import 'package:babli_fashion/presentation/super_admin/super_admin_app.dart';
import 'package:babli_fashion/super_admin_service_locator.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';

/// Super Admin app (Android and web):
///
/// ```
/// flutter run -t lib/main_super_admin.dart
/// flutter build web -t lib/main_super_admin.dart
/// ```
///
/// Signs in at project level (no tenant) and requires an active
/// `PlatformAdmins/{uid}` record (created with `node tool/admin/admin.js
/// super-admin grant <email>`).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await initializeSuperAdminDependencies();
  var themePreferences = await ThemePreferences.load();
  runApp(SuperAdminApp(session: sl<SuperAdminSession>(), themePreferences: themePreferences));
}
