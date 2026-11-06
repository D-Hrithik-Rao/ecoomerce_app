import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/firestore/firestore_paths.dart';
import '../../../domain/business/entities/branding.dart';
import '../../../domain/business/repository/business_repositories.dart';

/// Reads `PlatformSettings/branding` and `Public/profile` (public) and
/// `Settings/store` (public). Any document that can't be read in time (no
/// Firebase in tests, offline, rules) counts as missing.
class BrandingRepositoryImpl extends BrandingRepository {
  final FirebaseFirestore ? _firestore;
  final FirestorePaths _paths;
  final Duration _timeout;

  BrandingRepositoryImpl({
    FirebaseFirestore ? firestore,
    FirestorePaths ? paths,
    Duration timeout = const Duration(seconds: 6),
  }) : _firestore = firestore,
       _paths = paths ?? const FirestorePaths.fromEnvironment(),
       _timeout = timeout;

  @override
  Future<BrandingEntity> getBranding() async {
    var results = await Future.wait([
      _readOrNull(_paths.platformBranding),
      _readOrNull(_paths.publicProfile),
      _readOrNull(_paths.storeSettings),
    ]);
    return BrandingEntity.fromDocuments(platform: results[0], profile: results[1], store: results[2]);
  }

  @override
  Future<bool> isStoreClosedForEveryone() async {
    var profile = await _readOrNull(_paths.publicProfile);
    return profile?['status'] == 'locked' && profile?['lockMode'] == 'all';
  }

  @override
  Future<String ?> getLockReason() async {
    var business = await _readOrNull(_paths.businessDoc);
    var reason = business?['lockReason'];
    return reason is String && reason.trim().isNotEmpty ? reason.trim() : null;
  }

  Future<Map<String, dynamic> ?> _readOrNull(String path) async {
    try {
      var db = _firestore ?? FirebaseFirestore.instance;
      var doc = await db.doc(path).get().timeout(_timeout);
      return doc.data();
    } catch (_) {
      return null;
    }
  }
}
