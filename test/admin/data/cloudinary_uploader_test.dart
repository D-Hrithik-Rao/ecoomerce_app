import 'dart:convert';

import 'package:babli_fashion/data/admin/helpers/admin_errors.dart';
import 'package:babli_fashion/data/admin/repository/admin_product_repository_impl.dart';
import 'package:babli_fashion/data/admin/source/cloudinary_uploader.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_storage_mocks/firebase_storage_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/admin_test_support.dart';

void main() {
  late List<http.Request> requests;

  CloudinaryUploader uploader(http.Response Function(http.Request request) respond) {
    return CloudinaryUploader(
      cloudName: 'demo-cloud',
      uploadPreset: 'babli_unsigned',
      client: MockClient((request) async {
        requests.add(request);
        return respond(request);
      }),
    );
  }

  http.Response json(int status, Object body) => http.Response(jsonEncode(body), status);

  setUp(() => requests = []);

  test('configured only with both values', () {
    expect(const CloudinaryUploader.disabled().isConfigured, isFalse);
    expect(const CloudinaryUploader(cloudName: 'x', uploadPreset: '').isConfigured, isFalse);
    expect(const CloudinaryUploader(cloudName: 'x', uploadPreset: 'y').isConfigured, isTrue);
  });

  test('product photos go to Cloudinary when configured, not to Firebase Storage', () async {
    var storage = MockFirebaseStorage();
    var repository = AdminProductRepositoryImpl(
      firestore: FakeFirebaseFirestore(),
      auth: signedInAdmin(),
      storage: storage,
      imageHost: uploader((_) => json(200, {'secure_url': 'https://res.cloudinary.com/demo-cloud/image/upload/v1/a.jpg'})),
    );

    var url = valueOf(await repository.uploadProductImage(productId: 'p1', bytes: TestImages.jpeg, fileName: 'My Photo.JPG'));

    expect(url, 'https://res.cloudinary.com/demo-cloud/image/upload/v1/a.jpg');
    expect(storage.storedDataMap.keys, isEmpty);
    var request = requests.single;
    expect(request.url.toString(), 'https://api.cloudinary.com/v1_1/demo-cloud/image/upload');
    var body = latin1.decode(request.bodyBytes);
    expect(body, contains('name="upload_preset"'));
    expect(body, contains('babli_unsigned'));
    expect(body, contains('businesses/babli/Products/Images/p1'));
    expect(body, isNot(contains('Businesses/babli')));
  });

  test('category photos use the categories folder', () async {
    var repository = AdminProductRepositoryImpl(
      firestore: FakeFirebaseFirestore(),
      auth: signedInAdmin(),
      storage: MockFirebaseStorage(),
      imageHost: uploader((_) => json(200, {'secure_url': 'https://res.cloudinary.com/demo-cloud/image/upload/v1/c.png'})),
    );
    valueOf(await repository.uploadCategoryImage(bytes: TestImages.png, fileName: 'kids.png'));
    expect(latin1.decode(requests.single.bodyBytes), contains('businesses/babli/Categories/Images'));
  });

  test('local checks still run first: nothing is sent for a bad file', () async {
    var repository = AdminProductRepositoryImpl(
      firestore: FakeFirebaseFirestore(),
      auth: signedInAdmin(),
      storage: MockFirebaseStorage(),
      imageHost: uploader((_) => json(200, {'secure_url': 'https://x'})),
    );
    expect(errorOf(await repository.uploadProductImage(productId: 'p1', bytes: TestImages.svg, fileName: 'logo.svg')),
      AdminErrorMessages.unsupportedImage);
    expect(requests, isEmpty);
  });

  test('errors become clear messages', () async {
    Future<String> failWith(http.Response response) async {
      var repository = AdminProductRepositoryImpl(
        firestore: FakeFirebaseFirestore(),
        auth: signedInAdmin(),
        storage: MockFirebaseStorage(),
        imageHost: uploader((_) => response),
      );
      return errorOf(await repository.uploadProductImage(productId: 'p1', bytes: TestImages.jpeg, fileName: 'a.jpg'));
    }

    expect(await failWith(json(400, {'error': {'message': 'Upload preset not found'}})), CloudinaryUploader.notSetUp);
    expect(await failWith(json(401, {'error': {'message': 'Invalid cloud_name demo-cloud'}})), CloudinaryUploader.notSetUp);
    expect(await failWith(json(400, {'error': {'message': 'Invalid image file'}})), AdminErrorMessages.unsupportedImage);
    expect(await failWith(json(500, {'error': {'message': 'boom'}})), AdminErrorMessages.uploadFailed);
    expect(await failWith(json(200, {'no_url': true})), AdminErrorMessages.uploadFailed);
  });

  test('no connection gives a connection message', () async {
    var repository = AdminProductRepositoryImpl(
      firestore: FakeFirebaseFirestore(),
      auth: signedInAdmin(),
      storage: MockFirebaseStorage(),
      imageHost: CloudinaryUploader(
        cloudName: 'demo-cloud',
        uploadPreset: 'babli_unsigned',
        client: MockClient((_) async => throw http.ClientException('Failed host lookup')),
      ),
    );
    expect(errorOf(await repository.uploadProductImage(productId: 'p1', bytes: TestImages.jpeg, fileName: 'a.jpg')),
      CloudinaryUploader.notReachable);
  });
}
