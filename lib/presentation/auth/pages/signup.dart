import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/common/widgets/button/basic_app_button.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/data/auth/models/user_creation_req.dart';
import 'package:babli_fashion/presentation/auth/pages/gender_and_age_selection.dart';
import 'package:babli_fashion/presentation/auth/pages/siginin.dart';
import 'package:babli_fashion/presentation/auth/widgets/auth_header.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

class SignupPage extends StatelessWidget {
  SignupPage({super.key});

  final TextEditingController _firstNameCon = TextEditingController();
  final TextEditingController _lastNameCon = TextEditingController();
  final TextEditingController _emailCon = TextEditingController();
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _siginText(),
            const SizedBox(height: 28,),
            _firstNameField(),
            const SizedBox(height: 14,),
            _lastNameField(),
            const SizedBox(height: 14,),
            _emailField(),
            const SizedBox(height: 14,),
            _passwordField(context),
            const SizedBox(height: 24,),
            _continueButton(context),
            const SizedBox(height: 24,),
            Center(child: _createAccount(context))
          ],
        ),
      ),
    );
  }

  Widget _siginText() {
    return const AuthHeader(
      title: 'Create Account',
      subtitle: 'Join us to save favorites and order in a few taps.',
    );
  }

  Widget _firstNameField() {
    return TextField(
      controller: _firstNameCon,
      textCapitalization: TextCapitalization.words,
      decoration: const InputDecoration(
        hintText: 'First name'
      ),
    );
  }

  Widget _lastNameField() {
    return TextField(
      controller: _lastNameCon,
      textCapitalization: TextCapitalization.words,
      decoration: const InputDecoration(
        hintText: 'Last name'
      ),
    );
  }

  Widget _emailField() {
    return TextField(
      controller: _emailCon,
      keyboardType: TextInputType.emailAddress,
      decoration: const InputDecoration(
        hintText: 'Email Address'
      ),
    );
  }

  Widget _passwordField(BuildContext context) {
    return TextField(
      controller: _passwordCon,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      decoration: const InputDecoration(
        hintText: 'Password'
      ),
    );
  }

  Widget _continueButton(BuildContext context) {
    return BasicAppButton(
      onPressed: (){
        AppNavigator.push(
          context,
          GenderAndAgeSelectionPage(
            userCreationReq: UserCreationReq(
              firstName: _firstNameCon.text,
              email: _emailCon.text, 
              lastName: _lastNameCon.text,
              password: _passwordCon.text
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
            text: "Do you have an account? "
          ),
           TextSpan(
            text: 'Sign in',
            recognizer:TapGestureRecognizer()..onTap = () {
              AppNavigator.pushReplacement(context, SigninPage());
            } ,
            style: authLinkStyle(context)
          )
        ]

      ),
    );
  }
}