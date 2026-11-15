import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/firestore/firestore_paths.dart';
import '../../../domain/business/entities/amc.dart';
import '../../../domain/business/entities/integration.dart';
import '../../../domain/business/entities/store_settings.dart';
import '../../../domain/business/repository/business_repositories.dart';
import '../../../domain/category/entity/featured_categories.dart';
import '../../../domain/order/order_fees.dart';
import '../../admin/helpers/admin_errors.dart';
import '../../admin/source/admin_firebase.dart';

/// Admin Settings data. Writes follow firestore.rules exactly
/// (MULTI_BUSINESS_SPEC.md §0.1): `Settings/store` with `updatedAt` /
/// `updatedBy`, and on an integration only `enabled`, `settings`,
/// `status` (mirrors `enabled`), `updatedAt` and `updatedBy`.
class AdminSettingsRepositoryImpl extends AdminSettingsRepository {
  final AdminFirebase _firebase;

  AdminSettingsRepositoryImpl({FirebaseFirestore ? firestore, FirebaseAuth ? auth, FirestorePaths ? paths})
    : _firebase = AdminFirebase(firestore: firestore, auth: auth, paths: paths);

  FirebaseFirestore get _db => _firebase.firestore;

  FirestorePaths get _paths => _firebase.paths;

  String get _uid {
    var user = _firebase.auth.currentUser;
    if (user == null) throw const AdminDataException(AdminErrorMessages.sessionExpired);
    return user.uid;
  }

  // ------------------------------------------------------------------ Store

  @override
  Future<Either<String, StoreSettingsEntity>> getStoreSettings() {
    return guardAdmin(() async {
      var doc = await _db.doc(_paths.storeSettings).get();
      return StoreSettingsEntity.fromMap(doc.data());
    });
  }

  @override
  Future<Either<String, StoreSettingsEntity>> saveStoreSettings(StoreSettingsEntity settings) {
    return guardAdmin(() async {
      var problem = storeSettingsProblem(settings);
      if (problem != null) throw AdminDataException(problem);
      var uid = _uid;
      var batch = _db.batch();
      batch.set(_db.doc(_paths.storeSettings), {
        'shippingFee': settings.shippingFee,
        'freeShippingAbove': settings.freeShippingAbove,
        'contactEmail': settings.contactEmail.trim(),
        'contactPhone': settings.contactPhone.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': uid,
      });
      _audit(batch, uid, action: 'settings.store.update', target: {'type': 'settings', 'id': 'store'}, details: {
        'shippingFee': _amount(settings.shippingFee),
        'freeShippingAbove': _amount(settings.freeShippingAbove),
      });
      await batch.commit();
      return settings;
    });
  }

  // ------------------------------------------------------------------- Home

  @override
  Future<Either<String, FeaturedCategoriesEntity>> getFeaturedCategories() {
    return guardAdmin(() async {
      var doc = await _db.doc(_paths.homeSettings).get();
      return FeaturedCategoriesEntity.fromMap(doc.data());
    });
  }

  @override
  Future<Either<String, FeaturedCategoriesEntity>> saveFeaturedCategories(FeaturedCategoriesEntity settings) {
    return guardAdmin(() async {
      var problem = settings.problem;
      if (problem != null) throw AdminDataException(problem);
      await _db.doc(_paths.homeSettings).set({
        ...settings.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': _uid,
      });
      return settings.copyWith(title: settings.title.trim());
    });
  }

  /// What firestore.rules would refuse in [settings], or null.
  static String ? storeSettingsProblem(StoreSettingsEntity settings) {
    if (!settings.shippingFee.isFinite || settings.shippingFee < 0 || settings.shippingFee > OrderFees.maxFee) {
      return 'The shipping fee must be between ₹0 and ₹1,00,000.';
    }
    var freeAbove = settings.freeShippingAbove;
    if (freeAbove != null && (!freeAbove.isFinite || freeAbove < 0 || freeAbove > 10000000)) {
      return 'Free shipping must start between ₹0 and ₹1,00,00,000.';
    }
    if (settings.contactEmail.trim().length > 320) return 'The contact email is too long.';
    if (settings.contactPhone.trim().length > 32) return 'The contact phone is too long.';
    return null;
  }

  // ----------------------------------------------------------- Integrations

  @override
  Future<Either<String, List<IntegrationEntity>>> getIntegrations() {
    return guardAdmin(() async {
      var integrations = await _db.collection(_paths.integrations).get();
      var catalog = await _catalog();

      var list = <IntegrationEntity>[];
      var listed = <String>{};
      for (var doc in integrations.docs) {
        var entity = IntegrationEntity.fromDocuments(doc.id, doc.data(), catalog[doc.id]);
        // The Super Admin decides what a business may use: others are hidden.
        if (!entity.allowed || !entity.available) continue;
        list.add(entity);
        listed.add(doc.id);
      }
      // Announced providers, shown as "Coming soon".
      catalog.forEach((id, data) {
        if (listed.contains(id) || data['status'] != 'coming_soon') return;
        list.add(IntegrationEntity.fromDocuments(id, const {}, data));
      });
      list.sort((a, b) {
        if (a.available != b.available) return a.available ? -1 : 1;
        if (a.isCod != b.isCod) return a.isCod ? -1 : 1;
        return a.name.compareTo(b.name);
      });
      return list;
    });
  }

