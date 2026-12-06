// RAW video engine, see raw_video.h. Plain C++17 with no Android dependency, so
// the host test (src/test/cpp/raw_video_test.cpp) builds it with the machine's
// compiler and runs it on real clips and on synthetic ones.
#include "raw_video.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <dirent.h>
#include <functional>
#include <sys/stat.h>
#include <thread>

namespace rawvideo {

namespace {

constexpr uint32_t kRaw1Magic0 = 0x31574152u;  // "RAW1"
constexpr uint32_t kRaw1Magic1 = 0x31524448u;  // "HDR1"
constexpr size_t kRaw1HeaderBytes = 512;
constexpr uint32_t kRlfMagic = 0x31464c52u;    // "RLF1"
constexpr size_t kRlfPage = 4096;
constexpr uint32_t kRlfMaxFrames = 64;
constexpr uint32_t kRlfFlagEmu = 0x4000u;
constexpr uint32_t kRl56Magic = 0x36354c52u;   // "RL56": band position, header bytes 2352..2367
constexpr size_t kRl56Off = 2352;
constexpr int kMaxLines = 8192;
constexpr uint32_t kMaxLineBytes = 16384;

inline uint32_t rd32(const uint8_t* p) {
    return static_cast<uint32_t>(p[0]) | (static_cast<uint32_t>(p[1]) << 8) |
           (static_cast<uint32_t>(p[2]) << 16) | (static_cast<uint32_t>(p[3]) << 24);
}
inline uint64_t rd64(const uint8_t* p) {
    return static_cast<uint64_t>(rd32(p)) | (static_cast<uint64_t>(rd32(p + 4)) << 32);
}

std::string upper(std::string s) {
    for (char& c : s) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    return s;
}

bool is_dir(const std::string& p) {
    struct stat st{};
    return stat(p.c_str(), &st) == 0 && S_ISDIR(st.st_mode);
}

int64_t file_size(const std::string& p) {
    struct stat st{};
    if (stat(p.c_str(), &st) != 0 || !S_ISREG(st.st_mode)) return -1;
    return static_cast<int64_t>(st.st_size);
}

std::string dirname_of(const std::string& p) {
    size_t s = p.find_last_of('/');
    return s == std::string::npos ? std::string(".") : p.substr(0, s);
}

std::string basename_of(const std::string& p) {
    size_t s = p.find_last_of('/');
    return s == std::string::npos ? p : p.substr(s + 1);
}

std::string join(const std::string& dir, const std::string& name) {
    return (!dir.empty() && dir.back() == '/') ? dir + name : dir + "/" + name;
}

// Names in a folder (FAT names come in any case), sorted.
std::vector<std::string> list_dir(const std::string& dir) {
    std::vector<std::string> out;
    DIR* d = opendir(dir.c_str());
    if (!d) return out;
    while (dirent* e = readdir(d)) {
        if (e->d_name[0] != '.') out.emplace_back(e->d_name);
    }
    closedir(d);
    std::sort(out.begin(), out.end(), [](const std::string& a, const std::string& b) {
        return upper(a) < upper(b);
    });
    return out;
}

std::string find_name(const std::vector<std::string>& names, const std::string& wanted_upper) {
    for (const auto& n : names)
        if (upper(n) == wanted_upper) return n;
    return std::string();
}

bool read_bytes(const std::string& path, uint64_t offset, size_t len, uint8_t* out) {
    FILE* f = std::fopen(path.c_str(), "rb");
    if (!f) return false;
    bool ok = fseeko(f, static_cast<off_t>(offset), SEEK_SET) == 0 && std::fread(out, 1, len, f) == len;
    std::fclose(f);
    return ok;
}

std::string read_text(const std::string& path, size_t max_len) {
    int64_t n = file_size(path);
    if (n <= 0) return std::string();
    std::string s(static_cast<size_t>(std::min<int64_t>(n, static_cast<int64_t>(max_len))), '\0');
    if (!read_bytes(path, 0, s.size(), reinterpret_cast<uint8_t*>(&s[0]))) return std::string();
    s.erase(std::find(s.begin(), s.end(), '\0'), s.end());  // the card file is NUL-padded
    return s;
}

std::string cstr_field(const uint8_t* p, size_t max_len) {
    size_t n = 0;
    while (n < max_len && p[n] != 0) ++n;
    std::string s(reinterpret_cast<const char*>(p), n);
    for (char& c : s)
        if (static_cast<unsigned char>(c) < 0x20 || static_cast<unsigned char>(c) > 0x7e) c = '?';
    return s;
}

void parallel_rows(int rows, int threads, const std::function<void(int, int)>& fn) {
    int n = threads > 0 ? threads : static_cast<int>(std::thread::hardware_concurrency());
    n = std::max(1, std::min(n, std::max(1, rows / 16)));
    if (n == 1) {
        fn(0, rows);
        return;
    }
    std::vector<std::thread> pool;
    pool.reserve(n);
    for (int i = 0; i < n; ++i) {
        int a = static_cast<int>(static_cast<int64_t>(rows) * i / n);
        int b = static_cast<int>(static_cast<int64_t>(rows) * (i + 1) / n);
        pool.emplace_back(fn, a, b);
    }
    for (auto& t : pool) t.join();
}

// ---- RAW1 header (RAW1 shots and RAWLOOP CLIP.HDR) ----

struct Raw1Header {
    uint32_t type = 0, line_bytes = 0, lines = 0, frame_bytes = 0, file_bytes = 0;
    uint32_t flags = 0, write_rc = 0;
    std::string build, name;
};

bool parse_raw1_header(const std::string& path, Raw1Header& h, std::string& err) {
    uint8_t b[kRaw1HeaderBytes];
    if (file_size(path) < static_cast<int64_t>(kRaw1HeaderBytes) ||
        !read_bytes(path, 0, kRaw1HeaderBytes, b)) {
        err = "header file missing or shorter than 512 bytes";
        return false;
    }
    if (rd32(b) != kRaw1Magic0 || rd32(b + 4) != kRaw1Magic1) {
        err = "not a RAW1HDR1 header";
        return false;
    }
    if (rd32(b + 8) != 1 || rd32(b + 12) != kRaw1HeaderBytes) {
        err = "unknown header version: this clip comes from a newer mod";
        return false;
    }
    h.type = rd32(b + 16);
    h.line_bytes = rd32(b + 20);
    h.lines = rd32(b + 24);
    h.frame_bytes = rd32(b + 28);
    h.file_bytes = rd32(b + 32);
    h.flags = rd32(b + 76);
    h.write_rc = rd32(b + 96);
    h.build = cstr_field(b + 192, 32);
    h.name = cstr_field(b + 224, 32);
    return true;
}

bool apply_geometry(Clip& clip, uint32_t type, uint32_t line_bytes, uint32_t lines, uint32_t width_px,
                    std::string& err) {
    if (lines == 0 || lines > static_cast<uint32_t>(kMaxLines) || line_bytes == 0 ||
        line_bytes > kMaxLineBytes) {
        err = "implausible frame geometry";
        return false;
    }
    clip.line_bytes = line_bytes;
    clip.height = static_cast<int>(lines);
    if (type == 0) {
        if (line_bytes % 2) {
            err = "16-bit frame with an odd line length";
            return false;
        }
        clip.packing = Packing::kRaw16;
        clip.width = static_cast<int>(width_px ? std::min(width_px, line_bytes / 2) : line_bytes / 2);
    } else if (type == 2) {
        clip.packing = Packing::kCraw2;
        uint32_t w = width_px ? std::min(width_px, line_bytes) : line_bytes;
        clip.width = static_cast<int>(w - w % 32);
    } else {
        err = "unknown frame packing type " + std::to_string(type);
        return false;
    }
    if (clip.width < 32 || clip.width % 2 || clip.height % 2) {
        err = "frame too small or not whole Bayer cells";
        return false;
    }
    return true;
}

uint32_t frame_payload(const Clip& c) { return c.line_bytes * static_cast<uint32_t>(c.height); }

bool open_raw1(const std::string& bin, const std::string& hdr, Clip& clip, std::string& err) {
    Raw1Header h;
    if (!parse_raw1_header(hdr, h, err)) return false;
    clip.kind = ClipKind::kRaw1;
    if (!apply_geometry(clip, h.type, h.line_bytes, h.lines, 0, err)) return false;
    clip.emulator = h.flags & 1u;
    clip.build = h.build;
    clip.name = h.name;
    FrameRef f;
    f.path = bin;
    f.bytes = frame_payload(clip);
    f.t_us = 0;
    f.complete = file_size(bin) >= static_cast<int64_t>(f.bytes) && h.write_rc == 0;
    clip.frames.push_back(f);
    return true;
}

// INDEX.CSV: "# ... key=value ..." line, column names, then one row per frame.
bool open_rawloop(const std::string& dir, Clip& clip, std::string& err) {
    auto names = list_dir(dir);
    std::string hdr = find_name(names, "CLIP.HDR");
    Raw1Header h;
    if (hdr.empty() || !parse_raw1_header(join(dir, hdr), h, err)) {
        if (err.empty()) err = "CLIP.HDR missing";
        return false;
    }
    clip.kind = ClipKind::kRawLoop;
    if (!apply_geometry(clip, h.type, h.line_bytes, h.lines, 0, err)) return false;
    clip.emulator = h.flags & 1u;
    clip.build = h.build;
    clip.name = h.name;
    const uint32_t need = frame_payload(clip);

    auto frame_path = [&](unsigned idx) {
        char want[16];
        std::snprintf(want, sizeof want, "V%03u.BIN", idx);
        std::string n = find_name(names, want);
        return n.empty() ? std::string() : join(dir, n);
    };

    std::string idx_name = find_name(names, "INDEX.CSV");
    std::string csv = idx_name.empty() ? std::string() : read_text(join(dir, idx_name), 1 << 20);
    if (!csv.empty()) {
        size_t pos = 0;
        while (pos < csv.size()) {
            size_t eol = csv.find('\n', pos);
            std::string line = csv.substr(pos, eol == std::string::npos ? std::string::npos : eol - pos);
            pos = eol == std::string::npos ? csv.size() : eol + 1;
            if (!line.empty() && line.back() == '\r') line.pop_back();
            if (line.empty() || line[0] == '#' || !std::isdigit(static_cast<unsigned char>(line[0])))
                continue;
            std::vector<std::string> col;
            size_t a = 0;
            while (true) {
                size_t c = line.find(',', a);
                col.push_back(line.substr(a, c == std::string::npos ? std::string::npos : c - a));
                if (c == std::string::npos) break;
                a = c + 1;
            }
            if (col.size() < 8) continue;
            unsigned idx = static_cast<unsigned>(std::strtoul(col[0].c_str(), nullptr, 10));
            long t_frame = std::strtol(col[3].c_str(), nullptr, 10);
            unsigned long write_rc = std::strtoul(col[6].c_str(), nullptr, 16);
            FrameRef f;
            f.path = frame_path(idx);
            f.bytes = need;
            f.seq = idx;
            f.t_us = t_frame > 0 ? static_cast<int64_t>(t_frame) * 1000 : -1;
            f.complete = !f.path.empty() && t_frame > 0 && write_rc == 0 &&
                         file_size(f.path) >= static_cast<int64_t>(need);
            clip.frames.push_back(f);
        }
    } else {
        for (const auto& n : names) {
            std::string u = upper(n);
            if (u.size() == 8 && u[0] == 'V' && u.substr(4) == ".BIN") {
                FrameRef f;
                f.path = join(dir, n);
                f.bytes = need;
                f.seq = static_cast<uint32_t>(std::strtoul(u.substr(1, 3).c_str(), nullptr, 10));
                f.complete = file_size(f.path) >= static_cast<int64_t>(need);
                clip.frames.push_back(f);
            }
        }
    }
    // The loop ends on a frame that was asked for and never came: not a loss.
    size_t last = clip.frames.size();
    while (last > 0 && !clip.frames[last - 1].complete) --last;
    for (size_t i = 0; i < last; ++i)
        if (!clip.frames[i].complete) ++clip.lost_frames;
    return true;
}

bool open_rawlive(const std::string& dir, Clip& clip, std::string& err) {
    std::vector<std::string> files;
    for (const auto& n : list_dir(dir)) {
        std::string u = upper(n);
        if (u.size() > 4 && u[0] == 'F' && u.substr(u.size() - 4) == ".RLF") files.push_back(join(dir, n));
    }
    if (files.empty()) {
        err = "no .RLF file in the clip folder";
        return false;
    }
    clip.kind = ClipKind::kRawLive;
    bool have_geometry = false;
    uint8_t page[kRlfPage];
    for (const auto& path : files) {
        int64_t size = file_size(path);
        if (size < static_cast<int64_t>(kRlfPage) || !read_bytes(path, 0, kRlfPage, page)) continue;
        if (rd32(page) != kRlfMagic) continue;
        if (rd32(page + 4) != 1) {
            err = "unknown RLF version: this clip comes from a newer mod";
            return false;
        }
        if (rd32(page + kRlfPage - 4) != crc32_ieee(page, kRlfPage - 4)) {
            ++clip.lost_frames;  // a damaged header: its frames cannot be trusted
            continue;
        }
        uint32_t data_off = rd32(page + 8), n_frames = rd32(page + 20), flags = rd32(page + 24);
        if (n_frames > kRlfMaxFrames || data_off < kRlfPage) continue;
        uint32_t width_px = rd32(page + 28), line_bytes = rd32(page + 32), lines = rd32(page + 36);
        uint32_t compression = rd32(page + 44), black = rd32(page + 52), white = rd32(page + 56);
        if (!have_geometry) {
            uint32_t type = 99u;  // unknown, refused by apply_geometry
            if (compression == 32767u) type = 2u;
            if (compression == 1u) type = 0u;
            if (!apply_geometry(clip, type, line_bytes, lines, width_px, err)) return false;
            if (black > 0 && black < 4096) clip.black = static_cast<float>(black);
            // Headers so far write the photo white (16383); the measured clip point is lower.
            if (white > 4096 && white < 16300) clip.white = static_cast<float>(white);
            // The header curve words are the compressor's register values, not tag
            // 0x7010 values; they are used only when they read as a tag would.
            uint32_t c[4];
            bool tag_like = true;
            for (int k = 0; k < 4; ++k) {
                c[k] = rd32(page + 64 + 4 * k);
                if (c[k] == 0 || c[k] > 16383 || (k > 0 && c[k] <= c[k - 1])) tag_like = false;
            }
            if (tag_like) {
                for (int k = 0; k < 4; ++k) clip.curve[k] = static_cast<uint16_t>(c[k]);
                clip.curve_from_clip = true;
            }
            clip.fps_num = rd32(page + 80);
            clip.fps_den = std::max<uint32_t>(1, rd32(page + 84));
            clip.emulator = flags & kRlfFlagEmu;
            if (rd32(page + kRl56Off) == kRl56Magic) {
                const uint32_t first = rd32(page + kRl56Off + 4), band = rd32(page + kRl56Off + 8),
                               frame_lines = rd32(page + kRl56Off + 12);
                if (band == lines && frame_lines >= lines && frame_lines <= 8192 && first <= frame_lines - lines) {
                    clip.band_first_line = static_cast<int>(first);
                    clip.full_height = static_cast<int>(frame_lines);
                    clip.full_width = clip.width;
                }
            }
            have_geometry = true;
        } else if (line_bytes != clip.line_bytes || lines != static_cast<uint32_t>(clip.height)) {
            err = "files of the clip disagree on the frame geometry";
            return false;
        }
        const uint32_t need = frame_payload(clip);
        for (uint32_t i = 0; i < n_frames; ++i) {
            const uint8_t* e = page + 128 + 32 * i;
            FrameRef f;
            f.path = path;
            f.seq = rd32(e);
            f.lost_before = rd32(e + 4);
            f.t_us = static_cast<int64_t>(rd64(e + 8));
            f.offset = rd32(e + 16);
            f.bytes = need;
            uint32_t stored = rd32(e + 20);
            f.complete = stored >= need && f.offset + static_cast<uint64_t>(need) <= static_cast<uint64_t>(size);
            clip.lost_frames += f.lost_before;
            clip.frames.push_back(f);
        }
    }
    if (!have_geometry) {
        if (err.empty()) err = "no readable RLF header";
        return false;
    }
    std::sort(clip.frames.begin(), clip.frames.end(),
              [](const FrameRef& a, const FrameRef& b) { return a.seq < b.seq; });
    if (!clip.frames.empty() && clip.frames.front().t_us >= 0) {
        int64_t t0 = clip.frames.front().t_us;
        for (auto& f : clip.frames) f.t_us -= t0;
    }
    return true;
}

}  // namespace

size_t Clip::complete_frames() const {
    return static_cast<size_t>(std::count_if(frames.begin(), frames.end(),
                                             [](const FrameRef& f) { return f.complete; }));
}

uint32_t crc32_ieee(const uint8_t* data, size_t len) {
    // Built once; a function-local static is thread-safe to initialise.
    static const std::vector<uint32_t> table = [] {
        std::vector<uint32_t> t(256);
        for (uint32_t i = 0; i < 256; ++i) {
            uint32_t c = i;
            for (int k = 0; k < 8; ++k) c = (c & 1) ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            t[i] = c;
        }
        return t;
    }();
    uint32_t c = 0xFFFFFFFFu;
    for (size_t i = 0; i < len; ++i) c = table[(c ^ data[i]) & 0xFF] ^ (c >> 8);
    return c ^ 0xFFFFFFFFu;
}

bool open_clip(const std::string& path_in, Clip& clip, std::string& err) {
    clip = Clip();
    err.clear();
    std::string path = path_in;
    while (path.size() > 1 && path.back() == '/') path.pop_back();
    if (is_dir(path)) {
        auto names = list_dir(path);
        if (!find_name(names, "CLIP.HDR").empty()) return open_rawloop(path, clip, err);
        for (const auto& n : names) {
            std::string u = upper(n);
            if (u.size() > 4 && u[0] == 'F' && u.substr(u.size() - 4) == ".RLF")
                return open_rawlive(path, clip, err);
        }
        std::string bin;
        for (const auto& n : names) {
            std::string u = upper(n);
            if (u.rfind("RAW1_", 0) == 0 && u.size() > 4 && u.substr(u.size() - 4) == ".BIN") {
                if (!bin.empty()) {
                    err = "folder holds several RAW1 shots: open one file";
                    return false;
                }
                bin = join(path, n);
            }
        }
        if (bin.empty()) {
            err = "no RAW clip in this folder";
            return false;
        }
        path = bin;
    }
    std::string base = upper(basename_of(path));
    std::string dir = dirname_of(path);
    if (base == "CLIP.HDR" || base == "INDEX.CSV" || (base.size() == 8 && base[0] == 'V' &&
                                                      base.substr(4) == ".BIN"))
        return open_rawloop(dir, clip, err);
    if (base.size() > 4 && base.substr(base.size() - 4) == ".RLF") return open_rawlive(dir, clip, err);
    if (base.rfind("RAW1_", 0) == 0 && base.size() > 4) {
        std::string stem = basename_of(path).substr(0, basename_of(path).size() - 4);
        auto names = list_dir(dir);
        std::string bin = find_name(names, upper(stem) + ".BIN");
        std::string hdr = find_name(names, upper(stem) + ".HDR");
        if (bin.empty() || hdr.empty()) {
            err = "RAW1 shot needs both its .BIN and .HDR files";
            return false;
        }
        return open_raw1(join(dir, bin), join(dir, hdr), clip, err);
    }
    err = "not a RAW1, RAWLOOP or RawLive file";
    return false;
}

// ---- cRAW2 ----

std::vector<uint16_t> sony_curve(const uint16_t tag[4]) {
    uint32_t knee[6] = {0, 0, 0, 0, 0, 4095};
    for (int k = 0; k < 4; ++k) knee[k + 1] = (tag[k] >> 2) & 0xFFFu;
    std::vector<uint32_t> c(4096);
    for (uint32_t i = 0; i < 4096; ++i) c[i] = i;
    for (int i = 0; i < 5; ++i)
        for (uint32_t j = knee[i] + 1; j <= knee[i + 1] && j < 4096; ++j) c[j] = c[j - 1] + (1u << i);
    std::vector<uint16_t> out(4096);
    for (int i = 0; i < 4096; ++i) out[i] = static_cast<uint16_t>(std::min<uint32_t>(c[i], 16383u));
    return out;
}

namespace {

using u128 = unsigned __int128;

inline u128 load_block(const uint8_t* p) {
    u128 v = 0;
    for (int i = 15; i >= 0; --i) v = (v << 8) | p[i];
    return v;
}

inline int shift_for(int range) {
    int sh = 0;
    while (sh < 4 && (0x80 << sh) <= range) ++sh;
    return sh;
}

// One 16-byte block: 16 codes of one colour.
inline void decode_block(const uint8_t* p, uint16_t pix[16]) {
    u128 v = load_block(p);
    auto field = [&](int pos, int nb) { return static_cast<int>((v >> pos) & ((u128(1) << nb) - 1)); };
    int mx = field(0, 11), mn = field(11, 11), imax = field(22, 4), imin = field(26, 4);
    int sh = shift_for(mx - mn);
    int k = 0;
    for (int i = 0; i < 16; ++i) {
        if (i == imax) {
            pix[i] = static_cast<uint16_t>(mx);
        } else if (i == imin) {
            pix[i] = static_cast<uint16_t>(mn);
        } else {
            // 14 deltas; should imin equal imax the 15th position reuses the last one.
            int d = field(30 + 7 * std::min(k, 13), 7);
            ++k;
            pix[i] = static_cast<uint16_t>(std::min(0x7FF, (d << sh) + mn));
        }
    }
}

void encode_block(const int v[16], uint8_t* out) {
    int mx = v[0], mn = v[0];
    for (int i = 1; i < 16; ++i) {
        mx = std::max(mx, v[i]);
        mn = std::min(mn, v[i]);
    }
    int imax = 0;
    for (int i = 0; i < 16; ++i)
        if (v[i] == mx) imax = i;  // last max
    int imin = -1;
    for (int i = 0; i < 16; ++i)
        if (i != imax && (imin < 0 || v[i] < v[imin])) imin = i;  // first min outside imax
    int sh = shift_for(mx - mn);
    u128 bits = 0;
    auto put = [&](int pos, int nb, int val) { bits |= (u128(static_cast<unsigned>(val) & ((1u << nb) - 1))) << pos; };
    put(0, 11, mx);
    put(11, 11, mn);
    put(22, 4, imax);
    put(26, 4, imin);
    int k = 0;
    for (int i = 0; i < 16; ++i) {
        if (i == imax || i == imin) continue;
        int d = (v[i] - mn + ((1 << sh) >> 1)) >> sh;
        put(30 + 7 * k, 7, std::clamp(d, 0, 127));
        ++k;
    }
    for (int i = 0; i < 16; ++i) out[i] = static_cast<uint8_t>(bits >> (8 * i));
}

}  // namespace

void craw2_decode_rows(const uint8_t* data, size_t stride, int width, int rows, uint16_t* codes_out) {
    uint16_t pix[16];
    for (int r = 0; r < rows; ++r) {
        const uint8_t* src = data + static_cast<size_t>(r) * stride;
        uint16_t* dst = codes_out + static_cast<size_t>(r) * width;
        for (int x = 0; x < width; x += 32) {
            decode_block(src + x, pix);
            for (int i = 0; i < 16; ++i) dst[x + 2 * i] = pix[i];
            decode_block(src + x + 16, pix);
            for (int i = 0; i < 16; ++i) dst[x + 2 * i + 1] = pix[i];
        }
    }
}

void craw2_encode_rows(const uint16_t* codes, int width, int rows, uint8_t* out) {
    int v[16];
    for (int r = 0; r < rows; ++r) {
        const uint16_t* src = codes + static_cast<size_t>(r) * width;
        uint8_t* dst = out + static_cast<size_t>(r) * width;
        for (int x = 0; x < width; x += 32) {
            for (int i = 0; i < 16; ++i) v[i] = src[x + 2 * i] & 0x7FF;
            encode_block(v, dst + x);
            for (int i = 0; i < 16; ++i) v[i] = src[x + 2 * i + 1] & 0x7FF;
            encode_block(v, dst + x + 16);
        }
    }
}

// ---- frames ----

namespace {

// RawLive fills each frame buffer with this pattern before the sensor writes it
// (rl_mod.c, checked by outil/juger_rlf.py): word at frame byte o is
// (o * kFillK) ^ kFillB. Real pixel data matching it over a whole 32-byte cell
// (8 words) does not happen in practice.
constexpr uint32_t kFillK = 0x9E3779B1u;
constexpr uint32_t kFillB = 0x5E471E00u;
constexpr size_t kCellBytes = 32;

// base: where the stored frame starts in the mod's frame buffer. The pattern
// is laid by offset in the full sensor frame, so a V56 band (stored from line
// band_first_line on) carries it at band_first_line * line_bytes + o.
bool cell_unwritten(const uint8_t* frame, size_t off, size_t base) {
    for (size_t k = 0; k < kCellBytes; k += 4) {
        uint32_t o = static_cast<uint32_t>(base + off + k);
        if (rd32(frame + off + k) != ((o * kFillK) ^ kFillB)) return false;
    }
    return true;
}

// Replaces unwritten cells with the same cell two lines away (same CFA colours),
// so one line the sensor did not reach does not show as noise or a white bar.
void repair_unwritten(const Clip& clip, const uint8_t* data, Bayer& out) {
    const int cell_px = clip.packing == Packing::kCraw2 ? 32 : 16;
    const int cells = clip.width / cell_px;
    const int h = clip.height, w = clip.width;
    const size_t base = static_cast<size_t>(clip.band_first_line) * clip.line_bytes;
    std::vector<uint8_t> bad;
    uint32_t count = 0;
    for (int y = 0; y < h; ++y) {
        const size_t row = static_cast<size_t>(y) * clip.line_bytes;
        for (int c = 0; c < cells; ++c) {
            if (!cell_unwritten(data, row + static_cast<size_t>(c) * kCellBytes, base)) continue;
            if (bad.empty()) bad.assign(static_cast<size_t>(h) * cells, 0);
            bad[static_cast<size_t>(y) * cells + c] = 1;
            ++count;
        }
    }
    out.unwritten_cells = count;
    if (!count) return;
    for (int y = 0; y < h; ++y) {
        for (int c = 0; c < cells; ++c) {
            if (!bad[static_cast<size_t>(y) * cells + c]) continue;
            int from = -1;
            if (y >= 2 && !bad[static_cast<size_t>(y - 2) * cells + c]) from = y - 2;
            else if (y + 2 < h && !bad[static_cast<size_t>(y + 2) * cells + c]) from = y + 2;
            if (from < 0) continue;
            const size_t d = static_cast<size_t>(y) * w + static_cast<size_t>(c) * cell_px;
            const size_t s = static_cast<size_t>(from) * w + static_cast<size_t>(c) * cell_px;
            std::copy_n(out.codes.begin() + s, cell_px, out.codes.begin() + d);
            std::copy_n(out.linear14.begin() + s, cell_px, out.linear14.begin() + d);
            bad[static_cast<size_t>(y) * cells + c] = 0;
        }
    }
}

}  // namespace

bool decode_frame(const Clip& clip, const uint8_t* data, size_t len, Bayer& out, std::string& err) {
    const size_t need = static_cast<size_t>(clip.line_bytes) * clip.height;
    if (clip.width <= 0 || len < need) {
        err = "frame shorter than its geometry";
        return false;
    }
    const size_t n = static_cast<size_t>(clip.width) * clip.height;
    out.width = clip.width;
    out.height = clip.height;
    out.codes.resize(n);
    out.linear14.resize(n);
    out.unwritten_cells = 0;
    if (clip.packing == Packing::kCraw2) {
        craw2_decode_rows(data, clip.line_bytes, clip.width, clip.height, out.codes.data());
        std::vector<uint16_t> curve = sony_curve(clip.curve);
        for (size_t i = 0; i < n; ++i) out.linear14[i] = curve[(out.codes[i] & 0x7FF) << 1];
    } else {
        for (int y = 0; y < clip.height; ++y) {
            const uint8_t* row = data + static_cast<size_t>(y) * clip.line_bytes;
            for (int x = 0; x < clip.width; ++x) {
                uint16_t v = static_cast<uint16_t>(row[2 * x] | (row[2 * x + 1] << 8));
                size_t i = static_cast<size_t>(y) * clip.width + x;
                out.codes[i] = v;
                out.linear14[i] = std::min<uint16_t>(v, 16383);
            }
        }
    }
    if (clip.kind == ClipKind::kRawLive) repair_unwritten(clip, data, out);
    return true;
}

bool read_frame(const Clip& clip, size_t index, Bayer& out, std::string& err) {
    if (index >= clip.frames.size()) {
        err = "frame index out of range";
        return false;
    }
    const FrameRef& f = clip.frames[index];
    if (!f.complete) {
        err = "frame is missing or incomplete on the card";
        return false;
    }
    std::vector<uint8_t> buf(f.bytes);
    if (!read_bytes(f.path, f.offset, buf.size(), buf.data())) {
        err = "cannot read the frame file";
        return false;
    }
    return decode_frame(clip, buf.data(), buf.size(), out, err);
}

// ---- calibration ----

namespace {

float median_of(std::vector<float>& v) {
    if (v.empty()) return 0.0f;
    size_t mid = v.size() / 2;
    std::nth_element(v.begin(), v.begin() + mid, v.end());
    return v[mid];
}

// Median of the 8 same-colour neighbours (2 photosites away), edges clamped
// to the same colour.
float med8_same_colour(const float* plane, int w, int h, int x, int y) {
    float v[8];
    int k = 0;
    for (int dy = -2; dy <= 2; dy += 2) {
        for (int dx = -2; dx <= 2; dx += 2) {
            if (!dx && !dy) continue;
            int yy = y + dy, xx = x + dx;
            if (yy < 0 || yy >= h) yy = y - dy;
            if (xx < 0 || xx >= w) xx = x - dx;
            yy = std::clamp(yy, 0, h - 1);
            xx = std::clamp(xx, 0, w - 1);
            v[k++] = plane[static_cast<size_t>(yy) * w + xx];
        }
    }
    std::nth_element(v, v + 4, v + 8);
    float hi = v[4];
    float lo = *std::max_element(v, v + 4);
    return 0.5f * (lo + hi);
}

}  // namespace

bool build_dark_calibration(const std::vector<Bayer>& darks, Calibration& cal, float z, float floor) {
    if (darks.empty()) return false;
    const int w = darks[0].width, h = darks[0].height;
    const size_t n = static_cast<size_t>(w) * h;
    for (const auto& d : darks)
        if (d.width != w || d.height != h || d.linear14.size() != n) return false;
    cal.width = w;
    cal.height = h;
    cal.dark.assign(n, 0.0f);
    for (const auto& d : darks)
        for (size_t i = 0; i < n; ++i) cal.dark[i] += d.linear14[i];
    for (float& v : cal.dark) v /= static_cast<float>(darks.size());
    std::vector<float> diff(n);
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x)
            diff[static_cast<size_t>(y) * w + x] =
                cal.dark[static_cast<size_t>(y) * w + x] - med8_same_colour(cal.dark.data(), w, h, x, y);
    cal.hot.assign(n, 0);
    for (int py = 0; py < 2; ++py) {
        for (int px = 0; px < 2; ++px) {
            std::vector<float> a;
            a.reserve(n / 4);
            for (int y = py; y < h; y += 2)
                for (int x = px; x < w; x += 2) a.push_back(std::fabs(diff[static_cast<size_t>(y) * w + x]));
            float sigma = 1.4826f * median_of(a) + 1e-3f;
            float limit = std::max(z * sigma, floor);
            for (int y = py; y < h; y += 2)
                for (int x = px; x < w; x += 2)
                    if (diff[static_cast<size_t>(y) * w + x] > limit) cal.hot[static_cast<size_t>(y) * w + x] = 1;
        }
    }
    return true;
}

