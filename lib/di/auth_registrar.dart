import 'package:babli_fashion/core/di/locator.dart';
import 'package:babli_fashion/data/auth/repository/auth_repository_impl.dart';
import 'package:babli_fashion/data/auth/source/auth_firebase_service.dart';
import 'package:babli_fashion/domain/auth/repository/auth.dart';
import 'package:babli_fashion/domain/auth/usecases/get_account_status.dart';
import 'package:babli_fashion/domain/auth/usecases/get_ages.dart';
import 'package:babli_fashion/domain/auth/usecases/get_current_user_id.dart';
import 'package:babli_fashion/domain/auth/usecases/get_user.dart';
import 'package:babli_fashion/domain/auth/usecases/is_admin.dart';
import 'package:babli_fashion/domain/auth/usecases/is_logged_in.dart';
import 'package:babli_fashion/domain/auth/usecases/resolve_session_role.dart';
import 'package:babli_fashion/domain/auth/usecases/send_password_reset_email.dart';
import 'package:babli_fashion/domain/auth/usecases/siginup.dart';
import 'package:babli_fashion/domain/auth/usecases/sign_out.dart';
import 'package:babli_fashion/domain/auth/usecases/signin.dart';
import 'package:babli_fashion/domain/auth/usecases/signin_with_role.dart';

import 'core_registrar.dart';

/// Accounts and sessions: sign up/in/out, profile, role checks.
void registerAuthDependencies() {
  sl.registerSingleton<AuthFirebaseService>(AuthFirebaseServiceImpl(paths: registeredPaths()));
  sl.registerSingleton<AuthRepository>(AuthRepositoryImpl());

  sl.registerSingleton<SignupUseCase>(SignupUseCase());
  sl.registerSingleton<GetAgesUseCase>(GetAgesUseCase());
  sl.registerSingleton<SigninUseCase>(SigninUseCase());
  sl.registerSingleton<SendPasswordResetEmailUseCase>(SendPasswordResetEmailUseCase());
  sl.registerSingleton<IsLoggedInUseCase>(IsLoggedInUseCase());
  sl.registerSingleton<GetUserUseCase>(GetUserUseCase());
  sl.registerSingleton<IsAdminUseCase>(IsAdminUseCase());
  sl.registerSingleton<GetAccountStatusUseCase>(GetAccountStatusUseCase());
  sl.registerSingleton<SignOutUseCase>(SignOutUseCase());
  sl.registerSingleton<ResolveSessionRoleUseCase>(ResolveSessionRoleUseCase());
  sl.registerSingleton<SigninWithRoleUseCase>(SigninWithRoleUseCase());
  sl.registerSingleton<GetCurrentUserIdUseCase>(GetCurrentUserIdUseCase());
}
