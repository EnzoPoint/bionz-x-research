import 'package:flutter/widgets.dart';

import '../ui/tokens.dart';

/// The setup's own line icons, drawn like LabIcon: 24 x 24 grid, 1.7
/// stroke, round ends. Kept here so the shared icon set stays untouched.
enum SetupGlyph { check, bell, pin, battery }

class SetupIcon extends StatelessWidget {
  const SetupIcon(
    this.glyph, {
    super.key,
    this.size = 22,
    this.color = LabColors.ink,
    this.strokeWidth = 1.7,
  });

  final SetupGlyph glyph;
  final double size;
  final Color color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _Painter(glyph, color, strokeWidth)),
      ),
    );
  }
}

class _Painter extends CustomPainter {
  const _Painter(this.glyph, this.color, this.strokeWidth);

  final SetupGlyph glyph;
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
      ..strokeWidth = strokeWidth / s
      ..color = color;

    switch (glyph) {
      case SetupGlyph.check:
        canvas.drawPath(
          Path()
            ..moveTo(5, 12.5)
            ..lineTo(10, 17.5)
            ..lineTo(19, 7),
          stroke,
        );
      case SetupGlyph.bell:
        canvas.drawPath(
          Path()
            ..moveTo(6, 16.5)
            ..lineTo(6, 11)
            ..arcToPoint(const Offset(18, 11), radius: const Radius.circular(6))
            ..lineTo(18, 16.5)
            ..lineTo(19.5, 18)
            ..lineTo(4.5, 18)
            ..close(),
          stroke,
        );
        canvas.drawLine(const Offset(12, 3.5), const Offset(12, 5), stroke);
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(12, 19.5), radius: 2),
          0,
          3.1416,
          false,
          stroke,
        );
      case SetupGlyph.pin:
        canvas.drawPath(
          Path()
            ..moveTo(12, 21)
            ..cubicTo(7.5, 16, 5.5, 12.5, 5.5, 9.5)
            ..arcToPoint(
              const Offset(18.5, 9.5),
              radius: const Radius.circular(6.5),
            )
            ..cubicTo(18.5, 12.5, 16.5, 16, 12, 21)
            ..close(),
          stroke,
        );
        canvas.drawCircle(const Offset(12, 9.5), 2.4, stroke);
      case SetupGlyph.battery:
        canvas.drawRRect(
          RRect.fromLTRBR(3, 7.5, 19, 16.5, const Radius.circular(2)),
          stroke,
        );
        canvas.drawLine(const Offset(21, 10.5), const Offset(21, 13.5), stroke);
        canvas.drawLine(const Offset(7, 10.5), const Offset(7, 13.5), stroke);
        canvas.drawLine(
          const Offset(10.5, 10.5),
          const Offset(10.5, 13.5),
          stroke,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _Painter old) =>
      old.glyph != glyph ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}
