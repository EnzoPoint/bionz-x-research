/* rl_v58.c -- RawLive V58: our "REC" + clip timer in place of Sony's "STBY" / "0:00" while a RAW clip records.
 * Included by rl_mod.c (RL_V58 only), after the V57 code. Offline, never run on a camera yet.
 *
 * Main path: PPF submit hook (Mod Loader v2, libObj 0x06443430, 12 bytes 2de9f04184b0054604af036b, the Starter Pack's,
 * itself FilmSimulations'): on each Sony copy job towards OSD A / B (640 x 480, output format 4), while a clip records,
 * the two boxes of rl_osd58.h are rewritten in Sony's SOURCE buffer just before the copy: no flicker, STBY covered.
 * Fallback: if no such copy came for 300 ms during a clip, the worker writes the same boxes straight into OSD A and B
 * (Arcade's method, write only, never a read of the OSD), every 100 ms ; erased to transparent at the stop.
 * Only one mod can hold the PPF hook: with FilmSimulations or the Starter Pack ON, the Mod Loader refuses RawLive's ON
 * (bytes differ, "tgl_err 2") and nothing at all is written. */
#include "rl_osd58.c"

#define V58_PPF_OFF      0x72b430u     /* libObj PPF submit (reference 0x06443430) */
#define V58_PA2VA        0x730150u     /* libObj PA to VA of the graphics memory (FilmSimulations' live_pa_to_va_slot) */
#define V58_PA2VA_FNV    0x741b5f89u   /* FNV-1a of its first 16 bytes (Starter Pack, oeil.h) */
#define V58_OSD_A_PHYS   0x23a80000u
#define V58_OSD_B_PHYS   0x23b16000u
#define V58_STALE_MS     300u
#define V58_DIRECT_MS    100u

/* Original PPF submit: the 12 replaced bytes, then the resume word 0x0644343d (reference layout, relocated by RLC1).
 * Followed by the PA-to-VA slot 0x06448151 (relocated too). Same bytes as af-ia/dev/s-starter/ext/c/evpush_tramp.S. */
extern uint32_t ppf_orig(void *job) __attribute__((visibility("hidden")));
extern volatile uint32_t rl_pa2va_slot __attribute__((visibility("hidden")));
__asm__(".pushsection .text\n"
        ".balign 4\n"
        ".global ppf_orig\n"
        ".hidden ppf_orig\n"
        ".thumb\n"
        ".thumb_func\n"
        ".type ppf_orig, %function\n"
        "ppf_orig:\n"
        "    push.w {r4, r5, r6, r7, r8, lr}\n"
        "    sub sp, #0x10\n"
        "    mov r5, r0\n"
        "    add r7, sp, #0x10\n"
        "    ldr r3, [r0, #0x30]\n"
        "    ldr.w pc, [pc, #0]\n"
        "    .word 0x0644343d\n"
        ".balign 4\n"
        ".global rl_pa2va_slot\n"
        ".hidden rl_pa2va_slot\n"
        "rl_pa2va_slot:\n"
        "    .word 0x06448151\n"
        ".popsection\n");

/* Field offsets of rl_state for the offline Unicorn test only (build-v58/test_v58_unicorn.py). */
__attribute__((used)) const uint32_t rl_v58_offsets[8] = {
    __builtin_offsetof(rl_state, v58_hook), __builtin_offsetof(rl_state, v58_show), __builtin_offsetof(rl_state, v58_pa2va_ok),
    __builtin_offsetof(rl_state, v58_t0_us), __builtin_offsetof(rl_state, v58_jobs), __builtin_offsetof(rl_state, v58_draws),
    __builtin_offsetof(rl_state, v58_in), __builtin_offsetof(rl_state, v58_osdjobs) };
#ifdef RL_V64
/* v6.4: more offsets for the Unicorn test (build-v64/test_v64_unicorn.py): pause flag, pause kind, message line erase stamp,
 * menu Affichage, direct drawing forbidden, rl_state size */
