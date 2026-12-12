/* rl_v71.h -- RawLive V71 pure helpers (no syscall, no libc, no division other than rl_udiv64): host-testable
 * (build-v71/test_v71.c). Included by rl_mod.c under the V71 flags. */
#ifndef RL_V71_H
#define RL_V71_H
#include <stdint.h>

#ifdef RL_V71K
/* Card mark of the REC screen: 1 green when the measured card rate (bytes written / time spent writing, last 2 s) covers what
 * the band needs at 23.976 views per s, 2 orange below, 0 unknown (nothing measured yet). Information only: the band is
 * never changed by the mod (the owner's decision). */
#define V71K_WIN 4u                     /* 4 windows of 0.5 s */
static uint32_t v71k_mark(uint32_t meas_Bps, uint32_t need_Bps) {
    if (!meas_Bps || !need_Bps) return 0u;
    return meas_Bps >= need_Bps ? 1u : 2u;
}
/* sliding sum of the last V71K_WIN windows (kB written, us spent writing) -> B/s, 0 under 50 ms of writing in total */
static uint32_t v71k_rate(const uint32_t *kB, const uint32_t *us, uint32_t n, uint64_t (*udiv)(uint64_t, uint64_t)) {
    uint64_t b = 0, u = 0;
    uint32_t i;
    for (i = 0; i < n && i < V71K_WIN; i++) { b += kB[i]; u += us[i]; }
    return u >= 50000u ? (uint32_t)udiv(b * 1024u * 1000000u, u) : 0u;
}
#endif

#ifdef RL_V71F
/* Firmware fingerprint of ILCE-6400 2.00 (8.2.5.7), read only at ON before any of our hooks acts. libObj offsets (file offset
 * = mapping offset, r-xp segment at file offset 0), FNV-1a computed from the stock ILCE-6400 8.2.5.7 firmware's /usr/lib/libObj.so
 * (and checked different on 8.2.6.0 and 6400A 8.2.7.6):
 *   push hook 0x0655a598: the loader replaced its first 12 bytes (2de9f04184b0044602af0846, checked by the loader itself),
 *     so the 36 bytes after them are checked: libObj +0x8425a4 ;
 *   PPF hook 0x06443430: same, 36 bytes at libObj +0x72b43c ;
 *   beepPlay: 22 bytes at libObj +0x3fe88e (V61's own check) ;
 *   av-cam: ORIL header FNV (V28) and the 8 bytes plus 2 literals of F2 0x639afc24 (f2_check_stock), as the worker does later. */
#define V71F_PUSH_TAIL      0x008425a4u
#define V71F_PUSH_TAIL_N    36u
#define V71F_PUSH_TAIL_FNV  0x0abf4d8cu
#define V71F_PPF_TAIL       0x0072b43cu
#define V71F_PPF_TAIL_N     36u
#define V71F_PPF_TAIL_FNV   0x84563fc6u
enum { V71F_BAD_LIBOBJ = 1u, V71F_BAD_PUSH = 2u, V71F_BAD_PPF = 4u, V71F_BAD_BEEP = 8u, V71F_BAD_ORIL = 16u, V71F_BAD_F2 = 32u };
#endif
#endif
