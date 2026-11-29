import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'try_on_fit.dart';

/// Finds the shoulders in the photo file at [path]; null when there is no
/// clear person in it or detection is not possible.
typedef TryOnPoseDetector = Future<TryOnBody?> Function(String path);

/// Google ML Kit pose detection runs on Android and iOS only, on the phone
/// (no network, no cost). Elsewhere the garment is placed by hand.
bool tryOnAutoFitAvailable() =>
  !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

/// Shoulders with less confidence than this are not used.
const _minLikelihood = 0.5;

Future<TryOnBody?> detectTryOnBody(String path) async {
  var detector = PoseDetector(
    options: PoseDetectorOptions(mode: PoseDetectionMode.single, model: PoseDetectionModel.base),
  );
  try {
    var poses = await detector.processImage(InputImage.fromFilePath(path)).timeout(const Duration(seconds: 15));
    if (poses.isEmpty) return null;
    var landmarks = poses.first.landmarks;
    var left = landmarks[PoseLandmarkType.leftShoulder];
    var right = landmarks[PoseLandmarkType.rightShoulder];
    if (left == null || right == null) return null;
    if (left.likelihood < _minLikelihood || right.likelihood < _minLikelihood) return null;
    return TryOnBody(leftShoulder: Offset(left.x, left.y), rightShoulder: Offset(right.x, right.y));
  } catch (error) {
    debugPrint('Try-on: pose detection failed: $error');
    return null;
  } finally {
    try {
      await detector.close();
    } catch (_) {}
  }
}