__attribute__((used)) const uint32_t rl_v64_offsets[6] = {
    __builtin_offsetof(rl_state, v63_paused), __builtin_offsetof(rl_state, v63_kind), __builtin_offsetof(rl_state, v64_msg_clear_ms),
    __builtin_offsetof(rl_state, v58_disp), __builtin_offsetof(rl_state, v64_no_direct), sizeof(rl_state) };
#endif

/* Hook body (Sony's render thread). Same job checks as the Starter Pack (gen/oeil_ppf_job.inc). Never blocks. */
__attribute__((used, noinline)) void rl_v58_ppf_draw(void *job) {
    const volatile uint32_t *j = (const volatile uint32_t *)job;
    uint32_t src_pa, dst_pa, flags, ifmt, ofmt, src_va;
    uint64_t t0, dt;
    S->v58_jobs++;
#ifdef RL_V60
    src_pa = j[0]; dst_pa = j[1]; flags = j[5];
    {   /* v6.0: the first V60_PD_N distinct (dst, sizes, flags) noted, read only, for the log */
        uint32_t n = S->v60_pd_n, k, iw = j[6], ih = j[7], ow = j[8], oh = j[9];
        if (n < V60_PD_N) {
            for (k = 0; k < n; k++) {
                volatile uint32_t *d = S->v60_pd[k];
                if (d[0] == dst_pa && d[2] == flags && d[3] == iw && d[4] == ih && d[5] == ow && d[6] == oh) break;
            }
            if (k == n && (k = __sync_fetch_and_add(&S->v60_pd_n, 1u)) < V60_PD_N) {
                volatile uint32_t *d = S->v60_pd[k];
                d[0] = dst_pa; d[1] = src_pa; d[2] = flags; d[3] = iw; d[4] = ih; d[5] = ow; d[6] = oh;
                DMB();
                d[7] = 1u | (S->v58_show << 1);
            }
        }
    }
    ifmt = (flags >> 8) & 7u; ofmt = (flags >> 12) & 7u;
    if ((flags & 0x0Au) || j[6] != 640u || j[7] != 480u || j[8] != 640u || j[9] != 480u || !src_pa || !dst_pa ||
        ofmt != 4u || (ifmt != 4u && ifmt != 0u))
        return;
    if (dst_pa != V58_OSD_A_PHYS && dst_pa != V58_OSD_B_PHYS) {   /* movie mode: Sony's OSD is another plane */
        uint32_t k, n = S->v60_dyn_n < V60_DYN_N ? S->v60_dyn_n : V60_DYN_N;
        for (k = 0; k < n; k++) if (S->v60_dyn_pa[k] == dst_pa) break;
        if (k == n) {
            if ((k = __sync_fetch_and_add(&S->v60_dyn_n, 1u)) >= V60_DYN_N) return;   /* 4 planes known: no more */
            S->v60_dyn_pa[k] = dst_pa;
        }
        S->v60_dynjobs++;
    }
#if defined(RL_V64)
    /* v6.4: also while the message line still needs one erase after its message went away */
    if (!S->v58_show && (S->v58_disp || (!S->v60_msg && !S->v64_msg_clear_ms))) return;
#elif defined(RL_V61)
    if (!S->v58_show && (!S->v60_msg || S->v58_disp)) return;
#else
    if (!S->v58_show && !S->v60_msg) return;
#endif
#else
    if (!S->v58_show) return;
    src_pa = j[0]; dst_pa = j[1]; flags = j[5];
    ifmt = (flags >> 8) & 7u; ofmt = (flags >> 12) & 7u;
    if ((flags & 0x0Au) || j[6] != 640u || j[7] != 480u || j[8] != 640u || j[9] != 480u || !src_pa ||
        (dst_pa != V58_OSD_A_PHYS && dst_pa != V58_OSD_B_PHYS) || ofmt != 4u || (ifmt != 4u && ifmt != 0u))
        return;
#endif
    S->v58_osdjobs++;
    src_va = ((uint32_t (*)(uint32_t))rl_pa2va_slot)(src_pa);
    if (src_va < 0x00100000u || (src_va & 3u)) { S->v58_bad_va++; return; }
    {
        struct o58_cv cv = { 1u, flags & 1u, ifmt == 0u ? 1u : 0u, 0, 0, (volatile uint16_t *)src_va, (volatile uint32_t *)src_va };
        t0 = now_us();
#if defined(RL_V64)
        {   /* v6.4: clip: red REC + timer always (pause included), Sony's look ; messages and PAUSE only in their own line ;
             * no clip: Sony's STBY / 0:00 untouched, messages in their own line only */
            uint32_t m = S->v58_disp ? 0u : S->v60_msg, pk = (S->v58_show && S->v63_paused) ? (S->v63_kind ? S->v63_kind : 1u) : 0u;
#if defined(RL_V71R) || defined(RL_V71K)
            if (S->v58_show) {
#ifdef RL_V71K
                uint32_t spd = S->v71_spd;
#else
                uint32_t spd = 0;
#endif
#ifdef RL_V71R
                o71_frame(&cv, (uint32_t)rl_udiv64(t0 - S->v58_t0_us, 1000000u), 1u, spd);
                S->v71_marks++;
#else
                o71_frame(&cv, (uint32_t)rl_udiv64(t0 - S->v58_t0_us, 1000000u), 0u, spd);
#endif
            }
#else
            if (S->v58_show) o58_frame(&cv, (uint32_t)rl_udiv64(t0 - S->v58_t0_us, 1000000u));
#endif
            if (pk || m) {
                char txt[O64_MAX + 1u];
                o64_text(txt, m, pk);
                o64_line(&cv, txt, pk ? O58_WHITE : o64_colour(m));
                S->v64_msg_clear_ms = now_ms32() | 1u;
            } else if (S->v64_msg_clear_ms) {    /* the line erased for 1 s after the last message (every buffer Sony copies) */
                o64_clear(&cv);
                if (now_ms32() - S->v64_msg_clear_ms >= 1000u) S->v64_msg_clear_ms = 0;
            }
        }
#elif defined(RL_V61)
        {   /* v6.1: "after the clip" drawn over our REC screen for its 2.5 s ; menu Affichage Off: no message at all */
            uint32_t m = S->v58_disp ? 0u : S->v60_msg;
#ifdef RL_V63
            if (S->v58_show && S->v63_paused) o63_pause(&cv, (uint32_t)rl_udiv64(t0 - S->v58_t0_us, 1000000u), S->v63_kind);
            else
#endif
            if (S->v58_show && m != V61_M_LATER) o58_frame(&cv, (uint32_t)rl_udiv64(t0 - S->v58_t0_us, 1000000u));
            else if (m) o60_msg(&cv, m);
        }
#elif defined(RL_V60)
        if (S->v58_show) o58_frame(&cv, (uint32_t)rl_udiv64(t0 - S->v58_t0_us, 1000000u));
        else { uint32_t m = S->v60_msg; if (m) o60_msg(&cv, m); }
#else
        o58_frame(&cv, (uint32_t)rl_udiv64(t0 - S->v58_t0_us, 1000000u));
#endif
        dt = now_us() - t0;
    }
    if ((uint32_t)dt > S->v58_us_max) S->v58_us_max = (uint32_t)dt;
    S->v58_fmt = (flags & 1u) | (ifmt == 0u ? 2u : 0u);
    S->v58_draws++;
    S->v58_last_ms = now_ms32();
}

