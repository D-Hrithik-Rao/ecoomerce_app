import '../../../common/helper/product/price_format.dart';
import '../order_fees.dart';

/// What checkout charges for an item [subtotal], and whether the order can
/// be placed. Built from `Settings/store` and `Integrations/cod` with the
/// same [OrderFees] rules the order document uses, and the order is placed
/// with exactly these [fees], so the total shown is the total stored.
class CheckoutQuote {
  static const notAcceptingOrders = 'This store is not accepting orders right now';
  /// Why an order was refused while the store is locked for everyone.
  static const storeClosed = "This store isn't taking orders right now. Please try again later.";
  static const feesUnavailable = "Couldn't load the delivery charges. Check your connection and retry.";

  final double subtotal;
  final OrderFees fees;

  /// Cash on delivery is allowed by the Super Admin and switched on.
  final bool codEnabled;

  /// COD limit on the item subtotal; null: none.
  final double ? maxOrderValue;

  /// Free shipping from this item subtotal; null: never.
  final double ? freeShippingAbove;

  /// False when `Settings/store` or `Integrations/cod` could not be read
  /// (offline, timeout): [fees] are placeholders then, and the COD limit
  /// is unknown, so the order can't be placed until a retry succeeds.
  final bool feesKnown;

  const CheckoutQuote({
    required this.subtotal,
    required this.fees,
    required this.codEnabled,
    this.maxOrderValue,
    this.freeShippingAbove,
    this.feesKnown = true,
  });

  /// The quote from the two documents (null: missing). [storeKnown] /
  /// [codKnown] false: that document could not be read (e.g. offline). A
  /// missing document is an answer (default shipping, COD off); an
  /// unreadable one is not, so the quote is not placeable ([feesKnown]).
  factory CheckoutQuote.fromDocuments(
    double subtotal, {
    Map<String, dynamic> ? storeSettings,
    Map<String, dynamic> ? cod,
    bool storeKnown = true,
    bool codKnown = true,
  }) {
    var settings = cod?['settings'];
    var max = settings is Map ? settings['maxOrderValue'] : null;
    var freeAbove = storeSettings?['freeShippingAbove'];
    return CheckoutQuote(
      subtotal: subtotal,
      fees: OrderFees(
        shippingFee: OrderFees.shippingFor(subtotal, storeSettings),
        codCharge: OrderFees.codChargeFrom(cod),
      ),
      codEnabled: !codKnown || (cod?['allowed'] == true && cod?['enabled'] == true),
      maxOrderValue: max is num && max.isFinite && max > 0 ? max.toDouble() : null,
      freeShippingAbove: freeAbove is num && freeAbove.isFinite && freeAbove >= 0 ? freeAbove.toDouble() : null,
      feesKnown: storeKnown && codKnown,
    );
  }

  double get total => fees.grandTotal(subtotal);

  bool get overCodLimit => maxOrderValue != null && subtotal > maxOrderValue!;

  /// Why Place Order is disabled, or null when the order can be placed.
  String ? get blockedReason {
    if (!feesKnown) return feesUnavailable;
    if (!codEnabled) return notAcceptingOrders;
    if (overCodLimit) return 'Cash on Delivery is available up to ${PriceFormat.rupees(maxOrderValue!)}';
    return null;
  }

  bool get canPlaceOrder => blockedReason == null;

  /// "Free shipping applied" / "Add ₹X more for free shipping", or null
  /// when the store has no free-shipping threshold.
  String ? get freeShippingNote {
    var threshold = freeShippingAbove;
    if (threshold == null) return null;
    if (subtotal >= threshold) return 'Free shipping applied (orders of ${PriceFormat.rupees(threshold)} or more)';
    return 'Add ${PriceFormat.rupees(threshold - subtotal)} more for free shipping';
  }
}
