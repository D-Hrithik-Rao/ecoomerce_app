import 'map_read.dart';

/// `Businesses/{bid}/AdminKeys/{hash}`. The plain key is never stored.
class AdminKeyRecord {
  final String id;
  final String last4;
  final String label;
  final String boundEmail;
  final String status;
  final DateTime ? expiresAt;
  final DateTime ? createdAt;
  final String usedBy;
  final DateTime ? usedAt;
  final DateTime ? revokedAt;

  const AdminKeyRecord({
    required this.id,
    required this.last4,
    this.label = '',
    this.boundEmail = '',
    this.status = 'unused',
    this.expiresAt,
    this.createdAt,
    this.usedBy = '',
    this.usedAt,
    this.revokedAt,
  });

  factory AdminKeyRecord.fromMap(String id, Map<String, dynamic> map) => AdminKeyRecord(
    id: id,
    last4: readString(map, 'last4'),
    label: readString(map, 'label'),
    boundEmail: readString(map, 'boundEmail'),
    status: readString(map, 'status', 'unused'),
    expiresAt: readDate(map, 'expiresAt'),
    createdAt: readDate(map, 'createdAt'),
    usedBy: readString(map, 'usedBy'),
    usedAt: readDate(map, 'usedAt'),
    revokedAt: readDate(map, 'revokedAt'),
  );

  /// Status shown in lists: an unused key past its expiry shows `expired`.
  String displayStatus(DateTime now) {
    if (status == 'unused' && expiresAt != null && !now.isBefore(expiresAt!)) return 'expired';
    return status;
  }

  bool canRevoke(DateTime now) => status == 'unused';
}

/// `Businesses/{bid}/Admins/{uid}`: the registry of activated admins.
class BusinessAdminRecord {
  final String uid;
  final String email;
  final String name;
  final String keyId;
  final String status;
  final DateTime ? activatedAt;
  final DateTime ? removedAt;

  const BusinessAdminRecord({
    required this.uid,
    this.email = '',
    this.name = '',
    this.keyId = '',
    this.status = 'active',
    this.activatedAt,
    this.removedAt,
  });

  factory BusinessAdminRecord.fromMap(String id, Map<String, dynamic> map) => BusinessAdminRecord(
    uid: readString(map, 'uid', id),
    email: readString(map, 'email'),
    name: readString(map, 'name'),
    keyId: readString(map, 'keyId'),
    status: readString(map, 'status', 'active'),
    activatedAt: readDate(map, 'activatedAt'),
    removedAt: readDate(map, 'removedAt'),
  );

  bool get isActive => status == 'active';
}

/// `Businesses/{bid}/AmcPeriods/{periodId}`.
class AmcPeriod {
  final String id;
  final String startDate;
  final String endDate;
  final num amount;
  final num paidAmount;
  final String paymentStatus;
  final String notes;
  final String paymentLinkUrl;
  final DateTime ? createdAt;

  const AmcPeriod({
    required this.id,
    required this.startDate,
    required this.endDate,
    required this.amount,
    this.paidAmount = 0,
    this.paymentStatus = 'unpaid',
    this.notes = '',
    this.paymentLinkUrl = '',
    this.createdAt,
  });

  factory AmcPeriod.fromMap(String id, Map<String, dynamic> map) => AmcPeriod(
    id: id,
    startDate: readString(map, 'startDate'),
    endDate: readString(map, 'endDate'),
    amount: readNum(map, 'amount'),
    paidAmount: readNum(map, 'paidAmount'),
    paymentStatus: readString(map, 'paymentStatus', 'unpaid'),
    notes: readString(map, 'notes'),
    paymentLinkUrl: readString(map, 'paymentLinkUrl'),
    createdAt: readDate(map, 'createdAt'),
  );

  num get outstanding => (amount - paidAmount) < 0 ? 0 : amount - paidAmount;
}

/// `Businesses/{bid}/AmcPayments/{paymentId}`.
class AmcPayment {
  final String id;
  final String periodId;
  final num amount;
  final String mode;
  final String reference;
  final DateTime ? receivedAt;
  final String receiptNo;
  final DateTime ? createdAt;

  const AmcPayment({
    required this.id,
    required this.periodId,
    required this.amount,
    required this.mode,
    this.reference = '',
    this.receivedAt,
    this.receiptNo = '',
    this.createdAt,
  });

