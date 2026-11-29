import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'tokens.dart';

/// Optional camera photo. Not committed: see assets/local/README.md.
const String kCameraPhotoAsset = 'assets/local/a6400.png';

/// Optional reference photo for a film stock. Not committed.
String lookReferenceAsset(String stockId) => 'assets/local/looks/$stockId.jpg';

/// Shows a bundled image when it exists and [fallback] otherwise (or while
/// it loads). Small sources are never blown up: when the picture would be
/// enlarged more than 1.6x on screen, it is shown as a small print on a
/// blurred copy of itself instead of a pixelated crop.
class LocalAssetImage extends StatefulWidget {
  const LocalAssetImage(
    this.asset, {
    super.key,
    required this.fallback,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

  final String asset;
  final Widget fallback;
  final BoxFit fit;
  final Alignment alignment;

  @override
  State<LocalAssetImage> createState() => _LocalAssetImageState();
}

class _LocalAssetImageState extends State<LocalAssetImage> {
  ImageStream? _stream;
  ImageInfo? _info;
  late final ImageStreamListener _listener = ImageStreamListener(
    (info, _) {
      if (!mounted) return;
      setState(() {
        _info?.dispose();
        _info = info;
      });
    },
    onError: (_, _) {
      // Asset not bundled: keep the fallback, report nothing.
    },
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant LocalAssetImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset != widget.asset) {
      _info?.dispose();
      _info = null;
      _resolve();
    }
  }

  void _resolve() {
    final next = AssetImage(widget.asset)
        .resolve(createLocalImageConfiguration(context));
    if (next.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = next..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    if (info == null) return widget.fallback;
    final image = info.image;
    return LayoutBuilder(
      builder: (ctx, c) {
        final dpr = MediaQuery.devicePixelRatioOf(ctx);
        final w = c.hasBoundedWidth ? c.maxWidth : image.width / dpr;
        final h = c.hasBoundedHeight ? c.maxHeight : image.height / dpr;
        final coverScale =
            (w / image.width > h / image.height
                ? w / image.width
                : h / image.height) *
            dpr;
        final tooSmall = widget.fit == BoxFit.cover && coverScale > 1.6;
        if (!tooSmall) {
          return RawImage(
            image: image,
            fit: widget.fit,
            alignment: widget.alignment,
            filterQuality: FilterQuality.medium,
          );
        }
        return _SmallPrint(image: image, dpr: dpr);
      },
    );
  }
}

/// A low-resolution picture shown at most at 1.25x its pixel size, framed
/// like a small print over a soft, blurred fill of the same picture.
class _SmallPrint extends StatelessWidget {
  const _SmallPrint({required this.image, required this.dpr});

  final ui.Image image;
  final double dpr;

  @override
  Widget build(BuildContext context) {
    final maxW = image.width / dpr * 1.25;
    final maxH = image.height / dpr * 1.25;
    return Stack(
      fit: StackFit.expand,
      children: [
        ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: RawImage(image: image, fit: BoxFit.cover),
        ),
        const ColoredBox(color: Color(0x33FFFFFF)),
        Center(
          child: Padding(
            padding: const EdgeInsets.all(Space.sm),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxW, maxHeight: maxH),
              child: Container(
                padding: const EdgeInsets.all(3),
                color: LabColors.surface,
                child: RawImage(
                  image: image,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
