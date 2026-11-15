import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/presentation/admin/bloc/admin_nav_cubit.dart';
import 'package:babli_fashion/presentation/admin/helpers/admin_format.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/admin_nav_lookup.dart';
import 'package:babli_fashion/presentation/admin/products/widgets/admin_form_theme.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_responsive_list.dart';
import 'package:babli_fashion/presentation/admin/widgets/filter_controls.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_app_bar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/admin_categories_cubit.dart';
import '../bloc/admin_categories_state.dart';
import '../widgets/category_card.dart';
import 'admin_category_editor.dart';
import 'admin_featured_categories.dart';
import '../../banners/pages/admin_banners.dart';

/// Admin Categories section: the existing `Categories` collection, with the
/// number of products using each category.
class AdminCategoriesPage extends StatelessWidget {
  const AdminCategoriesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => AdminCategoriesCubit()..load(),
      child: const _AdminCategoriesView(),
    );
  }
}

class _AdminCategoriesView extends StatefulWidget {
  const _AdminCategoriesView();

  @override
  State<_AdminCategoriesView> createState() => _AdminCategoriesViewState();
}

class _AdminCategoriesViewState extends State<_AdminCategoriesView> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  AdminCategoriesCubit get _cubit => context.read<AdminCategoriesCubit>();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    var error = await _cubit.refresh();
    if (!mounted || error == null) return;
    showAdminMessage(context, error, isError: true);
  }

  Future<void> _openEditor({CategoryEntity ? category, String parentId = ''}) async {
    var state = _cubit.state;
    var categories = state is AdminCategoriesLoaded ? state.categories : const <CategoryEntity>[];
    var saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => AdminCategoryEditorPage(
        category: category,
        categories: categories,
        parentId: parentId,
      )),
    );
    if (saved == true && mounted) await _refresh();
  }

  void _openBanners() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdminBannersPage()));
  }

  void _openHomeSection(List<CategoryEntity> categories) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => AdminFeaturedCategoriesPage(categories: categories)));
  }

  Future<void> _delete(CategoryEntity category, AdminCategoriesLoaded state) async {
    var name = category.title.trim().isEmpty ? 'this category' : '"${category.title.trim()}"';
    var children = CategoryTree.childrenOf(category.categoryId, state.categories).length;
    if (children > 0) {
      showAdminMessage(
        context,
        '$name has ${AdminFormat.plural(children, 'subcategory', 'subcategories')}. Delete them or move them to '
        'another category first.',
        isError: true,
      );
      return;
    }
    var count = state.productCount(category.categoryId);
    if (count != null && count > 0) {
      var them = count == 1 ? 'it' : 'them';
      showAdminMessage(
        context,
        '${AdminFormat.plural(count, 'product')} ${count == 1 ? 'uses' : 'use'} $name. '
        'Move $them to another category or delete $them before deleting this category.',
        isError: true,
      );
      return;
    }
    var confirmed = await showConfirmDialog(
      context,
      title: 'Delete category?',
      message: '$name will be removed from the store\'s category list. This cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    var result = await _cubit.deleteCategory(category);
    if (!mounted) return;
    result.fold(
      (error) => showAdminMessage(context, error, isError: true),
      (message) {
        if (message.isNotEmpty) showAdminMessage(context, message);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget page = BlocBuilder<AdminCategoriesCubit, AdminCategoriesState>(
      builder: (context, state) {
        var refreshing = state is AdminCategoriesLoaded && state.refreshing;
        return Scaffold(
          appBar: AdminAppBar(
            title: 'Categories',
            actions: [
              IconButton(
                tooltip: 'Home banners',
                icon: const Icon(Icons.view_carousel_outlined),
                onPressed: _openBanners,
              ),
              IconButton(
                tooltip: 'Add category',
                icon: const Icon(Icons.add_rounded),
                onPressed: () => _openEditor(),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: state is AdminCategoriesLoading || refreshing ? null : _refresh,
                icon: refreshing ? const AdminSpinner() : const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: AdminFormTheme(child: _body(state)),
        );
      },
    );

    var nav = maybeAdminNav(context);
    if (nav == null) return page;
    // Product counts change when products are added, moved or deleted in the
    // Products section: refresh when this section is shown again.
    return BlocListener<AdminNavCubit, AdminNavState>(
      bloc: nav,
      listenWhen: (previous, current) =>
        current.tab == AdminTab.categories && previous.tab != current.tab,
      listener: (context, navState) => _cubit.refreshIfStale(),
      child: page,
    );
  }

  Widget _body(AdminCategoriesState state) {
    if (state is AdminCategoriesLoadFailure) {
      return AdminErrorView(
        message: state.errorMessage,
        onRetry: () => _cubit.load(),
      );
    }
    if (state is! AdminCategoriesLoaded) {
      return const AdminLoadingView(message: 'Loading categories…');
    }

    var palette = context.palette;
    Widget content;
    if (state.categories.isEmpty) {
      content = LayoutBuilder(
        builder: (context, constraints) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: constraints.maxHeight,
              child: AdminEmptyView(
                icon: Icons.category_outlined,
                title: 'No categories yet',
                message: 'Customers browse the store by category, and every product needs one. '
                  'Add your first category to start adding products.',
                action: FilledButton.icon(
                  onPressed: () => _openEditor(),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add category'),
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      var query = _query.trim().toLowerCase();
      var categories = query.isEmpty
        ? state.categories
        : state.categories.where((category) =>
            category.title.toLowerCase().contains(query) ||
            category.categoryId.toLowerCase().contains(query)).toList();
      var total = state.categories.length;
      var summary = AdminFormat.plural(total, 'category', 'categories');
      if (state.countsError == null) {
        summary = '$summary · ${AdminFormat.plural(state.totalProducts, 'product')}';
      }

      content = AdminResponsiveList(
        minItemWidth: 320,
        header: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.view_carousel_outlined),
              title: const Text('Home banners'),
              subtitle: const Text("Promotions at the top of the store's home screen"),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _openBanners,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              key: const Key('open-home-section'),
              leading: const Icon(Icons.storefront_outlined),
              title: const Text('Home section (e.g. Shop by School)'),
              subtitle: const Text('Choose the categories shown as logo cards on the home screen'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _openHomeSection(state.categories),
            ),
          ),
          const SizedBox(height: 12),
          if (state.countsError != null) ...[
            AdminNotice(
              icon: Icons.warning_amber_rounded,
              color: palette.warning,
              message: 'Product counts could not be loaded. ${state.countsError}',
            ),
            const SizedBox(height: 12),
          ],
          if (total > 6) ...[
            AdminSearchField(
              controller: _search,
              hint: 'Search categories',
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 4),
          ],
          ResultCountRow(
            text: query.isEmpty ? summary : '${categories.length} of $summary',
            onClear: query.isEmpty
              ? null
              : () {
                  _search.clear();
                  setState(() => _query = '');
                },
          ),
          const SizedBox(height: 4),
        ],
        itemCount: categories.length,
        empty: Padding(
          padding: const EdgeInsets.only(top: 24),
          child: AdminEmptyView(
            icon: Icons.search_off_rounded,
            title: 'No matching categories',
            message: 'Try another name.',
            action: OutlinedButton.icon(
              onPressed: () {
                _search.clear();
                setState(() => _query = '');
              },
              icon: const Icon(Icons.filter_alt_off_outlined),
              label: const Text('Clear search'),
            ),
          ),
        ),
        itemBuilder: (context, index) {
          var category = categories[index];
          var parent = category.isSubcategory ? CategoryTree.find(category.parentId, state.categories) : null;
          return CategoryCard(
            category: category,
            parentTitle: parent?.title,
            subcategoryCount: parent == null ? CategoryTree.childrenOf(category.categoryId, state.categories).length : 0,
            productCount: state.productCount(category.categoryId),
            archivedCount: state.archivedCount(category.categoryId),
            busy: state.busyIds.contains(category.categoryId),
            onTap: () => _openEditor(category: category),
            onAction: (action) {
              switch (action) {
                case CategoryMenuAction.edit:
                  _openEditor(category: category);
                  break;
                case CategoryMenuAction.addSubcategory:
                  _openEditor(parentId: category.categoryId);
                  break;
                case CategoryMenuAction.delete:
                  _delete(category, state);
                  break;
              }
            },
          );
        },
      );
    }

    return RefreshIndicator(
      color: palette.primary,
      backgroundColor: palette.secondBackground,
      onRefresh: _refresh,
      child: content,
    );
  }
}
