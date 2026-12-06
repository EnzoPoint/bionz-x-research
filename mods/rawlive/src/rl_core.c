/* RawLive core, see rl_core.h. Same RLF1 layout as outil/rlf.py. */
#include "rl_core.h"

uint64_t rl_udiv64(uint64_t n, uint64_t d) {
    uint64_t q = 0, r = 0;
    int i;
    if (!d) return 0;
    for (i = 63; i >= 0; i--) {
        r = (r << 1) | ((n >> i) & 1u);
        if (r >= d) { r -= d; q |= (uint64_t)1 << i; }
    }
    return q;
}

uint32_t rl_crc32(const uint8_t *p, uint32_t n) {
    uint32_t c = 0xffffffffu, i;
    int k;
    for (i = 0; i < n; i++) {
        c ^= p[i];
        for (k = 0; k < 8; k++) c = (c >> 1) ^ (0xedb88320u & (0u - (c & 1u)));
    }
    return ~c;
}

static void w32(uint8_t *p, uint32_t v) { p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); p[2] = (uint8_t)(v >> 16); p[3] = (uint8_t)(v >> 24); }
static void w64(uint8_t *p, uint64_t v) { w32(p, (uint32_t)v); w32(p + 4, (uint32_t)(v >> 32)); }
static uint32_t r32(const uint8_t *p) { return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24); }
static uint64_t r64(const uint8_t *p) { return (uint64_t)r32(p) | ((uint64_t)r32(p + 4) << 32); }

/* Field offsets (rlf.py mirrors them). */
enum { O_MAGIC = 0, O_VER = 4, O_DATA = 8, O_CLIP = 12, O_FILE = 16, O_N = 20, O_FLAGS = 24,
       O_W = 28, O_LB = 32, O_LINES = 36, O_FB = 40, O_COMP = 44, O_CFA = 48, O_BLACK = 52,
       O_WHITE = 56, O_BITS = 60, O_CURVE = 64, O_FPSN = 80, O_FPSD = 84, O_MODE = 88,
       O_LRING = 92, O_LBUSY = 96, O_LNODONE = 100, O_ALIGN = 104, O_STEP = 108, O_T0 = 112,
       O_RATE = 120, O_SKIP = 124, O_TABLE = 128, O_A390 = 2304,
       ENTRY = 32, O_EXT = 3072, O_MISS = O_EXT + 48 };

void rl_hdr_build(const rl_hdr *h, uint8_t *o) {
    uint32_t i, n = h->n_frames > RL_MAX_TABLE ? RL_MAX_TABLE : h->n_frames;
    for (i = 0; i < RL_HDR_PAGE; i++) o[i] = 0;
    w32(o + O_MAGIC, RL_MAGIC); w32(o + O_VER, RL_VERSION); w32(o + O_DATA, h->data_off);
    w32(o + O_CLIP, h->clip_id); w32(o + O_FILE, h->file_index); w32(o + O_N, n); w32(o + O_FLAGS, h->flags);
    w32(o + O_W, h->width_px); w32(o + O_LB, h->line_bytes); w32(o + O_LINES, h->lines); w32(o + O_FB, h->frame_bytes);
    w32(o + O_COMP, h->compression); w32(o + O_CFA, h->cfa); w32(o + O_BLACK, h->black); w32(o + O_WHITE, h->white);
    w32(o + O_BITS, h->bits);
    for (i = 0; i < 4; i++) w32(o + O_CURVE + 4 * i, h->curve[i]);
    w32(o + O_FPSN, h->fps_num); w32(o + O_FPSD, h->fps_den); w32(o + O_MODE, h->sensor_mode);
    w32(o + O_LRING, h->lost_ring); w32(o + O_LBUSY, h->lost_busy); w32(o + O_LNODONE, h->lost_nodone);
    w32(o + O_ALIGN, h->align_bytes); w32(o + O_STEP, h->step); w64(o + O_T0, h->t0_us);
    w32(o + O_RATE, h->rate_mhz); w32(o + O_SKIP, h->skipped);
    for (i = 0; i < n; i++) {
        uint8_t *e = o + O_TABLE + ENTRY * i;
        w32(e, h->fr[i].seq); w32(e + 4, h->fr[i].lost_before); w64(e + 8, h->fr[i].t_us);
        w32(e + 16, h->fr[i].offset); w32(e + 20, h->fr[i].bytes); w32(e + 24, h->fr[i].slot);
        w32(e + 28, h->fr[i].flags); w32(o + O_A390 + 8 * i, h->fr[i].a390); w32(o + O_A390 + 8 * i + 4, h->fr[i].chg);
    }
    if (h->ext) {
        uint32_t m = h->n_miss > RL_MAX_MISS ? RL_MAX_MISS : h->n_miss;
        w32(o + O_EXT, RL_EXT_MAGIC); w32(o + O_EXT + 4, h->cad_mhz); w32(o + O_EXT + 8, h->wall_mhz);
        w32(o + O_EXT + 12, h->frames_armed); w32(o + O_EXT + 16, h->frames_done); w32(o + O_EXT + 20, h->miss_prep);
        w32(o + O_EXT + 24, h->prep_poll); w32(o + O_EXT + 28, h->prep_late); w32(o + O_EXT + 32, h->miss_total);
        w32(o + O_EXT + 36, m); w32(o + O_EXT + 40, h->lines_ok);
        for (i = 0; i < m; i++) w32(o + O_MISS + 4 * i, h->miss[i]);
    }
    w32(o + RL_HDR_PAGE - 4, rl_crc32(o, RL_HDR_PAGE - 4));
}

