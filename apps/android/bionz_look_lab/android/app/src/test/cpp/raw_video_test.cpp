// Host test of the RAW video engine (raw_video.cpp), run by
// ./gradlew :app:testDebugUnitTest (task rawVideoHostTest), no phone needed.
//
// Always: synthetic clips built here (RAW1, RAWLOOP, RawLive layouts), a cRAW2
// vector made by chaine/craw2.py, develop, P010 and DNG checks.
// Optional, on real camera files kept out of git: pass
//   -DrawVideoSamples=<dir holding raw1-reel-S003/ and rawloop-reel/>
//   -DrawVideoRefs=<dir with the dumps of chaine/craw2.py and chaine/imgutil.py>
// to gradle (or set RAW_VIDEO_SAMPLES / RAW_VIDEO_REFS); missing ones are skipped.
#include "../../main/cpp/raw_video.cpp"

#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <map>
#include <set>
#include <unistd.h>

using namespace rawvideo;

namespace {

int g_fail = 0;

void check(bool ok, const char* what, const std::string& detail = std::string()) {
    std::printf("%s %s%s%s\n", ok ? "PASS" : "FAIL", what, detail.empty() ? "" : ": ", detail.c_str());
    if (!ok) ++g_fail;
}

std::string fmt(const char* f, double a, double b = 0, double c = 0) {
    char buf[256];
    std::snprintf(buf, sizeof buf, f, a, b, c);
    return buf;
}

void put32(std::vector<uint8_t>& b, size_t at, uint32_t v) {
    for (int i = 0; i < 4; ++i) b[at + i] = static_cast<uint8_t>(v >> (8 * i));
}
void put64(std::vector<uint8_t>& b, size_t at, uint64_t v) {
    put32(b, at, static_cast<uint32_t>(v));
    put32(b, at + 4, static_cast<uint32_t>(v >> 32));
}

void write_file(const std::string& path, const std::vector<uint8_t>& b) {
    FILE* f = std::fopen(path.c_str(), "wb");
    if (!f) return;
    std::fwrite(b.data(), 1, b.size(), f);
    std::fclose(f);
}

std::vector<uint8_t> read_all(const std::string& path) {
    std::vector<uint8_t> b;
    FILE* f = std::fopen(path.c_str(), "rb");
    if (!f) return b;
    std::fseek(f, 0, SEEK_END);
    long n = std::ftell(f);
    std::fseek(f, 0, SEEK_SET);
    if (n > 0) {
        b.resize(static_cast<size_t>(n));
        if (std::fread(b.data(), 1, b.size(), f) != b.size()) b.clear();
    }
    std::fclose(f);
    return b;
}

std::string make_tmp_dir(const char* tag) {
    std::string t = std::string("/tmp/raw_video_test_") + tag + "_XXXXXX";
    std::vector<char> buf(t.begin(), t.end());
    buf.push_back(0);
    char* d = mkdtemp(buf.data());
    return d ? std::string(d) : std::string("/tmp");
}

// 512-byte RAW1HDR1 header as the mods write it.
std::vector<uint8_t> raw1_header(uint32_t type, uint32_t line_bytes, uint32_t lines, uint32_t write_rc = 0) {
    std::vector<uint8_t> h(512, 0);
    put32(h, 0, 0x31574152u);
    put32(h, 4, 0x31524448u);
    put32(h, 8, 1);
    put32(h, 12, 512);
    put32(h, 16, type);
    put32(h, 20, line_bytes);
    put32(h, 24, lines);
    put32(h, 28, line_bytes * lines);
    put32(h, 32, line_bytes * lines);
    put32(h, 76, 2);
    put32(h, 96, write_rc);
    std::memcpy(&h[192], "ILCE-6400 test build", 20);
    std::memcpy(&h[224], "SYNTHETIC", 9);
    return h;
}

// Synthetic scene in 11-bit codes. Each cRAW2 block (16 same-colour codes of a
// 32-code slice) spans less than 128, so it survives encoding exactly.
std::vector<uint16_t> scene_codes(int w, int h, int seed) {
    std::vector<uint16_t> c(static_cast<size_t>(w) * h);
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x)
            c[static_cast<size_t>(y) * w + x] = static_cast<uint16_t>(
                300 + (((x / 32) * 37 + y * 3 + seed * 11) % 400) + (x % 32) * 3 + ((x & 1) ^ (y & 1)) * 120);
    return c;
}

// ---- cRAW2 against chaine/craw2.py ----

void test_craw2_vector() {
    // Made by chaine/craw2.py encode_codes / decode_codes on a 64-code row.
    const uint16_t codes[64] = {443, 1374, 1405, 1075, 1106, 2047, 807, 1738, 508, 1439, 1470, 1140, 1171, 841, 872, 1803,
                                573, 1504, 1535, 1205, 1236, 906, 937, 1868, 638, 1569, 339, 1270, 1301, 971, 1002, 1933,
                                703, 1634, 404, 1335, 1366, 1036, 1067, 1998, 0, 1699, 469, 1400, 1431, 1101, 1132, 802,
                                833, 1764, 534, 1465, 1496, 1166, 1197, 867, 898, 1829, 599, 1530, 300, 1231, 1262, 932};
    const uint8_t bytes[64] = {
        0xff, 0x9d, 0x4a, 0xf6, 0x61, 0x08, 0xeb, 0x2c, 0x8e, 0xb4, 0xd0, 0x03, 0x57, 0x9a, 0xf0, 0x52,
        0xff, 0x4f, 0x9a, 0x58, 0xe8, 0x81, 0x2b, 0x4d, 0x78, 0xa9, 0x0b, 0x01, 0xe8, 0xda, 0x20, 0x88,
        0xd8, 0x05, 0x80, 0x12, 0x2b, 0x53, 0x1d, 0x76, 0xb2, 0x47, 0x5a, 0x68, 0x89, 0x2b, 0x4d, 0x9e,
        0xce, 0x17, 0xd9, 0x1c, 0x2d, 0xf4, 0xc0, 0x95, 0x26, 0xbc, 0xd4, 0x85, 0x00, 0x74, 0x6d, 0x10};
    const uint16_t decoded[64] = {451, 1369, 1411, 1081, 1107, 2047, 803, 1737, 515, 1433, 1475, 1145, 1171, 841, 867, 1801,
                                  579, 1497, 1535, 1209, 1235, 905, 931, 1865, 643, 1577, 339, 1273, 1299, 969, 995, 1929,
                                  704, 1634, 400, 1330, 1360, 1042, 1072, 1998, 0, 1698, 464, 1394, 1424, 1106, 1136, 802,
                                  832, 1762, 528, 1458, 1496, 1170, 1200, 866, 896, 1826, 592, 1538, 304, 1234, 1264, 930};
    uint8_t enc[64];
    craw2_encode_rows(codes, 64, 1, enc);
    check(std::memcmp(enc, bytes, 64) == 0, "cRAW2 encoder gives craw2.py's bytes");
    uint16_t dec[64];
    craw2_decode_rows(bytes, 64, 64, 1, dec);
    check(std::memcmp(dec, decoded, sizeof dec) == 0, "cRAW2 decoder gives craw2.py's codes");

    // Narrow blocks (range < 128) round-trip exactly.
    std::vector<uint16_t> flat = scene_codes(2016, 4, 1);
    for (auto& v : flat) v = static_cast<uint16_t>(700 + (v % 100));
    std::vector<uint8_t> b(flat.size());
    craw2_encode_rows(flat.data(), 2016, 4, b.data());
    std::vector<uint16_t> back(flat.size());
    craw2_decode_rows(b.data(), 2016, 2016, 4, back.data());
    check(back == flat, "cRAW2 narrow blocks round-trip exactly");

    const uint16_t tag[4] = {8000, 10400, 12900, 14100};
    auto c = sony_curve(tag);
    // chaine/craw2.py sony_curve(): 0, 1, 2000, 2002, 3200, 3204, 5700, 5708, 8100, 8116, then 16383 clamp.
    bool ok = c[0] == 0 && c[1] == 1 && c[2000] == 2000 && c[2001] == 2002 && c[2600] == 3200 &&
              c[2601] == 3204 && c[3225] == 5700 && c[3226] == 5708 && c[3525] == 8100 && c[3526] == 8116 &&
              c[4094] == 16383;
    check(ok, "Sony curve 0x7010 matches craw2.py");
}

