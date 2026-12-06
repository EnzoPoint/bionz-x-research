/* ProRes writer over FFmpeg prores_ks and the mov muxer; see prores_writer.h. */
#include "prores_writer.h"

#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/error.h>
#include <libavutil/frame.h>
#include <libavutil/mem.h>
#include <libavutil/opt.h>

#define IO_BUFFER_SIZE (1 << 20)
#define MIN_SIDE 16
#define MAX_SIDE 8192

struct PrwWriter {
    PrwOptions opt;
    int fd;
    char *path;          /* set when the writer created the file */
    AVFormatContext *fmt;
    AVIOContext *io;
    AVCodecContext *enc;
    AVStream *stream;
    AVStream *audio;     /* NULL without a sound track */
    int64_t audio_pts;   /* sample frames written */
    AVFrame *frame;
    AVPacket *packet;
    int64_t next_pts;
    int64_t frames_written;
    int64_t bytes_written;   /* furthest offset written: the file size */
    int header_written;
    int finished;        /* finish or abort ran: no more frames */
    char error[256];
};

static void set_error(PrwWriter *w, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(w->error, sizeof w->error, fmt, ap);
    va_end(ap);
}

static int av_fail(PrwWriter *w, const char *what, int code) {
    char reason[AV_ERROR_MAX_STRING_SIZE] = {0};
    av_strerror(code, reason, sizeof reason);
    set_error(w, "%s: %s", what, reason);
    return code < -100 ? code : PRW_ERR_IO;
}

/* ---- Output through the writer's own fd: no FFmpeg protocol needed. ---- */

static int io_write(void *opaque, const uint8_t *buf, int size) {
    PrwWriter *w = opaque;
    int done = 0;
    while (done < size) {
        ssize_t n = write(w->fd, buf + done, (size_t)(size - done));
        if (n < 0) {
            if (errno == EINTR) continue;
            return AVERROR(errno);
        }
        done += (int)n;
    }
    /* File size so far: the muxer seeks back to patch sizes, so count the end, not the writes. */
    off_t end = lseek(w->fd, 0, SEEK_CUR);
    if (end > w->bytes_written) w->bytes_written = end;
    return size;
}

static int64_t io_seek(void *opaque, int64_t offset, int whence) {
    PrwWriter *w = opaque;
    if (whence == AVSEEK_SIZE) {
        off_t here = lseek(w->fd, 0, SEEK_CUR);
        off_t end = lseek(w->fd, 0, SEEK_END);
        if (here < 0 || end < 0 || lseek(w->fd, here, SEEK_SET) < 0) return AVERROR(errno);
        return end;
    }
    off_t r = lseek(w->fd, (off_t)offset, whence & ~AVSEEK_FORCE);
    return r < 0 ? AVERROR(errno) : (int64_t)r;
}

/* ---- Colour: R'G'B' (16 bits) to Y'CbCr BT.709, 10 bits, video range. ---- */

/* Coefficients in Q24 of a 16-bit input: value = round(c * 2^24 / 65535). */
#define Q(c) ((int64_t)((c) * 16777216.0 / 65535.0 + ((c) < 0 ? -0.5 : 0.5)))
#define KR 0.2126
#define KG 0.7152
#define KB 0.0722
static const int64_t Y_R = Q(876.0 * KR), Y_G = Q(876.0 * KG), Y_B = Q(876.0 * KB);
static const int64_t CB_R = Q(-896.0 * KR / (2.0 * (1.0 - KB)));
static const int64_t CB_G = Q(-896.0 * KG / (2.0 * (1.0 - KB)));
static const int64_t CB_B = Q(896.0 * 0.5);
static const int64_t CR_R = Q(896.0 * 0.5);
static const int64_t CR_G = Q(-896.0 * KG / (2.0 * (1.0 - KR)));
static const int64_t CR_B = Q(-896.0 * KB / (2.0 * (1.0 - KR)));

static inline uint16_t clamp10(int64_t v) {
    /* 0..3 and 1020..1023 are reserved in 10-bit video. */
    return (uint16_t)(v < 4 ? 4 : v > 1019 ? 1019 : v);
}

