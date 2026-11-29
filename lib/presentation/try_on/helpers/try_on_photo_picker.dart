import 'package:dartz/dartz.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

/// Picks the customer's photo for the try-on screen. Returns null when the
/// customer cancels, a Left message when the camera or library fails.
typedef TryOnPhotoPicker = Future<Either<String, Uint8List>?> Function(ImageSource source);

/// Whether this device can take a photo with the image picker (phones can;
/// desktop builds only choose files).
bool tryOnCameraAvailable() {
  try {
    return ImagePicker().supportsImageSource(ImageSource.camera);
  } catch (_) {
    return false;
  }
}

/// The photo stays in memory on this screen: it is never uploaded or saved
/// by the app.
Future<Either<String, Uint8List>?> pickTryOnPhoto(ImageSource source) async {
  var camera = source == ImageSource.camera;
  try {
    var file = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      imageQuality: 90,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    var bytes = await file.readAsBytes();
    if (bytes.isEmpty) return const Left('The photo is empty. Choose another one.');
    return Right(bytes);
  } on PlatformException catch (e) {
    var code = e.code.toLowerCase();
    if (code.contains('denied') || code.contains('access')) {
      return Left(camera
        ? 'Camera access is turned off for this app. Allow it in the phone settings, or choose a photo instead.'
        : 'Photo access is turned off for this app. Allow it in the phone settings.');
    }
    return Left(camera ? 'Could not open the camera.' : 'Could not open your photos.');
  } catch (_) {
    return const Left('Could not read the photo. Choose another one.');
  }
}