  /// The platform catalog by provider id; empty when it can't be read (the
  /// built-in names are used then).
  Future<Map<String, Map<String, dynamic>>> _catalog() async {
    try {
      var snapshot = await _db.collection(_paths.integrationCatalog).get();
      return {for (var doc in snapshot.docs) doc.id: doc.data()};
    } catch (_) {
      return {};
    }
  }

  @override
  Future<Either<String, IntegrationEntity>> saveIntegration(IntegrationEntity integration) {
    return guardAdmin(() async {
      if (!integration.allowed || !integration.available) {
        throw const AdminDataException('This provider is not available for your store.');
      }
      Map<String, dynamic> settings;
      if (integration.isCod) {
        var cod = integration.cod;
        var problem = codSettingsProblem(cod);
        if (problem != null) throw AdminDataException(problem);
        settings = cod.toMap();
      } else {
        settings = const {};
      }
      var uid = _uid;
      var batch = _db.batch();
      batch.update(_db.doc(_paths.integration(integration.providerId)), {
        'enabled': integration.enabled,
        'settings': settings,
        'status': integration.status,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': uid,
      });
      _audit(batch, uid, action: 'integration.update', target: {'type': 'integration', 'id': integration.providerId}, details: {
        'enabled': integration.enabled ? 'true' : 'false',
        if (integration.isCod) 'extraCharge': _amount(integration.cod.extraCharge),
        if (integration.isCod) 'maxOrderValue': _amount(integration.cod.maxOrderValue),
      });
      await batch.commit();
      return integration.copyWith(settings: settings);
    });
  }

  /// Adds the admin `AuditLog` entry of a settings change to [batch], so the
  /// Super Admin's Activity shows who changed fees or switched COD off
  /// (§0.1 audit entry; admin details hold short text values only).
  void _audit(WriteBatch batch, String uid, {
    required String action,
    required Map<String, String> target,
    required Map<String, String> details,
  }) {
    batch.set(_db.collection(_paths.auditLog).doc(), {
      'action': action,
      'actorUid': uid,
      'actorRole': 'admin',
      'businessId': _paths.businessId,
      'target': target,
      'details': details,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// [value] for an audit entry: "49", "99.5", or "" for none.
  static String _amount(double ? value) {
    if (value == null) return '';
    return value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toString();
  }

    /// What firestore.rules would refuse in [cod], or null.
  static String ? codSettingsProblem(CodSettings cod) {
    if (!cod.extraCharge.isFinite || cod.extraCharge < 0 || cod.extraCharge > OrderFees.maxFee) {
      return 'The COD charge must be between ₹0 and ₹1,00,000.';
    }
    var max = cod.maxOrderValue;
    if (max != null && (!max.isFinite || max <= 0 || max > 10000000)) {
      return 'The COD limit must be more than ₹0 (leave it empty for no limit).';
    }
    return null;
  }

  // -------------------------------------------------------------------- AMC

  @override
  Future<Either<String, AmcOverview>> getAmc() {
    return guardAdmin(() async {
      var results = await Future.wait<Object>([
        _db.doc(_paths.businessDoc).get(),
        _db.collection(_paths.amcPeriods).get(),
        _db.collection(_paths.amcPayments).get(),
      ]);
      var business = (results[0] as DocumentSnapshot<Map<String, dynamic>>).data();
      var periods = (results[1] as QuerySnapshot<Map<String, dynamic>>).docs
        .map((doc) => AmcPeriodEntity.fromMap(doc.id, doc.data()))
        .toList()
        ..sort((a, b) => b.startDate.compareTo(a.startDate));
      var payments = (results[2] as QuerySnapshot<Map<String, dynamic>>).docs
        .map((doc) => AmcPaymentEntity.fromMap(doc.id, doc.data()))
        .toList()
        ..sort((a, b) => (b.receivedAt ?? DateTime(0)).compareTo(a.receivedAt ?? DateTime(0)));
      var amc = business?['amc'];
      String text(String key) => amc is Map && amc[key] is String ? (amc[key] as String) : '';
      return AmcOverview(
        currentPeriodId: text('currentPeriodId'),
        endDate: text('endDate'),
        paymentStatus: text('paymentStatus'),
        windowDays: AmcOverview.windowDaysFrom(amc is Map ? amc['windowDays'] : null),
        periods: periods,
        payments: payments,
      );
    });
  }
}
