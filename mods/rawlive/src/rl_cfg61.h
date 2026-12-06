/* rl_cfg61.h -- RawLive V61: menu settings applied while ON (no OFF / ON any more). Offline, never run on a camera yet.
 *
 * How the Mod Loader delivers a menu change (bionz-x-research tools/native_camera/mlv2/mlv2.h and core.c, SMNU):
 *   the selected option indices (uint8_t[item_count]) live at __smod_bss + bss_cfg_off (here rl_state.cfg, bss + 4) ;
 *   they are written before on() and, when an option is edited while the mod is ON, updated IN PLACE by the menu
 *   thread (sync_sub_config), then cfg_call_off(2) is called (here rl_cfg) and "mod_cfg (item << 8) | value" logged.
 *   V60's rl_cfg only logged "cfg_applies_at_next_on": the bytes changed, but RawLive had copied them at ON.
 *
 * V61: the worker compares the menu bytes with the settings it runs with, at every turn of its ready and clip loops
 * (a few byte reads, every 10 ms ; the callback only logs). Idle -> applied at once ; RAW clip running -> applied when
 * the clip has ended. Pure logic, no syscall, no libc, host-testable (build-v61/test_cfg61.c). */
#ifndef RL_CFG61_H
#define RL_CFG61_H
#include <stdint.h>

/* menu order of V61: Trigger, Geometry, Max clip, Affichage, Son, Bip */
enum { CF61_TRIG = 0, CF61_GEOM, CF61_MAX, CF61_DISP, CF61_SON, CF61_BIP, CF61_N };
enum { CF61_NONE = 0, CF61_APPLY, CF61_DEFER, CF61_REVERT };
#define CF61_GEOM_N 6u

struct cf61 {
    uint8_t cur[CF61_N];       /* settings RawLive runs with (menu indices, normalised) */
    uint32_t deferred;         /* items changed during the running clip (mask), already announced */
};

/* Menu bytes -> normalised indices, with the same fallbacks as rl_on (out of range -> default). */
static inline void cf61_norm(const volatile uint8_t *cfg, uint8_t out[CF61_N]) {
    uint8_t t = cfg[CF61_TRIG], g = cfg[CF61_GEOM], m = cfg[CF61_MAX];
    out[CF61_TRIG] = t < 3u ? t : 0u;                  /* REC | C1 | C2, else REC */
    out[CF61_GEOM] = g < CF61_GEOM_N ? g : 0u;         /* else 1134 full */
    out[CF61_MAX] = m < 3u ? m : 0u;                   /* else 30 s, as rl_on */
    out[CF61_DISP] = cfg[CF61_DISP] == 1u ? 1u : 0u;   /* 1 = Off */
    out[CF61_SON] = cfg[CF61_SON] == 1u ? 1u : 0u;     /* 1 = Off */
    out[CF61_BIP] = cfg[CF61_BIP] == 1u ? 1u : 0u;     /* 1 = Off */
}
static inline uint32_t cf61_pack(const uint8_t v[CF61_N]) {   /* one hex digit per item, Trigger first: 0xTGMDSB */
    uint32_t p = 0, k;
    for (k = 0; k < CF61_N; k++) p = (p << 4) | (v[k] & 0xfu);
    return p;
}
static inline uint32_t cf61_diff(const uint8_t a[CF61_N], const uint8_t b[CF61_N]) {
    uint32_t m = 0, k;
    for (k = 0; k < CF61_N; k++) if (a[k] != b[k]) m |= 1u << k;
    return m;
}
static inline void cf61_init(struct cf61 *s, const uint8_t now[CF61_N]) {
    uint32_t k;
    for (k = 0; k < CF61_N; k++) s->cur[k] = now[k];
    s->deferred = 0;
}
/* One look. now: normalised menu ; recording: a RAW clip runs. *mask: items that differ.
 *   CF61_APPLY  idle and something differs: the caller applies the items of *mask, then cf61_commit ;
 *   CF61_DEFER  clip running and a new difference: announce "after the clip" once per new set ;
 *   CF61_REVERT clip running, the menu came back to the running settings: the announcement is void ;
 *   CF61_NONE   nothing to do. */
static inline int cf61_step(struct cf61 *s, const uint8_t now[CF61_N], int recording, uint32_t *mask) {
    uint32_t m = cf61_diff(s->cur, now);
    *mask = m;
    if (!m) {
        if (s->deferred) { s->deferred = 0; return CF61_REVERT; }
        return CF61_NONE;
    }
    if (recording) {
        if (m == s->deferred) return CF61_NONE;
        s->deferred = m;
        return CF61_DEFER;
    }
    return CF61_APPLY;
}
static inline void cf61_commit(struct cf61 *s, const uint8_t now[CF61_N]) { cf61_init(s, now); }
#endif
