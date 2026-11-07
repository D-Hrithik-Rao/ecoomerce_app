import 'map_read.dart';

class ContactInfo {
  final String name;
  final String email;
  final String phone;

  const ContactInfo({this.name = '', this.email = '', this.phone = ''});

  factory ContactInfo.fromMap(Map<String, dynamic> map) => ContactInfo(
    name: readString(map, 'name'),
    email: readString(map, 'email'),
    phone: readString(map, 'phone'),
  );

  Map<String, dynamic> toMap() => {'name': name, 'email': email, 'phone': phone};
}

class PostalAddress {
  final String line1;
  final String line2;
  final String city;
  final String state;
  final String stateCode;
  final String pin;

  const PostalAddress({
    this.line1 = '',
    this.line2 = '',
    this.city = '',
    this.state = '',
    this.stateCode = '',
    this.pin = '',
  });

  factory PostalAddress.fromMap(Map<String, dynamic> map) => PostalAddress(
    line1: readString(map, 'line1'),
    line2: readString(map, 'line2'),
    city: readString(map, 'city'),
    state: readString(map, 'state'),
    stateCode: readString(map, 'stateCode'),
    pin: readString(map, 'pin'),
  );

  Map<String, dynamic> toMap() => {
    'line1': line1,
    'line2': line2,
    'city': city,
    'state': state,
    'stateCode': stateCode,
    'pin': pin,
  };

  /// One line for lists, e.g. "12 MG Road, Pune, Maharashtra 411001".
  String get singleLine {
    var parts = [line1, line2, city].where((p) => p.trim().isNotEmpty).toList();
    var tail = [state, pin].where((p) => p.trim().isNotEmpty).join(' ');
    if (tail.isNotEmpty) parts.add(tail);
    return parts.join(', ');
  }
}

/// The fields the Super Admin edits on `Businesses/{bid}` (and mirrors to
/// `Public/profile`).
class BusinessProfile {
  final String name;
  final String legalName;
  final String gstin;
  final ContactInfo contact;
  final PostalAddress address;
  final String logoUrl;
  final String primaryColor;
  final String tenantId;
  final String androidAppId;

  const BusinessProfile({
    required this.name,
    this.legalName = '',
    this.gstin = '',
    this.contact = const ContactInfo(),
    this.address = const PostalAddress(),
    this.logoUrl = '',
    this.primaryColor = '',
    this.tenantId = '',
    this.androidAppId = '',
  });

  factory BusinessProfile.fromMap(Map<String, dynamic> map) {
    var branding = readMap(map, 'branding');
    return BusinessProfile(
      name: readString(map, 'name'),
      legalName: readString(map, 'legalName'),
      gstin: readString(map, 'gstin'),
      contact: ContactInfo.fromMap(readMap(map, 'contact')),
      address: PostalAddress.fromMap(readMap(map, 'address')),
      logoUrl: readString(branding, 'logoUrl'),
      primaryColor: readString(branding, 'primaryColor'),
      tenantId: readString(map, 'tenantId'),
      androidAppId: readString(readMap(map, 'appIds'), 'android'),
    );
  }

  /// Profile fields of the business document (no status, amc or stamps).
  Map<String, dynamic> toBusinessFields() => {
    'name': name,
    'legalName': legalName,
    'gstin': gstin,
    'contact': contact.toMap(),
    'address': address.toMap(),
    'branding': {'logoUrl': logoUrl, 'primaryColor': primaryColor},
    'tenantId': tenantId,
    'appIds': {'android': androidAppId},
  };
}

class AmcSummary {
  final String currentPeriodId;
  final String endDate;
  final String paymentStatus;
  final String state;

  /// The Super Admin's "expiring" window mirrored for the admin app; null
  /// when not written yet.
  final int ? windowDays;

  const AmcSummary({
    this.currentPeriodId = '',
    this.endDate = '',
    this.paymentStatus = '',
    this.state = 'none',
    this.windowDays,
  });

  factory AmcSummary.fromMap(Map<String, dynamic> map) => AmcSummary(
    currentPeriodId: readString(map, 'currentPeriodId'),
    endDate: readString(map, 'endDate'),
    paymentStatus: readString(map, 'paymentStatus'),
    state: readString(map, 'state', 'none'),
    windowDays: readNumOrNull(map, 'windowDays')?.toInt(),
  );

  Map<String, dynamic> toMap() => {
    'currentPeriodId': currentPeriodId,
    'endDate': endDate,
    'paymentStatus': paymentStatus,
    'state': state,
    if (windowDays != null) 'windowDays': windowDays,
  };

  bool get isUnpaid => paymentStatus == 'unpaid' || paymentStatus == 'partial';
}

/// `Businesses/{bid}` as the Super Admin sees it.
class BusinessRecord {
  final String id;
  final BusinessProfile profile;
  final String status;
  final String lockMode;
  final String lockReason;
  final AmcSummary amc;
  final DateTime ? createdAt;
  final DateTime ? updatedAt;

  const BusinessRecord({
    required this.id,
    required this.profile,
    this.status = 'active',
    this.lockMode = '',
    this.lockReason = '',
    this.amc = const AmcSummary(),
    this.createdAt,
    this.updatedAt,
  });

  factory BusinessRecord.fromMap(String id, Map<String, dynamic> map) => BusinessRecord(
    id: id,
    profile: BusinessProfile.fromMap(map),
    status: readString(map, 'status', 'active'),
    lockMode: readString(map, 'lockMode'),
    lockReason: readString(map, 'lockReason'),
    amc: AmcSummary.fromMap(readMap(map, 'amc')),
    createdAt: readDate(map, 'createdAt'),
    updatedAt: readDate(map, 'updatedAt'),
  );

  String get name => profile.name.isEmpty ? id : profile.name;
  bool get isLocked => status == 'locked';

  /// "Admin panel" / "Admin panel and store" / ''.
  String get lockModeLabel => lockModeLabelOf(lockMode);

  static String lockModeLabelOf(String mode) {
    switch (mode) {
      case 'admin':
        return 'Admin panel only';
      case 'all':
        return 'Admin panel and store';
      default:
        return '';
    }
  }
}
