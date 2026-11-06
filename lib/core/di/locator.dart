import 'package:get_it/get_it.dart';

/// The app-wide service locator. Shared code (e.g. the admin widget kit)
/// imports this file instead of `service_locator.dart`, which knows the
/// store app's registrations.
final sl = GetIt.instance;
