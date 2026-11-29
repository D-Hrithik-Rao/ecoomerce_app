import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/try_on/widgets/checkerboard.dart';
import 'package:flutter/material.dart';

import '../admin_form_theme.dart';

const _previewWidth = 120.0;
const _previewHeight = 150.0;

/// The product's try-on image: a preview on a checkerboard (so a transparent
/// background shows as such), remove, and "Upload PNG" / "Add image URL".
/// Customers see a "Try it on" button when the product has one.
class ProductTryOnField extends StatelessWidget {
  final String url;
  final bool uploading;
  final String ? errorText;
  final VoidCallback onUpload;
  final VoidCallback onAddUrl;
  final VoidCallback onRemove;

  const ProductTryOnField({
    required this.url,
    required this.uploading,
    required this.errorText,
    required this.onUpload,
    required this.onAddUrl,
    required this.onRemove,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var link = url.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AdminHint(
          'Customers see a "Try it on" button and can place this image over their own photo. Use a '
          'front photo of only the garment (no model) on a transparent background, as a PNG under 5 MB.',
        ),
        const SizedBox(height: 12),
        if (uploading)
          _frame(
            context,
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const AdminSpinner(size: 22),
                const SizedBox(height: 8),
                Text('Uploading', style: TextStyle(color: palette.textMuted, fontSize: 11)),
              ],
            ),
          )
        else if (link.isEmpty)
          Container(
            key: const Key('try-on-empty'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            decoration: BoxDecoration(
              color: palette.background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              children: [
                Icon(Icons.checkroom_outlined, size: 32, color: palette.iconMuted),
                const SizedBox(height: 8),
                Text(
                  'No try-on image. The product has no "Try it on" button.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.textMuted),
                ),
              ],
            ),
          )
        else
          Stack(
            children: [
              _frame(
                context,
                Image.network(
                  link,
                  key: const Key('try-on-preview'),
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stack) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        'Could not load this image.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: palette.danger, fontSize: 12),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 4,
                top: 4,
                child: Material(
                  color: palette.background.withValues(alpha: 0.9),
                  shape: CircleBorder(side: BorderSide(color: palette.border)),
                  clipBehavior: Clip.antiAlias,
                  child: IconButton(
                    tooltip: 'Remove try-on image',
                    onPressed: onRemove,
                    icon: Icon(Icons.close_rounded, size: 18, color: palette.icon),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
            ],
          ),
        AdminFieldError(errorText),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: uploading ? null : onUpload,
              icon: const Icon(Icons.upload_rounded),
              label: Text(link.isEmpty ? 'Upload PNG' : 'Replace with PNG'),
            ),
            OutlinedButton.icon(
              onPressed: uploading ? null : onAddUrl,
              icon: const Icon(Icons.link_rounded),
              label: const Text('Add image URL'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _frame(BuildContext context, Widget child) {
    var palette = context.palette;
    return Container(
      width: _previewWidth,
      height: _previewHeight,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Checkerboard(child: child),
    );
  }
}
