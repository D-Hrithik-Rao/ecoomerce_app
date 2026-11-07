import 'dart:math';

import 'package:babli_fashion/domain/super_admin/entities/business.dart';
import 'package:babli_fashion/domain/super_admin/entities/records.dart';
import 'package:babli_fashion/domain/super_admin/logic/amc_logic.dart';
import 'package:babli_fashion/domain/super_admin/logic/business_rules.dart';
import 'package:babli_fashion/domain/super_admin/logic/licence_key.dart';
import 'package:babli_fashion/domain/super_admin/logic/receipts.dart';
import 'package:babli_fashion/domain/super_admin/repository/super_admin_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'super_admin_paths.dart';

/// A refused Super Admin action with a message for the screen.
class SuperAdminException implements Exception {
  final String message;
  const SuperAdminException(this.message);

  @override
  String toString() => message;
}

typedef _SetDoc = void Function(DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> data);

/// Spark-mode implementation: the app writes directly and `firestore.rules`
/// validates every write (MULTI_BUSINESS_SPEC.md §0, §0.1).
class FirestoreSuperAdminRepository implements SuperAdminRepository {
  final FirebaseFirestore _db;
  final FirebaseAuth _auth;
  final DateTime Function() _now;
  final Random ? _random;

  FirestoreSuperAdminRepository({
    required FirebaseFirestore firestore,
    required FirebaseAuth auth,
    DateTime Function() ? now,
    Random ? random,
  }) : _db = firestore,
       _auth = auth,
       _now = now ?? DateTime.now,
       _random = random;

  String get _uid {
    var user = _auth.currentUser;
    if (user == null) throw const SuperAdminException('You are signed out. Sign in again.');
    return user.uid;
  }

  DocumentReference<Map<String, dynamic>> _doc(String path) => _db.doc(path);
  CollectionReference<Map<String, dynamic>> _col(String path) => _db.collection(path);

  Map<String, dynamic> _updated() => {'updatedAt': FieldValue.serverTimestamp(), 'updatedBy': _uid};
  Map<String, dynamic> _created() => {'createdAt': FieldValue.serverTimestamp(), 'createdBy': _uid};

  /// One `PlatformAuditLog` entry and, for business actions, the same entry
  /// in `Businesses/{bid}/AuditLog`, in the caller's batch or transaction.
  /// [businessTargetId] / [businessDetails] replace the target id / details
  /// in the business copy, which the business's admins can read (used to
  /// keep licence-key hashes out of it).
  void _audit(
    _SetDoc set, {
    required String action,
    String ? businessId,
    required String targetType,
    required String targetId,
    Map<String, dynamic> details = const {},
    String ? businessTargetId,
    Map<String, dynamic> ? businessDetails,
  }) {
    Map<String, dynamic> entry(String id, Map<String, dynamic> d) => {
      'action': action,
      'actorUid': _uid,
      'actorRole': 'superAdmin',
      if (businessId != null) 'businessId': businessId,
      'target': {'type': targetType, 'id': id},
      'details': d,
      'createdAt': FieldValue.serverTimestamp(),
    };
    set(_col(SuperAdminPaths.platformAuditLog).doc(), entry(targetId, details));
    if (businessId != null) {
      set(_col(SuperAdminPaths.auditLog(businessId)).doc(), entry(businessTargetId ?? targetId, businessDetails ?? details));
    }
  }

  Map<String, dynamic> _publicProfile(BusinessProfile profile, String status, String lockMode) => {
    'name': profile.name,
    'logoUrl': profile.logoUrl,
    'primaryColor': profile.primaryColor,
    'status': status,
    'lockMode': lockMode,
    'supportEmail': profile.contact.email,
    'supportPhone': profile.contact.phone,
    ..._updated(),
  };

  /// True when a `Settings/store` contact [value] is still the business
  /// contact [previous] (or empty), i.e. the store admin has not changed it.
  static bool _followsProfile(Object ? value, String previous) =>
    value == null || value == '' || value == previous;

