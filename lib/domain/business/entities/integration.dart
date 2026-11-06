import '../../order/order_fees.dart';

/// Cash-on-delivery settings (`Integrations/cod.settings`).
class CodSettings {
  /// Added to every COD order.
  final double extraCharge;

  /// COD is offered for item subtotals up to this; null: no limit.
  final double ? maxOrderValue;

  const CodSettings({this.extraCharge = 0, this.maxOrderValue});

  factory CodSettings.fromMap(Object ? settings) {
    if (settings is! Map) return const CodSettings();
    var max = settings['maxOrderValue'];
    return CodSettings(
      extraCharge: OrderFees.feeOrNull(settings['extraCharge']) ?? 0,
      maxOrderValue: max is num && max.isFinite && max > 0 ? max.toDouble() : null,
    );
  }

  /// The map firestore.rules accept: `{extraCharge, maxOrderValue}`.
  Map<String, dynamic> toMap() => {'extraCharge': extraCharge, 'maxOrderValue': maxOrderValue};
}

/// A payment, shipping or order-management provider of this business:
/// `Businesses/{bid}/Integrations/{providerId}` plus its
/// `IntegrationCatalog` entry.
class IntegrationEntity {
  /// Names used when the catalog can't be read.
  static const fallbackNames = {
    'cod': 'Cash on Delivery',
    'razorpay': 'Razorpay',
    'shiprocket': 'Shiprocket',
    'unicommerce': 'Unicommerce',
  };

  final String providerId;
  final String name;
  final String description;

  /// `payment`, `shipping` or `oms`.
  final String category;

  /// Catalog status: false for "coming soon" providers.
  final bool available;

  /// Set by the Super Admin; providers that are not allowed are hidden.
  final bool allowed;
  final bool enabled;
  final String keysManagedBy;

  /// Non-secret settings (cod: `extraCharge`, `maxOrderValue`).
  final Map<String, dynamic> settings;

  const IntegrationEntity({
    required this.providerId,
    required this.name,
    this.description = '',
    this.category = 'payment',
    this.available = true,
    this.allowed = false,
    this.enabled = false,
    this.keysManagedBy = 'admin',
    this.settings = const {},
  });

  factory IntegrationEntity.fromDocuments(String providerId, Map<String, dynamic> data, Map<String, dynamic> ? catalog) {
    String text(Map<String, dynamic> ? map, String key, String fallback) {
      var value = map?[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : fallback;
    }

    var settings = data['settings'];
    return IntegrationEntity(
      providerId: providerId,
      name: text(catalog, 'name', fallbackNames[providerId] ?? providerId),
      description: text(catalog, 'description', ''),
      category: text(catalog, 'category', providerId == 'cod' ? 'payment' : ''),
      // Without a catalog entry only COD (the v1 provider) counts as available.
      available: catalog == null ? providerId == 'cod' : catalog['status'] == 'available',
      allowed: data['allowed'] == true,
      enabled: data['enabled'] == true,
      keysManagedBy: text(data, 'keysManagedBy', 'admin'),
      settings: settings is Map ? Map<String, dynamic>.from(settings) : const {},
    );
  }

  bool get isCod => providerId == 'cod';

  CodSettings get cod => CodSettings.fromMap(settings);

  /// `on` / `off`: firestore.rules require `status` to mirror [enabled].
  String get status => enabled ? 'on' : 'off';

  IntegrationEntity copyWith({bool ? enabled, Map<String, dynamic> ? settings}) {
    return IntegrationEntity(
      providerId: providerId,
      name: name,
      description: description,
      category: category,
      available: available,
      allowed: allowed,
      enabled: enabled ?? this.enabled,
      keysManagedBy: keysManagedBy,
      settings: settings ?? this.settings,
    );
  }
}
