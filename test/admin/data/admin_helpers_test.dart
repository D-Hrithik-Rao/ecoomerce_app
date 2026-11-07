import 'dart:async';

import 'package:babli_fashion/admin_service_locator.dart';
import 'package:babli_fashion/data/admin/helpers/admin_errors.dart';
import 'package:babli_fashion/data/admin/helpers/admin_ids.dart';
import 'package:babli_fashion/data/admin/helpers/admin_storage.dart';
import 'package:babli_fashion/data/admin/models/admin_order_model.dart';
import 'package:babli_fashion/data/admin/models/admin_user_model.dart';
import 'package:babli_fashion/data/admin/repository/admin_dashboard_repository_impl.dart';
import 'package:babli_fashion/data/admin/repository/admin_order_repository_impl.dart';
import 'package:babli_fashion/data/admin/repository/admin_product_repository_impl.dart';
import 'package:babli_fashion/data/admin/repository/admin_user_repository_impl.dart';
import 'package:babli_fashion/data/admin/source/admin_functions_gateway.dart';
import 'package:babli_fashion/domain/admin/repository/admin_repositories.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_test_support.dart';

void main() {
  group('AdminErrorMapper', () {
    FirebaseException firestore(String code, [String ? message]) {
      return FirebaseException(plugin: 'cloud_firestore', code: code, message: message);
    }

    FirebaseException storage(String code, [String ? message]) {
      return FirebaseException(plugin: 'firebase_storage', code: code, message: message);
    }

    String map(Object error, {String ? bucket = 'hrecom-cf66a.firebasestorage.app'}) {
      return AdminErrorMapper.message(error, storageBucket: bucket);
    }

    test('Firestore errors', () {
      expect(map(firestore('permission-denied', 'Missing or insufficient permissions.')),
        'Permission denied. The store may have been locked, or this account is no longer an admin. Reopen the app to check your access, or contact your platform provider.');
      expect(map(firestore('unavailable')), "Can't reach Firebase. Check your connection and try again.");
      expect(map(firestore('deadline-exceeded')), AdminErrorMessages.timeout);
      expect(map(firestore('not-found')), AdminErrorMessages.notFound);
      expect(map(firestore('unauthenticated')), 'Your session expired. Sign in again.');
      expect(map(firestore('aborted')), AdminErrorMessages.conflict);
      expect(map(firestore('resource-exhausted')), AdminErrorMessages.quotaExceeded);

      var index = map(firestore('failed-precondition',
        'The query requires an index. You can create it here: https://console.firebase.google.com/project/x/indexes'));
      expect(index, contains('https://console.firebase.google.com/project/x/indexes'));
      expect(map(firestore('failed-precondition')), contains('indexes'));

      expect(map(firestore('internal', 'Backend exploded')), 'Something went wrong: Backend exploded');
      expect(map(firestore('unknown')), AdminErrorMessages.generic);
      // Platform prefixes and upper-case codes are normalized.
      expect(map(firestore('firestore/PERMISSION_DENIED')), AdminErrorMessages.permissionDenied);
    });

    test('Cloud Functions errors', () {
      for (var notDeployed in [
        TestFunctionsException('not-found', 'NOT_FOUND'),
        TestFunctionsException('not-found', 'NOT FOUND'),
        TestFunctionsException('not-found'),
        TestFunctionsException('unimplemented', 'Function not implemented'),
      ]) {
        expect(map(notDeployed),
          AdminErrorMessages.functionsNotDeployed,
          reason: notDeployed.code);
        expect(AdminErrorMapper.isFunctionUnavailable(notDeployed), isTrue, reason: notDeployed.code);
      }

      for (var serverError in [
        TestFunctionsException('not-found', 'No user with that id.'),
        TestFunctionsException('permission-denied', 'Only admins can do this.'),
        TestFunctionsException('failed-precondition', 'You cannot remove the last admin.'),
        TestFunctionsException('invalid-argument', 'status must be active, restricted or disabled.'),
        TestFunctionsException('internal', 'Could not delete the cart.'),
      ]) {
        expect(map(serverError), serverError.message, reason: serverError.code);
        expect(AdminErrorMapper.isFunctionUnavailable(serverError), isFalse, reason: serverError.code);
      }

      expect(map(TestFunctionsException('permission-denied', 'PERMISSION_DENIED')), AdminErrorMessages.permissionDenied);
      expect(map(TestFunctionsException('unauthenticated', 'UNAUTHENTICATED')), AdminErrorMessages.sessionExpired);
      expect(map(TestFunctionsException('deadline-exceeded', 'DEADLINE_EXCEEDED')), AdminErrorMessages.timeout);
      // Network and infrastructure failures are not 'not deployed': they must
      // never trigger the Firestore-only fallback.
      for (var networkError in [
        TestFunctionsException('unavailable', 'UNAVAILABLE'),
        TestFunctionsException('unavailable'),
        TestFunctionsException('internal', 'INTERNAL'),
      ]) {
        expect(AdminErrorMapper.isFunctionUnavailable(networkError), isFalse, reason: networkError.code);
      }
      expect(map(TestFunctionsException('unavailable', 'UNAVAILABLE')), AdminErrorMessages.unavailable);
      expect(map(TestFunctionsException('internal', 'INTERNAL')), AdminErrorMessages.serverFailed);
      expect(AdminErrorMapper.isFunctionUnavailable(firestore('not-found')), isFalse);
      expect(AdminErrorMapper.isFunctionUnavailable(StateError('x')), isFalse);
    });

    test('Storage errors', () {
      expect(map(storage('unauthorized', 'User is not authorized')), AdminErrorMessages.permissionDenied);
      expect(map(storage('storage/unauthorized')), AdminErrorMessages.permissionDenied);
      expect(map(storage('unauthenticated')), AdminErrorMessages.sessionExpired);
      for (var code in ['bucket-not-found', 'project-not-found', 'no-bucket']) {
        expect(map(storage(code)),
          'Firebase Storage is not enabled for this project. Enable it in the Firebase console, or add the image by URL.',
          reason: code);
      }
      expect(map(storage('unknown', 'An unknown error occurred'), bucket: null), AdminErrorMessages.storageNotEnabled);
      expect(map(storage('unknown', 'The bucket does not exist')), AdminErrorMessages.storageNotEnabled);
      expect(map(storage('unknown', 'An unknown error occurred')), AdminErrorMessages.uploadFailed);
      expect(map(storage('canceled')), AdminErrorMessages.uploadCanceled);
      expect(map(storage('retry-limit-exceeded')), AdminErrorMessages.uploadRetryLimit);
      expect(map(storage('quota-exceeded')), AdminErrorMessages.storageQuota);
    });

    test('Auth, parsing and other errors', () {
      expect(map(FirebaseException(plugin: 'firebase_auth', code: 'network-request-failed')), AdminErrorMessages.unavailable);
      expect(map(FirebaseException(plugin: 'firebase_auth', code: 'user-token-expired')), AdminErrorMessages.sessionExpired);
      expect(map(const FormatException('bad date')), AdminErrorMessages.badData);
      expect(map(StateError('field does not exist')), AdminErrorMessages.badData);
      Object captured = 'nothing thrown';
      dynamic notANumber = 'twelve';
      try {
        captured = notANumber as int;
      } catch (error) {
        captured = error;
      }
      expect(captured, isA<TypeError>());
      expect(map(captured), AdminErrorMessages.badData);
      expect(map(TimeoutException('slow')), AdminErrorMessages.timeout);
      expect(map(const AdminDataException('Custom message.')), 'Custom message.');
      expect(map(Exception('boom')), AdminErrorMessages.generic);
    });

    test('guardAdmin returns Right or the mapped Left', () async {
      expect(valueOf(await guardAdmin(() async => 42)), 42);
      expect(errorOf(await guardAdmin<int>(() async => throw firestore('permission-denied'))), AdminErrorMessages.permissionDenied);
      expect(
        errorOf(await guardAdmin<int>(() async => throw storage('unknown'), storageBucket: () => null)),
        AdminErrorMessages.storageNotEnabled,
      );
    });
  });

  group('AdminStorage', () {
    test('detects accepted image types from their signature', () {
      expect(AdminStorage.detectImageType(TestImages.jpeg), 'image/jpeg');
      expect(AdminStorage.detectImageType(TestImages.png), 'image/png');
      expect(AdminStorage.detectImageType(TestImages.gif), 'image/gif');
      expect(AdminStorage.detectImageType(TestImages.webp), 'image/webp');
      expect(AdminStorage.detectImageType(TestImages.heic), isNull);
      expect(AdminStorage.detectImageType(TestImages.svg), isNull);
      expect(AdminStorage.detectImageType(TestImages.unknown), isNull);
    });

    test('content type: the bytes win, then the extension, else refused', () {
      expect(AdminStorage.imageContentType('photo.heic', TestImages.jpeg), 'image/jpeg');
      expect(AdminStorage.imageContentType('photo.PNG', TestImages.unknown), 'image/png');
      expect(AdminStorage.imageContentType('photo.jpeg', TestImages.unknown), 'image/jpeg');
      expect(AdminStorage.imageContentType('photo.jpg', TestImages.unknown), 'image/jpeg');
      expect(AdminStorage.imageContentType('photo.webp', TestImages.unknown), 'image/webp');
      expect(AdminStorage.imageContentType('photo.gif', TestImages.unknown), 'image/gif');
      expect(AdminStorage.imageContentType('photo.heic', TestImages.heic), isNull);
      expect(AdminStorage.imageContentType('logo.svg', TestImages.svg), isNull);
      expect(AdminStorage.imageContentType('noextension', TestImages.unknown), isNull);
    });

    test('safe storage file names', () {
      expect(AdminStorage.storageFileName('My Photo (1).JPG', 'image/jpeg'), 'My_Photo_1.jpg');
      expect(AdminStorage.storageFileName(r'C:\Users\me\Pictures\summer.png', 'image/png'), 'summer.png');
      expect(AdminStorage.storageFileName('/data/scaled_IMG_0042.heic', 'image/jpeg'), 'scaled_IMG_0042.jpg');
      expect(AdminStorage.storageFileName('../../etc/passwd', 'image/gif'), 'passwd.gif');
      expect(AdminStorage.storageFileName('साड़ी.webp', 'image/webp'), 'image.webp');
      expect(AdminStorage.storageFileName('.jpg', 'image/jpeg'), 'jpg.jpg');
      expect(AdminStorage.storageFileName('${'a' * 100}.png', 'image/png'), '${'a' * 60}.png');
    });

    test('parses Cloud Storage URLs', () {
      var download = AdminStorage.parseUrl(
        'https://firebasestorage.googleapis.com/v0/b/hrecom-cf66a.firebasestorage.app/o/'
        'Products%2FImages%2Fp1%2F1700000000000_front.jpg?alt=media&token=abc');
      expect(download!.bucket, 'hrecom-cf66a.firebasestorage.app');
      expect(download.path, 'Products/Images/p1/1700000000000_front.jpg');

      var gs = AdminStorage.parseUrl('gs://bucket-a/Categories/Images/men.png');
      expect(gs!.bucket, 'bucket-a');
      expect(gs.path, 'Categories/Images/men.png');

      var cloud = AdminStorage.parseUrl('https://storage.googleapis.com/bucket-b/Products/Images/p2/a.jpg');
      expect(cloud!.bucket, 'bucket-b');
      expect(cloud.path, 'Products/Images/p2/a.jpg');

      expect(AdminStorage.parseUrl('https://picsum.photos/seed/p1/600/600'), isNull);
      expect(AdminStorage.parseUrl('legacy-name.png'), isNull);
      expect(AdminStorage.parseUrl('https://firebasestorage.googleapis.com/v0/b/bucket'), isNull);
      expect(AdminStorage.parseUrl('ftp://firebasestorage.googleapis.com/v0/b/bucket/o/a.jpg'), isNull);
      expect(AdminStorage.parseUrl(''), isNull);
    });

    test('isUnder only accepts files inside the folder', () {
      expect(AdminStorage.isUnder('Products/Images/p1/a.jpg', 'Products/Images/p1/'), isTrue);
      expect(AdminStorage.isUnder('Products/Images/p10/a.jpg', 'Products/Images/p1/'), isFalse);
      expect(AdminStorage.isUnder('Products/Images/p1/', 'Products/Images/p1/'), isFalse);
      expect(AdminStorage.isUnder('Products/Images/p1/../p2/a.jpg', 'Products/Images/p1/'), isFalse);
      expect(AdminStorage.isUnder('Products/Images/p1//a.jpg', 'Products/Images/p1/'), isFalse);
      expect(AdminStorage.isUnder('Categories/Images/a.jpg', AdminStorage.categoryImagePrefix), isTrue);
      expect(AdminStorage.isUnder('Categories/Images/a.jpg', 'Categories/Images'), isFalse);
    });
  });

  group('AdminIds', () {
    test('slug', () {
      expect(AdminIds.slug('Summer Sale!'), 'summer-sale');
      expect(AdminIds.slug('  Men  & Women  '), 'men-women');
      expect(AdminIds.slug('T-Shirts 2026'), 't-shirts-2026');
      expect(AdminIds.slug('साड़ी'), 'category');
      expect(AdminIds.slug('---'), 'category');
      expect(AdminIds.slug('${'long ' * 20}end').length, lessThanOrEqualTo(60));
      expect(AdminIds.slug('${'long ' * 20}end').endsWith('-'), isFalse);
    });

    test('isValid', () {
      expect(AdminIds.isValid('abc123'), isTrue);
      expect(AdminIds.isValid(''), isFalse);
      expect(AdminIds.isValid('  '), isFalse);
      expect(AdminIds.isValid(null), isFalse);
      expect(AdminIds.isValid('a/b'), isFalse);
      expect(AdminIds.isValid('..'), isFalse);
    });
  });

  group('AdminUserModel', () {
    test('tombstones are recognised by accountStatus', () {
      expect(AdminUserModel.isTombstone({'accountStatus': 'deleted'}), isTrue);
      expect(AdminUserModel.isTombstone({'accountStatus': 'disabled'}), isFalse);
      expect(AdminUserModel.isTombstone({}), isFalse);
      expect(AdminUserModel.isTombstone(null), isFalse);
    });
  });

  group('FirebaseAdminFunctionsGateway.normalizeResult', () {
    test('turns callable results into a String-keyed map', () {
      var result = FirebaseAdminFunctionsGateway.normalizeResult(<Object?, Object?>{'uid': 'u1', 'authDisabled': true, 3: 'x'});
      expect(result, {'uid': 'u1', 'authDisabled': true, '3': 'x'});
      expect(result, isA<Map<String, dynamic>>());
      expect(FirebaseAdminFunctionsGateway.normalizeResult(null), isEmpty);
      expect(FirebaseAdminFunctionsGateway.normalizeResult(7), {'data': 7});
    });

    test('creating the default gateway does not touch Firebase', () {
      expect(FirebaseAdminFunctionsGateway.new, returnsNormally);
    });
  });

  group('AdminOrderModel.ownerOf', () {
    test("the order's userId, else the fallback", () {
      expect(AdminOrderModel.ownerOf({'userId': 'u1'}), 'u1');
      expect(AdminOrderModel.ownerOf({'userId': 'u1'}, fallback: 'u2'), 'u1');
      expect(AdminOrderModel.ownerOf({}, fallback: 'u2'), 'u2');
      expect(AdminOrderModel.ownerOf({'userId': ''}), '');
      expect(AdminOrderModel.ownerOf({'userId': 7}, fallback: 'u2'), 'u2');
    });
  });

  group('dependency injection', () {
    test('repositories are created without touching Firebase (no app is initialized here)', () async {
      expect(AdminUserRepositoryImpl.new, returnsNormally);
      expect(AdminProductRepositoryImpl.new, returnsNormally);
      expect(AdminOrderRepositoryImpl.new, returnsNormally);
      expect(AdminDashboardRepositoryImpl.new, returnsNormally);

      registerAdminDependencies();
      addTearDown(sl.reset);
      expect(sl<AdminUserRepository>(), isA<AdminUserRepositoryImpl>());
      expect(sl<AdminProductRepository>(), isA<AdminProductRepositoryImpl>());
      expect(sl<AdminOrderRepository>(), isA<AdminOrderRepositoryImpl>());
      expect(sl<AdminDashboardRepository>(), isA<AdminDashboardRepositoryImpl>());
    });
  });
}
