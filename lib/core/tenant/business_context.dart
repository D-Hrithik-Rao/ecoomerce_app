/// The business this store app is built for, from build-time defines:
///
/// ```
/// flutter run --dart-define=BUSINESS_ID=babli --dart-define=TENANT_ID=
/// ```
///
/// [businessId] defaults to `babli`, [tenantId] to `''` (the project-level
/// account pool, which only the migrated Babli business uses). See
/// MULTI_BUSINESS_SPEC.md §0 and §2.
class BusinessContext {
  static const defaultBusinessId = 'babli';

  /// Lower-case slug, e.g. `babli`; the id of `Businesses/{businessId}`.
  final String businessId;

  /// Identity Platform tenant of the business's accounts, or `''` for the
  /// project-level pool.
  final String tenantId;

  const BusinessContext({required this.businessId, this.tenantId = ''});

  /// Values passed with `--dart-define` (defaults: `babli`, `''`).
  const BusinessContext.fromEnvironment()
    : businessId = const String.fromEnvironment('BUSINESS_ID', defaultValue: defaultBusinessId),
      tenantId = const String.fromEnvironment('TENANT_ID', defaultValue: '');

  /// True when the accounts live in a tenant instead of the project pool.
  bool get hasTenant => tenantId.isNotEmpty;

  @override
  bool operator ==(Object other) =>
    other is BusinessContext && other.businessId == businessId && other.tenantId == tenantId;

  @override
  int get hashCode => Object.hash(businessId, tenantId);

  @override
  String toString() => 'BusinessContext(businessId: $businessId, tenantId: $tenantId)';
}
