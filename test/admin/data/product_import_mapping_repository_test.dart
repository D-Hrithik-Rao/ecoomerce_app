import 'package:babli_fashion/data/admin/helpers/admin_errors.dart';
import 'package:babli_fashion/data/admin/repository/product_import_mapping_repository_impl.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/erp_samples.dart';

void main() {
  late FakeFirebaseFirestore db;

  setUp(() => db = FakeFirebaseFirestore());

  ProductImportMappingRepositoryImpl repository({bool signedIn = true}) => ProductImportMappingRepositoryImpl(
    firestore: db,
    auth: MockFirebaseAuth(signedIn: signedIn, mockUser: MockUser(uid: 'admin1', email: 'admin1@example.com')),
  );

  test('no saved mapping yet reads as none', () async {
    var result = await repository().getMapping();
    expect(result.getOrElse(() => throw StateError('Left')), isNull);
  });

  test('saving replaces the whole document under the business, stamped by the admin', () async {
    await db.doc('Businesses/babli/Settings/importMapping').set({'version': 1, 'old': true, 'headerRow': 1, 'headers': []});
    var saved = await repository().saveMapping(ErpSamples.mapping);
    expect(saved.isRight(), isTrue);
    var data = (await db.doc('Businesses/babli/Settings/importMapping').get()).data()!;
    expect(data.containsKey('old'), isFalse);
    expect(data['updatedBy'], 'admin1');
    expect(data['updatedAt'], isA<Timestamp>());
    expect(data['genderValues'], {'uniform': 6});

    var loaded = (await repository().getMapping()).getOrElse(() => null)!;
    expect(loaded.matchesLayout(ErpSamples.table), isTrue);
    expect(loaded.categoryValues, ErpSamples.mapping.categoryValues);
  });

  test('a document this app can not read is ignored', () async {
    await db.doc('Businesses/babli/Settings/importMapping').set({'version': 9});
    expect((await repository().getMapping()).getOrElse(() => throw StateError('Left')), isNull);
  });

  test('signed out, nothing is written', () async {
    var result = await repository(signedIn: false).saveMapping(ErpSamples.mapping);
    expect(result.fold((error) => error, (_) => null), AdminErrorMessages.sessionExpired);
    expect((await db.doc('Businesses/babli/Settings/importMapping').get()).exists, isFalse);
  });
}
