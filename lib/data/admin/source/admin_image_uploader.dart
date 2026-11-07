import 'package:dartz/dartz.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../helpers/admin_errors.dart';
import '../helpers/admin_storage.dart';
import 'admin_firebase.dart';
import 'cloudinary_uploader.dart';

/// Uploads admin images (products, categories, banners) to Cloudinary when
/// it is configured, otherwise to Firebase Storage, and returns the image URL.
class AdminImageUploader {
  final AdminFirebase _firebase;
  final CloudinaryUploader _imageHost;

  AdminImageUploader(this._firebase, this._imageHost);

  /// Uploads to `{folder}{millis}_{safe name}` with an explicit content type
  /// (storage.rules accept only JPEG, PNG, WEBP and GIF under 5 MB) and
  /// returns the download URL.
  Future<Either<String, String>> upload({
    required String folder,
    required Uint8List bytes,
    required String fileName,
  }) async {
    if (bytes.isEmpty) return const Left(AdminErrorMessages.emptyImage);
    if (bytes.lengthInBytes >= AdminStorage.maxImageBytes) {
      return const Left(AdminErrorMessages.imageTooLarge);
    }
    var contentType = AdminStorage.imageContentType(fileName, bytes);
    if (contentType == null) return const Left(AdminErrorMessages.unsupportedImage);
    if (_firebase.currentUserId == null) return const Left(AdminErrorMessages.sessionExpired);

    var name = AdminStorage.storageFileName(fileName, contentType);
    if (_imageHost.isConfigured) {
      // e.g. "Businesses/{bid}/Products/Images/p1/" -> "businesses/{bid}/Products/Images/p1"
      var cloudFolder = _firebase.paths.cloudinaryFolder(folder);
      return guardAdmin(
        () => _imageHost.upload(bytes: bytes, fileName: name, folder: cloudFolder),
        // The uploader has its own time limit and messages.
        timeout: CloudinaryUploader.uploadTimeout * 3,
      );
    }
    var path = '$folder${DateTime.now().millisecondsSinceEpoch}_$name';
    return guardAdmin(() async {
      var ref = _firebase.storage.ref(path);
      await ref.putData(bytes, SettableMetadata(
        contentType: contentType,
        // File names are unique, so the image never changes at this URL.
        cacheControl: 'public, max-age=31536000',
      ));
      return await ref.getDownloadURL();
    }, storageBucket: _firebase.storageBucketOrNull, timeout: adminUploadTimeout);
  }
}
