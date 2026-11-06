import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/widgets/button/basic_app_button.dart';
import 'package:babli_fashion/core/configs/assets/app_images.dart';
import 'package:babli_fashion/core/configs/theme/app_theme.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class OrderPlacedPage extends StatelessWidget {
  const OrderPlacedPage({super.key});

  @override
  Widget build(BuildContext context) {
    // The illustration is mostly white, so the page keeps the brand color and
    // light status bar icons in both themes; only the bottom panel follows
    // the theme.
    var palette = context.palette;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.darkStatusBar,
      child: Scaffold(
        backgroundColor: palette.brandBackground,
        body: Column(
          children: [
            Expanded(
              child: SafeArea(
                bottom: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Image.asset(
                      AppImages.orderPlaced
                    ),
                  ),
                ),
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
              decoration: BoxDecoration(
                color: palette.card,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(28),
                  topRight: Radius.circular(28)
                )
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      height: 56,
                      width: 56,
                      decoration: BoxDecoration(color: palette.primarySoft, shape: BoxShape.circle),
                      child: Icon(
                        Icons.check_rounded,
                        size: 32,
                        color: context.isDarkMode ? palette.textEmphasis : palette.primary,
                      ),
                    ),
                    const SizedBox(height: 16,),
                    Text(
                      'Order Placed Successfully',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 22,
                        color: palette.textEmphasis
                      ),
                    ),
                    const SizedBox(height: 8,),
                    Text(
                      'Thank you for shopping with us. You can follow your order in My Orders.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, height: 1.4, color: palette.textMuted),
                    ),
                    const SizedBox(height: 28,),
                    BasicAppButton(
                      title: 'Continue Shopping',
                      onPressed: (){
                        AppNavigator.pushAndRemove(context, const HomePage());
                      }
                    )
                  ],
                ),
              ),
            )
          ],
        ),
      ),
    );
  }
}
