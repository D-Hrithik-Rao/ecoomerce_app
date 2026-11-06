import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/widgets/status_chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/admin_user_filter.dart';
import '../bloc/admin_users_cubit.dart';
import '../bloc/admin_users_state.dart';

/// Search field, status and role chips (with the number of matching users)
/// and the result count above the admin users list.
class AdminUserFiltersBar extends StatelessWidget {
  final AdminUsersLoaded state;
  final TextEditingController searchController;

  const AdminUserFiltersBar({
    required this.state,
    required this.searchController,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var cubit = context.read<AdminUsersCubit>();
    var filter = state.filter;

    var total = state.users.length;
    var shown = state.visibleUsers.length;
    var countLabel = filter.isActive
      ? '$shown of ${AdminFormat.plural(total, 'user')}'
      : AdminFormat.plural(total, 'user');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: _searchField(context, cubit),
        ),
        const SizedBox(height: 10),
        _ChoiceRow(
          label: 'Status',
          children: [
            _FilterChoice(
              label: 'All',
              count: state.countForStatus(null),
              selected: !filter.hasStatus,
              onSelected: () => cubit.setStatus(null),
            ),
            for (var status in AccountStatus.assignable)
              _FilterChoice(
                label: status.label,
                count: state.countForStatus(status),
                selected: filter.status == status,
                dotColor: accountStatusColor(context, status),
                onSelected: () => cubit.setStatus(status),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _ChoiceRow(
          label: 'Role',
          children: [
            for (var role in AdminUserRoleFilter.values)
              _FilterChoice(
                label: role.label,
                count: state.countForRole(role),
                selected: filter.role == role,
                onSelected: () => cubit.setRole(role),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    countLabel,
                    style: TextStyle(color: palette.textMuted, fontSize: 13),
                  ),
                ),
                if (filter.isActive)
                  TextButton(
                    onPressed: () {
                      searchController.clear();
                      cubit.clearFilters();
                    },
                    child: const Text('Clear filters'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _searchField(BuildContext context, AdminUsersCubit cubit) {
    var palette = context.palette;
    var radius = BorderRadius.circular(10);
    return TextField(
      controller: searchController,
      onChanged: cubit.search,
      textInputAction: TextInputAction.search,
      autocorrect: false,
      enableSuggestions: false,
      cursorColor: palette.primary,
      style: TextStyle(color: palette.textPrimary),
      decoration: InputDecoration(
        hintText: 'Name, email or user ID',
        hintStyle: TextStyle(color: palette.hint, fontSize: 14),
        prefixIcon: Icon(Icons.search_rounded, color: palette.iconMuted),
        suffixIcon: searchController.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Clear search',
              icon: Icon(Icons.close_rounded, color: palette.iconMuted),
              onPressed: () {
                searchController.clear();
                cubit.search('');
              },
            ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: palette.primary, width: 1.5),
        ),
      ),
    );
  }
}

/// A labelled row of chips that scrolls sideways on narrow screens.
class _ChoiceRow extends StatelessWidget {
  final String label;
  final List<Widget> children;

  const _ChoiceRow({required this.label, required this.children});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 52),
            child: Text(
              label,
              style: TextStyle(
                color: context.palette.textMuted,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

class _FilterChoice extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onSelected;
  final Color ? dotColor;

  const _FilterChoice({
    required this.label,
    required this.count,
    required this.selected,
    required this.onSelected,
    this.dotColor,
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onSelected(),
        avatar: dotColor == null
          ? null
          : Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
                border: Border.all(color: palette.outlineStrong, width: 0.5),
              ),
            ),
        label: Text(
          '$label · $count',
          style: TextStyle(
            color: palette.textEmphasis,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
        tooltip: '$label: ${AdminFormat.plural(count, 'user')}',
      ),
    );
  }
}
