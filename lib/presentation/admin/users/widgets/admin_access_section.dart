import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

import '../bloc/admin_user_detail_state.dart';
import 'user_section_note.dart';

/// Whether the user is an admin. Read-only: admins are added only by
/// activating an admin key from the Super Admin, and removed by the Super
/// Admin.
class AdminAccessSection extends StatelessWidget {
  final AdminUserDetailState state;

  const AdminAccessSection({required this.state, super.key});

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var isAdmin = state.user.isAdmin;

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
            icon: Icons.key_outlined,
            text: 'Admins are added only with an admin key from the Super Admin, '
              'and removed by the Super Admin.',
          ),
        ],
      ),
    );
  }
}