  Future<BusinessRecord> _requireBusiness(String bid) async {
    var snap = await _doc(SuperAdminPaths.business(bid)).get();
    var data = snap.data();
    if (!snap.exists || data == null) throw SuperAdminException('Business "$bid" was not found.');
    return BusinessRecord.fromMap(snap.id, data);
  }

  List<T> _mapDocs<T>(QuerySnapshot<Map<String, dynamic>> snap, T Function(String id, Map<String, dynamic> data) map) =>
    snap.docs.map((d) => map(d.id, d.data())).toList();

  // ===================================================================== Platform

  @override
  Stream<List<BusinessRecord>> watchBusinesses() => _col(SuperAdminPaths.businesses).snapshots().map((snap) {
    var list = _mapDocs(snap, BusinessRecord.fromMap);
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  });

  @override
  Future<List<BusinessRecord>> listBusinesses() async =>
    _mapDocs(await _col(SuperAdminPaths.businesses).get(), BusinessRecord.fromMap);

  @override
  Stream<BusinessRecord?> watchBusiness(String businessId) =>
    _doc(SuperAdminPaths.business(businessId)).snapshots().map((snap) {
      var data = snap.data();
      return snap.exists && data != null ? BusinessRecord.fromMap(snap.id, data) : null;
    });

  @override
  Stream<PlatformBranding> watchBranding() => _doc(SuperAdminPaths.platformBranding).snapshots().map(
    (snap) => PlatformBranding.fromMap(snap.data() ?? const {}),
  );

  @override
  Future<PlatformBranding> getBranding() async {
    var snap = await _doc(SuperAdminPaths.platformBranding).get();
    return PlatformBranding.fromMap(snap.data() ?? const {});
  }

  @override
  Future<void> saveBranding(PlatformBranding branding) async {
    var batch = _db.batch();
    batch.set(_doc(SuperAdminPaths.platformBranding), {...branding.toMap(), ..._updated()});
    _audit(batch.set, action: 'platform.branding.update', targetType: 'platformSettings', targetId: 'branding',
      details: {'platformName': branding.platformName});
    await batch.commit();
  }

  @override
  Future<PlatformDefaults> getDefaults() async {
    var snap = await _doc(SuperAdminPaths.platformDefaults).get();
    return PlatformDefaults.fromMap(snap.data() ?? const {});
  }

  @override
  Stream<PlatformDefaults> watchDefaults() => _doc(SuperAdminPaths.platformDefaults).snapshots().map(
    (snap) => PlatformDefaults.fromMap(snap.data() ?? const {}),
  );

  @override
  Future<void> saveDefaults(PlatformDefaults defaults) async {
    var batch = _db.batch();
    batch.set(_doc(SuperAdminPaths.platformDefaults), {...defaults.toMap(), ..._updated()});
    _audit(batch.set, action: 'platform.defaults.update', targetType: 'platformSettings', targetId: 'defaults',
      details: defaults.toMap());
    await batch.commit();
    await _mirrorWindowDays(_windowOf(defaults));
  }

  /// The "expiring" window of [defaults], within what the rules accept.
  static int _windowOf(PlatformDefaults defaults) =>
    AmcLogic.reminderWindowDays(defaults.reminderDaysBefore).clamp(0, 366);

  /// The window from `PlatformSettings/defaults`, or 30 days when they can
  /// not be read.
  Future<int> _windowDays() async {
    try {
      return _windowOf(await getDefaults());
    } catch (_) {
      return AmcLogic.expiringWindowDays;
    }
  }

  /// Copies the window into every business's `amc` summary (admins can not
  /// read the defaults; their AMC banner reads `amc.windowDays`). Best
  /// effort, after the defaults are saved: a business that can not be
  /// updated gets the new window with its next AMC change.
  Future<void> _mirrorWindowDays(int window) async {
    try {
      var businesses = await listBusinesses();
      var batch = _db.batch();
      var changes = 0;
      for (var b in businesses) {
        if (b.amc.windowDays == window) continue;
        batch.update(_doc(SuperAdminPaths.business(b.id)), {
          'amc.windowDays': window,
          'amc.state': b.amc.currentPeriodId.isEmpty ? 'none' : AmcLogic.state(b.amc.endDate, _now(), windowDays: window),
          ..._updated(),
        });
        changes++;
      }
      if (changes > 0) await batch.commit();
    } catch (_) {
      // Kept for the next AMC change of each business.
    }
  }

