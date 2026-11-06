import 'package:babli_fashion/data/order/models/order.dart';
import 'package:babli_fashion/data/order/models/order_status.dart';
import 'package:babli_fashion/data/order/models/product_ordered.dart';
import 'package:babli_fashion/domain/order/entities/order_status.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final placedAt = DateTime(2026, 10, 3, 18, 45, 12);

  Map<String, dynamic> line({Object ? price = 999.0, Object ? total = 1998.0, Object ? quantity = 2}) {
    return {
      'productId': 'p1',
      'productTitle': 'Classic T-Shirt',
      'productQuantity': quantity,
      'productColor': 'Black',
      'productSize': 'M',
      'productPrice': price,
      'totalPrice': total,
      'productImage': 'https://picsum.photos/seed/p1a/600/600',
      'createdDate': placedAt.toString(),
      'id': 'cart-1',
    };
  }

  /// Exactly the five keys checkout writes.
  Map<String, dynamic> checkout() {
    return {
      'products': [line()],
      'createdDate': placedAt.toString(),
      'itemCount': 1,
      'totalPrice': 1998.0,
      'shippingAddress': '12 MG Road, Pune',
    };
  }

  test('an order written at checkout gets a fallback code and timeline', () {
    var order = OrderModel.fromMap({...checkout(), 'orderId': 'xYz12345abc'});

    expect(order.code, 'XYZ12345');
    expect(order.orderStatus.map((e) => e.title), ['Order Placed', 'Order Confirmed', 'Shipped', 'Delivered']);
    expect(order.orderStatus.map((e) => e.done), [true, false, false, false]);
    expect(order.orderStatus.first.createdDate, Timestamp.fromDate(placedAt));
    expect(order.totalPrice, 1998.0);
    expect(order.itemCount, 1);
    expect(order.products.single.productQuantity, 2);

    var entity = order.toEntity();
    expect(entity.code, 'XYZ12345');
    expect(entity.orderStatus, hasLength(4));
    expect(entity.products.single.totalPrice, 1998.0);
  });

  test('stored code and timeline are used when present', () {
    var order = OrderModel.fromMap({
      ...checkout(),
      'orderId': 'xYz12345abc',
      'code': 'BABLI-01',
      'orderStatus': [
        {'title': 'Order Placed', 'done': true, 'createdDate': Timestamp.fromDate(placedAt)},
        {'title': 'Order Confirmed', 'done': true, 'createdDate': Timestamp.fromDate(DateTime(2026, 10, 4))},
        // A step without a date still parses.
        {'title': 'Shipped', 'done': false},
      ],
    });

    expect(order.code, 'BABLI-01');
    expect(order.orderStatus.map((e) => e.done), [true, true, false]);
    expect(order.orderStatus[2].createdDate, isA<Timestamp>());
  });

  test('whole numbers stored as ints and doubles both parse', () {
    var order = OrderModel.fromMap({
      ...checkout(),
      'products': [line(price: 999, total: 1998, quantity: 2.0)],
      'totalPrice': 1998,
      'itemCount': 1.0,
    });

    expect(order.totalPrice, 1998.0);
    expect(order.itemCount, 1);
    expect(order.products.single.productPrice, 999.0);
    expect(order.products.single.totalPrice, 1998.0);
    expect(order.products.single.productQuantity, 2);
  });

  test('missing fields fall back instead of throwing', () {
    var order = OrderModel.fromMap({'products': [<String, dynamic>{}]});

    expect(order.code, 'N/A');
    expect(order.createdDate, '');
    expect(order.shippingAddress, '');
    expect(order.totalPrice, 0);
    expect(order.itemCount, 1);
    expect(order.orderStatus, hasLength(4));
    var item = order.products.single;
    expect(item.productTitle, '');
    expect(item.productQuantity, 0);
    expect(item.productPrice, 0);

    var empty = OrderModel.fromMap(const {});
    expect(empty.products, isEmpty);
    expect(empty.itemCount, 0);
    expect(empty.code, 'N/A');
  });

  test('order status models convert both ways', () {
    var date = Timestamp.fromDate(placedAt);
    var model = OrderStatusModel.fromMap({'title': 'Shipped', 'done': 'yes', 'createdDate': date});
    expect(model.done, isFalse);
    expect(model.toMap(), {'title': 'Shipped', 'done': false, 'createdDate': date});

    var entity = OrderStatusEntity(title: 'Delivered', done: true, createdDate: date);
    expect(entity.fromEntity().toMap(), {'title': 'Delivered', 'done': true, 'createdDate': date});
  });

  test('order lines convert back to the checkout map', () {
    var item = ProductOrderedModel.fromMap(line());
    expect(item.toEntity().fromEntity().toMap(), line());
  });
}
