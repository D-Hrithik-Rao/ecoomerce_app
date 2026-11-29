import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:dartz/dartz.dart' show Either, Left;
import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../helpers/try_on_fit.dart';
import '../helpers/try_on_photo_picker.dart';
import '../helpers/try_on_pose_detector.dart';
import '../widgets/checkerboard.dart';

/// "Try it on" (beta): the customer takes or chooses a photo of themselves
/// and the product's try-on image (garment only, transparent PNG) is placed
/// over it. On phones the shoulders are found on the device (Google ML Kit
/// pose detection) and the garment is placed on them ("auto-fit"); the
/// customer can then drag to move, pinch to resize and turn. Everything
/// happens on the phone: the photo is never uploaded or saved by the app.
class TryOnPage extends StatefulWidget {
  final ProductEntity product;

  /// Photo picker; [pickTryOnPhoto] when null (tests pass a fake).
  final TryOnPhotoPicker ? pickPhoto;

  /// Whether "Take a photo" is offered; [tryOnCameraAvailable] when null.
  final bool ? cameraAvailable;

  /// Finds the shoulders; [detectTryOnBody] when null (tests pass a fake).
  final TryOnPoseDetector ? detectBody;

  /// Whether to look for the shoulders at all; [tryOnAutoFitAvailable]
  /// (Android and iOS) when null.
  final bool ? autoFit;

  const TryOnPage({
    required this.product,
    this.pickPhoto,
    this.cameraAvailable,
    this.detectBody,
    this.autoFit,
    super.key,
  });

  @override
  State<TryOnPage> createState() => _TryOnPageState();
}

enum _Fit { off, finding, found, notFound }

class _TryOnPageState extends State<TryOnPage> {
  late final bool _camera = widget.cameraAvailable ?? tryOnCameraAvailable();
  late final bool _autoFit = widget.autoFit ?? tryOnAutoFitAvailable();

  TryOnPhoto ? _photo;
  bool _picking = false;
  bool _garmentFailed = false;

  /// Auto-fit: the photo's size and the shoulders found in it.
  _Fit _fit = _Fit.off;
  Size ? _photoSize;
  TryOnBody ? _body;

  /// The customer's own placement, once they move or resize the garment;
  /// null = the auto-fit (or starting) placement.
  TryOnPlacement ? _manual;

  /// Size of the photo area at the last build, for the buttons.
  Size _area = Size.zero;

  TryOnPlacement _gestureStart = const TryOnPlacement(anchor: Offset.zero, scale: 1, rotation: 0);
  Offset _gestureFocal = Offset.zero;

  String get _garmentUrl => widget.product.tryOnImage.trim();

  // ------------------------------------------------------------ Actions