  @override
  Stream<List<AuditEntry>> watchPlatformAudit({int limit = 200}) => _col(SuperAdminPaths.platformAuditLog)
    .orderBy('createdAt', descending: true)
    .limit(limit)
    .snapshots()
    .map((snap) => _mapDocs(snap, AuditEntry.fromMap));

  @override
  Stream<List<AuditEntry>> watchBusinessAudit(String businessId, {int limit = 200}) =>
    _col(SuperAdminPaths.auditLog(businessId))
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((snap) => _mapDocs(snap, AuditEntry.fromMap));

  // =================================================================== Businesses

  @override
  Future<void> createBusiness(NewBusiness input) async {
    var bid = input.businessId.trim();
    var idError = BusinessRules.businessId(bid);
    if (idError != null) throw SuperAdminException(idError);
    var bizRef = _doc(SuperAdminPaths.business(bid));
    if ((await bizRef.get()).exists) {
      throw SuperAdminException('A business with the id "$bid" already exists.');
    }
    var profile = input.profile;
    var claimTenant = await _tenantClaim(bid, profile.tenantId);
    var window = await _windowDays();
    var batch = _db.batch();
    batch.set(bizRef, {
      'businessId': bid,
      ...profile.toBusinessFields(),
      'status': 'active',
      'lockMode': '',
      'lockReason': '',
      'amc': {...AmcLogic.emptySummary, 'windowDays': window},
      ..._created(),
      ..._updated(),
    });
    claimTenant?.call(batch);
    batch.set(_doc(SuperAdminPaths.publicProfile(bid)), _publicProfile(profile, 'active', ''));
    batch.set(_doc(SuperAdminPaths.storeSettings(bid)), {
      'shippingFee': input.shippingFee,
      'freeShippingAbove': input.freeShippingAbove,
      'contactEmail': profile.contact.email,
      'contactPhone': profile.contact.phone,
      ..._updated(),
    });
    batch.set(_doc(SuperAdminPaths.integration(bid, 'cod')), {
      'providerId': 'cod',
      'allowed': false,
      'keysManagedBy': 'admin',
      'enabled': false,
      'settings': {'extraCharge': 0, 'maxOrderValue': null},
      'status': 'off',
      ..._updated(),
    });
    _audit(batch.set, action: 'business.create', businessId: bid, targetType: 'business', targetId: bid, details: {
      'name': profile.name,
      'tenantId': profile.tenantId,
      'shippingFee': input.shippingFee,
    });
    await batch.commit();
  }

  /// `Tenants/{tenantId}` maps a tenant to ONE business, create-once (spec
  /// §0.1 "Tenant id"). Returns the write that creates the mapping in the
  /// caller's batch, or null when there is nothing to write (project pool,
  /// or the mapping already names [bid], e.g. made by `tool/admin tenant
  /// create`). Throws when the tenant belongs to another business.
  Future<void Function(WriteBatch) ?> _tenantClaim(String bid, String tenantId) async {
    var t = tenantId.trim();
    if (t.isEmpty) return null;
    if (!BusinessRules.tenantIdPattern.hasMatch(t)) {
      throw SuperAdminException('Tenant id "$t" is not valid: use the id shown in Identity Platform > Tenants.');
    }
    var ref = _doc(SuperAdminPaths.tenant(t));
    var snap = await ref.get();
    var owner = snap.data()?['businessId'];
    if (snap.exists && owner == bid) return null;
    if (snap.exists) {
      throw SuperAdminException('Tenant "$t" already belongs to business "${owner ?? '?'}". Use another tenant.');
    }
    return (batch) => batch.set(ref, {'businessId': bid});
  }

