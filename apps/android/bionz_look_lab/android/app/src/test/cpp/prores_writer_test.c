/*
 * Host test of the ProRes writer (src/main/cpp/prores/prores_writer.c), built by
 * tool/test_prores_host.sh against the same minimal FFmpeg as the phone, but for
 * this machine.
 *
 *   prores_writer_test colour                      reference colours, exits 1 on a miss
 *   prores_writer_test write <out.mov> <hq|4444|yuv> <frames> <width> <height>
 *                                                   synthetic 16-bit gradient clip
 *   prores_writer_test rgb48 <out.mov> <hq|4444> <width> <height> <frame.rgb48>...
 *                                                   clip from raw RGB48 little-endian files
 *   prores_writer_test verify <decoded.yuv> <hq|4444> <width> <height> <frame index>
 *                                                   compare a decoded frame of the gradient
 *                                                   clip (yuv422p10le or yuv444p10le) with
 *                                                   the expected values
 *   prores_writer_test errors                       error paths: bad options, bad path, misuse
 *   prores_writer_test sound <out.mov> <frames> <width> <height>
 *                                                   422 HQ clip with a 48 kHz stereo PCM track: left
 *                                                   channel silent except a click at the first sample of
 *                                                   frame 12, right channel a constant 1000
 */
#include "../../main/cpp/prores/prores_writer.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int failures = 0;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; fprintf(stderr, "FAIL: " __VA_ARGS__); fputc('\n', stderr); } } while (0)

/* Gradient frame: horizontal grey ramp on top, colour ramps below, shifting with t. */
static void gradient(uint16_t *rgb, int width, int height, int t) {
    for (int yy = 0; yy < height; yy++) {
        int band = yy * 4 / height;
        for (int x = 0; x < width; x++) {
            uint32_t v = (uint32_t)(((uint64_t)((x + 7 * t) % width) * 65535) / (uint64_t)(width - 1));
            uint32_t r = v, g = v, b = v;
            if (band == 1) { g = v / 3; b = 65535 - v; }
            else if (band == 2) { r = 65535 - v; b = v / 2; }
            else if (band == 3) { r = (uint32_t)((uint64_t)yy * 65535 / (uint64_t)(height - 1)); g = 32768; }
            uint16_t *p = rgb + ((size_t)yy * width + x) * 3;
            p[0] = (uint16_t)r; p[1] = (uint16_t)g; p[2] = (uint16_t)b;
        }
    }
}

static int profile_of(const char *name) {
    if (!strcmp(name, "4444")) return PRW_PROFILE_4444;
    return PRW_PROFILE_422_HQ;
}

static int test_colour(void) {
    struct { uint16_t r, g, b; int y, cb, cr; } ref[] = {
        {0, 0, 0, 64, 512, 512},
        {65535, 65535, 65535, 940, 512, 512},
        {32768, 32768, 32768, 502, 512, 512},
        /* BT.709 video range, 10 bits: red, green, blue. */
        {65535, 0, 0, 250, 409, 960},
        {0, 65535, 0, 691, 167, 105},
        {0, 0, 65535, 127, 960, 471},
    };
    for (size_t i = 0; i < sizeof ref / sizeof ref[0]; i++) {
        uint16_t px[6] = {ref[i].r, ref[i].g, ref[i].b, ref[i].r, ref[i].g, ref[i].b};
        uint16_t y[2], cb[2], cr[2];
        prw_rgb48_row_to_yuv(px, 2, 0, y, cb, cr);
        CHECK(abs(y[0] - ref[i].y) <= 1 && abs(cb[0] - ref[i].cb) <= 1 && abs(cr[0] - ref[i].cr) <= 1,
              "444 colour %zu: got %u %u %u, want %d %d %d", i, y[0], cb[0], cr[0], ref[i].y, ref[i].cb, ref[i].cr);
        prw_rgb48_row_to_yuv(px, 2, 1, y, cb, cr);
        CHECK(abs(y[1] - ref[i].y) <= 1 && abs(cb[0] - ref[i].cb) <= 1 && abs(cr[0] - ref[i].cr) <= 1,
              "422 colour %zu: got %u %u %u", i, y[1], cb[0], cr[0]);
    }
    /* A 16-bit ramp keeps every 10-bit luma step: 877 levels from 64 to 940. */
    int width = 4096;
    uint16_t *row = malloc((size_t)width * 3 * 2), *y = malloc((size_t)width * 2);
    uint16_t *cb = malloc((size_t)width * 2), *cr = malloc((size_t)width * 2);
    for (int x = 0; x < width; x++) row[3 * x] = row[3 * x + 1] = row[3 * x + 2] = (uint16_t)(x * 65535 / (width - 1));
    prw_rgb48_row_to_yuv(row, width, 1, y, cb, cr);
    int seen[1024] = {0}, levels = 0;
    for (int x = 0; x < width; x++) if (!seen[y[x]]++) levels++;
    CHECK(levels == 877, "ramp gave %d luma levels, want 877", levels);
    free(row); free(y); free(cb); free(cr);
    if (!failures) printf("colour: ok\n");
    return failures ? 1 : 0;
}

