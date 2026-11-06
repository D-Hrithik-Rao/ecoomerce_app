/// Build-time feature switches (`--dart-define`).
///
/// [functionsEnabled] (`FUNCTIONS_ENABLED`, default false): the free Spark
/// plan deploys no Cloud Functions (MULTI_BUSINESS_SPEC.md §0). Features that
/// need them will be hidden or show "Available after upgrade" when it is
/// false. Nothing reads it yet.
class AppFlags {
  final bool functionsEnabled;

  const AppFlags({this.functionsEnabled = false});

  const AppFlags.fromEnvironment()
    : functionsEnabled = const bool.fromEnvironment('FUNCTIONS_ENABLED', defaultValue: false);
}
