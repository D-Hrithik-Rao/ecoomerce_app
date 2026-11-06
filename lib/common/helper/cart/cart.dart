import '../../../domain/order/order_fees.dart';
import '../../../domain/order/entities/product_ordered.dart';

class CartHelper {

  /// Flat rate shown at checkout until the COD checkout (Stage 5) shows the
  /// store's fee; the order stores the fee from Settings/store.
  static const double shippingCost = OrderFees.defaultShippingFee;

  static double calculateCartSubtotal(List<ProductOrderedEntity> products) {
    double subtotalPrice = 0;
    for(var item in products) {
      subtotalPrice = subtotalPrice + item.totalPrice;
    }
    return subtotalPrice;
  }

  static double calculateCartTotal(List<ProductOrderedEntity> products) {
    return calculateCartSubtotal(products) + shippingCost;
  }
}