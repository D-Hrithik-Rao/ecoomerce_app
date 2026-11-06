import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/common/widgets/button/basic_app_button.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/data/auth/models/user_signin_req.dart';
import 'package:babli_fashion/common/widgets/branding/branding_widgets.dart';
import 'package:babli_fashion/presentation/auth/pages/activate_admin_key.dart';
import 'package:babli_fashion/presentation/auth/pages/enter_password.dart';
import 'package:babli_fashion/presentation/auth/pages/signup.dart';
import 'package:babli_fashion/presentation/auth/widgets/auth_header.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

class SigninPage extends StatelessWidget {
  SigninPage({super.key});

  final TextEditingController _emailCon = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const BasicAppbar(hideBack: true,),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 24
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _siginText(context),
            const SizedBox(height: 32,),
            _emailField(context),
            const SizedBox(height: 20,),
            _continueButton(context),
            const SizedBox(height: 24,),
            Center(child: _createAccount(context)),
            const SizedBox(height: 12,),
            Center(child: _activateWithKey(context)),
            const SizedBox(height: 32,),
            const CopyrightFooter(),
          ],
        ),
      ),
    );
  }

  Widget _activateWithKey(BuildContext context) {
    return TextButton.icon(
      onPressed: () => AppNavigator.push(context, const ActivateAdminKeyPage()),
      icon: const Icon(Icons.key_rounded, size: 18),
      label: const Text('Admin? Activate with key'),
    );
  }

  Widget _siginText(BuildContext context) {
    return const AuthHeader(
      title: 'Sign in',
      subtitle: 'Welcome back! Enter your email to continue shopping.',
    );
  }

  Widget _emailField(BuildContext context) {
    return TextField(
      controller: _emailCon,
      keyboardType: TextInputType.emailAddress,
      decoration: InputDecoration(
        hintText: 'Enter Email',
        prefixIcon: Icon(Icons.mail_outline_rounded, color: context.palette.iconMuted),
      ),
    );
  }

  Widget _continueButton(BuildContext context) {
    return BasicAppButton(
      onPressed: (){
        AppNavigator.push(
          context, 
          EnterPasswordPage(
            signinReq: UserSigninReq(
              email: _emailCon.text,
            ),
          )
        );
      },
      title: 'Continue'
    );
  }

  Widget _createAccount(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: TextStyle(
          color: context.palette.textMuted,
          fontFamily: 'CircularStd',
          fontSize: 14
        ),
        children:  [
          const TextSpan(
            text: "Don't you have an account? "
          ),
           TextSpan(
            text: 'Create one',
            recognizer:TapGestureRecognizer()..onTap = () {
              AppNavigator.push(context,SignupPage());
            } ,
            style: authLinkStyle(context)
          )
        ]

      ),
    );
  }
}