  Future<void> _pick(ImageSource source) async {
    if (_picking) return;
    setState(() => _picking = true);
    Either<String, TryOnPhoto> ? result;
    try {
      result = await (widget.pickPhoto ?? pickTryOnPhoto)(source);
    } catch (_) {
      result = const Left('Could not read the photo. Choose another one.');
    }
    if (!mounted) return;
    setState(() => _picking = false);
    result?.fold(
      (error) => ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error), behavior: SnackBarBehavior.floating)),
      _usePhoto,
    );
  }

  void _usePhoto(TryOnPhoto photo) {
    var path = photo.path;
    var find = _autoFit && path != null;
    setState(() {
      _photo = photo;
      _manual = null;
      _photoSize = null;
      _body = null;
      _fit = find ? _Fit.finding : _Fit.off;
    });
    if (find) _findShoulders(photo, path);
  }

  Future<void> _findShoulders(TryOnPhoto photo, String path) async {
    Size ? size;
    TryOnBody ? body;
    try {
      size = await _decodedSize(photo.bytes);
      if (size != null) {
        var found = await (widget.detectBody ?? detectTryOnBody)(path);
        body = found == null ? null : TryOnFit.check(found, size);
      }
    } catch (_) {
      body = null;
    }
    // A newer photo may have been chosen meanwhile.
    if (!mounted || !identical(photo, _photo)) return;
    setState(() {
      _photoSize = size;
      _body = body;
      _fit = body != null ? _Fit.found : _Fit.notFound;
    });
  }

  static Future<Size?> _decodedSize(Uint8List bytes) async {
    try {
      var codec = await ui.instantiateImageCodec(bytes);
      var frame = await codec.getNextFrame();
      var size = Size(frame.image.width.toDouble(), frame.image.height.toDouble());
      frame.image.dispose();
      codec.dispose();
      return size;
    } catch (_) {
      return null;
    }
  }

  Future<void> _changePhoto() async {
    if (!_camera) return _pick(ImageSource.gallery);
    var source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.of(context).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.of(context).pop(ImageSource.gallery),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (source != null && mounted) await _pick(source);
  }

  /// The placement shown: the customer's own, else on the shoulders found,
  /// else the starting spot.
  TryOnPlacement _placement(Size area) {
    var manual = _manual;
    if (manual != null) return manual;
    if (area.isEmpty) return TryOnFit.start(area);
    var body = _body;
    var size = _photoSize;
    if (_fit == _Fit.found && body != null && size != null) {
      return TryOnFit.place(body: body, image: size, area: area);
    }
    return TryOnFit.start(area);
  }

  void _adjust({double scaleBy = 1, double turnBy = 0}) {
    var current = _placement(_area);
    setState(() => _manual = TryOnPlacement(
      anchor: current.anchor,
      scale: (current.scale * scaleBy).clamp(TryOnFit.minScale, TryOnFit.maxScale).toDouble(),
      rotation: current.rotation + turnBy,
    ));
  }

  /// Back to the shoulders found (or the starting spot).
  void _reset() => setState(() => _manual = null);

  // -------------------------------------------------------------- Build

  @override
  Widget build(BuildContext context) {
    var photo = _photo;
    return Scaffold(
      appBar: const BasicAppbar(title: Text('Try it on')),
      body: photo == null ? _intro(context) : _canvas(context, photo.bytes),
      bottomNavigationBar: photo == null ? null : _controls(context),
    );
  }

  Widget _intro(BuildContext context) {
    var palette = context.palette;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 150,
                  height: 180,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: palette.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Checkerboard(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: _garmentImage(context, key: const Key('try-on-intro-garment')),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'See ${widget.product.title.trim()} on you',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: palette.textEmphasis),
              ),
              const SizedBox(height: 16),
              _step(context, '1', 'Use a photo of yourself facing the camera, standing straight, '
                'with your arms a little away from your body.'),
              _step(context, '2', _autoFit
                ? 'The garment is placed on your shoulders. Drag to move it, pinch to resize and turn it.'
                : 'Drag the garment onto your body. Pinch to resize and turn it.'),
              const SizedBox(height: 8),
              Container(
                key: const Key('try-on-privacy'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.primarySoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.lock_outline_rounded, size: 20, color: palette.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Your photo stays on this phone. It is not uploaded or saved by the app. '
                        'For children, a parent or guardian should take and use the photo.',
                        style: TextStyle(color: palette.textPrimary, fontSize: 13, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (_camera) ...[
                SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: _picking ? null : () => _pick(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Take a photo'),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              SizedBox(
                height: 52,
                child: _camera
                  ? OutlinedButton.icon(
                      onPressed: _picking ? null : () => _pick(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Choose from gallery'),
                    )
                  : FilledButton.icon(
                      onPressed: _picking ? null : () => _pick(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Choose a photo'),
                    ),
              ),
              const SizedBox(height: 16),
              Text(
                'Preview only: the real fit may look different.',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.textMuted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _step(BuildContext context, String number, String text) {
    var palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: palette.primary,
            child: Text(number, style: TextStyle(color: palette.onPrimary, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: palette.textPrimary, fontSize: 14, height: 1.4)),
          ),
        ],
      ),
    );
  }

  Widget _canvas(BuildContext context, Uint8List photo) {
    return LayoutBuilder(
      builder: (context, constraints) {
        var area = constraints.biggest;
        _area = area;
        var placement = _placement(area);
        var width = area.width * TryOnFit.startWidth;
        return GestureDetector(
          key: const Key('try-on-canvas'),
          behavior: HitTestBehavior.opaque,
          onScaleStart: (details) {
            _gestureStart = _placement(area);
            _gestureFocal = details.focalPoint;
          },
          onScaleUpdate: (details) => setState(() {
            // Moving follows the fingers; the collar stays inside the area
            // so the garment can always be grabbed again.
            var moved = _gestureStart.anchor + (details.focalPoint - _gestureFocal);
            var pinch = details.pointerCount > 1;
            _manual = TryOnPlacement(
              anchor: Offset(moved.dx.clamp(0, area.width).toDouble(), moved.dy.clamp(0, area.height).toDouble()),
              scale: pinch
                ? (_gestureStart.scale * details.scale).clamp(TryOnFit.minScale, TryOnFit.maxScale).toDouble()
                : _gestureStart.scale,
              rotation: pinch ? _gestureStart.rotation + details.rotation : _gestureStart.rotation,
            );
          }),
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: context.isDarkMode ? Colors.black : const Color(0xFF1C1B22),
                  child: Image.memory(photo, key: const Key('try-on-photo'), fit: BoxFit.contain, gaplessPlayback: true),
                ),
              ),
              Positioned(
                key: const Key('try-on-garment-position'),
                left: placement.anchor.dx - width / 2,
                top: placement.anchor.dy,
                width: width,
                child: Transform.rotate(
                  key: const Key('try-on-garment-rotation'),
                  angle: placement.rotation,
                  alignment: Alignment.topCenter,
                  child: Transform.scale(
                    key: const Key('try-on-garment-scale'),
                    scale: placement.scale,
                    alignment: Alignment.topCenter,
                    child: _garmentImage(context, key: const Key('try-on-garment')),
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                top: 12,
                child: Center(child: _status(context)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _status(BuildContext context) {
    if (_garmentFailed) {
      return _chip(context, 'The garment image could not be loaded. Check your connection and try again.',
        error: true);
    }
    switch (_fit) {
      case _Fit.finding:
        return _chip(context, 'Finding your shoulders…', busy: true);
      case _Fit.found:
        return _chip(context, _manual == null
          ? 'Placed on your shoulders. Adjust it if needed.'
          : 'Preview only: the real fit may look different.');
      case _Fit.notFound:
        return _chip(context, _manual == null
          ? 'Could not find your shoulders. Drag the garment into place.'
          : 'Preview only: the real fit may look different.');
      case _Fit.off:
        return _chip(context, 'Preview only: the real fit may look different.');
    }
  }

  Widget _garmentImage(BuildContext context, {required Key key}) {
    var palette = context.palette;
    return Image.network(
      _garmentUrl,
      key: key,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stack) {
        if (!_garmentFailed) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _garmentFailed = true);
          });
        }
        return SizedBox(
          height: 120,
          child: Center(child: Icon(Icons.checkroom_outlined, size: 40, color: palette.iconMuted)),
        );
      },
    );
  }

  Widget _chip(BuildContext context, String text, {bool error = false, bool busy = false}) {
    return Container(
      key: const Key('try-on-status'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: error ? Colors.red.shade700.withValues(alpha: 0.92) : Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy) ...[
            const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context) {
    var palette = context.palette;
    var scale = _placement(_area).scale;
    return Container(
      decoration: BoxDecoration(
        color: palette.background,
        border: Border(top: BorderSide(color: palette.divider)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Drag to move. Pinch to resize and turn.',
                style: TextStyle(color: palette.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Smaller',
                    onPressed: scale > TryOnFit.minScale ? () => _adjust(scaleBy: 1 / 1.1) : null,
                    icon: const Icon(Icons.zoom_out_rounded),
                  ),
                  IconButton(
                    tooltip: 'Bigger',
                    onPressed: scale < TryOnFit.maxScale ? () => _adjust(scaleBy: 1.1) : null,
                    icon: const Icon(Icons.zoom_in_rounded),
                  ),
                  IconButton(
                    tooltip: 'Turn',
                    onPressed: () => _adjust(turnBy: math.pi / 36),
                    icon: const Icon(Icons.rotate_right_rounded),
                  ),
                  IconButton(
                    tooltip: 'Reset',
                    onPressed: _manual == null ? null : _reset,
                    icon: const Icon(Icons.restart_alt_rounded),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: _picking ? null : _changePhoto,
                    icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                    label: const Text('Change photo'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
