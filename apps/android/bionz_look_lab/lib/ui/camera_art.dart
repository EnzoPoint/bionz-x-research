import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'local_assets.dart';
import 'tokens.dart';

/// The connected camera on an orange disc, as in the approved mockup.
///
/// Shows the local-only photo [kCameraPhotoAsset] when it is bundled and a
/// flat painted mirrorless body otherwise (no gradients, no brand marks).
/// The box is 1.4:1; the camera is fitted inside it and centered, and the
/// disc sits behind its upper-left part and may overflow the box a little.
class CameraArt extends StatelessWidget {
  const CameraArt({
    super.key,
    required this.width,
    this.showDisc = true,
    this.asset = kCameraPhotoAsset,
    this.prism = false,
  });

  final double width;
  final bool showDisc;
  final String asset;

  /// Painted camera only: a viewfinder hump over the mount (a7-style body)
  /// instead of the flat a6000-series top.
  final bool prism;

  static const double aspect = 1.4;

  @override
  Widget build(BuildContext context) {
    final height = width / aspect;
    final disc = width * 0.56;
    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (showDisc)
              Positioned(
                left: -width * 0.04,
                top: -height * 0.06,
                child: Container(
                  width: disc,
                  height: disc,
                  decoration: const BoxDecoration(
                    color: LabColors.accent,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            Positioned.fill(
              child: LocalAssetImage(
                asset,
                fit: BoxFit.contain,
                fallback: CustomPaint(painter: _MirrorlessPainter(prism: prism)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MirrorlessPainter extends CustomPainter {
  const _MirrorlessPainter({this.prism = false});

  final bool prism;

  Offset get _lens => prism ? const Offset(124, 84) : const Offset(134, 84);

  @override
  void paint(Canvas canvas, Size size) {
    // 220 x 140 design box, fitted (contain) and centered in [size].
    final scale = math.min(size.width / 220, size.height / 140);
    canvas.save();
    canvas.translate(
      (size.width - 220 * scale) / 2,
      (size.height - 140 * scale) / 2,
    );
    canvas.scale(scale);
    final fill = Paint()..isAntiAlias = true;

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
    if (prism) {
      // Viewfinder hump centred over the mount, hot shoe on top of it.
      final x = _lens.dx;
      canvas.drawPath(
        Path()
          ..moveTo(x - 30, 39)
          ..lineTo(x - 19, 17)
          ..quadraticBezierTo(x - 18, 15, x - 15, 15)
          ..lineTo(x + 15, 15)
          ..quadraticBezierTo(x + 18, 15, x + 19, 17)
          ..lineTo(x + 30, 39)
          ..close(),
        fill..color = LabColors.bodyDark,
      );
      fill.color = LabColors.bodyEdge;
      canvas.drawRRect(
        RRect.fromLTRBR(x - 14, 10, x + 14, 15.5, const Radius.circular(1)),
        fill,
      );
      canvas.drawLine(Offset(x - 10, 12.5), Offset(x + 10, 12.5), knurl);
    } else {
      canvas.drawRRect(
        RRect.fromLTRBR(122, 33, 154, 38.5, const Radius.circular(1)),
        fill,
      );
      canvas.drawLine(const Offset(126, 35.5), const Offset(150, 35.5), knurl);
    }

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
  bool shouldRepaint(covariant _MirrorlessPainter old) => old.prism != prism;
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