void build_vignette_gain(const int16_t* params, int count, int width, int height, float part,
                         Calibration& cal) {
    cal.width = width;
    cal.height = height;
    cal.vignette.assign(static_cast<size_t>(width) * height, 1.0f);
    if (count < 2) return;
    std::vector<double> t(count);
    for (int i = 0; i < count; ++i) t[i] = std::pow(2.0, 0.5 - std::pow(2.0, params[i] / 8192.0 - 1.0));
    const double hx = width / 2.0, hy = height / 2.0, diag = std::hypot(hx, hy);
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            double r = std::hypot(y + 0.5 - hy, x + 0.5 - hx) / diag * part * (count - 1);
            int i = std::min(static_cast<int>(r), count - 2);
            double f = std::min(1.0, r - i);
            double tr = t[i] + (t[i + 1] - t[i]) * f;
            cal.vignette[static_cast<size_t>(y) * width + x] = static_cast<float>(1.0 / tr);
        }
    }
}

// ---- lens corrections ----

bool lens_from_sony_tags(const int16_t* vig, int vig_len, const int16_t* ca, int ca_len, const int16_t* dist,
                         int dist_len, LensCorrection& out) {
    LensCorrection l;
    l.part = out.part;
    auto knots_of = [](const int16_t* t, int len, int per) -> int {
        if (!t || len < 1) return 0;
        const int n = t[0] / per;
        return (t[0] % per == 0 && n >= 2 && n <= 16 && len >= 1 + per * n) ? n : 0;
    };
    const int nv = knots_of(vig, vig_len, 1), nd = knots_of(dist, dist_len, 1), nc = knots_of(ca, ca_len, 2);
    // All tags of one shot share the knot count; a tag that disagrees is dropped.
    l.knots = nd ? nd : (nv ? nv : nc);
    if (nv && nv == l.knots) {
        for (int i = 0; i < nv; ++i) {
            const double t = std::pow(2.0, 0.5 - std::pow(2.0, vig[1 + i] / 8192.0 - 1.0));
            l.vignetting[i] = static_cast<float>(1.0 / std::max(0.05, t));
        }
        l.has_vignetting = true;
    }
    if (nd && nd == l.knots) {
        for (int i = 0; i < nd; ++i) l.distortion[i] = static_cast<float>(1.0 + dist[1 + i] / 16384.0);
        l.has_distortion = true;
    }
    if (nc && nc == l.knots) {
        bool zero = true;
        for (int i = 0; i < nc; ++i) {
            l.ca_red[i] = static_cast<float>(1.0 + ca[1 + i] / 2097152.0);
            l.ca_blue[i] = static_cast<float>(1.0 + ca[1 + nc + i] / 2097152.0);
            zero = zero && ca[1 + i] == 0 && ca[1 + nc + i] == 0;
        }
        l.has_ca = !zero;
    }
    if (!l.any()) l.knots = 0;
    out = l;
    return out.any();
}