  @override
  Future<void> updateProfile(String businessId, BusinessProfile profile) async {
    var current = await _requireBusiness(businessId);
    var tenantChanged = profile.tenantId != current.profile.tenantId;
    var claimTenant = tenantChanged ? await _tenantClaim(businessId, profile.tenantId) : null;
    var storeRef = _doc(SuperAdminPaths.storeSettings(businessId));
    var store = (await storeRef.get()).data();
    var batch = _db.batch();
    batch.update(_doc(SuperAdminPaths.business(businessId)), {...profile.toBusinessFields(), ..._updated()});
    claimTenant?.call(batch);
    batch.set(_doc(SuperAdminPaths.publicProfile(businessId)), _publicProfile(profile, current.status, current.lockMode));
    // Shoppers see Settings/store's contact first. It starts as a copy of
    // the business contact; follow the Super Admin's change unless the
    // store admin has set a contact of their own.
    var storeContact = <String, dynamic>{
      if (store != null && _followsProfile(store['contactEmail'], current.profile.contact.email)
          && store['contactEmail'] != profile.contact.email) 'contactEmail': profile.contact.email,
      if (store != null && _followsProfile(store['contactPhone'], current.profile.contact.phone)
          && store['contactPhone'] != profile.contact.phone) 'contactPhone': profile.contact.phone,
    };
    if (storeContact.isNotEmpty) batch.update(storeRef, {...storeContact, ..._updated()});
    _audit(batch.set, action: 'business.update', businessId: businessId, targetType: 'business', targetId: businessId,
      details: {
        'name': profile.name,
        if (profile.tenantId != current.profile.tenantId) 'tenantId': profile.tenantId,
      });
    await batch.commit();
  }

  @override
  Future<void> setLock(String businessId, {required bool locked, String mode = '', String reason = ''}) async {
    if (locked) {
      if (mode != 'admin' && mode != 'all') throw const SuperAdminException('Choose what to lock.');
      if (reason.trim().isEmpty) throw const SuperAdminException('A reason is required to lock a business.');
      if (reason.trim().length > 500) throw const SuperAdminException('The reason can have at most 500 characters.');
    }
    var current = await _requireBusiness(businessId);
    var status = locked ? 'locked' : 'active';
    var lockMode = locked ? mode : '';
    var batch = _db.batch();
    batch.update(_doc(SuperAdminPaths.business(businessId)), {
      'status': status,
      'lockMode': lockMode,
      'lockReason': locked ? reason.trim() : '',
      ..._updated(),
    });
    batch.set(_doc(SuperAdminPaths.publicProfile(businessId)), _publicProfile(current.profile, status, lockMode));
    _audit(batch.set, action: locked ? 'business.lock' : 'business.unlock', businessId: businessId,
      targetType: 'business', targetId: businessId,
      details: {if (locked) 'mode': lockMode, if (locked) 'reason': reason.trim()});
    await batch.commit();
  }

  @override
  Stream<StoreSettingsRecord?> watchStoreSettings(String businessId) =>
    _doc(SuperAdminPaths.storeSettings(businessId)).snapshots().map((snap) {
      var data = snap.data();
      return snap.exists && data != null ? StoreSettingsRecord.fromMap(data) : null;
    });

  @override
  Future<void> saveStoreSettings(String businessId, StoreSettingsRecord settings) async {
    var batch = _db.batch();
    batch.set(_doc(SuperAdminPaths.storeSettings(businessId)), {
      'shippingFee': settings.shippingFee,
      'freeShippingAbove': settings.freeShippingAbove,
      'contactEmail': settings.contactEmail,
      'contactPhone': settings.contactPhone,
      ..._updated(),
    });
    _audit(batch.set, action: 'store_settings.update', businessId: businessId, targetType: 'settings', targetId: 'store',
      details: {'shippingFee': settings.shippingFee, 'freeShippingAbove': settings.freeShippingAbove});
    await batch.commit();
  }

  // ================================================================ Admins & keys

  @override
  Stream<List<AdminKeyRecord>> watchKeys(String businessId) => _col(SuperAdminPaths.adminKeys(businessId))
    .orderBy('createdAt', descending: true)
    .snapshots()
    .map((snap) => _mapDocs(snap, AdminKeyRecord.fromMap));