  factory AmcPayment.fromMap(String id, Map<String, dynamic> map) => AmcPayment(
    id: id,
    periodId: readString(map, 'periodId'),
    amount: readNum(map, 'amount'),
    mode: readString(map, 'mode'),
    reference: readString(map, 'reference'),
    receivedAt: readDate(map, 'receivedAt'),
    receiptNo: readString(map, 'receiptNo'),
    createdAt: readDate(map, 'createdAt'),
  );

  static const modes = ['bank', 'upi', 'cash', 'cheque', 'razorpay_link'];

  static String modeLabel(String mode) {
    switch (mode) {
      case 'bank':
        return 'Bank transfer';
      case 'upi':
        return 'UPI';
      case 'cash':
        return 'Cash';
      case 'cheque':
        return 'Cheque';
      case 'razorpay_link':
        return 'Razorpay link';
      default:
        return mode;
    }
  }
}

/// `Businesses/{bid}/Settings/store`.
class StoreSettingsRecord {
  final num shippingFee;
  final num ? freeShippingAbove;
  final String contactEmail;
  final String contactPhone;

  const StoreSettingsRecord({
    this.shippingFee = 99,
    this.freeShippingAbove,
    this.contactEmail = '',
    this.contactPhone = '',
  });

  factory StoreSettingsRecord.fromMap(Map<String, dynamic> map) => StoreSettingsRecord(
    shippingFee: readNum(map, 'shippingFee', 99),
    freeShippingAbove: readNumOrNull(map, 'freeShippingAbove'),
    contactEmail: readString(map, 'contactEmail'),
    contactPhone: readString(map, 'contactPhone'),
  );
}

/// `IntegrationCatalog/{providerId}`.
class CatalogEntry {
  final String id;
  final String name;
  final String category;
  final String status;
  final bool needsKeys;
  final String description;

  const CatalogEntry({
    required this.id,
    required this.name,
    required this.category,
    required this.status,
    this.needsKeys = false,
    this.description = '',
  });

  factory CatalogEntry.fromMap(String id, Map<String, dynamic> map) => CatalogEntry(
    id: id,
    name: readString(map, 'name', id),
    category: readString(map, 'category'),
    status: readString(map, 'status', 'coming_soon'),
    needsKeys: readBool(map, 'needsKeys'),
    description: readString(map, 'description'),
  );

  bool get isAvailable => status == 'available';

  /// The v1 catalog (MULTI_BUSINESS_SPEC.md §5, "Catalog seed").
  static const seed = [
    CatalogEntry(id: 'cod', name: 'Cash on Delivery', category: 'payment', status: 'available',
      description: 'Customers pay in cash when the order is delivered.'),
    CatalogEntry(id: 'razorpay', name: 'Razorpay', category: 'payment', status: 'coming_soon', needsKeys: true,
      description: 'Online payments (cards, UPI, net banking).'),
    CatalogEntry(id: 'shiprocket', name: 'Shiprocket', category: 'shipping', status: 'coming_soon', needsKeys: true,
      description: 'Courier aggregation and shipping labels.'),
    CatalogEntry(id: 'unicommerce', name: 'Unicommerce', category: 'oms', status: 'coming_soon', needsKeys: true,
      description: 'Order and inventory management.'),
  ];
}

/// `Businesses/{bid}/Integrations/{providerId}` (non-secret fields).
class IntegrationRecord {
  final String providerId;
  final bool allowed;
  final String keysManagedBy;
  final bool enabled;
  final String status;

  const IntegrationRecord({
    required this.providerId,
    this.allowed = false,
    this.keysManagedBy = 'admin',
    this.enabled = false,
    this.status = 'off',
  });

  factory IntegrationRecord.fromMap(String id, Map<String, dynamic> map) => IntegrationRecord(
    providerId: readString(map, 'providerId', id),
    allowed: readBool(map, 'allowed'),
    keysManagedBy: readString(map, 'keysManagedBy', 'admin'),
    enabled: readBool(map, 'enabled'),
    status: readString(map, 'status', 'off'),
  );
}

/// `PlatformSettings/branding` (public).
class PlatformBranding {
  static const defaultPlatformName = 'Your Platform';
  static const defaultCopyright = '© 2026 Your Platform. All rights reserved.';

  final String platformName;
  final String logoUrl;
  final String copyrightText;
  final String poweredByText;
  final String supportEmail;
  final String supportPhone;
  final String termsUrl;
  final String privacyUrl;

