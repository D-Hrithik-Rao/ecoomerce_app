import 'package:babli_fashion/common/bloc/button/button_state_cubit.dart';
import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/common/widgets/button/basic_reactive_button.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/data/auth/models/user_signin_req.dart';
import 'package:babli_fashion/domain/auth/entity/session_role.dart';
import 'package:babli_fashion/domain/auth/usecases/signin_with_role.dart';
import 'package:babli_fashion/presentation/admin/pages/admin_shell.dart';
import 'package:babli_fashion/presentation/auth/pages/forgot_password.dart';
import 'package:babli_fashion/presentation/auth/widgets/auth_header.dart';
import 'package:babli_fashion/presentation/home/pages/home.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../common/bloc/button/button_state.dart';

class EnterPasswordPage extends StatelessWidget {
  final UserSigninReq signinReq;
  EnterPasswordPage({
    required this.signinReq,
    super.key
  });

  final TextEditingController _passwordCon = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const BasicAppbar(),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 24
        ),
        child: BlocProvider(
          create: (context) => ButtonStateCubit(),
          child: BlocListener<ButtonStateCubit,ButtonState>(
            listener: (context, state) {
              if (state is ButtonFailureState){
                var snackbar = SnackBar(content: Text(state.errorMessage),behavior: SnackBarBehavior.floating,);
                ScaffoldMessenger.of(context).showSnackBar(snackbar);
              }

              if (state is ButtonSuccessState) {
                if (state.data == SessionRole.admin) {
                  AppNavigator.pushAndRemove(context, const AdminShell());
                } else {
                  AppNavigator.pushAndRemove(context, const HomePage());
                }
              }
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _siginText(context),
                const SizedBox(height: 32,),
                _passwordField(context),
                const SizedBox(height: 20,),
                _continueButton(context),
                const SizedBox(height: 24,),
                Center(child: _forgotPassword(context))
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _siginText(BuildContext context) {
    return AuthHeader(
      title: 'Sign in',
      subtitle: (signinReq.email ?? '').trim().isEmpty ? 'Enter your password.' : 'Enter the password for ${(signinReq.email ?? '').trim()}.',
    );
  }

  Widget _passwordField(BuildContext context) {
    return TextField(
      controller: _passwordCon,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      decoration: InputDecoration(
        hintText: 'Enter Password',
        prefixIcon: Icon(Icons.lock_outline_rounded, color: context.palette.iconMuted),
      ),
    );
  }

  Widget _continueButton(BuildContext context) {
    return Builder(
      builder: (context) {
        return BasicReactiveButton(
          onPressed: (){
            signinReq.password = _passwordCon.text;
            context.read<ButtonStateCubit>().execute(
              usecase: SigninWithRoleUseCase(),
              params: signinReq
            );
          },
          title: 'Continue'
        );
      }
    );
  }

  Widget _forgotPassword(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: TextStyle(
          color: context.palette.textMuted,
          fontFamily: 'CircularStd',
          fontSize: 14
        ),
        children:  [
          const TextSpan(
            text: "Forgot password? "
          ),
           TextSpan(
            text: 'Reset',
            recognizer:TapGestureRecognizer()..onTap = () {
              AppNavigator.push(context, ForgotPasswordPage());
            } ,
            style: authLinkStyle(context)
          )
        ]

      ),
    );
  }
}