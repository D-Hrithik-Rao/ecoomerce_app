import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/presentation/admin/orders/widgets/admin_notice.dart';
import 'package:flutter/material.dart';

import '../helpers/user_display.dart';
import 'admin_user_avatar.dart';
import 'admin_user_badges.dart';

/// Avatar, name, email and labels at the top of the user detail screen.
class UserHeaderCard extends StatelessWidget {
  final AdminUserEntity user;

  /// Marks the signed-in admin's own account with "You".
  final bool isSelf;

  const UserHeaderCard({
    required this.user,
    this.isSelf = false,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var email = user.email.trim();
    var showEmail = user.displayName.isNotEmpty && email.isNotEmpty;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AdminUserAvatar(user: user, size: 64),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.headline,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (showEmail) ...[
                        const SizedBox(height: 2),
                        Text(
                          email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: palette.textMuted, fontSize: 14),
                        ),
                      ],
                      const SizedBox(height: 10),
                      AdminUserBadges(user: user, isCurrentUser: isSelf),
                    ],
                  ),
                ),
              ],
            ),
            if (user.isDeleted) ...[
              const SizedBox(height: 14),
              AdminNotice(
                icon: Icons.person_off_outlined,
                color: palette.warning,
                message: 'This account was deleted. Only its order history is kept as a business '
                  'record, and it can no longer be changed.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}
