import '../../../domain/order/entities/product_ordered.dart';

class CartHelper {

  /// Item subtotal of the cart lines. Shipping and the COD charge come from
  /// the store's settings (CheckoutQuote), never from a constant.
  static double calculateCartSubtotal(List<ProductOrderedEntity> products) {
    double subtotalPrice = 0;
    for(var item in products) {
      subtotalPrice = subtotalPrice + item.totalPrice;
    }
    return subtotalPrice;
  }
}
