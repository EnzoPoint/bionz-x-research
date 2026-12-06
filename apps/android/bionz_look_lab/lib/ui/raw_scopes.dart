import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'tokens.dart';

/// Scopes of the Develop screen (design A): RGB histogram, luma waveform with
/// the clipping line, and a tone curve edited with a finger. They draw what
/// the develop engine sends (PreviewFrame); with nothing yet, an empty scope.

class _Scope extends StatelessWidget {
  const _Scope({required this.label, required this.painter});

  final String label;
  final CustomPainter painter;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      child: Container(
        decoration: BoxDecoration(
          color: BenchColors.scope,
          border: Border.all(color: BenchColors.line),
          borderRadius: Radii.smAll,
        ),
        padding: const EdgeInsets.all(5),
        child: CustomPaint(painter: painter, child: const SizedBox.expand()),
      ),
    );
  }
}

class HistogramView extends StatelessWidget {
  const HistogramView({super.key, required this.label, this.bins});

  final String label;

  /// 3 x 64 counts (R, G, B); null or empty draws an empty scope.
  final List<int>? bins;

  @override
  Widget build(BuildContext context) =>
      _Scope(label: label, painter: _HistogramPainter(bins ?? const []));
}

class _HistogramPainter extends CustomPainter {
  _HistogramPainter(this.bins);

  final List<int> bins;

  @override
  void paint(Canvas canvas, Size size) {
    if (bins.length < 192) return;
    final peak = bins.fold<int>(1, math.max).toDouble();
    const colors = [
      BenchColors.scopeRed,
      BenchColors.scopeGreen,
      BenchColors.scopeBlue,
    ];
    for (var ch = 0; ch < 3; ch++) {
      final path = Path()..moveTo(0, size.height);
      for (var i = 0; i < 64; i++) {
        final v = math.sqrt(bins[ch * 64 + i] / peak);
        path.lineTo(size.width * i / 63, size.height * (1 - v));
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = colors[ch].withValues(alpha: 0.5));
    }
  }

  @override
  bool shouldRepaint(_HistogramPainter old) => old.bins != bins;
}

class WaveformView extends StatelessWidget {
  const WaveformView({
    super.key,
    required this.label,
    this.counts,
    this.columns = 0,
  });

  final String label;

  /// [columns] x 32 counts, row 0 = black.
  final List<int>? counts;
  final int columns;

  @override
  Widget build(BuildContext context) => _Scope(
    label: label,
    painter: _WaveformPainter(counts ?? const [], columns),
  );
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter(this.counts, this.columns);

  final List<int> counts;
  final int columns;

