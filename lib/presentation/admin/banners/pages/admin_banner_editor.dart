import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/entities/banner_draft.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/admin_image_picker.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/form_values.dart';
import 'package:babli_fashion/presentation/admin/products/widgets/admin_form_theme.dart';
import 'package:babli_fashion/presentation/admin/products/widgets/image_url_dialog.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_app_bar.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_cards.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_feedback.dart';
import 'package:babli_fashion/presentation/admin/widgets/admin_host.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/banner_editor_cubit.dart';

/// Creates ([banner] == null) or edits a home screen banner, with a live
/// preview. Pops `true` after a successful save.
class AdminBannerEditorPage extends StatelessWidget {
  final BannerEntity ? banner;

  /// Position given to a new banner (after the existing ones).
  final int nextOrder;

  const AdminBannerEditorPage({this.banner, this.nextOrder = 0, super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => BannerEditorCubit(banner: banner, nextOrder: nextOrder)..loadCategories(),
      child: _BannerEditorView(banner: banner),
    );
  }
}

class _BannerEditorView extends StatefulWidget {
  final BannerEntity ? banner;
  const _BannerEditorView({required this.banner});

  @override
  State<_BannerEditorView> createState() => _BannerEditorViewState();
}

class _BannerEditorViewState extends State<_BannerEditorView> {
  late final BannerEditorCubit _cubit = context.read<BannerEditorCubit>();
  late final TextEditingController _title = TextEditingController(text: _cubit.state.draft.title);
  late final TextEditingController _subtitle = TextEditingController(text: _cubit.state.draft.subtitle);
  late final TextEditingController _button = TextEditingController(text: _cubit.state.draft.buttonText);
  late final TextEditingController _order = TextEditingController(text: '${_cubit.state.draft.order}');

  bool get _isNew => widget.banner == null;

  /// The host app draws the preview exactly as its store shows banners.
  final _preview = AdminHost.current.bannerPreview;

  @override
  void dispose() {
    _title.dispose();
    _subtitle.dispose();
    _button.dispose();
    _order.dispose();
    super.dispose();
  }

  Future<void> _onPopBlocked() async {
    var state = _cubit.state;
    if (state.saving) {
      showAdminMessage(context, 'Saving the banner, please wait.');
      return;
    }
    var discard = await showConfirmDialog(
      context,
      title: 'Discard changes?',
      message: state.uploading
        ? 'An image is still uploading. If you leave now, the changes to this banner will be lost.'
        : 'Your changes to this banner have not been saved.',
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
      showAdminMessage(context, 'Image uploaded. Save the banner to keep it.');
    } else {
      showAdminMessage(context, withUrlFallbackHint(error, 'You can still use an image URL.'), isError: true);
    }
  }