static int test_write(const char *out, const char *kind, int frames, int width, int height) {
    PrwOptions o = {width, height, 24000, 1001, profile_of(kind), 0, 0, 0};
    char err[256];
    PrwWriter *w = prw_open(out, -1, &o, err, sizeof err);
    if (!w) { fprintf(stderr, "open: %s\n", err); return 1; }
    uint16_t *rgb = malloc((size_t)width * height * 3 * 2);
    uint16_t *y = malloc((size_t)width * height * 2);
    uint16_t *cb = malloc((size_t)width * height * 2), *cr = malloc((size_t)width * height * 2);
    for (int t = 0; t < frames; t++) {
        gradient(rgb, width, height, t);
        int ret;
        if (!strcmp(kind, "yuv")) {
            for (int yy = 0; yy < height; yy++)
                prw_rgb48_row_to_yuv(rgb + (size_t)yy * width * 3, width, 1,
                                     y + (size_t)yy * width, cb + (size_t)yy * width / 2, cr + (size_t)yy * width / 2);
            ret = prw_add_yuv422p10(w, y, width, cb, width / 2, cr, width / 2);
        } else {
            ret = prw_add_rgb48(w, rgb, (size_t)width * 3);
        }
        if (ret != PRW_OK) { fprintf(stderr, "frame %d: %s\n", t, prw_last_error(w)); prw_free(w); return 1; }
    }
    int ret = prw_finish(w);
    if (ret != PRW_OK) { fprintf(stderr, "finish: %s\n", prw_last_error(w)); prw_free(w); return 1; }
    printf("write: %s, %lld frames, %lld bytes\n", out, (long long)prw_frames_written(w), (long long)prw_bytes_written(w));
    prw_free(w);
    free(rgb); free(y); free(cb); free(cr);
    return 0;
}

static int test_rgb48(const char *out, const char *kind, int width, int height, int count, char **files) {
    PrwOptions o = {width, height, 24000, 1001, profile_of(kind), 0, 0, 0};
    char err[256];
    PrwWriter *w = prw_open(out, -1, &o, err, sizeof err);
    if (!w) { fprintf(stderr, "open: %s\n", err); return 1; }
    size_t n = (size_t)width * height * 3;
    uint16_t *rgb = malloc(n * 2);
    for (int i = 0; i < count; i++) {
        FILE *f = fopen(files[i], "rb");
        if (!f || fread(rgb, 2, n, f) != n) { fprintf(stderr, "cannot read %s\n", files[i]); prw_free(w); return 1; }
        fclose(f);
        if (prw_add_rgb48(w, rgb, (size_t)width * 3) != PRW_OK) { fprintf(stderr, "%s\n", prw_last_error(w)); prw_free(w); return 1; }
    }
    if (prw_finish(w) != PRW_OK) { fprintf(stderr, "finish: %s\n", prw_last_error(w)); prw_free(w); return 1; }
    printf("rgb48: %s, %lld frames, %lld bytes\n", out, (long long)prw_frames_written(w), (long long)prw_bytes_written(w));
    prw_free(w);
    free(rgb);
    return 0;
}

