import 'package:flutter/material.dart';

/// Static identity mark: no animation or dependency on motion preferences.
class CubeMark extends StatelessWidget {
  const CubeMark({super.key, this.size = 28, this.color});
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _CubePainter(color ?? Theme.of(context).colorScheme.primary),
      ),
    ),
  );
}

class _CubePainter extends CustomPainter {
  const _CubePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    Offset point(double x, double y) => Offset(x * size.width, y * size.height);
    void face(List<Offset> points, Color fill) {
      final path = Path()..addPolygon(points, true);
      canvas.drawPath(path, Paint()..color = fill);
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    final top = point(.5, .05),
        left = point(.08, .28),
        right = point(.92, .28),
        center = point(.5, .52),
        bottom = point(.5, .96);
    face([top, right, center, left], Color.lerp(color, Colors.white, .65)!);
    face([left, center, bottom, point(.08, .72)], color);
    face([
      center,
      right,
      point(.92, .72),
      bottom,
    ], Color.lerp(color, Colors.black, .18)!);
  }

  @override
  bool shouldRepaint(_CubePainter oldDelegate) => oldDelegate.color != color;
}
