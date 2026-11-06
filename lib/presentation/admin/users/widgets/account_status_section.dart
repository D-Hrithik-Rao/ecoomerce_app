import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_notice.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';

import '../bloc/admin_user_detail_state.dart';
import '../helpers/user_display.dart';
import 'user_section_note.dart';

/// Current account status and the statuses an admin can choose
/// ([AccountStatus.assignable]), each with what it allows.
class AccountStatusSection extends StatelessWidget {
  final AdminUserDetailState state;
  final ValueChanged<AccountStatus> onSelect;

  const AccountStatusSection({
    required this.state,
    required this.onSelect,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var user = state.user;

    if (state.isDeleted) {
      return AdminSection(
        title: 'Account status',
        trailing: AccountStatusChip(status: user.accountStatus),
        child: Text(
          AccountStatus.deleted.description,
          style: TextStyle(color: palette.textPrimary),
        ),
      );
    }

    String ? lockedReason;
    if (state.isSelf) {
      lockedReason = "This is your account. You can't change its status.";
    } else if (user.isAdmin) {
      lockedReason = "An admin's account status can't be changed. Ask the Super Admin to remove their admin access first.";
    }
    var canChange = state.identityLoaded && !state.isBusy && lockedReason == null;
    // Locked or saving: the other options fade. While the signed-in account
    // is still being checked they only ignore taps.
    var fadeOthers = lockedReason != null || state.isBusy;
    var savingStatus = state.task == AdminUserTask.status ? state.pendingStatus : null;
    var statuses = AccountStatus.assignable;

    return AdminSection(
      title: 'Account status',
      trailing: AccountStatusChip(status: user.accountStatus),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const UserSectionNote(
            icon: Icons.shield_outlined,
            text: 'Controls what this person can do in the store. Firestore security rules '
              'enforce it.',
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < statuses.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _StatusOption(
              status: statuses[i],
              selected: user.accountStatus == statuses[i],
              saving: savingStatus == statuses[i],
              faded: fadeOthers && user.accountStatus != statuses[i] && savingStatus != statuses[i],
              onTap: canChange && user.accountStatus != statuses[i]
                ? () => onSelect(statuses[i])
                : null,
            ),
          ],
          if (lockedReason != null) ...[
            const SizedBox(height: 12),
            AdminNotice(
              icon: Icons.lock_outline_rounded,
              color: palette.info,
              message: lockedReason,
            ),
          ],
          if (state.statusSavedInStoreOnly) ...[
            const SizedBox(height: 12),
            AdminNotice(
              icon: Icons.warning_amber_rounded,
              color: user.accountStatus == AccountStatus.disabled ? palette.warning : palette.info,
              title: user.accountStatus.storeOnlyTitle,
              message: user.accountStatus.storeOnlyMessage,
            ),
          ],
        ],
      ),
    );
  }
}

/// One selectable status: radio mark, colored dot, label and description.
class _StatusOption extends StatelessWidget {
  final AccountStatus status;
  final bool selected;
  final bool saving;

  /// Shown faded because it cannot be chosen right now.
  final bool faded;

  /// Null when the option cannot be chosen (current status, locked or busy).
  final VoidCallback ? onTap;

  const _StatusOption({
    required this.status,
    required this.selected,
    required this.saving,
    required this.faded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var radius = BorderRadius.circular(10);

    Widget mark = Icon(
      selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      color: selected ? palette.primary : palette.textMuted,
    );
    if (saving) {
      mark = Padding(
        padding: const EdgeInsets.all(2),
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2, color: palette.primary),
        ),
      );
    }

    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      enabled: onTap != null,
      child: Opacity(
        opacity: faded ? 0.6 : 1,
        child: Material(
          color: selected
            ? palette.primary.withValues(alpha: context.isDarkMode ? 0.18 : 0.08)
            : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: selected ? palette.primary : palette.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  mark,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: accountStatusColor(context, status),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                saving ? '${status.label} · saving…' : status.label,
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          status.description,
                          style: TextStyle(color: palette.textMuted, fontSize: 13, height: 1.35),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
