import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/entities/admin_order.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:babli_fashion/domain/auth/entity/account_status.dart';
import 'package:babli_fashion/presentation/admin/orders/pages/admin_order_detail.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_app_bar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/admin_user_detail_cubit.dart';
import '../bloc/admin_user_detail_state.dart';
import '../bloc/admin_user_orders_cubit.dart';
import '../bloc/admin_user_orders_state.dart';
import '../helpers/user_display.dart';
import '../widgets/account_status_section.dart';
import '../widgets/admin_access_section.dart';
import '../widgets/danger_zone_section.dart';
import '../widgets/edit_user_profile_dialog.dart';
import '../widgets/user_header_card.dart';
import '../widgets/user_orders_section.dart';
import '../widgets/user_profile_section.dart';

/// Everything an admin manages for one user: profile, account status, admin
/// access, order history and account deletion. Pops with `true` when
/// something changed (also on system back), otherwise with false or null;
/// use [open] to push it and await that result.
class AdminUserDetailPage extends StatelessWidget {
  final AdminUserEntity user;
  const AdminUserDetailPage({required this.user, super.key});

  /// Pushes the page; completes with true when something changed, so the
  /// caller can reload its data.
  static Future<bool> open(BuildContext context, AdminUserEntity user) async {
    var changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (context) => AdminUserDetailPage(user: user)),
    );
    return changed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (context) => AdminUserDetailCubit(user)),
        BlocProvider(create: (context) => AdminUserOrdersCubit(userId: user.userId)),
      ],
      child: const _AdminUserDetailView(),
    );
  }
}

class _AdminUserDetailView extends StatefulWidget {
  const _AdminUserDetailView();

  @override
  State<_AdminUserDetailView> createState() => _AdminUserDetailViewState();
}

