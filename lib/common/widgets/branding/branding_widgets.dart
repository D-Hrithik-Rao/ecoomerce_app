import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/configs/assets/app_vectors.dart';
import '../../../core/configs/theme/theme_extensions.dart';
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
      builder: (context, branding) => Padding(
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

/// The business logo from `Public/profile.logoUrl`, or the bundled logo
/// (white artwork, made for the brand background) when there is none or it
/// fails to load.
class BrandLogo extends StatelessWidget {
  final double ? height;
  final double ? width;

  const BrandLogo({this.height, this.width, super.key});

  @override
  Widget build(BuildContext context) {
    return BrandingBuilder(
      builder: (context, branding) {
        Widget bundled() => SvgPicture.asset(AppVectors.appLogo, height: height, width: width);
        if (branding.businessLogoUrl.isEmpty) return bundled();
        return Image.network(
          branding.businessLogoUrl,
          height: height ?? 120,
          width: width,
          fit: BoxFit.contain,
          semanticLabel: branding.businessName,
          errorBuilder: (context, error, stackTrace) => bundled(),
        );
      },
    );
  }
}
