/* v6.8: real threads over the real mod/rl_son.c FIFO path, under ThreadSanitizer. A sound thread (rls_tick every 20 ms, then
 * rls_final on STOP) and a card thread (rls_drain every 5 ms, one 3 s stall) share only what V68 shares: f_head / f_tail and
 * card_err (atomics), the FIFO bytes (published by f_head). Fake ring driven by the real clock (192000 B/s). Mac only:
 * clang -std=gnu11 -O1 -g -Wall -Wextra -Werror -fsanitize=thread -Imod -o test_v68_fifo_tsan test_v68_fifo_tsan.c */
#define RL_V68 1
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <time.h>
#include <unistd.h>
#include "rl_son.c"

#define RB 0x3e842400u
#define RS 0x0010e000u
static uint64_t t0;
static uint64_t mono(void) { struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts); return (uint64_t)ts.tv_sec * 1000000u + (uint64_t)ts.tv_nsec / 1000u; }
static uint64_t now(void *c) { (void)c; return mono(); }
static uint64_t sabs(void) { return (mono() - t0) * 192000u / 1000000u + 3000000u; }
static uint8_t pat(uint64_t a) { return (uint8_t)(a * 7u + (a >> 9)); }
static int rd(void *c, uint32_t pa, uint32_t n, uint32_t *out) {
    (void)c;
    uint64_t a = sabs();
    for (uint32_t i = 0; i < n; i++, pa += 4) {
        if (pa == RLS_AUDIO_BASE) { out[i] = RB; continue; }
        if (pa == RLS_AUDIO_BASE + 4) { out[i] = RS; continue; }
        if (pa == RLS_AUDIO_BASE + RLS_REG_WP || pa == RLS_AUDIO_BASE + RLS_CH_STEP + RLS_REG_WP) {
            uint64_t b = a - (pa == RLS_AUDIO_BASE + RLS_REG_WP ? 0 : 0x3C00u); uint32_t e = (uint32_t)(b % RS) & ~63u;
            out[i] = RB + (e ? e : RS) - 4u; continue;
        }
        if (pa >= RB && pa < RB + RS) {
            uint64_t o = pa - RB, base = a - (a % RS), p = base + o; if (p > a) p -= RS;
            out[i] = (uint32_t)pat(p) | ((uint32_t)pat(p + 1) << 8) | ((uint32_t)pat(p + 2) << 16) | ((uint32_t)pat(p + 3) << 24);
            continue;
        }
        return 1;
    }
    return 0;
}
static uint8_t *card; static uint32_t card_n, stall_once = 1; static uint64_t stall_at;
static int fo(void *c, const char *p, uint32_t *h) { (void)c; (void)p; *h = 1; return 0; }
static int fw(void *c, uint32_t h, const void *b, uint32_t n) {
    (void)c;
    if (h == 1) {
        if (stall_once && mono() >= stall_at) { stall_once = 0; usleep(3000000); }   /* the card stalls 3 s in a write */
        memcpy(card + card_n, b, n); card_n += n;
    }
    return (int)n;
}
static int fc(void *c, uint32_t h) { (void)c; (void)h; return 0; }
static rls_state *S; static rls_ops O; static uint8_t *fifo;
static volatile uint32_t cmd, ack;
static void *sound(void *x) {
    (void)x;
    while (__atomic_load_n(&cmd, __ATOMIC_ACQUIRE) == 1) { rls_tick(S, &O); usleep(20000); }
    rls_final(S, &O);
    __atomic_store_n(&ack, 1, __ATOMIC_RELEASE);
    return 0;
}
int main(void) {
    pthread_t th; uint64_t A, a0; uint32_t bad = 0, i, secs = 9;
    S = calloc(1, sizeof *S); fifo = malloc(0x180000); card = malloc(64u << 20);
    O.rd_run = rd; O.now_us = now; O.f_open = fo; O.f_write = fw; O.f_close = fc;
    t0 = mono();
    rls_fifo_set(S, fifo, 0x180000);
    a0 = sabs();
    if (rls_start(S, &O, "A:/RAWLIVE/C0001", 0, RLS_MODE_COPY, 512, RLS_WP_BIAS_LAST_WORD, 0, RB, RS, 1)) { printf("start refused\n"); return 1; }
    A = a0 & ~(uint64_t)511u;
    stall_at = mono() + 2000000u;
    cmd = 1;
    pthread_create(&th, 0, sound, 0);
    while (mono() - t0 < secs * 1000000ull) { rls_drain(S, &O, 256u << 10); usleep(5000); }
    __atomic_store_n(&cmd, 2, __ATOMIC_RELEASE);
    while (!__atomic_load_n(&ack, __ATOMIC_ACQUIRE)) usleep(1000);
    pthread_join(th, 0);
    rls_stop(S, &O);                               /* drains the rest, writes AUDIO.RLA (to the same fake card: h = 1) */
    {   uint32_t pcm = S->pcm_bytes;
        for (i = 0; i < pcm; i++) if (card[i] != pat(A + i)) bad++;
        printf("  V68 real threads (TSan): %u s, card stall 3 s at 2 s, PCM %.2f s, bad bytes %u, lost %u, flags 0x%x, fifo peak %.2f s, drain writes %u\n",
               secs, pcm / 192000.0, bad, (uint32_t)S->lost_bytes, S->flags, S->fifo_peak / 192000.0, S->drain_writes);
        int ok = bad == 0 && S->lost_bytes == 0 && !(S->flags & ~0u & (RLS_F_LOST_LOCK | RLS_F_FAULT | RLS_F_CARD_ERR | RLS_F_OVERRUN)) &&
                 pcm > (secs - 1) * 192000u && S->fifo_peak > 2u * 192000u;
        printf("test_v68_fifo_tsan: %s\n", ok ? "ok" : "FAIL");
        return ok ? 0 : 1;
    }
}
