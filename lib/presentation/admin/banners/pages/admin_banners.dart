import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:babli_fashion/presentation/admin/products/widgets/admin_form_theme.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_network_image.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_responsive_list.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_app_bar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/admin_banners_cubit.dart';
import 'admin_banner_editor.dart';

/// "Home banners": the promotional banners on the store's home screen.
class AdminBannersPage extends StatelessWidget {
  const AdminBannersPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => AdminBannersCubit()..load(),
      child: const _AdminBannersView(),
    );
  }
}

class _AdminBannersView extends StatefulWidget {
  const _AdminBannersView();

  @override
  State<_AdminBannersView> createState() => _AdminBannersViewState();
}

enum _BannerAction { edit, delete }

class _AdminBannersViewState extends State<_AdminBannersView> {
  AdminBannersCubit get _cubit => context.read<AdminBannersCubit>();

  Future<void> _refresh() async {
    var error = await _cubit.refresh();
    if (!mounted || error == null) return;
    showAdminMessage(context, error, isError: true);
  }

  Future<void> _openEditor({BannerEntity ? banner}) async {
    var current = _cubit.state;
    var nextOrder = 0;
    if (current is AdminBannersLoaded && current.banners.isNotEmpty) {
      nextOrder = (current.banners.map((b) => b.order).reduce((a, b) => a > b ? a : b) + 1).clamp(0, 999);
    }
    var saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => AdminBannerEditorPage(banner: banner, nextOrder: nextOrder)),
    );
    if (saved == true && mounted) await _refresh();
  }

  Future<void> _setActive(BannerEntity banner, bool active) async {
    var error = await _cubit.setActive(banner, active);
    if (!mounted) return;
    if (error != null) {
      showAdminMessage(context, error, isError: true);
    } else {
      showAdminMessage(context, active ? 'The banner is now shown in the store.' : 'The banner is hidden from the store.');
    }
  }

  Future<void> _delete(BannerEntity banner) async {
    var confirmed = await showConfirmDialog(
      context,
      title: 'Delete banner?',
      message: 'It disappears from the store\'s home screen. This cannot be undone. '
        'To take it down for a while, turn it off instead.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    var result = await _cubit.delete(banner);
    if (!mounted) return;
    result.fold(
      (error) => showAdminMessage(context, error, isError: true),
      (message) => showAdminMessage(context, message),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AdminBannersCubit, AdminBannersState>(
      builder: (context, state) {
        var refreshing = state is AdminBannersLoaded && state.refreshing;
        return Scaffold(
          appBar: AdminAppBar(
            title: 'Home banners',
            showAccountMenu: false,
            actions: [
              IconButton(
                tooltip: 'Add banner',
                icon: const Icon(Icons.add_rounded),
                onPressed: () => _openEditor(),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: state is AdminBannersLoading || refreshing ? null : _refresh,
                icon: refreshing ? const AdminSpinner() : const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: AdminFormTheme(child: _body(state)),
        );
      },
    );
  }

  Widget _body(AdminBannersState state) {
    if (state is AdminBannersLoadFailure) {
      return AdminErrorView(message: state.errorMessage, onRetry: () => _cubit.load());
    }
    if (state is! AdminBannersLoaded) {
      return const AdminLoadingView(message: 'Loading banners…');
    }
    var palette = context.palette;
    Widget content;
    if (state.banners.isEmpty) {
      content = LayoutBuilder(
        builder: (context, constraints) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: constraints.maxHeight,
              child: AdminEmptyView(
                icon: Icons.view_carousel_outlined,
                title: 'No banners yet',
                message: 'Banners appear at the top of the store\'s home screen, '
                  'e.g. a sale or a new collection. Add your first one.',
                action: FilledButton.icon(
                  onPressed: () => _openEditor(),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add banner'),
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      var total = state.banners.length;
      content = AdminResponsiveList(
        minItemWidth: 340,
        header: [
          AdminHint(
            '${state.activeCount} of $total ${total == 1 ? 'banner is' : 'banners are'} shown in the store. '
            'Customers swipe through them in the order below.',
            icon: Icons.info_outline_rounded,
          ),
          const SizedBox(height: 8),
        ],
        itemCount: total,
        itemBuilder: (context, index) => _tile(state.banners[index], state.busyIds.contains(state.banners[index].bannerId)),
      );
    }
    return RefreshIndicator(
      color: palette.primary,
      backgroundColor: palette.secondBackground,
      onRefresh: _refresh,
      child: content,
    );
  }

  Widget _tile(BannerEntity banner, bool busy) {
    var palette = context.palette;
    var title = banner.hasText ? banner.title : 'Image-only banner';
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: busy ? null : () => _openEditor(banner: banner),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Row(
            children: [
              AdminNetworkImage(
                url: banner.image,
                width: 80,
                height: 46,
                borderRadius: 10,
                dimmed: !banner.active,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: palette.textEmphasis),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        'Position ${banner.order}',
                        banner.active ? 'Shown' : 'Hidden',
                        banner.opensCategory ? 'Opens a category' : 'Opens all categories',
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: palette.textMuted),
                    ),
                  ],
                ),
              ),
              busy
                ? const Padding(padding: EdgeInsets.all(14), child: AdminSpinner())
                : Switch(
                    value: banner.active,
                    onChanged: (value) => _setActive(banner, value),
                  ),
              PopupMenuButton<_BannerAction>(
                tooltip: 'More',
                enabled: !busy,
                onSelected: (action) {
                  switch (action) {
                    case _BannerAction.edit:
                      _openEditor(banner: banner);
                      break;
                    case _BannerAction.delete:
                      _delete(banner);
                      break;
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(value: _BannerAction.edit, child: Text('Edit')),
                  PopupMenuItem(
                    value: _BannerAction.delete,
                    child: Text('Delete', style: TextStyle(color: palette.danger)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