namespace {

// Size of the full sensor frame the stored lines come from.
inline double full_width_of(const Clip& c) { return c.full_width > 0 ? c.full_width : c.width; }
inline double full_height_of(const Clip& c) { return c.full_height > 0 ? c.full_height : c.height; }

}  // namespace

double lens_radius(const Clip& clip, const LensCorrection& lens, double x, double y) {
    const double fw = full_width_of(clip), fh = full_height_of(clip);
    const double dx = x + 0.5 - fw / 2.0, dy = y + clip.band_first_line + 0.5 - fh / 2.0;
    return std::hypot(dx, dy) / std::hypot(fw / 2.0, fh / 2.0) * lens.part;
}

double lens_table(const LensCorrection& lens, const float* table, double r) {
    const int n = lens.knots;
    if (n < 2) return 1.0;
    const double k = std::max(0.0, r) * (n - 1);
    const int i = std::min(static_cast<int>(k), n - 2);
    const double f = std::min(1.0, k - i);
    return table[i] + (table[i + 1] - table[i]) * f;
}

namespace {

// Radius factor per camera channel at radius r (read radius = r * factor).
inline void lens_factors(const LensCorrection& lens, bool distortion, bool ca, double r, double f[3]) {
    const double d = distortion ? lens_table(lens, lens.distortion, r) : 1.0;
    f[0] = f[1] = f[2] = d;
    if (ca) {
        f[0] *= lens_table(lens, lens.ca_red, r);
        f[2] *= lens_table(lens, lens.ca_blue, r);
    }
}

}  // namespace