  @override
  Future<GeneratedKey> generateKey(String businessId, {String label = '', String boundEmail = ''}) async {
    var expiryDays = const PlatformDefaults().keyExpiryDays;
    try {
      expiryDays = (await getDefaults()).keyExpiryDays;
    } catch (_) {
      // Defaults unreadable: keep 30 days.
    }
    var key = LicenceKey.generate(_random);
    var expiresAt = _now().add(Duration(days: expiryDays));
    var email = boundEmail.trim().toLowerCase();
    var batch = _db.batch();
    batch.set(_doc(SuperAdminPaths.adminKey(businessId, key.hash)), {
      'keyHash': key.hash,
      'last4': key.last4,
      'label': label.trim(),
      'boundEmail': email,
      'status': 'unused',
      'expiresAt': Timestamp.fromDate(expiresAt),
      ..._created(),
    });
    var details = {
      'last4': key.last4,
      'label': label.trim(),
      'boundEmail': email,
      'expiresAt': expiresAt.toUtc().toIso8601String(),
    };
    // The unsalted hash plus last4 would let a business admin search the
    // remaining 60 bits of a pending key offline, so the business copy (which
    // its admins read) has no hash; PlatformAuditLog is Super Admin only.
    _audit(batch.set, action: 'admin_key.generate', businessId: businessId, targetType: 'adminKey', targetId: key.hash,
      details: details, businessTargetId: '');
    await batch.commit();
    return GeneratedKey(key: key.formatted, keyId: key.hash, last4: key.last4, expiresAt: expiresAt);
  }

  @override
  Future<void> revokeKey(String businessId, String keyId) async {
    var batch = _db.batch();
    batch.update(_doc(SuperAdminPaths.adminKey(businessId, keyId)), {
      'status': 'revoked',
      'revokedAt': FieldValue.serverTimestamp(),
      'revokedBy': _uid,
    });
    _audit(batch.set, action: 'admin_key.revoke', businessId: businessId, targetType: 'adminKey', targetId: keyId,
      businessTargetId: '');
    await batch.commit();
  }

  @override
  Stream<List<BusinessAdminRecord>> watchAdmins(String businessId) =>
    _col(SuperAdminPaths.admins(businessId)).snapshots().map((snap) {
      var list = _mapDocs(snap, BusinessAdminRecord.fromMap);
      list.sort((a, b) {
        if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
        return a.email.compareTo(b.email);
      });
      return list;
    });

  /// One batch (spec §0.1): `Users/{uid}.role` -> '' and `Admins/{uid}`
  /// removed. If the user profile no longer exists or is no longer an
  /// admin, the role update is refused; the registry is then marked removed
  /// on its own (the rules allow that only when the role is not 'admin').
  @override
  Future<void> removeAdmin(String businessId, String uid) async {
    WriteBatch build({required bool withRole}) {
      var batch = _db.batch();
      if (withRole) batch.update(_doc(SuperAdminPaths.businessUser(businessId, uid)), {'role': ''});
      batch.update(_doc(SuperAdminPaths.admin(businessId, uid)), {
        'status': 'removed',
        'removedAt': FieldValue.serverTimestamp(),
        'removedBy': _uid,
      });
      _audit(batch.set, action: 'admin.remove', businessId: businessId, targetType: 'admin', targetId: uid,
        details: {'roleCleared': withRole});
      return batch;
    }

    try {
      await build(withRole: true).commit();
    } on FirebaseException catch (first) {
      if (first.code != 'permission-denied' && first.code != 'not-found') rethrow;
      try {
        await build(withRole: false).commit();
      } on FirebaseException {
        throw first;
      }
    }
  }

  // ========================================================================= AMC

  @override
  Stream<List<AmcPeriod>> watchPeriods(String businessId) =>
    _col(SuperAdminPaths.amcPeriods(businessId)).snapshots().map((snap) {
      var list = _mapDocs(snap, AmcPeriod.fromMap);
      list.sort((a, b) => b.startDate.compareTo(a.startDate));
      return list;
    });

