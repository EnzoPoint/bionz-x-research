/* rl_son.c -- RawLive sound module, see rl_son.h. STANDALONE, NOT YET INTEGRATED, NEVER RUN ON A CAMERA.
 *
 * Every plain sync entry e says: at worker time e.t_us, Sony had written e.sony_abs bytes since the clip's first
 * position read, and the byte Sony wrote at e.sony_abs lands at offset e.pcm_off of the clip's audio stream
 * (it may be beyond what was stored at that instant: the copy runs behind). Between two GAP entries,
 * pcm_off - sony_abs is constant. A GAP entry is the boundary of a new mapping: Sony byte e.sony_abs is the first
 * one kept after the lost bytes and lands at e.pcm_off ; the lost Sony bytes are the change of
 * (pcm_off - sony_abs) just before it. Its t_us is only the read time: leave it out of the time fit.
 */
#include "rl_son.h"

/* ---- small helpers, no libc --------------------------------------------------------------------- */
uint64_t rls_udiv64(uint64_t n, uint64_t d) {
    uint64_t q = 0, r = 0;
    int i;
    if (!d) return ~(uint64_t)0;
    for (i = 63; i >= 0; i--) {
        r = (r << 1) | ((n >> i) & 1u);
        if (r >= d) { r -= d; q |= (uint64_t)1 << i; }
    }
    return q;
}

static uint32_t crc_step(uint32_t c, const uint8_t *p, uint32_t n) {
    uint32_t i, k;
    for (i = 0; i < n; i++) {
        c ^= p[i];
        for (k = 0; k < 8u; k++) c = (c >> 1) ^ (0xedb88320u & (0u - (c & 1u)));
    }
    return c;
}

static void put32(uint8_t *p, uint32_t v) { p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); p[2] = (uint8_t)(v >> 16); p[3] = (uint8_t)(v >> 24); }
static void put64(uint8_t *p, uint64_t v) { put32(p, (uint32_t)v); put32(p + 4, (uint32_t)(v >> 32)); }

static void path_of(rls_state *s, const char *name) {
    uint32_t n = 0, i;
    for (i = 0; s->dir[i] && n < sizeof s->path - 1u; i++) s->path[n++] = s->dir[i];
    if (n < sizeof s->path - 1u) s->path[n++] = '/';
    for (i = 0; name[i] && n < sizeof s->path - 1u; i++) s->path[n++] = name[i];
    s->path[n] = 0;
}

static void chunk_name(char out[16], uint32_t k) {   /* A0000000.PCM, 8.3 */
    int i;
    static const uint32_t P10[7] = { 1000000u, 100000u, 10000u, 1000u, 100u, 10u, 1u };
    out[0] = 'A';
    for (i = 0; i < 7; i++) { char d = '0'; while (k >= P10[i]) { k -= P10[i]; d++; } out[1 + i] = d; }   /* no division */
    out[8] = '.'; out[9] = 'P'; out[10] = 'C'; out[11] = 'M'; out[12] = 0;
}

/* ---- pure logic --------------------------------------------------------------------------------- */
int rls_ring_ok(uint32_t base, uint32_t size) {
    if (size < RLS_SIZE_MIN || size > RLS_SIZE_MAX || (size & 511u) || (base & 511u)) return 0;
    if (base < RLS_ZONE_LO || base >= RLS_ZONE_HI) return 0;
    return size <= RLS_ZONE_HI - base;               /* whole ring inside the zone, no overflow */
}

uint32_t rls_wp_end(uint32_t base, uint32_t size, uint32_t wp, uint32_t bias) {
    uint32_t o;
    if (wp >= base && wp - base < size) o = wp - base;
    else if (wp < size) o = wp;
    else return 0xffffffffu;
    o &= ~3u;
    o += bias;
    if (o >= size) o -= size;
    return o;
}

uint32_t rls_fwd(uint32_t size, uint32_t a, uint32_t b) { return b >= a ? b - a : b + size - a; }

