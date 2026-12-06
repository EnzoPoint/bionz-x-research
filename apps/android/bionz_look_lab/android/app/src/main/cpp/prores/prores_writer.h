/*
 * ProRes writer: frames in, a QuickTime .mov out, through FFmpeg's prores_ks encoder.
 *
 * Plain C over libavcodec/libavformat/libavutil, so the same file is built for the
 * phone (JNI in prores_jni.c) and for this machine (src/test/cpp/prores_writer_test.c).
 *
 * Input is one frame at a time:
 *  - RGB48: interleaved R, G, B, 16 bits each (0..65535), already in the output
 *    look (Rec.709 primaries and transfer). Converted here to 10-bit Y'CbCr BT.709,
 *    video range, 4:2:2 for 422 HQ or 4:4:4 for 4444.
 *  - YUV422P10: planar Y, Cb, Cr, 10 bits in 16-bit words, video range; 422 HQ only.
 *
 * Not thread-safe: one writer is driven from one thread.
 */
#ifndef BIONZ_PRORES_WRITER_H
#define BIONZ_PRORES_WRITER_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* prores_ks profile numbers. */
enum {
    PRW_PROFILE_422_HQ = 3,
    PRW_PROFILE_4444 = 4,
};

/* Return codes; negative values below -100 are FFmpeg AVERROR codes. */
enum {
    PRW_OK = 0,
    PRW_ERR_ARGUMENT = -1,
    PRW_ERR_IO = -2,
    PRW_ERR_NO_MEMORY = -3,
    PRW_ERR_STATE = -4,
};

typedef struct PrwWriter PrwWriter;

typedef struct PrwOptions {
    int width;     /* even, 16..8192 */
    int height;    /* 16..8192 */
    int fps_num;   /* e.g. 24000 */
    int fps_den;   /* e.g. 1001 */
    int profile;   /* PRW_PROFILE_* */
    int threads;   /* encoder threads, 0 = one per core */
    /* Optional sound track: 16-bit signed little-endian PCM stored as is ('sowt', no encoder needed).
     * audio_rate 0 = no sound track (the default of a positional initialiser). */
    int audio_rate;      /* e.g. 48000 */
    int audio_channels;  /* 1..8 */
} PrwOptions;

/*
 * Open a writer on `path` (created or truncated), or on `fd` when path is NULL
 * (the writer dups fd; the caller keeps its own). On failure returns NULL and
 * writes a readable reason into err.
 */
PrwWriter *prw_open(const char *path, int fd, const PrwOptions *opt, char *err, size_t err_len);

/* One frame; `stride` is in 16-bit elements per row (>= width * 3 for RGB48). */
int prw_add_rgb48(PrwWriter *w, const uint16_t *rgb, size_t stride);

/* One frame; strides in 16-bit elements per row. Profile 422 HQ only. */
int prw_add_yuv422p10(PrwWriter *w, const uint16_t *y, size_t y_stride,
                      const uint16_t *cb, size_t cb_stride,
                      const uint16_t *cr, size_t cr_stride);

/*
 * Interleaved 16-bit PCM, `frames` sample frames (each audio_channels values), timed right after the
 * previous call: the caller hands the samples of each video frame after that frame. Needs audio_rate.
 */
int prw_add_pcm16(PrwWriter *w, const int16_t *samples, size_t frames);
int64_t prw_audio_frames_written(const PrwWriter *w);

/* Drain the encoder and write the index. Returns PRW_OK or an error. */
int prw_finish(PrwWriter *w);

/* Stop without finishing; a file opened by path is deleted, an fd is truncated. */
void prw_abort(PrwWriter *w);

/* Release the writer (after prw_finish or prw_abort, or to abort implicitly). */
void prw_free(PrwWriter *w);

int64_t prw_frames_written(const PrwWriter *w);
int64_t prw_bytes_written(const PrwWriter *w);
/* Reason of the last error, empty when none. */
const char *prw_last_error(const PrwWriter *w);

/* Colour conversion alone, exposed for tests: one RGB48 row to 10-bit Y'CbCr. */
void prw_rgb48_row_to_yuv(const uint16_t *rgb, int width, int chroma_422,
                          uint16_t *y, uint16_t *cb, uint16_t *cr);

#ifdef __cplusplus
}
#endif

#endif