// ---- synthetic clips ----

void test_rawloop_synthetic() {
    const int w = 64, h = 32;
    std::string dir = make_tmp_dir("rawloop");
    write_file(dir + "/CLIP.HDR", raw1_header(2, w, h));
    std::vector<std::vector<uint16_t>> scenes;
    for (int i = 0; i < 4; ++i) {
        scenes.push_back(scene_codes(w, h, i));
        std::vector<uint8_t> b(static_cast<size_t>(w) * h);
        craw2_encode_rows(scenes.back().data(), w, h, b.data());
        b.resize(b.size() + 512, 0);  // files are padded to the card cluster
        char name[32];
        std::snprintf(name, sizeof name, "/v%03d.bin", i);  // FAT names in any case
        if (i == 1) b.resize(100);  // a short file in the middle: lost
        write_file(dir + name, b);
    }
    write_file(dir + "/V004.BIN", {});
    std::string csv =
        "# RAWLOOP index ; code_fin=10 vues=5 type=2 octets_ligne=64 lignes=32\n"
        "vue,t_demande,t_resa,t_trame,t_ecrit_fin,t_libere,ecrit_rc,vidage_rc,entree_idx,entree_w8,w0_lignes_m1\n"
        "0,0,16,116,223,253,00000000,00000000,0,00020100,31\n"
        "1,253,270,363,460,477,00000000,00000000,0,00020100,31\n"
        "2,477,496,573,670,686,00000000,00000000,0,00020100,31\n"
        "3,686,706,790,873,893,00000000,00000000,0,00020100,31\n"
        "4,893,916,0,0,4157,00000000,00000000,0,00000000,0\n";
    std::vector<uint8_t> cb(csv.begin(), csv.end());
    cb.resize(1024, 0);
    write_file(dir + "/INDEX.CSV", cb);

    Clip clip;
    std::string err;
    bool ok = open_clip(dir, clip, err);
    check(ok, "RAWLOOP synthetic clip opens", err);
    if (!ok) return;
    check(clip.kind == ClipKind::kRawLoop && clip.packing == Packing::kCraw2 && clip.width == w && clip.height == h,
          "RAWLOOP geometry and packing read from CLIP.HDR");
    check(clip.frames.size() == 5 && clip.complete_frames() == 3,
          "RAWLOOP: 5 index rows, 3 whole frames", fmt("%g rows, %g whole", clip.frames.size(), clip.complete_frames()));
    check(clip.lost_frames == 1, "RAWLOOP: short middle frame counted lost, trailing stop frame not",
          fmt("%g lost", clip.lost_frames));
    check(clip.frames[2].t_us == 573000, "RAWLOOP frame time read from t_trame");
    Bayer f;
    ok = read_frame(clip, 2, f, err);
    check(ok && f.codes == scenes[2], "RAWLOOP frame 2 decodes to its codes", err);
    check(!read_frame(clip, 1, f, err), "RAWLOOP refuses the incomplete frame");
    Clip by_file;
    check(open_clip(dir + "/v000.bin", by_file, err) && by_file.frames.size() == 5, "RAWLOOP opens from a frame file");
}

void test_raw1_synthetic() {
    const int w = 64, h = 16;
    std::string dir = make_tmp_dir("raw1");
    write_file(dir + "/RAW1_007.HDR", raw1_header(0, w * 2, h));
    std::vector<uint8_t> b(static_cast<size_t>(w) * 2 * h);
    for (int i = 0; i < w * h; ++i) {
        uint16_t v = static_cast<uint16_t>((512 + (i % 3000)) & ~3);
        b[2 * i] = static_cast<uint8_t>(v);
        b[2 * i + 1] = static_cast<uint8_t>(v >> 8);
    }
    write_file(dir + "/RAW1_007.BIN", b);
    Clip clip;
    std::string err;
    bool ok = open_clip(dir + "/RAW1_007.HDR", clip, err);
    check(ok && clip.kind == ClipKind::kRaw1 && clip.packing == Packing::kRaw16 && clip.width == w &&
              clip.frames.size() == 1 && clip.frames[0].complete,
          "RAW1 16-bit shot opens from its .HDR", err);
    check(clip.build == "ILCE-6400 test build" && clip.name == "SYNTHETIC", "RAW1 build and mod name read");
    Bayer f;
    ok = ok && read_frame(clip, 0, f, err);
    check(ok && f.linear14[5] == ((512 + 5) & ~3), "RAW1 16-bit words read as 14-bit linear", err);
    write_file(dir + "/RAW1_008.HDR", raw1_header(0, w * 2, h, 0x80010003u));
    write_file(dir + "/RAW1_008.BIN", b);
    Clip bad;
    check(open_clip(dir + "/RAW1_008.BIN", bad, err) && !bad.frames[0].complete,
          "RAW1 shot with a write error is marked incomplete");
}

std::vector<uint8_t> rlf_file(uint32_t file_index, const std::vector<uint32_t>& seqs, int w, int h,
                              std::vector<std::vector<uint16_t>>& scenes) {
    const uint32_t frame_bytes = (static_cast<uint32_t>(w * h) + 511u) & ~511u;
    const uint32_t data_off = 4096;
    std::vector<uint8_t> f(data_off + frame_bytes * seqs.size(), 0);
    put32(f, 0, 0x31464c52u);
    put32(f, 4, 1);
    put32(f, 8, data_off);
    put32(f, 12, 3);
    put32(f, 16, file_index);
    put32(f, 20, static_cast<uint32_t>(seqs.size()));
    put32(f, 24, 0x8000u);
    put32(f, 28, w);
    put32(f, 32, w);
    put32(f, 36, h);
    put32(f, 40, frame_bytes);
    put32(f, 44, 32767);
    put32(f, 52, 512);
    put32(f, 56, 16383);
    put32(f, 60, 11);
    const uint32_t regs[4] = {0x0C8007D0u, 0x1FA41644u, 0x1C200FA0u, 0x2F2B2742u};  // register words, not a tag
    for (int k = 0; k < 4; ++k) put32(f, 64 + 4 * k, regs[k]);
    put32(f, 80, 24000);
    put32(f, 84, 1001);
    for (size_t i = 0; i < seqs.size(); ++i) {
        size_t e = 128 + 32 * i;
        put32(f, e, seqs[i]);
        put32(f, e + 4, (seqs[i] == 7) ? 2 : 0);
        put64(f, e + 8, 1000000ull + seqs[i] * 41708ull);
        put32(f, e + 16, data_off + frame_bytes * static_cast<uint32_t>(i));
        put32(f, e + 20, frame_bytes);
        scenes.push_back(scene_codes(w, h, static_cast<int>(seqs[i])));
        craw2_encode_rows(scenes.back().data(), w, h, &f[data_off + frame_bytes * i]);
    }
    put32(f, 4092, crc32_ieee(f.data(), 4092));
    return f;
}

void test_rawlive_synthetic() {
    const int w = 64, h = 32;
    std::string dir = make_tmp_dir("rawlive");
    std::vector<std::vector<uint16_t>> scenes;
    write_file(dir + "/F0000.RLF", rlf_file(0, {0, 1, 2}, w, h, scenes));
    write_file(dir + "/F0001.RLF", rlf_file(1, {3, 4, 7}, w, h, scenes));
    Clip clip;
    std::string err;
    bool ok = open_clip(dir, clip, err);
    check(ok, "RawLive synthetic clip opens", err);
    if (!ok) return;
    check(clip.frames.size() == 6 && clip.complete_frames() == 6 && clip.lost_frames == 2,
          "RawLive: 6 frames over 2 files, 2 lost before frame 7");
    check(clip.fps_num == 24000 && clip.fps_den == 1001 && clip.emulator == false,
          "RawLive cadence read from the header");
    check(!clip.curve_from_clip && clip.curve[0] == 8000, "RawLive register curve words fall back to tag 0x7010");
    check(clip.frames[0].t_us == 0 && clip.frames[5].t_us == 7 * 41708, "RawLive times start at the first frame");
    Bayer f;
    check(read_frame(clip, 5, f, err) && f.codes == scenes[5], "RawLive frame 7 decodes to its codes", err);

    // A damaged header page drops that file's frames.
    std::vector<uint8_t> broken = read_all(dir + "/F0001.RLF");
    broken[200] ^= 0xFF;
    write_file(dir + "/F0001.RLF", broken);
    Clip c2;
    check(open_clip(dir, c2, err) && c2.frames.size() == 3, "RawLive file with a bad header CRC is skipped");
    std::vector<uint8_t> newer = read_all(dir + "/F0000.RLF");
    put32(newer, 4, 2);
    write_file(dir + "/F0000.RLF", newer);
    Clip c3;
    check(!open_clip(dir, c3, err) && err.find("newer") != std::string::npos, "RawLive newer version refused", err);
}

