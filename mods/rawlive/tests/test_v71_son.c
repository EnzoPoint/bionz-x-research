/* Host test of the V71 sound fixes (audit V68 #1, #3, #4, #9) on the real mod/rl_son.c (RL_V68 + RL_V71A), with a fake AudioIp
 * ring (192000 B/s, channel 1 0x3C00 behind), the sound thread simulated (rls_tick every 20 ms) and the worker (rls_drain every
 * 10 ms, at most 256 KiB per turn as V68_DRAIN_MAX). Mac only, no camera:
 *   clang -std=gnu11 -O1 -Wall -Wextra -Werror -fsanitize=address,undefined -Imod -o test_v71_son test_v71_son.c
 * Baseline (V68 behaviour, same scenarios): add -DNO_V71A. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#define RL_V68 1
#ifndef NO_V71A
#define RL_V71A 1
#endif
#include "rl_son.h"
#include "rl_son.c"

static int checks, fails;
#define CHECK(c) do { checks++; if (!(c)) { fails++; printf("FAIL line %d: %s\n", __LINE__, #c); } } while (0)

#define BASE 0x3e842400u
#define SIZE 0x0010e000u
static uint64_t clk, t_audio0;
static uint32_t busy_wp_at_start;                  /* 1: the next +0x14 read answers RLS_RD_BUSY */
static uint64_t sony_abs_now(void) { return (clk - t_audio0) * 192000u / 1000000u; }
static uint32_t wp_of(uint64_t abs) { uint32_t o = (uint32_t)(abs % SIZE) & ~63u; return BASE + (o ? o : SIZE) - 4u; }
static uint8_t pat(uint32_t ring_off) { return (uint8_t)(ring_off * 13u + (ring_off >> 8)); }

static int rd_run(void *ctx, uint32_t pa, uint32_t n, uint32_t *out) {
    (void)ctx;
    if (pa == RLS_AUDIO_BASE) { out[0] = BASE; if (n > 1) out[1] = SIZE; return 0; }
    if (pa == RLS_AUDIO_BASE + RLS_REG_WP) {
        if (busy_wp_at_start) { busy_wp_at_start = 0; return RLS_RD_BUSY; }
        out[0] = wp_of(sony_abs_now()); return 0;
    }
    if (pa == RLS_AUDIO_BASE + RLS_CH_STEP + RLS_REG_WP) { out[0] = wp_of(sony_abs_now() + SIZE - 0x3c00u); return 0; }
    if (pa >= BASE && pa + 4u * n <= BASE + SIZE) {
        for (uint32_t i = 0; i < n; i++) {
            uint32_t o = pa - BASE + 4u * i;
            out[i] = (uint32_t)pat(o) | ((uint32_t)pat(o + 1) << 8) | ((uint32_t)pat(o + 2) << 16) | ((uint32_t)pat(o + 3) << 24);
        }
        return 0;
    }
    return 1;
}
static uint64_t now_us_cb(void *ctx) { (void)ctx; return clk; }
#define MAXW 4096
static uint32_t wsz[MAXW], nw, fail_at, file_bytes, files_open;
static int f_open(void *ctx, const char *p, uint32_t *h) { (void)ctx; *h = strstr(p, "PCM") ? 7u : 8u; files_open++; if (*h == 7u) file_bytes = 0; return 0; }
static int f_write(void *ctx, uint32_t h, const void *b, uint32_t n) {
    (void)ctx; (void)b;
    if (nw < MAXW) wsz[nw] = n;
    nw++;
    if (fail_at && nw == fail_at) return -1;
    if (h == 7u) file_bytes += n;
    return (int)n;
}
static int f_close(void *ctx, uint32_t h) { (void)ctx; (void)h; files_open--; return 0; }

static rls_state *s;
static rls_ops o;
static uint8_t *fifo;
#define FIFO_CAP 0x180000u

/* one clip of `secs` seconds, card stall [st0, st1) ms (no drain), returns 0 when rls_start armed the sound */
static int clip(double secs, uint32_t st0, uint32_t st1, uint32_t *pcm_card, uint32_t *writes_mid_bad, uint32_t *wn) {
    uint64_t t0 = clk, end = clk + (uint64_t)(secs * 1e6);
    uint32_t n0, i, bad = 0;
    int r;
    nw = 0;
    r = rls_start(s, &o, "A:/RAWLIVE/C0001", 0u, RLS_MODE_COPY, 512u, RLS_WP_BIAS_LAST_WORD, 0u, BASE, SIZE, 1u);
    while (clk < end) {
        clk += 10000u;
        if (((clk - t0) / 10000u) % 2u == 0u && s->active) rls_tick(s, &o);
        uint32_t ms = (uint32_t)((clk - t0) / 1000u);
        if (!(ms >= st0 && ms < st1)) rls_drain(s, &o, 256u << 10);
    }
    rls_final(s, &o);
    n0 = nw;
    rls_stop(s, &o);                               /* drains the rest, closes, writes AUDIO.RLA (one more write) */
    for (i = 0; i + 2u < nw && i < MAXW; i++) if (wsz[i] != RLS_STAGE_BYTES) bad++;   /* last PCM write and the RLA excluded */
    (void)n0;
    *pcm_card = file_bytes; *writes_mid_bad = bad; *wn = nw;
    return r;
}