int rl_hdr_check(const uint8_t *in, rl_hdr *h) {
    uint32_t i;
    if (r32(in + O_MAGIC) != RL_MAGIC) return -1;
    if (r32(in + O_VER) != RL_VERSION) return -2;
    if (r32(in + RL_HDR_PAGE - 4) != rl_crc32(in, RL_HDR_PAGE - 4)) return -3;
    h->data_off = r32(in + O_DATA); h->clip_id = r32(in + O_CLIP); h->file_index = r32(in + O_FILE);
    h->n_frames = r32(in + O_N); h->flags = r32(in + O_FLAGS);
    if (h->n_frames > RL_MAX_TABLE || h->data_off < RL_HDR_PAGE) return -4;
    h->width_px = r32(in + O_W); h->line_bytes = r32(in + O_LB); h->lines = r32(in + O_LINES); h->frame_bytes = r32(in + O_FB);
    h->compression = r32(in + O_COMP); h->cfa = r32(in + O_CFA); h->black = r32(in + O_BLACK); h->white = r32(in + O_WHITE);
    h->bits = r32(in + O_BITS);
    for (i = 0; i < 4; i++) h->curve[i] = r32(in + O_CURVE + 4 * i);
    h->fps_num = r32(in + O_FPSN); h->fps_den = r32(in + O_FPSD); h->sensor_mode = r32(in + O_MODE);
    h->lost_ring = r32(in + O_LRING); h->lost_busy = r32(in + O_LBUSY); h->lost_nodone = r32(in + O_LNODONE);
    h->align_bytes = r32(in + O_ALIGN); h->step = r32(in + O_STEP); h->t0_us = r64(in + O_T0);
    h->rate_mhz = r32(in + O_RATE); h->skipped = r32(in + O_SKIP);
    for (i = 0; i < h->n_frames; i++) {
        const uint8_t *e = in + O_TABLE + ENTRY * i;
        h->fr[i].seq = r32(e); h->fr[i].lost_before = r32(e + 4); h->fr[i].t_us = r64(e + 8);
        h->fr[i].offset = r32(e + 16); h->fr[i].bytes = r32(e + 20); h->fr[i].slot = r32(e + 24);
        h->fr[i].flags = r32(e + 28); h->fr[i].a390 = r32(in + O_A390 + 8 * i); h->fr[i].chg = r32(in + O_A390 + 8 * i + 4);
    }
    h->ext = r32(in + O_EXT) == RL_EXT_MAGIC;
    h->cad_mhz = h->wall_mhz = h->frames_armed = h->frames_done = h->miss_prep = 0;
    h->prep_poll = h->prep_late = h->miss_total = h->n_miss = h->lines_ok = 0;
    if (h->ext) {
        h->cad_mhz = r32(in + O_EXT + 4); h->wall_mhz = r32(in + O_EXT + 8); h->frames_armed = r32(in + O_EXT + 12);
        h->frames_done = r32(in + O_EXT + 16); h->miss_prep = r32(in + O_EXT + 20); h->prep_poll = r32(in + O_EXT + 24);
        h->prep_late = r32(in + O_EXT + 28); h->miss_total = r32(in + O_EXT + 32); h->n_miss = r32(in + O_EXT + 36);
        h->lines_ok = r32(in + O_EXT + 40);
        if (h->n_miss > RL_MAX_MISS) return -5;
        for (i = 0; i < h->n_miss; i++) h->miss[i] = r32(in + O_MISS + 4 * i);
    }
    return 0;
}

uint32_t rl_hdr_zone(uint32_t n_frames, uint32_t frame_bytes, uint32_t align) {
    uint32_t used = RL_HDR_PAGE + n_frames * frame_bytes;
    uint32_t pad = (align - (used & (align - 1u))) & (align - 1u);
    return RL_HDR_PAGE + pad;
}

uint32_t rl_pick(const volatile uint32_t *state, const volatile uint32_t *seq, uint32_t nslots,
                 uint32_t filled_value, uint32_t max, uint32_t *idx) {
    uint32_t n = 0, i, best, have_last = 0, last = 0;
    while (n < max) {
        best = 0xffffffffu;
        for (i = 0; i < nslots; i++) {
            if (state[i] != filled_value || (have_last && seq[i] <= last)) continue;
            if (best == 0xffffffffu || seq[i] < seq[best]) best = i;
        }
        if (best == 0xffffffffu) break;
        idx[n++] = best;
        last = seq[best];
        have_last = 1;
    }
    return n;
}

uint32_t rl_zones(uint32_t hdr_pa, uint32_t hdr_zone, const uint32_t *slot_pa, const uint32_t *idx,
                  uint32_t n, uint32_t frame_bytes, rl_zone *z) {
    uint32_t i;
    if (n == 0 || n > RL_MAX_FPF || (hdr_zone & 511u) || (frame_bytes & 511u)) return 0;
    z[0].phys = hdr_pa; z[0].size = hdr_zone;
    for (i = 0; i < n; i++) { z[1 + i].phys = slot_pa[idx[i]]; z[1 + i].size = frame_bytes; }
    return n + 1u;
}
