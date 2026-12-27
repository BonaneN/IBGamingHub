import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../utils/format.dart';

class Series {
  const Series(this.kind, this.name, this.values);
  final String kind; // x o t s: picks the colour
  final String name;
  final List<double> values;
}

double _niceMax(double v) {
  if (v <= 0) return 1;
  final p = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
  final f = v / p;
  return (f <= 1 ? 1 : f <= 2 ? 2 : f <= 5 ? 5 : 10) * p;
}

/// Grouped bars (and an optional line). Tap a column to read its numbers.
class BarChart extends StatefulWidget {
  const BarChart({super.key, required this.labels, required this.bars, this.line, required this.tips, this.height = 210});
  final List<String> labels;
  final List<Series> bars;
  final Series? line;
  final List<String> tips;
  final double height;

  @override
  State<BarChart> createState() => _BarChartState();
}

class _BarChartState extends State<BarChart> with SingleTickerProviderStateMixin {
  int? _sel;
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 650))..forward();

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      LayoutBuilder(builder: (ctx, c) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            final n = widget.labels.length;
            const left = 38.0;
            final w = c.maxWidth - left - 6;
            final i = ((d.localPosition.dx - left) / (w / n)).floor();
            setState(() => _sel = i >= 0 && i < n ? i : null);
          },
          child: AnimatedBuilder(
            animation: _anim,
            builder: (_, _) => CustomPaint(
              size: Size(c.maxWidth, widget.height),
              painter: _BarPainter(widget, b, _sel, Curves.easeOutCubic.transform(_anim.value), Theme.of(context).textTheme.bodySmall!.color!),
            ),
          ),
        );
      }),
      const SizedBox(height: 8),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 150),
        child: Text(
          _sel == null ? 'Tap a column for the numbers.' : widget.tips[_sel!],
          key: ValueKey(_sel),
          style: TextStyle(color: _sel == null ? b.muted : b.ink, fontSize: 13.5, fontWeight: _sel == null ? FontWeight.w500 : FontWeight.w700),
        ),
      ),
    ]);
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.w, this.brand, this.sel, this.t, this.textColor);
  final BarChart w;
  final Brand brand;
  final int? sel;
  final double t;
  final Color textColor;

  @override
  void paint(Canvas canvas, Size size) {
    const l = 38.0, r = 6.0, top = 10.0, bottom = 28.0;
    final pw = size.width - l - r, ph = size.height - top - bottom;
    final all = [for (final s in w.bars) ...s.values, if (w.line != null) ...w.line!.values, 0.0];
    final max = _niceMax(all.reduce(math.max));
    double y(double v) => top + ph - v / max * ph;
    final n = w.labels.length, gw = pw / n;
    final bw = math.min(16.0, (gw - 8) / w.bars.length);

    final grid = Paint()..color = brand.line..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final v = max * i / 4;
      canvas.drawLine(Offset(l, y(v)), Offset(size.width - r, y(v)), grid);
      _text(canvas, v == 0 ? '0' : short(v), Offset(l - 6, y(v)), align: TextAlign.right, anchorRight: true);
    }
    for (var i = 0; i < n; i++) {
      final gx = l + gw * i;
      if (sel == i) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(gx + 1, top - 2, gw - 2, ph + 4), const Radius.circular(10)), Paint()..color = brand.ink.withValues(alpha: .06));
      }
      for (var si = 0; si < w.bars.length; si++) {
        final v = w.bars[si].values[i];
        if (v <= 0) continue;
        final h = math.max(3.0, v / max * ph) * t;
        final x = gx + (gw - bw * w.bars.length) / 2 + bw * si;
        final c = brand.shape(w.bars[si].kind);
        final rect = RRect.fromRectAndCorners(Rect.fromLTWH(x, top + ph - h, bw - 2, h), topLeft: const Radius.circular(4.5), topRight: const Radius.circular(4.5));
        canvas.drawRRect(rect, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c, c.withValues(alpha: .55)]).createShader(rect.outerRect));
      }
      _text(canvas, w.labels[i], Offset(gx + gw / 2, size.height - 16), center: true, bold: sel == i);
    }
    if (w.line != null) {
      final c = brand.shape(w.line!.kind);
      final pts = [for (var i = 0; i < n; i++) Offset(l + gw * i + gw / 2, y(w.line!.values[i] * t))];
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round);
      for (final p in pts) {
        canvas.drawCircle(p, 4.5, Paint()..color = brand.bg);
        canvas.drawCircle(p, 4.5, Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = 2.5);
      }
    }
  }

  void _text(Canvas canvas, String s, Offset at, {bool center = false, bool bold = false, TextAlign align = TextAlign.left, bool anchorRight = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: bold ? brand.ink : brand.muted, fontSize: 10.5, fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
      textDirection: TextDirection.ltr, textAlign: align,
    )..layout();
    final dx = center ? at.dx - tp.width / 2 : anchorRight ? at.dx - tp.width : at.dx;
    tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(_BarPainter o) => o.sel != sel || o.t != t || o.w != w || o.brand != brand;
}