  @override
  void paint(Canvas canvas, Size size) {
    // The clipping line: 100 %, dashed, red.
    final clip = Paint()
      ..color = BenchColors.scopeRed
      ..strokeWidth = 0.6;
    for (var x = 0.0; x < size.width; x += 4) {
      canvas.drawLine(
        Offset(x, 1),
        Offset(math.min(x + 2, size.width), 1),
        clip,
      );
    }
    if (columns <= 0 || counts.length < columns * 32) return;
    final peak = counts.fold<int>(1, math.max).toDouble();
    final cw = size.width / columns, rh = size.height / 32;
    final p = Paint();
    for (var c = 0; c < columns; c++) {
      for (var r = 0; r < 32; r++) {
        final v = counts[c * 32 + r];
        if (v == 0) continue;
        p.color = BenchColors.scopeLuma.withValues(
          alpha: (0.25 + 0.75 * math.sqrt(v / peak)).clamp(0.0, 1.0),
        );
        canvas.drawRect(
          Rect.fromLTWH(c * cw, size.height - (r + 1) * rh, cw, rh),
          p,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.counts != counts || old.columns != columns;
}

/// A tone curve with up to five points; drag a point, tap to add one,
/// double-tap to reset. Points stay inside 0..1 and in x order; the two ends
/// move only up and down.
class ToneCurveEditor extends StatefulWidget {
  const ToneCurveEditor({
    super.key,
    required this.label,
    required this.points,
    required this.onChanged,
  });

  final String label;
  final List<(double, double)> points;
  final ValueChanged<List<(double, double)>> onChanged;

  @override
  State<ToneCurveEditor> createState() => _ToneCurveEditorState();
}

class _ToneCurveEditorState extends State<ToneCurveEditor> {
  int? _drag;

  List<(double, double)> get _pts => widget.points;

  (double, double) _toUnit(Offset o, Size s) =>
      ((o.dx / s.width).clamp(0.0, 1.0), (1 - o.dy / s.height).clamp(0.0, 1.0));

  int? _hit(Offset o, Size s) {
    for (var i = 0; i < _pts.length; i++) {
      final p = Offset(_pts[i].$1 * s.width, (1 - _pts[i].$2) * s.height);
      if ((p - o).distance < 22) return i;
    }
    return null;
  }

  void _move(int i, (double, double) u) {
    final pts = [..._pts];
    final last = pts.length - 1;
    var x = u.$1;
    if (i == 0) x = 0;
    if (i == last) x = 1;
    if (i > 0 && i < last) {
      x = x.clamp(pts[i - 1].$1 + 0.02, pts[i + 1].$1 - 0.02);
    }
    pts[i] = (x, u.$2);
    widget.onChanged(pts);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final size = Size(c.maxWidth - 10, c.maxHeight - 10);
        return GestureDetector(
          onDoubleTap: () => widget.onChanged(const [(0.0, 0.0), (1.0, 1.0)]),
          onTapUp: (d) {
            final local = d.localPosition - const Offset(5, 5);
            if (_hit(local, size) != null || _pts.length >= 5) return;
            final u = _toUnit(local, size);
            final pts = [..._pts, u]..sort((a, b) => a.$1.compareTo(b.$1));
            widget.onChanged(pts);
          },
          onPanStart: (d) =>
              _drag = _hit(d.localPosition - const Offset(5, 5), size),
          onPanUpdate: (d) {
            final i = _drag;
            if (i != null) {
              _move(i, _toUnit(d.localPosition - const Offset(5, 5), size));
            }
          },
          onPanEnd: (_) => _drag = null,
          child: _Scope(label: widget.label, painter: _CurvePainter(_pts)),
        );
      },
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.pts);

  final List<(double, double)> pts;

  /// Monotone cubic through the points (Fritsch-Carlson): straight with
  /// two points, smooth with more, never overshooting between points.
  static double eval(List<(double, double)> p, double x) {
    final n = p.length;
    if (n < 2) return x;
    final d = List<double>.generate(n - 1, (k) {
      final dx = math.max(1e-6, p[k + 1].$1 - p[k].$1);
      return (p[k + 1].$2 - p[k].$2) / dx;
    });
    final m = List<double>.filled(n, 0);
    m[0] = d[0];
    m[n - 1] = d[n - 2];
    for (var k = 1; k < n - 1; k++) {
      m[k] = d[k - 1] * d[k] <= 0 ? 0 : (d[k - 1] + d[k]) / 2;
    }
    for (var k = 0; k < n - 1; k++) {
      if (d[k] == 0) {
        m[k] = 0;
        m[k + 1] = 0;
        continue;
      }
      final a = m[k] / d[k], b = m[k + 1] / d[k];
      final h = a * a + b * b;
      if (h > 9) {
        final t = 3 / math.sqrt(h);
        m[k] = t * a * d[k];
        m[k + 1] = t * b * d[k];
      }
    }
    var i = 0;
    while (i < n - 2 && x > p[i + 1].$1) {
      i++;
    }
    final (x0, y0) = p[i];
    final (x1, y1) = p[i + 1];
    final hx = math.max(1e-6, x1 - x0);
    final t = ((x - x0) / hx).clamp(0.0, 1.0);
    final t2 = t * t, t3 = t2 * t;
    final y =
        (2 * t3 - 3 * t2 + 1) * y0 +
        (t3 - 2 * t2 + t) * hx * m[i] +
        (-2 * t3 + 3 * t2) * y1 +
        (t3 - t2) * hx * m[i + 1];
    return y.clamp(0.0, 1.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = BenchColors.line
      ..strokeWidth = 1;
    for (var k = 1; k < 4; k++) {
      final x = size.width * k / 4, y = size.height * k / 4;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final path = Path();
    for (var k = 0; k <= 64; k++) {
      final x = k / 64;
      final o = Offset(x * size.width, (1 - eval(pts, x)) * size.height);
      if (k == 0) {
        path.moveTo(o.dx, o.dy);
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = BenchColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    final dot = Paint()..color = LabColors.accent;
    for (final p in pts) {
      canvas.drawCircle(
        Offset(p.$1 * size.width, (1 - p.$2) * size.height),
        4,
        dot,
      );
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) => old.pts != pts;
}

/// Stand-in picture for a clip with no thumbnail yet: a dusk street, flat
/// colours, like the mockup (no image asset).
class ClipPlaceholder extends StatelessWidget {
  const ClipPlaceholder({super.key});

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFF0A35E),
          Color(0xFFC0566A),
          Color(0xFF433456),
          Color(0xFF1A1622),
        ],
        stops: [0, 0.34, 0.35, 1],
      ),
    ),
    child: SizedBox.expand(),
  );
}
