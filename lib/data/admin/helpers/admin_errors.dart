import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:dartz/dartz.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// A failure raised by the admin data layer itself (validation or a business
/// rule). Its [message] is shown to the admin as is.
class AdminDataException implements Exception {
  final String message;

  const AdminDataException(this.message);

  @override
  String toString() => message;
}

/// User-facing messages of the admin data layer.
class AdminErrorMessages {
  /// Also what an open admin session sees once the Super Admin locks the
  /// business (locks take effect at the next session resolve).
  static const permissionDenied = 'Permission denied. The store may have been locked, or this account is no longer an admin. Reopen the app to check your access, or contact your platform provider.';
  static const unavailable = "Can't reach Firebase. Check your connection and try again.";
  static const timeout = 'Firebase took too long to respond. Check your connection and try again.';
  static const noResponse = "Firebase didn't respond in time. If you're offline, a change you made is kept on this device and sent when you're back online. Refresh to check.";
  static const serverFailed = "The server couldn't finish this action. Check your connection and try again.";
  static const notFound = 'This item no longer exists. Refresh and try again.';
  static const sessionExpired = 'Your session expired. Sign in again.';
  static const conflict = 'Someone else changed this at the same time. Refresh and try again.';
  static const quotaExceeded = 'The Firebase usage quota is used up. Try again later.';
  static const functionsNotDeployed = 'This action needs the admin Cloud Functions, which are not deployed yet. Ask the app developer to deploy them (IMPLEMENTATION_REPORT.md, "Cloud Functions").';
  static const storageNotEnabled = 'Firebase Storage is not enabled for this project. Enable it in the Firebase console, or add the image by URL.';
  static const uploadCanceled = 'The upload was cancelled.';
  static const uploadRetryLimit = 'The upload kept failing. Check your connection and try again.';
  static const uploadFailed = 'The upload failed. Check your connection and that Firebase Storage is enabled, then try again.';
  static const storageQuota = 'The Firebase Storage quota is used up. Free some space or upgrade the plan.';
  static const unsupportedImage = 'Unsupported image format. Use JPG, PNG, WEBP or GIF.';
  static const imageTooLarge = 'Images must be smaller than 5 MB.';
  static const emptyImage = 'The selected image is empty.';
  static const badData = 'Some data in Firebase has an unexpected format and could not be read.';
  static const generic = 'Something went wrong. Please try again.';
}

/// Maps Firebase (Firestore, Storage, Auth, Cloud Functions) and parsing
/// errors to the user-facing messages promised by the admin repository
/// contracts. Every admin repository goes through [guardAdmin], so this is
/// the only place that decides what an admin reads when something fails.
class AdminErrorMapper {

  /// Message for any error thrown by an admin operation. [storageBucket] is
  /// the configured Storage bucket (null when there is none); it only matters
  /// for Storage errors.
  static String message(Object error, {String ? storageBucket}) {
    if (error is AdminDataException) return error.message;
    if (error is FirebaseFunctionsException) return _functionsMessage(error);
    if (error is FirebaseException) {
      switch (error.plugin) {
        case 'firebase_storage':
          return _storageMessage(error, storageBucket);
        case 'firebase_auth':
          return _authMessage(error);
        default:
          return _firestoreMessage(error);
      }
    }
    if (error is TimeoutException) return AdminErrorMessages.timeout;
    if (error is FormatException || error is TypeError || error is StateError) {
      return AdminErrorMessages.badData;
    }
    return AdminErrorMessages.generic;
  }

  /// True when a callable failed because the admin Cloud Functions are not
  /// deployed: the endpoint answers HTTP 404 (a bare `not-found`, while a
  /// deployed function always explains its own errors, e.g. "No user with
  /// that id.") or `unimplemented`. A bare `unavailable`/`internal` is a
  /// network or infrastructure failure, never "not deployed", so it must not
  /// trigger the Firestore-only fallback.
  static bool isFunctionUnavailable(Object error) {
    if (error is! FirebaseFunctionsException) return false;
    switch (normalizedCode(error)) {
      case 'unimplemented':
        return true;
      case 'not-found':
        return _detail(error) == null;
      default:
        return false;
    }
  }

  /// Error code without a platform prefix ("storage/unauthorized") and in
  /// kebab case ("PERMISSION_DENIED" -> "permission-denied").
  static String normalizedCode(FirebaseException error) {
    var code = error.code.trim().toLowerCase().replaceAll('_', '-');
    var slash = code.lastIndexOf('/');
    return slash >= 0 ? code.substring(slash + 1) : code;
  }