  const PlatformBranding({
    this.platformName = defaultPlatformName,
    this.logoUrl = '',
    this.copyrightText = defaultCopyright,
    this.poweredByText = '',
    this.supportEmail = '',
    this.supportPhone = '',
    this.termsUrl = '',
    this.privacyUrl = '',
  });

  factory PlatformBranding.fromMap(Map<String, dynamic> map) {
    var name = readString(map, 'platformName').trim();
    return PlatformBranding(
      platformName: name.isEmpty ? defaultPlatformName : name,
      logoUrl: readString(map, 'logoUrl'),
      copyrightText: readString(map, 'copyrightText', defaultCopyright),
      poweredByText: readString(map, 'poweredByText'),
      supportEmail: readString(map, 'supportEmail'),
      supportPhone: readString(map, 'supportPhone'),
      termsUrl: readString(map, 'termsUrl'),
      privacyUrl: readString(map, 'privacyUrl'),
    );
  }

  Map<String, dynamic> toMap() => {
    'platformName': platformName,
    'logoUrl': logoUrl,
    'copyrightText': copyrightText,
    'poweredByText': poweredByText,
    'supportEmail': supportEmail,
    'supportPhone': supportPhone,
    'termsUrl': termsUrl,
    'privacyUrl': privacyUrl,
  };

  /// "© {copyrightText} · Powered by {platformName}". A copyright text that
  /// already starts with © is not given a second one; [poweredByText], when
  /// set, replaces the "Powered by" part.
  String get footer {
    var copyright = copyrightText.trim().replaceFirst(RegExp(r'^©\s*'), '');
    var powered = poweredByText.trim().isNotEmpty ? poweredByText.trim() : 'Powered by $platformName';
    return copyright.isEmpty ? powered : '© $copyright · $powered';
  }
}

/// `PlatformSettings/defaults` (Super Admin only).
class PlatformDefaults {
  final List<int> reminderDaysBefore;
  final int reminderRepeatAfterDays;
  final int keyExpiryDays;
  final num defaultShippingFee;

  const PlatformDefaults({
    this.reminderDaysBefore = const [30, 15, 7, 1, 0],
    this.reminderRepeatAfterDays = 7,
    this.keyExpiryDays = 30,
    this.defaultShippingFee = 99,
  });

  factory PlatformDefaults.fromMap(Map<String, dynamic> map) {
    var days = map['reminderDaysBefore'];
    int asInt(String key, int fallback) {
      var value = map[key];
      return value is num ? value.toInt() : fallback;
    }

    return PlatformDefaults(
      reminderDaysBefore: days is List ? days.whereType<num>().map((d) => d.toInt()).toList() : const [30, 15, 7, 1, 0],
      reminderRepeatAfterDays: asInt('reminderRepeatAfterDays', 7),
      keyExpiryDays: asInt('keyExpiryDays', 30),
      defaultShippingFee: readNum(map, 'defaultShippingFee', 99),
    );
  }

  Map<String, dynamic> toMap() => {
    'reminderDaysBefore': reminderDaysBefore,
    'reminderRepeatAfterDays': reminderRepeatAfterDays,
    'keyExpiryDays': keyExpiryDays,
    'defaultShippingFee': defaultShippingFee,
  };
}

/// An entry of `PlatformAuditLog` or `Businesses/{bid}/AuditLog`.
class AuditEntry {
  final String id;
  final String action;
  final String actorUid;
  final String actorRole;
  final String businessId;
  final String targetType;
  final String targetId;
  final Map<String, dynamic> details;
  final DateTime ? createdAt;

  const AuditEntry({
    required this.id,
    required this.action,
    this.actorUid = '',
    this.actorRole = '',
    this.businessId = '',
    this.targetType = '',
    this.targetId = '',
    this.details = const {},
    this.createdAt,
  });

  factory AuditEntry.fromMap(String id, Map<String, dynamic> map) {
    var target = readMap(map, 'target');
    return AuditEntry(
      id: id,
      action: readString(map, 'action'),
      actorUid: readString(map, 'actorUid'),
      actorRole: readString(map, 'actorRole'),
      businessId: readString(map, 'businessId'),
      targetType: readString(target, 'type'),
      targetId: readString(target, 'id'),
      details: readMap(map, 'details'),
      createdAt: readDate(map, 'createdAt'),
    );
  }

  /// Short "key: value" summary of [details] for lists.
  String get detailsSummary => details.entries
    .where((e) => e.value != null && '${e.value}'.isNotEmpty)
    .map((e) => '${e.key}: ${e.value}')
    .join(' · ');
}
