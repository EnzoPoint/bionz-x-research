/* rl_v66.h -- RawLive V66 (V1 release candidate): pure helpers, no syscall, host-testable (build-v66/test_v66.c).
 * Offline, never run on a camera. Included by rl_mod.c under RL_V66.
 *
 *   view clock   the heartbeat thread (50 ms) notes (time, seq) pairs ; each view's t_us is the time the id4 counter reached
 *                its seq, interpolated between the two notes around it (audit V64 #20), instead of the time the worker saw it ;
 *   sentinel     checked on the first V66_SENT_FIRST views of each clip and then on 1 view in V66_SENT_EVERY (audit #9) ;
 *   log          two files of V66_LOG_HALF bytes at most (rawlive.log, rawlive.old.log), circular (audit #7) ;
 *   card         need of the band at 23.976 views per s against the measured card rate, advised band (audit #34) ;
 *   watchdog     the watch thread beats for the worker while it is inside a card write shorter than V66_WRITE_MAX_MS (#2). */
#ifndef RL_V66_H
#define RL_V66_H
#include <stdint.h>
#include "rl_core.h"   /* rl_udiv64: no libgcc in the mod */

#define V66_TQ_N         128u        /* 6.4 s of 50 ms notes */
#define V66_SENT_FIRST   3u
#define V66_SENT_EVERY   24u
#define V66_LOG_HALF     (128u << 10)
#define V66_WRITE_MAX_MS 15000u
#define V66_WATCH_STALE_MS 500u
#define V66_CARD_MARGIN  85u         /* % of the card test rate the band may need (camera: 41 MB/s in the test, 29 to 40 in clips) */

/* pause reasons added to rd64's (v63_pause_why) */
enum { V66_WHY_WATCH = 0x200u, V66_WHY_ABORT = 0x400u, V66_WHY_HOOK = 0x800u };

struct v66_tq {
    volatile uint32_t n;                     /* notes written (index of the next one) */
    volatile uint32_t seq[V66_TQ_N];
    volatile uint32_t tlo[V66_TQ_N], thi[V66_TQ_N];
};

static void v66_tq_init(struct v66_tq *q) { q->n = 0; }
/* writer: one thread only (heartbeat) ; the reader skips the oldest note, which may be the one being written */
static void v66_tq_put(struct v66_tq *q, uint64_t t, uint32_t seq) {
    uint32_t i = q->n % V66_TQ_N;
    q->seq[i] = seq; q->tlo[i] = (uint32_t)t; q->thi[i] = (uint32_t)(t >> 32);
    __sync_synchronize();
    q->n = q->n + 1u;
}
static uint64_t v66_tq_t(const struct v66_tq *q, uint32_t i) { return ((uint64_t)q->thi[i] << 32) | q->tlo[i]; }
/* time the counter reached seq: notes a (seq_a < seq) and b (seq_b >= seq), consecutive, linear in between ; the newest note
 * may be older than the view: (t_now, seq_now), read by the caller just now, is then the closing note.
 * 1 found (*t, *err_us = half the time per id4 between the two notes), 0 not in the ring (view older than 6.4 s). */
#ifdef RL_V67
#define V66_KEEP __attribute__((unused))   /* v6.7 uses v67_tq_at and v67_sent_check ; the V66 helpers stay for the tests */
#else
#define V66_KEEP
#endif
V66_KEEP static int v66_tq_at(const struct v66_tq *q, uint32_t seq, uint64_t t_now, uint32_t seq_now, uint64_t *t, uint32_t *err_us) {
    uint32_t n = q->n, k, m = n < V66_TQ_N ? n : V66_TQ_N - 1u;
    if (m < 1u) return 0;
    for (k = n - m; k < n; k++) {
        uint32_t a = k % V66_TQ_N, sa = q->seq[a], sb;
        uint64_t ta = v66_tq_t(q, a), tb, dt;
        if (k + 1u < n) { uint32_t b = (k + 1u) % V66_TQ_N; sb = q->seq[b]; tb = v66_tq_t(q, b); }
        else { sb = seq_now; tb = t_now; }
        if ((int32_t)(sa - seq) < 0 && (int32_t)(sb - seq) >= 0) {
            uint32_t ds = sb - sa;
            dt = tb > ta ? tb - ta : 0u;
            *t = ta + (ds ? rl_udiv64(dt * (uint64_t)(seq - sa), ds) : 0u);
            *err_us = ds ? (uint32_t)rl_udiv64(dt, (uint64_t)ds * 2u) : 0u;
            return 1;
        }
    }
    return 0;
}

