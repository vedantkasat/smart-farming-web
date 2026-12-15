import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../i18n.dart';
import '../theme.dart';

/// Line chart of one history field, with an optional dry-limit line and
/// shading where the pump ran. Same drawing as the web app's canvas charts.
class LineChart extends StatelessWidget {
  final List<HistPoint> data;
  final double Function(HistPoint p) value;
  final Color color;
  final double? ref;
  final bool shadePump;
  final String label;

  /// Language for the words drawn on the chart.
  final String lang;
  const LineChart({
    super.key,
    required this.data,
    required this.value,
    required this.color,
    this.ref,
    this.shadePump = false,
    required this.label,
    this.lang = 'en',
  });

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: SizedBox(
      height: 220,
      width: double.infinity,
      child: CustomPaint(painter: _ChartPainter(this)),
    ),
  );
}

/// A round gridline step for about [n] lines across [range]: 1, 2, 2.5 or 5 times a power of ten.
double niceStep(double range, [int n = 4]) {
  if (range <= 0) return 1;
  final raw = range / n, mag = pow(10, (log(raw) / ln10).floor()).toDouble();
  for (final m in [1.0, 2.0, 2.5, 5.0, 10.0]) {
    if (raw <= m * mag) return m * mag;
  }
  return 10 * mag;
}

/// Gridline values inside [lo, hi] at multiples of [step].
List<double> niceTicks(double lo, double hi, double step) {
  final out = <double>[];
  for (var v = (lo / step).ceil() * step; v <= hi + step * 1e-9; v += step) {
    out.add(double.parse(v.toStringAsFixed(6)));
  }
  return out;
}

/// Time marks back from the newest point, which is "Now". History holds one
/// point every [minPerPoint] minutes (sensors/history), so point i of n is
/// (n - 1 - i) * minPerPoint minutes old. Returns (point index, minutes ago).
List<(double, int)> timeTicks(int n, {int minPerPoint = 5, int most = 4}) {
  final total = (n - 1) * minPerPoint;
  if (total <= 0) return [];
  final step = [5, 10, 15, 30, 60, 120, 180, 360, 720, 1440].firstWhere((s) => total / s <= most, orElse: () => 1440);
  return [for (var m = step; m <= total; m += step) (n - 1 - m / minPerPoint, m)];
}

/// A time mark's label in [lang]: "−10 min", "−1 h", "−1 h 30 min" in English.
String agoLabel(String lang, int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return tr(lang, 'chartAgoMin', {'n': m});
  return m == 0 ? tr(lang, 'chartAgoH', {'n': h}) : tr(lang, 'chartAgoHM', {'h': h, 'm': m});
}

class _ChartPainter extends CustomPainter {
  final LineChart c;
  _ChartPainter(this.c);

  /// Paints [s] at [o]; with [right] set, [o] is where the text ends.
  void _text(Canvas canvas, String s, Offset o, TextStyle st, {bool right = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: st),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, right ? o - Offset(tp.width, 0) : o);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final d = c.data, w = size.width, h = size.height;
    final small = Furrow.mono(12, color: Furrow.muted);
    if (d.length < 2) {
      _text(canvas, tr(c.lang, 'chartCollecting'), const Offset(8, 12), Furrow.body(12, color: Furrow.muted));
      return;
    }
    final vals = d.map(c.value).toList();
    var mn = vals.reduce(min), mx = vals.reduce(max);
    if (c.ref != null) {
      mn = min(mn, c.ref!);
      mx = max(mx, c.ref!);
    }
    final pad = (mx - mn) * .15 == 0 ? 1.0 : (mx - mn) * .15;
    mn -= pad;
    mx += pad;
    const l = 40.0, r = 8.0, tp = 10.0, b = 22.0;
    double x(int i) => l + (w - l - r) * i / (d.length - 1);
    double y(double v) => tp + (h - tp - b) * (1 - (v - mn) / (mx - mn));

    final grid = Paint()
      ..color = Furrow.rule
      ..strokeWidth = 1;
    final step = niceStep(mx - mn);
    final dec = step >= 1 && step % 1 == 0 ? 0 : (step >= .1 ? 1 : 2);
    for (final v in niceTicks(mn, mx, step)) {
      final yy = y(v);
      canvas.drawLine(Offset(l, yy), Offset(w - r, yy), grid);
      _text(canvas, v.toStringAsFixed(dec), Offset(4, yy - 8), small);
    }
    if (c.shadePump) {
      final shade = Paint()..color = Furrow.water.withValues(alpha: .14);
      for (var i = 0; i < d.length - 1; i++) {
        if (d[i].pump) canvas.drawRect(Rect.fromLTRB(x(i), tp, x(i + 1), h - b), shade);
      }
    }
    if (c.ref != null) {
      final ry = y(c.ref!);
      final dash = Paint()
        ..color = Furrow.accent
        ..strokeWidth = 2;
      for (var sx = l; sx < w - r; sx += 10) {
        canvas.drawLine(Offset(sx, ry), Offset(min(sx + 6, w - r), ry), dash);
      }
      _text(
        canvas,
        tr(c.lang, 'chartDry', {'v': c.ref}),
        Offset(l + 6, ry - 20),
        Furrow.body(12, color: Furrow.ink2, weight: FontWeight.w500),
      );
    }
    final path = Path()..moveTo(x(0), y(vals[0]));
    for (var i = 1; i < d.length; i++) {
      path.lineTo(x(i), y(vals[i]));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = c.color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    final lab = Furrow.body(12, color: Furrow.muted);
    _text(canvas, tr(c.lang, 'chartNow'), Offset(w - r, h - 16), lab, right: true);
    final tick = Paint()
      ..color = Furrow.muted
      ..strokeWidth = 1;
    for (final (i, m) in timeTicks(d.length)) {
      final xx = l + (w - l - r) * i / (d.length - 1);
      if (xx > w - r - 70 || xx < l) continue; // keep clear of "Now" and the axis labels
      canvas.drawLine(Offset(xx, h - b), Offset(xx, h - b + 4), tick);
      _text(canvas, agoLabel(c.lang, m), Offset(xx - 14, h - 16), lab);
    }
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => true;
}