double lens_autoscale(const Clip& clip, const LensCorrection& lens, bool distortion, bool ca) {
    distortion = distortion && lens.has_distortion;
    ca = ca && lens.has_ca;
    if (!distortion && !ca) return 1.0;
    // The band holds the frame centre's row (or not: then the far edge decides
    // alone), so a read point stays inside it when it moves no further out
    // than the band's own edge: scale by the largest factor met on the edge.
    const int w = clip.width, h = clip.height;
    double worst = 0.0;
    auto visit = [&](double x, double y) {
        double f[3];
        lens_factors(lens, distortion, ca, lens_radius(clip, lens, x, y), f);
        worst = std::max({worst, f[0], f[1], f[2]});
    };
    const int steps = 256;
    for (int i = 0; i <= steps; ++i) {
        const double x = -0.5 + (w * static_cast<double>(i)) / steps, y = -0.5 + (h * static_cast<double>(i)) / steps;
        visit(x, -0.5);
        visit(x, h - 0.5);
        visit(-0.5, y);
        visit(w - 0.5, y);
    }
    return worst > 0.0 ? 1.0 / worst : 1.0;
}

namespace {

// Gain per photosite of the stored frame from the lens vignetting, on the full frame.
std::vector<float> lens_vignette_map(const Clip& clip, const LensCorrection& lens, float amount, int w, int h,
                                     int threads) {
    std::vector<float> g(static_cast<size_t>(w) * h);
    const double a = std::clamp(static_cast<double>(amount), 0.0, 1.0);
    parallel_rows(h, threads, [&](int y0, int y1) {
        for (int y = y0; y < y1; ++y)
            for (int x = 0; x < w; ++x)
                g[static_cast<size_t>(y) * w + x] = static_cast<float>(
                    std::pow(lens_table(lens, lens.vignetting, lens_radius(clip, lens, x, y)), a));
    });
    return g;
}

// Distortion and lateral CA on interleaved camera RGB (w x h, the stored band):
// each output channel reads its own radius, bilinear, edges clamped.
void lens_remap(const Clip& clip, const LensCorrection& lens, bool distortion, bool ca, int w, int h, int threads,
                std::vector<float>& rgb) {
    const double fw = full_width_of(clip), fh = full_height_of(clip);
    const double cx = fw / 2.0 - 0.5, cy = fh / 2.0 - 0.5 - clip.band_first_line;  // centre in band coordinates
    const double scale = lens_autoscale(clip, lens, distortion, ca);
    std::vector<float> out(rgb.size());
    const float* src = rgb.data();
    parallel_rows(h, threads, [&](int y0, int y1) {
        for (int y = y0; y < y1; ++y) {
            for (int x = 0; x < w; ++x) {
                double f[3];
                lens_factors(lens, distortion, ca, lens_radius(clip, lens, x, y), f);
                float* o = &out[(static_cast<size_t>(y) * w + x) * 3];
                for (int c = 0; c < 3; ++c) {
                    const double k = f[c] * scale;
                    double sx = cx + (x - cx) * k, sy = cy + (y - cy) * k;
                    sx = std::clamp(sx, 0.0, w - 1.0);
                    sy = std::clamp(sy, 0.0, h - 1.0);
                    const int ix = std::min(static_cast<int>(sx), w - 2), iy = std::min(static_cast<int>(sy), h - 2);
                    const float ax = static_cast<float>(sx - ix), ay = static_cast<float>(sy - iy);
                    const float* p0 = src + (static_cast<size_t>(iy) * w + ix) * 3 + c;
                    const float* p1 = p0 + static_cast<size_t>(w) * 3;
                    const float top = p0[0] + (p0[3] - p0[0]) * ax;
                    const float bot = p1[0] + (p1[3] - p1[0]) * ax;
                    o[c] = top + (bot - top) * ay;
                }
            }
        }
    });
    rgb.swap(out);
}

}  // namespace

