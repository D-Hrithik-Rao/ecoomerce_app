import 'package:babli_fashion/presentation/session/session_resolver.dart';
import 'package:babli_fashion/presentation/splash/bloc/splash_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class SplashCubit extends Cubit<SplashState> {
  final SessionResolver _resolver;

  SplashCubit({SessionResolver resolver = const SessionResolver()})
    : _resolver = resolver,
      super(DisplaySplash());

  void appStarted() async {
    await Future.delayed(const Duration(seconds: 2));
    emit(SplashResolved.of(await _resolver.resolve()));
  }
}