static int test_verify(const char *decoded, const char *kind, int width, int height, int t) {
    int is_422 = profile_of(kind) == PRW_PROFILE_422_HQ;
    int cw = is_422 ? width / 2 : width;
    size_t ny = (size_t)width * height, nc = (size_t)cw * height;
    uint16_t *got = malloc((ny + 2 * nc) * 2);
    FILE *f = fopen(decoded, "rb");
    if (!f || fread(got, 2, ny + 2 * nc, f) != ny + 2 * nc) { fprintf(stderr, "cannot read %s\n", decoded); return 1; }
    fclose(f);
    uint16_t *rgb = malloc((size_t)width * height * 3 * 2);
    uint16_t *ey = malloc((size_t)width * 2), *ecb = malloc((size_t)width * 2), *ecr = malloc((size_t)width * 2);
    gradient(rgb, width, height, t);
    double se = 0;
    int max_err = 0, seen[1024] = {0}, levels = 0;
    for (int yy = 0; yy < height; yy++) {
        prw_rgb48_row_to_yuv(rgb + (size_t)yy * width * 3, width, is_422, ey, ecb, ecr);
        for (int x = 0; x < width; x++) {
            int v = got[(size_t)yy * width + x], d = abs(v - ey[x]);
            se += (double)d * d;
            if (d > max_err) max_err = d;
            if (yy < height / 4 && !seen[v & 1023]++) levels++;
        }
        for (int x = 0; x < cw; x++) {
            int d1 = abs(got[ny + (size_t)yy * cw + x] - ecb[x]);
            int d2 = abs(got[ny + nc + (size_t)yy * cw + x] - ecr[x]);
            se += (double)d1 * d1 + (double)d2 * d2;
            if (d1 > max_err) max_err = d1;
            if (d2 > max_err) max_err = d2;
        }
    }
    double mse = se / (double)(ny + 2 * nc);
    double psnr = mse > 0 ? 10.0 * log10(1023.0 * 1023.0 / mse) : 99.0;
    printf("verify: frame %d, PSNR %.1f dB (10-bit), max error %d codes, %d distinct luma levels in the grey band\n",
           t, psnr, max_err, levels);
    CHECK(psnr >= 50.0, "PSNR %.1f dB below 50", psnr);
    CHECK(levels > 256, "only %d luma levels: not a real 10-bit picture", levels);
    free(got); free(rgb); free(ey); free(ecb); free(ecr);
    return failures ? 1 : 0;
}

static int test_errors(void) {
    char err[256];
    PrwOptions bad = {1921, 1080, 24000, 1001, PRW_PROFILE_422_HQ, 0, 0, 0};
    CHECK(!prw_open("/tmp/never.mov", -1, &bad, err, sizeof err) && strstr(err, "width"), "odd width accepted (%s)", err);
    PrwOptions ok = {64, 32, 24000, 1001, PRW_PROFILE_4444, 1, 0, 0};
    CHECK(!prw_open("/no/such/dir/x.mov", -1, &ok, err, sizeof err) && strstr(err, "cannot create"), "bad path: %s", err);
    PrwOptions bad_profile = ok; bad_profile.profile = 7;
    CHECK(!prw_open("/tmp/never.mov", -1, &bad_profile, err, sizeof err) && strstr(err, "profile"), "bad profile: %s", err);

    char path[] = "/tmp/prores_writer_test_XXXXXX";
    int fd = mkstemp(path);
    PrwWriter *w = prw_open(NULL, fd, &ok, err, sizeof err);
    CHECK(w != NULL, "open by fd: %s", err);
    if (w) {
        uint16_t y[64 * 32] = {0}, c[32 * 32] = {0};
        CHECK(prw_add_yuv422p10(w, y, 64, c, 32, c, 32) == PRW_ERR_ARGUMENT, "YUV 4:2:2 accepted with 4444");
        CHECK(prw_add_rgb48(w, NULL, 0) == PRW_ERR_ARGUMENT, "NULL frame accepted");
        uint16_t rgb[64 * 32 * 3];
        for (size_t i = 0; i < sizeof rgb / 2; i++) rgb[i] = (uint16_t)(i * 37);
        CHECK(prw_add_rgb48(w, rgb, 64 * 3) == PRW_OK, "frame by fd: %s", prw_last_error(w));
        prw_abort(w);
        CHECK(prw_add_rgb48(w, rgb, 64 * 3) == PRW_ERR_STATE, "frame accepted after abort");
        prw_free(w);
        CHECK(lseek(fd, 0, SEEK_END) == 0, "aborted fd output not truncated");
    }
    close(fd);
    unlink(path);

    w = prw_open(path, -1, &ok, err, sizeof err);
    CHECK(w != NULL, "open by path: %s", err);
    if (w) {
        prw_abort(w);
        CHECK(access(path, F_OK) != 0, "aborted file still on disk");
        prw_free(w);
    }
    {
        PrwOptions silent = {64, 32, 24000, 1001, PRW_PROFILE_422_HQ, 1, 0, 0};
        PrwWriter *w = prw_open("/tmp/prw_silent_test.mov", -1, &silent, err, sizeof err);
        int16_t two[4] = {0, 0, 0, 0};
        CHECK(w && prw_add_pcm16(w, two, 2) == PRW_ERR_STATE, "PCM accepted by a writer without a sound track");
        prw_free(w);
        PrwOptions bad_audio = silent; bad_audio.audio_rate = 48000; bad_audio.audio_channels = 0;
        CHECK(!prw_open("/tmp/never.mov", -1, &bad_audio, err, sizeof err) && strstr(err, "audio"), "0 audio channels accepted: %s", err);
    }
    if (!failures) printf("errors: ok\n");
    return failures ? 1 : 0;
}

