import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/admin/entities/dashboard_stats.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/domain/auth/entity/user.dart';
import 'package:babli_fashion/domain/business/entities/amc.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/order/entities/order.dart';
import 'package:babli_fashion/domain/order/entities/order_stage.dart';
import 'package:babli_fashion/domain/order/entities/product_ordered.dart';
import 'package:babli_fashion/domain/order/order_stage_flow.dart';
import 'package:babli_fashion/domain/product/entities/color.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// Deterministic sample data for widget tests and screenshots. Image URLs are
/// served by FakeImageHttpOverrides, never fetched from the network.
class SampleData {
  static String image(String seed) => 'https://picsum.photos/seed/$seed/600/600';

  static final created = DateTime(2026, 10, 12, 14, 30);

  static final categories = [
    CategoryEntity(title: 'Men', categoryId: 'men', image: image('men')),
    CategoryEntity(title: 'Women', categoryId: 'women', image: image('women')),
    CategoryEntity(title: 'Shoes', categoryId: 'shoes', image: image('shoes')),
    CategoryEntity(title: 'Bags', categoryId: 'bags', image: image('bags')),
  ];

  /// Home banners: one with text that opens "Men", one image-only, and a
  /// hidden one (customers never see it).
  static final banners = [
    BannerEntity(
      bannerId: 'b1',
      title: 'Summer Collection',
      subtitle: 'Up to 50% off on new arrivals',
      buttonText: 'Shop Now',
      image: image('banner-summer'),
      categoryId: 'men',
      active: true,
      order: 0,
    ),
    BannerEntity(
      bannerId: 'b2',
      title: '',
      subtitle: '',
      buttonText: '',
      image: image('banner-artwork'),
      categoryId: '',
      active: true,
      order: 1,
    ),
    BannerEntity(
      bannerId: 'b3',
      title: 'Winter Sale',
      subtitle: '',
      buttonText: 'Shop Now',
      image: image('banner-winter'),
      categoryId: 'women',
      active: false,
      order: 2,
    ),
  ];

  static final colors = [
    ProductColorEntity(title: 'Black', rgb: [0, 0, 0]),
    ProductColorEntity(title: 'White', rgb: [255, 255, 255]),
    ProductColorEntity(title: 'Blue', rgb: [33, 97, 190]),
  ];

  static ProductEntity product(
    String id,
    String title,
    String categoryId,
    num price, {
    num discountedPrice = 0,
    int salesNumber = 25,
    int gender = 1,
    int ? stock,
    bool archived = false,
    String description = '',
    String sku = '',
  }) {
    return ProductEntity(
      categoryId: categoryId,
      colors: colors,
      createdDate: Timestamp.fromDate(created),
      discountedPrice: discountedPrice,
      gender: gender,
      images: [image('${id}a'), image('${id}b')],
      price: price,
      sizes: const ['S', 'M', 'L', 'XL'],
      productId: id,
      salesNumber: salesNumber,
      title: title,
      stock: stock,
      archived: archived,
      description: description,
      sku: sku,
    );
  }

  /// p4 (Knit Sweater) has no SKU, like products created before SKUs existed.
  static final products = [
    product('p1', 'Classic T-Shirt', 'men', 999.0, discountedPrice: 699.0, salesNumber: 45, stock: 24,
      description: 'Soft cotton crew-neck tee with a relaxed fit.', sku: 'BF-TSHIRT-001'),
    product('p2', 'Denim Jacket', 'men', 3499.0, salesNumber: 25, stock: 3, sku: 'BF-JACKET-002'),
    product('p3', 'Summer Dress', 'women', 2199.0, discountedPrice: 1599.0, salesNumber: 60, gender: 2, stock: 0,
      sku: 'BF-DRESS-003'),
    product('p4', 'Knit Sweater', 'women', 2799.0, salesNumber: 12, gender: 2),
    product('p5', 'Running Sneakers', 'shoes', 4999.0, discountedPrice: 3299.0, salesNumber: 80, stock: 12,
      sku: 'BF-SNEAKER-005'),
    product('p6', 'Leather Tote', 'bags', 5499.0, salesNumber: 30, gender: 2, stock: 7, archived: true,
      sku: 'BF-TOTE-006'),
  ];

