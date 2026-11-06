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

/// The customer data sources read and write the business paths
/// (`Businesses/babli/...`) through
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

  test('categories, products and banners come from the business collections', () async {
    await db.doc('Businesses/babli/Categories/men').set({'categoryId': 'men', 'title': 'Men', 'image': ''});
    await db.doc('Businesses/babli/Products/p1').set({'productId': 'p1', 'title': 'Tee', 'salesNumber': 30, 'categoryId': 'men'});
    await db.doc('Businesses/babli/Banners/b1').set({'title': 'Sale', 'image': 'https://x/y.png', 'active': true, 'order': 0});

    var categories = await CategoryFirebaseServiceImpl(firestore: db).getCategories();
    expect(categories.getOrElse(() => []), hasLength(1));

    var products = ProductFirebaseServiceImpl(firestore: db, auth: auth);
    expect((await products.getTopSelling()).getOrElse(() => []), hasLength(1));
    expect((await products.getProductsByCategoryId('men')).getOrElse(() => []), hasLength(1));

    var banners = await BannerRepositoryImpl(firestore: db).getActiveBanners();
    expect(banners.getOrElse(() => []), hasLength(1));
  });

  test('favorites live under Businesses/babli/Users/{uid}/Favorites', () async {
    var products = ProductFirebaseServiceImpl(firestore: db, auth: auth);
    var product = SampleData.products.first;
    expect((await products.addOrRemoveFavoriteProduct(product)).getOrElse(() => null), isTrue);
    expect((await db.collection('Businesses/babli/Users/$uid/Favorites').get()).docs, hasLength(1));
    expect(await products.isFavorite(product.productId), isTrue);
  });

  test('the cart lives under the business user; My Orders queries the business orders by userId', () async {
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
    var cart = await db.collection('Businesses/babli/Users/$uid/Cart').get();
    expect(cart.docs, hasLength(1));

    expect(await orders.removeCartProduct(cart.docs.first.id), isA<Object>());
    expect((await db.collection('Businesses/babli/Users/$uid/Cart').get()).docs, isEmpty);

    await db.collection('Businesses/babli/Orders').add({'code': 'A1', 'userId': uid});
    await db.collection('Businesses/babli/Orders').add({'code': 'B2', 'userId': 'someone-else'});
    // Legacy and other-business orders are never listed.
    await db.collection('Users/$uid/Orders').add({'code': 'OLD', 'userId': uid});
    await db.collection('Businesses/acme/Orders').add({'code': 'ACME', 'userId': uid});
    var listed = (await orders.getOrders()).getOrElse(() => []) as List;
    expect(listed.single['orderId'], isNotEmpty);
    expect(listed.single['code'], 'A1');
  });

  test('signed out: cart reads fail as before', () async {
    var orders = OrderFirebaseServiceImpl(firestore: db, auth: MockFirebaseAuth());
    expect((await orders.getCartProducts()).isLeft(), isTrue);
  });

  test('profile and account status come from Businesses/babli/Users/{uid}', () async {
    await db.doc('Businesses/babli/Users/$uid').set({'firstName': 'Asha', 'accountStatus': 'restricted'});
    var service = AuthFirebaseServiceImpl(firestore: db, auth: auth);
    var user = (await service.getUser()).getOrElse(() => null) as Map?;
    expect(user?['firstName'], 'Asha');
    expect((await service.getAccountStatus()).value, 'restricted');
  });
}
