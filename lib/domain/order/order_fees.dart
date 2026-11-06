/// Shipping fee and cash-on-delivery charge of an order.
///
/// Checkout stores both with the order (`shippingFee`, `codCharge`); the
/// grand total is `totalPrice + shippingFee + codCharge`, where `totalPrice`
/// is the item subtotal (MULTI_BUSINESS_SPEC.md §3.2). Orders placed before
/// the fees were stored fall back to the old flat rate and no COD charge.
class OrderFees {
  /// Shipping fee when the store settings cannot be read, and the fee of
  /// orders placed before it was stored.
  static const double defaultShippingFee = 99;

  /// COD charge when none is configured or stored.
  static const double defaultCodCharge = 0;

  /// Upper limit firestore.rules accept for either fee.
  static const double maxFee = 100000;

  final double shippingFee;
  final double codCharge;

  const OrderFees({required this.shippingFee, required this.codCharge});

  /// The fees of an order placed before they were stored.
  static const legacy = OrderFees(shippingFee: defaultShippingFee, codCharge: defaultCodCharge);

  double grandTotal(double subtotal) => subtotal + shippingFee + codCharge;

  /// Shipping for an order of [subtotal] from `Settings/store` [settings]:
  /// its `shippingFee` (default 99), or 0 when `freeShippingAbove` is a
  /// number and the subtotal reaches it. Null [settings] (missing or
  /// unreadable) gives the default fee.
  static double shippingFor(double subtotal, Map<String, dynamic> ? settings) {
    if (settings == null) return defaultShippingFee;
    var fee = feeOrNull(settings['shippingFee']) ?? defaultShippingFee;
    var freeAbove = settings['freeShippingAbove'];
    if (freeAbove is num && freeAbove.isFinite && freeAbove >= 0 && subtotal >= freeAbove) return 0;
    return fee;
  }

  /// `settings.extraCharge` of the `Integrations/cod` document, or 0.
  static double codChargeFrom(Map<String, dynamic> ? integration) {
    var settings = integration?['settings'];
    if (settings is! Map) return defaultCodCharge;
    return feeOrNull(settings['extraCharge']) ?? defaultCodCharge;
  }

  /// [value] as a fee the rules accept (a number from 0 to [maxFee]), or
  /// null.
  static double ? feeOrNull(Object ? value) {
    if (value is! num || !value.isFinite || value < 0 || value > maxFee) return null;
    return value.toDouble();
  }
}