uint32_t rls_split(uint32_t size, uint32_t off, uint32_t len, uint32_t run_off[2], uint32_t run_len[2]) {
    if (!len || off >= size || len > size) return 0;
    run_off[0] = off;
    if (len <= size - off) { run_len[0] = len; return 1u; }
    run_len[0] = size - off;
    run_off[1] = 0;
    run_len[1] = len - run_len[0];
    return 2u;
}

uint32_t rls_page_run(uint32_t base, uint32_t size, uint32_t off, uint32_t len) {
    uint32_t pa = base + off, to_page = RLS_PAGE - (pa & (RLS_PAGE - 1u)), to_end = size - off;
    uint32_t n = len;
    if (n > to_page) n = to_page;
    if (n > to_end) n = to_end;
    return n;
}

uint32_t rls_reg_runs(uint32_t ch, uint32_t pa[2], uint32_t nw[2]) {
    uint32_t b = RLS_AUDIO_BASE + ch * RLS_CH_STEP;
    pa[0] = b + RLS_REG_ADDR; nw[0] = 2u;            /* +0x00 ring address, +0x04 size */
    pa[1] = b + RLS_REG_WP;   nw[1] = 1u;            /* +0x14 write position ; +0x1C and +0x3C never */
    return 2u;
}

uint32_t rls_wdf_zones(uint32_t base, uint32_t size, uint32_t off, uint32_t len, rls_zone z[2]) {
    uint32_t ro[2], rl[2], n, i;
    if ((off & 511u) || (len & 511u) || (size & 511u) || (base & 511u)) return 0;
    n = rls_split(size, off, len, ro, rl);
    for (i = 0; i < n; i++) { z[i].phys = base + ro[i]; z[i].size = rl[i]; }
    return n;
}

void rls_sync_add(rls_state *s, uint64_t t_us, uint64_t sony_abs, uint32_t pcm_off, uint32_t flags) {
    if (!s->sync_stride) s->sync_stride = 1u;
    /* plain entries are thinned by the stride ; START, GAP and END always go in */
    if (!(flags & (RLS_SE_START | RLS_SE_GAP | RLS_SE_END))) {
        if (++s->sync_skip < s->sync_stride) return;
    }
    s->sync_skip = 0;
    if (s->n_sync >= RLS_MAX_SYNC) {                 /* full: keep entry 0, every other plain one, all marked ones */
        uint32_t i, k = 1, plain = 0;
        for (i = 1; i < s->n_sync; i++) {
            int keep = (s->sync[i].flags & (RLS_SE_START | RLS_SE_GAP | RLS_SE_END)) || (plain++ & 1u);
            if (keep) s->sync[k++] = s->sync[i];
        }
        s->n_sync = k;
        s->sync_stride *= 2u;
        if (s->n_sync >= RLS_MAX_SYNC) return;       /* only marked entries left: drop the new one */
    }
    s->sync[s->n_sync].t_us = t_us;
    s->sync[s->n_sync].sony_abs = sony_abs;
    s->sync[s->n_sync].pcm_off = pcm_off;
    s->sync[s->n_sync].flags = flags;
    s->sync[s->n_sync].ch0_wp = s->wp0_raw;
    s->sync[s->n_sync].ch1_wp = s->wp1_raw;
    s->n_sync++;
}

uint32_t rls_side_bytes(const rls_state *s) { return RLS_HDR + RLS_ENTRY * s->n_sync; }