// RawLive as the camera writes it since v4 (V49 clips): an "RLX1" extension at
// byte 3072, per-frame flags and a padded header zone holding data, one frame
// per file, and cells the sensor did not reach still holding the fill pattern.
void test_rawlive_extension_and_unwritten_cells() {
    const int w = 64, h = 32;
    std::string dir = make_tmp_dir("rawlive-v4");
    std::vector<std::vector<uint16_t>> scenes;
    std::vector<uint8_t> f = rlf_file(0, {1}, w, h, scenes);
    // Header zone padded to 8 KiB, padding not zero (the card cluster rule, V22).
    const uint32_t frame_bytes = rd32(&f[40]);
    std::vector<uint8_t> frame(f.begin() + 4096, f.begin() + 4096 + frame_bytes);
    f.resize(4096);
    f.resize(8192, 0xA5);
    f.insert(f.end(), frame.begin(), frame.end());
    put32(f, 8, 8192);
    put32(f, 128 + 16, 8192);
    put32(f, 128 + 28, 0x03);  // per-frame flags RL_SF_ENDFLAG | RL_SF_IDLE
    put32(f, 2304, 0x0D22D000);  // a390 table
    put32(f, 3072, 0x31584c52u);  // "RLX1"
    put32(f, 3072 + 4, 3640);
    put32(f, 3072 + 40, h - 1);   // lines_ok: last line not proven written
    // The last line and the first cell of line 0 were never written: fill pattern.
    auto fill = [&](size_t frame_off) {
        for (size_t k = 0; k < 32; k += 4) {
            uint32_t o = static_cast<uint32_t>(frame_off + k);
            put32(f, 8192 + frame_off + k, (o * 0x9E3779B1u) ^ 0x5E471E00u);
        }
    };
    for (int c = 0; c < w / 32; ++c) fill(static_cast<size_t>(h - 1) * w + 32 * c);
    fill(0);
    put32(f, 4092, crc32_ieee(f.data(), 4092));
    write_file(dir + "/F0000000.RLF", f);
    Clip clip;
    std::string err;
    bool ok = open_clip(dir, clip, err);
    check(ok && clip.frames.size() == 1 && clip.complete_frames() == 1 && clip.frames[0].offset == 8192,
          "RawLive v4 header (RLX1 extension, frame flags, padded zone) opens", err);
    if (!ok) return;
    Bayer b;
    ok = read_frame(clip, 0, b, err);
    check(ok && b.unwritten_cells == static_cast<uint32_t>(w / 32 + 1),
          "RawLive: cells still holding the fill pattern are found", fmt("%g cells", b.unwritten_cells));
    bool same = ok;
    for (int x = 0; same && x < w; ++x) {
        same = b.codes[static_cast<size_t>(h - 1) * w + x] == b.codes[static_cast<size_t>(h - 3) * w + x];
        if (x < 32) same = same && b.codes[x] == b.codes[static_cast<size_t>(2) * w + x];
    }
    for (int y = 1; same && y < h - 1; ++y)
        for (int x = 0; same && x < w; ++x)
            same = b.codes[static_cast<size_t>(y) * w + x] == scenes[0][static_cast<size_t>(y) * w + x];
    check(same, "RawLive: unwritten cells take the same-colour cell two lines away, real lines untouched");
}

void check_real_rawlive_frame(const Clip& clip, const Bayer& b, const char* label);

// A cropped real RawLive frame kept in the test resources (64 lines of the
// camera's C0016, header rewritten for the crop and its CRC recomputed).
void test_rawlive_real_fixture(const std::string& dir) {
    Clip clip;
    std::string err;
    bool ok = open_clip(dir, clip, err);
    check(ok && clip.kind == ClipKind::kRawLive && clip.packing == Packing::kCraw2 && clip.width == 2016 &&
              clip.height == 64 && clip.complete_frames() == 1 && clip.fps_num == 12000 && clip.fps_den == 1001 &&
              clip.black == 512.0f,
          "real RawLive crop: cRAW2 2016 wide, one whole frame, 12000/1001, black 512", err);
    Bayer b;
    if (!ok || !read_frame(clip, 0, b, err)) {
        check(false, "real RawLive crop: frame reads", err);
        return;
    }
    check_real_rawlive_frame(clip, b, "real RawLive crop");
}

// ---- develop ----

Clip flat_clip(int w, int h) {
    Clip c;
    c.kind = ClipKind::kRaw1;
    c.packing = Packing::kRaw16;
    c.width = w;
    c.height = h;
    c.line_bytes = w * 2;
    return c;
}

// A grey card under daylight: camera RGB proportional to 1 / daylight multipliers.
Bayer grey_card(int w, int h, float level) {
    const float wb[3] = {2.4609f, 1.0f, 1.5078f};
    Bayer b;
    b.width = w;
    b.height = h;
    b.linear14.resize(static_cast<size_t>(w) * h);
    b.codes.resize(b.linear14.size());
    for (int y = 0; y < h; ++y) {
        for (int x = 0; x < w; ++x) {
            int c = (y & 1) ? ((x & 1) ? 2 : 1) : ((x & 1) ? 1 : 0);
            float v = kBlack14 + level / wb[c] * (kWhite14 - kBlack14);
            uint16_t q = static_cast<uint16_t>(std::lround(v));
            b.linear14[static_cast<size_t>(y) * w + x] = q;
            b.codes[static_cast<size_t>(y) * w + x] = q;
        }
    }
    return b;
}

void test_develop() {
    const int w = 128, h = 72;
    Clip clip = flat_clip(w, h);
    for (Demosaic d : {Demosaic::kBilinear, Demosaic::kMalvar}) {
        DevelopParams p;
        p.demosaic = d;
        Bayer card = grey_card(w, h, 0.18f);
        std::vector<float> rgb;
        int ow, oh;
        bool ok = develop_linear(card, clip, p, nullptr, rgb, ow, oh);
        const float* c = &rgb[(static_cast<size_t>(h / 2) * w + w / 2) * 3];
        bool grey = ok && std::fabs(c[0] - 0.18f) < 0.002f && std::fabs(c[1] - 0.18f) < 0.002f &&
                    std::fabs(c[2] - 0.18f) < 0.002f;
        check(grey, d == Demosaic::kMalvar ? "Malvar: daylight grey card comes back neutral 0.18"
                                           : "bilinear: daylight grey card comes back neutral 0.18",
              fmt("%.4f %.4f %.4f", c[0], c[1], c[2]));
        // Corners use the mirrored border: still grey.
        const float* k = &rgb[0];
        check(std::fabs(k[0] - k[1]) < 0.003f && std::fabs(k[2] - k[1]) < 0.003f, "border photosites stay grey");
    }
    // Clipped highlights come out white, not pink.
    {
        DevelopParams p;
        Bayer sat = grey_card(w, h, 0.18f);
        for (auto& v : sat.linear14) v = 16383;
        std::vector<float> rgb;
        int ow, oh;
        develop_linear(sat, clip, p, nullptr, rgb, ow, oh);
        const float* c = &rgb[(static_cast<size_t>(h / 2) * w + w / 2) * 3];
        check(std::fabs(c[0] - 1) < 0.002f && std::fabs(c[1] - 1) < 0.002f && std::fabs(c[2] - 1) < 0.002f,
              "clipped photosites develop to white", fmt("%.4f %.4f %.4f", c[0], c[1], c[2]));
    }
    // Exposure, scale and curves.
    {
        DevelopParams p;
        p.exposure_ev = 1.0f;
        p.out_width = 96;
        p.out_height = 54;
        p.curve = ToneCurve::kRec709;
        std::vector<uint16_t> out;
        int ow, oh;
        bool ok = develop_rgb16(grey_card(w, h, 0.09f), clip, p, nullptr, out, ow, oh);
        const uint16_t* c = &out[(static_cast<size_t>(oh / 2) * ow + ow / 2) * 3];
        uint16_t want = static_cast<uint16_t>(std::lround(rec709_oetf(0.18f) * 65535));
        check(ok && ow == 96 && oh == 54 && std::abs(c[1] - want) < 200, "+1 EV, scaled, Rec.709 curve",
              fmt("got %g want %g", c[1], want));
        p.curve = ToneCurve::kLog;
        develop_rgb16(grey_card(w, h, 0.09f), clip, p, nullptr, out, ow, oh);
        c = &out[(static_cast<size_t>(oh / 2) * ow + ow / 2) * 3];
        want = static_cast<uint16_t>(std::lround(log_oetf(0.18f) * 65535));
        check(std::abs(c[1] - want) < 200, "log curve", fmt("got %g want %g", c[1], want));
    }
    // camera_to_rec709 keeps white at white for both matrices.
    for (float mix : {0.0f, 1.0f}) {
        float m[3][3];
        camera_to_rec709(mix, m);
        bool ok = true;
        for (int r = 0; r < 3; ++r) ok = ok && std::fabs(m[r][0] + m[r][1] + m[r][2] - 1.0f) < 1e-4f;
        check(ok, mix == 0 ? "D65 matrix rows sum to 1" : "illuminant A matrix rows sum to 1");
    }
}