#ifdef RL_V67
/* v6.7 (audit app V66 #1 and #2): the id4 counter moves by steps, so a straight line between two notes crosses seq about half
 * an id4 after the counter reached it (18.6 ms late on average in the app audit) ; v67 aims at seq - 0.5 instead, and the
 * bound is the whole time per id4 between the two notes (the counter reached seq somewhere inside one id4 period of the
 * estimate ; the app audit saw 41 ms against a 28 ms half bound). RL66 layout 2 says so (the app removes nothing then). */
static int v67_tq_at(const struct v66_tq *q, uint32_t seq, uint64_t t_now, uint32_t seq_now, uint64_t *t, uint32_t *err_us) {
    uint32_t n = q->n, k, m = n < V66_TQ_N ? n : V66_TQ_N - 1u;
    if (m < 1u) return 0;
    for (k = n - m; k < n; k++) {
        uint32_t a = k % V66_TQ_N, sa = q->seq[a], sb;
        uint64_t ta = v66_tq_t(q, a), tb, dt;
        if (k + 1u < n) { uint32_t b = (k + 1u) % V66_TQ_N; sb = q->seq[b]; tb = v66_tq_t(q, b); }
        else { sb = seq_now; tb = t_now; }
        if ((int32_t)(sa - seq) < 0 && (int32_t)(sb - seq) >= 0) {
            uint32_t ds = sb - sa;
            dt = tb > ta ? tb - ta : 0u;
            *t = ta + (ds ? rl_udiv64(dt * (uint64_t)(2u * (seq - sa) - 1u), 2u * (uint64_t)ds) : 0u);
            *err_us = ds ? (uint32_t)rl_udiv64(dt, ds) : 0u;
            return 1;
        }
    }
    return 0;
}
/* v6.7 (audit V66 #9): a slot laid with the sentinel is checked at its next view, whatever k (V66 also asked k % 24 == 0
 * on that view, 11 views later with 11 slots: only the first views of a clip were ever checked) */
static int v67_sent_check(uint32_t laid) { return laid != 0u; }
/* v6.7 (audit app V66 #3): 1 when the card may not take another file after this one (room for less than two more of the
 * same size above the reserve): the RL66 card bit is then written in a file that does reach the card */
static int v67_card_low(uint64_t free_bytes, uint64_t reserve, uint32_t size) {
    return free_bytes < reserve + 3u * (uint64_t)size;
}
#endif

/* sentinel sampling: k = views written since the clip start (0-based) */
V66_KEEP static int v66_sent_sample(uint32_t k) { return k < V66_SENT_FIRST || (k % V66_SENT_EVERY) == 0u; }

/* card verdict: bytes per second the band needs at 24000/1001 views per s ; *advise = largest band of lines[] (bytes per
 * line lb, zone rounded to 512) that fits in V66_CARD_MARGIN % of the card. 0 ok, 1 slow (views will be skipped) */
static uint32_t v66_need_Bps(uint32_t stored) { return (uint32_t)rl_udiv64((uint64_t)stored * 24000u, 1001u); }
static int v66_card_verdict(uint32_t card_Bps, uint32_t stored, uint32_t lb, const uint32_t *lines, uint32_t nb, uint32_t *advise) {
    uint64_t budget = rl_udiv64((uint64_t)card_Bps * V66_CARD_MARGIN, 100u);
    uint32_t i;
    *advise = 0;
    for (i = 0; i < nb; i++) {
        uint32_t st = (lines[i] * lb + 511u) & ~511u;
        if (v66_need_Bps(st) <= budget && lines[i] > *advise) *advise = lines[i];
    }
    return v66_need_Bps(stored) > budget ? 1 : 0;
}

/* watch thread side of the key watchdog: 1 if it may beat for the worker (alive, inside a card write started busy_ms) */
static int v66_may_beat(uint32_t worker_alive, uint32_t busy_ms, uint32_t now_ms) {
    return worker_alive && busy_ms && (now_ms - busy_ms) < V66_WRITE_MAX_MS;
}
static int v66_watch_stale(uint32_t watch_ms, uint32_t now_ms) { return (int32_t)(now_ms - watch_ms) > (int32_t)V66_WATCH_STALE_MS; }
#endif