// ---- develop ----

namespace {

const double kCmD65[9] = {0.7657, -0.2847, -0.0607, -0.4083, 1.1966, 0.2389, -0.0684, 0.1418, 0.5844};
const double kCmStdA[9] = {0.9210, -0.4777, 0.0345, -0.4492, 1.3117, 0.1471, -0.0345, 0.0879, 0.6708};
const double kSrgbToXyz[9] = {0.4124564, 0.3575761, 0.1804375, 0.2126729, 0.7151522,
                              0.0721750, 0.0193339, 0.1191920, 0.9503041};

bool invert3(const double a[9], double inv[9]) {
    double det = a[0] * (a[4] * a[8] - a[5] * a[7]) - a[1] * (a[3] * a[8] - a[5] * a[6]) +
                 a[2] * (a[3] * a[7] - a[4] * a[6]);
    if (std::fabs(det) < 1e-12) return false;
    double d = 1.0 / det;
    inv[0] = (a[4] * a[8] - a[5] * a[7]) * d;
    inv[1] = (a[2] * a[7] - a[1] * a[8]) * d;
    inv[2] = (a[1] * a[5] - a[2] * a[4]) * d;
    inv[3] = (a[5] * a[6] - a[3] * a[8]) * d;
    inv[4] = (a[0] * a[8] - a[2] * a[6]) * d;
    inv[5] = (a[2] * a[3] - a[0] * a[5]) * d;
    inv[6] = (a[3] * a[7] - a[4] * a[6]) * d;
    inv[7] = (a[1] * a[6] - a[0] * a[7]) * d;
    inv[8] = (a[0] * a[4] - a[1] * a[3]) * d;
    return true;
}

// Plane with a 2-photosite mirrored border that keeps the Bayer parity.
struct Padded {
    int w = 0, h = 0, stride = 0;
    std::vector<float> v;
    float* row(int y) { return v.data() + static_cast<size_t>(y + 2) * stride + 2; }
    const float* row(int y) const { return v.data() + static_cast<size_t>(y + 2) * stride + 2; }
};

inline int mirror(int i, int n) { return i < 0 ? -i : (i >= n ? 2 * (n - 1) - i : i); }

void fill_border(Padded& p) {
    for (int y = 0; y < p.h; ++y) {
        float* r = p.row(y);
        r[-1] = r[1];
        r[-2] = r[2];
        r[p.w] = r[p.w - 2];
        r[p.w + 1] = r[p.w - 3];
    }
    for (int k = 1; k <= 2; ++k) {
        std::memcpy(p.row(-k) - 2, p.row(mirror(-k, p.h)) - 2, sizeof(float) * p.stride);
        std::memcpy(p.row(p.h - 1 + k) - 2, p.row(mirror(p.h - 1 + k, p.h)) - 2, sizeof(float) * p.stride);
    }
}

void demosaic_rows(const Padded& p, Demosaic method, int y0, int y1, float* rgb) {
    const int s = p.stride;
    for (int y = y0; y < y1; ++y) {
        const float* r = p.row(y);
        float* o = rgb + static_cast<size_t>(y) * p.w * 3;
        const bool even_y = (y & 1) == 0;
        for (int x = 0; x < p.w; ++x) {
            const float* c = r + x;
            const float C = c[0];
            const float N = c[-s], S = c[s], W = c[-1], E = c[1];
            const float diag = c[-s - 1] + c[-s + 1] + c[s - 1] + c[s + 1];
            const bool even_x = (x & 1) == 0;
            float R, G, B;
            if (method == Demosaic::kBilinear) {
                const float cross = 0.25f * (N + S + W + E), d4 = 0.25f * diag;
                if (even_y && even_x) { R = C; G = cross; B = d4; }
                else if (!even_y && !even_x) { B = C; G = cross; R = d4; }
                else if (even_y) { G = C; R = 0.5f * (W + E); B = 0.5f * (N + S); }
                else { G = C; B = 0.5f * (W + E); R = 0.5f * (N + S); }
            } else {
                // Malvar, He and Cutler (2004), 5x5 gradient-corrected kernels.
                const float N2 = c[-2 * s], S2 = c[2 * s], W2 = c[-2], E2 = c[2];
                const float ring = N2 + S2 + W2 + E2;
                if (even_x == even_y) {  // R or B site
                    const float g = (4 * C + 2 * (N + S + W + E) - ring) * 0.125f;
                    const float other = (6 * C + 2 * diag - 1.5f * ring) * 0.125f;
                    G = g;
                    if (even_y) { R = C; B = other; } else { B = C; R = other; }
                } else {
                    const float horiz = (5 * C + 4 * (W + E) - diag - (W2 + E2) + 0.5f * (N2 + S2)) * 0.125f;
                    const float vert = (5 * C + 4 * (N + S) - diag - (N2 + S2) + 0.5f * (W2 + E2)) * 0.125f;
                    G = C;
                    if (even_y) { R = horiz; B = vert; }  // green on a red row
                    else { B = horiz; R = vert; }         // green on a blue row
                }
            }
            o[3 * x] = R;
            o[3 * x + 1] = G;
            o[3 * x + 2] = B;
        }
    }
}

struct Taps {
    std::vector<int> start;
    std::vector<int> count;
    std::vector<float> w;  // count[i] weights from offset i * max_taps
    int max_taps = 0;
};

// Triangle filter widened by the shrink ratio: area-like when shrinking,
// bilinear when enlarging.
Taps make_taps(int src, int dst) {
    Taps t;
    const double scale = static_cast<double>(src) / dst;
    const double radius = std::max(1.0, scale);
    t.max_taps = static_cast<int>(std::ceil(radius)) * 2 + 2;
    t.start.resize(dst);
    t.count.resize(dst);
    t.w.assign(static_cast<size_t>(dst) * t.max_taps, 0.0f);
    for (int i = 0; i < dst; ++i) {
        double center = (i + 0.5) * scale - 0.5;
        int a = static_cast<int>(std::floor(center - radius)) + 1;
        int b = static_cast<int>(std::ceil(center + radius)) - 1;
        a = std::max(a, 0);
        b = std::min(b, src - 1);
        double sum = 0;
        int n = 0;
        for (int j = a; j <= b && n < t.max_taps; ++j, ++n) {
            double wt = std::max(0.0, 1.0 - std::fabs(j - center) / radius);
            t.w[static_cast<size_t>(i) * t.max_taps + n] = static_cast<float>(wt);
            sum += wt;
        }
        if (sum <= 0) {
            n = 1;
            a = std::clamp(static_cast<int>(std::lround(center)), 0, src - 1);
            t.w[static_cast<size_t>(i) * t.max_taps] = 1.0f;
            sum = 1;
        }
        for (int k = 0; k < n; ++k) t.w[static_cast<size_t>(i) * t.max_taps + k] /= static_cast<float>(sum);
        t.start[i] = a;
        t.count[i] = n;
    }
    return t;
}

void resample_rgb(const std::vector<float>& src, int sw, int sh, std::vector<float>& dst, int dw, int dh,
                  int threads) {
    Taps tx = make_taps(sw, dw), ty = make_taps(sh, dh);
    std::vector<float> tmp(static_cast<size_t>(dw) * sh * 3);
    parallel_rows(sh, threads, [&](int y0, int y1) {
        for (int y = y0; y < y1; ++y) {
            const float* s = src.data() + static_cast<size_t>(y) * sw * 3;
            float* o = tmp.data() + static_cast<size_t>(y) * dw * 3;
            for (int x = 0; x < dw; ++x) {
                const float* wt = tx.w.data() + static_cast<size_t>(x) * tx.max_taps;
                float r = 0, g = 0, b = 0;
                for (int k = 0; k < tx.count[x]; ++k) {
                    const float* p = s + static_cast<size_t>(tx.start[x] + k) * 3;
                    r += wt[k] * p[0];
                    g += wt[k] * p[1];
                    b += wt[k] * p[2];
                }
                o[3 * x] = r;
                o[3 * x + 1] = g;
                o[3 * x + 2] = b;
            }
        }
    });
    dst.assign(static_cast<size_t>(dw) * dh * 3, 0.0f);
    parallel_rows(dh, threads, [&](int y0, int y1) {
        for (int y = y0; y < y1; ++y) {
            const float* wt = ty.w.data() + static_cast<size_t>(y) * ty.max_taps;
            float* o = dst.data() + static_cast<size_t>(y) * dw * 3;
            for (int k = 0; k < ty.count[y]; ++k) {
                const float* s = tmp.data() + static_cast<size_t>(ty.start[y] + k) * dw * 3;
                const float f = wt[k];
                for (int i = 0; i < dw * 3; ++i) o[i] += f * s[i];
            }
        }
    });
}

}  // namespace

