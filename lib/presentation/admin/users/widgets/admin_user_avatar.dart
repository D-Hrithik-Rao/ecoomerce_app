import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/admin/entities/admin_user.dart';
import 'package:flutter/material.dart';

import '../helpers/user_display.dart';

/// Round profile photo, or the user's initials while there is no photo (or
/// it cannot be loaded). Decorative: the name is always shown next to it.
class AdminUserAvatar extends StatelessWidget {
  final AdminUserEntity user;
  final double size;

  const AdminUserAvatar({
    required this.user,
    this.size = 44,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    // Opaque tint, so the initials keep their contrast on any background.
    var tint = Color.alphaBlend(
      palette.primary.withValues(alpha: context.isDarkMode ? 0.35 : 0.14),
      palette.secondBackground,
    );
    var initials = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
      child: Text(
        user.initials,
        maxLines: 1,
        style: TextStyle(
          color: palette.textEmphasis,
          fontSize: size * 0.36,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    var url = user.imageUrl;
    Widget avatar = initials;
    if (url != null) {
      avatar = ClipOval(
        child: SizedBox(
          width: size,
          height: size,
          child: ColoredBox(
            color: palette.imageBackground,
            child: Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
              loadingBuilder: (context, child, progress) => progress == null ? child : initials,
              errorBuilder: (context, error, stackTrace) => initials,
            ),
          ),
        ),
      );
    }
    return ExcludeSemantics(child: avatar);
  }
}