uint32_t rls_side_build(const rls_state *s, uint8_t *out, uint32_t cap) {
    uint32_t need = rls_side_bytes(s), i, c;
    if (cap < need) return 0;
    for (i = 0; i < RLS_HDR; i++) out[i] = 0;
    put32(out + 0, RLS_MAGIC); put32(out + 4, RLS_VERSION); put32(out + 8, RLS_HDR);
    put32(out + 12, s->flags | s->flags_cfg); put32(out + 16, s->ch); put32(out + 20, s->base); put32(out + 24, s->size);
    put32(out + 28, s->rate_Bps); put32(out + 32, 48000u); put32(out + 36, 2u); put32(out + 40, 16u);
    put32(out + 44, s->pcm_bytes); put32(out + 48, (uint32_t)s->lost_bytes); put32(out + 52, s->n_sync);
    put32(out + 56, (s->mode & 0xffu) | ((s->wp_bias & 0xffu) << 8) | ((s->chunks & 0xffffu) << 16));
    for (i = 0; i < s->n_sync; i++) {
        uint8_t *e = out + RLS_HDR + RLS_ENTRY * i;
        put64(e, s->sync[i].t_us); put64(e + 8, s->sync[i].sony_abs);
        put32(e + 16, s->sync[i].pcm_off); put32(e + 20, s->sync[i].flags);
        put32(e + 24, s->sync[i].ch0_wp); put32(e + 28, s->sync[i].ch1_wp);
    }
    c = crc_step(0xffffffffu, out, 60u);
    c = crc_step(c, out + RLS_HDR, need - RLS_HDR);
    put32(out + 60, ~c);
    return need;
}

#ifdef RL_V71A
/* v7.1 (audit V68 #9): a periodic AUDIO.RLA image must not announce more PCM than the card holds: header pcm_bytes capped to
 * pcm_max (bytes already written to AUDIO.PCM), CRC recomputed. Returns n. */
uint32_t rls_side_clamp(uint8_t *out, uint32_t n, uint32_t pcm_max) {
    uint32_t c, v;
    if (n < RLS_HDR) return n;
    v = (uint32_t)out[44] | ((uint32_t)out[45] << 8) | ((uint32_t)out[46] << 16) | ((uint32_t)out[47] << 24);
    if (v <= pcm_max) return n;
    put32(out + 44, pcm_max);
    c = crc_step(0xffffffffu, out, 60u);
    c = crc_step(c, out + RLS_HDR, n - RLS_HDR);
    put32(out + 60, ~c);
    return n;
}
#endif

/* ---- with callbacks ----------------------------------------------------------------------------- */
static void stop_sound(rls_state *s, uint32_t flag) { s->flags |= flag; s->active = 0; }

/* Write position: one guarded read of +0x14, timed at its midpoint. 0xffffffff if refused or outside. */
static uint32_t read_end(rls_state *s, const rls_ops *o, uint64_t *t) {
    uint32_t pa[2], nw[2], wp = 0, e;
    uint64_t t0, t1;
    rls_reg_runs(s->ch, pa, nw);
    t0 = o->now_us(o->ctx);
#ifdef RL_V68
    {   int r = o->rd_run(o->ctx, pa[1], nw[1], &wp);
        if (r == RLS_RD_BUSY) { s->busy_reads++; return 0xfffffffeu; }   /* page not mapped, no fault: next tick */
        if (r) { stop_sound(s, RLS_F_FAULT); return 0xffffffffu; } }
#else
    if (o->rd_run(o->ctx, pa[1], nw[1], &wp)) { stop_sound(s, RLS_F_FAULT); return 0xffffffffu; }
#endif
    t1 = o->now_us(o->ctx);
    *t = t0 + ((t1 - t0) >> 1);
    s->reads++;
    s->wp0_raw = wp;
    e = rls_wp_end(s->base, s->size, wp, s->wp_bias);
    if (e == 0xffffffffu) stop_sound(s, RLS_F_WP_OUTSIDE);
    return e;
}

/* Second channel's position, read right after the first: bytes it trails the first channel's end e by, or
 * 0xffffffff when there is none, it is outside the ring, or it is not behind by less than half a ring. */
