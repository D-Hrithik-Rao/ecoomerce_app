import 'package:dartz/dartz.dart';

import '../../../core/di/locator.dart';
import '../../../domain/auth/repository/admin_key_repository.dart';
import '../models/admin_key_activation_req.dart';
import '../source/admin_key_firebase_service.dart';

class AdminKeyRepositoryImpl extends AdminKeyRepository {
  @override
  Future<Either<String, String>> activate(AdminKeyActivationReq request) {
    return sl<AdminKeyFirebaseService>().activate(request);
  }
}
