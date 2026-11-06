/// What the store app shows about the platform and the business: names,
/// logos, contacts and the copyright line. Read from
/// `PlatformSettings/branding`, `Businesses/{bid}/Public/profile` and
/// `Businesses/{bid}/Settings/store`; every value falls back to [defaults]
/// (the bundled Babli artwork and the placeholder platform texts of
/// MULTI_BUSINESS_SPEC.md §1 R10) when a document can't be read.
class BrandingEntity {
  static const defaultPlatformName = 'Your Platform';
  static const defaultCopyrightText = '© 2026 Your Platform. All rights reserved.';
  static const defaultBusinessName = 'Babli Fashions';

  // PlatformSettings/branding
  final String platformName;
  final String copyrightText;
  final String poweredByText;
  final String platformLogoUrl;
  final String supportEmail;
  final String supportPhone;
  final String termsUrl;
  final String privacyUrl;

  // Businesses/{bid}/Public/profile
  final String businessName;

  /// Empty: the bundled logo.
  final String businessLogoUrl;

  /// `#RRGGBB` or empty. Not applied to the theme in v1.
  final String primaryColor;
  final String storeStatus;
  final String lockMode;
  final String businessSupportEmail;
  final String businessSupportPhone;

  // Businesses/{bid}/Settings/store
  final String contactEmail;
  final String contactPhone;

  const BrandingEntity({
    this.platformName = defaultPlatformName,
    this.copyrightText = defaultCopyrightText,
    this.poweredByText = '',
    this.platformLogoUrl = '',
    this.supportEmail = '',
    this.supportPhone = '',
    this.termsUrl = '',
    this.privacyUrl = '',
    this.businessName = defaultBusinessName,
    this.businessLogoUrl = '',
    this.primaryColor = '',
    this.storeStatus = 'active',
    this.lockMode = '',
    this.businessSupportEmail = '',
    this.businessSupportPhone = '',
    this.contactEmail = '',
    this.contactPhone = '',
  });

  static const defaults = BrandingEntity();

  /// Built from the three documents; null or missing values keep the
  /// defaults.
  factory BrandingEntity.fromDocuments({
    Map<String, dynamic> ? platform,
    Map<String, dynamic> ? profile,
    Map<String, dynamic> ? store,
  }) {
    String text(Map<String, dynamic> ? data, String key, String fallback) {
      var value = data?[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : fallback;
    }

    String url(Map<String, dynamic> ? data, String key) {
      var value = text(data, key, '');
      return value.startsWith('https://') ? value : '';
    }

    return BrandingEntity(
      platformName: text(platform, 'platformName', defaultPlatformName),
      // An empty copyright is allowed by the rules, so only a missing one
      // falls back.
      copyrightText: platform?['copyrightText'] is String ? (platform!['copyrightText'] as String).trim() : defaultCopyrightText,
      poweredByText: text(platform, 'poweredByText', ''),
      platformLogoUrl: url(platform, 'logoUrl'),
      supportEmail: text(platform, 'supportEmail', ''),
      supportPhone: text(platform, 'supportPhone', ''),
      termsUrl: url(platform, 'termsUrl'),
      privacyUrl: url(platform, 'privacyUrl'),
      businessName: text(profile, 'name', defaultBusinessName),
      businessLogoUrl: url(profile, 'logoUrl'),
      primaryColor: text(profile, 'primaryColor', ''),
      storeStatus: text(profile, 'status', 'active'),
      lockMode: text(profile, 'lockMode', ''),
      businessSupportEmail: text(profile, 'supportEmail', ''),
      businessSupportPhone: text(profile, 'supportPhone', ''),
      contactEmail: text(store, 'contactEmail', ''),
      contactPhone: text(store, 'contactPhone', ''),
    );
  }

  /// `© 2026 Your Platform. All rights reserved. · Powered by Your Platform`.
  /// The © is added only when the copyright text does not start with it.
  String get footerText {
    var copyright = copyrightText.trim();
    if (copyright.isNotEmpty && !copyright.startsWith('©')) copyright = '© $copyright';
    var powered = poweredByText.isNotEmpty ? poweredByText : 'Powered by $platformName';
    return copyright.isEmpty ? powered : '$copyright · $powered';
  }

  /// How to reach the platform: "support@x.com, +91 …", or
  /// "your platform provider" when no contact is set.
  String get platformSupport {
    var parts = [supportEmail, supportPhone].where((v) => v.isNotEmpty).toList();
    if (parts.isNotEmpty) return parts.join(', ');
    return platformName == defaultPlatformName ? 'your platform provider' : platformName;
  }

  /// The store's own contact for shoppers: Settings/store first, then the
  /// public profile.
  String get storeContact {
    var email = contactEmail.isNotEmpty ? contactEmail : businessSupportEmail;
    var phone = contactPhone.isNotEmpty ? contactPhone : businessSupportPhone;
    return [email, phone].where((v) => v.isNotEmpty).join(', ');
  }

  /// True when the Super Admin locked the store for everyone.
  bool get closedForEveryone => storeStatus == 'locked' && lockMode == 'all';
}
