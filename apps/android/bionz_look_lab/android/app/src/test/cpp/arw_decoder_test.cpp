// Host test of the ARW decoder's colour, run by ./gradlew :app:testDebugUnitTest
// (task arwDecoderHostTest). It builds small synthetic compressed ARWs laid out
// like an ILCE-6400 file (same raw tags and values) and checks both decode paths
// (editor proxy and export): two flat greys come back grey at the expected
// level, and sharp grey edges and thin lines come back without false colour.
#include "../../main/cpp/arw_decoder.cpp"

#include <cstdio>

namespace {

// Raw SubIFD values of an ILCE-6400 compressed ARW.
constexpr uint16_t kToneCurve[4] = {8000, 10400, 12900, 14100};
constexpr int16_t kWbRggb[4] = {2628, 1024, 1024, 1808}; // R, G1, G2, B
constexpr uint16_t kBlack = 512;
constexpr uint16_t kWhite = 16383;
constexpr int kW = 1600; // smallest frame the decoder accepts
constexpr int kH = 1000;

// Sony's tone curve as dcraw builds it from tag 0x7010, in 14-bit units.
std::vector<uint32_t> sony_curve() {
    uint32_t sc[6] = {0, 0, 0, 0, 0, 4095};
    for (int c = 0; c < 4; ++c) sc[c + 1] = (kToneCurve[c] >> 2) & 0xfff;
    std::vector<uint32_t> curve(4096);
    for (uint32_t i = 0; i < 4096; ++i) curve[i] = i;
    for (int i = 0; i < 5; ++i)
        for (uint32_t j = sc[i] + 1; j <= sc[i + 1]; ++j) curve[j] = curve[j - 1] + (1u << i);
    return curve;
}

// The 11-bit compressed value whose curve output is nearest to a 14-bit level.
uint16_t encode_level(const std::vector<uint32_t>& curve, double level) {
    uint16_t best = 0;
    for (uint16_t p = 0; p < 2048; ++p)
        if (std::abs(curve[p << 1] - level) < std::abs(curve[best << 1] - level)) best = p;
    return best;
}

void put16(std::vector<uint8_t>& b, size_t at, uint16_t v) {
    b[at] = v & 0xff;
    b[at + 1] = v >> 8;
}
void put32(std::vector<uint8_t>& b, size_t at, uint32_t v) {
    for (int i = 0; i < 4; ++i) b[at + i] = (v >> (8 * i)) & 0xff;
}

struct Entry {
    uint16_t tag, type;
    uint32_t count, value;
};

void write_ifd(std::vector<uint8_t>& b, size_t at, const std::vector<Entry>& entries) {
    put16(b, at, static_cast<uint16_t>(entries.size()));
    for (size_t i = 0; i < entries.size(); ++i) {
        size_t e = at + 2 + i * 12;
        put16(b, e, entries[i].tag);
        put16(b, e + 2, entries[i].type);
        put32(b, e + 4, entries[i].count);
        put32(b, e + 8, entries[i].value);
    }
    put32(b, at + 2 + entries.size() * 12, 0);
}

// One ARW2 block: 16 same-colour pixels (every other column), coded as the
// decoder reads them: 11-bit max and min, their indices, then 7-bit deltas.
void put_block(std::vector<uint8_t>& b, size_t at, const uint16_t pix[16]) {
    int imax = 0, imin = 0;
    for (int i = 1; i < 16; ++i) {
        if (pix[i] > pix[imax]) imax = i;
        if (pix[i] < pix[imin]) imin = i;
    }
    if (imax == imin) imin = (imax + 1) % 16; // flat block
    const int vmax = pix[imax], vmin = pix[imin];
    int sh = 0;
    while (sh < 4 && (0x80 << sh) <= vmax - vmin) ++sh;
    put32(b, at, vmax | (vmin << 11) | (imax << 22) | (imin << 26));
    int bit = 30;
    for (int i = 0; i < 16; ++i) {
        if (i == imax || i == imin) continue;
        const int delta = std::min(0x7f, (pix[i] - vmin) >> sh);
        for (int k = 0; k < 7; ++k, ++bit) {
            if (delta & (1 << k)) b[at + (bit >> 3)] |= static_cast<uint8_t>(1 << (bit & 7));
        }
    }
}

// A frame whose grey level (linear, a fraction of white after As Shot white
// balance) depends only on the sensor column. Returns the file bytes.
template <typename LevelAt>
std::vector<uint8_t> synthetic_arw(LevelAt level_at) {
    const std::vector<uint32_t> curve = sony_curve();
    const double span = kWhite - kBlack;
    const double g_avg = 0.5 * (kWbRggb[1] + kWbRggb[2]);
    // 11-bit code of each CFA colour (R, G1, G2, B) at each column.
    std::vector<uint16_t> code[4];
    for (int c = 0; c < 4; ++c) {
        code[c].resize(kW);
        for (int x = 0; x < kW; ++x) {
            code[c][x] = encode_level(curve, kBlack + level_at(x) * span * g_avg / kWbRggb[c]);
        }
    }

    const size_t ifd0 = 8, raw_ifd = 64, tags = 512, strip = 1024;
    std::vector<uint8_t> b(strip + static_cast<size_t>(kW) * kH, 0);
    b[0] = 'I';
    b[1] = 'I';
    put16(b, 2, 42);
    put32(b, 4, ifd0);
    write_ifd(b, ifd0, {{0x014A, 4, 1, static_cast<uint32_t>(raw_ifd)}});
    for (int c = 0; c < 4; ++c) {
        put16(b, tags + c * 2, kToneCurve[c]);
        put16(b, tags + 8 + c * 2, kBlack);
        put16(b, tags + 16 + c * 2, static_cast<uint16_t>(kWbRggb[c]));
    }
    write_ifd(b, raw_ifd,
              {{0x0100, 3, 1, kW},
               {0x0101, 3, 1, kH},
               {0x0102, 3, 1, 14},
               {0x0103, 3, 1, 32767},
               {0x0111, 4, 1, static_cast<uint32_t>(strip)},
               {0x0116, 3, 1, kH},
               {0x0117, 4, 1, static_cast<uint32_t>(kW) * kH},
               {0x7010, 3, 4, static_cast<uint32_t>(tags)},
               {0x7310, 3, 4, static_cast<uint32_t>(tags + 8)},
               {0x7313, 8, 4, static_cast<uint32_t>(tags + 16)},
               {0xC61D, 3, 1, kWhite}});
    // Rows: a block of 16 even columns then one of 16 odd columns, per 32 pixels.
    for (int y = 0; y < kH; ++y) {
        const int row = (y & 1) ? 2 : 0; // R row: R, G1. B row: G2, B
        for (int x = 0; x < kW; x += 32) {
            for (int odd = 0; odd < 2; ++odd) {
                uint16_t pix[16];
                for (int i = 0; i < 16; ++i) pix[i] = code[row + odd][x + odd + 2 * i];
                put_block(b, strip + static_cast<size_t>(y) * kW + x + odd * 16, pix);
            }
        }
    }
    return b;
}

int failures = 0;

// Mean RGB of the central part of one half of the image.
void check_half(const char* label, const LinearRgbImage& img, bool right_half, double want) {
    double sum[3] = {0, 0, 0};
    int n = 0;
    const int x0 = right_half ? img.width * 5 / 8 : img.width / 8;
    for (int y = img.height / 4; y < img.height * 3 / 4; ++y)
        for (int x = x0; x < x0 + img.width / 4; ++x, ++n)
            for (int c = 0; c < 3; ++c) sum[c] += img.rgb[(static_cast<size_t>(y) * img.width + x) * 3 + c];
    double r = sum[0] / n, g = sum[1] / n, b = sum[2] / n;
    bool ok = std::abs(r / want - 1) < 0.03 && std::abs(g / want - 1) < 0.03 &&
              std::abs(b / want - 1) < 0.03;
    std::printf("%s %s: R %.4f G %.4f B %.4f, want %.4f each\n", ok ? "PASS" : "FAIL", label, r, g, b,
                want);
    if (!ok) ++failures;
}

// Fraction of a pixel lit by the band [a, b), softened over about two sensor
// pixels as a lens with an optical low-pass filter does.
double soft_cover(int x, double a, double b) {
    int lit = 0;
    for (int k = 0; k < 16; ++k) {
        const double t = x - 1.0 + (k + 0.5) / 8.0;
        lit += (t >= a && t < b) ? 1 : 0;
    }
    return lit / 16.0;
}

int srgb8(float v) {
    v = std::clamp(v, 0.0f, 1.0f);
    return static_cast<int>(std::lround(
        255 * (v <= 0.0031308f ? 12.92f * v : 1.055f * std::pow(v, 1 / 2.4f) - 0.055f)));
}

// Largest colour spread on screen (max - min of the 8-bit sRGB values).
void check_no_false_colour(const char* label, const LinearRgbImage& img, int limit) {
    int worst = 0;
    for (int y = img.height / 4; y < img.height * 3 / 4; ++y) {
        for (int x = 2; x < img.width - 2; ++x) {
            const float* p = &img.rgb[(static_cast<size_t>(y) * img.width + x) * 3];
            const int r = srgb8(p[0]), g = srgb8(p[1]), b = srgb8(p[2]);
            worst = std::max(worst, std::max({r, g, b}) - std::min({r, g, b}));
        }
    }
    bool ok = worst <= limit;
    std::printf("%s %s: worst colour spread %d of 255, limit %d\n", ok ? "PASS" : "FAIL", label, worst, limit);
    if (!ok) ++failures;
}

} // namespace

