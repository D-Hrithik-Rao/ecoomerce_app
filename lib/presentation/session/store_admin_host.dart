import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/domain/auth/entity/session_role.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_host.dart';
import 'package:babli_fashion/presentation/home/widgets/promo_banners.dart';

import 'session_resolver.dart';

/// How the admin screens connect to this store app: "View store" opens the
/// shop on top of the dashboard, signing out and leaving go through
/// [SessionResolver], and the banner editor previews with the store's own
/// [BannerCard].
AdminHost storeAdminHost({SessionResolver resolver = const SessionResolver()}) {
  return AdminHost(
    openStore: (context) => AppNavigator.push(context, resolver.destinationFor(SessionRole.customer)),
    onSignedOut: resolver.afterSignOut,
    leaveAdmin: resolver.openStoreFront,
    bannerPreview: (context, banner) => BannerCard(banner: banner, interactive: false),
  );
}
