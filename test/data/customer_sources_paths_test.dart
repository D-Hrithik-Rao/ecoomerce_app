import 'package:babli_fashion/data/auth/source/auth_firebase_service.dart';
import 'package:babli_fashion/data/banner/repository/banner_repository_impl.dart';
import 'package:babli_fashion/data/category/source/category_firebase_service.dart';
import 'package:babli_fashion/data/order/models/add_to_cart_req.dart';
import 'package:babli_fashion/data/order/source/order_firebase_service.dart';
import 'package:babli_fashion/data/product/source/product_firebase_service.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/sample_data.dart';

/// The customer data sources read and write today's legacy paths through
/// FirestorePaths (injected Firestore and Auth, default paths).
void main() {
  const uid = 'u1';
  late FakeFirebaseFirestore db;
  late MockFirebaseAuth auth;

  setUp(() {
    db = FakeFirebaseFirestore();
    auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid, email: 'u1@babli.test'));
  });

  test('creating the services never touches Firebase', () {
    expect(AuthFirebaseServiceImpl.new, returnsNormally);
    expect(CategoryFirebaseServiceImpl.new, returnsNormally);
    expect(ProductFirebaseServiceImpl.new, returnsNormally);
    expect(OrderFirebaseServiceImpl.new, returnsNormally);
    expect(BannerRepositoryImpl.new, returnsNormally);
  });

  test('categories, products and banners come from the root collections', () async {
    await db.doc('Categories/men').set({'categoryId': 'men', 'title': 'Men', 'image': ''});
    await db.doc('Products/p1').set({'productId': 'p1', 'title': 'Tee', 'salesNumber': 30, 'categoryId': 'men'});
    await db.doc('Banners/b1').set({'title': 'Sale', 'image': 'https://x/y.png', 'active': true, 'order': 0});

    var categories = await CategoryFirebaseServiceImpl(firestore: db).getCategories();
    expect(categories.getOrElse(() => []), hasLength(1));

    var products = ProductFirebaseServiceImpl(firestore: db, auth: auth);
    expect((await products.getTopSelling()).getOrElse(() => []), hasLength(1));
    expect((await products.getProductsByCategoryId('men')).getOrElse(() => []), hasLength(1));

    var banners = await BannerRepositoryImpl(firestore: db).getActiveBanners();
    expect(banners.getOrElse(() => []), hasLength(1));
  });

  test('favorites live under Users/{uid}/Favorites', () async {
    var products = ProductFirebaseServiceImpl(firestore: db, auth: auth);
    var product = SampleData.products.first;
    expect((await products.addOrRemoveFavoriteProduct(product)).getOrElse(() => null), isTrue);
    expect((await db.collection('Users/$uid/Favorites').get()).docs, hasLength(1));
    expect(await products.isFavorite(product.productId), isTrue);
  });

  test('cart and orders live under Users/{uid}', () async {
    var orders = OrderFirebaseServiceImpl(firestore: db, auth: auth);
    var added = await orders.addToCart(AddToCartReq(
      productId: 'p1',
      productTitle: 'Tee',
      productQuantity: 1,
      productColor: 'Black',
      productSize: 'M',
      productPrice: 100,
      totalPrice: 100,
      productImage: '',
      createdDate: DateTime(2026, 11, 6).toString(),
    ));
    expect(added.isRight(), isTrue);
    var cart = await db.collection('Users/$uid/Cart').get();
    expect(cart.docs, hasLength(1));

    expect(await orders.removeCartProduct(cart.docs.first.id), isA<Object>());
    expect((await db.collection('Users/$uid/Cart').get()).docs, isEmpty);

    await db.collection('Users/$uid/Orders').add({'code': 'A1'});
    var listed = (await orders.getOrders()).getOrElse(() => []) as List;
    expect(listed.single['orderId'], isNotEmpty);
  });

  test('signed out: cart reads fail as before', () async {
    var orders = OrderFirebaseServiceImpl(firestore: db, auth: MockFirebaseAuth());
    expect((await orders.getCartProducts()).isLeft(), isTrue);
  });

  test('profile and account status come from Users/{uid}', () async {
    await db.doc('Users/$uid').set({'firstName': 'Asha', 'accountStatus': 'restricted'});
    var service = AuthFirebaseServiceImpl(firestore: db, auth: auth);
    var user = (await service.getUser()).getOrElse(() => null) as Map?;
    expect(user?['firstName'], 'Asha');
    expect((await service.getAccountStatus()).value, 'restricted');
  });
}
