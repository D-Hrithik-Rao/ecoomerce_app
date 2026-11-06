import 'package:babli_fashion/common/helper/images/image_display.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/product_draft_validator.dart';
import 'package:flutter/material.dart';

import '../admin_form_theme.dart';
import '../../../widgets/admin_network_image.dart';

const _tileSize = 92.0;

/// Image tiles (first = cover) with move left/right and remove, a tile per
/// upload in progress, and "Upload from gallery" / "Add image URL" buttons.
class ProductImagesField extends StatelessWidget {
  final List<String> images;
  final int uploadsInProgress;
  final String ? errorText;
  final VoidCallback onUpload;
  final VoidCallback onAddUrl;
  final ValueChanged<int> onRemove;
  final void Function(int from, int to) onMove;

  const ProductImagesField({
    required this.images,
    required this.uploadsInProgress,
    required this.errorText,
    required this.onUpload,
    required this.onAddUrl,
    required this.onRemove,
    required this.onMove,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var canAdd = images.length + uploadsInProgress < ProductDraftValidator.maxImages;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AdminHint(
          'The first image is the cover shown on product cards. '
          // A no-break space keeps "5 MB" on one line.
          'Up to ${ProductDraftValidator.maxImages} images: JPEG, PNG, WebP or GIF under 5 MB.',
        ),
        const SizedBox(height: 12),
        if (images.isEmpty && uploadsInProgress == 0)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            decoration: BoxDecoration(
              color: palette.background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              children: [
                Icon(Icons.add_photo_alternate_outlined, size: 32, color: palette.iconMuted),
                const SizedBox(height: 8),
                Text(
                  'No images yet. You can save now and add photos later.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.textMuted),
                ),
              ],
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < images.length; i++)
                _ImageTile(
                  url: images[i],
                  index: i,
                  count: images.length,
                  onRemove: () => onRemove(i),
                  onMoveLeft: i > 0 ? () => onMove(i, i - 1) : null,
                  onMoveRight: i < images.length - 1 ? () => onMove(i, i + 1) : null,
                ),
              for (var i = 0; i < uploadsInProgress; i++)
                const _UploadingTile(),
            ],
          ),
        AdminFieldError(errorText),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: canAdd ? onUpload : null,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Upload from gallery'),
            ),
            OutlinedButton.icon(
              onPressed: canAdd ? onAddUrl : null,
              icon: const Icon(Icons.link_rounded),
              label: const Text('Add image URL'),
            ),
          ],
        ),
        if (!canAdd)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: AdminHint('Maximum of ${ProductDraftValidator.maxImages} images reached.'),
          ),
      ],
    );
  }
}

class _ImageTile extends StatelessWidget {
  final String url;
  final int index;
  final int count;
  final VoidCallback onRemove;
  final VoidCallback ? onMoveLeft;
  final VoidCallback ? onMoveRight;

  const _ImageTile({
    required this.url,
    required this.index,
    required this.count,
    required this.onRemove,
    required this.onMoveLeft,
    required this.onMoveRight,
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Semantics(
      label: index == 0 ? 'Cover image' : 'Image ${index + 1} of $count',
      child: SizedBox(
        width: _tileSize,
        height: _tileSize,
        child: Stack(
          children: [
            AdminNetworkImage(
              url: ImageDisplayHelper.generateProductImageURL(url),
              width: _tileSize,
              height: _tileSize,
            ),
            if (index == 0)
              Positioned(
                left: 4,
                top: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: palette.primary,
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: Text(
                    'Cover',
                    style: TextStyle(
                      color: palette.onPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            Positioned(
              right: 2,
              top: 2,
              child: _TileButton(
                icon: Icons.close_rounded,
                tooltip: 'Remove image',
                onPressed: onRemove,
              ),
            ),
            Positioned(
              left: 2,
              bottom: 2,
              child: _TileButton(
                icon: Icons.chevron_left_rounded,
                tooltip: index == 1 ? 'Make cover' : 'Move left',
                onPressed: onMoveLeft,
              ),
            ),
            Positioned(
              right: 2,
              bottom: 2,
              child: _TileButton(
                icon: Icons.chevron_right_rounded,
                tooltip: 'Move right',
                onPressed: onMoveRight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TileButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback ? onPressed;

  const _TileButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    if (onPressed == null) return const SizedBox.shrink();
    var palette = context.palette;
    return Material(
      color: palette.background.withValues(alpha: 0.88),
      shape: CircleBorder(side: BorderSide(color: palette.border)),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, size: 18, color: palette.icon),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 30, height: 30),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

class _UploadingTile extends StatelessWidget {
  const _UploadingTile();

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    return Container(
      width: _tileSize,
      height: _tileSize,
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const AdminSpinner(size: 22),
          const SizedBox(height: 8),
          Text('Uploading', style: TextStyle(color: palette.textMuted, fontSize: 11)),
        ],
      ),
    );
  }
}