static uint32_t read_behind2(rls_state *s, const rls_ops *o, uint32_t e) {
    uint32_t pa[2], nw[2], wp = 0, e2, d;
    if (s->ch2nd > 2u || !s->active) return 0xffffffffu;
    rls_reg_runs(s->ch2nd, pa, nw);
#ifdef RL_V68
    {   int r = o->rd_run(o->ctx, pa[1], nw[1], &wp);
        if (r == RLS_RD_BUSY) { s->busy_reads++; return 0xfffffffeu; }   /* the caller skips this tick */
        if (r) { stop_sound(s, RLS_F_FAULT); return 0xffffffffu; } }
#else
    if (o->rd_run(o->ctx, pa[1], nw[1], &wp)) { stop_sound(s, RLS_F_FAULT); return 0xffffffffu; }
#endif
    s->wp1_raw = wp;
    e2 = rls_wp_end(s->base, s->size, wp, s->wp_bias);
    if (e2 == 0xffffffffu) { s->flags |= RLS_F_CH2_ODD; return 0xffffffffu; }
    d = rls_fwd(s->size, e2, e);
    if (d >= (s->size >> 1)) { s->flags |= RLS_F_CH2_ODD; return 0xffffffffu; }
    if (d > s->behind2_max) s->behind2_max = d;
    return d;
}

static int stage_flush(rls_state *s, const rls_ops *o) {
    int w;
    if (!s->stage_n) return 0;
    w = o->f_write(o->ctx, s->fh, s->stage, s->stage_n);
    s->card_writes++;
    if (w != (int)s->stage_n) { stop_sound(s, RLS_F_CARD_ERR); s->stage_n = 0; return -1; }
    s->stage_n = 0;
    return 0;
}

/* COPY mode: [off, off + len) of the ring into the staging buffer, one page run (one mapping) at a time. */
#ifdef RL_V68
/* v6.8 FIFO mode (sound thread): [off, off + len) of the ring into the RAM FIFO, one page run (one mapping) at a time, never
 * past the FIFO's free room (the rest stays in the ring: taken at the next tick, or lost by the overrun skip). No card call. */
static int copy_fifo(rls_state *s, const rls_ops *o, uint32_t off, uint32_t len) {
    uint32_t ro[2], rl[2], n, r, used, room;
    used = s->f_head - __atomic_load_n(&s->f_tail, __ATOMIC_ACQUIRE);
    room = s->fifo_cap - used;
    if (len > room) { len = room & ~3u; s->fifo_full_n++; s->flags |= RLS_F_FIFO_FULL; }
    n = rls_split(s->size, off, len, ro, rl);
    for (r = 0; r < n; r++) {
        uint32_t at = ro[r], left = rl[r];
        while (left) {
            uint32_t run = rls_page_run(s->base, s->size, at, left), to_end = s->fifo_cap - s->f_wr;
            int k;
            if (run > to_end) run = to_end;
            k = o->rd_run(o->ctx, s->base + at, run >> 2, (uint32_t *)(void *)(s->fifo + s->f_wr));
            if (k == RLS_RD_BUSY) { s->busy_reads++; return 0; }   /* what is copied so far stays counted ; the rest next tick */
            if (k) { stop_sound(s, RLS_F_FAULT); return -1; }
            s->f_wr += run;
            if (s->f_wr == s->fifo_cap) s->f_wr = 0;
            s->pcm_bytes += run;
            s->copied_abs += run;
            __atomic_store_n(&s->f_head, s->f_head + run, __ATOMIC_RELEASE);   /* bytes visible to the worker after their copy */
            at += run; left -= run;
            if (at == s->size) at = 0;
        }
    }
    used = s->f_head - __atomic_load_n(&s->f_tail, __ATOMIC_ACQUIRE);
    if (used > s->fifo_peak) s->fifo_peak = used;
    return 0;
}
#endif
static int copy_out(rls_state *s, const rls_ops *o, uint32_t off, uint32_t len) {
    uint32_t ro[2], rl[2], n = rls_split(s->size, off, len, ro, rl), r;
#ifdef RL_V68
    if (s->fifo) return copy_fifo(s, o, off, len);
#endif
    for (r = 0; r < n; r++) {
        uint32_t at = ro[r], left = rl[r];
        while (left) {
            uint32_t run = rls_page_run(s->base, s->size, at, left), room = RLS_STAGE_BYTES - s->stage_n;
            if (run > room) run = room;
            if (o->rd_run(o->ctx, s->base + at, run >> 2, s->stage + (s->stage_n >> 2))) { stop_sound(s, RLS_F_FAULT); return -1; }
            s->stage_n += run;
            s->pcm_bytes += run;
            s->copied_abs += run;
            at += run; left -= run;
            if (at == s->size) at = 0;
            if (s->stage_n == RLS_STAGE_BYTES && stage_flush(s, o)) return -1;
        }
    }
    return 0;
}

