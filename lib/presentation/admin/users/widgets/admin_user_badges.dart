import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

/// Account status, "Admin" and "You" labels of a user. Wraps onto a second
/// line on narrow screens.
class AdminUserBadges extends StatelessWidget {
  final AdminUserEntity user;

  /// Marks the signed-in admin's own account.
  final bool isCurrentUser;

  const AdminUserBadges({
    required this.user,
    this.isCurrentUser = false,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        AccountStatusChip(status: user.accountStatus),
        if (user.isAdmin) StatusPill(label: 'Admin', color: palette.primary),
        if (isCurrentUser) StatusPill(label: 'You', color: palette.info),
      ],
    );
  }
}