void camera_to_rec709(float std_a_mix, float m[3][3]) {
    const double t = std::clamp(static_cast<double>(std_a_mix), 0.0, 1.0);
    double cm[9], cam_rgb[9], inv[9];
    for (int i = 0; i < 9; ++i) cm[i] = (1 - t) * kCmD65[i] + t * kCmStdA[i];
    for (int r = 0; r < 3; ++r) {
        double sum = 0;
        for (int c = 0; c < 3; ++c) {
            double v = 0;
            for (int k = 0; k < 3; ++k) v += cm[r * 3 + k] * kSrgbToXyz[k * 3 + c];
            cam_rgb[r * 3 + c] = v;
            sum += v;
        }
        for (int c = 0; c < 3; ++c) cam_rgb[r * 3 + c] /= sum;  // white balanced white stays white
    }
    if (!invert3(cam_rgb, inv)) {
        for (int i = 0; i < 9; ++i) inv[i] = (i % 4 == 0) ? 1.0 : 0.0;
    }
    for (int r = 0; r < 3; ++r)
        for (int c = 0; c < 3; ++c) m[r][c] = static_cast<float>(inv[r * 3 + c]);
}

float rec709_oetf(float x) {
    x = std::clamp(x, 0.0f, 1.0f);
    return x < 0.018f ? 4.5f * x : 1.099f * std::pow(x, 0.45f) - 0.099f;
}

float log_oetf(float x) {
    constexpr float kStops = 13.0f;
    x = std::max(x, std::exp2(-kStops));
    return std::clamp((std::log2(x) + kStops) / kStops, 0.0f, 1.0f);
}

float hlg_oetf(float x) {
    constexpr float a = 0.17883277f, b = 0.28466892f, c = 0.55991073f;
    x = std::clamp(x, 0.0f, 1.0f);
    return x <= 1.0f / 12.0f ? std::sqrt(3.0f * x) : a * std::log(12.0f * x - b) + c;
}

namespace {

// Chromaticity of a light at t kelvin: CIE daylight locus from 4000 K, Planckian
// locus below (Kim et al. cubic spline).
void locus_xy(double t, double& x, double& y) {
    if (t >= 4000.0) {
        x = t <= 7000.0 ? -4.6070e9 / (t * t * t) + 2.9678e6 / (t * t) + 0.09911e3 / t + 0.244063
                        : -2.0064e9 / (t * t * t) + 1.9018e6 / (t * t) + 0.24748e3 / t + 0.237040;
        y = -3.0 * x * x + 2.870 * x - 0.275;
    } else {
        x = -0.2661239e9 / (t * t * t) - 0.2343589e6 / (t * t) + 0.8776956e3 / t + 0.179910;
        y = t <= 2222.0 ? -1.1063814 * x * x * x - 1.34811020 * x * x + 2.18555832 * x - 0.20219683
                        : -0.9549476 * x * x * x - 1.37418593 * x * x + 2.09137015 * x - 0.16748867;
    }
}

void xy_to_uv(double x, double y, double& u, double& v) {
    const double d = -2.0 * x + 12.0 * y + 3.0;
    u = 4.0 * x / d;
    v = 6.0 * y / d;
}

}  // namespace

void white_balance_for(float kelvin, float tint, float wb[3], float& std_a_mix) {
    const double t = std::clamp(static_cast<double>(kelvin), 2000.0, 12000.0);
    double x, y, u, v, x2, y2, u2, v2;
    locus_xy(t, x, y);
    xy_to_uv(x, y, u, v);
    // Tint: along the normal of the locus in CIE 1960 uv, + towards green (up in v).
    locus_xy(t * 1.01, x2, y2);
    xy_to_uv(x2, y2, u2, v2);
    const double tu = u2 - u, tv = v2 - v, tl = std::hypot(tu, tv);
    if (tl > 0) {
        double nu = -tv / tl, nv = tu / tl;
        if (nv < 0) {
            nu = -nu;
            nv = -nv;
        }
        const double duv = std::clamp(static_cast<double>(tint), -100.0, 100.0) / 100.0 * 0.02;
        u += duv * nu;
        v += duv * nv;
    }
    const double d = 2.0 * u - 8.0 * v + 4.0;
    x = 3.0 * u / d;
    y = 2.0 * v / d;
    const double xyz[3] = {x / y, 1.0, (1.0 - x - y) / y};
    // Matrices mixed by inverse temperature between D65 (6504 K) and A (2856 K).
    const double mired = 1e6 / t, m65 = 1e6 / 6504.0, ma = 1e6 / 2856.0;
    const double mix = std::clamp((mired - m65) / (ma - m65), 0.0, 1.0);
    double cam[3];
    for (int r = 0; r < 3; ++r) {
        cam[r] = 0;
        for (int k = 0; k < 3; ++k) cam[r] += ((1 - mix) * kCmD65[r * 3 + k] + mix * kCmStdA[r * 3 + k]) * xyz[k];
    }
    for (int k = 0; k < 3; ++k) wb[k] = static_cast<float>(cam[1] / std::max(1e-6, cam[k]));
    wb[1] = 1.0f;
    std_a_mix = static_cast<float>(mix);
}

