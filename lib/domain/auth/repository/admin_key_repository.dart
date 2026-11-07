import 'package:dartz/dartz.dart';

import '../../../data/auth/models/admin_key_activation_req.dart';
import '../entity/admin_key.dart';

/// Activates a licence key for the account of the request (creating the
/// account, or signing in to it, first).
abstract class AdminKeyRepository {
  /// `Right(outcome)` when the account now holds the admin role, already
  /// held it, or must verify its email first; otherwise
  /// `Left(user-facing message)` (the account is signed out again).
  Future<Either<String, AdminKeyActivation>> activate(AdminKeyActivationReq request);

  /// "Continue" after the verification email (the session is kept on
  /// failure).
  Future<Either<String, AdminKeyActivation>> continueAfterVerification(AdminKeyActivationReq request);

  /// Sends the verification email again.
  Future<Either<String, String>> resendVerificationEmail();

  /// Leaves the verification step (signs out).
  Future<void> cancel();
}