void prw_rgb48_row_to_yuv(const uint16_t *rgb, int width, int chroma_422,
                          uint16_t *y, uint16_t *cb, uint16_t *cr) {
    const int64_t half = (int64_t)1 << 23;
    for (int x = 0; x < width; x++) {
        int64_t r = rgb[3 * x], g = rgb[3 * x + 1], b = rgb[3 * x + 2];
        y[x] = clamp10(64 + ((Y_R * r + Y_G * g + Y_B * b + half) >> 24));
    }
    if (chroma_422) {
        /* Average each horizontal pair (co-sited chroma would also do; ProRes does not say). */
        const int64_t offset = ((int64_t)512 << 25) + ((int64_t)1 << 24);
        for (int x = 0; x + 1 < width; x += 2) {
            int64_t r = rgb[3 * x] + rgb[3 * x + 3];
            int64_t g = rgb[3 * x + 1] + rgb[3 * x + 4];
            int64_t b = rgb[3 * x + 2] + rgb[3 * x + 5];
            cb[x / 2] = clamp10((CB_R * r + CB_G * g + CB_B * b + offset) >> 25);
            cr[x / 2] = clamp10((CR_R * r + CR_G * g + CR_B * b + offset) >> 25);
        }
    } else {
        const int64_t offset = ((int64_t)512 << 24) + half;
        for (int x = 0; x < width; x++) {
            int64_t r = rgb[3 * x], g = rgb[3 * x + 1], b = rgb[3 * x + 2];
            cb[x] = clamp10((CB_R * r + CB_G * g + CB_B * b + offset) >> 24);
            cr[x] = clamp10((CR_R * r + CR_G * g + CR_B * b + offset) >> 24);
        }
    }
}

/* ---- Writer ---- */

static int check_options(const PrwOptions *o, char *err, size_t err_len) {
    const char *why = NULL;
    if (o->width < MIN_SIDE || o->width > MAX_SIDE || (o->width & 1))
        why = "width must be even and between 16 and 8192";
    else if (o->height < MIN_SIDE || o->height > MAX_SIDE)
        why = "height must be between 16 and 8192";
    else if (o->fps_num <= 0 || o->fps_den <= 0 || o->fps_num / o->fps_den > 240)
        why = "frame rate must be positive and at most 240 fps";
    else if (o->profile != PRW_PROFILE_422_HQ && o->profile != PRW_PROFILE_4444)
        why = "profile must be 422 HQ or 4444";
    else if (o->threads < 0 || o->threads > 64)
        why = "threads must be between 0 and 64";
    else if (o->audio_rate < 0 || o->audio_rate > 192000 || (o->audio_rate && (o->audio_channels < 1 || o->audio_channels > 8)))
        why = "audio must be 1 to 8 channels at most 192000 Hz";
    if (why) snprintf(err, err_len, "%s", why);
    return why ? PRW_ERR_ARGUMENT : PRW_OK;
}

static void release(PrwWriter *w) {
    if (w->enc) avcodec_free_context(&w->enc);
    if (w->fmt) avformat_free_context(w->fmt);
    w->fmt = NULL;
    if (w->io) {
        av_freep(&w->io->buffer);
        avio_context_free(&w->io);
    }
    av_frame_free(&w->frame);
    av_packet_free(&w->packet);
    if (w->fd >= 0) close(w->fd);
    w->fd = -1;
}