bool develop_linear(const Bayer& frame, const Clip& clip, const DevelopParams& p, const Calibration* cal,
                    std::vector<float>& rgb, int& w, int& h) {
    const int fw = frame.width, fh = frame.height;
    if (fw < 4 || fh < 4 || frame.linear14.size() != static_cast<size_t>(fw) * fh) return false;
    const bool cal_fits = cal && cal->width == fw && cal->height == fh;
    const size_t n = static_cast<size_t>(fw) * fh;
    const float* dark = (cal_fits && p.use_dark && cal->dark.size() == n) ? cal->dark.data() : nullptr;
    const uint8_t* hot = (cal_fits && p.use_hot && cal->hot.size() == n) ? cal->hot.data() : nullptr;
    const LensCorrection* lens = (p.lens && p.lens->any()) ? p.lens : nullptr;
    const bool lens_vig = lens && p.lens_vignetting && lens->has_vignetting;
    const bool lens_dist = lens && p.lens_distortion && lens->has_distortion;
    const bool lens_ca = lens && p.lens_ca && lens->has_ca;
    std::vector<float> lens_gain;
    if (lens_vig) lens_gain = lens_vignette_map(clip, *lens, p.lens_vignetting_amount, fw, fh, p.threads);
    const float* vig = nullptr;
    if (lens_vig) {
        vig = lens_gain.data();
    } else if (cal_fits && p.use_vignette && cal->vignette.size() == n) {
        vig = cal->vignette.data();
    }
    const float black = clip.black;
    const float inv_span = 1.0f / std::max(1.0f, clip.white - black);

    // 1. Normalise: dark frame, black, white; clip at sensor white.
    Padded plane;
    plane.w = fw;
    plane.h = fh;
    plane.stride = fw + 4;
    plane.v.assign(static_cast<size_t>(plane.stride) * (fh + 4), 0.0f);
    parallel_rows(fh, p.threads, [&](int y0, int y1) {
        for (int y = y0; y < y1; ++y) {
            float* o = plane.row(y);
            const size_t base = static_cast<size_t>(y) * fw;
            for (int x = 0; x < fw; ++x) {
                float v = frame.linear14[base + x];
                float b = dark ? dark[base + x] : black;
                o[x] = std::min(1.0f, (v - b) * inv_span);
            }
        }
    });
    // 2. Hot photosites: median of the same-colour neighbours.
    if (hot) {
        std::vector<float> flat(n);
        for (int y = 0; y < fh; ++y) std::memcpy(&flat[static_cast<size_t>(y) * fw], plane.row(y), sizeof(float) * fw);
        for (int y = 0; y < fh; ++y)
            for (int x = 0; x < fw; ++x)
                if (hot[static_cast<size_t>(y) * fw + x]) plane.row(y)[x] = med8_same_colour(flat.data(), fw, fh, x, y);
    }
    // 3. Vignetting gain (lens tags on the full frame, else the calibration's).
    if (vig) {
        for (int y = 0; y < fh; ++y) {
            float* o = plane.row(y);
            for (int x = 0; x < fw; ++x) o[x] = std::min(1.0f, o[x] * vig[static_cast<size_t>(y) * fw + x]);
        }
    }
    fill_border(plane);

    // 4. Demosaic, 5. white balance with highlight clip, colour matrix, exposure.
    std::vector<float> full(n * 3);
    float m[3][3];
    camera_to_rec709(p.std_a_mix, m);
    float wmin = std::max(1e-3f, std::min({p.wb[0], p.wb[1], p.wb[2]}));
    const float wb[3] = {p.wb[0] / wmin, p.wb[1] / wmin, p.wb[2] / wmin};
    const float gain = std::exp2(p.exposure_ev);
    parallel_rows(fh, p.threads, [&](int y0, int y1) { demosaic_rows(plane, p.demosaic, y0, y1, full.data()); });
    // 4b. Lens distortion and lateral CA, per camera channel, before the matrix mixes them.
    if (lens_dist || lens_ca) lens_remap(clip, *lens, lens_dist, lens_ca, fw, fh, p.threads, full);
    parallel_rows(fh, p.threads, [&](int y0, int y1) {
        for (size_t i = static_cast<size_t>(y0) * fw; i < static_cast<size_t>(y1) * fw; ++i) {
            float* px = &full[i * 3];
            // A clipped photosite reads 1.0 in every channel once balanced: white, not pink.
            float r = std::min(1.0f, px[0] * wb[0]);
            float g = std::min(1.0f, px[1] * wb[1]);
            float b = std::min(1.0f, px[2] * wb[2]);
            px[0] = gain * (m[0][0] * r + m[0][1] * g + m[0][2] * b);
            px[1] = gain * (m[1][0] * r + m[1][1] * g + m[1][2] * b);
            px[2] = gain * (m[2][0] * r + m[2][1] * g + m[2][2] * b);
        }
    });

    // 6. Scale.
    const int ow = p.out_width > 0 ? p.out_width : fw;
    const int oh = p.out_height > 0 ? p.out_height : fh;
    if (ow == fw && oh == fh) {
        rgb.swap(full);
    } else {
        resample_rgb(full, fw, fh, rgb, ow, oh, p.threads);
    }
    w = ow;
    h = oh;
    return true;
}

namespace {

// 65536-entry table of the user curve (straight lines between the points, flat
// outside them); empty when the curve is the identity.
std::vector<uint16_t> user_curve_table(const std::vector<std::pair<float, float>>& pts_in) {
    std::vector<std::pair<float, float>> pts;
    for (const auto& q : pts_in)
        if (std::isfinite(q.first) && std::isfinite(q.second))
            pts.emplace_back(std::clamp(q.first, 0.0f, 1.0f), std::clamp(q.second, 0.0f, 1.0f));
    std::sort(pts.begin(), pts.end());
    bool identity = true;
    for (const auto& q : pts) identity = identity && std::fabs(q.first - q.second) < 1e-6f;
    if (pts.empty() || identity) return {};
    std::vector<uint16_t> t(65536);
    size_t k = 0;
    for (int i = 0; i < 65536; ++i) {
        float x = i / 65535.0f, y;
        while (k + 1 < pts.size() && pts[k + 1].first < x) ++k;
        if (x <= pts.front().first) y = pts.front().second;
        else if (x >= pts.back().first) y = pts.back().second;
        else {
            const auto& a = pts[k];
            const auto& b = pts[k + 1];
            y = b.first > a.first ? a.second + (b.second - a.second) * (x - a.first) / (b.first - a.first) : b.second;
        }
        t[i] = static_cast<uint16_t>(std::lround(std::clamp(y, 0.0f, 1.0f) * 65535.0f));
    }
    return t;
}

}  // namespace

bool develop_rgb16(const Bayer& frame, const Clip& clip, const DevelopParams& p, const Calibration* cal,
                   std::vector<uint16_t>& rgb16, int& w, int& h) {
    std::vector<float> lin;
    if (!develop_linear(frame, clip, p, cal, lin, w, h)) return false;
    // Tone curve through a table: 64k steps over 0..1 linear are finer than a 16-bit output.
    constexpr int kLut = 1 << 16;
    auto build_lut = [](float (*curve)(float)) {
        std::vector<uint16_t> t(kLut + 1);
        for (int i = 0; i <= kLut; ++i)
            t[i] = static_cast<uint16_t>(std::lround(curve(static_cast<float>(i) / kLut) * 65535.0f));
        return t;
    };
    // Function-local statics: built once, thread-safe (several clips may develop at once).
    static const std::vector<uint16_t> lut709 = build_lut(rec709_oetf);
    static const std::vector<uint16_t> lutlog = build_lut(log_oetf);
    static const std::vector<uint16_t> luthlg = build_lut(hlg_oetf);
    const std::vector<uint16_t>* lut = nullptr;
    if (p.curve == ToneCurve::kRec709) lut = &lut709;
    if (p.curve == ToneCurve::kLog) lut = &lutlog;
    if (p.curve == ToneCurve::kHlg) lut = &luthlg;
    rgb16.resize(lin.size());
    const bool log_curve = p.curve == ToneCurve::kLog;
    parallel_rows(h, p.threads, [&](int y0, int y1) {
        for (size_t i = static_cast<size_t>(y0) * w * 3; i < static_cast<size_t>(y1) * w * 3; ++i) {
            float x = std::clamp(lin[i], 0.0f, 1.0f);
            if (!lut) {
                rgb16[i] = static_cast<uint16_t>(std::lround(x * 65535.0f));
            } else if (log_curve && x < 1.0f / 4096.0f) {
                // The log curve is steep in the shadows: computed, not read from the table.
                rgb16[i] = static_cast<uint16_t>(std::lround(log_oetf(x) * 65535.0f));
            } else {
                float f = x * kLut;
                int k = std::min(static_cast<int>(f), kLut - 1);
                float t = f - k;
                rgb16[i] = static_cast<uint16_t>(std::lround((*lut)[k] + ((*lut)[k + 1] - (*lut)[k]) * t));
            }
        }
    });
    std::vector<uint16_t> user = user_curve_table(p.user_curve);
    if (!user.empty()) {
        parallel_rows(h, p.threads, [&](int y0, int y1) {
            for (size_t i = static_cast<size_t>(y0) * w * 3; i < static_cast<size_t>(y1) * w * 3; ++i)
                rgb16[i] = user[rgb16[i]];
        });
    }
    return true;
}

bool rgb16_to_p010(const uint16_t* rgb16, int w, int h, uint8_t* out, size_t out_len) {
    if (w <= 0 || h <= 0 || (w & 1) || (h & 1) || out_len < static_cast<size_t>(w) * h * 3) return false;
    constexpr float kr = 0.2126f, kb = 0.0722f, kg = 1.0f - kr - kb;
    auto put = [&](size_t word, float v) {
        int q = std::clamp(static_cast<int>(std::lround(v)), 0, 1023) << 6;
        out[2 * word] = static_cast<uint8_t>(q & 0xFF);
        out[2 * word + 1] = static_cast<uint8_t>(q >> 8);
    };
    const size_t y_words = static_cast<size_t>(w) * h;
    for (int y = 0; y < h; y += 2) {
        for (int x = 0; x < w; x += 2) {
            float cb = 0, cr = 0;
            for (int dy = 0; dy < 2; ++dy) {
                for (int dx = 0; dx < 2; ++dx) {
                    const uint16_t* p = rgb16 + (static_cast<size_t>(y + dy) * w + x + dx) * 3;
                    float r = p[0] / 65535.0f, g = p[1] / 65535.0f, b = p[2] / 65535.0f;
                    float yy = kr * r + kg * g + kb * b;
                    put(static_cast<size_t>(y + dy) * w + x + dx, 64.0f + 876.0f * yy);
                    cb += (b - yy) / (2.0f * (1.0f - kb));
                    cr += (r - yy) / (2.0f * (1.0f - kr));
                }
            }
            size_t c = y_words + (static_cast<size_t>(y / 2) * (w / 2) + x / 2) * 2;
            put(c, 512.0f + 896.0f * cb * 0.25f);
            put(c + 1, 512.0f + 896.0f * cr * 0.25f);
        }
    }
    return true;
}

// ---- DNG ----

