import 'package:babli_fashion/common/bloc/button/button_state.dart';
import 'package:babli_fashion/common/bloc/button/button_state_cubit.dart';
import 'package:babli_fashion/common/helper/bottomsheet/app_bottomsheet.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/data/auth/models/user_creation_req.dart';
import 'package:babli_fashion/domain/auth/usecases/siginup.dart';
import 'package:babli_fashion/presentation/auth/bloc/age_selection_cubit.dart';
import 'package:babli_fashion/presentation/auth/bloc/ages_display_cubit.dart';
import 'package:babli_fashion/presentation/auth/bloc/gender_selection_cubit.dart';
import 'package:babli_fashion/presentation/auth/widgets/ages.dart';
import 'package:babli_fashion/presentation/auth/widgets/auth_header.dart';
import 'package:babli_fashion/presentation/session/session_resolver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../common/widgets/appbar/app_bar.dart';
import '../../../common/widgets/button/basic_reactive_button.dart';

class GenderAndAgeSelectionPage extends StatelessWidget {
  final UserCreationReq userCreationReq;
  const GenderAndAgeSelectionPage({
    required this.userCreationReq,
    super.key
  });

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (context) => GenderSelectionCubit()),
        BlocProvider(create: (context) => AgeSelectionCubit()),
        BlocProvider(create: (context) => AgesDisplayCubit()),
        BlocProvider(create: (context) => ButtonStateCubit())
      ],
      // No leaving while the account is being created or the session is
      // being resolved (the result would land on the wrong screen).
      child: BlocBuilder<ButtonStateCubit, ButtonState>(
        builder: (context, buttonState) {
          var busy = buttonState is ButtonLoadingState;
          return PopScope(
            canPop: !busy,
            child: Scaffold(
      appBar: BasicAppbar(hideBack: busy),
        body: BlocListener<ButtonStateCubit,ButtonState>(
            listener: (context, state) {
              if (state is ButtonFailureState){
                var snackbar = SnackBar(content: Text(state.errorMessage),behavior: SnackBarBehavior.floating,);
                ScaffoldMessenger.of(context).showSnackBar(snackbar);
              }
              // The account is created and signed in at this point. Stay
              // busy until the next screen opens, so Finish can't run the
              // signup a second time.
              if (state is ButtonSuccessState) {
                context.read<ButtonStateCubit>().hold();
                const SessionResolver().afterSignUp(context);
              }
            },
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 24
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _tellUs(),
                        const SizedBox(height: 28, ),
                          _genders(context),
                          const SizedBox(height: 28, ),
                            howOld(),
                            const SizedBox(height: 12, ),
                              _age(),
                      ],
                    ),
                ),
                const Spacer(),
                  _finishButton(context)
              ],
            ),
          ),
            ),
          );
        },
      ),
    );
  }

  Widget _tellUs() {
    return const AuthHeader(
      title: 'Tell us about yourself',
      subtitle: 'We use this to show you the most relevant products.',
    );
  }

  Widget _genders(BuildContext context) {
    return BlocBuilder<GenderSelectionCubit,int>(
      builder: (context,state) {
        return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          genderTile(context,1,'Men'),
          const SizedBox(width: 20,),
          genderTile(context,2,'Women'),
        ],
      );
      }

    );
  }

  Expanded genderTile(BuildContext context,int genderIndex,String gender) {
    var isSelected = context.read<GenderSelectionCubit>().selectedIndex == genderIndex;
    return Expanded(
        flex: 1,
        child: GestureDetector(
          onTap: (){
            context.read<GenderSelectionCubit>().selectGender(genderIndex);
          },
          child: Container(
            height: 56,
            decoration: BoxDecoration(
              color: isSelected ?
               context.palette.primary : context.palette.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected ? context.palette.primary :
                  (context.isDarkMode ? context.palette.border : context.palette.divider)
              ),
            ),
            child: Center(
              child: Text(
                gender,
                style: TextStyle(
                  color: isSelected ? context.palette.onPrimary : context.palette.textEmphasis,
                  fontWeight: FontWeight.w500,
                  fontSize: 16
                ),
              ),
            ),
          ),
        ),
      );
  }

  Widget howOld() {
    return const Text(
      'How old are you?',
      style: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w500
      ),
    );
  }

  Widget _age() {
    return BlocBuilder<AgeSelectionCubit,String>(
      builder: (context,state) {
      return GestureDetector(
        onTap: (){
          AppBottomsheet.display(
            context,
            MultiBlocProvider(
            providers: [
              BlocProvider.value(value: context.read<AgeSelectionCubit>(),),
              BlocProvider.value(value: context.read<AgesDisplayCubit>()..displayAges())
            ],
            child: const Ages()
            )
          );
        },
        child: Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: context.palette.secondBackground,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.palette.divider),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                state
              ),
              const Icon(
                Icons.keyboard_arrow_down
              )
            ],
          ),
        ),
      );
      }
    );
  }

  Widget _finishButton(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: BoxDecoration(
        color: context.palette.background,
        border: Border(top: BorderSide(color: context.palette.divider)),
      ),
      child: SafeArea(
        top: false,
        child: Builder(
          builder: (context) {
            return BasicReactiveButton(
              onPressed: (){
                userCreationReq.gender = context.read<GenderSelectionCubit>().selectedIndex;
                userCreationReq.age = context.read<AgeSelectionCubit>().selectedAge;
                context.read<ButtonStateCubit>().execute(
                  usecase: SignupUseCase(),
                  params: userCreationReq
                );
              },
              title: 'Finish'
            );
          }
        ),
      ),
    );
  }
}