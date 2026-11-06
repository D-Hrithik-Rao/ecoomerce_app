import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/presentation/admin/orders/widgets/admin_notice.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

import '../bloc/admin_user_detail_state.dart';
import 'user_section_note.dart';

/// Whether the user is an admin, with the grant / revoke action. Not
/// available on the signed-in admin's own account.
class AdminAccessSection extends StatelessWidget {
  final AdminUserDetailState state;

  /// Called with true to grant admin access, false to revoke it.
  final ValueChanged<bool> onChange;

  const AdminAccessSection({
    required this.state,
    required this.onChange,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var user = state.user;
    var isAdmin = user.isAdmin;

    Widget action;
    if (state.isSelf) {
      action = AdminNotice(
        icon: Icons.lock_outline_rounded,
        color: palette.info,
        message: "This is your account. You can't change your own admin access.",
      );
    } else if (!isAdmin && user.accountStatus != AccountStatus.active) {
      action = AdminNotice(
        icon: Icons.info_outline_rounded,
        color: palette.info,
        message: 'Restore full access to this account before granting admin access.',
      );
    } else {
      var enabled = state.identityLoaded && !state.isBusy;
      action = Align(
        alignment: Alignment.centerLeft,
        child: _RoleButton(
          isAdmin: isAdmin,
          saving: state.task == AdminUserTask.role,
          onPressed: enabled ? () => onChange(!isAdmin) : null,
        ),
      );
    }

    return AdminSection(
      title: 'Admin access',
      trailing: isAdmin ? StatusPill(label: 'Admin', color: palette.primary) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isAdmin ? Icons.admin_panel_settings_outlined : Icons.person_outline_rounded,
                size: 20,
                color: palette.icon,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isAdmin
                    ? 'Can sign in to this dashboard and manage orders, products, categories and users.'
                    : 'Customer account without access to this dashboard.',
                  style: TextStyle(color: palette.textPrimary, height: 1.35),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const UserSectionNote(
            icon: Icons.login_rounded,
            text: 'The user must sign out and sign in again for a change to take effect. '
              'Granting and revoking access needs the admin Cloud Functions.',
          ),
          const SizedBox(height: 12),
          action,
        ],
      ),
    );
  }
}

class _RoleButton extends StatelessWidget {
  final bool isAdmin;
  final bool saving;
  final VoidCallback ? onPressed;

  const _RoleButton({required this.isAdmin, required this.saving, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    Widget icon = Icon(
      isAdmin ? Icons.remove_moderator_outlined : Icons.admin_panel_settings_outlined,
      size: 18,
    );
    if (saving) {
      icon = SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2, color: palette.textMuted),
      );
    }
    var label = Text(saving ? 'Saving…' : (isAdmin ? 'Revoke admin access' : 'Grant admin access'));

    if (isAdmin) {
      return OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.danger,
          side: BorderSide(color: onPressed == null ? palette.border : palette.danger),
          minimumSize: const Size(0, 44),
        ),
        onPressed: onPressed,
        icon: icon,
        label: label,
      );
    }
    return FilledButton.icon(
      style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
      onPressed: onPressed,
      icon: icon,
      label: label,
    );
  }
}