static int setup(PrwWriter *w) {
    const PrwOptions *o = &w->opt;
    int ret;

    const AVCodec *codec = avcodec_find_encoder_by_name("prores_ks");
    if (!codec) { set_error(w, "this build has no prores_ks encoder"); return PRW_ERR_STATE; }
    const AVOutputFormat *mov = av_guess_format("mov", NULL, NULL);
    if (!mov) { set_error(w, "this build has no mov muxer"); return PRW_ERR_STATE; }

    ret = avformat_alloc_output_context2(&w->fmt, mov, NULL, NULL);
    if (ret < 0) return av_fail(w, "cannot create the .mov writer", ret);

    uint8_t *buf = av_malloc(IO_BUFFER_SIZE);
    if (!buf) { set_error(w, "out of memory"); return PRW_ERR_NO_MEMORY; }
    w->io = avio_alloc_context(buf, IO_BUFFER_SIZE, 1, w, NULL, io_write, io_seek);
    if (!w->io) { av_free(buf); set_error(w, "out of memory"); return PRW_ERR_NO_MEMORY; }
    w->io->seekable = AVIO_SEEKABLE_NORMAL;
    w->fmt->pb = w->io;
    w->fmt->flags |= AVFMT_FLAG_CUSTOM_IO;

    w->enc = avcodec_alloc_context3(codec);
    w->frame = av_frame_alloc();
    w->packet = av_packet_alloc();
    if (!w->enc || !w->frame || !w->packet) { set_error(w, "out of memory"); return PRW_ERR_NO_MEMORY; }

    int is_444 = o->profile == PRW_PROFILE_4444;
    w->enc->width = o->width;
    w->enc->height = o->height;
    w->enc->pix_fmt = is_444 ? AV_PIX_FMT_YUV444P10 : AV_PIX_FMT_YUV422P10;
    w->enc->time_base = (AVRational){o->fps_den, o->fps_num};
    w->enc->framerate = (AVRational){o->fps_num, o->fps_den};
    w->enc->color_range = AVCOL_RANGE_MPEG;
    w->enc->color_primaries = AVCOL_PRI_BT709;
    w->enc->color_trc = AVCOL_TRC_BT709;
    w->enc->colorspace = AVCOL_SPC_BT709;
    w->enc->sample_aspect_ratio = (AVRational){1, 1};
    w->enc->thread_count = o->threads;
    w->enc->thread_type = FF_THREAD_SLICE | FF_THREAD_FRAME;
    if (w->fmt->oformat->flags & AVFMT_GLOBALHEADER) w->enc->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;
    av_opt_set_int(w->enc->priv_data, "profile", o->profile, 0);

    ret = avcodec_open2(w->enc, codec, NULL);
    if (ret < 0) return av_fail(w, "cannot start the ProRes encoder", ret);

    w->stream = avformat_new_stream(w->fmt, NULL);
    if (!w->stream) { set_error(w, "out of memory"); return PRW_ERR_NO_MEMORY; }
    ret = avcodec_parameters_from_context(w->stream->codecpar, w->enc);
    if (ret < 0) return av_fail(w, "cannot describe the video track", ret);
    /* QuickTime tags the ProRes flavour in the sample entry. */
    w->stream->codecpar->codec_tag = is_444 ? MKTAG('a', 'p', '4', 'h') : MKTAG('a', 'p', 'c', 'h');
    w->stream->time_base = w->enc->time_base;
    w->stream->avg_frame_rate = w->enc->framerate;
    w->stream->r_frame_rate = w->enc->framerate;

    if (o->audio_rate) {
        /* Raw PCM goes straight to the muxer: no audio encoder in this FFmpeg build, none needed. */
        w->audio = avformat_new_stream(w->fmt, NULL);
        if (!w->audio) { set_error(w, "out of memory"); return PRW_ERR_NO_MEMORY; }
        AVCodecParameters *a = w->audio->codecpar;
        a->codec_type = AVMEDIA_TYPE_AUDIO;
        a->codec_id = AV_CODEC_ID_PCM_S16LE;
        a->sample_rate = o->audio_rate;
        av_channel_layout_default(&a->ch_layout, o->audio_channels);
        a->bits_per_coded_sample = 16;
        a->block_align = 2 * o->audio_channels;
        a->bit_rate = (int64_t)o->audio_rate * 16 * o->audio_channels;
        w->audio->time_base = (AVRational){1, o->audio_rate};
    }

    ret = avformat_write_header(w->fmt, NULL);
    if (ret < 0) return av_fail(w, "cannot write the .mov header", ret);
    w->header_written = 1;

    w->frame->format = w->enc->pix_fmt;
    w->frame->width = o->width;
    w->frame->height = o->height;
    ret = av_frame_get_buffer(w->frame, 0);
    if (ret < 0) return av_fail(w, "cannot allocate a frame", ret);
    return PRW_OK;
}

