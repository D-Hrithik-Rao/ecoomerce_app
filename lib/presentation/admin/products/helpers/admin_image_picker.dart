import 'package:dartz/dartz.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

class PickedImage {
  final Uint8List bytes;
  final String fileName;

  const PickedImage({
    required this.bytes,
    required this.fileName,
  });
}

/// Lets the admin pick one image from the gallery. Returns null when the
/// admin cancels and a Left message when the picker fails.
///
/// `imageQuality` re-encodes photos to JPEG and `maxWidth` keeps them small:
/// Storage only accepts JPEG, PNG, WebP or GIF images under 5 MB, and the
/// upload use cases report anything else as a Left message.
///
/// [keepOriginal] returns the file as it is (no resizing or re-encoding), so
/// a PNG keeps its transparent background: for the try-on image.
Future<Either<String, PickedImage>?> pickAdminImage({bool keepOriginal = false}) async {
  try {
    var file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: keepOriginal ? null : 1600,
      imageQuality: keepOriginal ? null : 85,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    var bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      return const Left('The selected image is empty. Choose another one.');
    }
    var name = file.name.trim().isEmpty ? 'image.jpg' : file.name.trim();
    return Right(PickedImage(bytes: bytes, fileName: name));
  } on PlatformException catch (e) {
    var code = e.code.toLowerCase();
    if (code.contains('denied') || code.contains('access')) {
      return const Left(
        'Photo access is turned off for this app. Allow it in the device settings, or add the image by URL.'
      );
    }
    var detail = (e.message ?? '').trim();
    return Left(detail.isEmpty
      ? 'Could not open the photo library.'
      : 'Could not open the photo library: $detail');
  } catch (e) {
    return Left('Could not read the selected image: $e');
  }
}