/* WDF mode: one chunk file per whole multiple of the card cluster, zones straight in Sony's ring. */
static int wdf_out(rls_state *s, const rls_ops *o, uint32_t off, uint32_t len) {
    rls_zone z[2];
    char nm[16];
    uint32_t nz = rls_wdf_zones(s->base, s->size, off, len, z);
    if (!nz) { stop_sound(s, RLS_F_CARD_ERR); return -1; }
    chunk_name(nm, s->chunks);
    path_of(s, nm);
    s->card_writes++;
    if (o->f_wdf(o->ctx, s->path, len, z, nz) != 0) { stop_sound(s, RLS_F_CARD_ERR); return -1; }
    s->chunks++;
    s->pcm_bytes += len;
    s->copied_abs += len;
    return 0;
}

/* One read of the position, account for Sony's progress, then store what is safely behind it. */
static int step(rls_state *s, const rls_ops *o, int final) {
    uint64_t t, safe, behind;
    uint32_t e, d, len, off, b2, lag;
    if (!s->active) return -1;
#ifdef RL_V68
    if (s->fifo && __atomic_load_n(&s->card_err, __ATOMIC_ACQUIRE)) { stop_sound(s, RLS_F_CARD_ERR); return -1; }
#endif
    e = read_end(s, o, &t);
#ifdef RL_V68
    if (e == 0xfffffffeu) return 0;                  /* busy: nothing changed, the time since the last read keeps counting */
#endif
    if (e == 0xffffffffu) return -1;
    b2 = read_behind2(s, o, e);
    if (!s->active) return -1;
#ifdef RL_V68
    if (b2 == 0xfffffffeu) return 0;
#endif
    /* stay behind both channels: the second one may be the real writer (A6400: 0x3C00 behind channel 0) */
    lag = RLS_LAG_BYTES;
    if (b2 != 0xffffffffu && b2 + 1024u > lag) lag = b2 + 1024u;
    {   /* Sony's progress since the last read: the ring distance, plus whole rings when the time says so */
        uint64_t dt = t - s->t_last_read, dd, exp;
        uint32_t rate = s->rate_Bps ? s->rate_Bps : 192000u;
        d = rls_fwd(s->size, s->last_end, e);
        dd = d;
        exp = rls_udiv64((uint64_t)rate * dt, 1000000u);
#ifdef RL_V68
        if (dt > s->rd_gap_max_us) s->rd_gap_max_us = dt > 0xffffffffu ? 0xffffffffu : (uint32_t)dt;
        if (exp > (s->size >> 1)) {
            /* v6.8 (camera 06/12 19:43, clip 21: a 2.97 s card write 0.5 s into the clip, no rate measured yet, sound stopped
             * for 35 s): count the wraps from the time with the nominal rate when none is measured yet (crystal, error about
             * 1 %: under half a ring for minutes), never stop ; past the ring the overrun skip below records a GAP entry. */
            if (!s->rate_Bps || dt > RLS_RELOCK_US) { s->flags |= RLS_F_RELOCK; s->relocks++; }
            if (exp + (s->size >> 1) > dd) dd += rls_udiv64(exp + (s->size >> 1) - dd, s->size) * s->size;
        }
#else
        if (exp > (s->size >> 1)) {
            /* more than half a ring may have gone by (worker stalled by a slow card write): the distance alone is
             * ambiguous. With a measured rate (crystal: error far below half a ring over seconds) count the
             * wraps from the time ; without one, or after RLS_LOST_LOCK_US, stop the sound. */
            if (!s->rate_Bps || dt > RLS_LOST_LOCK_US) { stop_sound(s, RLS_F_LOST_LOCK); return -1; }
            if (exp + (s->size >> 1) > dd) dd += rls_udiv64(exp + (s->size >> 1) - dd, s->size) * s->size;
        }
#endif
        s->t_last_read = t;
        s->last_end = e;
        s->sony_abs += dd;
        d = dd > 0xffffffffu ? 0xffffffffu : (uint32_t)dd;
    }
    if (!s->moved) {
        if (d) s->moved = 1;
        else if (t - s->t_start > RLS_MOVE_US) { stop_sound(s, RLS_F_NOT_MOVING); return -1; }
        else return 0;
    }
    if (t - s->t_start >= 1000000u) {
        s->rate_Bps = (uint32_t)rls_udiv64(s->sony_abs * 1000000u, t - s->t_start);
        if (s->rate_Bps < RLS_RATE_MIN || s->rate_Bps > RLS_RATE_MAX) { stop_sound(s, RLS_F_RATE_ODD); return -1; }
    }
    safe = s->sony_abs > lag ? s->sony_abs - lag : 0;
    /* Fell behind by more than the ring minus the lag (card stall): the oldest bytes are gone. Skip to half a
     * ring behind Sony, record the gap ; the stream keeps a continuous pcm offset, the mapping jumps. */
    behind = s->sony_abs - s->copied_abs;
    if (behind > s->size - lag) {
        uint64_t to = s->sony_abs - (s->size >> 1);
        to &= ~(uint64_t)511u;
        s->lost_bytes += to - s->copied_abs;
        s->copied_abs = to;
        s->flags |= RLS_F_OVERRUN;
        /* GAP entry = the boundary: Sony byte `to` lands at the current stream end ; its time is the read time
         * (readers leave GAP entries out of the time fit) */
        rls_sync_add(s, t, s->copied_abs, s->pcm_bytes, RLS_SE_GAP);
    } else if (t - s->t_last_sync >= RLS_SYNC_EVERY_US || final) {
        rls_sync_add(s, t, s->sony_abs, s->pcm_bytes + (uint32_t)(s->sony_abs - s->copied_abs), final ? RLS_SE_END : 0u);
    }
    if (t - s->t_last_sync >= RLS_SYNC_EVERY_US) s->t_last_sync = t;
    if (safe <= s->copied_abs) return 0;
    len = (uint32_t)(safe - s->copied_abs);
    /* ring offset of copied_abs: Sony's end now minus what we are behind (behind <= size here) */
    behind = s->sony_abs - s->copied_abs;
    off = e >= (uint32_t)behind ? e - (uint32_t)behind : e + s->size - (uint32_t)behind;
    if (off >= s->size) off -= s->size;
    if (s->mode == RLS_MODE_WDF) {
        uint32_t a = s->align;
        len &= ~(a - 1u);                            /* whole clusters only (V22: total multiple of the cluster) */
        if (!len) { if (final) s->flags |= RLS_F_TAIL_DROPPED; return 0; }
        if (final && (uint32_t)(safe - s->copied_abs) != len) s->flags |= RLS_F_TAIL_DROPPED;
        return wdf_out(s, o, off, len);
    }
    len &= ~3u;
    if (copy_out(s, o, off, len)) return -1;
    return 0;
}

