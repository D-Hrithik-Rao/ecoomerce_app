import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

/// Square image thumbnail with a themed placeholder while loading, when the
/// URL is empty and when the image cannot be loaded. Pass a full URL (see
/// `ImageDisplayHelper`).
class AdminNetworkThumbnail extends StatelessWidget {
  final String imageUrl;
  final double size;
  final IconData placeholderIcon;

  const AdminNetworkThumbnail({
    required this.imageUrl,
    this.size = 56,
    this.placeholderIcon = Icons.image_outlined,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var radius = BorderRadius.circular(8);
    var placeholder = ColoredBox(
      color: palette.background,
      child: Center(
        child: Icon(placeholderIcon, size: size * 0.42, color: palette.iconMuted),
      ),
    );

    Widget content = placeholder;
    if (imageUrl.trim().isNotEmpty) {
      content = ColoredBox(
        color: palette.imageBackground,
        child: Image.network(
          imageUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
          loadingBuilder: (context, child, progress) => progress == null ? child : placeholder,
          errorBuilder: (context, error, stackTrace) => placeholder,
        ),
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: palette.border),
        ),
        child: ClipRRect(borderRadius: radius, child: content),
      ),
    );
  }
}