/// Seven slim columns for the week on Home.
class WeekBars extends StatelessWidget {
  const WeekBars({super.key, required this.days, this.onDay});
  final List<WeekDay> days;
  /// Tapping a past or current day's column.
  final void Function(String date)? onDay;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final max = days.fold<int>(1, (m, d) => math.max(m, d.value ?? 0));
    return SizedBox(
      height: 150,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final d in days)
          Expanded(
            child: Semantics(
              button: onDay != null && !d.future && d.date != null, label: d.date == null ? null : 'Open ${d.date}',
              child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onDay == null || d.future || d.date == null ? null : () => onDay!(d.date!),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
              Text(d.future ? '' : d.value == null ? '?' : short(d.value!), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: d.today ? b.ink : b.muted)),
              const SizedBox(height: 4),
              Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: d.value == null ? 1 : (d.value! / max).clamp(.04, 1)),
                    duration: const Duration(milliseconds: 600), curve: Curves.easeOutCubic,
                    builder: (_, v, _) => FractionallySizedBox(
                      heightFactor: v,
                      child: Container(
                        width: 26,
                        decoration: d.value == null
                            ? BoxDecoration(borderRadius: BorderRadius.circular(9), border: Border.all(color: b.line, width: 1.5))
                            : BoxDecoration(
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(9), bottom: Radius.circular(4)),
                                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: d.today ? [b.ink, b.ink.withValues(alpha: .7)] : [b.x, b.x.withValues(alpha: .5)]),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(d.label, style: TextStyle(fontSize: 12, fontWeight: d.today ? FontWeight.w800 : FontWeight.w600, color: d.today ? b.ink : b.muted)),
            ]),
          )),
          ),
      ]),
    );
  }
}

class WeekDay {
  const WeekDay(this.label, this.value, {this.today = false, this.future = false, this.date});
  final String label;
  final String? date;
  final int? value;
  final bool today, future;
}

/// One horizontal bar split into coloured parts.
class SplitBar extends StatelessWidget {
  const SplitBar({super.key, required this.parts, this.height = 14, this.onDark = false});
  final List<SplitPart> parts;
  final double height;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final total = parts.fold<double>(0, (a, p) => a + math.max(0, p.value));
    final b = context.brand;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: total <= 0
            ? ColoredBox(color: onDark ? Colors.white24 : b.surface2)
            : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final p in parts.where((p) => p.value > 0))
                  Expanded(
                    flex: math.max(1, (p.value / total * 1000).round()),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: p.hollow ? p.color.withValues(alpha: .3) : p.color, border: p.hollow ? Border.all(color: p.color, width: 2) : null, borderRadius: BorderRadius.circular(height)),
                      ),
                    ),
                  ),
              ]),
      ),
    );
  }
}

class SplitPart {
  const SplitPart(this.value, this.color, {this.hollow = false});
  final double value;
  final Color color;
  final bool hollow;
}