class _AdminUserDetailViewState extends State<_AdminUserDetailView> {
  final _refreshKey = GlobalKey<RefreshIndicatorState>();
  bool _openingOrder = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return BlocBuilder<AdminUserDetailCubit, AdminUserDetailState>(
      builder: (context, state) {
        return PopScope<Object?>(
          canPop: !state.changed && !state.isBusy,
          onPopInvokedWithResult: _onPopInvoked,
          child: Scaffold(
            appBar: AdminAppBar(
              title: state.user.headline,
              showAccountMenu: false,
              actions: [
                IconButton(
                  tooltip: 'Reload',
                  onPressed: state.isBusy ? null : _refresh,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            body: RefreshIndicator(
              key: _refreshKey,
              color: palette.primary,
              backgroundColor: palette.secondBackground,
              onRefresh: _load,
              child: LayoutBuilder(
                builder: (context, constraints) => _content(state, constraints.maxWidth),
              ),
            ),
          ),
        );
      },
    );
  }

  /// One column on phones, two from 900 dp. A plain scroll view (the page
  /// has a handful of sections) keeps every section's state while scrolling.
  Widget _content(AdminUserDetailState state, double width) {
    var user = state.user;
    var header = UserHeaderCard(user: user, isSelf: state.isSelf);
    var profile = UserProfileSection(
      user: user,
      editable: !state.isDeleted,
      onEdit: state.isBusy ? null : _editProfile,
    );
    var status = AccountStatusSection(state: state, onSelect: _changeStatus);
    var access = state.isDeleted ? null : AdminAccessSection(state: state, onChange: _setAdmin);
    var orders = UserOrdersSection(onOpen: _openOrder, onRetry: _reloadOrders);
    var danger = state.isDeleted ? null : DangerZoneSection(state: state, onDelete: _deleteAccount);

    if (width < 900) {
      return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        child: _column([
          header,
          profile,
          status,
          if (access != null) access,
          orders,
          if (danger != null) danger,
        ]),
      );
    }

    var horizontal = width > 1248 ? (width - 1200) / 2 : 24.0;
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(horizontal, 16, horizontal, 32),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: _column([header, profile, orders]),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 2,
            child: _column([
              status,
              if (access != null) access,
              if (danger != null) danger,
            ]),
          ),
        ],
      ),
    );
  }

  Widget _column(List<Widget> sections) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          sections[i],
        ],
      ],
    );
  }

  void _onPopInvoked(bool didPop, Object ? result) {
    if (didPop) return;
    var state = context.read<AdminUserDetailCubit>().state;
    if (state.isBusy) {
      showAdminMessage(context, 'Wait until the change finishes.');
      return;
    }
    Navigator.of(context).pop(state.changed);
  }

  /// Reload with the pull-to-refresh indicator.
  Future<void> _refresh() async {
    var indicator = _refreshKey.currentState;
    if (indicator != null) {
      await indicator.show();
    } else {
      await _load();
    }
  }

  /// Reloads the profile and the order history.
  Future<void> _load() async {
    var results = await Future.wait<String ?>([
      context.read<AdminUserDetailCubit>().reload(),
      context.read<AdminUserOrdersCubit>().load(),
    ]);
    if (!mounted) return;
    var errors = results.whereType<String>().toSet();
    if (errors.isNotEmpty) showAdminMessage(context, errors.join('\n'), isError: true);
  }

  Future<void> _reloadOrders() async {
    var error = await context.read<AdminUserOrdersCubit>().load();
    if (!mounted) return;
    if (error != null) showAdminMessage(context, error, isError: true);
  }

  Future<void> _editProfile() async {
    var cubit = context.read<AdminUserDetailCubit>();
    if (cubit.state.isBusy || cubit.state.isDeleted) return;
    var saved = await showEditUserProfileDialog(context, cubit.state.user);
    if (saved == null || !mounted) return;
    cubit.profileSaved(saved);
    showAdminMessage(context, 'Profile updated.');
  }

  Future<void> _changeStatus(AccountStatus status) async {
    var cubit = context.read<AdminUserDetailCubit>();
    var blocked = cubit.statusBlockedReason(status);
    if (blocked != null) {
      showAdminMessage(context, blocked, isError: true);
      return;
    }
    var user = cubit.state.user;
    var name = user.title;
    var confirmed = await showConfirmDialog(
      context,
      title: status.confirmTitle(name),
      message: status.confirmMessage(user.accountStatus),
      confirmLabel: status.actionLabel,
      cancelLabel: 'Not now',
      destructive: status == AccountStatus.disabled,
    );
    if (!confirmed || !mounted) return;

    var result = await cubit.setAccountStatus(status);
    if (!mounted) return;
    result.fold(
      (error) => showAdminMessage(context, error, isError: true),
      (change) {
        if (change.authAccountUpdated) {
          showAdminMessage(context, change.status.successMessage(name));
          return;
        }
        // Only Firestore was updated: the inline note under Account status
        // explains what that means.
        showAdminMessage(
          context,
          change.status.storeOnlyShortMessage,
          isError: change.status == AccountStatus.disabled,
        );
      },
    );
  }

  Future<void> _setAdmin(bool grant) async {
    var cubit = context.read<AdminUserDetailCubit>();
    var blocked = cubit.roleBlockedReason(grant);
    if (blocked != null) {
      showAdminMessage(context, blocked, isError: true);
      return;
    }
    var name = cubit.state.user.title;
    var confirmed = await showConfirmDialog(
      context,
      title: grant ? 'Grant admin access?' : 'Revoke admin access?',
      message: grant
        ? '$name will be able to manage orders, products, categories and users, including other '
          "people's accounts. They must sign out and sign in again before they can open the dashboard."
        : '$name will no longer be able to manage the store. They must sign in again for the '
          'change to take full effect in the app.',
      confirmLabel: grant ? 'Grant access' : 'Revoke access',
      cancelLabel: 'Not now',
      destructive: !grant,
    );
    if (!confirmed || !mounted) return;

    var result = await cubit.setAdminRole(grant);
    if (!mounted) return;
    result.fold(
      (error) => showAdminMessage(context, error, isError: true),
      (admin) => showAdminMessage(
        context,
        admin
          ? 'Admin access granted to $name. They must sign in again to use it.'
          : 'Admin access revoked for $name. It takes full effect when they sign in again.',
      ),
    );
  }

  Future<void> _deleteAccount() async {
    var cubit = context.read<AdminUserDetailCubit>();
    var blocked = cubit.deleteBlockedReason();
    if (blocked != null) {
      showAdminMessage(context, blocked, isError: true);
      return;
    }
    var user = cubit.state.user;
    var ordersState = context.read<AdminUserOrdersCubit>().state;
    var ordersNote = 'Their orders are kept as business records.';
    if (ordersState is AdminUserOrdersLoaded) {
      var count = ordersState.orders.length;
      if (count == 0) {
        ordersNote = 'They have no orders.';
      } else if (count == 1) {
        ordersNote = 'Their 1 order is kept as a business record.';
      } else {
        ordersNote = 'Their $count orders are kept as business records.';
      }
    }

    var confirmed = await showConfirmDialog(
      context,
      title: 'Delete this account?',
      message: 'This permanently deletes the Firebase sign-in account of ${user.title}, along with '
        "their profile, cart and favorites. $ordersNote This can't be undone.",
      confirmLabel: 'Delete account',
      cancelLabel: 'Keep account',
      destructive: true,
      requiredText: user.deleteConfirmationText,
    );
    if (!confirmed || !mounted) return;

    var result = await cubit.deleteAccount();
    if (!mounted) return;
    result.fold(
      (error) => showAdminMessage(context, error, isError: true),
      (message) {
        // The snackbar stays up on the users list after this page closes.
        showAdminMessage(context, message);
        Navigator.of(context).pop(true);
      },
    );
  }

  Future<void> _openOrder(AdminOrderEntity order) async {
    // Ignores a second tap while the order is opening.
    if (_openingOrder) return;
    _openingOrder = true;
    AdminOrderEntity ? updated;
    try {
      updated = await AdminOrderDetailPage.open(context, order);
    } finally {
      _openingOrder = false;
    }
    if (!mounted) return;
    if (updated != null) {
      // Shown right away; the users list hears about it when this closes.
      context.read<AdminUserOrdersCubit>().replaceOrder(updated);
      context.read<AdminUserDetailCubit>().markChanged();
    }
    // The order may also have been changed elsewhere meanwhile.
    await _reloadOrders();
  }
}
