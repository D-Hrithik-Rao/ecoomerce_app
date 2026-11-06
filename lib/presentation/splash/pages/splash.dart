import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/core/configs/assets/app_vectors.dart';
import 'package:babli_fashion/core/configs/theme/app_theme.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/presentation/admin/pages/admin_shell.dart';
import 'package:babli_fashion/presentation/auth/pages/siginin.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:babli_fashion/presentation/splash/bloc/splash_cubit.dart';
import 'package:babli_fashion/presentation/splash/bloc/splash_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';

class SplashPage extends StatelessWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocListener<SplashCubit,SplashState>(
      listener: (context, state) {
        if (state is AccountDisabled) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('This account has been deactivated. Please contact support.'),
              behavior: SnackBarBehavior.floating,
            )
          );
        }
        if (state is SessionExpired) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Your session has ended. Please sign in again.'),
              behavior: SnackBarBehavior.floating,
            )
          );
        }
        if(state is UnAuthenticated){
          AppNavigator.pushReplacement(context, SigninPage());
        }
        if(state is Authenticated) {
          AppNavigator.pushReplacement(context, const HomePage());
        }
        if(state is AdminAuthenticated) {
          AppNavigator.pushReplacement(context, const AdminShell());
        }
      },
      // The logo is white artwork, so the splash keeps the brand color and
      // light status bar icons in both themes.
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.darkStatusBar,
        child: Scaffold(
          backgroundColor: context.palette.brandBackground,
          body: Center(
            child: SvgPicture.asset(
              AppVectors.appLogo
            ),
          ),
        ),
      ),
    );
  }
}
