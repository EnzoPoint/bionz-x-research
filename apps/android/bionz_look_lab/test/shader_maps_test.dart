import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bionz_look_lab/ui/shader_maps.dart';
import 'package:flutter_test/flutter_test.dart';

/// An editor texture (Log2, as the RAW decoder writes it) of linear grey levels.
Uint8List log2Texture(int w, int h, double Function(int x, int y) level) {
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final v = ShaderMaps.log2Encode(level(x, y));
      final i = (y * w + x) * 4;
      out[i] = v;
      out[i + 1] = v;
      out[i + 2] = v;
      out[i + 3] = 255;
    }
  }
  return out;
}

double log2Decode(int byte) =>
    math.max(0.0, (math.pow(2.0, byte / 255.0 * 8.0) - 1.0) / 16.0);

/// Channel [c] of [map] sampled with bilinear filtering at photo pixel (px, py),
/// as the GPU does for the shader.
double sampleMap(ShaderMaps maps, Uint8List map, double px, double py, int c) {
  final u = (px + 0.5) / ShaderMaps.cell - 0.5;
  final v = (py + 0.5) / ShaderMaps.cell - 0.5;
  final x0 = u.floor(), y0 = v.floor();
  final fx = u - x0, fy = v - y0;
  double at(int x, int y) {
    x = x.clamp(0, maps.width - 1);
    y = y.clamp(0, maps.height - 1);
    return log2Decode(map[(y * maps.width + x) * 4 + c]);
  }

  return at(x0, y0) * (1 - fx) * (1 - fy) +
      at(x0 + 1, y0) * fx * (1 - fy) +
      at(x0, y0 + 1) * (1 - fx) * fy +
      at(x0 + 1, y0 + 1) * fx * fy;
}

void main() {
  test('a large bright area keeps the old halation level', () {
    // Inside a big highlight the old shader taps all saw the same value, so its
    // glow was max(0, L - 0.62): the maps must give the same there.
    const level = 0.9;
    final maps = ShaderMaps.build(
      log2Texture(64, 64, (x, y) => level),
      64,
      64,
      isLog2: true,
    );
    final mid = sampleMap(maps, maps.glow, 32, 32, 1);
    final low = sampleMap(maps, maps.glow, 32, 32, 2);
    final high = sampleMap(maps, maps.glow, 32, 32, 0);
    expect(mid, closeTo(level - 0.62, 0.01));
    expect(low, closeTo(level - 0.62 / 2.5, 0.01));
    expect(high, 0.0);
    expect(sampleMap(maps, maps.mean, 32, 32, 1), closeTo(level, 0.01));
  });

  test('a thin bright line gets a smooth glow, not copies of itself', () {
    // A 1-pixel bright line on a dark screen, like a stroke of text.
    const w = 96, h = 32, lineX = 48;
    final maps = ShaderMaps.build(
      log2Texture(w, h, (x, y) => x == lineX ? 1.0 : 0.004),
      w,
      h,
      isLog2: true,
    );
    // Glow at d pixels right (+) and left (-) of the line. The map has one
    // value per 4 pixels, so the peak may sit up to 2 pixels off the line.
    double glowAt(int d) =>
        sampleMap(maps, maps.glow, lineX + d.toDouble(), 16, 1);
    expect(glowAt(0), greaterThan(0.004));
    for (final side in [1, -1]) {
      for (var d = 3; d <= 20; d++) {
        // Never brighter further away: the old eight taps lit pixels 5 and 11
        // away and left the ones in between dark.
        expect(
          glowAt(side * d),
          lessThanOrEqualTo(glowAt(side * (d - 1)) + 1e-9),
          reason: 'at ${side * d} px',
        );
      }
    }
    final profile = [for (var d = 0; d <= 20; d++) glowAt(d)];
    expect(profile[20], lessThan(profile.first * 0.05));
    // The light is spread, not lost: the line's light above threshold, summed.
    var mapSum = 0.0;
    for (var c = 0; c < maps.width * maps.height; c++) {
      mapSum += log2Decode(maps.glow[c * 4 + 1]);
    }
    final lineSum = h * ShaderMaps.softKnee(1.0 - 0.62);
    expect(
      mapSum * ShaderMaps.cell * ShaderMaps.cell,
      closeTo(lineSum, lineSum * 0.1),
    );
  });

  test('an sRGB texture is linearised before the threshold', () {
    // JPEG sessions are sRGB: code 128 is 0.216 of white in linear light.
    final rgba = Uint8List(16 * 16 * 4)..fillRange(0, 16 * 16 * 4, 128);
    final maps = ShaderMaps.build(rgba, 16, 16, isLog2: false);
    expect(sampleMap(maps, maps.mean, 8, 8, 0), closeTo(0.216, 0.003));
    expect(sampleMap(maps, maps.glow, 8, 8, 1), 0.0);
  });

  test('building in the background gives the same maps', () async {
    final rgba = log2Texture(40, 24, (x, y) => (x * 7 + y * 3) % 11 / 8.0);
    final here = ShaderMaps.build(rgba, 40, 24, isLog2: true);
    final there = await ShaderMaps.buildInBackground(
      rgba,
      40,
      24,
      isLog2: true,
    );
    expect(there.glow, here.glow);
    expect(there.mean, here.mean);
    expect([there.width, there.height], [10, 6]);
  });

  test('the soft knee joins max(0, d) smoothly', () {
    const k = ShaderMaps.knee;
    expect(ShaderMaps.softKnee(-k), 0.0);
    expect(ShaderMaps.softKnee(k), closeTo(k, 1e-12));
    expect(ShaderMaps.softKnee(0), closeTo(k / 4, 1e-12));
    expect(ShaderMaps.softKnee(0.3), 0.3);
    expect(ShaderMaps.softKnee(-0.3), 0.0);
  });
}
