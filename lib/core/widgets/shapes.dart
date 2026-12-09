import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// The four brand shapes: ✕ income, ○ credit, △ collected, □ expense.
class ShapeMark extends StatelessWidget {
  const ShapeMark(this.kind, {super.key, this.size = 18, this.color, this.filled = false});
  final String kind; // x o t s
  final double size;
  final Color? color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.brand.shape(kind);
    return SizedBox(width: size, height: size, child: CustomPaint(painter: _ShapePainter(kind, c, filled)));
  }
}

class _ShapePainter extends CustomPainter {
  _ShapePainter(this.kind, this.color, this.filled);
  final String kind;
  final Color color;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4 * u
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color.withValues(alpha: .24);
    Path path;
    switch (kind) {
      case 'x':
        path = Path()..moveTo(6 * u, 6 * u)..lineTo(18 * u, 18 * u)..moveTo(18 * u, 6 * u)..lineTo(6 * u, 18 * u);
        canvas.drawPath(path, stroke);
        return;
      case 'o':
        canvas.drawCircle(Offset(12 * u, 12 * u), 7 * u, stroke);
        if (filled) canvas.drawCircle(Offset(12 * u, 12 * u), 7 * u, fill);
        return;
      case 't':
        path = Path()..moveTo(12 * u, 5 * u)..lineTo(19.5 * u, 18 * u)..lineTo(4.5 * u, 18 * u)..close();
        if (filled) canvas.drawPath(path, fill);
        canvas.drawPath(path, stroke);
        return;
      default:
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(5.5 * u, 5.5 * u, 13 * u, 13 * u), Radius.circular(2 * u));
        if (filled) canvas.drawRRect(r, fill);
        canvas.drawRRect(r, stroke);
    }
  }

  @override
  bool shouldRepaint(_ShapePainter o) => o.kind != kind || o.color != color || o.filled != filled;
}

/// A shape inside a softly tinted round badge.
class ShapeBadge extends StatelessWidget {
  const ShapeBadge(this.kind, {super.key, this.size = 40});
  final String kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.brand.shape(kind);
    return Container(
      width: size, height: size,
      decoration: BoxDecoration(color: c.withValues(alpha: .14), borderRadius: BorderRadius.circular(size * .36)),
      child: Center(child: ShapeMark(kind, size: size * .52)),
    );
  }
}