  Future<void> _useUrl() async {
    var url = await showImageUrlDialog(context, title: 'Use image URL', confirmLabel: 'Use image');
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
        showAdminMessage(
          context,
          saved.active
            ? (_isNew ? 'Banner created. It now appears on the store\'s home screen.' : 'Banner saved.')
            : 'Banner saved. It is hidden until you turn it on.',
        );
        Navigator.of(context).pop(true);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<BannerEditorCubit, BannerEditorState>(
      builder: (context, state) {
        var canLeave = !state.dirty && !state.uploading && !state.saving;
        return PopScope(
          canPop: canLeave,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) _onPopBlocked();
          },
          child: Scaffold(
            appBar: AdminAppBar(
              title: _isNew ? 'New banner' : 'Edit banner',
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

  Widget _form(BannerEditorState state) {
    var palette = context.palette;
    var draft = state.draft;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminSection(
                title: 'Preview',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_preview != null) ...[
                      _preview(context, state.preview),
                      const SizedBox(height: 8),
                    ],
                    AdminHint(
                      draft.title.trim().isEmpty
                        ? 'No title: the image fills the whole banner, so put any text in the image itself (1200 × 540 px works well).'
                        : 'Text on the left, image on the right. A square product photo (about 600 × 600 px, transparent PNG looks best) works well.',
                      icon: Icons.info_outline_rounded,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              AdminSection(
                title: 'Image',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (state.uploading)
                      Row(
                        children: [
                          const AdminSpinner(size: 20),
                          const SizedBox(width: 12),
                          Text('Uploading the image…', style: TextStyle(color: palette.textMuted)),
                        ],
                      )
                    else
                      Text(
                        draft.image.trim().isEmpty ? 'No image yet.' : 'Image added. You can replace it.',
                        style: TextStyle(color: palette.textMuted, fontSize: 13),
                      ),
                    AdminFieldError(state.errorFor(BannerDraftValidator.fieldImage)),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: state.uploading ? null : _upload,
                          icon: const Icon(Icons.photo_library_outlined),
                          label: Text(draft.image.trim().isEmpty ? 'Upload from gallery' : 'Upload a new image'),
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
              const SizedBox(height: 16),
              AdminSection(
                title: 'Text (optional)',
                child: Column(
                  children: [
                    TextField(
                      controller: _title,
                      maxLength: BannerDraftValidator.maxTitleLength,
                      textCapitalization: TextCapitalization.words,
                      style: TextStyle(color: palette.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Title',
                        hintText: 'e.g. Summer Collection',
                        errorText: state.errorFor(BannerDraftValidator.fieldTitle),
                      ),
                      onChanged: _cubit.setTitle,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _subtitle,
                      maxLength: BannerDraftValidator.maxSubtitleLength,
                      style: TextStyle(color: palette.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Subtitle',
                        hintText: 'e.g. Up to 50% off',
                        errorText: state.errorFor(BannerDraftValidator.fieldSubtitle),
                      ),
                      onChanged: _cubit.setSubtitle,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _button,
                      maxLength: BannerDraftValidator.maxButtonTextLength,
                      style: TextStyle(color: palette.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Button text',
                        hintText: 'e.g. Shop Now (empty = no button)',
                        errorText: state.errorFor(BannerDraftValidator.fieldButtonText),
                      ),
                      onChanged: _cubit.setButtonText,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              AdminSection(
                title: 'When tapped',
                child: _categoryPicker(state),
              ),
              const SizedBox(height: 16),
              AdminSection(
                title: 'Visibility',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Show in the store'),
                      subtitle: Text(
                        draft.active ? 'Customers see this banner.' : 'Hidden until you turn it on.',
                        style: TextStyle(color: palette.textMuted, fontSize: 12),
                      ),
                      value: draft.active,
                      onChanged: _cubit.setActive,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _order,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(3),
                      ],
                      style: TextStyle(color: palette.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Position',
                        helperText: 'Lower numbers come first.',
                        errorText: state.errorFor(BannerDraftValidator.fieldOrder),
                      ),
                      onChanged: (value) => _cubit.setOrder(int.tryParse(value) ?? 0),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _categoryPicker(BannerEditorState state) {
    var palette = context.palette;
    var categories = state.categories;
    if (categories == null) {
      return Row(
        children: [
          const AdminSpinner(),
          const SizedBox(width: 12),
          Text('Loading categories…', style: TextStyle(color: palette.textMuted)),
        ],
      );
    }
    var selected = state.draft.categoryId;
    var known = categories.any((category) => category.categoryId == selected);
    return DropdownButtonFormField<String>(
      initialValue: selected.isEmpty || !known ? '' : selected,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Open a category',
        helperText: selected.isNotEmpty && !known
          ? 'The category this banner opened no longer exists, so it opens all categories. Pick another one.'
          : selected.isEmpty
            ? 'Customers who tap the banner see all categories.'
            : 'Customers who tap the banner see this category\'s products.',
      ),
      items: [
        const DropdownMenuItem(value: '', child: Text('All categories')),
        // Each category followed by its subcategories ("Uniform › Somaiya").
        for (var category in CategoryTree.topLevel(categories)) ...[
          DropdownMenuItem(value: category.categoryId, child: Text(category.title, overflow: TextOverflow.ellipsis)),
          for (var child in CategoryTree.childrenOf(category.categoryId, categories))
            DropdownMenuItem(
              value: child.categoryId,
              child: Text('${category.title} › ${child.title}', overflow: TextOverflow.ellipsis),
            ),
        ],
      ],
      onChanged: (value) => _cubit.setCategory(value ?? ''),
    );
  }

  Widget _saveBar(BannerEditorState state) {
    var palette = context.palette;
    var busy = state.saving || state.uploading;
    String label;
    if (state.saving) {
      label = 'Saving…';
    } else if (state.uploading) {
      label = 'Waiting for upload…';
    } else {
      label = _isNew ? 'Create banner' : 'Save changes';
    }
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
