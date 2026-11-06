import 'package:babli_fashion/core/configs/theme/app_theme.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/session/session_resolver.dart';
import 'package:babli_fashion/presentation/splash/bloc/splash_cubit.dart';
import 'package:babli_fashion/presentation/splash/bloc/splash_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:babli_fashion/common/widgets/branding/branding_widgets.dart';

class SplashPage extends StatelessWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocListener<SplashCubit,SplashState>(
      listener: (context, state) {
        if (state is SplashResolved) {
          const SessionResolver().afterSplash(context, state.resolution);
        }
      },
      // The logo is white artwork, so the splash keeps the brand color and
      // light status bar icons in both themes.
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.darkStatusBar,
        child: Scaffold(
          backgroundColor: context.palette.brandBackground,
          body: SafeArea(
            child: Column(
              children: [
                const Expanded(
                  child: Center(
                    // The business logo, or the bundled one.
                    child: BrandLogo(),
                  ),
                ),
                CopyrightFooter(color: Colors.white.withValues(alpha: 0.8)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
