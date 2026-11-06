import 'dart:convert';

import 'package:babli_fashion/data/admin/repository/admin_banner_repository_impl.dart';
import 'package:babli_fashion/data/admin/source/cloudinary_uploader.dart';
import 'package:babli_fashion/data/banner/models/banner_model.dart';
import 'package:babli_fashion/data/banner/repository/banner_repository_impl.dart';
import 'package:babli_fashion/domain/admin/entities/banner_draft.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_storage_mocks/firebase_storage_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/admin_test_support.dart';

BannerDraft draft({
  String ? bannerId,
  String title = 'Summer Collection',
  String subtitle = 'Up to 50% off',
  String buttonText = 'Shop Now',
  String image = 'https://example.com/summer.jpg',
  String categoryId = 'men',
  bool active = true,
  int order = 0,
}) {
  return BannerDraft(
    bannerId: bannerId,
    title: title,
    subtitle: subtitle,
    buttonText: buttonText,
    image: image,
    categoryId: categoryId,
    active: active,
    order: order,
  );
}

void main() {
  late FakeFirebaseFirestore firestore;
  late AdminBannerRepositoryImpl repository;

  CollectionReference<Map<String, dynamic>> banners() => firestore.collection('Businesses/babli/Banners');

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repository = AdminBannerRepositoryImpl(
      firestore: firestore,
      auth: signedInAdmin(),
      storage: MockFirebaseStorage(),
      imageHost: const CloudinaryUploader.disabled(),
    );
  });

  group('validator', () {
    test('needs an https image; text is optional but a subtitle needs a title', () {
      expect(BannerDraftValidator.validate(draft()), isEmpty);
      expect(BannerDraftValidator.validate(draft(title: '', subtitle: '', buttonText: '')), isEmpty);
      expect(BannerDraftValidator.validate(draft(image: '')).keys, [BannerDraftValidator.fieldImage]);
      expect(BannerDraftValidator.validate(draft(image: 'http://example.com/a.jpg')).keys, [BannerDraftValidator.fieldImage]);
      expect(BannerDraftValidator.validate(draft(title: '', subtitle: 'Up to 50% off')).keys, [BannerDraftValidator.fieldSubtitle]);
      expect(BannerDraftValidator.validate(draft(title: 'x' * 61)).keys, [BannerDraftValidator.fieldTitle]);
      expect(BannerDraftValidator.validate(draft(buttonText: 'x' * 25)).keys, [BannerDraftValidator.fieldButtonText]);
      expect(BannerDraftValidator.validate(draft(order: 1000)).keys, [BannerDraftValidator.fieldOrder]);
    });
  });

  group('admin repository', () {
    test('creates a banner with the admin stamp and createdAt, then edits it', () async {
      var created = valueOf(await repository.saveBanner(draft(title: '  Summer Collection ')));
      expect(created.title, 'Summer Collection');
      var raw = (await banners().doc(created.bannerId).get()).data()!;
      expect(raw['bannerId'], created.bannerId);
      expect(raw['title'], 'Summer Collection');
      expect(raw['image'], 'https://example.com/summer.jpg');
      expect(raw['active'], isTrue);
      expect(raw['order'], 0);
      expect(raw['updatedBy'], adminUid);
      expect(raw.containsKey('createdAt'), isTrue);
      expect(raw.containsKey('updatedAt'), isTrue);

      var edited = valueOf(await repository.saveBanner(draft(bannerId: created.bannerId, title: 'Winter Sale', order: 3)));
      expect(edited.bannerId, created.bannerId);
      raw = (await banners().doc(created.bannerId).get()).data()!;
      expect(raw['title'], 'Winter Sale');
      expect(raw['order'], 3);
      expect(raw.containsKey('createdAt'), isTrue);
      expect((await banners().get()).docs, hasLength(1));
    });

    test('lists every banner in order, hides and deletes', () async {
      var second = valueOf(await repository.saveBanner(draft(title: 'Second', order: 2)));
      var first = valueOf(await repository.saveBanner(draft(title: 'First', order: 1, active: false)));

      var list = valueOf(await repository.getBanners());
      expect(list.map((b) => b.title), ['First', 'Second']);

      var hidden = valueOf(await repository.setBannerActive(second, false));
      expect(hidden.active, isFalse);
      expect((await banners().doc(second.bannerId).get()).data()!['active'], isFalse);

      expect(valueOf(await repository.deleteBanner(first)), '"First" was deleted.');
      expect((await banners().doc(first.bannerId).get()).exists, isFalse);
    });

    test('refuses invalid drafts and a signed-out admin', () async {
      expect(errorOf(await repository.saveBanner(draft(image: ''))), 'Add a banner image.');
      var signedOutRepository = AdminBannerRepositoryImpl(
        firestore: firestore,
        auth: signedOut(),
        storage: MockFirebaseStorage(),
        imageHost: const CloudinaryUploader.disabled(),
      );
      expect(errorOf(await signedOutRepository.saveBanner(draft())), contains('Sign in again'));
      expect((await banners().get()).docs, isEmpty);
    });

    test('banner images go to Cloudinary when configured', () async {
      var requests = <http.Request>[];
      var cloudRepository = AdminBannerRepositoryImpl(
        firestore: firestore,
        auth: signedInAdmin(),
        storage: MockFirebaseStorage(),
        imageHost: CloudinaryUploader(
          cloudName: 'demo-cloud',
          uploadPreset: 'babli_upload',
          client: MockClient((request) async {
            requests.add(request);
            return http.Response(jsonEncode({'secure_url': 'https://res.cloudinary.com/demo-cloud/image/upload/v1/b.jpg'}), 200);
          }),
        ),
      );
      var url = valueOf(await cloudRepository.uploadBannerImage(bytes: TestImages.jpeg, fileName: 'sale.jpg'));
      expect(url, 'https://res.cloudinary.com/demo-cloud/image/upload/v1/b.jpg');
      expect(latin1.decode(requests.single.bodyBytes), contains('businesses/babli/Banners/Images'));
    });
  });

  group('store', () {
    test('shows only active banners with an https image, in order', () async {
      await banners().doc('a').set({'title': 'Later', 'image': 'https://example.com/a.jpg', 'active': true, 'order': 5});
      await banners().doc('b').set({'title': 'First', 'image': 'https://example.com/b.jpg', 'active': true, 'order': 1});
      await banners().doc('c').set({'title': 'Hidden', 'image': 'https://example.com/c.jpg', 'active': false, 'order': 0});
      await banners().doc('d').set({'title': 'No image', 'image': '', 'active': true, 'order': 0});
      await banners().doc('e').set({'title': 'Plain http', 'image': 'http://example.com/e.jpg', 'active': true, 'order': 0});

      var result = await BannerRepositoryImpl(firestore: firestore).getActiveBanners();
      var shown = result.getOrElse(() => fail('expected banners'));
      expect(shown.map((b) => b.title), ['First', 'Later']);
    });

    test('a document with odd field types reads safely', () {
      var banner = BannerModel.fromMap('x', {
        'title': 42,
        'subtitle': null,
        'buttonText': ['Shop'],
        'image': 'https://example.com/x.jpg',
        'categoryId': 7,
        'active': 'yes',
        'order': 2.0,
      });
      expect(banner.title, '');
      expect(banner.subtitle, '');
      expect(banner.buttonText, '');
      expect(banner.categoryId, '');
      expect(banner.active, isFalse);
      expect(banner.order, 2);
      expect(banner.hasText, isFalse);
    });

    test('sorting puts lower positions first', () {
      BannerEntity b(String id, int order) => BannerEntity(
        bannerId: id, title: id, subtitle: '', buttonText: '', image: 'https://x', categoryId: '', active: true, order: order);
      var list = [b('c', 2), b('a', 0), b('b', 1)]..sort(BannerEntity.compare);
      expect(list.map((x) => x.bannerId), ['a', 'b', 'c']);
    });
  });
}