__attribute__((used)) uint32_t rl_ppf_hook(void *job) {
    __sync_fetch_and_add(&S->v58_in, 1u);
    if (S->magic == RL_STATE_MAGIC && S->v58_hook == V58_HOOK_MAGIC && S->v58_pa2va_ok &&
        (uint32_t)job >= 0x00100000u && !((uint32_t)job & 3u))
        rl_v58_ppf_draw(job);
    __sync_fetch_and_sub(&S->v58_in, 1u);
    return ppf_orig(job);
}

/* /proc/self/maps: first mapping whose file offset is `off`, read-write, at least one OSD (640 x 480 x 2) long. */
#ifdef RL_V66
__attribute__((unused))
#endif
static uint32_t v58_maps_off(uint32_t want_off) {
    long fd = sc3(SYS_open, (long)"/proc/self/maps", O_RDONLY, 0);
    char buf[512], line[200];
    int lp = 0, k, i, a;
    uint32_t res = 0;
    if (fd < 0) return 0;
    while (!res && (k = (int)sc3(SYS_read, fd, (long)buf, sizeof buf)) > 0) {
        for (i = 0; i < k && !res; i++) {
            uint32_t lo, hi, off; const char *p = line, *perm;
            if (buf[i] != '\n') { if (lp < (int)sizeof line - 1) line[lp++] = buf[i]; continue; }
            line[lp] = 0; lp = 0;
            lo = hex_u32(p, &a); p += a; if (*p != '-') continue; p++;
            hi = hex_u32(p, &a); p += a; while (*p == ' ') p++;
            perm = p; while (*p && *p != ' ') p++; while (*p == ' ') p++;
            off = hex_u32(p, &a);
            if (a == 8 && off == want_off && perm[0] == 'r' && perm[1] == 'w' && hi - lo >= O58_W * O58_H * 2u) res = lo;
        }
    }
    sc3(SYS_close, fd, 0, 0);
    return res;
}

