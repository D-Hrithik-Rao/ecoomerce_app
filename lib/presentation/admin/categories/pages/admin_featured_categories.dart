import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/category/entity/featured_categories.dart';
import 'package:babli_fashion/presentation/admin/products/widgets/admin_form_theme.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_app_bar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_network_image.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_states.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/featured_categories_editor_cubit.dart';

/// Admin → Categories → Home section: the featured categories section of
/// the store home, e.g. "Shop by School" with school logos. The admin picks
/// its title, whether it shows, and which categories (top-level or
/// subcategories) it lists, in order.
class AdminFeaturedCategoriesPage extends StatelessWidget {
  /// The store's categories, to choose from.
  final List<CategoryEntity> categories;

  const AdminFeaturedCategoriesPage({required this.categories, super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => FeaturedCategoriesEditorCubit()..load(),
      child: _FeaturedCategoriesView(categories: categories),
    );
  }
}

/// "Parent › Sub" for a subcategory, else the title.
String featuredCategoryLabel(CategoryEntity category, List<CategoryEntity> categories) {
  String name(CategoryEntity c) => c.title.trim().isEmpty ? c.categoryId : c.title.trim();
  var parent = category.isSubcategory ? CategoryTree.find(category.parentId, categories) : null;
  return parent == null ? name(category) : '${name(parent)} › ${name(category)}';
}

class _FeaturedCategoriesView extends StatefulWidget {
  final List<CategoryEntity> categories;

  const _FeaturedCategoriesView({required this.categories});

  @override
  State<_FeaturedCategoriesView> createState() => _FeaturedCategoriesViewState();
}

class _FeaturedCategoriesViewState extends State<_FeaturedCategoriesView> {
  TextEditingController ? _title;

  FeaturedCategoriesEditorCubit get _cubit => context.read<FeaturedCategoriesEditorCubit>();

  @override
  void dispose() {
    _title?.dispose();
    super.dispose();
  }

  String _label(CategoryEntity category) => featuredCategoryLabel(category, widget.categories);

  Future<void> _onPopBlocked() async {
    if (_cubit.state.saving) {
      showAdminMessage(context, 'Saving, please wait.');
      return;
    }
    var discard = await showConfirmDialog(
      context,
      title: 'Discard changes?',
      message: 'Your changes to the home section have not been saved.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
      destructive: true,
    );
    if (discard && mounted) Navigator.of(context).pop(false);
  }

