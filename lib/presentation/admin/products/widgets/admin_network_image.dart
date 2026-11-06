import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

/// Network image for admin lists and forms with a theme-aware placeholder
/// while loading and when the URL is empty or broken. Pass a URL already
/// resolved with `ImageDisplayHelper`.
class AdminNetworkImage extends StatelessWidget {
  final String url;
  final double width;
  final double height;
  final double borderRadius;
  final BoxShape shape;
  final BoxFit fit;
  final IconData placeholderIcon;

  /// Fades the image, e.g. for archived products.
  final bool dimmed;

  const AdminNetworkImage({
    required this.url,
    required this.width,
    required this.height,
    this.borderRadius = 8,
    this.shape = BoxShape.rectangle,
    this.fit = BoxFit.cover,
    this.placeholderIcon = Icons.image_outlined,
    this.dimmed = false,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var radius = shape == BoxShape.circle ? null : BorderRadius.circular(borderRadius);
    // Decode thumbnails at about twice the box width instead of full size
    // (keeps memory low in long lists, and landscape images stay sharp when
    // BoxFit.cover scales them up to the box height).
    var cacheWidth = (width * MediaQuery.devicePixelRatioOf(context) * 2).round();

    Widget placeholder(IconData icon, {bool loading = false}) {
      return Container(
        width: width,
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.background,
          shape: shape,
          borderRadius: radius,
          border: Border.all(color: palette.border),
        ),
        child: loading
          ? SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: palette.iconMuted),
            )
          : Icon(icon, color: palette.iconMuted, size: width < 60 ? 20 : 28),
      );
    }

    Widget image;
    if (url.trim().isEmpty) {
      image = placeholder(placeholderIcon);
    } else {
      image = Container(
        width: width,
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: palette.imageBackground,
          shape: shape,
          borderRadius: radius,
        ),
        child: Image.network(
          url,
          width: width,
          height: height,
          fit: fit,
          cacheWidth: cacheWidth > 0 ? cacheWidth : null,
          loadingBuilder: (context, child, progress) =>
            progress == null ? child : placeholder(placeholderIcon, loading: true),
          errorBuilder: (context, error, stackTrace) => placeholder(Icons.broken_image_outlined),
        ),
      );
    }

    if (!dimmed) return image;
    return Opacity(opacity: 0.55, child: image);
  }
}