void test_calibration() {
    const int w = 64, h = 64;
    std::vector<Bayer> darks;
    for (int k = 0; k < 4; ++k) {
        Bayer d;
        d.width = w;
        d.height = h;
        d.linear14.resize(static_cast<size_t>(w) * h);
        for (int i = 0; i < w * h; ++i) d.linear14[i] = static_cast<uint16_t>(512 + ((i * 13 + k * 7) % 9) - 4);
        d.linear14[20 * w + 30] = 3000;  // hot
        d.linear14[41 * w + 11] = 800;   // warm
        darks.push_back(d);
    }
    Calibration cal;
    check(build_dark_calibration(darks, cal), "dark calibration builds");
    size_t hot = std::count(cal.hot.begin(), cal.hot.end(), 1);
    check(hot == 2 && cal.hot[20 * w + 30] && cal.hot[41 * w + 11], "hot map holds exactly the 2 hot photosites",
          fmt("%g found", hot));
    Clip clip = flat_clip(w, h);
    Bayer frame = grey_card(w, h, 0.18f);
    frame.linear14[20 * w + 30] = 16000;
    DevelopParams p;
    p.demosaic = Demosaic::kBilinear;
    std::vector<float> rgb;
    int ow, oh;
    develop_linear(frame, clip, p, &cal, rgb, ow, oh);
    const float* c = &rgb[(static_cast<size_t>(20) * w + 30) * 3];
    check(std::fabs(c[1] - 0.18f) < 0.01f, "hot photosite replaced by its neighbours", fmt("G %.4f", c[1]));

    const int16_t params[11] = {0, 0, 200, 600, 1200, 2000, 3000, 4200, 5600, 7200, 9000};
    Calibration vig;
    build_vignette_gain(params, 11, w, h, 1.0f, vig);
    check(vig.vignette[static_cast<size_t>(h / 2) * w + w / 2] < vig.vignette[0] &&
              vig.vignette[static_cast<size_t>(h / 2) * w + w / 2] > 0.6f,
          "vignetting gain grows towards the corners");
}

void test_p010() {
    const int w = 4, h = 2;
    std::vector<uint16_t> rgb(w * h * 3);
    for (int x = 0; x < w; ++x) {
        uint16_t v = x < 2 ? 0 : 65535;
        for (int y = 0; y < h; ++y)
            for (int c = 0; c < 3; ++c) rgb[(y * w + x) * 3 + c] = v;
    }
    std::vector<uint8_t> out(w * h * 3);
    check(rgb16_to_p010(rgb.data(), w, h, out.data(), out.size()), "P010 conversion runs");
    auto word = [&](size_t i) { return static_cast<int>(out[2 * i] | (out[2 * i + 1] << 8)); };
    check(word(0) == (64 << 6) && word(3) == (940 << 6), "P010 black at 64, white at 940, high bits",
          fmt("%g %g", word(0) >> 6, word(3) >> 6));
    check(word(8) == (512 << 6) && word(9) == (512 << 6) && word(10) == (512 << 6), "P010 grey chroma at 512");
    check(!rgb16_to_p010(rgb.data(), 3, 2, out.data(), out.size()), "P010 refuses odd sizes");
}

// Minimal TIFF reader for the DNG checks.
struct Tiff {
    std::map<uint16_t, std::vector<uint32_t>> tags;
    bool parse(const std::vector<uint8_t>& b) {
        if (b.size() < 8 || b[0] != 'I' || b[1] != 'I') return false;
        uint32_t ifd = rd32(&b[4]);
        uint16_t n = static_cast<uint16_t>(b[ifd] | (b[ifd + 1] << 8));
        for (uint16_t i = 0; i < n; ++i) {
            const uint8_t* e = &b[ifd + 2 + 12 * i];
            uint16_t tag = static_cast<uint16_t>(e[0] | (e[1] << 8)), type = static_cast<uint16_t>(e[2] | (e[3] << 8));
            uint32_t count = rd32(e + 4);
            size_t sz = type == 3 ? 2 : (type == 4 ? 4 : (type == 5 || type == 10 ? 8 : 1));
            const uint8_t* v = sz * count <= 4 ? e + 8 : &b[rd32(e + 8)];
            std::vector<uint32_t> vals;
            for (uint32_t k = 0; k < count; ++k) {
                if (type == 3) vals.push_back(v[2 * k] | (v[2 * k + 1] << 8));
                else if (type == 4) vals.push_back(rd32(v + 4 * k));
                else if (type == 5 || type == 10) { vals.push_back(rd32(v + 8 * k)); vals.push_back(rd32(v + 8 * k + 4)); }
                else vals.push_back(v[k]);
            }
            tags[tag] = vals;
        }
        return true;
    }
};

std::vector<uint16_t> unpack12(const uint8_t* p, int w, int h) {
    std::vector<uint16_t> s(static_cast<size_t>(w) * h);
    const size_t row_bytes = (static_cast<size_t>(w) * 12 + 7) / 8;
    for (int y = 0; y < h; ++y) {
        const uint8_t* r = p + row_bytes * y;
        for (int x = 0; x + 1 < w; x += 2, r += 3) {
            s[static_cast<size_t>(y) * w + x] = static_cast<uint16_t>((r[0] << 4) | (r[1] >> 4));
            s[static_cast<size_t>(y) * w + x + 1] = static_cast<uint16_t>(((r[1] & 0xF) << 8) | r[2]);
        }
    }
    return s;
}

void check_dng(const Clip& clip, const Bayer& f, const char* label, int want_bits) {
    std::vector<uint8_t> dng;
    int bits = 0;
    std::string err;
    DngOptions opt;
    opt.frame_index = 24 * 61 + 5;
    bool ok = build_dng(clip, f, opt, dng, bits, err);
    Tiff t;
    ok = ok && t.parse(dng);
    std::string what = std::string(label) + ": DNG holds the exact camera numbers";
    if (!ok) {
        check(false, what.c_str(), err);
        return;
    }
    bool good = bits == want_bits && t.tags[258][0] == static_cast<uint32_t>(bits) && t.tags[262][0] == 32803 &&
                t.tags[256][0] == static_cast<uint32_t>(f.width) && t.tags[50714][0] == 512 &&
                t.tags[50717][0] == 16300 && t.tags[51044][0] == 24000 && t.tags[51044][1] == 1001;
    const uint8_t* px = &dng[t.tags[273][0]];
    std::vector<uint16_t> s;
    if (bits == 12) s = unpack12(px, f.width, f.height);
    else for (size_t i = 0; i < f.codes.size(); ++i) s.push_back(static_cast<uint16_t>(px[2 * i] | (px[2 * i + 1] << 8)));
    const auto& lin = t.tags[50712];
    for (size_t i = 0; good && i < s.size(); ++i) {
        uint32_t linear = lin.empty() ? s[i] : lin[std::min<size_t>(s[i], lin.size() - 1)];
        good = linear == std::min<uint32_t>(f.linear14[i], 16383) &&
               (clip.packing == Packing::kCraw2 ? s[i] == f.codes[i] : true);
    }
    const auto& tc = t.tags[51043];
    good = good && tc.size() == 8 && tc[0] == 0x05 && tc[1] == 0x01 && tc[2] == 0x01;  // 00:01:01:05
    check(good, what.c_str(), fmt("%g bits, %g bytes", bits, dng.size()));
}