namespace {

struct TiffEntry {
    uint16_t tag, type;
    uint32_t count;
    std::vector<uint8_t> data;
};

void le16(std::vector<uint8_t>& b, uint16_t v) {
    b.push_back(static_cast<uint8_t>(v));
    b.push_back(static_cast<uint8_t>(v >> 8));
}
void le32(std::vector<uint8_t>& b, uint32_t v) {
    for (int i = 0; i < 4; ++i) b.push_back(static_cast<uint8_t>(v >> (8 * i)));
}

struct EntryList {
    std::vector<TiffEntry> e;
    void shorts(uint16_t tag, std::initializer_list<uint16_t> v) {
        TiffEntry t{tag, 3, static_cast<uint32_t>(v.size()), {}};
        for (auto x : v) le16(t.data, x);
        e.push_back(std::move(t));
    }
    void shorts(uint16_t tag, const std::vector<uint16_t>& v) {
        TiffEntry t{tag, 3, static_cast<uint32_t>(v.size()), {}};
        for (auto x : v) le16(t.data, x);
        e.push_back(std::move(t));
    }
    void longs(uint16_t tag, std::initializer_list<uint32_t> v) {
        TiffEntry t{tag, 4, static_cast<uint32_t>(v.size()), {}};
        for (auto x : v) le32(t.data, x);
        e.push_back(std::move(t));
    }
    void bytes(uint16_t tag, std::initializer_list<uint8_t> v) {
        TiffEntry t{tag, 1, static_cast<uint32_t>(v.size()), std::vector<uint8_t>(v)};
        e.push_back(std::move(t));
    }
    void ascii(uint16_t tag, const std::string& s) {
        TiffEntry t{tag, 2, static_cast<uint32_t>(s.size() + 1), std::vector<uint8_t>(s.begin(), s.end())};
        t.data.push_back(0);
        e.push_back(std::move(t));
    }
    void srationals(uint16_t tag, const double* v, int n, int den = 10000) {
        TiffEntry t{tag, 10, static_cast<uint32_t>(n), {}};
        for (int i = 0; i < n; ++i) {
            le32(t.data, static_cast<uint32_t>(static_cast<int32_t>(std::lround(v[i] * den))));
            le32(t.data, static_cast<uint32_t>(den));
        }
        e.push_back(std::move(t));
    }
    void rationals(uint16_t tag, const double* v, int n, int den = 1000000) {
        TiffEntry t{tag, 5, static_cast<uint32_t>(n), {}};
        for (int i = 0; i < n; ++i) {
            le32(t.data, static_cast<uint32_t>(std::lround(v[i] * den)));
            le32(t.data, static_cast<uint32_t>(den));
        }
        e.push_back(std::move(t));
    }
};

inline uint8_t bcd(unsigned v) { return static_cast<uint8_t>(((v / 10) << 4) | (v % 10)); }

}  // namespace

bool build_dng(const Clip& clip, const Bayer& frame, const DngOptions& opt, std::vector<uint8_t>& out,
               int& bits_per_sample, std::string& err) {
    const int w = frame.width, h = frame.height;
    const size_t n = static_cast<size_t>(w) * h;
    if (w <= 0 || h <= 0 || frame.codes.size() != n) {
        err = "frame not decoded";
        return false;
    }
    // Exact numbers: what the camera wrote, plus the table that makes them linear.
    std::vector<uint16_t> samples(n);
    std::vector<uint16_t> table;
    if (clip.packing == Packing::kCraw2) {
        std::vector<uint16_t> curve = sony_curve(clip.curve);
        table.resize(2048);
        for (int p = 0; p < 2048; ++p) table[p] = curve[p << 1];
        for (size_t i = 0; i < n; ++i) samples[i] = frame.codes[i] & 0x7FF;
        bits_per_sample = 12;
    } else {
        bool low_bits_zero = std::all_of(frame.codes.begin(), frame.codes.end(),
                                         [](uint16_t v) { return (v & 3) == 0; });
        if (low_bits_zero) {
            table.resize(4096);
            for (int i = 0; i < 4096; ++i) table[i] = static_cast<uint16_t>(i << 2);
            for (size_t i = 0; i < n; ++i) samples[i] = frame.codes[i] >> 2;
            bits_per_sample = 12;
        } else {
            samples = frame.codes;
            bits_per_sample = 16;
        }
    }
    std::vector<uint8_t> pixels;
    if (bits_per_sample == 12) {
        const size_t row_bytes = (static_cast<size_t>(w) * 12 + 7) / 8;
        pixels.assign(row_bytes * h, 0);
        for (int y = 0; y < h; ++y) {
            uint8_t* o = pixels.data() + row_bytes * y;
            const uint16_t* s = samples.data() + static_cast<size_t>(y) * w;
            for (int x = 0; x + 1 < w; x += 2, o += 3) {
                o[0] = static_cast<uint8_t>(s[x] >> 4);
                o[1] = static_cast<uint8_t>(((s[x] & 0xF) << 4) | (s[x + 1] >> 8));
                o[2] = static_cast<uint8_t>(s[x + 1] & 0xFF);
            }
            if (w & 1) {
                o[0] = static_cast<uint8_t>(s[w - 1] >> 4);
                o[1] = static_cast<uint8_t>((s[w - 1] & 0xF) << 4);
            }
        }
    } else {
        pixels.resize(n * 2);
        for (size_t i = 0; i < n; ++i) {
            pixels[2 * i] = static_cast<uint8_t>(samples[i]);
            pixels[2 * i + 1] = static_cast<uint8_t>(samples[i] >> 8);
        }
    }

    EntryList L;
    L.longs(254, {0});
    L.longs(256, {static_cast<uint32_t>(w)});
    L.longs(257, {static_cast<uint32_t>(h)});
    L.shorts(258, {static_cast<uint16_t>(bits_per_sample)});
    L.shorts(259, {1});
    L.shorts(262, {32803});
    L.ascii(271, "Sony");
    L.ascii(272, opt.model);
    L.longs(273, {0});  // strip offset, set below
    L.shorts(274, {1});
    L.shorts(277, {1});
    L.longs(278, {static_cast<uint32_t>(h)});
    L.longs(279, {static_cast<uint32_t>(pixels.size())});
    L.shorts(284, {1});
    L.ascii(305, "BIONZ Look Lab");
    L.shorts(33421, {2, 2});
    L.bytes(33422, {0, 1, 1, 2});
    L.bytes(50706, {1, 4, 0, 0});
    L.bytes(50707, {1, 1, 0, 0});
    L.ascii(50708, "Sony " + opt.model);
    if (!table.empty()) L.shorts(50712, table);
    L.longs(50714, {static_cast<uint32_t>(std::lround(clip.black))});
    L.longs(50717, {static_cast<uint32_t>(std::lround(clip.white))});
    L.srationals(50721, kCmStdA, 9);
    L.srationals(50722, kCmD65, 9);
    double neutral[3] = {opt.neutral[0], opt.neutral[1], opt.neutral[2]};
    L.rationals(50728, neutral, 3);
    L.shorts(50778, {17});
    L.shorts(50779, {21});
    // CinemaDNG: SMPTE time code of this frame, and the frame rate.
    const uint32_t fps_int = std::max<uint32_t>(1, static_cast<uint32_t>(
        std::lround(static_cast<double>(opt.fps_num) / std::max<uint32_t>(1, opt.fps_den))));
    const uint32_t fi = opt.frame_index;
    const uint32_t secs = fi / fps_int;
    L.bytes(51043, {bcd(fi % fps_int), bcd(secs % 60), bcd((secs / 60) % 60), bcd((secs / 3600) % 24), 0, 0, 0, 0});
    {
        TiffEntry t{51044, 10, 1, {}};
        le32(t.data, opt.fps_num);
        le32(t.data, std::max<uint32_t>(1, opt.fps_den));
        L.e.push_back(std::move(t));
    }
    std::sort(L.e.begin(), L.e.end(), [](const TiffEntry& a, const TiffEntry& b) { return a.tag < b.tag; });

    const uint32_t ifd_off = 8;
    const uint32_t nent = static_cast<uint32_t>(L.e.size());
    uint32_t blob_off = ifd_off + 2 + 12 * nent + 4;
    std::vector<uint8_t> blobs;
    std::vector<uint32_t> value_field(nent);
    for (uint32_t i = 0; i < nent; ++i) {
        auto& t = L.e[i];
        if (t.data.size() <= 4) continue;
        value_field[i] = blob_off + static_cast<uint32_t>(blobs.size());
        blobs.insert(blobs.end(), t.data.begin(), t.data.end());
        if (blobs.size() & 1) blobs.push_back(0);
    }
    const uint32_t strip_off = blob_off + static_cast<uint32_t>(blobs.size());
    out.clear();
    out.reserve(strip_off + pixels.size());
    out.push_back('I');
    out.push_back('I');
    le16(out, 42);
    le32(out, ifd_off);
    le16(out, static_cast<uint16_t>(nent));
    for (uint32_t i = 0; i < nent; ++i) {
        auto& t = L.e[i];
        le16(out, t.tag);
        le16(out, t.type);
        le32(out, t.count);
        if (t.tag == 273) {
            le32(out, strip_off);
        } else if (t.data.size() <= 4) {
            std::vector<uint8_t> v(t.data);
            v.resize(4, 0);
            out.insert(out.end(), v.begin(), v.end());
        } else {
            le32(out, value_field[i]);
        }
    }
    le32(out, 0);
    out.insert(out.end(), blobs.begin(), blobs.end());
    out.insert(out.end(), pixels.begin(), pixels.end());
    return true;
}

bool write_dng(const Clip& clip, const Bayer& frame, const DngOptions& opt, const std::string& path,
               std::string& err) {
    std::vector<uint8_t> buf;
    int bits = 0;
    if (!build_dng(clip, frame, opt, buf, bits, err)) return false;
    std::string tmp = path + ".part";
    FILE* f = std::fopen(tmp.c_str(), "wb");
    if (!f) {
        err = "cannot create " + path;
        return false;
    }
    bool ok = std::fwrite(buf.data(), 1, buf.size(), f) == buf.size();
    ok = (std::fclose(f) == 0) && ok;
    if (!ok || std::rename(tmp.c_str(), path.c_str()) != 0) {
        std::remove(tmp.c_str());
        err = "cannot write " + path;
        return false;
    }
    return true;
}

}  // namespace rawvideo
