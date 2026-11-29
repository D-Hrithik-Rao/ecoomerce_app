import 'dart:math' as math;
import 'dart:ui';

/// Where the customer's shoulders are in their photo, in image pixels of
/// the upright photo. [leftShoulder] is the person's left (on the right of a
/// front-facing photo).
class TryOnBody {
  final Offset leftShoulder;
  final Offset rightShoulder;

  const TryOnBody({required this.leftShoulder, required this.rightShoulder});
}

/// How the garment is drawn: its top center (the collar) at [anchor] in the
/// photo area, [scale] times its starting width, turned by [rotation]
/// (radians, clockwise) around the collar.
class TryOnPlacement {
  final Offset anchor;
  final double scale;
  final double rotation;

  const TryOnPlacement({required this.anchor, required this.scale, required this.rotation});
}

/// Places the garment on the shoulders found in the photo ("auto-fit").
class TryOnFit {
  static const minScale = 0.3;
  static const maxScale = 4.0;

  /// The garment's starting width, as a share of the photo area's width.
  static const startWidth = 0.6;

  /// Garment image width per shoulder width: a top laid flat with its
  /// sleeves is about twice as wide as the shoulders.
  static const garmentPerShoulder = 1.9;

  /// The collar sits above the shoulder line by this share of the garment's
  /// width.
  static const collarRise = 0.1;

  /// Shoulders tilted more than this are treated as not found (a lying or
  /// sideways photo, or a wrong detection).
  static const maxTilt = math.pi / 4;

  /// Where the garment starts when the shoulders are not known.
  static TryOnPlacement start(Size area) =>
    TryOnPlacement(anchor: Offset(area.width / 2, area.height * 0.22), scale: 1, rotation: 0);

  /// [body] when it is usable for a photo of [image] size: both shoulders
  /// inside the photo, not too close together and not too tilted. Null
  /// otherwise, so the customer places the garment by hand.
  static TryOnBody ? check(TryOnBody body, Size image) {
    if (image.width <= 0 || image.height <= 0) return null;
    bool inside(Offset p) => p.dx.isFinite && p.dy.isFinite &&
      p.dx >= -image.width * 0.02 && p.dx <= image.width * 1.02 &&
      p.dy >= -image.height * 0.02 && p.dy <= image.height * 1.02;
    if (!inside(body.leftShoulder) || !inside(body.rightShoulder)) return null;
    var line = _shoulderLine(body.leftShoulder, body.rightShoulder);
    if (line.distance < image.width * 0.08) return null;
    if (line.direction.abs() > maxTilt) return null;
    return body;
  }

  /// The garment on [body]'s shoulders, for the photo ([image] size) shown
  /// whole (BoxFit.contain) in [area].
  static TryOnPlacement place({required TryOnBody body, required Size image, required Size area}) {
    var fit = math.min(area.width / image.width, area.height / image.height);
    var origin = Offset((area.width - image.width * fit) / 2, (area.height - image.height * fit) / 2);
    Offset shown(Offset p) => origin + p * fit;
    var left = shown(body.leftShoulder);
    var right = shown(body.rightShoulder);
    var line = _shoulderLine(left, right);
    var angle = line.direction;
    var garmentWidth = line.distance * garmentPerShoulder;
    var scale = (garmentWidth / (area.width * startWidth)).clamp(minScale, maxScale).toDouble();
    var middle = (left + right) / 2;
    // "Up" from the shoulder line, turned with it.
    var up = Offset(math.sin(angle), -math.cos(angle));
    var anchor = middle + up * (collarRise * area.width * startWidth * scale);
    return TryOnPlacement(anchor: anchor, scale: scale, rotation: angle);
  }

  /// From the shoulder on the left of the picture to the one on its right,
  /// whichever way the person faces.
  static Offset _shoulderLine(Offset a, Offset b) => a.dx >= b.dx ? a - b : b - a;
}
