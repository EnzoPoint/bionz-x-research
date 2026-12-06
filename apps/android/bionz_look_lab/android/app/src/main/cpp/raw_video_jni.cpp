// JNI bridge of the RAW video engine (raw_video.h) for
// com.bionz.looklab.rawvideo.RawVideoNative. A clip handle owns the parsed
// clip and its optional sensor calibration.
#include <jni.h>

#include <algorithm>
#include <memory>
#include <string>
#include <vector>

#include "raw_video.h"

namespace {

struct Session {
    rawvideo::Clip clip;
    rawvideo::Calibration cal;
    rawvideo::LensCorrection lens;  // from a reference ARW of the same lens state, empty = off
};

thread_local std::string g_last_error;

Session* session(jlong h) { return reinterpret_cast<Session*>(static_cast<intptr_t>(h)); }

std::string jstr(JNIEnv* env, jstring s) {
    if (!s) return std::string();
    const char* c = env->GetStringUTFChars(s, nullptr);
    std::string out = c ? c : "";
    if (c) env->ReleaseStringUTFChars(s, c);
    return out;
}

// Float settings from Kotlin (RawDevelopSettings.toNative): wbR, wbG, wbB,
// exposureEv, stdAMix, curve, demosaic, useDark, useHot, useVignette, then
// optionally the user curve: point count n, then n (x, y) pairs, then
// optionally the lens switches: vignetting, distortion, lateral CA (0 / 1)
// and the vignetting amount (0..1).
bool read_params(JNIEnv* env, jfloatArray arr, int out_w, int out_h, rawvideo::DevelopParams& p) {
    const jsize len = arr ? env->GetArrayLength(arr) : 0;
    if (len < 10) return false;
    std::vector<float> v(static_cast<size_t>(len));
    env->GetFloatArrayRegion(arr, 0, len, v.data());
    for (int k = 0; k < 3; ++k) p.wb[k] = std::max(0.05f, v[k]);
    p.exposure_ev = std::clamp(v[3], -8.0f, 8.0f);
    p.std_a_mix = std::clamp(v[4], 0.0f, 1.0f);
    switch (static_cast<int>(v[5])) {
        case 0: p.curve = rawvideo::ToneCurve::kLinear; break;
        case 2: p.curve = rawvideo::ToneCurve::kLog; break;
        case 3: p.curve = rawvideo::ToneCurve::kHlg; break;
        default: p.curve = rawvideo::ToneCurve::kRec709; break;
    }
    p.demosaic = static_cast<int>(v[6]) == 0 ? rawvideo::Demosaic::kBilinear : rawvideo::Demosaic::kMalvar;
    p.use_dark = v[7] != 0;
    p.use_hot = v[8] != 0;
    p.use_vignette = v[9] != 0;
    if (len > 10) {
        const int n = static_cast<int>(v[10]);
        if (n < 0 || n > 64 || 11 + 2 * n > len) return false;
        for (int k = 0; k < n; ++k) p.user_curve.emplace_back(v[11 + 2 * k], v[12 + 2 * k]);
        const int lens_at = 11 + 2 * n;
        if (len >= lens_at + 4) {
            p.lens_vignetting = v[lens_at] != 0;
            p.lens_distortion = v[lens_at + 1] != 0;
            p.lens_ca = v[lens_at + 2] != 0;
            p.lens_vignetting_amount = std::clamp(v[lens_at + 3], 0.0f, 1.0f);
        }
    }
    p.out_width = out_w;
    p.out_height = out_h;
    return true;
}

bool develop(Session* s, jint index, const rawvideo::DevelopParams& p_in, std::vector<uint16_t>& rgb16, int& w,
             int& h) {
    rawvideo::DevelopParams p = p_in;
    if (s->lens.any()) p.lens = &s->lens;
    rawvideo::Bayer frame;
    if (!rawvideo::read_frame(s->clip, static_cast<size_t>(index), frame, g_last_error)) return false;
    if (!rawvideo::develop_rgb16(frame, s->clip, p, &s->cal, rgb16, w, h)) {
        g_last_error = "develop failed";
        return false;
    }
    return true;
}

struct Plane {
    uint8_t* base = nullptr;
    size_t cap = 0;
    int row = 0, pix = 0;
    bool put(int x, int y, uint16_t v) const {
        size_t at = static_cast<size_t>(y) * row + static_cast<size_t>(x) * pix;
        if (at + 2 > cap) return false;
        base[at] = static_cast<uint8_t>(v);
        base[at + 1] = static_cast<uint8_t>(v >> 8);
        return true;
    }
};

bool plane_of(JNIEnv* env, jobject buf, jint row, jint pix, Plane& p) {
    if (!buf || row <= 0 || pix <= 0) return false;
    p.base = static_cast<uint8_t*>(env->GetDirectBufferAddress(buf));
    jlong cap = env->GetDirectBufferCapacity(buf);
    if (!p.base || cap <= 0) return false;
    p.cap = static_cast<size_t>(cap);
    p.row = row;
    p.pix = pix;
    return true;
}

}  // namespace

