import 'package:babli_fashion/domain/auth/entity/session_role.dart';
import 'package:babli_fashion/domain/auth/usecases/is_logged_in.dart';
import 'package:babli_fashion/domain/auth/usecases/resolve_session_role.dart';
import 'package:babli_fashion/presentation/splash/bloc/splash_state.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class SplashCubit extends Cubit<SplashState> {

  SplashCubit() : super(DisplaySplash());

  void appStarted() async {
    await Future.delayed(const Duration(seconds: 2));
    var isLoggedIn = await sl < IsLoggedInUseCase > ().call();
    if (!isLoggedIn) {
      emit(
        UnAuthenticated()
      );
      return;
    }
    var role = await sl < ResolveSessionRoleUseCase > ().call();
    switch (role) {
      case SessionRole.admin:
        emit(AdminAuthenticated());
        break;
      case SessionRole.disabled:
        emit(AccountDisabled());
        break;
      case SessionRole.signedOut:
        emit(SessionExpired());
        break;
      case SessionRole.customer:
        emit(Authenticated());
        break;
    }
  }
}
