import 'package:dartz/dartz.dart';

import '../../../data/auth/models/admin_key_activation_req.dart';

/// Activates a licence key for the account of the request (creating the
/// account, or signing in to it, first).
abstract class AdminKeyRepository {
  /// `Right(message)` once the account holds the admin role, otherwise
  /// `Left(user-facing message)`.
  Future<Either<String, String>> activate(AdminKeyActivationReq request);
}