  static String _firestoreMessage(FirebaseException error) {
    var detail = _detail(error);
    switch (normalizedCode(error)) {
      case 'permission-denied':
        return AdminErrorMessages.permissionDenied;
      case 'unavailable':
      case 'network-request-failed':
        return AdminErrorMessages.unavailable;
      case 'deadline-exceeded':
        return AdminErrorMessages.timeout;
      case 'not-found':
        return AdminErrorMessages.notFound;
      case 'failed-precondition':
        // Usually a missing index; the server message contains the link that
        // creates it.
        return detail == null
          ? "Firestore can't run this request yet. Check the indexes and setup in the Firebase console."
          : "Firestore can't run this request yet: $detail";
      case 'unauthenticated':
        return AdminErrorMessages.sessionExpired;
      case 'aborted':
        return AdminErrorMessages.conflict;
      case 'resource-exhausted':
        return AdminErrorMessages.quotaExceeded;
      case 'invalid-argument':
        return detail == null ? AdminErrorMessages.generic : 'Firebase rejected the data: $detail';
      default:
        return detail == null ? AdminErrorMessages.generic : 'Something went wrong: $detail';
    }
  }

  static String _functionsMessage(FirebaseFunctionsException error) {
    if (isFunctionUnavailable(error)) return AdminErrorMessages.functionsNotDeployed;
    var detail = _detail(error);
    switch (normalizedCode(error)) {
      case 'unauthenticated':
        return AdminErrorMessages.sessionExpired;
      case 'deadline-exceeded':
        return AdminErrorMessages.timeout;
      case 'unavailable':
        return detail ?? AdminErrorMessages.unavailable;
      case 'internal':
        return detail ?? AdminErrorMessages.serverFailed;
      case 'permission-denied':
        return detail ?? AdminErrorMessages.permissionDenied;
      default:
        // failed-precondition, invalid-argument, not-found, ...: the function
        // explains what is wrong (own account, last admin, ...).
        return detail ?? AdminErrorMessages.generic;
    }
  }

  static String _storageMessage(FirebaseException error, String ? bucket) {
    var detail = _detail(error);
    switch (normalizedCode(error)) {
      case 'unauthorized':
      case 'permission-denied':
        return AdminErrorMessages.permissionDenied;
      case 'unauthenticated':
        return AdminErrorMessages.sessionExpired;
      case 'bucket-not-found':
      case 'project-not-found':
      case 'no-bucket':
      case 'no-default-bucket':
        return AdminErrorMessages.storageNotEnabled;
      case 'canceled':
      case 'cancelled':
        return AdminErrorMessages.uploadCanceled;
      case 'retry-limit-exceeded':
        return AdminErrorMessages.uploadRetryLimit;
      case 'quota-exceeded':
        return AdminErrorMessages.storageQuota;
      case 'unavailable':
      case 'network-request-failed':
        return AdminErrorMessages.unavailable;
      case 'object-not-found':
        return 'The image is no longer in Firebase Storage. Upload it again.';
      case 'unknown':
        if (bucket == null || bucket.isEmpty || _mentionsMissingBucket(detail)) {
          return AdminErrorMessages.storageNotEnabled;
        }
        return AdminErrorMessages.uploadFailed;
      default:
        return detail == null ? AdminErrorMessages.uploadFailed : 'Firebase Storage error: $detail';
    }
  }

  static String _authMessage(FirebaseException error) {
    switch (normalizedCode(error)) {
      case 'network-request-failed':
        return AdminErrorMessages.unavailable;
      case 'user-token-expired':
      case 'invalid-user-token':
      case 'user-disabled':
      case 'user-not-found':
      case 'requires-recent-login':
      case 'no-current-user':
        return AdminErrorMessages.sessionExpired;
      default:
        return _detail(error) ?? AdminErrorMessages.generic;
    }
  }

  static bool _mentionsMissingBucket(String ? detail) {
    if (detail == null) return false;
    var lower = detail.toLowerCase();
    return lower.contains('bucket') || lower.contains('404') || lower.contains('not found');
  }

  /// The server's own explanation, or null when the message is empty or just
  /// repeats the error code ("NOT_FOUND", "internal", ...).
  static String ? _detail(FirebaseException error) {
    var message = error.message?.trim() ?? '';
    if (message.isEmpty) return null;
    String letters(String value) => value.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
    if (letters(message) == letters(normalizedCode(error))) return null;
    return message;
  }
}

/// Time budget of one admin operation. Firestore writes made offline only
/// complete when the server acknowledges them, so without a limit a save
/// would keep the screen locked until the network returns.
const adminOperationTimeout = Duration(seconds: 30);

/// Budget for Cloud Function calls (the callable client itself waits 70 s).
const adminCallableTimeout = Duration(seconds: 80);

/// Budget for image uploads (up to 5 MB on a slow connection).
const adminUploadTimeout = Duration(minutes: 3);

/// Runs an admin data operation and converts any failure into the
/// user-facing `Left` message that the repository contracts promise.
/// [storageBucket] is only read when a Storage operation fails.
Future<Either<String, T>> guardAdmin<T>(
  Future<T> Function() operation, {
  String ? Function() ? storageBucket,
  Duration timeout = adminOperationTimeout,
}) async {
  try {
    return Right(await operation().timeout(timeout));
  } on TimeoutException {
    debugPrint('Admin data operation timed out after $timeout');
    return const Left(AdminErrorMessages.noResponse);
  } catch (error) {
    if (error is! AdminDataException) {
      debugPrint('Admin data operation failed: $error');
    }
    return Left(AdminErrorMapper.message(error, storageBucket: storageBucket?.call()));
  }
}
