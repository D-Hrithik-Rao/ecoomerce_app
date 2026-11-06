import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/widgets/ui/app_ui.dart';
import 'package:babli_fashion/core/configs/assets/app_images.dart';
import 'package:babli_fashion/core/configs/assets/app_vectors.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/auth/entity/user.dart';
import 'package:babli_fashion/presentation/cart/pages/cart.dart';
import 'package:babli_fashion/presentation/home/bloc/user_info_display_cubit.dart';
import 'package:babli_fashion/presentation/settings/pages/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../bloc/user_info_display_state.dart';

/// Greeting with the customer's name, the cart button and the profile
/// picture (which opens Settings).
class Header extends StatelessWidget {
  const Header({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => UserInfoDisplayCubit()..displayUserInfo(),
      child: Padding(
        padding: const EdgeInsets.only(
            top: 16,
            right: 16,
            left: 16
          ),
          child: BlocBuilder < UserInfoDisplayCubit, UserInfoDisplayState > (
            builder: (context, state) {
              if (state is UserInfoLoading) {
                return const SizedBox(
                  height: 48,
                  child: Center(child: SizedBox(height: 24, width: 24, child: CircularProgressIndicator(strokeWidth: 2.5))),
                );
              }
              if (state is UserInfoLoaded) {
                return _row(context, state.user);
              }
              if (state is LoadUserInfoFailure) {
                // Keep Settings (and sign out) and the cart reachable even
                // when the profile document is missing.
                return _row(context, null);
              }
              return Container();
            },
          ),
      ),
    );
  }

  Widget _row(BuildContext context, UserEntity ? user) {
    return Row(
      children: [
        Expanded(child: _greeting(context, user)),
        const SizedBox(width: 12),
        _card(context),
        const SizedBox(width: 10),
        _profileImage(user, context),
      ],
    );
  }

  Widget _greeting(BuildContext context, UserEntity ? user) {
    var name = user?.firstName.trim() ?? '';
    var palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name.isEmpty ? 'Hello 👋' : 'Hello, $name 👋',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 20,
            color: context.isDarkMode ? palette.textEmphasis : palette.primary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          user == null
            ? 'What are you looking for?'
            : 'Discover the latest for ${user.gender == 1 ? 'Men' : 'Women'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: palette.textMuted),
        ),
      ],
    );
  }

  Widget _profileImage(UserEntity ? user,BuildContext context) {
    return Tooltip(
      message: 'Settings',
      child: GestureDetector(
        onTap: (){
          AppNavigator.push(context, const SettingsPage());
        },
        child: Container(
          height: 44,
          width: 44,
          decoration: BoxDecoration(
            image: DecorationImage(
              fit: BoxFit.cover,
              image: user == null || user.image.isEmpty ?
              const AssetImage(
                AppImages.profile
              ) : NetworkImage(
                user.image
              )
            ),
            color: context.palette.avatarPlaceholder,
            border: Border.all(color: context.palette.primarySoft, width: 2),
            shape: BoxShape.circle
          ),
        ),
      ),
    );
  }

  Widget _card(BuildContext context) {
    return CircleIconButton(
      tooltip: 'Cart',
      onPressed: (){
        AppNavigator.push(context,const CartPage());
      },
      icon: SvgPicture.asset(
        AppVectors.bag,
        colorFilter: ColorFilter.mode(context.palette.icon, BlendMode.srcIn),
      ),
    );
  }
}