PrwWriter *prw_open(const char *path, int fd, const PrwOptions *opt, char *err, size_t err_len) {
    if (err && err_len) err[0] = 0;
    char scratch[8];
    if (!err || !err_len) { err = scratch; err_len = sizeof scratch; }
    if (!opt) { snprintf(err, err_len, "no options"); return NULL; }
    if (check_options(opt, err, err_len) != PRW_OK) return NULL;
    if (!path && fd < 0) { snprintf(err, err_len, "no output path or file descriptor"); return NULL; }

    PrwWriter *w = calloc(1, sizeof *w);
    if (!w) { snprintf(err, err_len, "out of memory"); return NULL; }
    w->opt = *opt;
    w->fd = -1;
    if (path) {
        w->fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
        if (w->fd < 0) {
            snprintf(err, err_len, "cannot create %s: %s", path, strerror(errno));
            free(w);
            return NULL;
        }
        w->path = strdup(path);
    } else {
        w->fd = fcntl(fd, F_DUPFD_CLOEXEC, 0);
        if (w->fd < 0 || ftruncate(w->fd, 0) != 0 || lseek(w->fd, 0, SEEK_SET) != 0) {
            snprintf(err, err_len, "cannot use the output file descriptor: %s", strerror(errno));
            if (w->fd >= 0) close(w->fd);
            free(w);
            return NULL;
        }
    }
    if (setup(w) != PRW_OK) {
        snprintf(err, err_len, "%s", w->error);
        prw_abort(w);
        prw_free(w);
        return NULL;
    }
    return w;
}

/* Send one frame (or NULL to drain) and write every packet that comes out. */
static int encode(PrwWriter *w, AVFrame *frame) {
    int ret = avcodec_send_frame(w->enc, frame);
    if (ret < 0) return av_fail(w, "ProRes encoder refused the frame", ret);
    for (;;) {
        ret = avcodec_receive_packet(w->enc, w->packet);
        if (ret == AVERROR(EAGAIN) || ret == AVERROR_EOF) return PRW_OK;
        if (ret < 0) return av_fail(w, "ProRes encoding failed", ret);
        av_packet_rescale_ts(w->packet, w->enc->time_base, w->stream->time_base);
        w->packet->stream_index = w->stream->index;
        ret = av_interleaved_write_frame(w->fmt, w->packet);
        if (ret < 0) return av_fail(w, "cannot write to the .mov file", ret);
        w->frames_written++;
    }
}

static int begin_frame(PrwWriter *w) {
    if (!w) return PRW_ERR_ARGUMENT;
    if (w->finished) { set_error(w, "the writer is already finished"); return PRW_ERR_STATE; }
    int ret = av_frame_make_writable(w->frame);
    if (ret < 0) return av_fail(w, "cannot reuse the frame", ret);
    return PRW_OK;
}

static int end_frame(PrwWriter *w) {
    w->frame->pts = w->next_pts++;
    return encode(w, w->frame);
}

int prw_add_rgb48(PrwWriter *w, const uint16_t *rgb, size_t stride) {
    int ret = begin_frame(w);
    if (ret != PRW_OK) return ret;
    if (!rgb || stride < (size_t)w->opt.width * 3) {
        set_error(w, "RGB48 frame missing or row stride too small");
        return PRW_ERR_ARGUMENT;
    }
    int is_422 = w->opt.profile != PRW_PROFILE_4444;
    AVFrame *f = w->frame;
    for (int row = 0; row < w->opt.height; row++) {
        prw_rgb48_row_to_yuv(rgb + (size_t)row * stride, w->opt.width, is_422,
                             (uint16_t *)(f->data[0] + (size_t)row * f->linesize[0]),
                             (uint16_t *)(f->data[1] + (size_t)row * f->linesize[1]),
                             (uint16_t *)(f->data[2] + (size_t)row * f->linesize[2]));
    }
    return end_frame(w);
}

static void copy_plane(AVFrame *f, int plane, const uint16_t *src, size_t stride, int width, int height) {
    for (int row = 0; row < height; row++) {
        uint16_t *dst = (uint16_t *)(f->data[plane] + (size_t)row * f->linesize[plane]);
        const uint16_t *s = src + (size_t)row * stride;
        for (int x = 0; x < width; x++) dst[x] = s[x] > 1023 ? 1023 : s[x];
    }
}