void test_dng() {
    const int w = 64, h = 32;
    Clip c2;
    c2.packing = Packing::kCraw2;
    c2.width = w;
    c2.height = h;
    c2.line_bytes = w;
    std::vector<uint16_t> codes = scene_codes(w, h, 3);
    std::vector<uint8_t> enc(w * h);
    craw2_encode_rows(codes.data(), w, h, enc.data());
    Bayer f;
    std::string err;
    decode_frame(c2, enc.data(), enc.size(), f, err);
    check_dng(c2, f, "cRAW2", 12);
    Clip c0 = flat_clip(w, h);
    Bayer g = grey_card(w, h, 0.3f);
    for (auto& v : g.codes) v &= ~3;
    for (size_t i = 0; i < g.codes.size(); ++i) g.linear14[i] = g.codes[i];
    check_dng(c0, g, "16-bit, low bits zero", 12);
    g.codes[7] |= 1;
    g.linear14[7] = g.codes[7];
    check_dng(c0, g, "16-bit, low bits used", 16);
}

// ---- real camera files (optional) ----

std::string env_or_empty(const char* name) {
    const char* v = std::getenv(name);
    return v ? std::string(v) : std::string();
}

template <typename T>
std::vector<T> read_vec(const std::string& path) {
    std::vector<uint8_t> b = read_all(path);
    std::vector<T> v(b.size() / sizeof(T));
    if (!v.empty()) std::memcpy(v.data(), b.data(), v.size() * sizeof(T));
    return v;
}

double ms_since(std::chrono::steady_clock::time_point t0) {
    return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
}

// Bayer statistics of a real V49 RawLive frame: 11-bit cRAW2 codes, black at
// 512 in 14-bit units, nothing left unwritten, and an exact 12-bit DNG.
void check_real_rawlive_frame(const Clip& clip, const Bayer& b, const char* label) {
    const std::string l(label);
    uint16_t max_code = *std::max_element(b.codes.begin(), b.codes.end());
    std::vector<uint16_t> s(b.linear14);
    std::sort(s.begin(), s.end());
    uint16_t p01 = s[s.size() / 1000], p50 = s[s.size() / 2];
    check(max_code < 2048, (l + ": codes fit in 11 bits").c_str(), fmt("max %g", max_code));
    check(p01 >= 480 && p01 <= 520 && p50 >= 500 && p50 < 4096, (l + ": black near 512").c_str(),
          fmt("0.1th percentile %g, median %g", p01, p50));
    check(b.unwritten_cells == 0, (l + ": no cell left unwritten").c_str(), fmt("%g cells", b.unwritten_cells));
    double g1 = 0, g2 = 0;
    for (int y = 0; y + 1 < b.height; y += 2)
        for (int x = 0; x + 1 < b.width; x += 2) {
            g1 += b.linear14[static_cast<size_t>(y) * b.width + x + 1] - 512.0;
            g2 += b.linear14[static_cast<size_t>(y + 1) * b.width + x] - 512.0;
        }
    check(std::fabs(g1 / g2 - 1) < 0.05, (l + ": twin greens agree (RGGB)").c_str(), fmt("ratio %.4f", g1 / g2));
    check_dng(clip, b, label, 12);
}

void test_real_files(const std::string& root, const std::string& refs) {
    std::string err;
    // RAW1 S003: one 16-bit frame (2016 x 1134).
    Clip raw1;
    bool ok = open_clip(root + "/raw1-reel-S003/S003", raw1, err);
    check(ok && raw1.packing == Packing::kRaw16 && raw1.width == 2016 && raw1.height == 1134 &&
              raw1.complete_frames() == 1,
          "real RAW1 S003: 16-bit 2016x1134, one whole frame", err);
    Bayer f;
    if (ok && read_frame(raw1, 0, f, err)) {
        std::vector<uint16_t> s(f.linear14);
        std::nth_element(s.begin(), s.begin() + s.size() / 1000, s.end());
        uint16_t p01 = s[s.size() / 1000];
        bool low_zero = std::all_of(f.codes.begin(), f.codes.end(), [](uint16_t v) { return (v & 3) == 0; });
        check(p01 >= 480 && p01 <= 520, "real RAW1: black near 512", fmt("0.1th percentile %g", p01));
        check(low_zero, "real RAW1: two low bits always zero (12-bit DNG is exact)");
        double g1 = 0, g2 = 0;
        for (int y = 0; y < f.height; y += 2)
            for (int x = 0; x < f.width; x += 2) {
                g1 += f.linear14[static_cast<size_t>(y) * f.width + x + 1];
                g2 += f.linear14[static_cast<size_t>(y + 1) * f.width + x];
            }
        check(std::fabs(g1 / g2 - 1) < 0.01, "real RAW1: twin greens at (0,1) and (1,0), RGGB layout",
              fmt("ratio %.4f", g1 / g2));
        check_dng(raw1, f, "real RAW1", 12);

        std::vector<float> ref = read_vec<float>(refs + "/RAW1_003_bilinear_wb1.f32");
        if (!ref.empty()) {
            DevelopParams p;
            p.wb[0] = p.wb[1] = p.wb[2] = 1.0f;
            p.demosaic = Demosaic::kBilinear;
            std::vector<float> rgb;
            int w, h;
            develop_linear(f, raw1, p, nullptr, rgb, w, h);
            double worst = 0;
            for (size_t i = 0; i < rgb.size() && i < ref.size(); ++i) worst = std::max(worst, std::fabs(double(rgb[i]) - ref[i]));
            check(rgb.size() == ref.size() && worst < 2e-4,
                  "real RAW1: develop matches imgutil.develop_linear (bilinear, A6400 D65 matrix)",
                  fmt("worst difference %.2g", worst));
        } else {
            std::printf("SKIP imgutil comparison: no reference dump in %s\n", refs.c_str());
        }
    }

    // RAWLOOP C001: cRAW2, 5 whole frames then the stop.
    Clip c001;
    ok = open_clip(root + "/rawloop-reel/C001", c001, err);
    check(ok && c001.packing == Packing::kCraw2 && c001.width == 2016 && c001.height == 1134 &&
              c001.frames.size() == 6 && c001.complete_frames() == 5 && c001.lost_frames == 0,
          "real RAWLOOP C001: cRAW2 2016x1134, 5 whole frames, none lost", err);
    if (ok && read_frame(c001, 0, f, err)) {
        std::vector<uint16_t> rc = read_vec<uint16_t>(refs + "/C001_V000_codes.u16");
        std::vector<uint16_t> rl = read_vec<uint16_t>(refs + "/C001_V000_lin14.u16");
        if (!rc.empty()) {
            check(rc == f.codes, "real C001 V000: cRAW2 codes identical to craw2.py");
            check(rl == f.linear14, "real C001 V000: 14-bit linear identical to craw2.py");
        } else {
            std::printf("SKIP craw2.py comparison: no reference dump in %s\n", refs.c_str());
        }
        check_dng(c001, f, "real C001 V000", 12);

        DevelopParams p;
        p.out_width = 1920;
        p.out_height = 1080;
        std::vector<uint16_t> rgb16;
        int w, h;
        auto t0 = std::chrono::steady_clock::now();
        Bayer g;
        read_frame(c001, 1, g, err);
        double t_dec = ms_since(t0);
        t0 = std::chrono::steady_clock::now();
        develop_rgb16(g, c001, p, nullptr, rgb16, w, h);
        double t_dev = ms_since(t0);
        std::vector<uint8_t> p010(static_cast<size_t>(w) * h * 3);
        t0 = std::chrono::steady_clock::now();
        rgb16_to_p010(rgb16.data(), w, h, p010.data(), p010.size());
        double t_p010 = ms_since(t0);
        std::printf("INFO host timing per frame (this Mac, not a phone): read+decode %.1f ms, "
                    "develop to 1920x1080 %.1f ms, P010 %.1f ms\n", t_dec, t_dev, t_p010);
        std::set<uint16_t> levels;
        for (size_t i = 0; i < static_cast<size_t>(w) * h; ++i) levels.insert(static_cast<uint16_t>((p010[2 * i] | (p010[2 * i + 1] << 8)) >> 6));
        check(w == 1920 && h == 1080 && levels.size() > 256, "real C001: developed to 1080p P010 with more than 256 luma levels",
              fmt("%g levels", levels.size()));
        std::string out = env_or_empty("RAW_VIDEO_OUT");
        if (!out.empty()) {
            std::string ppm = out + "/C001_V001_1080p.ppm";
            FILE* fp = std::fopen(ppm.c_str(), "wb");
            if (fp) {
                std::fprintf(fp, "P6\n%d %d\n65535\n", w, h);
                for (uint16_t v : rgb16) { uint8_t be[2] = {static_cast<uint8_t>(v >> 8), static_cast<uint8_t>(v)}; std::fwrite(be, 1, 2, fp); }
                std::fclose(fp);
                std::printf("INFO wrote %s\n", ppm.c_str());
            }
            write_dng(c001, f, DngOptions(), out + "/C001_000000.dng", err);
        }
    }

    // RAWLOOP C002: 16-bit, 6 whole frames then the stop.
    Clip c002;
    ok = open_clip(root + "/rawloop-reel/C002", c002, err);
    check(ok && c002.packing == Packing::kRaw16 && c002.frames.size() == 7 && c002.complete_frames() == 6 &&
              c002.lost_frames == 0,
          "real RAWLOOP C002: 16-bit, 6 whole frames, none lost", err);
    if (ok) {
        bool all = true;
        for (size_t i = 0; i < c002.frames.size(); ++i)
            if (c002.frames[i].complete) all = all && read_frame(c002, i, f, err);
        check(all, "real C002: every whole frame reads", err);
    }

    // RawLive V49 C0016: six files of one cRAW2 frame each.
    const std::string c0016 = root + "/rawlive-v49-reel/C0016";
    if (!is_dir(c0016)) {
        std::printf("SKIP real RawLive C0016: no %s\n", c0016.c_str());
        return;
    }
    Clip live;
    ok = open_clip(c0016, live, err);
    check(ok && live.packing == Packing::kCraw2 && live.width == 2016 && live.height == 1134 &&
              live.frames.size() == 6 && live.complete_frames() == 6 && live.lost_frames == 0,
          "real RawLive C0016: cRAW2 2016x1134, 6 whole frames over 6 files", err);
    for (size_t i = 0; ok && i < live.frames.size(); ++i) {
        Bayer b;
        if (!read_frame(live, i, b, err)) {
            check(false, "real C0016: frame reads", err);
            break;
        }
        if (i == 0) check_real_rawlive_frame(live, b, "real C0016 frame 0");
        else check(b.unwritten_cells == 0 && *std::max_element(b.codes.begin(), b.codes.end()) < 2048,
                   "real C0016: frame decodes, 11-bit, fully written", fmt("frame %g", i));
    }
}