  /// The sample product without an SKU.
  static ProductEntity get legacyProduct => products[3];

  static final user = UserEntity(
    userId: 'u-asha',
    firstName: 'Asha',
    lastName: 'Verma',
    email: 'asha@example.com',
    image: '',
    gender: 2,
  );

  static ProductOrderedEntity line(String id, ProductEntity p, int quantity, {String color = 'Black', String size = 'M'}) {
    var unit = (p.discountedPrice != 0 ? p.discountedPrice : p.price).toDouble();
    return ProductOrderedEntity(
      productId: p.productId,
      productTitle: p.title,
      productQuantity: quantity,
      productColor: color,
      productSize: size,
      productPrice: p.price.toDouble(),
      totalPrice: unit * quantity,
      productImage: p.images.first,
      createdDate: created.toString(),
      id: id,
    );
  }

  static final cart = [
    line('c1', products[0], 2),
    line('c2', products[4], 1, color: 'Blue', size: 'L'),
  ];

  static OrderEntity customerOrder(String code, OrderStage stage) {
    var createdAt = Timestamp.fromDate(created);
    var timeline = stage == OrderStage.placed
      ? OrderStageFlow.initialTimeline(createdAt)
      : OrderStageFlow.timelineFor(stage,
          current: OrderStageFlow.initialTimeline(createdAt),
          now: Timestamp.fromDate(created.add(const Duration(days: 1))),
          createdAt: createdAt);
    var items = [line('o1', products[0], 2), line('o2', products[2], 1, size: 'S')];
    return OrderEntity(
      products: items,
      createdDate: created.toString(),
      shippingAddress: '21 MG Road, Indiranagar, Bengaluru 560038',
      itemCount: items.length,
      totalPrice: items.fold(0.0, (total, item) => total + item.totalPrice),
      code: code,
      orderStatus: timeline,
    );
  }

  static final customerOrders = [
    customerOrder('8F2K1QZ0', OrderStage.shipped),
    customerOrder('3XQ7LM2A', OrderStage.placed),
  ];

  // ------------------------------------------------------------------ admin

  static const adminUid = 'u-admin';

  static final adminUsers = [
    const AdminUserEntity(userId: adminUid, firstName: 'Store', lastName: 'Admin', email: 'admin@babli.test', gender: 1, isAdmin: true),
    const AdminUserEntity(userId: 'u-asha', firstName: 'Asha', lastName: 'Verma', email: 'asha@example.com', gender: 2, age: '25-34'),
    const AdminUserEntity(userId: 'u-rahul', firstName: 'Rahul', lastName: 'Mehta', email: 'rahul@example.com', gender: 1, age: '18-24',
      accountStatus: AccountStatus.restricted),
    const AdminUserEntity(userId: 'u-neha', firstName: 'Neha', lastName: 'Kapoor', email: 'neha@example.com', gender: 2,
      accountStatus: AccountStatus.disabled),
  ];

