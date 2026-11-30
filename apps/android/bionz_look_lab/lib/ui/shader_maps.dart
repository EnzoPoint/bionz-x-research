import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

/// Two small maps of the editor photo for `shaders/spektrafilm_raw.frag`,
/// built once per photo at a quarter of its size, RGBA8 stored Log2 like a
/// RAW texture, and sampled with bilinear filtering:
///
/// - [glow]: the light above the halation threshold, soft-kneed, averaged and
///   blurred, at three thresholds (`threshold` x 2.5, x 1, / 2.5 in R, G, B)
///   so the shader can follow exposure. Halation then spreads smoothly around
///   a bright area, where sampling the photo at eight fixed offsets copied
///   every bright line (text on a screen) as orange dots.
/// - [mean]: the local mean colour, for Structure, for the same reason.
class ShaderMaps {
  const ShaderMaps({
    required this.glow,
    required this.mean,
    required this.width,
    required this.height,
  });

  final Uint8List glow;
  final Uint8List mean;
  final int width;
  final int height;

  /// Photo pixels per map pixel, along each side.
  static const int cell = 4;

  /// Halation threshold on luminance (0.35 R + 0.55 G + 0.10 B), as in the
  /// shader and SpektraFilmEngine.
  static const double threshold = 0.62;

  /// Ratio between two neighbouring thresholds of [glow].
  static const double levelStep = 2.5;

  /// Half-width of the soft knee around a threshold.
  static const double knee = 0.08;

  /// [build] on another isolate, so the editor stays responsive. A static
  /// method: the closure sent over holds only these arguments.
  static Future<ShaderMaps> buildInBackground(
    Uint8List rgba,
    int width,
    int height, {
    required bool isLog2,
  }) => Isolate.run(() => build(rgba, width, height, isLog2: isLog2));

  /// [rgba] is the editor texture: Log2 for a RAW ([isLog2]), sRGB otherwise.
  static ShaderMaps build(
    Uint8List rgba,
    int width,
    int height, {
    required bool isLog2,
  }) {
    final toLinear = Float64List(256);
    for (var i = 0; i < 256; i++) {
      final c = i / 255.0;
      toLinear[i] = isLog2 ? _log2Decode(c) : _srgbDecode(c);
    }
    final gw = (width + cell - 1) ~/ cell;
    final gh = (height + cell - 1) ~/ cell;
    final n = gw * gh;
    final high = Float64List(n), mid = Float64List(n), low = Float64List(n);
    final meanR = Float64List(n),
        meanG = Float64List(n),
        meanB = Float64List(n);
    final count = Int32List(n);
    const tauHigh = threshold * levelStep;
    const tauLow = threshold / levelStep;
    for (var y = 0; y < height; y++) {
      final rowCell = (y ~/ cell) * gw;
      var i = y * width * 4;
      for (var x = 0; x < width; x++, i += 4) {
        final r = toLinear[rgba[i]];
        final g = toLinear[rgba[i + 1]];
        final b = toLinear[rgba[i + 2]];
        final c = rowCell + x ~/ cell;
        final l = 0.35 * r + 0.55 * g + 0.10 * b;
        high[c] += softKnee(l - tauHigh);
        mid[c] += softKnee(l - threshold);
        low[c] += softKnee(l - tauLow);
        meanR[c] += r;
        meanG[c] += g;
        meanB[c] += b;
        count[c]++;
      }
    }
    for (final plane in [high, mid, low, meanR, meanG, meanB]) {
      for (var c = 0; c < n; c++) {
        plane[c] /= math.max(1, count[c]);
      }
    }
    for (final plane in [high, mid, low]) {
      for (var pass = 0; pass < 2; pass++) {
        _blur(plane, gw, gh, const [1 / 16, 4 / 16, 6 / 16, 4 / 16, 1 / 16]);
      }
    }
    for (final plane in [meanR, meanG, meanB]) {
      _blur(plane, gw, gh, const [1 / 4, 2 / 4, 1 / 4]);
    }
    return ShaderMaps(
      glow: _pack(high, mid, low),
      mean: _pack(meanR, meanG, meanB),
      width: gw,
      height: gh,
    );
  }

  /// `max(0, d)` with its corner rounded over [-knee, knee].
  static double softKnee(double d) {
    if (d <= -knee) return 0;
    if (d >= knee) return d;
    return (d + knee) * (d + knee) / (4 * knee);
  }

  /// The shader's Log2 code (0..1) to linear light, and back to a byte.
  static double _log2Decode(double c) =>
      math.max(0.0, (math.pow(2.0, c * 8.0) - 1.0) / 16.0);

  static int log2Encode(double linear) {
    final v = math.log(math.max(linear, 0.0) * 16.0 + 1.0) / math.ln2 / 8.0;
    return (v.clamp(0.0, 1.0) * 255.0 + 0.5).toInt();
  }

  static double _srgbDecode(double c) =>
      c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

  static Uint8List _pack(Float64List r, Float64List g, Float64List b) {
    final out = Uint8List(r.length * 4);
    for (var c = 0, j = 0; c < r.length; c++, j += 4) {
      out[j] = log2Encode(r[c]);
      out[j + 1] = log2Encode(g[c]);
      out[j + 2] = log2Encode(b[c]);
      out[j + 3] = 255;
    }
    return out;
  }

  /// Separable blur with [kernel] (odd length), edges clamped, in place.
  static void _blur(Float64List a, int w, int h, List<double> kernel) {
    final half = kernel.length ~/ 2;
    final tmp = Float64List(a.length);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var s = 0.0;
        for (var k = 0; k < kernel.length; k++) {
          s += kernel[k] * a[y * w + (x + k - half).clamp(0, w - 1)];
        }
        tmp[y * w + x] = s;
      }
    }
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var s = 0.0;
        for (var k = 0; k < kernel.length; k++) {
          s += kernel[k] * tmp[(y + k - half).clamp(0, h - 1) * w + x];
        }
        a[y * w + x] = s;
      }
    }
  }
}
