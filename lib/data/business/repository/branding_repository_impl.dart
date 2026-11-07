import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/firestore/firestore_paths.dart';
import '../../../domain/business/entities/branding.dart';
import '../../../domain/business/repository/business_repositories.dart';
import '../source/branding_cache.dart';

/// Reads `PlatformSettings/branding` and `Public/profile` (public) and
/// `Settings/store` (public). A document that can't be read in time (no
/// Firebase in tests, offline, rules) uses the copy in [BrandingDocumentCache]
/// when one is given, otherwise counts as missing.
class BrandingRepositoryImpl extends BrandingRepository {
  final FirebaseFirestore ? _firestore;
  final FirestorePaths _paths;
  final Duration _timeout;
  final BrandingDocumentCache ? _cache;

  BrandingRepositoryImpl({
    FirebaseFirestore ? firestore,
    FirestorePaths ? paths,
    Duration timeout = const Duration(seconds: 6),
    BrandingDocumentCache ? cache,
  }) : _firestore = firestore,
       _paths = paths ?? const FirestorePaths.fromEnvironment(),
       _timeout = timeout,
       _cache = cache;

  static const _names = ['platform', 'profile', 'store'];

  @override
  Future<BrandingEntity> getBranding() async {
    var results = await Future.wait([
      _readResult(_paths.platformBranding),
      _readResult(_paths.publicProfile),
      _readResult(_paths.storeSettings),
    ]);
    var documents = <String, Map<String, dynamic> ?>{
      for (var i = 0; i < _names.length; i++) _names[i]: results[i].data,
    };
    var cache = _cache;
    if (cache != null) {
      var cached = await cache.read();
      var fresh = <String, Map<String, dynamic>>{};
      for (var i = 0; i < _names.length; i++) {
        var name = _names[i];
        // Unreadable now: the last copy, which is also kept for next time.
        var data = results[i].read ? results[i].data : cached[name];
        documents[name] = data;
        if (data != null) fresh[name] = data;
      }
      if (results.any((r) => r.read)) await cache.write(fresh);
    }
    return BrandingEntity.fromDocuments(
      platform: documents['platform'],
      profile: documents['profile'],
      store: documents['store'],
    );
  }

  @override
  Future<BrandingEntity ?> getCachedBranding() async {
    var cached = await _cache?.read();
    if (cached == null || cached.isEmpty) return null;
    return BrandingEntity.fromDocuments(platform: cached['platform'], profile: cached['profile'], store: cached['store']);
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

  Future<({bool read, Map<String, dynamic> ? data})> _readResult(String path) async {
    try {
      var db = _firestore ?? FirebaseFirestore.instance;
      var doc = await db.doc(path).get().timeout(_timeout);
      return (read: true, data: doc.data());
    } catch (_) {
      return (read: false, data: null);
    }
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