int rls_start(rls_state *s, const rls_ops *o, const char *clip_dir, uint32_t ch, uint32_t mode, uint32_t align,
              uint32_t wp_bias, uint32_t flags_cfg, uint32_t want_base, uint32_t want_size, uint32_t ch2nd) {
    uint32_t pa[2], nw[2], r[2] = { 0, 0 }, i, e;
#ifdef RL_V71A
    uint64_t t = 0;                                  /* v7.1 (audit V68 #4): never used unset */
#else
    uint64_t t;
#endif
    uint8_t *p = (uint8_t *)s;
#ifdef RL_V68
    uint8_t *ff = s->fifo;
    uint32_t fc = s->fifo_cap;
#endif
    for (i = 0; i < (uint32_t)((uint8_t *)s->sync - p); i++) p[i] = 0;   /* header part only: tables stay as they are */
#ifdef RL_V68
    s->fifo = ff; s->fifo_cap = fc;                  /* the FIFO stays ; its counters start at 0 (no producer runs here) */
#endif
#ifdef RL_V71A
    /* v7.1 (audit V68 #3): the V68 fields sit after the sync table and were never cleared: card_err stuck at 1 after one
     * write error (every later clip of the ON without sound), per-clip counters cumulated since ON, bytes of the previous
     * clip left in the FIFO. The sound thread is idle here (IDLE order, STOP acknowledged), the worker owns everything. */
    s->f_wr = s->f_rd = 0; s->f_head = s->f_tail = 0; s->card_err = 0;
    s->fifo_peak = s->fifo_full_n = s->busy_reads = s->relocks = s->drain_writes = s->rd_gap_max_us = 0;
#endif
    s->ch = ch; s->mode = mode; s->align = align; s->wp_bias = wp_bias; s->flags_cfg = flags_cfg;
    s->ch2nd = ch2nd == ch ? 0xffffffffu : ch2nd;
    s->sync_stride = 1u;
    for (i = 0; clip_dir[i] && i < sizeof s->dir - 1u; i++) s->dir[i] = clip_dir[i];
    s->dir[i] = 0;
    if (ch > 2u || (mode == RLS_MODE_WDF && (!o->f_wdf || align < 512u || (align & (align - 1u))))) { s->flags |= RLS_F_BAD_RING; return -1; }
    rls_reg_runs(ch, pa, nw);
#ifdef RL_V71A
    {   int rr = o->rd_run(o->ctx, pa[0], nw[0], r);   /* v7.1 (audit V68 #4): busy lock = no sound this clip, not a fault */
        if (rr) { if (rr != RLS_RD_BUSY) s->flags |= RLS_F_FAULT; return -1; } }
#else
    if (o->rd_run(o->ctx, pa[0], nw[0], r)) { s->flags |= RLS_F_FAULT; return -1; }
#endif
    s->base = r[0]; s->size = r[1];
    if (!rls_ring_ok(s->base, s->size) || (want_base && s->base != want_base) || (want_size && s->size != want_size)) {
        s->flags |= RLS_F_BAD_RING;
        return -1;
    }
    s->active = 1;
    e = read_end(s, o, &t);
    if (e == 0xffffffffu) return -1;
#ifdef RL_V71A
    if (e == 0xfffffffeu) { s->active = 0; return -1; }   /* v7.1 (audit V68 #4): busy, t unset: refused, no fault flag */
#endif
    (void)read_behind2(s, o, e);
    if (!s->active) return -1;
    s->last_end = e;
    s->t_start = s->t_last_read = s->t_last_tick = s->t_last_sync = t;
    /* reference (absolute 0, pcm 0) = Sony's end now rounded DOWN to 512 bytes: those <= 508 bytes are already
     * written, and every zone of the WDF mode then starts on a 512-byte boundary (the ring base is one too). */
    s->sony_abs = e & 511u;
    s->copied_abs = 0;
    s->n_sync = 0;
    s->stage_n = 0;
    rls_sync_add(s, t, s->sony_abs, (uint32_t)s->sony_abs, RLS_SE_START);
    if (mode == RLS_MODE_COPY) {
        path_of(s, "AUDIO.PCM");
        if (o->f_open(o->ctx, s->path, &s->fh) != 0) { stop_sound(s, RLS_F_CARD_ERR); return -1; }
        s->fh_open = 1;
    }
    return 0;
}

