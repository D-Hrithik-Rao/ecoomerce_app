import 'dart:math' as math;

import 'package:babli_fashion/common/widgets/appbar/app_bar.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/product/entities/product.dart';
import 'package:dartz/dartz.dart' show Either, Left;
import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../helpers/try_on_photo_picker.dart';
import '../widgets/checkerboard.dart';

/// "Try it on" (beta): the customer takes or chooses a photo of themselves
/// and places the product's try-on image (garment only, transparent PNG)
/// over it: drag to move, pinch to resize and turn. Everything happens on
/// the phone; the photo is never uploaded or saved by the app.
class TryOnPage extends StatefulWidget {
  final ProductEntity product;

  /// Photo picker; [pickTryOnPhoto] when null (tests pass a fake).
  final TryOnPhotoPicker ? pickPhoto;

  /// Whether "Take a photo" is offered; [tryOnCameraAvailable] when null.
  final bool ? cameraAvailable;

  const TryOnPage({
    required this.product,
    this.pickPhoto,
    this.cameraAvailable,
    super.key,
  });

  @override
  State<TryOnPage> createState() => _TryOnPageState();
}

class _TryOnPageState extends State<TryOnPage> {
  static const _minScale = 0.3;
  static const _maxScale = 4.0;

  /// The garment's width before resizing, as a share of the photo area.
  static const _garmentWidth = 0.6;

  late final bool _camera = widget.cameraAvailable ?? tryOnCameraAvailable();

  Uint8List ? _photo;
  bool _picking = false;
  bool _garmentFailed = false;

  // Garment placement: offset of its center from the area's center, scale
  // and rotation (radians). Null offset = the default spot, set once the
  // area's size is known.
  Offset ? _offset;
  double _scale = 1;
  double _rotation = 0;

  Offset _startOffset = Offset.zero;
  Offset _startFocal = Offset.zero;
  double _startScale = 1;
  double _startRotation = 0;

  String get _garmentUrl => widget.product.tryOnImage.trim();

  // ------------------------------------------------------------ Actions

  Future<void> _pick(ImageSource source) async {
    if (_picking) return;
    setState(() => _picking = true);
    Either<String, Uint8List> ? result;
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
      (bytes) => setState(() {
        _photo = bytes;
        _reset();
      }),
    );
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

  void _reset() {
    _offset = null;
    _scale = 1;
    _rotation = 0;
  }

  void _resize(double factor) => setState(() => _scale = (_scale * factor).clamp(_minScale, _maxScale));

  // -------------------------------------------------------------- Build

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const BasicAppbar(title: Text('Try it on')),
      body: _photo == null ? _intro(context) : _canvas(context, _photo!),
      bottomNavigationBar: _photo == null ? null : _controls(context),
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
              _step(context, '2', 'Drag the garment onto your body. Pinch to resize and turn it.'),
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
        var offset = _offset ?? Offset(0, -area.height * 0.08);
        return GestureDetector(
          key: const Key('try-on-canvas'),
          behavior: HitTestBehavior.opaque,
          onScaleStart: (details) {
            _startOffset = offset;
            _startFocal = details.focalPoint;
            _startScale = _scale;
            _startRotation = _rotation;
          },
          onScaleUpdate: (details) => setState(() {
            // Moving follows the fingers; the garment's center stays inside
            // the area so it can always be grabbed again.
            var moved = _startOffset + (details.focalPoint - _startFocal);
            _offset = Offset(
              moved.dx.clamp(-area.width / 2, area.width / 2),
              moved.dy.clamp(-area.height / 2, area.height / 2),
            );
            if (details.pointerCount > 1) {
              _scale = (_startScale * details.scale).clamp(_minScale, _maxScale);
              _rotation = _startRotation + details.rotation;
            }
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
              Positioned.fill(
                child: Center(
                  child: Transform.translate(
                    key: const Key('try-on-garment-position'),
                    offset: offset,
                    child: Transform.rotate(
                      angle: _rotation,
                      child: Transform.scale(
                        scale: _scale,
                        child: SizedBox(
                          width: area.width * _garmentWidth,
                          child: _garmentImage(context, key: const Key('try-on-garment')),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                top: 12,
                child: Center(
                  child: _chip(
                    context,
                    _garmentFailed
                      ? 'The garment image could not be loaded. Check your connection and try again.'
                      : 'Preview only: the real fit may look different.',
                    error: _garmentFailed,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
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

  Widget _chip(BuildContext context, String text, {bool error = false}) {
    var palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: (error ? palette.danger : Colors.black).withValues(alpha: error ? 0.9 : 0.55),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
      ),
    );
  }

  Widget _controls(BuildContext context) {
    var palette = context.palette;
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
                    onPressed: _scale > _minScale ? () => _resize(1 / 1.1) : null,
                    icon: const Icon(Icons.zoom_out_rounded),
                  ),
                  IconButton(
                    tooltip: 'Bigger',
                    onPressed: _scale < _maxScale ? () => _resize(1.1) : null,
                    icon: const Icon(Icons.zoom_in_rounded),
                  ),
                  IconButton(
                    tooltip: 'Turn',
                    onPressed: () => setState(() => _rotation += math.pi / 36),
                    icon: const Icon(Icons.rotate_right_rounded),
                  ),
                  IconButton(
                    tooltip: 'Reset',
                    onPressed: () => setState(_reset),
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
