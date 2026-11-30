// Host test of the ARW decoder's colour, run by ./gradlew :app:testDebugUnitTest
// (task arwDecoderHostTest). It builds a small synthetic compressed ARW laid out
// like an ILCE-6400 file (same raw tags and values), filled with two flat greys
// of known raw levels, and checks that both decode paths (editor proxy and
// export) give back grey at the expected level.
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

// One ARW2 block: 16 same-colour pixels (every other column) all at value v.
void put_flat_block(std::vector<uint8_t>& b, size_t at, uint16_t v) {
    put32(b, at, v | (static_cast<uint32_t>(v) << 11) | (1u << 26)); // max, min, imax 0, imin 1
}

// Left half grey at linear level `left`, right half at `right` (fractions of white,
// after As Shot white balance). Returns the file bytes.
std::vector<uint8_t> synthetic_arw(double left, double right) {
    const std::vector<uint32_t> curve = sony_curve();
    const double span = kWhite - kBlack;
    const double g_avg = 0.5 * (kWbRggb[1] + kWbRggb[2]);
    // Raw level of each CFA colour (R, G1, G2, B) for a grey at `lin`.
    auto raw_levels = [&](double lin, uint16_t out[4]) {
        for (int c = 0; c < 4; ++c)
            out[c] = encode_level(curve, kBlack + lin * span * g_avg / kWbRggb[c]);
    };
    uint16_t lv[2][4];
    raw_levels(left, lv[0]);
    raw_levels(right, lv[1]);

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
    // Rows: blocks of 16 even columns then 16 odd columns, 32 pixels per pair.
    for (int y = 0; y < kH; ++y) {
        for (int x = 0; x < kW; x += 32) {
            const uint16_t* l = lv[x < kW / 2 ? 0 : 1];
            const int even = (y & 1) ? 2 : 0; // R row: R, G1. B row: G2, B
            size_t at = strip + static_cast<size_t>(y) * kW + x;
            put_flat_block(b, at, l[even]);
            put_flat_block(b, at + 16, l[even + 1]);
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

} // namespace

int main() {
    const double mid = 0.063, bright = 0.567; // a mid grey, and one high on the tone curve
    std::vector<uint8_t> arw = synthetic_arw(mid, bright);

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

    std::printf("%s\n", failures == 0 ? "arw_decoder_test: all passed" : "arw_decoder_test: FAILED");
    return failures == 0 ? 0 : 1;
}
