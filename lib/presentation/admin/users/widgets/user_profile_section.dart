import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:flutter/material.dart';

import '../helpers/user_display.dart';
import 'user_section_note.dart';

/// Profile fields of a user, with the "Edit profile" button. Only what an
/// admin needs is shown: no tokens or internal ids beyond the user ID.
class UserProfileSection extends StatelessWidget {
  final AdminUserEntity user;

  /// Shows the "Edit profile" button (hidden for deleted accounts).
  final bool editable;

  /// Opens the editor; null disables the button (e.g. while saving).
  final VoidCallback ? onEdit;

  const UserProfileSection({
    required this.user,
    this.editable = true,
    this.onEdit,
    super.key
  });

  static String _orDash(String value) {
    var text = value.trim();
    return text.isEmpty ? '—' : text;
  }

  @override
  Widget build(BuildContext context) {
    return AdminSection(
      title: 'Profile',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminInfoRow(label: 'First name', value: _orDash(user.firstName)),
          AdminInfoRow(label: 'Last name', value: _orDash(user.lastName)),
          AdminInfoRow(label: 'Email', value: _orDash(user.email)),
          AdminInfoRow(label: 'Gender', value: user.genderLabel),
          AdminInfoRow(label: 'Age', value: user.ageLabel),
          AdminInfoRow(label: 'User ID', value: user.userId),
          const SizedBox(height: 10),
          const UserSectionNote(
            icon: Icons.lock_outline_rounded,
            text: "The email can't be changed here: the sign-in email is managed by Firebase "
              'Authentication.',
          ),
          if (editable) ...[
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Edit profile'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
