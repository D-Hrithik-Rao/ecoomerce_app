import 'package:dartz/dartz.dart';

import '../../../core/di/locator.dart';
import '../../../domain/auth/entity/admin_key.dart';
import '../../../domain/auth/repository/admin_key_repository.dart';
import '../models/admin_key_activation_req.dart';
import '../source/admin_key_firebase_service.dart';

class AdminKeyRepositoryImpl extends AdminKeyRepository {
  @override
  Future<Either<String, AdminKeyActivation>> activate(AdminKeyActivationReq request) {
    return sl<AdminKeyFirebaseService>().activate(request);
  }

  @override
  Future<Either<String, AdminKeyActivation>> continueAfterVerification(AdminKeyActivationReq request) {
    return sl<AdminKeyFirebaseService>().continueAfterVerification(request);
  }

  @override
  Future<Either<String, String>> resendVerificationEmail() {
    return sl<AdminKeyFirebaseService>().resendVerificationEmail();
  }

  @override
  Future<void> cancel() => sl<AdminKeyFirebaseService>().cancel();
}
