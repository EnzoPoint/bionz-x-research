import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'tokens.dart';

/// Line icons drawn on a 24 x 24 grid, 1.7 stroke, round ends. Several are
/// taken from the approved mockup's SVG paths; the rest follow the same
/// hand (film canister, film frame, gear, eye).
enum LabGlyph {
  home,
  canister,
  gallery,
  mods,
  settings,
  sun,
  undo,
  redo,
  close,
  back,
  arrowUpRight,
  wifi,
  film,
  circles,
  sliders,
  histogram,
  split,
  eye,
  download,
  stop,
  sync,
  bookmarkPlus,
  reset,

  /// A photo still on the camera (live gallery).
  camera,

  /// A document with a plus: add a file (custom .mod).
  filePlus,
}

class LabIcon extends StatelessWidget {
  const LabIcon(
    this.glyph, {
    super.key,
    this.size = 22,
    this.color = LabColors.ink,
    this.strokeWidth = 1.7,
  });

  final LabGlyph glyph;
  final double size;
  final Color color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _GlyphPainter(glyph, color, strokeWidth)),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.glyph, this.color, this.strokeWidth);

  final LabGlyph glyph;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24;
    canvas.save();
    canvas.scale(s);
    final stroke = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      // Grid units, so the visual stroke stays constant at any icon size.
      ..strokeWidth = strokeWidth / s
      ..color = color;
    final fill = Paint()
      ..isAntiAlias = true
      ..color = color;

    void line(double x1, double y1, double x2, double y2) =>
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), stroke);
    void rrect(double l, double t, double w, double h, double r) =>
        canvas.drawRRect(
          RRect.fromLTRBR(l, t, l + w, t + h, Radius.circular(r)),
          stroke,
        );
    void circle(double x, double y, double r, {bool filled = false}) =>
        canvas.drawCircle(Offset(x, y), r, filled ? fill : stroke);

    switch (glyph) {
      case LabGlyph.home:
        // M4 11l8-6.5 8 6.5v8.5a1 1 0 0 1-1 1h-4.5v-5h-5v5H5a1 1 0 0 1-1-1z
        canvas.drawPath(
          Path()
            ..moveTo(4, 11)
            ..lineTo(12, 4.5)
            ..lineTo(20, 11)
            ..lineTo(20, 19.5)
            ..arcToPoint(
              const Offset(19, 20.5),
              radius: const Radius.circular(1),
            )
            ..lineTo(14.5, 20.5)
            ..lineTo(14.5, 15.5)
            ..lineTo(9.5, 15.5)
            ..lineTo(9.5, 20.5)
            ..lineTo(5, 20.5)
            ..arcToPoint(
              const Offset(4, 19.5),
              radius: const Radius.circular(1),
            )
            ..close(),
          stroke,
        );
      case LabGlyph.canister:
        rrect(3.5, 6, 10, 15, 2);
        line(3.5, 9, 13.5, 9);
        line(3.5, 18, 13.5, 18);
        rrect(6.5, 3, 4, 3, 0.8);
        canvas.drawPath(
          Path()
            ..moveTo(13.5, 10.5)
            ..lineTo(18.5, 10.5)
            ..quadraticBezierTo(21, 10.5, 21, 13)
            ..lineTo(21, 16.5)
            ..lineTo(13.5, 16.5),
          stroke,
        );
      case LabGlyph.gallery:
        rrect(3.5, 4.5, 17, 15, 2);
        circle(9, 10, 1.6);
        canvas.drawPath(
          Path()
            ..moveTo(4, 17)
            ..lineTo(9, 12.5)
            ..lineTo(13, 16)
            ..lineTo(16, 13.5)
            ..lineTo(20, 17),
          stroke,
        );
      case LabGlyph.mods:
        // A chip: what the mods change is the camera's firmware. Two pins
        // a side keep it readable at nav size.
        rrect(6, 6, 12, 12, 2);
        rrect(10, 10, 4, 4, 0.8);
        for (final v in [10.0, 14.0]) {
          line(v, 3, v, 6);
          line(v, 18, v, 21);
          line(3, v, 6, v);
          line(18, v, 21, v);
        }
      case LabGlyph.settings:
        // A gear: six flat-topped teeth on a solid ring, centre hole. Teeth
        // are wide and joined to the ring so it never reads as a sun.
        const c = Offset(12, 12);
        const teeth = 6;
        final gear = Path();
        for (var i = 0; i < teeth; i++) {
          final a0 = (i / teeth) * 2 * math.pi - math.pi / 2;
          final step = 2 * math.pi / teeth;
          Offset at(double a, double r) =>
              c + Offset(math.cos(a), math.sin(a)) * r;
          final pts = [
            at(a0 - step * 0.30, 6.6),
            at(a0 - step * 0.18, 9.3),
            at(a0 + step * 0.18, 9.3),
            at(a0 + step * 0.30, 6.6),
          ];
          if (i == 0) {
            gear.moveTo(pts[0].dx, pts[0].dy);
          } else {
            gear.lineTo(pts[0].dx, pts[0].dy);
          }
          for (final p in pts.skip(1)) {
            gear.lineTo(p.dx, p.dy);
          }
          final next = at(a0 + step * 0.70, 6.6);
          gear.arcToPoint(next, radius: const Radius.circular(6.6));
        }
        gear.close();
        canvas.drawPath(gear, stroke);
        circle(12, 12, 2.6);
      case LabGlyph.sun:
        circle(12, 12, 4);
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          final d = Offset(math.cos(a), math.sin(a));
          const c = Offset(12, 12);
          canvas.drawLine(c + d * 6.6, c + d * 8.8, stroke);
        }
      case LabGlyph.undo:
        canvas.drawPath(
          Path()
            ..moveTo(9, 14)
            ..lineTo(4, 9)
            ..lineTo(9, 4)
            ..moveTo(4, 9)
            ..lineTo(15, 9)
            ..arcToPoint(const Offset(15, 19), radius: const Radius.circular(5))
            ..lineTo(12, 19),
          stroke,
        );
      case LabGlyph.redo:
        canvas.drawPath(
          Path()
            ..moveTo(15, 14)
            ..lineTo(20, 9)
            ..lineTo(15, 4)
            ..moveTo(20, 9)
            ..lineTo(9, 9)
            ..arcToPoint(
              const Offset(9, 19),
              radius: const Radius.circular(5),
              clockwise: false,
            )
            ..lineTo(12, 19),
          stroke,
        );
      case LabGlyph.close:
        line(6, 6, 18, 18);
        line(18, 6, 6, 18);
      case LabGlyph.back:
        canvas.drawPath(
          Path()
            ..moveTo(15, 5)
            ..lineTo(8, 12)
            ..lineTo(15, 19),
          stroke,
        );
      case LabGlyph.arrowUpRight:
        line(7, 17, 17, 7);
        canvas.drawPath(
          Path()
            ..moveTo(9, 7)
            ..lineTo(17, 7)
            ..lineTo(17, 15),
          stroke,
        );
      case LabGlyph.wifi:
        canvas.drawPath(
          Path()
            ..moveTo(4.5, 9.5)
            ..arcToPoint(
              const Offset(19.5, 9.5),
              radius: const Radius.circular(11),
            )
            ..moveTo(7, 12.5)
            ..arcToPoint(
              const Offset(17, 12.5),
              radius: const Radius.circular(7),
            )
            ..moveTo(9.5, 15.5)
            ..arcToPoint(
              const Offset(14.5, 15.5),
              radius: const Radius.circular(3),
            ),
          stroke,
        );
        circle(12, 18.5, 1, filled: true);
      case LabGlyph.film:
        rrect(5, 3.5, 14, 17, 1.5);
        line(8.5, 3.5, 8.5, 20.5);
        line(15.5, 3.5, 15.5, 20.5);
        for (final y in [6.5, 10.0, 13.5, 17.0]) {
          line(6.2, y, 7.2, y);
          line(16.8, y, 17.8, y);
        }
      case LabGlyph.circles:
        circle(9, 9, 5);
        circle(15, 9, 5);
        circle(12, 15, 5);
      case LabGlyph.sliders:
        line(4, 8, 13, 8);
        line(17, 8, 20, 8);
        line(4, 16, 7, 16);
        line(11, 16, 20, 16);
        circle(15, 8, 2);
        circle(9, 16, 2);
      case LabGlyph.histogram:
        line(4, 20, 20, 20);
        for (final (x, top) in [
          (7.0, 13.0),
          (10.5, 8.0),
          (14.0, 11.0),
          (17.5, 6.0),
        ]) {
          line(x, 17, x, top);
        }
      case LabGlyph.split:
        rrect(4, 5, 16, 14, 2);
        line(12, 3, 12, 21);
      case LabGlyph.eye:
        canvas.drawPath(
          Path()
            ..moveTo(2.5, 12)
            ..cubicTo(5.5, 6.5, 18.5, 6.5, 21.5, 12)
            ..cubicTo(18.5, 17.5, 5.5, 17.5, 2.5, 12)
            ..close(),
          stroke,
        );
        circle(12, 12, 2.8);
      case LabGlyph.download:
        line(12, 4, 12, 15);
        canvas.drawPath(
          Path()
            ..moveTo(7, 10.5)
            ..lineTo(12, 15.5)
            ..lineTo(17, 10.5),
          stroke,
        );
        line(5, 19.5, 19, 19.5);
      case LabGlyph.stop:
        canvas.drawRRect(
          RRect.fromLTRBR(7, 7, 17, 17, const Radius.circular(1.5)),
          fill,
        );
      case LabGlyph.sync:
        canvas.drawPath(
          Path()
            ..moveTo(19, 12)
            ..arcToPoint(
              const Offset(16.95, 7.05),
              radius: const Radius.circular(7),
              largeArc: true,
            )
            ..moveTo(19, 4)
            ..lineTo(19, 8)
            ..lineTo(15, 8),
          stroke,
        );
      case LabGlyph.bookmarkPlus:
        canvas.drawPath(
          Path()
            ..moveTo(7, 4)
            ..lineTo(17, 4)
            ..lineTo(17, 20)
            ..lineTo(12, 16.5)
            ..lineTo(7, 20)
            ..close(),
          stroke,
        );
        line(12, 8, 12, 12);
        line(10, 10, 14, 10);
      case LabGlyph.reset:
        canvas.drawPath(
          Path()
            ..moveTo(5, 12)
            ..arcToPoint(
              const Offset(7.05, 7.05),
              radius: const Radius.circular(7),
              largeArc: true,
              clockwise: false,
            )
            ..moveTo(5, 4)
            ..lineTo(5, 8)
            ..lineTo(9, 8),
          stroke,
        );
      case LabGlyph.camera:
        // Body with the viewfinder hump on top, and the lens.
        canvas.drawPath(
          Path()
            ..moveTo(3.5, 9)
            ..arcToPoint(const Offset(5.5, 7), radius: const Radius.circular(2))
            ..lineTo(8, 7)
            ..lineTo(9.5, 4.5)
            ..lineTo(14.5, 4.5)
            ..lineTo(16, 7)
            ..lineTo(18.5, 7)
            ..arcToPoint(
              const Offset(20.5, 9),
              radius: const Radius.circular(2),
            )
            ..lineTo(20.5, 17.5)
            ..arcToPoint(
              const Offset(18.5, 19.5),
              radius: const Radius.circular(2),
            )
            ..lineTo(5.5, 19.5)
            ..arcToPoint(
              const Offset(3.5, 17.5),
              radius: const Radius.circular(2),
            )
            ..close(),
          stroke,
        );
        circle(12, 13, 3.6);
      case LabGlyph.filePlus:
        // Page with a folded corner, a plus in the middle.
        canvas.drawPath(
          Path()
            ..moveTo(14, 3.5)
            ..lineTo(7, 3.5)
            ..arcToPoint(
              const Offset(5.5, 5),
              radius: const Radius.circular(1.5),
            )
            ..lineTo(5.5, 19)
            ..arcToPoint(
              const Offset(7, 20.5),
              radius: const Radius.circular(1.5),
            )
            ..lineTo(17, 20.5)
            ..arcToPoint(
              const Offset(18.5, 19),
              radius: const Radius.circular(1.5),
            )
            ..lineTo(18.5, 8)
            ..close(),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(14, 3.5)
            ..lineTo(14, 8)
            ..lineTo(18.5, 8),
          stroke,
        );
        line(12, 11, 12, 17);
        line(9, 14, 15, 14);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GlyphPainter old) =>
      old.glyph != glyph ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}