// ---- lens corrections ----

// Sony tags of an A6400 ARW, E PZ 16-50 at 16 mm f/3.5 focused at 14 m, as
// exiftool -n prints them (count word first).
const int16_t kVig16[] = {11, 0, 64, 256, 640, 1280, 2112, 3456, 5504, 8192, 11392, 15168, 0, 0, 0, 0, 0};
const int16_t kDist16[] = {11, 72, -7, -129, -266, -453, -654, -898, -1143, -1409, -1667, -1948, 0, 0, 0, 0, 0};
const int16_t kCa16[] = {22, 128, 0, 0, 0, 128, 256, 512, 896, 1152, 1536, 1920, 1280, 1408, 1408, 1280, 1152,
                         768, 512, 256, 0, -384, -1024, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};

Clip band_clip(int w, int h, int full_h, int first) {
    Clip c;
    c.kind = ClipKind::kRawLive;
    c.width = w;
    c.height = h;
    c.full_width = w;
    c.full_height = full_h;
    c.band_first_line = first;
    return c;
}

void test_lens_tags() {
    LensCorrection l;
    check(lens_from_sony_tags(kVig16, 17, kCa16, 33, kDist16, 17, l) && l.knots == 11 && l.has_vignetting &&
              l.has_distortion && l.has_ca,
          "lens: A6400 16 mm tags read (11 knots, all three corrections)");
    check(std::fabs(l.distortion[10] - (1.0 - 1948.0 / 16384.0)) < 1e-6 && std::fabs(l.vignetting[0] - 1.0f) < 1e-6 &&
              std::fabs(l.vignetting[10] - 2.4692f) < 1e-3 && std::fabs(l.ca_red[10] - (1.0 + 1920.0 / 2097152.0)) < 1e-7 &&
              std::fabs(l.ca_blue[10] - (1.0 - 1024.0 / 2097152.0)) < 1e-7,
          "lens: knot values follow darktable's reading (2^-14, 2^-21, 2^(0.5 - 2^(v/8192 - 1)))",
          fmt("dist %.5f vig %.4f", l.distortion[10], l.vignetting[10]));
    check(std::fabs(lens_table(l, l.distortion, 0.95) - 0.5 * (l.distortion[9] + l.distortion[10])) < 1e-6 &&
              lens_table(l, l.distortion, 1.4) == l.distortion[10],
          "lens: straight lines between knots, last value beyond");
    const int16_t bad_count[] = {40, 1, 2};
    const int16_t short_tag[] = {11, 1, 2, 3};
    LensCorrection m;
    check(!lens_from_sony_tags(bad_count, 3, short_tag, 4, nullptr, 0, m) && !m.any() && m.knots == 0,
          "lens: malformed tags are left off");
    const int16_t zero_ca[33] = {22};
    LensCorrection z;
    check(lens_from_sony_tags(kVig16, 17, zero_ca, 33, nullptr, 0, z) && z.has_vignetting && !z.has_ca && !z.has_distortion,
          "lens: an all-zero CA tag is no correction");
}

// RL56 words (V56 band) read from the header page; a band that does not fit is ignored.
void test_lens_band_header() {
    const int w = 64, h = 32;
    std::string dir = make_tmp_dir("rawlive-rl56");
    std::vector<std::vector<uint16_t>> scenes;
    std::vector<uint8_t> f = rlf_file(0, {0}, w, h, scenes);
    put32(f, 2352, 0x36354c52u);
    put32(f, 2356, 16);
    put32(f, 2360, h);
    put32(f, 2364, 54);
    put32(f, 4092, crc32_ieee(f.data(), 4092));
    write_file(dir + "/F0000.RLF", f);
    Clip c;
    std::string err;
    check(open_clip(dir, c, err) && c.band_first_line == 16 && c.full_height == 54 && c.full_width == w,
          "lens: RL56 band position read (first line 16 of 54)", err);
    put32(f, 2356, 40);  // 40 + 32 > 54
    put32(f, 4092, crc32_ieee(f.data(), 4092));
    write_file(dir + "/F0000.RLF", f);
    Clip c2;
    check(open_clip(dir, c2, err) && c2.band_first_line == 0 && c2.full_height == 0,
          "lens: RL56 band outside the frame ignored");
}