  Future<void> _add() async {
    var chosen = _cubit.state.settings.categoryIds.toSet();
    var room = FeaturedCategoriesEntity.maxCategories - chosen.length;
    if (room <= 0) {
      showAdminMessage(context, 'The section lists at most ${FeaturedCategoriesEntity.maxCategories} categories. '
        'Remove one first.', isError: true);
      return;
    }
    var options = [for (var category in widget.categories) if (!chosen.contains(category.categoryId)) category];
    if (options.isEmpty) {
      showAdminMessage(context, 'Every category is already in the section.');
      return;
    }
    var picked = await showDialog<List<String>>(
      context: context,
      builder: (context) => _PickCategoriesDialog(options: options, label: _label, room: room),
    );
    if (picked != null && picked.isNotEmpty && mounted) _cubit.add(picked);
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    var error = await _cubit.save();
    if (!mounted) return;
    if (error != null) {
      showAdminMessage(context, error, isError: true);
      return;
    }
    showAdminMessage(context, 'Home section saved. The store shows it the next time the home screen opens.');
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FeaturedCategoriesEditorCubit, FeaturedCategoriesEditorState>(
      builder: (context, state) {
        Widget body;
        if (state.loadError != null) {
          body = AdminErrorView(message: state.loadError!, onRetry: () => _cubit.load());
        } else if (state.loading) {
          body = const AdminLoadingView(message: 'Loading the home section…');
        } else {
          _title ??= TextEditingController(text: state.settings.title);
          body = AbsorbPointer(absorbing: state.saving, child: _form(state));
        }
        var canLeave = !state.dirty && !state.saving;
        return PopScope(
          canPop: canLeave,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) _onPopBlocked();
          },
          child: Scaffold(
            appBar: const AdminAppBar(title: 'Home section', showAccountMenu: false),
            body: AdminFormTheme(child: body),
            bottomNavigationBar: state.loading || state.loadError != null ? null : _saveBar(state),
          ),
        );
      },
    );
  }

  Widget _form(FeaturedCategoriesEditorState state) {
    var palette = context.palette;
    var settings = state.settings;
    var byId = {for (var category in widget.categories) category.categoryId: category};
    var missing = settings.categoryIds.where((id) => !byId.containsKey(id)).length;
    var topLevel = CategoryTree.topLevel(widget.categories).length;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminSection(
                title: 'Section',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      key: const Key('featured-visible'),
                      contentPadding: EdgeInsets.zero,
                      title: Text('Show on the store home', style: TextStyle(color: palette.textPrimary)),
                      subtitle: const Text('Between Categories and Top Selling'),
                      value: settings.visible,
                      onChanged: _cubit.setVisible,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('featured-title'),
                      controller: _title,
                      maxLength: FeaturedCategoriesEntity.maxTitleLength,
                      textCapitalization: TextCapitalization.words,
                      style: TextStyle(color: palette.textPrimary),
                      decoration: const InputDecoration(
                        labelText: 'Title',
                        hintText: 'e.g. Shop by School',
                      ),
                      onChanged: _cubit.setTitle,
                    ),
                    const SizedBox(height: 4),
                    const AdminHint(
                      'Empty: "${FeaturedCategoriesEntity.defaultTitle}".',
                      icon: Icons.info_outline_rounded,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              AdminSection(
                title: 'Categories',
                trailing: TextButton.icon(
                  key: const Key('featured-add'),
                  onPressed: _add,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add'),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (settings.categoryIds.isEmpty)
                      AdminHint(
                        'None chosen: the section shows all ${topLevel == 1 ? 'main category' : '$topLevel main categories'}. '
                        'Tap Add to choose categories or subcategories, e.g. your schools.',
                        icon: Icons.info_outline_rounded,
                      )
                    else ...[
                      for (var i = 0; i < settings.categoryIds.length; i++)
                        _chosenRow(settings.categoryIds[i], byId[settings.categoryIds[i]], i, settings.categoryIds.length),
                      const SizedBox(height: 4),
                      AdminHint(
                        missing > 0
                          ? '${missing == 1 ? 'A chosen category was' : '$missing chosen categories were'} deleted; '
                            'the store skips ${missing == 1 ? 'it' : 'them'}. Remove ${missing == 1 ? 'it' : 'them'} here.'
                          : 'Shoppers see them in this order. A tap opens the category; a subcategory opens its '
                            'category with that subcategory selected. Category images are shown as logos.',
                        icon: Icons.info_outline_rounded,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chosenRow(String id, CategoryEntity ? category, int index, int count) {
    var palette = context.palette;
    var image = category?.image.trim() ?? '';
    return ListTile(
      key: ValueKey('featured-row-$id'),
      contentPadding: EdgeInsets.zero,
      leading: AdminNetworkImage(
        url: image.isEmpty ? '' : ImageDisplayHelper.generateCategoryImageURL(image),
        width: 44,
        height: 44,
        fit: BoxFit.contain,
        placeholderIcon: Icons.category_outlined,
      ),
      title: Text(
        category == null ? '$id (deleted)' : _label(category),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: category == null ? palette.textMuted : palette.textPrimary),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Move up',
            visualDensity: VisualDensity.compact,
            onPressed: index == 0 ? null : () => _cubit.move(id, -1),
            icon: const Icon(Icons.arrow_upward_rounded),
          ),
          IconButton(
            tooltip: 'Move down',
            visualDensity: VisualDensity.compact,
            onPressed: index == count - 1 ? null : () => _cubit.move(id, 1),
            icon: const Icon(Icons.arrow_downward_rounded),
          ),
          IconButton(
            tooltip: 'Remove',
            visualDensity: VisualDensity.compact,
            onPressed: () => _cubit.remove(id),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }

  Widget _saveBar(FeaturedCategoriesEditorState state) {
    var palette = context.palette;
    return Material(
      color: palette.background,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: palette.border))),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  onPressed: state.saving ? null : _save,
                  icon: state.saving ? const AdminSpinner() : const Icon(Icons.check_rounded),
                  label: Text(state.saving ? 'Saving…' : 'Save'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Picks categories to add, top-level and subcategories, at most [room].
class _PickCategoriesDialog extends StatefulWidget {
  final List<CategoryEntity> options;
  final String Function(CategoryEntity) label;
  final int room;

  const _PickCategoriesDialog({required this.options, required this.label, required this.room});

  @override
  State<_PickCategoriesDialog> createState() => _PickCategoriesDialogState();
}

class _PickCategoriesDialogState extends State<_PickCategoriesDialog> {
  final List<String> _picked = [];

  @override
  Widget build(BuildContext context) {
    var full = _picked.length >= widget.room;
    return AlertDialog(
      title: const Text('Add categories'),
      content: SizedBox(
        width: 420,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (var category in widget.options)
              CheckboxListTile(
                key: ValueKey('featured-pick-${category.categoryId}'),
                value: _picked.contains(category.categoryId),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.only(left: category.isSubcategory ? 24 : 0),
                title: Text(widget.label(category)),
                onChanged: !_picked.contains(category.categoryId) && full
                  ? null
                  : (checked) => setState(() {
                      if (checked == true) {
                        _picked.add(category.categoryId);
                      } else {
                        _picked.remove(category.categoryId);
                      }
                    }),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: _picked.isEmpty ? null : () => Navigator.of(context).pop(_picked),
          child: Text(_picked.isEmpty ? 'Add' : 'Add ${_picked.length}'),
        ),
      ],
    );
  }
}