/* Samples before video frame n at 24000/1001 and 48 kHz: n x 48000 x 1001 / 24000, rounded down. */
static long long samples_before(int n) { return (long long)n * 48000 * 1001 / 24000; }

static int test_sound(const char *out, int frames, int width, int height) {
    PrwOptions o = {width, height, 24000, 1001, PRW_PROFILE_422_HQ, 0, 48000, 2};
    char err[256];
    PrwWriter *w = prw_open(out, -1, &o, err, sizeof err);
    if (!w) { fprintf(stderr, "open: %s\n", err); return 1; }
    uint16_t *rgb = malloc((size_t)width * height * 3 * 2);
    int16_t *pcm = malloc(4096 * 2 * sizeof(int16_t));
    for (int t = 0; t < frames; t++) {
        gradient(rgb, width, height, t);
        if (prw_add_rgb48(w, rgb, (size_t)width * 3) != PRW_OK) { fprintf(stderr, "frame %d: %s\n", t, prw_last_error(w)); prw_free(w); return 1; }
        long long n = samples_before(t + 1) - samples_before(t);
        for (long long i = 0; i < n; i++) {
            pcm[2 * i] = (int16_t)(t == 12 && i < 48 ? 30000 : 0);
            pcm[2 * i + 1] = 1000;
        }
        if (prw_add_pcm16(w, pcm, (size_t)n) != PRW_OK) { fprintf(stderr, "sound %d: %s\n", t, prw_last_error(w)); prw_free(w); return 1; }
    }
    if (prw_audio_frames_written(w) != samples_before(frames)) { fprintf(stderr, "sound frames %lld\n", (long long)prw_audio_frames_written(w)); return 1; }
    if (prw_finish(w) != PRW_OK) { fprintf(stderr, "finish: %s\n", prw_last_error(w)); prw_free(w); return 1; }
    printf("sound: %s, %lld frames, %lld sample frames, click at sample %lld\n", out, (long long)prw_frames_written(w),
           samples_before(frames), samples_before(12));
    prw_free(w);
    free(rgb); free(pcm);
    return 0;
}

int main(int argc, char **argv) {
    if (argc == 6 && !strcmp(argv[1], "sound")) return test_sound(argv[2], atoi(argv[3]), atoi(argv[4]), atoi(argv[5]));
    if (argc >= 2 && !strcmp(argv[1], "colour")) return test_colour();
    if (argc >= 2 && !strcmp(argv[1], "errors")) return test_errors();
    if (argc == 7 && !strcmp(argv[1], "write"))
        return test_write(argv[2], argv[3], atoi(argv[4]), atoi(argv[5]), atoi(argv[6]));
    if (argc >= 7 && !strcmp(argv[1], "rgb48"))
        return test_rgb48(argv[2], argv[3], atoi(argv[4]), atoi(argv[5]), argc - 6, argv + 6);
    if (argc == 7 && !strcmp(argv[1], "verify"))
        return test_verify(argv[2], argv[3], atoi(argv[4]), atoi(argv[5]), atoi(argv[6]));
    fprintf(stderr, "usage: see the comment at the top of prores_writer_test.c\n");
    return 2;
}