// The mod lays its fill pattern by offset in the FULL frame buffer: a V56 band
// stored from line 16 holds, at its own line 0, the pattern of frame line 16.
void test_band_unwritten_cells() {
    const int w = 64, h = 32;
    std::string dir = make_tmp_dir("rawlive-band-fill");
    std::vector<std::vector<uint16_t>> scenes;
    std::vector<uint8_t> f = rlf_file(0, {1}, w, h, scenes);
    put32(f, 2352, 0x36354c52u);
    put32(f, 2356, 16);
    put32(f, 2360, h);
    put32(f, 2364, 54);
    const size_t base = 16u * w;
    for (size_t k = 0; k < 32; k += 4) {  // first cell of band line 0, pattern of the full frame
        uint32_t o = static_cast<uint32_t>(base + k);
        put32(f, 4096 + k, (o * 0x9E3779B1u) ^ 0x5E471E00u);
    }
    for (size_t k = 0; k < 32; k += 4) {  // first cell of band line 4: band-relative pattern, real data for the mod
        uint32_t o = static_cast<uint32_t>(4u * w + k);
        put32(f, 4096 + 4u * w + k, (o * 0x9E3779B1u) ^ 0x5E471E00u);
    }
    put32(f, 4092, crc32_ieee(f.data(), 4092));
    write_file(dir + "/F0000000.RLF", f);
    Clip c;
    Bayer b;
    std::string err;
    bool ok = open_clip(dir, c, err) && read_frame(c, 0, b, err);
    bool line0_repaired = ok;
    for (int x = 0; line0_repaired && x < 32; ++x) line0_repaired = b.codes[x] == b.codes[static_cast<size_t>(2) * w + x];
    check(ok && b.unwritten_cells == 1 && line0_repaired,
          "RawLive band: fill pattern found at its full-frame offset only", fmt("%g cells", b.unwritten_cells));
}

// Distortion and CA move each channel along the radius from the FULL frame's
// centre, by the tag factor times the autoscale; checked on a coordinate image.
void test_lens_geometry() {
    const int w = 2016, h = 844, full_h = 1134, first = 128;
    Clip c = band_clip(w, h, full_h, first);
    LensCorrection l;
    lens_from_sony_tags(nullptr, 0, kCa16, 33, kDist16, 17, l);
    // Channel 0 holds x, 1 holds y, 2 holds x again (to see red / blue apart).
    std::vector<float> img(static_cast<size_t>(w) * h * 3);
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x) {
            float* p = &img[(static_cast<size_t>(y) * w + x) * 3];
            p[0] = static_cast<float>(x);
            p[1] = static_cast<float>(y);
            p[2] = static_cast<float>(x);
        }
    std::vector<float> out = img;
    lens_remap(c, l, true, false, w, h, 0, out);
    const double s = lens_autoscale(c, l, true, false);
    const double cx = w / 2.0 - 0.5, cy = full_h / 2.0 - 0.5 - first;
    double worst = 0;
    const int pts[][2] = {{0, 0}, {w - 1, 0}, {0, h - 1}, {w - 1, h - 1}, {500, 300}, {1700, 700}, {1008, 100}};
    for (const auto& pt : pts) {
        const int x = pt[0], y = pt[1];
        const double k = lens_table(l, l.distortion, lens_radius(c, l, x, y)) * s;
        const double ex = std::clamp(cx + (x - cx) * k, 0.0, w - 1.0), ey = std::clamp(cy + (y - cy) * k, 0.0, h - 1.0);
        const float* p = &out[(static_cast<size_t>(y) * w + x) * 3];
        worst = std::max({worst, std::fabs(p[0] - ex), std::fabs(p[1] - ey)});
    }
    check(worst < 0.01, "lens: distortion reads each pixel at r * (1 + d/2^14) * autoscale", fmt("worst %.4f px", worst));
    // The full frame's centre (row 567 - 128 = 439 of the band) does not move;
    // a band-centred model would move it by (439 - 421.5) * (1 - k).
    const float* fc = &out[(static_cast<size_t>(439) * w + 1008) * 3];
    check(std::fabs(fc[0] - 1008.0f) < 0.05f && std::fabs(fc[1] - 439.0f) < 0.05f,
          "lens: geometry is centred on the full frame, not on the band", fmt("centre reads (%.3f, %.3f)", fc[0], fc[1]));
    // Autoscale: no read outside the band (the 16 mm barrel zooms in a little).
    double min_read = 1e9, max_read = -1e9;
    for (int y = 0; y < h; y += 7)
        for (int x = 0; x < w; x += 7) {
            const double k = lens_table(l, l.distortion, lens_radius(c, l, x, y)) * s;
            const double ry = cy + (y - cy) * k, rx = cx + (x - cx) * k;
            min_read = std::min({min_read, ry, rx});
            max_read = std::max(max_read, ry - (h - 1));
            max_read = std::max(max_read, rx - (w - 1));
        }
    check(min_read >= -0.5 && max_read <= 0.5 && s > 1.0, "lens: autoscale keeps every read inside the band",
          fmt("scale %.4f min %.2f over %.2f", s, min_read, max_read));
    // Pincushion (50 mm-like tags): the autoscale shrinks instead.
    const int16_t dist50[] = {11, 11, 4, -1, -3, -4, -4, 0, 11, 30, 59, 101, 0, 0, 0, 0, 0};
    LensCorrection p50;
    lens_from_sony_tags(nullptr, 0, nullptr, 0, dist50, 17, p50);
    check(lens_autoscale(c, p50, true, false) < 1.0, "lens: pincushion tags give an autoscale under 1");

    // Lateral CA: red and blue read at radius times their own factor, green does not.
    std::vector<float> ca = img;
    for (size_t i = 0; i < ca.size(); i += 3) ca[i + 1] = ca[i];  // all channels = x
    std::vector<float> ca_out = ca;
    lens_remap(c, l, false, true, w, h, 0, ca_out);
    const double sca = lens_autoscale(c, l, false, true);
    const int x = 10, y = 20;
    const double r = lens_radius(c, l, x, y);
    const double er = cx + (x - cx) * lens_table(l, l.ca_red, r) * sca;
    const double eg = cx + (x - cx) * sca;
    const double eb = cx + (x - cx) * lens_table(l, l.ca_blue, r) * sca;
    const float* q = &ca_out[(static_cast<size_t>(y) * w + x) * 3];
    check(std::fabs(q[0] - er) < 0.01 && std::fabs(q[1] - eg) < 0.01 && std::fabs(q[2] - eb) < 0.01 &&
              std::fabs(q[0] - q[2]) > 0.3,
          "lens: lateral CA scales red and blue radii apart from green",
          fmt("R-G %.3f px, B-G %.3f px", q[0] - q[1], q[2] - q[1]));
}

// Vignetting through develop_linear on a flat field: gain by radius on the
// full frame (band top closer to the centre than its bottom here), switch off
// and amount respected.
void test_lens_vignetting_develop() {
    const int w = 256, h = 96, full_h = 144, first = 16;
    Clip c = band_clip(w, h, full_h, first);
    c.packing = Packing::kRaw16;
    Bayer b;
    b.width = w;
    b.height = h;
    b.linear14.assign(static_cast<size_t>(w) * h, static_cast<uint16_t>(512 + 2000));
    LensCorrection l;
    lens_from_sony_tags(kVig16, 17, nullptr, 0, nullptr, 0, l);
    DevelopParams p;
    p.curve = ToneCurve::kLinear;
    p.demosaic = Demosaic::kBilinear;
    p.wb[0] = p.wb[1] = p.wb[2] = 1.0f;
    std::vector<float> plain, corr, half;
    int ow, oh;
    develop_linear(b, c, p, nullptr, plain, ow, oh);
    p.lens = &l;
    develop_linear(b, c, p, nullptr, corr, ow, oh);
    p.lens_vignetting_amount = 0.5f;
    develop_linear(b, c, p, nullptr, half, ow, oh);
    auto at = [&](const std::vector<float>& v, int x, int y) { return v[(static_cast<size_t>(y) * w + x) * 3 + 1]; };
    const double g_corner = at(corr, 1, 1) / at(plain, 1, 1);
    const double want = lens_table(l, l.vignetting, lens_radius(c, l, 1, 1));
    const double g_bottom = at(corr, 1, h - 2) / at(plain, 1, h - 2);
    const double want_b = lens_table(l, l.vignetting, lens_radius(c, l, 1, h - 2));
    check(std::fabs(g_corner - want) < 0.03 * want && std::fabs(g_bottom - want_b) < 0.03 * want_b && g_bottom < g_corner,
          "lens: vignetting gain follows the full-frame radius (band top farther out than its bottom)",
          fmt("top %.3f (want %.3f), bottom %.3f", g_corner, want, g_bottom));
    check(std::fabs(at(half, 1, 1) / at(plain, 1, 1) - std::sqrt(want)) < 0.03 * want,
          "lens: vignetting amount 0.5 applies the square root of the gain");
    p.lens_vignetting_amount = 1.0f;
    p.lens_vignetting = false;
    std::vector<float> off;
    develop_linear(b, c, p, nullptr, off, ow, oh);
    check(off == plain, "lens: switches off = the plain develop");
}

