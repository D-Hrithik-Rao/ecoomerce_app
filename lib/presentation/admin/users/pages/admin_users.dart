import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/presentation/admin/bloc/admin_nav_cubit.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_app_bar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/admin_users_cubit.dart';
import '../bloc/admin_users_state.dart';
import '../widgets/admin_user_filters_bar.dart';
import '../widgets/admin_user_tile.dart';
import 'admin_user_detail.dart';

/// Every registered customer and admin (from the `Users` collection) with
/// search, status and role filters. Opens [AdminUserDetailPage] to manage a
/// user and reloads when that screen reports a change.
class AdminUsersPage extends StatelessWidget {
  const AdminUsersPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => AdminUsersCubit()..load(),
      child: const _AdminUsersView(),
    );
  }
}

class _AdminUsersView extends StatefulWidget {
  const _AdminUsersView();

  @override
  State<_AdminUsersView> createState() => _AdminUsersViewState();
}

class _AdminUsersViewState extends State<_AdminUsersView> {
  final _refreshKey = GlobalKey<RefreshIndicatorState>();
  final _searchController = TextEditingController();
  bool _openingUser = false;

  static const _maxContentWidth = 1000.0;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AdminAppBar(
        title: 'Users',
        actions: [
          BlocBuilder<AdminUsersCubit, AdminUsersState>(
            builder: (context, state) => IconButton(
              tooltip: 'Refresh',
              onPressed: state is AdminUsersLoading ? null : _refresh,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ),
        ],
      ),
      body: BlocBuilder<AdminUsersCubit, AdminUsersState>(
        builder: (context, state) {
          if (state is AdminUsersLoaded) return _loaded(state);
          if (state is AdminUsersFailure) {
            return AdminErrorView(message: state.errorMessage, onRetry: _load);
          }
          return const AdminLoadingView(message: 'Loading users…');
        },
      ),
    );
  }

  /// The filters scroll with the results, so short screens (landscape, open
  /// keyboard) never run out of room.
  Widget _loaded(AdminUsersLoaded state) {
    var palette = context.palette;
    return LayoutBuilder(
      builder: (context, constraints) {
        var width = constraints.maxWidth;
        var inset = width > _maxContentWidth ? (width - _maxContentWidth) / 2 : 0.0;
        return RefreshIndicator(
          key: _refreshKey,
          color: palette.primary,
          backgroundColor: palette.secondBackground,
          onRefresh: _load,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              if (state.users.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  sliver: SliverToBoxAdapter(
                    child: AdminUserFiltersBar(state: state, searchController: _searchController),
                  ),
                ),
              _results(state, inset: inset),
            ],
          ),
        );
      },
    );
  }

  Widget _results(AdminUsersLoaded state, {required double inset}) {
    if (state.users.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: AdminEmptyView(
            icon: Icons.people_outline,
            title: 'No users yet',
            message: 'People who sign up in the app will appear here.',
          ),
        ),
      );
    }
    if (state.visibleUsers.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: AdminEmptyView(
            icon: Icons.search_off_rounded,
            title: 'No matching users',
            message: 'No user matches the current search and filters.',
            action: OutlinedButton.icon(
              onPressed: _clearFilters,
              icon: const Icon(Icons.filter_alt_off_outlined),
              label: const Text('Clear filters'),
            ),
          ),
        ),
      );
    }
    var users = state.visibleUsers;
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(16 + inset, 4, 16 + inset, 24),
      sliver: SliverList.separated(
        itemCount: users.length,
        separatorBuilder: (context, index) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          var user = users[index];
          return Card(
            key: ValueKey(user.userId),
            clipBehavior: Clip.antiAlias,
            child: AdminUserTile(
              user: user,
              isCurrentUser: state.isCurrentUser(user),
              onTap: () => _openUser(user),
            ),
          );
        },
      ),
    );
  }

  void _clearFilters() {
    _searchController.clear();
    context.read<AdminUsersCubit>().clearFilters();
  }

  Future<void> _openUser(AdminUserEntity user) async {
    // Ignores a second tap while the detail page is opening.
    if (_openingUser) return;
    _openingUser = true;
    var changed = false;
    try {
      changed = await AdminUserDetailPage.open(context, user);
    } finally {
      _openingUser = false;
    }
    if (!changed || !mounted) return;
    // Names, deleted accounts and order statuses also show on the overview
    // and in the orders list.
    _adminNav(context)?.notifyDataChanged();
    await _refresh();
  }

  /// Reload with the pull-to-refresh indicator when the list is on screen.
  Future<void> _refresh() async {
    var indicator = _refreshKey.currentState;
    if (indicator != null) {
      await indicator.show();
    } else {
      await _load();
    }
  }

  Future<void> _load() async {
    var error = await context.read<AdminUsersCubit>().load();
    if (!mounted) return;
    if (error != null) showAdminMessage(context, error, isError: true);
  }
}

/// The admin shell's navigation, or null when this page is shown outside it.
AdminNavCubit ? _adminNav(BuildContext context) {
  try {
    return context.read<AdminNavCubit>();
  } on ProviderNotFoundException {
    return null;
  }
}