  @override
  Stream<List<AmcPayment>> watchPayments(String businessId) =>
    _col(SuperAdminPaths.amcPayments(businessId)).snapshots().map((snap) {
      var list = _mapDocs(snap, AmcPayment.fromMap);
      list.sort((a, b) => (b.receivedAt ?? DateTime(0)).compareTo(a.receivedAt ?? DateTime(0)));
      return list;
    });

  @override
  Future<String> createPeriod(String businessId, {
    required String startDate,
    required String endDate,
    required num amount,
    String notes = '',
  }) async {
    var error = AmcLogic.periodError(startDate, endDate, amount);
    if (error != null) throw SuperAdminException(error);

    var bizRef = _doc(SuperAdminPaths.business(businessId));
    var ref = _col(SuperAdminPaths.amcPeriods(businessId)).doc();
    var status = AmcLogic.paymentStatus(amount, 0);
    var window = await _windowDays();
    await _db.runTransaction<void>((tx) async {
      var existing = await _readPeriodsIn(tx, businessId, bizRef);
      var created = AmcPeriod(id: ref.id, startDate: startDate, endDate: endDate, amount: amount, paymentStatus: status);
      tx.set(ref, {
        'startDate': startDate,
        'endDate': endDate,
        'amount': amount,
        'paidAmount': 0,
        'paymentStatus': status,
        'notes': notes.trim(),
        'paymentLinkUrl': '',
        ..._created(),
        ..._updated(),
      });
      tx.update(bizRef, {'amc': _amcSummaryOf([...existing, created], window), ..._updated()});
      _audit(tx.set, action: 'amc.period.create', businessId: businessId, targetType: 'amcPeriod', targetId: ref.id,
        details: {'startDate': startDate, 'endDate': endDate, 'amount': amount});
    });
    return ref.id;
  }

  @override
  Future<void> updatePeriod(String businessId, String periodId, {
    required String startDate,
    required String endDate,
    required num amount,
    String notes = '',
  }) async {
    var error = AmcLogic.periodError(startDate, endDate, amount);
    if (error != null) throw SuperAdminException(error);
    if (notes.trim().length > 2000) throw const SuperAdminException('The notes can have at most 2000 characters.');

    var bizRef = _doc(SuperAdminPaths.business(businessId));
    var ref = _doc(SuperAdminPaths.amcPeriod(businessId, periodId));
    var window = await _windowDays();
    await _db.runTransaction<void>((tx) async {
      var periods = await _readPeriodsIn(tx, businessId, bizRef);
      var index = periods.indexWhere((p) => p.id == periodId);
      if (index < 0) throw const SuperAdminException('The AMC period was not found.');
      var before = periods[index];
      var status = AmcLogic.paymentStatus(amount, before.paidAmount);
      periods[index] = AmcPeriod(
        id: periodId,
        startDate: startDate,
        endDate: endDate,
        amount: amount,
        paidAmount: before.paidAmount,
        paymentStatus: status,
      );
      tx.update(ref, {
        'startDate': startDate,
        'endDate': endDate,
        'amount': amount,
        'paymentStatus': status,
        'notes': notes.trim(),
        ..._updated(),
      });
      tx.update(bizRef, {'amc': _amcSummaryOf(periods, window), ..._updated()});
      _audit(tx.set, action: 'amc.period.update', businessId: businessId, targetType: 'amcPeriod', targetId: periodId,
        details: {
          'startDate': startDate,
          'endDate': endDate,
          'amount': amount,
          'paymentStatus': status,
          'previousStartDate': before.startDate,
          'previousEndDate': before.endDate,
          'previousAmount': before.amount,
        });
    });
  }