static void v58_on(void) {                      /* rl_on (menu thread): counters reset, gate opened ; no /dev/mem */
    S->v58_disp = S->cfg[CFG_DISP] == 1u ? 1u : 0u;
    S->v58_show = 0; S->v58_pa2va_ok = 0; S->v58_pa2va = 0;
    S->v58_jobs = S->v58_osdjobs = S->v58_draws = S->v58_us_max = S->v58_last_ms = S->v58_fmt = S->v58_bad_va = 0;
    S->v58_osd_a = S->v58_osd_b = S->v58_direct = S->v58_direct_used = S->v58_direct_ms = 0;
#ifdef RL_V60
    S->v60_msg = 0; S->v60_msg_until = 0; S->v60_pd_n = 0; S->v60_pd_logged = 0; S->v60_dynjobs = 0;
    S->v60_dyn_logged = 0;
    for (uint32_t k = 0; k < V60_PD_N; k++) S->v60_pd[k][7] = 0;
    for (uint32_t k = 0; k < V60_DYN_N; k++) { S->v60_dyn_pa[k] = 0; S->v60_dyn_va[k] = 0; }
    S->v60_dyn_n = 0;
#endif
    DMB();
    S->v58_hook = V58_HOOK_MAGIC;               /* the hook counts jobs from here ; it draws only once pa2va is checked */
}

static void v58_setup(void) {                   /* worker, before the first ready: PA-to-VA checked, OSD mappings found */
    const char *L = "/usr/lib/libObj.so";
    uint32_t base = maps_scan(L, 0), want = 0;
    if (base && maps_scan(L, base + V58_PA2VA) && v57_fnv(base + V58_PA2VA, 16u) == V58_PA2VA_FNV) want = (base + V58_PA2VA) | 1u;
    S->v58_pa2va = rl_pa2va_slot;
    if (want && S->v58_pa2va == want) { DMB(); S->v58_pa2va_ok = 1; }
#ifdef RL_V66
    S->v58_osd_a = 0; S->v58_osd_b = 0;          /* v6.6 (audit #43): no direct drawing, no OSD mapping looked for */
#else
    S->v58_osd_a = v58_maps_off(V58_OSD_A_PHYS);
    S->v58_osd_b = v58_maps_off(V58_OSD_B_PHYS);
#endif
    {
        lbuf l; l.n = 0; ls(&l, "v58_osd_setup"); lkv(&l, "disp", S->v58_disp); lkv(&l, "pa2va_ok", S->v58_pa2va_ok);
        lkx(&l, "libobj", base); lkx(&l, "pa2va", want); lkx(&l, "slot", S->v58_pa2va);
        lkx(&l, "osd_a", S->v58_osd_a); lkx(&l, "osd_b", S->v58_osd_b); lkv(&l, "ppf_jobs", S->v58_jobs); lflush(&l);
    }
#ifdef RL_V66
    if (!S->v58_pa2va_ok) say("RawLive : affichage REC impossible (fonction de Sony inattendue), la prise RAW marche sans.");
#else
    if (!S->v58_pa2va_ok) say("RawLive : affichage REC par crochet impossible, repli direct.");
#endif
}