int rls_tick(rls_state *s, const rls_ops *o) {
    uint64_t t;
    if (!s->active) return -1;
    t = o->now_us(o->ctx);
    if (t - s->t_last_tick < RLS_TICK_US) return 0;
    s->t_last_tick = t;
    return step(s, o, 0);
}

int rls_stop(rls_state *s, const rls_ops *o) {
    uint32_t n, h = 0;
    int rc = 0;
#ifdef RL_V68
    if (s->fifo) {                                   /* the ring belongs to the sound side (rls_final): drain, then close */
        if (s->fh_open && rls_drain(s, o, 0xffffffffu) < 0) s->flags |= RLS_F_CARD_ERR;
    } else
#endif
    if (s->active) step(s, o, 1);
    if (s->fh_open) {
        if (s->active || s->stage_n) stage_flush(s, o);
        o->f_close(o->ctx, s->fh);
        s->fh_open = 0;
    }
    s->active = 0;
    s->stage_n = 0;
    if (!s->size) return -1;                          /* refused before the ring was known: nothing to describe */
    /* the audio file is closed: the staging buffer (64 KiB >= 64 + 32 x 2048) holds the sidecar image */
    n = rls_side_build(s, (uint8_t *)s->stage, RLS_STAGE_BYTES);
    path_of(s, "AUDIO.RLA");
    if (!n || o->f_open(o->ctx, s->path, &h) != 0) rc = -1;
    else {
        if (o->f_write(o->ctx, h, s->stage, n) != (int)n) rc = -1;
        if (o->f_close(o->ctx, h) != 0) rc = -1;
    }
    return rc;
}