extern "C" {

JNIEXPORT jlong JNICALL Java_com_bionz_looklab_rawvideo_RawVideoNative_nativeOpen(JNIEnv* env, jclass,
                                                                                 jstring jpath) {
    auto s = std::make_unique<Session>();
    if (!rawvideo::open_clip(jstr(env, jpath), s->clip, g_last_error)) return 0;
    return static_cast<jlong>(reinterpret_cast<intptr_t>(s.release()));
}

JNIEXPORT void JNICALL Java_com_bionz_looklab_rawvideo_RawVideoNative_nativeClose(JNIEnv*, jclass, jlong h) {
    delete session(h);
}

JNIEXPORT jstring JNICALL Java_com_bionz_looklab_rawvideo_RawVideoNative_nativeLastError(JNIEnv* env, jclass) {
    return env->NewStringUTF(g_last_error.c_str());
}

// kind, packing, width, height, frames, complete frames, lost frames, fps num,
// fps den, black, white, emulator, curve from clip.
JNIEXPORT jintArray JNICALL Java_com_bionz_looklab_rawvideo_RawVideoNative_nativeInfo(JNIEnv* env, jclass,
                                                                                     jlong h) {
    Session* s = session(h);
    if (!s) return nullptr;
    const auto& c = s->clip;
    jint v[13] = {static_cast<jint>(c.kind), static_cast<jint>(c.packing), c.width, c.height,
                  static_cast<jint>(c.frames.size()), static_cast<jint>(c.complete_frames()),
                  static_cast<jint>(c.lost_frames), static_cast<jint>(c.fps_num), static_cast<jint>(c.fps_den),
                  static_cast<jint>(c.black), static_cast<jint>(c.white), c.emulator ? 1 : 0,
                  c.curve_from_clip ? 1 : 0};
    jintArray out = env->NewIntArray(13);
    if (out) env->SetIntArrayRegion(out, 0, 13, v);
    return out;
}

// Per frame: capture time (us, -1 unknown), sensor frame number, frames lost
// just before it, and 1 if the frame is whole on the card; 4 longs per frame.
JNIEXPORT jlongArray JNICALL Java_com_bionz_looklab_rawvideo_RawVideoNative_nativeFrames(JNIEnv* env, jclass,
                                                                                        jlong h) {
    Session* s = session(h);
    if (!s) return nullptr;
    const auto& f = s->clip.frames;
    std::vector<jlong> v;
    v.reserve(f.size() * 4);
    for (const auto& e : f) {
        v.push_back(e.t_us);
        v.push_back(e.seq);
        v.push_back(e.lost_before);
        v.push_back(e.complete ? 1 : 0);
    }
    jlongArray out = env->NewLongArray(static_cast<jsize>(v.size()));
    if (out && !v.empty()) env->SetLongArrayRegion(out, 0, static_cast<jsize>(v.size()), v.data());
    return out;
}

JNIEXPORT jstring JNICALL Java_com_bionz_looklab_rawvideo_RawVideoNative_nativeBuild(JNIEnv* env, jclass,
                                                                                    jlong h) {
    Session* s = session(h);
    return env->NewStringUTF(s ? s->clip.build.c_str() : "");
}

// 16-bit R'G'B' (little-endian words, interleaved) into a direct buffer.
// Returns the bytes written, -1 on error.
JNIEXPORT jint JNICALL Java_com_bionz_looklab_rawvideo_RawVideoNative_nativeDevelopRgb16(
    JNIEnv* env, jclass, jlong h, jint index, jfloatArray jparams, jint out_w, jint out_h, jobject out) {
    Session* s = session(h);
    rawvideo::DevelopParams p;
    if (!s || !read_params(env, jparams, out_w, out_h, p)) {
        g_last_error = "bad arguments";
        return -1;
    }
    std::vector<uint16_t> rgb16;
    int w = 0, hh = 0;
    if (!develop(s, index, p, rgb16, w, hh)) return -1;
    uint8_t* dst = out ? static_cast<uint8_t*>(env->GetDirectBufferAddress(out)) : nullptr;
    jlong cap = out ? env->GetDirectBufferCapacity(out) : 0;
    const size_t need = rgb16.size() * 2;
    if (!dst || cap < static_cast<jlong>(need)) {
        g_last_error = "output buffer too small";
        return -1;
    }
    for (size_t i = 0; i < rgb16.size(); ++i) {
        dst[2 * i] = static_cast<uint8_t>(rgb16[i]);
        dst[2 * i + 1] = static_cast<uint8_t>(rgb16[i] >> 8);
    }
    return static_cast<jint>(need);
}

// Develops frame `index` straight into the three planes of an encoder input
// Image (YCBCR_P010): 10-bit values in the high bits of little-endian words.
JNIEXPORT jboolean JNICALL Java_com_bionz_looklab_rawvideo_RawVideoNative_nativeDevelopP010(
    JNIEnv* env, jclass, jlong h, jint index, jfloatArray jparams, jint out_w, jint out_h, jobject y_buf,
    jint y_row, jint y_pix, jobject u_buf, jint u_row, jint u_pix, jobject v_buf, jint v_row, jint v_pix) {
    Session* s = session(h);
    rawvideo::DevelopParams p;
    Plane py, pu, pv;
    if (!s || (out_w & 1) || (out_h & 1) || !read_params(env, jparams, out_w, out_h, p) ||
        !plane_of(env, y_buf, y_row, y_pix, py) || !plane_of(env, u_buf, u_row, u_pix, pu) ||
        !plane_of(env, v_buf, v_row, v_pix, pv)) {
        g_last_error = "bad arguments";
        return JNI_FALSE;
    }
    std::vector<uint16_t> rgb16;
    int w = 0, hh = 0;
    if (!develop(s, index, p, rgb16, w, hh)) return JNI_FALSE;
    std::vector<uint8_t> p010(static_cast<size_t>(w) * hh * 3);
    if (!rawvideo::rgb16_to_p010(rgb16.data(), w, hh, p010.data(), p010.size())) {
        g_last_error = "P010 conversion failed";
        return JNI_FALSE;
    }
    auto word = [&](size_t i) { return static_cast<uint16_t>(p010[2 * i] | (p010[2 * i + 1] << 8)); };
    bool ok = true;
    for (int y = 0; y < hh && ok; ++y)
        for (int x = 0; x < w && ok; ++x) ok = py.put(x, y, word(static_cast<size_t>(y) * w + x));
    const size_t c0 = static_cast<size_t>(w) * hh;
    for (int y = 0; y < hh / 2 && ok; ++y) {
        for (int x = 0; x < w / 2 && ok; ++x) {
            size_t i = c0 + (static_cast<size_t>(y) * (w / 2) + x) * 2;
            ok = pu.put(x, y, word(i)) && pv.put(x, y, word(i + 1));
        }
    }
    if (!ok) g_last_error = "encoder image planes smaller than the frame";
    return ok ? JNI_TRUE : JNI_FALSE;
}

// neutral: AsShotNeutral (1 / white balance multipliers).
JNIEXPORT jboolean JNICALL Java_com_bionz_looklab_rawvideo_RawVideoNative_nativeWriteDng(
    JNIEnv* env, jclass, jlong h, jint index, jstring jpath, jint fps_num, jint fps_den, jint frame_number,
    jfloatArray jneutral) {
    Session* s = session(h);
    if (!s || fps_num <= 0 || fps_den <= 0) {
        g_last_error = "bad arguments";
        return JNI_FALSE;
    }
    rawvideo::Bayer frame;
    if (!rawvideo::read_frame(s->clip, static_cast<size_t>(index), frame, g_last_error)) return JNI_FALSE;
    rawvideo::DngOptions opt;
    opt.fps_num = static_cast<uint32_t>(fps_num);
    opt.fps_den = static_cast<uint32_t>(fps_den);
    opt.frame_index = static_cast<uint32_t>(std::max(0, static_cast<int>(frame_number)));
    if (jneutral && env->GetArrayLength(jneutral) >= 3) env->GetFloatArrayRegion(jneutral, 0, 3, opt.neutral);
    return rawvideo::write_dng(s->clip, frame, opt, jstr(env, jpath), g_last_error) ? JNI_TRUE : JNI_FALSE;
}

// White balance for a light (kelvin, tint): wbR, wbG, wbB, stdAMix.
JNIEXPORT jfloatArray JNICALL Java_com_bionz_looklab_rawvideo_RawVideoNative_nativeWhiteBalance(
    JNIEnv* env, jclass, jfloat kelvin, jfloat tint) {
    float v[4];
    rawvideo::white_balance_for(kelvin, tint, v, v[3]);
    jfloatArray out = env->NewFloatArray(4);
    if (out) env->SetFloatArrayRegion(out, 0, 4, v);
    return out;
}

// Dark frames from a lens-capped clip: mean frame and hot photosites for
// this clip. Returns the number of hot photosites, -1 on error.
JNIEXPORT jint JNICALL Java_com_bionz_looklab_rawvideo_RawVideoNative_nativeCalibrateFromDark(
    JNIEnv*, jclass, jlong h, jlong dark_h, jint max_frames) {
    Session* s = session(h);
    Session* d = session(dark_h);
    if (!s || !d) {
        g_last_error = "bad arguments";
        return -1;
    }
    std::vector<rawvideo::Bayer> darks;
    for (size_t i = 0; i < d->clip.frames.size() && static_cast<jint>(darks.size()) < std::max(1, max_frames); ++i) {
        if (!d->clip.frames[i].complete) continue;
        rawvideo::Bayer b;
        if (rawvideo::read_frame(d->clip, i, b, g_last_error)) darks.push_back(std::move(b));
    }
    if (darks.empty() || darks[0].width != s->clip.width || darks[0].height != s->clip.height) {
        g_last_error = "dark clip has no whole frame of the same size";
        return -1;
    }
    std::vector<float> vignette = std::move(s->cal.vignette);
    if (!rawvideo::build_dark_calibration(darks, s->cal)) {
        g_last_error = "calibration failed";
        return -1;
    }
    s->cal.vignette = std::move(vignette);
    return static_cast<jint>(std::count(s->cal.hot.begin(), s->cal.hot.end(), 1));
}

// Sony VignettingCorrParams (tag 0x7031) of a reference photo, same lens and focal length.
JNIEXPORT jboolean JNICALL Java_com_bionz_looklab_rawvideo_RawVideoNative_nativeSetVignette(
    JNIEnv* env, jclass, jlong h, jshortArray jparams, jfloat part) {
    Session* s = session(h);
    if (!s || !jparams) return JNI_FALSE;
    jsize n = env->GetArrayLength(jparams);
    if (n < 2 || n > 32 || part <= 0.0f || part > 2.0f) return JNI_FALSE;
    std::vector<int16_t> v(static_cast<size_t>(n));
    env->GetShortArrayRegion(jparams, 0, n, reinterpret_cast<jshort*>(v.data()));
    rawvideo::Calibration tmp;
    rawvideo::build_vignette_gain(v.data(), n, s->clip.width, s->clip.height, part, tmp);
    s->cal.width = s->clip.width;
    s->cal.height = s->clip.height;
    s->cal.vignette = std::move(tmp.vignette);
    return JNI_TRUE;
}

// Sony lens tags of a reference ARW (same lens, focal length, aperture and
// focus distance), each as exiftool -n prints it, count word first:
// VignettingCorrParams, ChromaticAberrationCorrParams, DistortionCorrParams;
// null skips one. part: half-diagonal of the full video frame over the photo
// sensor's (<= 0 keeps 0.946). Returns a bit mask of what was taken: 1
// vignetting, 2 distortion, 4 lateral CA; 0 clears the lens.
JNIEXPORT jint JNICALL Java_com_bionz_looklab_rawvideo_RawVideoNative_nativeSetLens(
    JNIEnv* env, jclass, jlong h, jshortArray jvig, jshortArray jca, jshortArray jdist, jfloat part) {
    Session* s = session(h);
    if (!s) return -1;
    auto read = [&](jshortArray a) {
        std::vector<int16_t> v;
        if (!a) return v;
        jsize n = env->GetArrayLength(a);
        if (n <= 0 || n > 64) return v;
        v.resize(static_cast<size_t>(n));
        env->GetShortArrayRegion(a, 0, n, reinterpret_cast<jshort*>(v.data()));
        return v;
    };
    const auto vig = read(jvig), ca = read(jca), dist = read(jdist);
    rawvideo::LensCorrection l;
    if (part > 0.0f && part <= 2.0f) l.part = part;
    rawvideo::lens_from_sony_tags(vig.empty() ? nullptr : vig.data(), static_cast<int>(vig.size()),
                                  ca.empty() ? nullptr : ca.data(), static_cast<int>(ca.size()),
                                  dist.empty() ? nullptr : dist.data(), static_cast<int>(dist.size()), l);
    s->lens = l;
    return (l.has_vignetting ? 1 : 0) | (l.has_distortion ? 2 : 0) | (l.has_ca ? 4 : 0);
}

}  // extern "C"
