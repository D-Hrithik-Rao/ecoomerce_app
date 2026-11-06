import '../../../domain/order/entities/product_ordered.dart';

class CartHelper {

  static const double shippingCost = 99;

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