int main() {
    const double mid = 0.063, bright = 0.567; // a mid grey, and one high on the tone curve
    std::vector<uint8_t> arw = synthetic_arw([&](int x) { return x < kW / 2 ? mid : bright; });

    LinearRgbImage proxy;
    if (!decode_arw_to_linear(arw.data(), arw.size(), 1600, true, proxy)) {
        std::printf("FAIL editor proxy: decode failed\n");
        return 1;
    }
    check_half("editor proxy, mid grey", proxy, false, mid);
    check_half("editor proxy, bright grey", proxy, true, bright);

    LinearRgbImage full;
    if (!decode_arw_to_linear(arw.data(), arw.size(), 3000, false, full)) {
        std::printf("FAIL export: decode failed\n");
        return 1;
    }
    check_half("export, mid grey", full, false, mid);
    check_half("export, bright grey", full, true, bright);

    // Grey text on a dark screen: a bright band and three thin lines (1.5 pixels),
    // starting inside or on the edge of a 2x2 Bayer cell, all neutral grey.
    std::vector<uint8_t> edges = synthetic_arw([](int x) {
        const double lit = soft_cover(x, 801.0, 1200.0) + soft_cover(x, 1301.0, 1302.5) +
                           soft_cover(x, 1400.0, 1401.5) + soft_cover(x, 1500.5, 1502.0);
        return 0.004 + (0.6 - 0.004) * std::min(1.0, lit);
    });
    LinearRgbImage edge_proxy, edge_full;
    if (!decode_arw_to_linear(edges.data(), edges.size(), 1600, true, edge_proxy) ||
        !decode_arw_to_linear(edges.data(), edges.size(), 3000, false, edge_full)) {
        std::printf("FAIL edges: decode failed\n");
        return 1;
    }
    check_no_false_colour("editor proxy, grey edges and thin lines", edge_proxy, 24);
    check_no_false_colour("export, grey edges and thin lines", edge_full, 90);

    std::printf("%s\n", failures == 0 ? "arw_decoder_test: all passed" : "arw_decoder_test: FAILED");
    return failures == 0 ? 0 : 1;
}
