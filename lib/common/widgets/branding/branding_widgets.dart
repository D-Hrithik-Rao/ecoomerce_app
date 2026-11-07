import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/configs/assets/app_vectors.dart';
import '../../../core/configs/theme/theme_extensions.dart';
import '../../../domain/business/entities/branding.dart';
import '../../bloc/branding/branding_cubit.dart';

/// "© {copyrightText} · Powered by {platformName}" from the app's branding.
class CopyrightFooter extends StatelessWidget {
  /// Text color; defaults to the palette's muted text.
  final Color ? color;
  final EdgeInsetsGeometry padding;

  const CopyrightFooter({
    this.color,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    super.key
  });

  @override
  Widget build(BuildContext context) {
    return BrandingBuilder(
      // Full width, so a one-line footer is centred in a start-aligned
      // column too.
      builder: (context, branding) => Container(
        width: double.infinity,
        padding: padding,
        child: Text(
          branding.footerText,
          key: const ValueKey('copyright-footer'),
          textAlign: TextAlign.center,
          style: TextStyle(color: color ?? context.palette.textMuted, fontSize: 12, height: 1.4),
        ),
      ),
    );
  }
}

/// The business logo from `Public/profile.logoUrl`. Without one (or until
/// it loads, or when it fails) the fallback: the bundled logo in the Babli
/// build, a neutral store icon in every other business's build. Both are
/// white artwork for the brand background; when the network logo fails, the
/// fallback brings its own brand-coloured tile, so it stays visible on a
/// light card.
class BrandLogo extends StatelessWidget {
  final double ? height;
  final double ? width;

  const BrandLogo({this.height, this.width, super.key});

  @override
  Widget build(BuildContext context) {
    return BrandingBuilder(
      builder: (context, branding) {
        Widget fallback() {
          if (BrandingEntity.hasBundledLogo) return SvgPicture.asset(AppVectors.appLogo, height: height, width: width);
          var size = height ?? width ?? 96;
          return SizedBox(
            height: height ?? size,
            width: width ?? size,
            child: Icon(Icons.storefront_rounded, color: Colors.white, size: size * 0.8,
              semanticLabel: branding.businessName),
          );
        }
        Widget onBrand() => DecoratedBox(
          key: const ValueKey('brand-logo-fallback'),
          decoration: BoxDecoration(
            color: context.palette.brandBackground,
            borderRadius: BorderRadius.circular(8),
          ),
          child: fallback(),
        );
        if (branding.businessLogoUrl.isEmpty) return fallback();
        return Image.network(
          branding.businessLogoUrl,
          height: height ?? 120,
          width: width,
          fit: BoxFit.contain,
          semanticLabel: branding.businessName,
          // Keep the fallback in place while the logo downloads, instead of
          // an empty area.
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
            wasSynchronouslyLoaded || frame != null ? child : onBrand(),
          errorBuilder: (context, error, stackTrace) => onBrand(),
        );
      },
    );
  }
}
