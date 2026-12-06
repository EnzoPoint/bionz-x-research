// RAW video engine of Look Lab: reads the clips the camera-side RAW mods
// write to the card, decodes their frames and develops them on the CPU.
//
// Clip layouts read here (all little-endian):
//   RAW1     A:/RAW1/Snnn/RAW1_nnn.BIN + RAW1_nnn.HDR: one frame, 512-byte
//            "RAW1HDR1" header next to it.
//   RAWLOOP  A:/RAWLOOP/Cnnn/CLIP.HDR (same 512-byte header), INDEX.CSV (one
//            row per frame, times in ms), Vnnn.BIN (one frame per file).
//   RawLive  A:/RAWLIVE/Cnnnn/F*.RLF: 4096-byte "RLF1" header page (frame
//            table, CRC-32 over its first 4092 bytes), then up to 64 frames.
// Frame packings: type 2 = cRAW2 (Sony ARW 2.3 blocks, one byte per photosite,
// 11-bit codes read through Sony's tone curve to 14-bit linear), type 0 = one
// little-endian 16-bit word per photosite, already 14-bit linear.
// The colour filter is RGGB. Black is 512 and white 16300 in 14-bit units.
//
// Nothing here touches the camera: it only reads files already copied off
// the card (or read through a card reader).
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace rawvideo {

enum class ClipKind : int { kRaw1 = 0, kRawLoop = 1, kRawLive = 2 };
enum class Packing : int { kRaw16 = 0, kCraw2 = 2 };

// Sony's ARW tone curve tag 0x7010. The real curve of the video path is not
// known yet; RawLive headers carry their own and override this.
constexpr uint16_t kDefaultToneCurve[4] = {8000, 10400, 12900, 14100};
constexpr float kBlack14 = 512.0f;
constexpr float kWhite14 = 16300.0f;  // measured peak of clipped A6400 photosites

struct FrameRef {
    std::string path;       // file holding the frame
    uint64_t offset = 0;    // frame start inside that file
    uint32_t bytes = 0;     // bytes the frame takes (line_bytes * lines)
    int64_t t_us = -1;      // capture time from the clip start, -1 unknown
    uint32_t seq = 0;       // sensor frame number (RawLive) or frame index
    uint32_t lost_before = 0;
    bool complete = false;  // the file holds the whole frame and the camera said it was written
};

struct Clip {
    ClipKind kind = ClipKind::kRaw1;
    Packing packing = Packing::kRaw16;
    int width = 0;           // photosites per line
    int height = 0;          // lines
    uint32_t line_bytes = 0;
    uint16_t curve[4] = {kDefaultToneCurve[0], kDefaultToneCurve[1], kDefaultToneCurve[2],
                         kDefaultToneCurve[3]};
    bool curve_from_clip = false;
    float black = kBlack14;
    float white = kWhite14;
    uint32_t fps_num = 0;    // 0 when the clip does not say (RAW1, RAWLOOP)
    uint32_t fps_den = 1;
    uint32_t lost_frames = 0;  // frames the camera reported lost
    bool emulator = false;     // written by the emulator, not a camera
    std::string build;         // camera build string from the header
    std::string name;          // mod name from the header
    // Where the stored lines sit in the full sensor frame (RawLive V56 "RL56"
    // words at header bytes 2352..2367: band first line, band lines, frame
    // lines). Without them the stored frame is the full frame.
    int full_width = 0;        // 0 = width
    int full_height = 0;       // 0 = height
    int band_first_line = 0;
    std::vector<FrameRef> frames;
    size_t complete_frames() const;
};

// path: a RAW1_nnn.BIN or .HDR file, or a RAWLOOP / RawLive clip folder.
// Returns false with a short English reason in err.
bool open_clip(const std::string& path, Clip& clip, std::string& err);

// One decoded frame. sensor holds the 14-bit linear values (RGGB), codes the
// exact numbers the sensor path stored: 11-bit cRAW2 codes, or the raw 16-bit
// words for type 0. Both are width * height.
struct Bayer {
    int width = 0;
    int height = 0;
    std::vector<uint16_t> linear14;
    std::vector<uint16_t> codes;
    // RawLive: 32-byte cells the sensor never wrote (still the mod's fill
    // pattern), replaced by the same cell two lines away; see decode_frame.
    uint32_t unwritten_cells = 0;
};

// Decodes one frame already in memory (len >= line_bytes * height). For a
// RawLive clip, cells still holding the fill pattern the mod writes before
// the sensor (word at frame byte o = (o * 0x9E3779B1) ^ 0x5E471E00) are
// replaced by the same-colour cell two lines up (or down) and counted in
// Bayer::unwritten_cells; the real lines are kept as they are.
bool decode_frame(const Clip& clip, const uint8_t* data, size_t len, Bayer& out, std::string& err);
// Reads frame `index` of the clip from its file and decodes it.
bool read_frame(const Clip& clip, size_t index, Bayer& out, std::string& err);

// cRAW2 rows: data holds `rows` lines, `stride` bytes apart; the first `width`
// bytes of each line are decoded (width is a multiple of 32).
void craw2_decode_rows(const uint8_t* data, size_t stride, int width, int rows, uint16_t* codes_out);
// Inverse, for tests: codes (width multiple of 32) to cRAW2 bytes, Sony's
// choices (last max, first min, rounded deltas), as chaine/craw2.py.
void craw2_encode_rows(const uint16_t* codes, int width, int rows, uint8_t* out);
// Sony curve from tag 0x7010 values; size 4096, code p reads curve[p << 1].
std::vector<uint16_t> sony_curve(const uint16_t tag[4]);

// Sensor calibration (corrections), all optional.
struct Calibration {
    int width = 0;
    int height = 0;
    std::vector<float> dark;        // mean dark frame, 14-bit units, empty = off
    std::vector<uint8_t> hot;       // 1 = hot photosite, empty = off
    std::vector<float> vignette;    // per-photosite gain, empty = off
};

// Dark frames (lens capped, same ISO and shutter): mean frame and hot-pixel
// map (photosites whose mean is z robust sigmas and at least `floor` above
// the median of their 8 same-colour neighbours).
bool build_dark_calibration(const std::vector<Bayer>& darks, Calibration& cal, float z = 12.0f,
                            float floor = 60.0f);
// Radial gain from Sony's VignettingCorrParams (tag 0x7031, the 11 useful
// values). Reading taken from darktable, not verified on video frames.
// part: half-diagonal of the video area over the photo sensor's. Centred on
// the stored frame: for a RawLive band use DevelopParams::lens instead.
void build_vignette_gain(const int16_t* params, int count, int width, int height, float part,
                         Calibration& cal);

// Lens corrections from Sony's per-shot ARW tags (SR2SubIFD, as exiftool names
// them): VignettingCorrParams 0x7031, ChromaticAberrationCorrParams 0x7035,
// DistortionCorrParams 0x7037. Each tag starts with its knot count nc (CA:
// 2 * nc, red then blue), then nc values on knots i / (nc - 1) of the radius,
// 1 = half-diagonal of the photo sensor, straight lines between knots and the
// last value beyond (darktable's reading of the same tags):
//   vignetting gain at r = 1 / 2^(0.5 - 2^(v / 8192 - 1))
//   distortion: a pixel at radius r is read at r * (1 + d / 2^14)
//   lateral CA: red (blue) is read at that radius times (1 + c / 2^21)
struct LensCorrection {
    int knots = 0;
    float vignetting[16] = {};
    float distortion[16] = {};
    float ca_red[16] = {};
    float ca_blue[16] = {};
    bool has_vignetting = false;
    bool has_distortion = false;
    bool has_ca = false;
    // Half-diagonal of the full video frame over the photo sensor's: the video
    // readout covers about 5988 x 3366 photosites centred on 6048 x 4024
    // (V42, not measured on a frame yet), so 0.946.
    float part = 0.946f;
    bool any() const { return has_vignetting || has_distortion || has_ca; }
};

// Fills `out` from the raw tag values as exiftool -n prints them (count word
// first). A null or malformed tag is left off; returns out.any().
bool lens_from_sony_tags(const int16_t* vig, int vig_len, const int16_t* ca, int ca_len, const int16_t* dist,
                         int dist_len, LensCorrection& out);
// Radius of photosite (x, y) of the stored frame, in knot units (0 centre, 1 =
// photo sensor half-diagonal), on the full frame: y is moved by the band's
// first line.
double lens_radius(const Clip& clip, const LensCorrection& lens, double x, double y);
// Value of a knot table at radius r.
double lens_table(const LensCorrection& lens, const float* table, double r);
// Scale applied to every read radius so that the corrected picture fills the
// stored band with no empty edge (largest field of view that fits).
double lens_autoscale(const Clip& clip, const LensCorrection& lens, bool distortion, bool ca);

enum class ToneCurve : int { kLinear = 0, kRec709 = 1, kLog = 2, kHlg = 3 };
enum class Demosaic : int { kBilinear = 0, kMalvar = 1 };

struct DevelopParams {
    float wb[3] = {2.4609f, 1.0f, 1.5078f};  // camera RGB multipliers, A6400 daylight
    float exposure_ev = 0.0f;
    float std_a_mix = 0.0f;   // 0 = D65 matrix, 1 = standard illuminant A matrix
    ToneCurve curve = ToneCurve::kRec709;
    Demosaic demosaic = Demosaic::kMalvar;
    bool use_dark = true;     // each correction applies only if the calibration has it
    bool use_hot = true;
    bool use_vignette = true;
    // Lens corrections, applied when `lens` holds them (defaults on). The lens
    // vignetting replaces the calibration's vignette gain when both exist.
    const LensCorrection* lens = nullptr;
    bool lens_vignetting = true;
    bool lens_distortion = true;
    bool lens_ca = true;
    // Share of the lens vignetting removed, 0..1 (gain^amount). 1 = flat field
    // as the tags say; Sony's own JPEGs keep part of it (measured on A6400 ARW).
    float lens_vignetting_amount = 1.0f;
    // User tone curve on the encoded 0..1 values, after the curve above: (x, y)
    // points sorted by x, straight lines between them. Empty or the identity = off.
    std::vector<std::pair<float, float>> user_curve;
    int out_width = 0;        // 0 = native size
    int out_height = 0;
    int threads = 0;          // 0 = hardware concurrency
};

// Camera RGB (white balanced) to linear Rec.709/sRGB primaries, D65 white.
void camera_to_rec709(float std_a_mix, float m[3][3]);

// Linear Rec.709 RGB after demosaic, colour and exposure (no tone curve),
// interleaved, out_width x out_height. 1.0 = sensor white.
bool develop_linear(const Bayer& frame, const Clip& clip, const DevelopParams& p,
                    const Calibration* cal, std::vector<float>& rgb, int& w, int& h);
// Same, then the tone curve, as 16-bit RGB (0..65535) interleaved.
bool develop_rgb16(const Bayer& frame, const Clip& clip, const DevelopParams& p,
                   const Calibration* cal, std::vector<uint16_t>& rgb16, int& w, int& h);

float rec709_oetf(float x);
float log_oetf(float x);  // pure log2 over 13 stops, 1.0 = sensor white
// ITU-R BT.2100 HLG OETF, 1.0 = sensor white. Kept on Rec.709 primaries (as
// Sony's HLG picture profiles with the 709 colour mode).
float hlg_oetf(float x);

// Camera white balance multipliers (green 1) and the D65 / illuminant A
// matrix mix for a light of `kelvin` (2000..12000) and `tint` (-100 magenta
// .. +100 green, as the Develop screen's slider: +100 moves the white point
// 0.02 duv towards green). The light's chromaticity comes from the CIE
// daylight locus (4000 K and up) or the Planckian locus (below), the camera
// response from the A6400 colour matrices mixed by inverse temperature.
void white_balance_for(float kelvin, float tint, float wb[3], float& std_a_mix);

// 16-bit R'G'B' to P010 (BT.709, limited range, 4:2:0): Y plane of w*h 16-bit
// words, then interleaved Cb Cr at half size, each 10-bit value in the high
// bits. w and h must be even. Out size: w * h * 3 bytes.
bool rgb16_to_p010(const uint16_t* rgb16, int w, int h, uint8_t* out, size_t out_len);

struct DngOptions {
    uint32_t fps_num = 24000;
    uint32_t fps_den = 1001;
    float neutral[3] = {1.0f / 2.4609f, 1.0f, 1.0f / 1.5078f};  // AsShotNeutral
    uint32_t frame_index = 0;   // for the CinemaDNG time code
    std::string model = "ILCE-6400";
};

// Writes one frame as a DNG holding the exact numbers the camera stored:
// cRAW2 codes as 12-bit samples with a LinearizationTable to Sony's curve;
// type 0 words as 12-bit samples when their two low bits are always zero
// (table i -> 4i), 16-bit samples otherwise. Uncompressed, one strip.
bool write_dng(const Clip& clip, const Bayer& frame, const DngOptions& opt, const std::string& path,
               std::string& err);
// Same into memory.
bool build_dng(const Clip& clip, const Bayer& frame, const DngOptions& opt, std::vector<uint8_t>& out,
               int& bits_per_sample, std::string& err);

uint32_t crc32_ieee(const uint8_t* data, size_t len);

}  // namespace rawvideo