static void v58_show_on(uint64_t t0) {
    S->v58_draws0 = S->v58_draws; S->v58_osdjobs0 = S->v58_osdjobs; S->v58_jobs0 = S->v58_jobs;
    S->v58_direct_ms = now_ms32();
    if (S->v58_disp != 0u) return;
    S->v58_t0_us = t0;
    DMB();
    S->v58_show = 1;
}

#ifdef RL_V66
__attribute__((unused))
#endif
static void v58_direct_cv(struct o58_cv *cv) {
    cv->tiled = 0; cv->flip = 0; cv->fmt32 = 0; cv->t16 = 0; cv->t32 = 0;
    cv->a = (volatile uint16_t *)S->v58_osd_a; cv->b = (volatile uint16_t *)S->v58_osd_b;
}

static void v58_show_off(void) {
    S->v58_show = 0;
    DMB();
#ifndef RL_V66
    if (S->v58_direct_used && S->v58_osd_a && S->v58_osd_b && !S->fault_seen) {   /* our direct pixels: back to transparent */
        struct o58_cv cv; v58_direct_cv(&cv);
        o58_erase(&cv);
        S->v58_direct_used = 0;
    }
#endif
}

/* Worker, every clip turn: direct fallback when Sony sent no copy towards the OSD for 300 ms. */
static void v58_tick(void) {
#ifndef RL_V66
    uint32_t now, last;
#endif
#ifdef RL_V64
    /* v6.4 (ETUDE-BASCULE-VISEUR, cause K3 of the V62 crash): no direct write into a plane learned once from /proc/self/maps,
     * which may belong to the panel Sony leaves at a viewfinder switch ; the REC screen is drawn only by the PPF hook, into
     * the buffer Sony copies at that moment. Without a copy the screen does not change, so the last REC frame stays. */
    S->v64_no_direct = 1;
    return;
#endif
#ifndef RL_V66   /* v6.6 (audit #42): the direct fallback is gone from the build, not only unreachable */
    if (!S->v58_show || !S->v58_osd_a || !S->v58_osd_b || S->fault_seen) return;
    now = now_ms32();
    last = S->v58_draws != S->v58_draws0 ? S->v58_last_ms : 0u;
    if (last && now - last < V58_STALE_MS) return;
    if (now - S->v58_direct_ms < V58_DIRECT_MS) return;
    {
        struct o58_cv cv; v58_direct_cv(&cv);
        o58_frame(&cv, (uint32_t)rl_udiv64(now_us() - S->v58_t0_us, 1000000u));
    }
    S->v58_direct_ms = now; S->v58_direct++; S->v58_direct_used = 1;
#endif
}

static void v58_log(const char *tag) {
    lbuf l; l.n = 0; ls(&l, tag); lkv(&l, "disp", S->v58_disp); lkv(&l, "hook_ok", S->v58_jobs ? 1u : 0u);
    lkv(&l, "pa2va_ok", S->v58_pa2va_ok); lkv(&l, "draws", S->v58_draws - S->v58_draws0); lkv(&l, "osd_jobs", S->v58_osdjobs - S->v58_osdjobs0);
    lkv(&l, "jobs", S->v58_jobs - S->v58_jobs0); lkv(&l, "us_max", S->v58_us_max); lkv(&l, "direct", S->v58_direct);
    lkv(&l, "fmt", S->v58_fmt); lkv(&l, "bad_va", S->v58_bad_va); lkv(&l, "draws_all", S->v58_draws);
#ifdef RL_V60
    lkv(&l, "dyn_planes", S->v60_dyn_n); lkv(&l, "dyn_jobs", S->v60_dynjobs); lkv(&l, "ppf_kinds", S->v60_pd_n);
#endif
    lflush(&l);
}

static void v58_off(void) {                     /* rl_off: gate closed, running hook calls waited (1 s at most) */
    uint32_t i;
    S->v58_show = 0;
    S->v58_hook = 0;
    DMB();
    for (i = 0; i < 500u && S->v58_in; i++) sleep_ms(2);
    if (S->v58_in) log1("v58_ppf_still_running", S->v58_in);
}
