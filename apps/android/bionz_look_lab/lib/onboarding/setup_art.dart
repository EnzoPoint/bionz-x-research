import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../ui/camera_art.dart';
import '../ui/lab_icons.dart';
import '../ui/local_assets.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';
import 'camera_catalog.dart';

/// Welcome picture: the camera on its orange disc, and three prints coming
/// out of it.
///
/// Real images only, never drawn ones: the prints show the user's own
/// latest photos when the app has some (setup opened again), else the
/// local-only film reference photos (assets/local/looks/), else the film
/// speed set like the number on a film box. The camera is the local-only
/// photo of the chosen body when bundled, else the flat painted body.
class WelcomeArt extends StatelessWidget {
  const WelcomeArt({super.key, required this.camera, this.photos = const []});

  final CameraModel camera;
  final List<Uint8List> photos;

  static const _stocks = [
    ('portra_400', 'Kodak Portra 400'),
    ('cinestill_800t', 'CineStill 800T'),
    ('gold_200', 'Kodak Gold 200'),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, c) {
        final w = math.min(c.maxWidth, 520.0);
        final h = w * 0.8;
        final pw = w * 0.27;
        Widget print(int i, double right, double bottom, double tilt) {
          final (stock, name) = _stocks[i];
          // The next print covers the right of this one: keep the number
          // in the part that shows.
          final cover = i < photos.length
              ? PhotoThumb(bytes: photos[i])
              : LocalAssetImage(
                  lookReferenceAsset(stock),
                  fallback: FilmCover(
                    label: filmSpeed(name),
                    labelWidth: i < _stocks.length - 1 ? 0.5 : 0.8,
                  ),
                );
          return Positioned(
            right: right,
            bottom: bottom,
            child: Transform.rotate(
              angle: tilt,
              child: PrintFrame(width: pw, child: cover),
            ),
          );
        }

        return Center(
          child: ExcludeSemantics(
            child: SizedBox(
              width: w,
              height: h,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: w * 0.05,
                    top: h * 0.06,
                    child: CameraArt(
                      width: w * 0.7,
                      asset: camera.localAsset,
                      prism: camera.prism,
                    ),
                  ),
                  print(0, w * 0.34, 0, -0.07),
                  print(1, w * 0.17, h * 0.035, 0.035),
                  print(2, w * 0.01, h * 0.1, 0.09),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A small print: white border, hairline edge, 4:5 picture.
class PrintFrame extends StatelessWidget {
  const PrintFrame({super.key, required this.width, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final border = math.max(3.0, width * 0.045);
    return Container(
      width: width,
      padding: EdgeInsets.all(border),
      decoration: BoxDecoration(
        color: LabColors.surface,
        border: Border.all(color: LabColors.line, width: 0.8),
      ),
      child: AspectRatio(aspectRatio: 4 / 5, child: child),
    );
  }
}

/// Cover without a photo: the film speed, set like the number on a box.
class FilmCover extends StatelessWidget {
  const FilmCover({super.key, required this.label, this.labelWidth = 1});

  final String label;

  /// Share of the width the number may take (less where another print
  /// overlaps this one).
  final double labelWidth;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: LabColors.sunken,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
        child: Align(
          alignment: Alignment.bottomLeft,
          child: FractionallySizedBox(
            widthFactor: labelWidth,
            alignment: Alignment.bottomLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomLeft,
              child: Text(
                label,
                maxLines: 1,
                style: LabType.product.copyWith(
                  fontSize: 34,
                  color: LabColors.tick,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The camera makes the Wi-Fi, the phone joins it: camera, a dashed link
/// with the network name, phone.
class WifiDiagram extends StatelessWidget {
  const WifiDiagram({super.key, required this.camera, required this.ssid});

  final CameraModel camera;
  final String ssid;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        height: 96,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            CameraArt(
              width: 104,
              showDisc: false,
              asset: camera.localAsset,
              prism: camera.prism,
            ),
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const SizedBox(
                    height: 2,
                    width: double.infinity,
                    child: CustomPaint(painter: _DashPainter()),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: LabColors.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: LabColors.line),
                        ),
                        alignment: Alignment.center,
                        child: const LabIcon(LabGlyph.wifi, size: 20),
                      ),
                      const SizedBox(height: Space.xxs),
                      Container(
                        color: LabColors.background,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          ssid,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LabType.code.copyWith(fontSize: 10.5),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(
              width: 44,
              height: 76,
              child: CustomPaint(painter: _PhonePainter()),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  const _DashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = LabColors.tick
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    for (var x = 8.0; x < size.width - 8; x += 7) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + 3, size.width), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DashPainter old) => false;
}

class _PhonePainter extends CustomPainter {
  const _PhonePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..color = LabColors.ink;
    final body = RRect.fromLTRBR(
      1,
      1,
      size.width - 1,
      size.height - 1,
      const Radius.circular(7),
    );
    canvas.drawRRect(body, Paint()..color = LabColors.surface);
    canvas.drawRRect(body, stroke);
    canvas.drawLine(
      Offset(size.width / 2 - 5, 6),
      Offset(size.width / 2 + 5, 6),
      stroke..strokeCap = StrokeCap.round,
    );
    // A received print on the screen.
    canvas.drawRect(
      Rect.fromLTWH(8, 14, size.width - 16, (size.width - 16) * 1.25),
      Paint()..color = LabColors.sunken,
    );
  }

  @override
  bool shouldRepaint(covariant _PhonePainter old) => false;
}