  /// Reads the business and all of its periods inside [tx]: a query for the
  /// ids, then a transactional get of each period. Every period create or
  /// update also writes the business `amc` summary, so a period added or
  /// changed by someone else meanwhile makes the transaction run again
  /// instead of computing the summary from a stale list.
  Future<List<AmcPeriod>> _readPeriodsIn(Transaction tx, String businessId, DocumentReference<Map<String, dynamic>> bizRef) async {
    var bizSnap = await tx.get(bizRef);
    if (!bizSnap.exists) throw SuperAdminException('Business "$businessId" was not found.');
    var query = await _col(SuperAdminPaths.amcPeriods(businessId)).get();
    var periods = <AmcPeriod>[];
    for (var doc in query.docs) {
      var snap = await tx.get(doc.reference);
      var data = snap.data();
      if (snap.exists && data != null) periods.add(AmcPeriod.fromMap(snap.id, data));
    }
    return periods;
  }

  /// The `amc` summary for [periods] (AmcLogic.summaryOf): the latest
  /// period to pay, the date the AMC is valid through and the window.
  Map<String, dynamic> _amcSummaryOf(List<AmcPeriod> periods, int windowDays) => AmcLogic.summaryOf<AmcPeriod>(
    periods,
    id: (p) => p.id,
    endDate: (p) => p.endDate,
    startDate: (p) => p.startDate,
    paymentStatus: (p) => p.paymentStatus,
    today: _now(),
    windowDays: windowDays,
  );

  @override
  Future<void> setPaymentLink(String businessId, String periodId, String url) async {
    var trimmed = url.trim();
    var error = BusinessRules.optionalHttpsUrl(trimmed);
    if (error != null) throw SuperAdminException('Payment link: $error');
    var batch = _db.batch();
    batch.update(_doc(SuperAdminPaths.amcPeriod(businessId, periodId)), {'paymentLinkUrl': trimmed, ..._updated()});
    _audit(batch.set, action: 'amc.payment_link.set', businessId: businessId, targetType: 'amcPeriod', targetId: periodId,
      details: {'paymentLinkUrl': trimmed});
    await batch.commit();
  }

  @override
  Future<String> recordPayment(String businessId, {
    required String periodId,
    required num amount,
    required String mode,
    String reference = '',
    required DateTime receivedAt,
  }) async {
    if (amount <= 0) throw const SuperAdminException('The amount must be more than 0.');
    if (!AmcPayment.modes.contains(mode)) throw SuperAdminException('Unknown payment mode "$mode".');
    if (reference.trim().length > 200) throw const SuperAdminException('The reference can have at most 200 characters.');

    var fy = Receipts.financialYear(receivedAt);
    var counterRef = _doc(SuperAdminPaths.receiptCounter(fy));
    var periodRef = _doc(SuperAdminPaths.amcPeriod(businessId, periodId));
    var bizRef = _doc(SuperAdminPaths.business(businessId));
    var paymentRef = _col(SuperAdminPaths.amcPayments(businessId)).doc();
    var uid = _uid;
    var window = await _windowDays();

    return _db.runTransaction<String>((tx) async {
      // All reads first (a transaction rule).
      var counterSnap = await tx.get(counterRef);
      var periods = await _readPeriodsIn(tx, businessId, bizRef);
      var index = periods.indexWhere((p) => p.id == periodId);
      if (index < 0) throw const SuperAdminException('The AMC period was not found.');

      var counterData = counterSnap.exists ? counterSnap.data() : null;
      var next = counterData == null ? null : counterData['next'];
      var allocation = Receipts.allocate(next is num ? next.toInt() : null);
      var receiptNo = Receipts.receiptNo(fy, allocation.sequence);
      // lastPayment ties this number to this payment (the rules check both
      // ways), so a bump never goes without its payment or serves two.
      var counter = {'next': allocation.nextAfter, 'lastPayment': paymentRef.path};
      if (allocation.createsCounter) {
        tx.set(counterRef, counter);
      } else {
        tx.update(counterRef, counter);
      }

      tx.set(paymentRef, {
        'periodId': periodId,
        'amount': amount,
        'mode': mode,
        'reference': reference.trim(),
        'receivedAt': Timestamp.fromDate(receivedAt),
        'receiptNo': receiptNo,
        'recordedBy': uid,
        'createdAt': FieldValue.serverTimestamp(),
      });

      var period = periods[index];
      var paid = period.paidAmount + amount;
      var status = AmcLogic.paymentStatus(period.amount, paid);
      tx.update(periodRef, {'paidAmount': paid, 'paymentStatus': status, ..._updated()});

      // Any payment can move the date the AMC is valid through (a renewal
      // paid ahead), so the summary is recomputed from all periods.
      periods[index] = AmcPeriod(
        id: period.id,
        startDate: period.startDate,
        endDate: period.endDate,
        amount: period.amount,
        paidAmount: paid,
        paymentStatus: status,
      );
      tx.update(bizRef, {'amc': _amcSummaryOf(periods, window), ..._updated()});

      _audit(tx.set, action: 'amc.payment.record', businessId: businessId, targetType: 'amcPayment',
        targetId: paymentRef.id, details: {
          'periodId': periodId,
          'amount': amount,
          'mode': mode,
          'receiptNo': receiptNo,
          'paymentStatus': status,
        });
      return receiptNo;
    });
  }

