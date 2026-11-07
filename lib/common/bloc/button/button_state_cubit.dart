import 'package:dartz/dartz.dart';
import 'package:babli_fashion/common/bloc/button/button_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/usecase/usecase.dart';

class ButtonStateCubit extends Cubit<ButtonState> {
  ButtonStateCubit() : super(ButtonInitialState());


  Future<void> execute({dynamic params,required UseCase usecase }) async {
    _emit(ButtonLoadingState());
    try {
      Either returnedData = await usecase.call(params: params);
      returnedData.fold(
        (error) {
          _emit(
            ButtonFailureState(
            errorMessage: error
          )
         );
        },
        (data) {
          _emit(ButtonSuccessState(data: data));
        }
      );

    } catch (e) {
      _emit(
        ButtonFailureState(
          errorMessage: e.toString()
        )
      );
    }
  }

  /// Keeps the button busy after a success while the screen still works
  /// (e.g. resolving where to go next), so it can't be tapped again.
  void hold() => _emit(ButtonLoadingState());

  /// The screen may be closed while the use case runs; its result is then
  /// dropped instead of throwing.
  void _emit(ButtonState next) {
    if (!isClosed) emit(next);
  }
}
