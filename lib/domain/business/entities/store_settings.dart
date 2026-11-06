import '../../order/order_fees.dart';

/// `Businesses/{bid}/Settings/store`: the shipping fee shoppers pay and the
/// store's contact details.
class StoreSettingsEntity {
  final double shippingFee;

  /// Orders whose item subtotal reaches this ship free; null: never.
  final double ? freeShippingAbove;
  final String contactEmail;
  final String contactPhone;

  const StoreSettingsEntity({
    this.shippingFee = OrderFees.defaultShippingFee,
    this.freeShippingAbove,
    this.contactEmail = '',
    this.contactPhone = '',
  });

  factory StoreSettingsEntity.fromMap(Map<String, dynamic> ? data) {
    var freeAbove = data?['freeShippingAbove'];
    String text(String key) => data?[key] is String ? (data![key] as String) : '';
    return StoreSettingsEntity(
      shippingFee: OrderFees.feeOrNull(data?['shippingFee']) ?? OrderFees.defaultShippingFee,
      freeShippingAbove: freeAbove is num && freeAbove.isFinite && freeAbove >= 0 ? freeAbove.toDouble() : null,
      contactEmail: text('contactEmail'),
      contactPhone: text('contactPhone'),
    );
  }
}
