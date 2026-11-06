import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:flutter/material.dart';

import '../helpers/user_display.dart';
import 'admin_user_avatar.dart';
import 'admin_user_badges.dart';

/// One user in the admin users list: avatar, name, email, account status
/// and the "Admin" / "You" labels. It has no card of its own: wrap it in a
/// `Card` in lists.
class AdminUserTile extends StatelessWidget {
  final AdminUserEntity user;

  /// Marks the signed-in admin's own account with "You".
  final bool isCurrentUser;
  final VoidCallback ? onTap;

  const AdminUserTile({
    required this.user,
    this.isCurrentUser = false,
    this.onTap,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var email = user.email.trim();
    var showEmail = user.displayName.isNotEmpty && email.isNotEmpty;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            AdminUserAvatar(user: user, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (showEmail) ...[
                    const SizedBox(height: 2),
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.textMuted, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 8),
                  AdminUserBadges(user: user, isCurrentUser: isCurrentUser),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, color: palette.iconMuted),
          ],
        ),
      ),
    );
  }
}
