import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:flutter/material.dart';

/// Navigation or content callback supplied by the app that hosts the admin
/// screens.
typedef AdminHostNavigation = void Function(BuildContext context);

/// What the admin widget kit needs from the app around it, so the kit never
/// imports shopper pages. The store app registers its implementation in
/// get_it (lib/presentation/session/store_admin_host.dart); another app
/// (e.g. the Super Admin app) registers its own or uses the defaults.
class AdminHost {
  /// "View store" in the account menu. Null hides the menu item.
  final AdminHostNavigation ? openStore;

  /// After the admin signed out. Default: back to the first route.
  final AdminHostNavigation ? _onSignedOut;

  /// Leaves the admin area when access is refused ("Go to the store").
  /// Default: back to the first route.
  final AdminHostNavigation ? _leaveAdmin;

  /// Live preview of a banner in the banner editor. Null hides the preview.
  final Widget Function(BuildContext context, BannerEntity banner) ? bannerPreview;

  const AdminHost({
    this.openStore,
    AdminHostNavigation ? onSignedOut,
    AdminHostNavigation ? leaveAdmin,
    this.bannerPreview,
  }) : _onSignedOut = onSignedOut,
       _leaveAdmin = leaveAdmin;

  /// The registered host, or the defaults when none is registered.
  static AdminHost get current => sl.isRegistered<AdminHost>() ? sl<AdminHost>() : const AdminHost();

  void signedOut(BuildContext context) => (_onSignedOut ?? _toFirstRoute)(context);

  void leaveAdmin(BuildContext context) => (_leaveAdmin ?? _toFirstRoute)(context);

  static void _toFirstRoute(BuildContext context) {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }
}