  // ================================================================ Integrations

  @override
  Stream<List<CatalogEntry>> watchCatalog() => _col(SuperAdminPaths.integrationCatalog).snapshots().map((snap) {
    var list = _mapDocs(snap, CatalogEntry.fromMap);
    // Available first, then by name.
    list.sort((a, b) {
      if (a.isAvailable != b.isAvailable) return a.isAvailable ? -1 : 1;
      return a.name.compareTo(b.name);
    });
    return list;
  });

  @override
  Stream<List<IntegrationRecord>> watchIntegrations(String businessId) =>
    _col(SuperAdminPaths.integrations(businessId)).snapshots().map((snap) => _mapDocs(snap, IntegrationRecord.fromMap));

  @override
  Future<void> setIntegrationAccess(String businessId, String providerId, {
    required bool allowed,
    required String keysManagedBy,
  }) async {
    if (keysManagedBy != 'superAdmin' && keysManagedBy != 'admin') {
      throw SuperAdminException('Unknown "keys managed by" value "$keysManagedBy".');
    }
    var ref = _doc(SuperAdminPaths.integration(businessId, providerId));
    // A transaction: the rules require `enabled` to stay what the server
    // holds while the provider is allowed, so a business admin switching it
    // between our read and our write must make us read again, not fail.
    await _db.runTransaction<void>((tx) async {
      var snap = await tx.get(ref);
      bool enabled;
      var data = snap.data();
      if (!snap.exists || data == null) {
        enabled = false;
        tx.set(ref, {
          'providerId': providerId,
          'allowed': allowed,
          'keysManagedBy': keysManagedBy,
          'enabled': false,
          'settings': providerId == 'cod' ? {'extraCharge': 0, 'maxOrderValue': null} : <String, dynamic>{},
          'status': 'off',
          ..._updated(),
        });
      } else {
        // allowed:false forces enabled:false; the Super Admin never switches
        // a provider on (the business admin does).
        enabled = allowed ? IntegrationRecord.fromMap(snap.id, data).enabled : false;
        tx.update(ref, {
          'allowed': allowed,
          'keysManagedBy': keysManagedBy,
          'enabled': enabled,
          'status': enabled ? 'on' : 'off',
          ..._updated(),
        });
      }
      _audit(tx.set, action: 'integration.access', businessId: businessId, targetType: 'integration',
        targetId: providerId, details: {'allowed': allowed, 'keysManagedBy': keysManagedBy, 'enabled': enabled});
    });
  }

  @override
  Future<void> seedCatalog() async {
    var batch = _db.batch();
    for (var entry in CatalogEntry.seed) {
      batch.set(_doc(SuperAdminPaths.catalogEntry(entry.id)), {
        'name': entry.name,
        'category': entry.category,
        'status': entry.status,
        'needsKeys': entry.needsKeys,
        'description': entry.description,
        ..._updated(),
      });
    }
    _audit(batch.set, action: 'catalog.seed', targetType: 'integrationCatalog', targetId: '',
      details: {'providers': CatalogEntry.seed.map((e) => e.id).join(',')});
    await batch.commit();
  }
}