  static AdminOrderEntity adminOrder(String id, String userId, OrderStage stage, {
    String ? customerName,
    String ? customerEmail,
    int daysAgo = 0,
    bool mismatch = false,
    String ? cancelReason,
  }) {
    var createdDate = created.subtract(Duration(days: daysAgo));
    var createdAt = Timestamp.fromDate(createdDate);
    var items = [line('$id-1', products[0], 2), line('$id-2', products[4], 1, color: 'Blue', size: 'L')];
    var subtotal = items.fold(0.0, (total, item) => total + item.totalPrice);
    return AdminOrderEntity(
      orderId: id,
      userId: userId,
      code: OrderStageFlow.codeFromOrderId(id),
      stage: stage,
      hasStoredStatus: stage != OrderStage.placed,
      createdDate: createdDate.toString(),
      createdAt: createdDate,
      updatedAt: stage == OrderStage.placed ? null : createdDate.add(const Duration(hours: 5)),
      shippingAddress: '21 MG Road, Indiranagar, Bengaluru 560038',
      itemCount: items.length,
      recordedTotal: mismatch ? subtotal - 500 : subtotal,
      products: items,
      timeline: stage == OrderStage.placed
        ? OrderStageFlow.initialTimeline(createdAt)
        : OrderStageFlow.timelineFor(stage,
            current: OrderStageFlow.initialTimeline(createdAt),
            now: Timestamp.fromDate(createdDate.add(const Duration(hours: 5))),
            createdAt: createdAt),
      cancelReason: cancelReason,
      customerName: customerName,
      customerEmail: customerEmail,
    );
  }

  static final adminOrders = [
    adminOrder('aZ81kQ2mP0xLr7', 'u-asha', OrderStage.placed, customerName: 'Asha Verma', customerEmail: 'asha@example.com'),
    adminOrder('Bq39sT1vN6yHc2', 'u-rahul', OrderStage.confirmed, customerName: 'Rahul Mehta', customerEmail: 'rahul@example.com', daysAgo: 1),
    adminOrder('Cx72pR8wE4uJd9', 'u-asha', OrderStage.shipped, customerName: 'Asha Verma', customerEmail: 'asha@example.com', daysAgo: 2, mismatch: true),
    adminOrder('Dm55gH3jK9tLq1', 'u-neha', OrderStage.delivered, customerName: 'Neha Kapoor', customerEmail: 'neha@example.com', daysAgo: 5),
    adminOrder('Ew18fV6bN2rTs4', 'u-gone', OrderStage.cancelled, daysAgo: 8, cancelReason: 'Customer requested cancellation'),
  ];

  static DashboardStatsEntity dashboardStats() {
    var byStage = <OrderStage, int>{};
    for (var order in adminOrders) {
      byStage[order.stage] = (byStage[order.stage] ?? 0) + 1;
    }
    double sumFor(bool Function(OrderStage stage) test) => adminOrders
      .where((order) => test(order.stage))
      .fold(0.0, (total, order) => total + order.recordedTotal);
    return DashboardStatsEntity(
      totalUsers: adminUsers.length,
      totalProducts: products.length,
      archivedProducts: products.where((p) => p.archived).length,
      totalOrders: adminOrders.length,
      ordersByStage: byStage,
      openOrderValue: sumFor((stage) => stage.isOpen),
      deliveredOrderValue: sumFor((stage) => stage == OrderStage.delivered),
      recentOrders: adminOrders.take(5).toList(),
      recentProducts: products.take(5).toList(),
      lowStockProducts: products.where((p) => p.stock != null && p.stock! <= 5).length,
      outOfStockProducts: products.where((p) => p.stock == 0).length,
      generatedAt: created,
    );
  }

  static const ageOptions = ['18-24', '25-34', '35-44', '45+'];

  /// AMC of the sample store: a paid current period ending 30 Sep 2027 and
  /// the payment that settled it.
  static final amcOverview = AmcOverview(
    currentPeriodId: 'p2026',
    endDate: '2027-09-30',
    paymentStatus: 'paid',
    periods: const [
      AmcPeriodEntity(periodId: 'p2026', startDate: '2026-10-01', endDate: '2027-09-30',
        amount: 12000, paidAmount: 12000, paymentStatus: 'paid'),
    ],
    payments: [
      AmcPaymentEntity(paymentId: 'pay1', periodId: 'p2026', amount: 12000, mode: 'upi',
        reference: 'UPI-4411', receivedAt: DateTime(2026, 10, 3), receiptNo: 'AMC/26-27/0001'),
    ],
  );
}
