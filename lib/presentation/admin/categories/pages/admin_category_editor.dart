import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/admin_image_picker.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/form_values.dart';
import 'package:babli_fashion/presentation/admin/products/widgets/admin_form_theme.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_network_image.dart';
import 'package:babli_fashion/presentation/admin/products/widgets/image_url_dialog.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_app_bar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/category_editor_cubit.dart';
import '../bloc/category_editor_state.dart';

/// Creates ([category] == null) or edits a category in the existing
/// `Categories` collection. Pops `true` after a successful save.
class AdminCategoryEditorPage extends StatelessWidget {
  final CategoryEntity ? category;

  /// The store's categories, to choose a parent from.
  final List<CategoryEntity> categories;

  /// Parent of a new category ("Add subcategory"); '' for a top-level one.
  final String parentId;

  const AdminCategoryEditorPage({this.category, this.categories = const [], this.parentId = '', super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => CategoryEditorCubit(category: category, parentId: parentId),
      child: _CategoryEditorView(category: category, categories: categories),
    );
  }
}

class _CategoryEditorView extends StatefulWidget {
  final CategoryEntity ? category;
  final List<CategoryEntity> categories;

  const _CategoryEditorView({required this.category, required this.categories});

  @override
  State<_CategoryEditorView> createState() => _CategoryEditorViewState();
}

class _CategoryEditorViewState extends State<_CategoryEditorView> {
  late final TextEditingController _title = TextEditingController(text: widget.category?.title ?? '');

  bool get _isNew => widget.category == null;

  CategoryEditorCubit get _cubit => context.read<CategoryEditorCubit>();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _onPopBlocked() async {
    var state = _cubit.state;
    if (state.saving) {
      showAdminMessage(context, 'Saving the category, please wait.');
      return;
    }
    var discard = await showConfirmDialog(
      context,
      title: 'Discard changes?',
      message: state.uploading
        ? 'An image is still uploading. If you leave now, the changes to this category will be lost.'
        : 'Your changes to this category have not been saved.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
      destructive: true,
    );
    if (discard && mounted) Navigator.of(context).pop(false);
  }

  Future<void> _upload() async {
    var picked = await pickAdminImage();
    if (picked == null || !mounted) return;
    var image = picked.fold<PickedImage?>(
      (error) {
        showAdminMessage(context, error, isError: true);
        return null;
      },
      (image) => image,
    );
    if (image == null) return;
    var error = await _cubit.uploadImage(image);
    if (!mounted) return;
    if (error == null) {
      showAdminMessage(context, 'Image uploaded. Save the category to keep it.');
    } else {
      showAdminMessage(context, withUrlFallbackHint(error, 'You can still use an image URL.'), isError: true);
    }
  }

  Future<void> _useUrl() async {
    var url = await showImageUrlDialog(
      context,
      title: 'Use image URL',
      confirmLabel: 'Use image',
    );
    if (url == null || !mounted) return;
    var error = _cubit.setImageUrl(url);
    if (error != null) showAdminMessage(context, error, isError: true);
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    var result = await _cubit.save();
    if (!mounted) return;
    if (result == null) {
      showAdminMessage(context, 'Some fields need attention. Check the highlighted fields.', isError: true);
      return;
    }
    result.fold(
      (error) => showAdminMessage(context, error, isError: true),
      (saved) {
        var name = saved.title.trim().isEmpty ? 'The category' : '"${saved.title.trim()}"';
        showAdminMessage(
          context,
          _isNew
            ? '$name was created and now appears in the store\'s category list.'
            : 'Changes to $name were saved.',
        );
        Navigator.of(context).pop(true);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CategoryEditorCubit, CategoryEditorState>(
      builder: (context, state) {
        var canLeave = !state.dirty && !state.uploading && !state.saving;
        return PopScope(
          canPop: canLeave,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) _onPopBlocked();
          },
          child: Scaffold(
            appBar: AdminAppBar(
              title: _isNew ? 'New category' : 'Edit category',
              showAccountMenu: false,
            ),
            body: AdminFormTheme(
              child: AbsorbPointer(
                absorbing: state.saving,
                child: _form(state),
              ),
            ),
            bottomNavigationBar: _saveBar(state),
          ),
        );
      },
    );
  }