int main(void) {
    uint32_t pcm, bad, wn;
    int r;
    s = calloc(1, sizeof *s); fifo = malloc(FIFO_CAP);
    o.ctx = 0; o.rd_run = rd_run; o.now_us = now_us_cb; o.f_open = f_open; o.f_write = f_write; o.f_close = f_close; o.f_wdf = 0;
    clk = 5000000u; t_audio0 = 0;
    rls_fifo_set(s, fifo, FIFO_CAP);

    /* 1. a 20 s clip: every mid-clip AUDIO.PCM write is a whole 64 KiB block (audit #1) */
    r = clip(20.0, 0, 0, &pcm, &bad, &wn);
    printf("  clip 20 s: start %d, PCM writes %u (%.1f per s), not 64 KiB before the last %u, PCM on card %u (pcm_bytes %u), drain_writes %u\n",
           r, wn - 1u, (wn - 1u) / 20.0, bad, pcm, s->pcm_bytes, s->drain_writes);
    CHECK(r == 0);
#ifdef RL_V71A
    CHECK(bad == 0);
    CHECK((wn - 1u) / 20.0 < 3.5);
#endif
    CHECK(pcm == s->pcm_bytes && pcm > 19u * 192000u);

    /* 2. same with a 3 s card stall at 8 s: still whole blocks, nothing lost */
    r = clip(20.0, 8000, 11000, &pcm, &bad, &wn);
    printf("  clip 20 s, 3 s stall at 8 s: PCM writes %u, not 64 KiB before the last %u, PCM on card %u, lost %u, fifo_peak %u\n",
           wn - 1u, bad, pcm, (uint32_t)s->lost_bytes, s->fifo_peak);
    CHECK(r == 0 && pcm == s->pcm_bytes && s->lost_bytes == 0);
#ifdef RL_V71A
    CHECK(bad == 0);
#endif

    /* 3. two clips in one ON, a write error in the first: the second must record (audit #3) */
    fail_at = 5;
    r = clip(10.0, 0, 0, &pcm, &bad, &wn);
    printf("  clip A with a write error at write 5: card_err %u, flags 0x%04x, PCM on card %u\n", s->card_err, s->flags, pcm);
    CHECK(s->card_err == 1u);
    fail_at = 0;
    r = clip(10.0, 0, 0, &pcm, &bad, &wn);
    printf("  clip B right after: start %d, card_err %u, flags 0x%04x, PCM on card %u (%.2f s), drain_writes %u, busy_reads %u\n",
           r, s->card_err, s->flags, pcm, pcm / 192000.0, s->drain_writes, s->busy_reads);
#ifdef RL_V71A
    CHECK(r == 0 && s->card_err == 0 && pcm > 9u * 192000u && pcm == s->pcm_bytes);
    CHECK(s->drain_writes <= 40u);                 /* per clip (10 s = about 30 blocks), not cumulated since ON */
    CHECK(s->fifo_peak < 192000u);                  /* per clip: no stall in clip B */
#endif

    /* 4. BUSY at the start (+0x14 lock busy): no sound for the clip, no fault flag (audit #4) */
    busy_wp_at_start = 1;
    r = rls_start(s, &o, "A:/RAWLIVE/C0002", 0u, RLS_MODE_COPY, 512u, RLS_WP_BIAS_LAST_WORD, 0u, BASE, SIZE, 1u);
    printf("  start with +0x14 busy: r %d, active %u, flags 0x%04x\n", r, s->active, s->flags);
#ifdef RL_V71A
    CHECK(r == -1 && s->active == 0 && !(s->flags & RLS_F_FAULT));
#endif
    rls_stop(s, &o);

    /* 5. periodic AUDIO.RLA image capped to the bytes on the card (audit #9) */
    {
        static uint8_t img[RLS_HDR + RLS_ENTRY * RLS_MAX_SYNC], ref[RLS_HDR + RLS_ENTRY * RLS_MAX_SYNC];
        uint32_t n, keep = s->pcm_bytes;
        r = rls_start(s, &o, "A:/RAWLIVE/C0003", 0u, RLS_MODE_COPY, 512u, RLS_WP_BIAS_LAST_WORD, 0u, BASE, SIZE, 1u);
        s->pcm_bytes = 1000000u; n = rls_side_build(s, img, sizeof img);
#ifdef RL_V71A
        rls_side_clamp(img, n, 300000u);
        s->pcm_bytes = 300000u; rls_side_build(s, ref, sizeof ref);
        CHECK(memcmp(img, ref, n) == 0);
        rls_side_clamp(img, n, 2000000u);           /* already below: untouched */
        CHECK(memcmp(img, ref, n) == 0);
        printf("  AUDIO.RLA image clamp: header pcm 1000000 -> 300000, CRC equal to a fresh image: %s\n", memcmp(img, ref, n) ? "no" : "yes");
#endif
        (void)ref; (void)n; s->pcm_bytes = keep;
        rls_final(s, &o); rls_stop(s, &o);
    }
    CHECK(files_open == 0);
    printf("test_v71_son: %d checks, %d failures\n", checks, fails);
    free(s); free(fifo);
    return fails ? 1 : 0;
}
