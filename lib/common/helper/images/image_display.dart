import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/core/constants/app_urls.dart';
import 'package:flutter/material.dart';

class ImageDisplayHelper {

 static String generateCategoryImageURL(String title) {
    if (title.startsWith('http')) return title;
    return AppUrl.categoryImage + title + AppUrl.alt;
  }

  static String generateProductImageURL(String title) {
    if (title.startsWith('http')) return title;
    return AppUrl.productImage + title + AppUrl.alt;
  }

  // Photos are optional: products and categories can be saved without one
  // and get photos later. An empty path shows the image background plus
  // [placeholder] instead of requesting a URL that does not exist.

  static bool hasImage(String path) => path.trim().isNotEmpty;

  static DecorationImage ? productImage(String path, {BoxFit fit = BoxFit.fill}) {
    if (!hasImage(path)) return null;
    return DecorationImage(fit: fit, image: NetworkImage(generateProductImageURL(path.trim())));
  }

  static DecorationImage ? categoryImage(String path, {BoxFit fit = BoxFit.fill}) {
    if (!hasImage(path)) return null;
    return DecorationImage(fit: fit, image: NetworkImage(generateCategoryImageURL(path.trim())));
  }

  /// Icon shown where a missing photo would be; null when there is a photo.
  static Widget ? placeholder(BuildContext context, String path, {double size = 28}) {
    if (hasImage(path)) return null;
    return Center(
      child: Icon(Icons.image_outlined, size: size, color: context.palette.iconMuted),
    );
  }
}
