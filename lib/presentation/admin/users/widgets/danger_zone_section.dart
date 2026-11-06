import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_notice.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:flutter/material.dart';

import '../bloc/admin_user_detail_state.dart';

/// Account deletion. Needs Cloud Functions: while they are disabled
/// ([deleteAvailable] false, the Spark plan) the button is hidden and the
/// section says "Available after upgrade". Not offered for your own account
/// or for admins.
class DangerZoneSection extends StatelessWidget {
  final AdminUserDetailState state;
  final VoidCallback onDelete;
  final bool deleteAvailable;

  const DangerZoneSection({
    required this.state,
    required this.onDelete,
    this.deleteAvailable = false,
    super.key
  });

  static const upgradeNotice = 'Available after upgrade.';

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var user = state.user;
    var deleting = state.task == AdminUserTask.delete;
    var enabled = deleteAvailable && state.identityLoaded && !state.isBusy && !state.isSelf && !user.isAdmin;

    Widget ? notice;
    if (!deleteAvailable) {
      notice = AdminNotice(
        icon: Icons.upgrade_rounded,
        color: palette.info,
        message: upgradeNotice,
      );
    } else if (state.isSelf) {
      notice = AdminNotice(
        icon: Icons.lock_outline_rounded,
        color: palette.info,
        message: "You can't delete your own account.",
      );
    } else if (user.isAdmin) {
      notice = AdminNotice(
        icon: Icons.admin_panel_settings_outlined,
        color: palette.warning,
        message: 'This user is an admin. Ask the Super Admin to remove their admin access before deleting the account.',
      );
    }

    Widget icon = const Icon(Icons.delete_forever_outlined, size: 18);
    if (deleting) {
      icon = SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2, color: palette.textMuted),
      );
    }

    return AdminSection(
      title: 'Danger zone',
      trailing: Icon(Icons.warning_amber_rounded, size: 20, color: palette.danger),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Deleting the account permanently removes the Firebase sign-in account, the profile, '
            'the cart and the favorites. Orders are kept as business records. This needs the admin '
            'Cloud Functions.',
            style: TextStyle(color: palette.textPrimary, height: 1.4),
          ),
          if (notice != null) ...[
            const SizedBox(height: 12),
            notice,
          ],
          if (deleteAvailable && !state.isSelf) ...[
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.danger,
                  side: BorderSide(color: enabled ? palette.danger : palette.border),
                  minimumSize: const Size(0, 44),
                ),
                onPressed: enabled ? onDelete : null,
                icon: icon,
                label: Text(deleting ? 'Deleting…' : 'Delete account'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