  /// Top-level category, or subcategory of one (one level only).
  Widget _parentSection(CategoryEditorState state) {
    var palette = context.palette;
    var selfId = widget.category?.categoryId;
    var hasChildren = selfId != null && CategoryTree.childrenOf(selfId, widget.categories).isNotEmpty;
    var parents = [
      for (var category in CategoryTree.topLevel(widget.categories))
        if (category.categoryId != selfId) category,
    ];
    var value = state.parentId;
    var items = <DropdownMenuItem<String>>[
      const DropdownMenuItem(value: '', child: Text('None (top-level category)')),
      for (var category in parents)
        DropdownMenuItem(
          value: category.categoryId,
          child: Text(category.title.trim().isEmpty ? category.categoryId : category.title.trim(),
            overflow: TextOverflow.ellipsis),
        ),
    ];
    if (!items.any((item) => item.value == value)) {
      items.add(DropdownMenuItem(value: value, child: Text(value, overflow: TextOverflow.ellipsis)));
    }
    return AdminSection(
      title: 'Parent category (optional)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            initialValue: value,
            isExpanded: true,
            items: items,
            decoration: const InputDecoration(labelText: 'Subcategory of'),
            style: TextStyle(color: palette.textPrimary, fontSize: 15),
            onChanged: hasChildren || state.saving ? null : (id) => _cubit.setParent(id ?? ''),
          ),
          const SizedBox(height: 4),
          AdminHint(
            hasChildren
              ? 'This category has subcategories, so it stays a top-level category.'
              : 'Choose a category to make this one its subcategory, e.g. Uniform › Somaiya. '
                'Products already in it move with it.',
            icon: Icons.info_outline_rounded,
          ),
        ],
      ),
    );
  }

  Widget _form(CategoryEditorState state) {
    var palette = context.palette;
    var category = widget.category;
    var image = state.image.trim();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminSection(
                title: 'Name',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _title,
                      maxLength: maxCategoryTitleLength,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.done,
                      style: TextStyle(color: palette.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Category name',
                        hintText: 'e.g. Shirts',
                        errorText: state.showErrors ? state.titleError : null,
                      ),
                      onChanged: _cubit.setTitle,
                    ),
                    const SizedBox(height: 4),
                    AdminHint(
                      _isNew
                        ? 'The category ID is created from the name when you save. It stays the same if you rename the category later.'
                        : 'Renaming keeps the category ID, so its products stay in this category.',
                      icon: Icons.info_outline_rounded,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _parentSection(state),
              const SizedBox(height: 16),
              AdminSection(
                title: 'Image (optional)',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 96,
                          height: 96,
                          child: state.uploading
                            ? Container(
                                decoration: BoxDecoration(
                                  color: palette.background,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: palette.border),
                                ),
                                alignment: Alignment.center,
                                child: const AdminSpinner(size: 24),
                              )
                            : AdminNetworkImage(
                                url: image.isEmpty ? '' : ImageDisplayHelper.generateCategoryImageURL(image),
                                width: 96,
                                height: 96,
                                shape: BoxShape.circle,
                                fit: BoxFit.fill,
                                placeholderIcon: Icons.add_photo_alternate_outlined,
                              ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            state.uploading
                              ? 'Uploading the image…'
                              // A no-break space keeps "5 MB" on one line.
                              : 'The store shows category images in a small circle, so square images work best. '
                                'JPEG, PNG, WebP or GIF under 5 MB.',
                            style: TextStyle(color: palette.textMuted, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    AdminFieldError(state.showErrors ? state.imageError : null),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: state.uploading ? null : _upload,
                          icon: const Icon(Icons.photo_library_outlined),
                          label: Text(image.isEmpty ? 'Upload from gallery' : 'Upload a new image'),
                        ),
                        OutlinedButton.icon(
                          onPressed: state.uploading ? null : _useUrl,
                          icon: const Icon(Icons.link_rounded),
                          label: const Text('Use image URL'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (category != null) ...[
                const SizedBox(height: 16),
                AdminSection(
                  title: 'Details',
                  child: AdminInfoRow(label: 'Category ID', value: category.categoryId),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _saveBar(CategoryEditorState state) {
    var palette = context.palette;
    var busy = state.saving || state.uploading;
    String label;
    if (state.saving) {
      label = 'Saving…';
    } else if (state.uploading) {
      label = 'Waiting for upload…';
    } else {
      label = _isNew ? 'Create category' : 'Save changes';
    }
    return Material(
      color: palette.background,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: palette.border)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  onPressed: busy ? null : _save,
                  icon: busy ? const AdminSpinner() : const Icon(Icons.check_rounded),
                  label: Text(label),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
