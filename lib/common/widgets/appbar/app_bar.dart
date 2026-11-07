import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

import '../ui/app_ui.dart';

class BasicAppbar extends StatelessWidget implements PreferredSizeWidget {
  final Widget ? title;
  final Widget ? action;
  final Color ? backgroundColor;
  final bool hideBack;
  final double ? height;
  const BasicAppbar({
    this.title,
    this.hideBack = false,
    this.action,
    this.backgroundColor ,
    this.height,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: backgroundColor ?? Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      automaticallyImplyLeading: false,
      toolbarHeight: height ?? 72 ,
      title: title ?? const Text(''),
      titleSpacing: 0,
      titleTextStyle: TextStyle(
        fontFamily: 'CircularStd',
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: context.palette.textEmphasis,
      ),
      leadingWidth: 68,
      actions: [
        action ?? Container(),
        const SizedBox(width: 8),
      ],
      leading: hideBack ? null : Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Center(
          child: CircleIconButton(
            tooltip: 'Back',
            onPressed: (){
              Navigator.maybePop(context);
            },
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 16,
              color: context.palette.icon
            ),
          ),
        ),
      ),
    );
  }

  @override
  Size get preferredSize => Size.fromHeight(height ?? 72);
}
