import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:flutter/material.dart';

/// A light grey checkerboard behind [child], the usual way to show that an
/// image has a transparent background.
class Checkerboard extends StatelessWidget {
  final Widget child;
  final double square;

  const Checkerboard({required this.child, this.square = 10, super.key});

  @override
  Widget build(BuildContext context) {
    var dark = context.isDarkMode;
    return CustomPaint(
      painter: _CheckerPainter(
        light: dark ? const Color(0xFF3A3A44) : const Color(0xFFFFFFFF),
        shade: dark ? const Color(0xFF2C2C34) : const Color(0xFFE6E6EA),
        square: square,
      ),
      child: child,
    );
  }
}

class _CheckerPainter extends CustomPainter {
  final Color light;
  final Color shade;
  final double square;

  _CheckerPainter({required this.light, required this.shade, required this.square});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = light);
    var paint = Paint()..color = shade;
    for (var y = 0; y * square < size.height; y++) {
      for (var x = y.isEven ? 1 : 0; x * square < size.width; x += 2) {
        canvas.drawRect(Rect.fromLTWH(x * square, y * square, square, square), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_CheckerPainter old) => old.light != light || old.shade != shade || old.square != square;
}