// A real RawLive band (C0001 of V56, 2016 x 844 from line 128) developed with
// and without the 16 mm tags; PPM previews written next to each other.
void test_lens_real_clip(const std::string& dir, const std::string& out) {
    Clip clip;
    std::string err;
    if (!open_clip(dir, clip, err)) {
        check(false, "lens real clip opens", err);
        return;
    }
    check(clip.band_first_line == 128 && clip.full_height == 1134 && clip.height == 844,
          "lens real clip: V56 band read at line 128 of 1134", fmt("first %.0f full %.0f lines %.0f", clip.band_first_line, clip.full_height, clip.height));
    size_t idx = 0;
    while (idx < clip.frames.size() && !clip.frames[idx].complete) ++idx;
    Bayer b;
    if (!read_frame(clip, std::min(idx + 10, clip.frames.size() - 1), b, err)) {
        check(false, "lens real clip frame reads", err);
        return;
    }
    LensCorrection l;
    lens_from_sony_tags(kVig16, 17, kCa16, 33, kDist16, 17, l);
    DevelopParams p;
    p.exposure_ev = 1.0f;
    auto dev = [&](const char* name, bool v, bool d, bool ca) {
        DevelopParams q = p;
        q.lens = (v || d || ca) ? &l : nullptr;
        q.lens_vignetting = v;
        q.lens_distortion = d;
        q.lens_ca = ca;
        std::vector<uint16_t> rgb;
        int w = 0, h = 0;
        auto t0 = std::chrono::steady_clock::now();
        bool ok = develop_rgb16(b, clip, q, nullptr, rgb, w, h);
        double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
        if (!ok) return std::vector<uint16_t>();
        std::string path = out + "/" + name + ".ppm";
        FILE* fp = std::fopen(path.c_str(), "wb");
        if (fp) {
            std::fprintf(fp, "P6 %d %d 255\n", w, h);
            for (uint16_t v16 : rgb) std::fputc(v16 >> 8, fp);
            std::fclose(fp);
        }
        std::printf("INFO %s: %d x %d in %.0f ms -> %s\n", name, w, h, ms, path.c_str());
        return rgb;
    };
    auto none = dev("lens_off", false, false, false);
    auto all = dev("lens_on", true, true, true);
    dev("lens_vignetting_only", true, false, false);
    dev("lens_distortion_ca_only", false, true, true);
    check(!none.empty() && none.size() == all.size() && none != all, "lens real clip: corrected frame differs from plain");
    // Corners get the vignetting gain: mean of the top-left 64 x 64 block brighter, centre about the same.
    auto mean_block = [&](const std::vector<uint16_t>& v, int x0, int y0) {
        double s = 0;
        for (int y = y0; y < y0 + 64; ++y)
            for (int x = x0; x < x0 + 64; ++x) s += v[(static_cast<size_t>(y) * clip.width + x) * 3 + 1];
        return s / 4096.0;
    };
    const double c_off = mean_block(none, 0, 0), c_on = mean_block(all, 0, 0);
    const double m_off = mean_block(none, 976, 390), m_on = mean_block(all, 976, 390);
    std::printf("INFO real clip corner %.0f -> %.0f, centre %.0f -> %.0f (16-bit, Rec.709)\n", c_off, c_on, m_off, m_on);
    check(c_on > c_off && std::fabs(m_on / std::max(1.0, m_off) - 1.0) < 0.15, "lens real clip: corners lifted, centre kept");
}

}  // namespace

void test_curves_and_white_balance() {
    check(std::fabs(hlg_oetf(1.0f) - 1.0f) < 1e-4f && std::fabs(hlg_oetf(1.0f / 12) - 0.5f) < 1e-4f,
          "HLG OETF: 1/12 -> 0.5, sensor white -> 1.0");
    // User curve: applied on the encoded values after the tone curve.
    const int w = 64, h = 32;
    Clip clip = flat_clip(w, h);
    Bayer card = grey_card(w, h, 0.18f);
    DevelopParams p;
    std::vector<uint16_t> plain, bent;
    int ow, oh;
    develop_rgb16(card, clip, p, nullptr, plain, ow, oh);
    p.user_curve = {{0.0f, 0.0f}, {0.5f, 0.25f}, {1.0f, 1.0f}};
    develop_rgb16(card, clip, p, nullptr, bent, ow, oh);
    const size_t c = (static_cast<size_t>(h / 2) * w + w / 2) * 3 + 1;
    double x = plain[c] / 65535.0, want = x <= 0.5 ? x * 0.5 : 0.25 + (x - 0.5) * 1.5;
    check(std::fabs(bent[c] / 65535.0 - want) < 2e-4, "user curve maps the encoded grey through its points",
          fmt("%.4f -> %.4f (want %.4f)", x, bent[c] / 65535.0, want));
    p.user_curve = {{0.0f, 0.0f}, {1.0f, 1.0f}};
    develop_rgb16(card, clip, p, nullptr, bent, ow, oh);
    check(bent == plain, "identity user curve changes nothing");
    // White balance from kelvin and tint.
    float lo[3], hi[3], d65[3], g[3], m_lo, m_hi, m65, mg;
    white_balance_for(3200, 0, lo, m_lo);
    white_balance_for(8000, 0, hi, m_hi);
    white_balance_for(6504, 0, d65, m65);
    white_balance_for(6504, 50, g, mg);
    check(lo[0] < d65[0] && d65[0] < hi[0] && lo[2] > d65[2] && d65[2] > hi[2] && lo[1] == 1.0f,
          "white balance: warmer light lowers red gain and raises blue gain",
          fmt("R %.3f/%.3f/%.3f", lo[0], d65[0], hi[0]));
    check(m65 == 0.0f && m_lo > 0.7f && m_hi == 0.0f, "white balance: D65 matrix at 6504 K, towards A when warmer");
    check(d65[0] > 2.0f && d65[0] < 3.2f && d65[2] > 1.2f && d65[2] < 1.8f,
          "white balance: 6504 K close to the A6400 daylight gains", fmt("R %.3f B %.3f", d65[0], d65[2]));
    check(g[0] > d65[0] && g[2] > d65[2], "white balance: green tint raises red and blue against green");
}

int main() {
    test_craw2_vector();
    test_rawloop_synthetic();
    test_raw1_synthetic();
    test_rawlive_synthetic();
    test_rawlive_extension_and_unwritten_cells();
    test_band_unwritten_cells();
    test_develop();
    test_calibration();
    test_p010();
    test_dng();
    test_curves_and_white_balance();
    test_lens_tags();
    test_lens_band_header();
    test_lens_geometry();
    test_lens_vignetting_develop();
    std::string lens_clip = env_or_empty("RAW_VIDEO_LENS_CLIP");
    if (!lens_clip.empty() && is_dir(lens_clip)) {
        std::string out = env_or_empty("RAW_VIDEO_OUT");
        test_lens_real_clip(lens_clip, out.empty() ? make_tmp_dir("lens") : out);
    } else {
        std::printf("SKIP lens on a real clip: set RAW_VIDEO_LENS_CLIP=<RawLive V56 clip folder>\n");
    }
    std::string fixtures = env_or_empty("RAW_VIDEO_FIXTURES");
    if (!fixtures.empty() && is_dir(fixtures + "/rawlive-v49-crop/C0016")) {
        test_rawlive_real_fixture(fixtures + "/rawlive-v49-crop/C0016");
    } else {
        check(false, "real RawLive crop fixture present", "set RAW_VIDEO_FIXTURES=<src/test/resources/rawvideo>");
    }
    std::string root = env_or_empty("RAW_VIDEO_SAMPLES");
    if (!root.empty() && is_dir(root)) {
        test_real_files(root, env_or_empty("RAW_VIDEO_REFS"));
    } else {
        std::printf("SKIP real camera files: set -DrawVideoSamples=<dir> to run them\n");
    }
    if (g_fail) {
        std::printf("raw_video_test: %d failed\n", g_fail);
        return 1;
    }
    std::printf("raw_video_test: all passed\n");
    return 0;
}
