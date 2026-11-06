import 'dart:typed_data';

import 'package:babli_fashion/core/firestore/firestore_paths.dart';

/// Bucket and object path of a file in Cloud Storage.
class StorageLocation {
  final String bucket;
  final String path;

  const StorageLocation({required this.bucket, required this.path});
}

/// Storage folders and upload rules for admin images. Keep in sync with
/// storage.rules: only JPEG, PNG, WEBP and GIF under 5 MB, with the content
/// type set explicitly.
///
/// The folders themselves come from [FirestorePaths] (one place for every
/// location that will move under `Businesses/{bid}`); the repositories use
/// the instance values of their [FirestorePaths]. These constants are the
/// legacy layout.
class AdminStorage {

  static const productImagesFolder = FirestorePaths.legacyProductImagesFolder;
  static const categoryImagePrefix = FirestorePaths.legacyCategoryImagePrefix;
  static const bannerImagePrefix = FirestorePaths.legacyBannerImagePrefix;

  /// storage.rules accept files strictly smaller than this.
  static const maxImageBytes = 5 * 1024 * 1024;

  static const _contentTypeByExtension = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'gif': 'image/gif',
  };

  static const _extensionByContentType = {
    'image/jpeg': 'jpg',
    'image/png': 'png',
    'image/webp': 'webp',
    'image/gif': 'gif',
  };

  static const _firebaseStorageHosts = {
    'firebasestorage.googleapis.com',
    // Storage emulator
    'localhost',
    '127.0.0.1',
    '10.0.2.2',
  };

  static const _cloudStorageHosts = {
    'storage.googleapis.com',
    'storage.cloud.google.com',
  };

  /// Folder of one product's images, e.g. `Products/Images/p1/`.
  static String productImagePrefix(String productId) => '$productImagesFolder/$productId/';

  /// Content type to upload [bytes] with: detected from the content when it
  /// is a JPEG, PNG, WEBP or GIF (image_picker can keep a ".heic" name on an
  /// image it re-encoded to JPEG), otherwise taken from the extension of
  /// [fileName]. Null for anything storage.rules refuse (HEIC, SVG, ...).
  static String ? imageContentType(String fileName, Uint8List bytes) {
    return detectImageType(bytes) ?? _contentTypeByExtension[extensionOf(fileName)];
  }

  /// Image type from the file signature, or null when it is not one of the
  /// accepted formats.
  static String ? detectImageType(Uint8List bytes) {
    bool matches(List<int> signature, [int offset = 0]) {
      if (bytes.length < offset + signature.length) return false;
      for (var i = 0; i < signature.length; i++) {
        if (bytes[offset + i] != signature[i]) return false;
      }
      return true;
    }

    if (matches(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    if (matches(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return 'image/png';
    if (matches(const [0x47, 0x49, 0x46, 0x38, 0x37, 0x61]) ||
        matches(const [0x47, 0x49, 0x46, 0x38, 0x39, 0x61])) {
      return 'image/gif';
    }
    if (matches(const [0x52, 0x49, 0x46, 0x46]) && matches(const [0x57, 0x45, 0x42, 0x50], 8)) {
      return 'image/webp';
    }
    return null;
  }

  /// Lower-case extension without the dot ('' when there is none).
  static String extensionOf(String fileName) {
    var name = _baseName(fileName);
    var dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  /// Safe object name for an upload: the file's name reduced to letters,
  /// digits, `_` and `-` (at most 60 characters), plus the extension that
  /// matches [contentType].
  static String storageFileName(String fileName, String contentType) {
    var name = _baseName(fileName);
    var dot = name.lastIndexOf('.');
    var base = dot > 0 ? name.substring(0, dot) : name;
    base = base
      .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_')
      .replaceAll(RegExp(r'_{2,}'), '_')
      .replaceAll(RegExp(r'^[_-]+|[_-]+$'), '');
    if (base.length > 60) base = base.substring(0, 60);
    if (base.isEmpty) base = 'image';
    return '$base.${_extensionByContentType[contentType] ?? 'jpg'}';
  }

  /// Location of a Cloud Storage URL: `gs://bucket/path`, a Firebase download
  /// URL (`https://firebasestorage.googleapis.com/v0/b/{bucket}/o/{path}`) or
  /// a `https://storage.googleapis.com/{bucket}/{path}` URL. Null for any
  /// other URL and for legacy bare file names.
  static StorageLocation ? parseUrl(String url) {
    try {
      var uri = Uri.tryParse(url.trim());
      if (uri == null) return null;
      if (uri.scheme == 'gs') {
        var path = uri.path.startsWith('/') ? uri.path.substring(1) : uri.path;
        return _location(uri.host, path);
      }
      if (uri.scheme != 'http' && uri.scheme != 'https') return null;
      var host = uri.host.toLowerCase();
      // pathSegments are decoded, so an encoded "%2F" inside the object path
      // becomes "/" again.
      var segments = uri.pathSegments;
      if (_firebaseStorageHosts.contains(host)) {
        if (segments.length < 5 ||
            !segments[0].startsWith('v') ||
            segments[1] != 'b' ||
            segments[3] != 'o') {
          return null;
        }
        return _location(segments[2], segments.sublist(4).join('/'));
      }
      if (_cloudStorageHosts.contains(host)) {
        if (segments.length < 2) return null;
        return _location(segments[0], segments.sublist(1).join('/'));
      }
      return null;
    } catch (_) {
      // Malformed percent-encoding and similar.
      return null;
    }
  }

  /// True when [path] is a file inside the folder [prefix] (ending with '/')
  /// and has no empty, '.' or '..' segment that could point elsewhere.
  static bool isUnder(String path, String prefix) {
    if (!prefix.endsWith('/') || !path.startsWith(prefix) || path.length == prefix.length) {
      return false;
    }
    return !path.split('/').any((segment) => segment.isEmpty || segment == '.' || segment == '..');
  }

  static StorageLocation ? _location(String bucket, String path) {
    if (bucket.isEmpty || path.isEmpty) return null;
    return StorageLocation(bucket: bucket, path: path);
  }

  static String _baseName(String fileName) => fileName.split(RegExp(r'[\\/]')).last;
}