#ifdef RL_V68
void rls_fifo_set(rls_state *s, uint8_t *fifo, uint32_t cap) {
    s->fifo = fifo;
    s->fifo_cap = fifo ? (cap & ~3u) : 0u;
    s->f_wr = s->f_rd = 0;
    s->f_head = s->f_tail = 0;
}

void rls_final(rls_state *s, const rls_ops *o) {
    if (s->active) step(s, o, 1);
    s->active = 0;
}

int rls_drain(rls_state *s, const rls_ops *o, uint32_t max) {
    uint32_t avail, done = 0;
    if (!s->fifo || !s->fh_open || s->card_err) return 0;
    avail = __atomic_load_n(&s->f_head, __ATOMIC_ACQUIRE) - s->f_tail;   /* bytes copied before f_head was published */
    while (avail && done < max) {
        uint32_t n = avail;
        int w;
        if (n > s->fifo_cap - s->f_rd) n = s->fifo_cap - s->f_rd;
        if (n > RLS_STAGE_BYTES) n = RLS_STAGE_BYTES;
        if (n > max - done) n = max - done;
#ifdef RL_V71A
        /* v7.1 (audit V68 #1): mid-clip only whole RLS_STAGE_BYTES blocks (V67's 64 KiB writes, 3 per second) ; the rest
         * goes at rls_stop (max = 0xffffffff). Per-clip counters start at 0 and the capacity is a multiple of 64 KiB, so a
         * whole block never straddles the end of the FIFO. */
        if (max != 0xffffffffu && n < RLS_STAGE_BYTES) break;
#endif
        w = o->f_write(o->ctx, s->fh, s->fifo + s->f_rd, n);
        s->card_writes++;
        s->drain_writes++;
        if (w != (int)n) { __atomic_store_n(&s->card_err, 1u, __ATOMIC_RELEASE); return -1; }
        s->f_rd += n;
        if (s->f_rd == s->fifo_cap) s->f_rd = 0;
        __atomic_store_n(&s->f_tail, s->f_tail + n, __ATOMIC_RELEASE);   /* room given back after the write */
        avail -= n; done += n;
    }
    return (int)done;
}
#endif
