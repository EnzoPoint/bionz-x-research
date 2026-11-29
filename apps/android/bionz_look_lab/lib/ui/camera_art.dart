import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'tokens.dart';

/// Flat front view of a compact APS-C mirrorless body on an orange disc.
///
/// Drawn in a 248 x 160 design box (camera 220 x 140, offset so the disc
/// shows above and left of the body) and scaled to [width]. No gradients,
/// no brand marks: body, grip, top controls, mount and lens.
class CameraArt extends StatelessWidget {
  const CameraArt({super.key, required this.width, this.showDisc = true});

  final double width;
  final bool showDisc;

  static const double _aspect = 160 / 248;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        height: width * _aspect,
        child: CustomPaint(painter: _MirrorlessPainter(showDisc: showDisc)),
      ),
    );
  }
}

class _MirrorlessPainter extends CustomPainter {
  const _MirrorlessPainter({required this.showDisc});

  final bool showDisc;

  static const _lens = Offset(134, 84);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 248, size.height / 160);
    final fill = Paint()..isAntiAlias = true;

    if (showDisc) {
      canvas.drawCircle(
        const Offset(70, 66),
        62,
        fill..color = LabColors.accent,
      );
    }
    canvas.translate(24, 18);

    // Strap lugs.
    fill.color = LabColors.bodyEdge;
    canvas.drawRRect(
      RRect.fromLTRBR(208, 50, 214, 60, const Radius.circular(1.5)),
      fill,
    );

    // Body and grip.
    canvas.drawRRect(
      RRect.fromLTRBR(12, 38, 210, 128, const Radius.circular(9)),
      fill..color = LabColors.bodyDark,
    );
    canvas.drawRRect(
      RRect.fromLTRBR(12, 31, 62, 128, const Radius.circular(12)),
      fill..color = LabColors.bodyDeep,
    );

    final line = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = LabColors.bodyEdge
      ..strokeWidth = 1;

    // Grip texture and top edge.
    for (var x = 22.0; x <= 50; x += 7) {
      canvas.drawLine(Offset(x, 50), Offset(x, 116), line);
    }
    canvas.drawLine(const Offset(64, 39), const Offset(203, 39), line);

    // Top controls: shutter release, control dial, hot shoe.
    fill.color = LabColors.bodyEdge;
    canvas.drawRRect(
      RRect.fromLTRBR(25, 25, 45, 32, const Radius.circular(2.5)),
      fill,
    );
    canvas.drawRRect(
      RRect.fromLTRBR(70, 31, 94, 38.5, const Radius.circular(2)),
      fill,
    );
    final knurl = Paint()
      ..color = LabColors.bodyDeep
      ..strokeWidth = 1;
    for (var x = 73.0; x < 92; x += 3) {
      canvas.drawLine(Offset(x, 32.5), Offset(x, 37.5), knurl);
    }
    canvas.drawRRect(
      RRect.fromLTRBR(122, 33, 154, 38.5, const Radius.circular(1)),
      fill,
    );
    canvas.drawLine(const Offset(126, 35.5), const Offset(150, 35.5), knurl);

    // AF assist lamp and lens release button.
    canvas.drawCircle(
      const Offset(72, 52),
      3.4,
      fill..color = const Color(0xFF3A3B42),
    );
    canvas.drawCircle(
      const Offset(86, 106),
      4,
      fill..color = LabColors.bodyEdge,
    );

    // Mount and lens.
    canvas.drawCircle(_lens, 42, fill..color = LabColors.metal);
    canvas.drawCircle(_lens, 39, fill..color = const Color(0xFF232428));
    final rib = Paint()
      ..isAntiAlias = true
      ..color = LabColors.bodyEdge
      ..strokeWidth = 1.2;
    for (var i = 0; i < 56; i++) {
      final a = i * 2 * math.pi / 56;
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(_lens + d * 32, _lens + d * 37.5, rib);
    }
    canvas.drawCircle(_lens, 30, fill..color = const Color(0xFF17181B));
    canvas.drawCircle(_lens, 22, fill..color = const Color(0xFF0C0D10));
    canvas.drawCircle(
      _lens,
      22,
      line
        ..color = const Color(0xFF30323A)
        ..strokeWidth = 1.2,
    );

    // Flat reflections on the front element.
    final glint = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.4
      ..color = const Color(0xFF3B414F);
    canvas.drawArc(
      Rect.fromCircle(center: _lens, radius: 16),
      math.pi * 1.08,
      math.pi * 0.36,
      false,
      glint,
    );
    canvas.drawCircle(
      _lens + const Offset(7, 8),
      2.2,
      fill..color = const Color(0xFF555C6A),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MirrorlessPainter old) =>
      old.showDisc != showDisc;
}

/// Six-blade aperture mark, used for the editor's central button.
class ApertureIcon extends StatelessWidget {
  const ApertureIcon({
    super.key,
    this.size = 22,
    this.color = LabColors.ink,
    this.strokeWidth = 1.6,
  });

  final double size;
  final Color color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _AperturePainter(color: color, strokeWidth: strokeWidth),
      ),
    );
  }
}

class _AperturePainter extends CustomPainter {
  const _AperturePainter({required this.color, required this.strokeWidth});

  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = strokeWidth
      ..color = color;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - strokeWidth / 2;
    final inner = r * 0.42;
    canvas.drawCircle(c, r, paint);

    final verts = List<Offset>.generate(6, (i) {
      final a = math.pi / 12 + i * math.pi / 3;
      return c + Offset(math.cos(a), math.sin(a)) * inner;
    });
    for (var i = 0; i < 6; i++) {
      final a = verts[i];
      final b = verts[(i + 1) % 6];
      final d = b - a;
      // Extend the hexagon edge from a through b until it meets the rim.
      final f = a - c;
      final qa = d.dx * d.dx + d.dy * d.dy;
      final qb = 2 * (f.dx * d.dx + f.dy * d.dy);
      final qc = f.dx * f.dx + f.dy * f.dy - r * r;
      final t = (-qb + math.sqrt(qb * qb - 4 * qa * qc)) / (2 * qa);
      canvas.drawLine(a, a + d * t, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _AperturePainter old) =>
      old.color != color || old.strokeWidth != strokeWidth;
}