int prw_add_yuv422p10(PrwWriter *w, const uint16_t *y, size_t y_stride,
                      const uint16_t *cb, size_t cb_stride,
                      const uint16_t *cr, size_t cr_stride) {
    int ret = begin_frame(w);
    if (ret != PRW_OK) return ret;
    int width = w->opt.width, height = w->opt.height;
    if (w->opt.profile != PRW_PROFILE_422_HQ) {
        set_error(w, "YUV 4:2:2 input needs the 422 HQ profile");
        return PRW_ERR_ARGUMENT;
    }
    if (!y || !cb || !cr || y_stride < (size_t)width ||
        cb_stride < (size_t)width / 2 || cr_stride < (size_t)width / 2) {
        set_error(w, "YUV frame missing or row stride too small");
        return PRW_ERR_ARGUMENT;
    }
    copy_plane(w->frame, 0, y, y_stride, width, height);
    copy_plane(w->frame, 1, cb, cb_stride, width / 2, height);
    copy_plane(w->frame, 2, cr, cr_stride, width / 2, height);
    return end_frame(w);
}

int prw_add_pcm16(PrwWriter *w, const int16_t *samples, size_t frames) {
    if (!w) return PRW_ERR_ARGUMENT;
    if (w->finished) { set_error(w, "the writer is already finished"); return PRW_ERR_STATE; }
    if (!w->audio) { set_error(w, "this writer has no sound track"); return PRW_ERR_STATE; }
    if (!frames) return PRW_OK;
    if (!samples || frames > (1u << 24)) { set_error(w, "PCM samples missing or too many at once"); return PRW_ERR_ARGUMENT; }
    size_t bytes = frames * 2u * (size_t)w->opt.audio_channels;
    AVPacket *p = av_packet_alloc();
    if (!p || av_new_packet(p, (int)bytes) < 0) { av_packet_free(&p); set_error(w, "out of memory"); return PRW_ERR_NO_MEMORY; }
    memcpy(p->data, samples, bytes);
    p->pts = p->dts = w->audio_pts;
    p->duration = (int64_t)frames;
    p->stream_index = w->audio->index;
    p->flags |= AV_PKT_FLAG_KEY;
    int ret = av_interleaved_write_frame(w->fmt, p);
    av_packet_free(&p);
    if (ret < 0) return av_fail(w, "cannot write the sound to the .mov file", ret);
    w->audio_pts += (int64_t)frames;
    return PRW_OK;
}

int64_t prw_audio_frames_written(const PrwWriter *w) { return w ? w->audio_pts : 0; }

int prw_finish(PrwWriter *w) {
    if (!w) return PRW_ERR_ARGUMENT;
    if (w->finished) { set_error(w, "the writer is already finished"); return PRW_ERR_STATE; }
    w->finished = 1;
    int ret = encode(w, NULL);
    if (ret == PRW_OK) {
        int r = av_write_trailer(w->fmt);
        if (r < 0) ret = av_fail(w, "cannot write the .mov index", r);
    }
    if (ret == PRW_OK) {
        avio_flush(w->io);
        if (fsync(w->fd) != 0 && errno != EINVAL) {
            set_error(w, "cannot flush the .mov file: %s", strerror(errno));
            ret = PRW_ERR_IO;
        }
    }
    if (ret != PRW_OK && w->fd >= 0 && !w->path) {
        if (ftruncate(w->fd, 0) != 0) { /* best effort */ }
    }
    release(w);
    /* A clip without its index is unreadable: do not leave it behind. */
    if (ret != PRW_OK && w->path) unlink(w->path);
    return ret;
}

void prw_abort(PrwWriter *w) {
    if (!w) return;
    w->finished = 1;
    if (w->fd >= 0 && !w->path) {
        if (ftruncate(w->fd, 0) != 0) { /* best effort */ }
    }
    release(w);
    if (w->path) unlink(w->path);
}

void prw_free(PrwWriter *w) {
    if (!w) return;
    if (!w->finished) prw_abort(w);
    free(w->path);
    free(w);
}

int64_t prw_frames_written(const PrwWriter *w) { return w ? w->frames_written : 0; }
int64_t prw_bytes_written(const PrwWriter *w) { return w ? w->bytes_written : 0; }
const char *prw_last_error(const PrwWriter *w) { return w ? w->error : "no writer"; }
