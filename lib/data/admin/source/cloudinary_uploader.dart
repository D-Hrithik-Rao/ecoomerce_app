import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:babli_fashion/core/constants/image_hosting_config.dart';

import '../helpers/admin_errors.dart';

/// Uploads admin photos to Cloudinary with an unsigned upload preset (see
/// [ImageHostingConfig]). Used instead of Firebase Storage when configured.
class CloudinaryUploader {
  static const uploadTimeout = Duration(seconds: 90);

  static const notReachable = "Couldn't reach the image service. Check your connection and try again.";
  static const tookTooLong = 'The upload took too long. Check your connection and try again.';
  static const notSetUp = 'Photo uploads are not set up correctly (Cloudinary cloud name or upload preset). '
    'Check the settings in lib/core/constants/image_hosting_config.dart, or add the image by URL.';

  final String cloudName;
  final String uploadPreset;
  final http.Client ? _client;

  const CloudinaryUploader({
    required this.cloudName,
    required this.uploadPreset,
    http.Client ? client,
  }) : _client = client;

  const CloudinaryUploader.fromConfig({http.Client ? client})
    : this(
        cloudName: ImageHostingConfig.cloudinaryCloudName,
        uploadPreset: ImageHostingConfig.cloudinaryUploadPreset,
        client: client,
      );

  /// No uploads to Cloudinary: Firebase Storage is used.
  const CloudinaryUploader.disabled() : this(cloudName: '', uploadPreset: '');

  bool get isConfigured => cloudName.trim().isNotEmpty && uploadPreset.trim().isNotEmpty;

  /// Uploads [bytes] into [folder] (e.g. "babli/products/p1") and returns the
  /// https link of the image. Throws [AdminDataException] with a user-facing
  /// message.
  Future<String> upload({
    required Uint8List bytes,
    required String fileName,
    required String folder,
  }) async {
    var uri = Uri.https('api.cloudinary.com', '/v1_1/${cloudName.trim()}/image/upload');
    var request = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = uploadPreset.trim()
      ..fields['folder'] = folder
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: fileName));

    var client = _client ?? http.Client();
    try {
      var streamed = await client.send(request).timeout(uploadTimeout);
      var response = await http.Response.fromStream(streamed).timeout(uploadTimeout);
      Map<String, dynamic> ? body;
      try {
        var decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) body = decoded;
      } catch (_) {
        body = null;
      }

      if (response.statusCode == 200) {
        var url = body?['secure_url'];
        if (url is String && url.startsWith('https://')) return url;
        throw const AdminDataException(AdminErrorMessages.uploadFailed);
      }

      var detail = body?['error'] is Map ? (body!['error'] as Map)['message']?.toString() ?? '' : '';
      debugPrint('Cloudinary upload failed (${response.statusCode}): $detail');
      if (response.statusCode == 400 && detail.toLowerCase().contains('invalid image')) {
        throw const AdminDataException(AdminErrorMessages.unsupportedImage);
      }
      if (response.statusCode == 400 && detail.toLowerCase().contains('file size')) {
        throw const AdminDataException(AdminErrorMessages.imageTooLarge);
      }
      if (response.statusCode == 400 || response.statusCode == 401 || response.statusCode == 404) {
        throw const AdminDataException(notSetUp);
      }
      if (response.statusCode == 420 || response.statusCode == 429) {
        throw const AdminDataException('Too many uploads right now. Wait a minute and try again.');
      }
      throw const AdminDataException(AdminErrorMessages.uploadFailed);
    } on TimeoutException {
      throw const AdminDataException(tookTooLong);
    } on http.ClientException catch (error) {
      debugPrint('Cloudinary upload could not connect: $error');
      throw const AdminDataException(notReachable);
    } finally {
      if (_client == null) client.close();
    }
  }
}
