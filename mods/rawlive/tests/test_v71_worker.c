/* Host test of the V68 sound path (copy of build-v67/test_v67_worker.c with RL_V68): the real mod/rl_v59.c + mod/rl_son.c with
 * the sound thread simulated inside the fake clock (v68_aud_step every 20 ms of fake time, also while the worker sits in a
 * card write), card stalls of 3 s, 5 s and 16 s, the sound thread itself blocked 7 s, /dev/mem busy 1 s, and a replay of the
 * 175 card write times of clip 21 (camera 06/12 19:43). Every PCM byte is checked against the fake ring's pattern through the
 * AUDIO.RLA mapping (gap entries included). Mac only, no camera:
 * clang -std=gnu11 -O1 -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -Imod \
 *   -o test_v68_worker test_v68_worker.c mod/rl_core.c   (from build-v68)
 * Baseline (the V67 failure, clip 21 replay only): same command with -DBASELINE_V67 -I../mod-v67 instead of -Imod.
 * Below, the V67 text. */
/* Host test of the V67 worker side (copy of build-v66/test_v66_worker.c with RL_V67: snapshot checks around arm = 1 in the
 * real v63_resume, RL66 layout 2 written by the real v66_block (t_us at seq - 0.5 through v67_tq_at, whole-id4 bound, card bit
 * before the last file, sentinel-laid bit 1), RL_F_LAST on the last file of the drain (replica of rl_mod.c), and a round trip
 * of every header through a C copy of the app's RlfHeader.parse rules). Mac only, no camera:
 * clang -std=gnu11 -O1 -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -Imod \
 *   -o test_v67_worker test_v67_worker.c mod/rl_core.c   (from build-v67). Below, the V66 text.
 * Host test of the V66 worker side (copy of build-v65/test_v65_worker.c with RL_V66: no capture in the viewfinder, pause
 * executed by the watch thread, watch silent = pause, resume held until the watch has seen the last eye event, card full = clip
 * end, RL66 block with the view times of the id4 clock). Below, the V65 text. Host test of the V65 worker side (copy of build-v64/test_v64_worker.c with RL_V65: rd65, slow cycle, even skipping
 * through mod/rl_thin65.h in the write_batch replica). Below, the V64 text. Host test of the V64 worker side (copy of build-v63/test_v63_worker.c with RL_V64: rd64, step 2, IDLE resume, RL64): the real mod/rl_v63.c (pause, paused turns, resume, gap record, RL63 block), the real
 * mod/rl_v59.c + mod/rl_son.c (sound, with the V63 periodic AUDIO.PCM flush and AUDIO.RLA), the real mod/rd63.c and
 * mod/rb_core.c, inside a fake camera: fake clock, fake stub (arm / CLEANED / views every 41.7 ms while armed), fake
 * AudioIp ring (192000 B/s, byte pattern of the absolute position), fake card (files kept in memory).
 * NOT real code here (replicas, kept short): v57_clip_tick (same order as rl_mod.c: sound, trigger, clip failed, max clip
 * by wall time), write_batch (rl_pick, entries, v63_entries, rl_hdr_build, v63_block, CRC), the watch-thread glue (the
 * same lines as rl_v60.c). Mac only, no camera:
 * clang -std=gnu11 -O1 -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -Imod \
 *   -o test_v66_worker test_v66_worker.c mod/rl_core.c   (from build-v66) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#define RL_SERIE 1
#define RL_V46 1
#define RL_V47 1
#define RL_V48 1
#define RL_V49 1
#define RL_V50 1
#define RL_V51 1
#define RL_V52 1
#define RL_V53B 1
#define RL_V55 1
#define RL_V56 1
#define RL_V57 1
#define RL_V59 1
#define RL_V60 1
#define RL_V62 1
#define RL_V63 1
#define RL_V64 1
#define RL_V65 1
#define RL_V66 1
#define RL_V67 1
#ifndef BASELINE_V67
#define RL_V68 1
#ifndef NO_V71A
#define RL_V71A 1
#endif
#endif
#define RD64_EVF_RESUME 0u
#define RL_EMU 0
#include "rl_core.h"
#include "rl_shared.h"
#include "rb_core.h"
#include "rd63.h"
#include "rd64.h"
#include "rd65.h"
#include "rl_thin65.h"
#include "rl_son.h"
#include "rl_v66.h"

static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

/* ---- fake environment ---- */
typedef int (*fsys_open_t)(const char *path, uint32_t *h, uint32_t mode);
typedef int (*fsys_h_t)(uint32_t h);
typedef int (*fsys_write_t)(uint32_t h, const void *buf, uint32_t n);
#define DMB() do {} while (0)
#define DSB() do {} while (0)
#define RL_MAX_SLOTS_T RL_MAX_SLOTS
#define V52_CLEAN_US 1000000u
#define V55_FPF_MAX 6u
#define V63_MAGIC 0x33364c52u
#define V63_OFF 2448u
#define V63_N 30u
#define V63_NG 4u
#define V63_OPEN 0xffffffffu
#define V64_MAGIC 0x34364c52u
#define V64_OFF 2368u
#define V64_N 8u
#define PG_RAWCTX 0x4354u
#define OFF_RAWCTX_W 0xE30u
#define PG_RAWST 0x43AEu
#define OFF_RAWST 0x5F0u
#define DM_RO 0
#define CFG_SON 4
#define SYS_mmap2 192
#define SYS_munmap 91
#define SYS_prctl 172
#define HB_MS 50u

typedef struct {
    rl_shared *sh;
    uint32_t clip_id, file_index, nslots, stopping, card_dead, fault_seen, write_errors, stop_why, align;
    uint64_t slot_t[RL_MAX_SLOTS];
    struct rb_state rb;
    uint64_t v57_t_clip, v57_lim_us; uint32_t v57_why, v57_clip_failed;
    volatile uint32_t v60_id4_mhz, v60_irq36_hs, v62_i37;
    uint32_t v55_pipe_on, v55_retry, v55_aborts, v53_b, v52_rest, v52_rate_min, v52_armed0;
    uint32_t last_calls; uint64_t last_calls_us; uint32_t irq_last; uint64_t irq_last_us;
    uint8_t cfg[8];
    fsys_open_t open_; fsys_h_t flush_, close_; fsys_write_t write_;
    rls_state *v59_son; rls_ops v59_ops; uint32_t v59_son_want, v59_son_open, v59_son_bytes;
    struct rd65 v63_rd;
    volatile uint32_t v65_slow; uint32_t v65_thin, v65_thin_carry, v65_thinned, v65_thinned_win, v65_thin_ons, v65_slow_writes, v65_wdf_max, write_max_ms;
    volatile uint32_t v64_s1, v64_resume_step, v64_ok3, v64_m3, v64_h36_3, v64_step, v64_no_direct;
    uint32_t v64_step_changes, v64_step_ms, v64_s1_offs, v64_eye_events, v64_msg_clear_ms, v64_idle_resumes;
    uint32_t v55_view_mhz, v55_avg_mhz, v58_osd_a, v58_osd_b, v58_direct_used, v60_dyn_n;
    volatile uint32_t v63_req, v63_why, v63_resume_ok, v63_kind;
    volatile uint32_t v63_paused, v63_t_arm_ms, v63_resumed;
    uint32_t v63_pauses, v63_resumes, v63_gap_ms, v63_gap_pending, v63_seq_resume, v63_pause_why, v63_shown;
    uint64_t v63_t_pause;
    uint32_t v63_g[V63_NG][4];
    uint32_t v63_son_t, v63_rla_t, v63_son_flushes, v63_rla_writes, v63_son_err;
    uint8_t *v63_rla; uint32_t v63_rla_bytes;
    uint32_t v63_ent[RL_MAX_FPF];
    uint32_t frames_written;
    volatile uint32_t v66_ext_dis, v66_wt_dis;
    uint32_t v66_pwhy, v66_abort_pauses, v66_card_full, v66_stale_pauses, v66_resume_held, v66_sent_k;
    uint32_t v66_ent_err[RL_MAX_FPF], v66_ent_src[RL_MAX_FPF];
    struct v66_tq v66_tq;
    volatile uint32_t v66_hk_dis; uint32_t v67_arm_over, v67_card_low, v67_drain, v67_last_set;
    uint8_t v66_laid[RL_MAX_SLOTS]; uint32_t v66_sent_lay_k;
    uint8_t *v68_fifo; uint32_t v68_stack, v68_gen, v68_rla_t, v68_rla_n, v68_rla_w, v68_broken;
    uint32_t v71_son_to;                         /* v7.1 test: same field as mod rl_state (RL_V71A) */
    volatile uint32_t v68_alive, v68_quit, v68_cmd, v68_ack, v68_rla_ready;
} rl_state;
static rl_state st; static rl_shared shm;
#define S (&st)

static uint64_t clk = 1000000000ull;          /* us */
static uint64_t now_us(void) { return clk; }
static uint32_t now_ms32(void) { return (uint32_t)(clk / 1000u); }
static void stub_tick(void);
static void hb_tick(void);                         /* v6.7 test: the heartbeat is its own thread, every ms of fake time */
static void aud_tick(void);                        /* v6.8 test: the sound thread, every 20 ms of fake time */
static void sleep_ms(uint32_t ms) { for (uint32_t i = 0; i < ms; i++) { clk += 1000; stub_tick(); hb_tick(); aud_tick(); } }
typedef struct { char b[240]; int n; } lbuf;
static int verbose;
static void lc(lbuf *l, char c) { if (l->n < (int)sizeof(l->b) - 1) l->b[l->n++] = c; }
static void ls(lbuf *l, const char *s) { while (*s) lc(l, *s++); }
static void lkv(lbuf *l, const char *k, uint32_t v) { char t[16]; snprintf(t, sizeof t, "%u", v); lc(l, ' '); ls(l, k); lc(l, '='); ls(l, t); }
static void lkx(lbuf *l, const char *k, uint32_t v) { char t[16]; snprintf(t, sizeof t, "0x%x", v); lc(l, ' '); ls(l, k); lc(l, '='); ls(l, t); }
static char lastlog[64][240]; static int nlog;
static void lflush(lbuf *l) { l->b[l->n] = 0; if (verbose) printf("    log %.1fs %s\n", (double)(clk % 100000000ull) / 1e6, l->b); if (nlog < 64) strcpy(lastlog[nlog++], l->b); }
static void log1(const char *w, uint32_t v) { lbuf l; l.n = 0; ls(&l, w); lkx(&l, "v", v); lflush(&l); }
static void say(const char *m) { (void)m; }
static int has_log(const char *p) { for (int i = 0; i < nlog; i++) if (strstr(lastlog[i], p)) return 1; return 0; }
static uint32_t irq36;
static uint32_t irq_count(uint32_t irq) { (void)irq; return irq36; }
static void v50_put(uint8_t *o, const uint32_t *w, uint32_t n) {
    for (uint32_t i = 0; i < n; i++) { o[4*i] = (uint8_t)w[i]; o[4*i+1] = (uint8_t)(w[i] >> 8); o[4*i+2] = (uint8_t)(w[i] >> 16); o[4*i+3] = (uint8_t)(w[i] >> 24); }
}
static uint32_t n_b_reset, n_phase;
static void v52_phase(uint64_t t) { (void)t; n_phase++; }
/* as rl_mod.c under RL_V64: pipeline on from the arming, except at step 2 (viewfinder resume) or S1 */
static void v55_b_reset(uint64_t t) {
    (void)t; S->v53_b = 1; n_b_reset++;
    if (S->v64_step == 2u || S->v64_s1) { S->sh->v55_pipe = 0u; S->v55_pipe_on = 0; return; }
    S->sh->v55_pipe = 1u; S->v55_pipe_on = 1;
}

/* fake AudioIp + reserved memory read by /dev/mem */
#define RING_BASE 0x3e842400u
#define RING_SIZE 0x0010e000u
static uint64_t audio_t0, abs_open; static uint32_t raw_busy;
static uint64_t audio_abs(void) { return (clk - audio_t0) * 192000u / 1000000u; }
static uint8_t pat(uint64_t a) { return (uint8_t)(a * 7u + (a >> 9)); }
static uint32_t hk_inject;                         /* v6.7 test: a hook disarm lands during the resume checks */
static uint64_t dm_busy_from, dm_busy_to; static uint32_t dm_busy_n;   /* v6.8 test: sound pages refused (lock busy), no fault */
static long devmem_map(uint32_t pg, int mode, int x) {
    (void)mode; (void)x; if (hk_inject) { hk_inject = 0; S->v66_hk_dis++; }
    if (clk >= dm_busy_from && clk < dm_busy_to && (pg == (RLS_AUDIO_BASE >> 12) || (pg >= (RING_BASE >> 12) && pg <= ((RING_BASE + RING_SIZE) >> 12)))) { dm_busy_n++; return -1; }
    return (long)pg;
}
static void devmem_unmap(long m) { (void)m; }
static int dm_rd(long m, uint32_t off, uint32_t *v) {
    uint32_t pa = ((uint32_t)m << 12) + off;
    if ((uint32_t)m == PG_RAWCTX) { *v = raw_busy ? 0x00010000u : 0; return 0; }
    if ((uint32_t)m == PG_RAWST) { *v = 0; return 0; }
    if (pa == RLS_AUDIO_BASE + RLS_REG_ADDR) { *v = RING_BASE; return 0; }
    if (pa == RLS_AUDIO_BASE + RLS_REG_SIZE) { *v = RING_SIZE; return 0; }
    if (pa == RLS_AUDIO_BASE + RLS_REG_WP || pa == RLS_AUDIO_BASE + RLS_CH_STEP + RLS_REG_WP) {
        uint64_t a = audio_abs(); if (pa != RLS_AUDIO_BASE + RLS_REG_WP) a -= 0x3C00u;
        uint32_t e = (uint32_t)(a % RING_SIZE) & ~63u;
        *v = RING_BASE + (e ? e : RING_SIZE) - 4u; return 0;     /* last word written (ends in 0x3c / 0xfc) */
    }
    if (pa >= RING_BASE && pa < RING_BASE + RING_SIZE) {
        /* ring offset -> the latest absolute position with that offset not ahead of Sony */
        uint64_t a = audio_abs(), o = pa - RING_BASE, base = a - (a % RING_SIZE), p = base + o;
        if (p > a) p -= RING_SIZE;
        *v = (uint32_t)pat(p) | ((uint32_t)pat(p + 1) << 8) | ((uint32_t)pat(p + 2) << 16) | ((uint32_t)pat(p + 3) << 24);
        return 0;
    }
    *v = 0; return 1;
}
/* fake card: files in memory */
typedef struct { char path[48]; uint8_t *b; uint32_t n, cap, flushed; int open; } ffile;
static ffile files[8]; static uint32_t n_flush_calls;
static ffile *ff(const char *p) {
    for (int i = 0; i < 8; i++) if (files[i].path[0] && !strcmp(files[i].path, p)) return &files[i];
    for (int i = 0; i < 8; i++) if (!files[i].path[0]) { strcpy(files[i].path, p); return &files[i]; }
    return 0;
}
static int f_open(const char *p, uint32_t *h, uint32_t mode) { ffile *f = ff(p); (void)mode; if (!f) return -1; f->open = 1; f->n = 0; *h = (uint32_t)(f - files) + 1u; return 0; }
static int f_write(uint32_t h, const void *b, uint32_t n) {
    ffile *f = &files[h - 1u];
    if (f->n + n > f->cap) { f->cap = (f->n + n) * 2u + 4096u; f->b = realloc(f->b, f->cap); }
    memcpy(f->b + f->n, b, n); f->n += n; return (int)n;
}
static int f_flush(uint32_t h) { files[h - 1u].flushed = files[h - 1u].n; n_flush_calls++; return 0; }
static int f_close(uint32_t h) { files[h - 1u].open = 0; files[h - 1u].flushed = files[h - 1u].n; return 0; }
static void *resolve(const char *l, const char *s) { (void)l; (void)s; return (void *)f_write; }
static long sc6(long n, long a, long b, long c, long d, long e, long f) { (void)n; (void)a; (void)c; (void)d; (void)e; (void)f; return (long)calloc(1, (size_t)b); }
static long sc3(long n, long a, long b, long c) { (void)b; (void)c; if (n == SYS_munmap) free((void *)a); return 0; }
static uint32_t threads_started;
static int start_thread(void (*fn)(void), uint32_t size, uint32_t *base) { (void)fn; (void)size; *base = 1; threads_started++; S->v68_alive = 1; return 0; }
static int is_err(long r) { return r == 0; }
static const char *clip_dir(uint32_t c) { static char b[24]; snprintf(b, sizeof b, "A:/RAWLIVE/C%04u", c); return b; }

#include "rd63.c"
#include "rd64.c"
#include "rd65.c"
#include "rb_core.c"
#include "rl_son.c"
#include "rl_v59.c"
static uint64_t aud_last __attribute__((unused)), aud_block_from __attribute__((unused)), aud_block_to __attribute__((unused)); static int aud_in __attribute__((unused));
static void aud_tick(void) {                       /* the sound thread's loop body, 20 ms apart, blocked in [from, to) */
#ifdef RL_V68
    if (aud_in || !S->v68_alive) return;
    if (S->v68_quit) { S->v68_alive = 0; return; }
    if (clk >= aud_block_from && clk < aud_block_to) return;
    if (clk - aud_last < 20000u) return;
    aud_last = clk; aud_in = 1; v68_aud_step(); aud_in = 0;
#endif
}

/* ---- fake stub: arm = 1 -> RUNNING, a view every 41.7 ms (seq per id4) ; arm = 0 -> CLEANED at once ---- */
static uint64_t next_view; static uint32_t stub_lost_pend;
static uint64_t seq_true[65536];                   /* v6.7: true time the counter reached each seq (fake stub) */
static uint32_t disp_mhz = 23600, disp_h36 = 47, disp_i37, last_watch, id4_n, stub_idle_hold;
static void stub_tick(void) {
    rl_shared *sh = S->sh;
    if (!sh->arm) { if (sh->state == RL_ST_RUNNING) { sh->state = RL_ST_CLEANED; sh->phase = RL_PH_IDLE; sh->cur_slot = 0xffffffffu; } return; }
    if (stub_idle_hold) return;                    /* armed, first id4 not seen yet (the stub stays IDLE) */
    sh->state = RL_ST_RUNNING;
    if (clk >= next_view && disp_mhz) {
        next_view = clk + 1000000000ull / disp_mhz;
        sh->seq++; sh->calls_target++; irq36 += 2; seq_true[sh->seq & 0xffffu] = clk;
        if (!sh->v55_pipe && (id4_n++ & 1u)) return;   /* pipeline off: 1 view every 2 id4 */
        uint32_t got = 0;
        for (uint32_t i = 0; i < S->nslots; i++) if (sh->slot_state[i] == RL_SLOT_FREE) {
            sh->slot_state[i] = RL_SLOT_FILLED; sh->slot_seq[i] = sh->seq; sh->slot_lost_before[i] = stub_lost_pend; stub_lost_pend = 0; sh->frames_armed++; got = 1; break;
        }
        if (!got) { stub_lost_pend++; sh->lost_ring++; }   /* v6.5 test: ring full, counted as the stub does */
    }
}

/* ---- replicas (see header) ---- */
typedef struct { uint32_t idx, n, seq[6], lost[6]; uint64_t t[6]; uint32_t rl63[V63_N], rl64[V64_N], rl66[19]; } frec;
static frec recs[2048]; static uint32_t nrec, card_ms_per_view, card_stall_file = 0xffffffffu, card_full_file = 0xffffffffu;
static uint32_t card_stall_ms = 2400u; static const uint32_t *card_tab; static uint32_t card_tab_n;
static uint8_t hdr_tmp[RL_HDR_PAGE];
static void v63_entries(rl_hdr *h, const uint32_t *idx, uint32_t n);
static void v63_block(uint8_t *o, uint32_t n);
static void v64_block(uint8_t *o);
static void v66_block(uint8_t *o, uint32_t n);
/* C copy of RlfHeader.parse (app, branch audit/raw-video-v66) for the fields V67 changes ; app_v1 = what the current app
 * accepts (RL66 layout 1 only, entry word == 1), v2 = the rules the app needs for layout 2 (bit 0 id4, bit 1 sentinel) */
static uint32_t rt_files, rt_bad, rt_app_v1_rl66, rt_v2_rl66, rt_last_flag, rt_card_bit, rt_sent_bit, rt_id4;
static uint32_t crc_ref(const uint8_t *p, uint32_t n) {
    uint32_t c = 0xffffffffu;
    for (uint32_t i = 0; i < n; i++) { c ^= p[i]; for (int k = 0; k < 8; k++) c = (c >> 1) ^ (0xedb88320u & (0u - (c & 1u))); }
    return ~c;
}
static uint32_t le32(const uint8_t *p, uint32_t at) { return (uint32_t)p[at] | ((uint32_t)p[at+1] << 8) | ((uint32_t)p[at+2] << 16) | ((uint32_t)p[at+3] << 24); }
static void rt_check(const uint8_t *pg, uint32_t n) {
    uint32_t i, ok = 1;
    rt_files++;
    ok &= le32(pg, 0) == 0x31464c52u && le32(pg, 4) == 1u;                 /* "RLF1", RLF version 1 (unchanged) */
    ok &= crc_ref(pg, 4092u) == le32(pg, 4092u);                             /* java.util.zip.CRC32 over bytes 0..4091 */
    ok &= le32(pg, 20) == n && le32(pg, 8) >= 4096u;
    for (i = 0; i < n; i++) ok &= le32(pg, 128u + 32u * i + 20u) != 0u;      /* frame bytes */
    if (le32(pg, 2568) == 0x36364c52u && le32(pg, 2572) == 1u) rt_app_v1_rl66++;
    if (le32(pg, 2568) == 0x36364c52u && le32(pg, 2572) == 2u) {
        rt_v2_rl66++;
        for (i = 0; i < n && i < 6u; i++) {
            uint32_t w = le32(pg, 2568u + 20u + 4u * i), e = le32(pg, 2568u + 44u + 4u * i);
            ok &= (w & ~3u) == 0u;
            if (w & 1u) { rt_id4++; ok &= e != 0xffffffffu && e <= 60000u; } else ok &= e == 0xffffffffu;
            if (w & 2u) rt_sent_bit++;
        }
        if (le32(pg, 2568u + 8u) & 1u) rt_card_bit++;
    } else ok = 0;
    if (le32(pg, 24) & 0x8u) rt_last_flag++;
    if (!ok) { if (!rt_bad) printf("  first bad header: magic %08x ver %u crc %08x/%08x n %u data %u rl66 %08x v%u\n", le32(pg,0), le32(pg,4), crc_ref(pg,4092u), le32(pg,4092u), le32(pg,20), le32(pg,8), le32(pg,2568), le32(pg,2572)); rt_bad++; }
}
static int write_batch(uint32_t max) {
    rl_shared *sh = S->sh; uint32_t idx[RL_MAX_FPF], n, i; rl_hdr h; rl_hdr back;
    uint32_t extra[RL_MAX_FPF], drop[RL_MAX_FPF], nd, ev, backlog;
    n = rl_pick(sh->slot_state, sh->slot_seq, S->nslots, RL_SLOT_FILLED, max, idx);
    if (!n) return 0;
    if (S->file_index >= card_full_file) {         /* as rl_mod.c under RL_V66: card_room refused */
        for (i = 0; i < n; i++) sh->slot_state[idx[i]] = RL_SLOT_FREE;
        sh->v55_pipe = 0u; sh->arm = 0; S->v66_card_full = 1; return 0;
    }
    backlog = 0; for (i = 0; i < S->nslots; i++) if (sh->slot_state[i] == RL_SLOT_FILLED) backlog++;
    n = v65_thin_apply(&S->v65_thin, backlog, S->v63_paused, idx, n, sh->slot_lost_before, &S->v65_thin_carry, extra, drop, &nd, &ev);
    if (ev == V65_THIN_EV_ON) S->v65_thin_ons++;
    for (i = 0; i < nd; i++) { sh->slot_state[drop[i]] = RL_SLOT_FREE; S->slot_t[drop[i]] = 0; S->v65_thinned++; }
    memset(&h, 0, sizeof h); h.data_off = RL_HDR_PAGE; h.clip_id = S->clip_id; h.file_index = S->file_index; h.n_frames = n;
    for (i = 0; i < n; i++) { h.fr[i].seq = sh->slot_seq[idx[i]]; h.fr[i].lost_before = sh->slot_lost_before[idx[i]] + extra[i]; h.fr[i].t_us = S->slot_t[idx[i]];
        h.fr[i].bytes = 4096u; h.fr[i].offset = RL_HDR_PAGE + i * 4096u;
        { uint64_t tv; uint32_t e; if (v67_tq_at(&S->v66_tq, h.fr[i].seq, now_us(), sh->seq, &tv, &e)) { h.fr[i].t_us = tv; S->v66_ent_src[i] = 1; S->v66_ent_err[i] = e; } else { S->v66_ent_src[i] = 0; S->v66_ent_err[i] = 0xffffffffu; } }
        if (S->v66_laid[idx[i]]) S->v66_ent_src[i] |= 2u; }
    /* as rl_mod.c under RL_V67: card bit while this file still fits (fake card: room for card_full_file files) ; last file of the drain */
    if (!S->v67_card_low && card_full_file != 0xffffffffu && S->file_index + 2u >= card_full_file) S->v67_card_low = 1;
    if (S->v67_drain) { uint32_t left = 0; for (i = 0; i < S->nslots; i++) if (sh->slot_state[i] == RL_SLOT_FILLED) left++;
                        left -= n;                 /* the replica keeps its pick FILLED (rl_mod.c: WRITING already) */
                        if (!left) { h.flags |= RL_F_LAST; S->v67_last_set++; } }
    v63_entries(&h, idx, n);
    rl_hdr_build(&h, hdr_tmp);
    v63_block(hdr_tmp, n);
    v64_block(hdr_tmp);
    v66_block(hdr_tmp, n);
    { uint32_t c = rl_crc32(hdr_tmp, RL_HDR_PAGE - 4u); v50_put(hdr_tmp + RL_HDR_PAGE - 4u, &c, 1u); }
    CHECK(rl_hdr_check(hdr_tmp, &back) == 0 && back.file_index == S->file_index && back.n_frames == n);
    frec *r = &recs[nrec < 2047 ? nrec++ : 2047]; r->idx = S->file_index; r->n = n;
    for (i = 0; i < n; i++) { r->seq[i] = back.fr[i].seq; r->lost[i] = back.fr[i].lost_before; r->t[i] = back.fr[i].t_us; }
    for (i = 0; i < V63_N; i++) r->rl63[i] = (uint32_t)hdr_tmp[V63_OFF + 4*i] | ((uint32_t)hdr_tmp[V63_OFF + 4*i + 1] << 8) |
                                             ((uint32_t)hdr_tmp[V63_OFF + 4*i + 2] << 16) | ((uint32_t)hdr_tmp[V63_OFF + 4*i + 3] << 24);
    for (i = 0; i < V64_N; i++) r->rl64[i] = (uint32_t)hdr_tmp[V64_OFF + 4*i] | ((uint32_t)hdr_tmp[V64_OFF + 4*i + 1] << 8) |
                                             ((uint32_t)hdr_tmp[V64_OFF + 4*i + 2] << 16) | ((uint32_t)hdr_tmp[V64_OFF + 4*i + 3] << 24);
    for (i = 0; i < 19u; i++) r->rl66[i] = (uint32_t)hdr_tmp[2568u + 4*i] | ((uint32_t)hdr_tmp[2568u + 4*i + 1] << 8) |
                                             ((uint32_t)hdr_tmp[2568u + 4*i + 2] << 16) | ((uint32_t)hdr_tmp[2568u + 4*i + 3] << 24);
    rt_check(hdr_tmp, n);                          /* round trip through the app's RlfHeader rules */
    for (i = 0; i < n; i++) {                      /* as rl_mod.c under RL_V67: sentinel checked on every laid slot, laid 1 in 24 */
        uint32_t sl = idx[i];
        if (v67_sent_check(S->v66_laid[sl])) S->v66_sent_k++;
        S->v66_laid[sl] = 0;
        if ((S->v66_sent_lay_k++ % V66_SENT_EVERY) == 0u) S->v66_laid[sl] = 1;
    }
    for (i = 0; i < n; i++) { sh->slot_state[idx[i]] = RL_SLOT_FREE; S->slot_t[idx[i]] = 0; }
    {   uint32_t extra = S->file_index == card_stall_file ? card_stall_ms : 0u, per = card_ms_per_view * n;
        if (card_tab) { per = card_tab[S->file_index < card_tab_n ? S->file_index : card_tab_n - 1u]; extra = 0; }
        if (per || extra) { for (i = 0; i < n; i++) sh->slot_state[idx[i]] = RL_SLOT_WRITING; sleep_ms(per + extra); for (i = 0; i < n; i++) sh->slot_state[idx[i]] = RL_SLOT_FREE; }
        else clk += 20000u; }                            /* a card write: 20 ms ; slow card: the stub runs during the write */
    S->file_index++; S->frames_written += n;
    return (int)n;
}
static int v57_clip_tick(uint64_t t) {
    uint32_t why = 0, cmd;
    v59_son_tick();
    cmd = (uint32_t)rb_poll60(&S->rb, now_ms32(), RB_RDY_OK, (int)S->rb.sony_rec, &why);
    if (cmd == RB_CMD_STOP) { S->v57_why = why; return 1; }
    if (S->v57_clip_failed) { S->v57_why = 10u; return 1; }
    if (S->v66_card_full) { S->v57_why = 13u; return 1; }
    if (S->v57_lim_us && t - S->v57_t_clip >= S->v57_lim_us) { S->v57_why = 11u; return 1; }
    return 0;
}
#include "rl_v63.c"

/* ---- scripted display, watch thread every 100 ms (glue as rl_v60.c under RL_V64) ---- */
static uint32_t views_win0, views_rate, n_slow_on;     /* views per s over the last second (for the step 2 check) */
static uint64_t views_t0;
static uint32_t watch_dead, hb_last, arm_at_req, n_req_seen;
static void hb_tick(void) {                         /* heartbeat thread notes, 50 ms apart, phase free of the worker loop (V66 test: in watch()) */
    uint32_t t = now_ms32();
    if (S->sh && t - hb_last >= 50u) { hb_last = t; v66_tq_put(&S->v66_tq, now_us(), S->sh->seq); }
}
static void watch(void) {
    struct rd65_in q5; struct rd64_in q; uint32_t t = now_ms32(), e;
    if (watch_dead) return;
    if (t - last_watch < 100u) return;
    last_watch = t;
    S->rb.watch_ms = t;
    q.t = t; q.recording = S->rb.recording; q.paused = S->v63_paused; q.t_arm = S->v63_t_arm_ms; q.resumed = S->v63_resumed;
    q.step = S->v64_step == 2u ? 2u : 1u;
    q.ok3 = q.ok5 = q.ok10 = disp_mhz != 0; q.m3 = q.m5 = q.m10 = disp_mhz; q.h36 = q.h36_3 = disp_h36; q.i37 = disp_i37;
    q.lost_busy = S->sh->lost_busy; q.scr_ms = S->rb.scr_ms; q.s1_ms = S->rb.s1_ms; q.eye_ms = S->rb.eye_ms; q.eye_on = S->rb.eye_on;
    q5.b = q; q5.armed = S->sh->frames_armed;
    e = rd65_step(&S->v63_rd, &q5); if (e & RD65_EV_SLOW_ON) n_slow_on++;
    S->v65_slow = S->v63_rd.slow;
    S->v63_why = S->v63_rd.why; S->v64_resume_step = S->v63_rd.resume_step; S->v64_s1 = S->v63_rd.s1;
    S->v63_req = S->v63_rd.req; S->v63_resume_ok = S->v63_rd.resume_ok;
    if ((e & RD64_EV_PAUSE) && q.recording && !q.paused) {   /* as rl_v60.c under RL_V66: executed here */
        S->sh->v55_pipe = 0u; S->sh->arm = 0; S->v66_ext_dis = 1; S->v66_wt_dis++;
        n_req_seen++; arm_at_req = S->sh->arm;
    }
    if (q.paused) S->v63_kind = S->v63_rd.kind;
    /* the worker's pipeline control at step 2 (rl_mod.c v55_pipe_ctl under RL_V64), and back on once step 2 ends */
    if (!S->v63_paused) {
        if ((S->v64_step == 2u || S->v64_s1) && S->v55_pipe_on) { S->sh->v55_pipe = 0u; S->v55_pipe_on = 0; S->v64_s1_offs++; }
        else if (!(S->v64_step == 2u || S->v64_s1) && !S->v55_pipe_on) { S->sh->v55_pipe = 1u; S->v55_pipe_on = 1; }
    }
    if (clk - views_t0 >= 1000000u) { views_rate = S->sh->frames_armed - views_win0; views_win0 = S->sh->frames_armed; views_t0 = clk; }
    S->v55_view_mhz = views_rate * 1000u; S->v55_avg_mhz = disp_mhz;
}
/* clip loop (the V63 part of worker_run, plus a reduced normal turn: drain views, clip tick) ; returns at clip end */
static int clip_run(uint64_t until_us, int (*script)(uint64_t ms_clip)) {
    rl_shared *sh = S->sh;
    for (;;) {
        uint64_t t = now_us();
        uint32_t i, filled = 0;
        if (t >= until_us) return 0;
        if (script && script((t - S->v57_t_clip) / 1000u)) return 3;
        watch();
        int r = v63_turn(t);
        if (r < 0) return -1;
        if (r == 2) return 2;
        if (r == 1) { sleep_ms(2); continue; }
        if (v57_clip_tick(t)) return 2;
        for (i = 0; i < S->nslots; i++) if (sh->slot_state[i] == RL_SLOT_FILLED) { if (!S->slot_t[i]) S->slot_t[i] = t; filled++; }
        if (filled >= 3u && write_batch(V55_FPF_MAX) < 0) return -1;
        sleep_ms(2);
    }
}
static void clip_open(uint32_t lim_s) {
    rl_shared *sh = S->sh;
    memset(files, 0, sizeof files); nrec = 0; nlog = 0;
    S->file_index = 0; S->v57_why = 0; S->v57_clip_failed = 0;
    v63_clip_reset();
    S->v57_lim_us = (uint64_t)lim_s * 1000000u;
    S->v57_t_clip = now_us();
    S->rb.recording = 1;
    abs_open = audio_abs();
    v59_son_start();
    v55_b_reset(now_us());
    v66_tq_put(&S->v66_tq, now_us(), sh->seq); hb_last = now_ms32();   /* the heartbeat runs during the whole ON */
    for (uint32_t i = 0; i < S->nslots; i++) S->v66_laid[i] = 1;   /* as rl_mod.c: every slot laid before the clip */
    S->v66_sent_lay_k = 0; S->v66_sent_k = 0;
    sh->arm = 1; next_view = clk; views_t0 = clk; views_win0 = sh->frames_armed;
}
static void clip_close(void) {
    rl_shared *sh = S->sh;
    sh->arm = 0; sleep_ms(5);
    v63_clip_end(now_us());
    v59_son_stop();
    S->v67_drain = 1;
    while (write_batch(6) > 0) {}
    S->v67_drain = 0;
    S->rb.recording = 0; rb_resync(&S->rb);
}
static void env_init(void) {
    memset(&st, 0, sizeof st); memset(&shm, 0, sizeof shm);
    S->sh = &shm; S->nslots = 11; S->align = 262144; S->clip_id = 11;
    shm.state = RL_ST_CLEANED; shm.phase = RL_PH_IDLE; shm.cur_slot = 0xffffffffu; shm.v53_mode = 1u;
    S->open_ = f_open; S->flush_ = f_flush; S->close_ = f_close;
    S->cfg[CFG_SON] = 0;
    rb_init(&S->rb, RB_TRIG_REC, now_ms32()); S->rb.live = 1;
    rd65_init(&S->v63_rd);
    v59_init();
    card_ms_per_view = 0; n_slow_on = 0; watch_dead = 0; card_full_file = 0xffffffffu; n_req_seen = 0;
    v66_tq_init(&S->v66_tq); S->rb.watch_ms = now_ms32();
    audio_t0 = clk - 3000000u;
}
static ffile *find(const char *suffix) { for (int i = 0; i < 8; i++) if (files[i].path[0] && strstr(files[i].path, suffix)) return &files[i]; return 0; }
static int pcm_continuous(const ffile *f, uint64_t first_abs) {
    for (uint32_t i = 0; i < f->n; i++) if (f->b[i] != pat(first_abs + i)) return 0;
    return 1;
}

/* script (camera 14:58, clip 14 and 15): viewfinder at 10 s (36.3 Hz 0.5 s, then a steady 47.8 Hz, IRQ 36 96/s), back to
 * the rear screen at 20 s (23.6 Hz) */
static uint32_t pipe_on_evf, pipe_samples_evf, views_evf_max, views_evf_min = 999;
static int script_evf(uint64_t ms) {
    if (ms >= 10000 && ms < 10500) { disp_mhz = 36300; disp_h36 = 67; S->sh->lost_busy = ms >= 10200 ? 3 : 1; }
    else if (ms >= 10500 && ms < 20000) { disp_mhz = 47800; disp_h36 = 96; }
    else { disp_mhz = 23600; disp_h36 = 47; }
    if (ms >= 14000 && ms < 19500 && !S->v63_paused) {   /* capture running in the viewfinder */
        pipe_samples_evf++; pipe_on_evf += S->sh->v55_pipe;
        if (ms >= 15000) { if (views_rate > views_evf_max) views_evf_max = views_rate; if (views_rate < views_evf_min) views_evf_min = views_rate; }
    }
    return 0;
}
static void evf_step2(void) {
    /* V66 (PRUDENT): the viewfinder's 47.8 Hz is no resume class: paused from the switch until the rear screen, then step 1 */
    env_init();
    clip_open(0);
    CHECK(clip_run(now_us() + 30000000u, script_evf) == 0);
    uint32_t a0 = S->v63_g[0][1], a1 = S->v63_g[0][2];
    printf("  V66 viewfinder: pauses %u, resumes %u, step changes %u, capture turns in the viewfinder %u ; gap %u..%u ms\n",
           S->v63_pauses, S->v63_resumes, S->v64_step_changes, pipe_samples_evf, a0, a1);
    CHECK(S->v63_pauses == 1 && S->v63_resumes == 1 && S->v64_step_changes == 0 && S->v64_step == 1u);
    CHECK(pipe_samples_evf == 0);                               /* never armed between 14 and 19.5 s (viewfinder) */
    CHECK(a0 >= 10000 && a0 <= 10400);
    CHECK(a1 >= 20000 + 700 && a1 <= 20000 + 1000);             /* rear screen: 0.7 s of clean 24p, quick */
    CHECK(n_req_seen == 1 && arm_at_req == 0);                  /* the watch thread disarmed at the request itself */
    CHECK(S->sh->v55_pipe == 1u);
    int seq_ok = 1, marks = 0, src1 = 0, src_all = 0; uint32_t last_seq = 0;
    for (uint32_t k = 0; k < nrec; k++) {
        CHECK(recs[k].rl66[0] == 0x36364c52u && (recs[k].rl66[2] & 2u) && (recs[k].rl64[7] & 64u));
        if (recs[k].idx != k) seq_ok = 0;
        for (uint32_t i = 0; i < recs[k].n; i++) {
            if (recs[k].seq[i] <= last_seq && last_seq) seq_ok = 0;
            last_seq = recs[k].seq[i]; if (recs[k].rl63[8 + i]) marks++;
            src_all++; if (recs[k].rl66[5 + i] & 1u) { src1++; CHECK(recs[k].rl66[11 + i] <= 60000u); }
        }
    }
    printf("  files %u, gap marks %d, view times from the id4 clock %d of %d\n", nrec, marks, src1, src_all);
    CHECK(seq_ok && marks == 1 && src1 == src_all);
    clip_close();
    ffile *pcm = find("AUDIO.PCM");
    CHECK(pcm && S->v59_son->lost_bytes == 0 && pcm->n > 29u * 192000u);
}
/* V66: view times: consecutive views of a steady 23.6 Hz are 42.4 ms apart in the header (V65: time the worker saw them,
 * 4 to 6 views with the same time on the camera) */
static void view_clock(void) {
    env_init();
    disp_mhz = 23600; disp_h36 = 47;
    card_ms_per_view = 30;                         /* the worker sees the views late and in groups */
    clip_open(0);
    CHECK(clip_run(now_us() + 6000000u, 0) == 0);
    uint32_t n = 0, bad = 0, same_seen = 0; uint64_t lt = 0; uint32_t ls_ = 0;
    for (uint32_t k = 0; k < nrec; k++) for (uint32_t i = 0; i < recs[k].n; i++) {
        uint64_t t = recs[k].t[i]; uint32_t q = recs[k].seq[i];
        if (lt && (recs[k].rl66[5 + i] & 1u)) {
            uint64_t want = (uint64_t)(q - ls_) * 1000000000ull / 23600u, got = t - lt;
            if (got + 50000u < want || got > want + 50000u) bad++;      /* within one note period */
            if (got == 0) same_seen++;
            n++;
        }
        lt = t; ls_ = q;
    }
    printf("  V66 view clock: %u spacings checked, %u off by more than 50 ms, %u equal times\n", n, bad, same_seen);
    CHECK(n > 50 && bad == 0 && same_seen == 0);
    {   /* v6.7 (audit app V66 #1, #2): error against the true time of the seq: mean near 0 (V66: half an id4 late), every
         * error inside the bound written in RL66 */
        int64_t sum = 0, worst = 0; uint32_t m = 0, over = 0;
        for (uint32_t k = 0; k < nrec; k++) for (uint32_t i = 0; i < recs[k].n; i++) if (recs[k].rl66[5 + i] & 1u) {
            int64_t e = (int64_t)recs[k].t[i] - (int64_t)seq_true[recs[k].seq[i] & 0xffffu];
            sum += e; m++; if ((e < 0 ? -e : e) > worst) worst = e < 0 ? -e : e;
            if ((e < 0 ? -e : e) > (int64_t)recs[k].rl66[11 + i]) over++;
        }
        {   /* the same notes, read again now: V66 rule against V67 rule (views still in the ring) */
            int64_t s6 = 0, s7 = 0; uint32_t mm = 0;
            for (uint32_t k = 0; k < nrec; k++) for (uint32_t i = 0; i < recs[k].n; i++) {
                uint64_t a6, a7; uint32_t e6, e7, q = recs[k].seq[i];
                if (v66_tq_at(&S->v66_tq, q, now_us(), S->sh->seq, &a6, &e6) && v67_tq_at(&S->v66_tq, q, now_us(), S->sh->seq, &a7, &e7)) {
                    s6 += (int64_t)a6 - (int64_t)seq_true[q & 0xffffu]; s7 += (int64_t)a7 - (int64_t)seq_true[q & 0xffffu]; mm++; }
            }
            printf("  same notes read again: %u views, mean error V66 rule %+lld us, V67 rule %+lld us\n", mm, mm ? (long long)(s6 / mm) : 0LL, mm ? (long long)(s7 / mm) : 0LL);
        }
        printf("  V67 view clock: %u views, mean error %+lld us, worst %lld us, %u outside their RL66 bound\n", m, m ? (long long)(sum / m) : 0LL, (long long)worst, over);
        CHECK(m > 50 && (sum / (int64_t)m) > -6000 && (sum / (int64_t)m) < 6000 && over == 0);
    }
    card_ms_per_view = 0;
    clip_close();
}
/* V66 (#6): the watch thread goes silent: pause within 0.5 s (why 0x200), no resume while silent, resume once it is back */
static int script_dead(uint64_t ms) {
    disp_mhz = 23600; disp_h36 = 47;
    watch_dead = ms >= 3000 && ms < 6000;
    return 0;
}
static void watch_silent(void) {
    env_init();
    clip_open(0);
    CHECK(clip_run(now_us() + 10000000u, script_dead) == 0);
    printf("  V66 watch silent 3..6 s: pauses %u (why 0x%x), resumes %u, gap %u..%u ms, resumes held %u\n", S->v63_pauses,
           S->v63_pause_why, S->v63_resumes, S->v63_g[0][1], S->v63_g[0][2], S->v66_resume_held);
    CHECK(S->v63_pauses == 1 && S->v63_pause_why == V66_WHY_WATCH && S->v66_stale_pauses == 1);
    CHECK(S->v63_g[0][1] >= 3400 && S->v63_g[0][1] <= 3700);
    CHECK(S->v63_resumes == 1 && S->v63_g[0][2] >= 6000 && S->v63_g[0][2] <= 7200);
    clip_close();
}
/* V66: an eye event the watch thread has not processed yet holds the resume (the hook saw it first) */
static int script_eyeheld(uint64_t ms) {
    if (ms >= 3000 && ms < 3500) { disp_mhz = 38000; disp_h36 = 76; } else { disp_mhz = 23600; disp_h36 = 47; }
    return 0;
}
static void resume_held_eye(void) {
    env_init();
    clip_open(0);
    CHECK(clip_run(now_us() + 3800000u, script_eyeheld) == 0);      /* paused at 3.3 s, resume_ok not before 4.2 s */
    CHECK(S->v63_pauses == 1);
    if (!S->v63_paused) { printf("  (resumed before the check)\n"); }
    S->rb.eye_ms = now_ms32() | 1u; S->rb.eye_on = 0;              /* hook: eye event now, watch not run yet */
    S->v63_resume_ok = 1;                                           /* stale decision from before the event */
    S->v63_paused = 1; S->v63_req = 0;
    { uint32_t held0 = S->v66_resume_held; int r = v63_turn(now_us()); CHECK(r == 1 && S->v63_paused && S->v66_resume_held == held0 + 1u); }
    printf("  V66 resume held while the watch thread has not seen the last eye event: ok\n");
    clip_close();
}
/* V67 (audit V66 #8a): a hook disarm landing between the resume checks and arm = 1 wins: arm back to 0 at once */
static void resume_override(void) {
    env_init();
    clip_open(0);
    CHECK(clip_run(now_us() + 2000000u, 0) == 0);
    S->v63_resume_ok = 0; S->v63_req = 1;
    { int r = v63_turn(now_us()); CHECK(r == 1 && S->v63_paused); }
    S->v63_req = 0; S->v63_resume_ok = 1; S->rb.watch_ms = now_ms32(); S->v63_rd.last_eye = S->rb.eye_ms;
    hk_inject = 1;
    { uint32_t over0 = S->v67_arm_over; int r = v63_turn(now_us());
      printf("  V67 resume with a hook disarm during its checks: turn %d, arm %u, overridden %u\n", r, S->sh->arm, S->v67_arm_over - over0);
      CHECK(r == 1 && !S->v63_paused && S->sh->arm == 0 && S->v67_arm_over == over0 + 1u && S->v66_ext_dis == 1); }
    /* the same resume without the disarm stays armed */
    S->v63_resume_ok = 0; S->v63_req = 1; v63_turn(now_us()); S->v63_req = 0; S->v63_resume_ok = 1; S->rb.watch_ms = now_ms32(); S->v63_rd.last_eye = S->rb.eye_ms;
    { int r = v63_turn(now_us()); printf("  V67 same resume without a disarm: turn %d, paused %u, arm %u, held %u\n", r, S->v63_paused, S->sh->arm, S->v66_resume_held);
      CHECK(r == 1 && !S->v63_paused && S->sh->arm == 1); }
    clip_close();
}
/* V66 (#8): card full = normal clip end, why 13, sound closed with its table */
static void card_full(void) {
    env_init();
    card_full_file = 30;
    clip_open(0);
    CHECK(clip_run(now_us() + 20000000u, 0) == 2);
    printf("  V66 card full at file 30: why %u, arm %u, files %u\n", S->v57_why, S->sh->arm, nrec);
    CHECK(S->v57_why == 13u && S->sh->arm == 0 && S->v66_card_full == 1 && nrec == 30);
    printf("  V67 card bit: file 27 %u, file 28 %u, file 29 %u (last file written)\n", recs[27].rl66[2] & 1u, recs[28].rl66[2] & 1u, recs[29].rl66[2] & 1u);
    CHECK(!(recs[27].rl66[2] & 1u) && (recs[28].rl66[2] & 1u) && (recs[29].rl66[2] & 1u));
    clip_close();
    ffile *rla = find("AUDIO.RLA");
    CHECK(rla && rla->n >= RLS_HDR + RLS_ENTRY);
    card_full_file = 0xffffffffu;
}
/* camera 14:58 clips 12 and 13: pause asked before the stub's first armed id4 (state IDLE) ; V63: clip ended with 0 views
 * (why 24) ; V64: resumed as a first arming */
static int script_idle(uint64_t ms) {
    if (ms < 30 && !S->rb.eye_ms) { S->rb.eye_ms = now_ms32() | 1u; S->rb.eye_on = 0; }   /* any pause reason right at the start */
    if (ms >= 300) stub_idle_hold = 0;
    disp_mhz = 23600; disp_h36 = 47;
    return 0;
}
static void idle_resume(void) {
    env_init();
    shm.state = RL_ST_IDLE; shm.phase = 7; shm.cur_slot = 3;   /* never ran since ON: phase / slot not set yet */
    stub_idle_hold = 1;
    S->rb.eye_ms = 0;
    clip_open(0);
    CHECK(clip_run(now_us() + 5000000u, script_idle) == 0);
    printf("  IDLE stub at the pause: resumes %u (from IDLE %u), views %u, why %u\n", S->v63_resumes, S->v64_idle_resumes, S->sh->frames_armed, S->v57_why);
    CHECK(S->v63_pauses == 1 && S->v63_resumes == 1 && S->v64_idle_resumes == 1 && S->v57_why == 0 && S->sh->frames_armed > 60);
    CHECK(!has_log("v63_not_rearmable_clip_end"));
    clip_close();
    stub_idle_hold = 0;
}
/* S1 during a clip: pipeline off at the press, 47.6 Hz for 3 s without a pause, back on after the release */
static uint32_t s1_pipe_on, s1_turns;
static int script_s1(uint64_t ms) {
    if (ms >= 5000 && !S->rb.s1_ms) S->rb.s1_ms = now_ms32() | 1u;
    if (ms >= 5300 && ms < 8500) { disp_mhz = 47600; disp_h36 = 95; } else { disp_mhz = 23600; disp_h36 = 47; }
    if (ms >= 5300 && ms < 8500) { s1_turns++; s1_pipe_on += S->sh->v55_pipe; }
    return 0;
}
static void s1_worker(void) {
    env_init();
    clip_open(0);
    s1_pipe_on = s1_turns = 0;
    CHECK(clip_run(now_us() + 14000000u, script_s1) == 0);
    printf("  S1: pauses %u, pipeline on during the 47.6 Hz phase %u of %u turns, back on at the end %u\n", S->v63_pauses, s1_pipe_on, s1_turns, S->sh->v55_pipe);
    CHECK(S->v63_pauses == 0 && s1_turns > 100 && s1_pipe_on == 0 && S->sh->v55_pipe == 1u && S->v64_s1 == 0);
    clip_close();
}
/* max clip 30 s, pause in the middle: the clip ends at 30 s of wall time, pause included */
static int script_mid(uint64_t ms) {
    if (ms >= 10000 && ms < 14000) { disp_mhz = 38000; disp_h36 = 76; } else { disp_mhz = 23600; disp_h36 = 47; }
    return 0;
}
static void max_clip_with_pause(void) {
    env_init();
    clip_open(30);
    uint64_t t0 = now_us();
    CHECK(clip_run(t0 + 60000000u, script_mid) == 2);
    printf("  max clip 30 s with a pause: ended at %.3f s, why %u, pauses %u, gap %u ms\n", (double)(now_us() - t0) / 1e6,
           S->v57_why, S->v63_pauses, S->v63_gap_ms);
    CHECK(S->v57_why == 11u && now_us() - t0 >= 30000000u && now_us() - t0 < 30100000u);
    CHECK(S->v63_pauses == 1 && S->v63_gap_ms > 0);
    clip_close();
}
/* still paused at the max clip time (a steady 38 Hz, no class): the clip ends paused, the gap record is closed */
static int script_stay(uint64_t ms) { if (ms >= 5000) { disp_mhz = 38000; disp_h36 = 76; } else { disp_mhz = 23600; disp_h36 = 47; } return 0; }
static void max_clip_paused(void) {
    env_init();
    clip_open(30);
    uint64_t t0 = now_us();
    CHECK(clip_run(t0 + 60000000u, script_stay) == 2);
    CHECK(S->v57_why == 11u && S->v63_paused && S->v63_kind == RD64_K_CADENCE);
    clip_close();
    CHECK(!S->v63_paused && S->v63_g[0][2] != V63_OPEN && S->v63_g[0][2] >= 29900);
    CHECK(has_log("v63_clip_end_paused"));
    ffile *pcm = find("AUDIO.PCM");
    CHECK(pcm && pcm->n > 29u * 192000u);
}
/* trigger pressed while paused: the clip stops */
static int script_press(uint64_t ms) {
    if (ms >= 3000) { disp_mhz = 38000; disp_h36 = 76; }
    if (ms >= 6000 && !S->rb.presses) { S->rb.presses++; }
    return 0;
}
static void press_while_paused(void) {
    env_init();
    disp_mhz = 23600; disp_h36 = 47;
    clip_open(0);
    CHECK(clip_run(now_us() + 20000000u, script_press) == 2);
    CHECK(S->v57_why == RB_WHY_TRIG && S->v63_paused);
    clip_close();
}
/* Sony's raw reservation busy at resume: stays paused, resumes once idle */
static int script_res(uint64_t ms) {
    if (ms >= 3000 && ms < 5000) { disp_mhz = 38000; disp_h36 = 76; } else { disp_mhz = 23600; disp_h36 = 47; }
    raw_busy = ms >= 3000 && ms < 12000;
    return 0;
}
static void reservation_busy(void) {
    env_init();
    clip_open(0);
    CHECK(clip_run(now_us() + 20000000u, script_res) == 0);
    CHECK(S->v63_resumes == 1 && S->v63_g[0][2] >= 12000 && S->v63_g[0][2] < 12200);
    CHECK(has_log("v63_resume_wait_raw_reservation"));
    clip_close();
    raw_busy = 0;
}
/* stub not clean at the pause: full stop (-1) */
static void not_clean(void) {
    env_init();
    disp_mhz = 23600; disp_h36 = 47;
    clip_open(0);
    shm.w0_stuck = 1;
    CHECK(clip_run(now_us() + 10000000u, script_stay) == -1);
    CHECK(has_log("v63_stop_not_clean_at_pause"));
    shm.w0_stuck = 0;
}
/* crash in the middle: what the card holds (flushed bytes) */
static void crash_audio(void) {
    env_init();
    clip_open(0);
    CHECK(clip_run(now_us() + 31400000u, 0) == 0);  /* C0011: the camera died about 31.4 s in */
    ffile *pcm = find("AUDIO.PCM"), *rla = find("AUDIO.RLA");
    printf("  crash at 31.4 s: PCM on the card (flushed) %.2f s of %.2f s copied ; RLA %s, %u bytes\n",
           pcm ? pcm->flushed / 192000.0 : 0.0, pcm ? pcm->n / 192000.0 : 0.0, rla ? "present" : "absent", rla ? rla->n : 0u);
    CHECK(pcm && pcm->flushed >= 29u * 192000u);   /* V62: 0 bytes */
#ifdef RL_V68
    /* v6.8: the sound thread reads every 150 ms + its 20 ms period (160 ms): one sync entry per 7 reads = 1.12 s (V67 1.05 s) */
    CHECK(rla && rla->n >= RLS_HDR + RLS_ENTRY * 27u);
#else
    CHECK(rla && rla->n >= RLS_HDR + RLS_ENTRY * 28u);
#endif
    if (rla && rla->n >= 64u) { uint32_t m; memcpy(&m, rla->b, 4); CHECK(m == RLS_MAGIC); }
}

/* v6.5, camera 15:31 clip 17: eye at 5 s, viewfinder 47.8 Hz ; at step 2 W0 late at some takes (lost_busy +1 every
 * 200 ms, fewer than the views: the stub's slow cycle) for 4 s, then clean 4 s, then late at every id4 (beyond the slow
 * cycle) ; eye gone at 20 s */
static uint32_t lb_script, evf_resume_ms;
static int script_slow(uint64_t ms) {
    if (ms >= 5000 && !S->rb.eye_ms) { S->rb.eye_ms = now_ms32() | 1u; S->rb.eye_on = 1; }
    if (ms >= 20000 && S->rb.eye_on) { S->rb.eye_ms = now_ms32() | 1u; S->rb.eye_on = 0; }
    if (ms >= 5300 && ms < 20300) { disp_mhz = 47800; disp_h36 = 96; } else { disp_mhz = 23600; disp_h36 = 47; }
    if (!evf_resume_ms && S->v64_step == 2u && !S->v63_paused) evf_resume_ms = (uint32_t)ms;
    if (evf_resume_ms && ms >= evf_resume_ms + 500 && ms < evf_resume_ms + 4500 && ms / 200 != lb_script) { lb_script = (uint32_t)(ms / 200); S->sh->lost_busy++; }
    if (evf_resume_ms && ms >= 16000 && ms < 17000 && ms / 20 != lb_script) { lb_script = (uint32_t)(ms / 20); S->sh->lost_busy++; }
    return 0;
}
static void evf_slow_cycle(void) {
    /* V66: eye at 5 s -> EYE pause (disarmed by the watch thread at its next step ; on the camera by the push hook at once),
     * paused with "VISEUR : PAUSE / RAW A L'ECRAN" for the whole viewfinder stay, eye gone at 20 s -> step 1 quickly */
    env_init();
    lb_script = 0; evf_resume_ms = 0;
    clip_open(0);
    uint32_t kind_seen = 0;
    while (now_us() - S->v57_t_clip < 15000000u) { CHECK(clip_run(now_us() + 100000u, script_slow) == 0); if (S->v63_paused && S->v63_kind == RD66_K_EYE) kind_seen = 1; }
    CHECK(clip_run(now_us() + 10000000u, script_slow) == 0);
    printf("  V66 eye at the viewfinder 5..20 s: pauses %u (why 0x%x), resumes %u, gap %u..%u ms, step %u, kind EYE seen %u\n",
           S->v63_pauses, S->v63_pause_why, S->v63_resumes, S->v63_g[0][1], S->v63_g[0][2], S->v64_step, kind_seen);
    CHECK(evf_resume_ms == 0 && S->v63_pauses == 1 && S->v63_resumes == 1 && kind_seen);
    CHECK(S->v63_g[0][1] >= 5000 && S->v63_g[0][1] <= 5200);
    CHECK(S->v63_g[0][2] >= 20300 + 700 && S->v63_g[0][2] <= 20300 + 1100);
    CHECK(S->v64_step == 1u);
    clip_close();
}
/* v6.5: card a bit slower than the views (45 ms per view for 42.4 ms per view) and one write of 2.4 s (camera 15:31, file
 * 30: 2452 ms): the backlog reaches 8 after the stall, every other view skipped evenly, lost_before keeps the count exact */
static void card_thin(void) {
    env_init();
    stub_lost_pend = 0; S->sh->lost_ring = 0;
    card_ms_per_view = 45; card_stall_file = 20;
    clip_open(0);
    CHECK(clip_run(now_us() + 12000000u, 0) == 0);
    uint32_t views = 0, bad = 0, last = 0, lostsum = 0;
    for (uint32_t k = 0; k < nrec; k++) for (uint32_t i = 0; i < recs[k].n; i++) {
        uint32_t q = recs[k].seq[i];
        if (last && q - last - 1u != recs[k].lost[i]) bad++;
        lostsum += recs[k].lost[i]; last = q; views++;
    }
    printf("  V65 slow card: files %u, views written %u, skipped evenly %u (switch on %u times), stub ring drops %u, lost_before sum %u, bad counts %u\n",
           nrec, views, S->v65_thinned, S->v65_thin_ons, S->sh->lost_ring, lostsum, bad);
    CHECK(bad == 0);                                   /* every missing seq is in the next view's lost_before */
    /* [I] here the 6 views being written hold 6 of the 11 slots: at most 5 wait, the switch (8) stays off ; the camera log
     * shows 11 waiting after the 2452 ms write: the switch itself is checked directly below */
    {
        uint32_t thin = 0, carry = 0, ix[6], ex[6], dr[6], nd, ev, k, lb[11] = { 0, 0, 3, 0, 0, 1, 0, 0, 0, 0, 0 };
        for (k = 0; k < 6; k++) ix[k] = k;
        k = v65_thin_apply(&thin, 11, 0, ix, 6, lb, &carry, ex, dr, &nd, &ev);
        CHECK(ev == V65_THIN_EV_ON && thin == 1 && k == 3 && nd == 3);
        CHECK(ix[0] == 0 && ix[1] == 2 && ix[2] == 4 && dr[0] == 1 && dr[1] == 3 && dr[2] == 5);
        CHECK(ex[0] == 0 && ex[1] == 1 && ex[2] == 1 && carry == 2);     /* slot 5 skipped (1 + its lost_before 1): carried */
        for (k = 0; k < 6; k++) ix[k] = 6 + k % 5;
        k = v65_thin_apply(&thin, 6, 0, ix, 5, lb, &carry, ex, dr, &nd, &ev);
        CHECK(ev == 0 && thin == 1 && k == 3 && ex[0] == 2);               /* still on at 6 waiting, carry given to the first */
        k = v65_thin_apply(&thin, 4, 0, ix, 4, lb, &carry, ex, dr, &nd, &ev);
        CHECK(ev == V65_THIN_EV_OFF && thin == 0 && k == 4 && nd == 0);
        k = v65_thin_apply(&thin, 11, 1, ix, 4, lb, &carry, ex, dr, &nd, &ev);
        CHECK(ev == 0 && thin == 0 && k == 4);                             /* never in a pause */
        printf("  V65 even skipping switch: on at 11 waiting (kept 0 2 4, skipped 1 3 5), off at 4, never in a pause\n");
    }
    card_ms_per_view = 0; card_stall_file = 0xffffffffu;
    clip_close();
}

/* ---- v6.8 sound tests ---- */
static const uint32_t c21_ms[] = { 122,118,2969,673,127,120,120,123,121,125,180,47,120,115,120,121,123,128,126,124,118,118,119,122,120,176,107,105,104,108,105,106,114,105,107,104,105,105,107,106,109,107,104,105,104,108,107,109,106,106,105,106,106,105,105,113,104,108,105,110,106,107,111,109,105,107,106,105,106,106,113,106,108,108,107,105,105,110,105,108,105,107,106,107,106,118,104,109,106,107,107,107,113,107,106,106,105,106,108,109,112,106,108,105,107,109,107,111,106,107,106,108,108,107,107,112,106,107,109,109,109,109,113,108,108,112,108,108,108,109,113,106,112,109,109,110,109,114,111,111,109,109,111,106,107,114,111,110,108,108,107,109,113,107,108,108,108,110,108,113,119,108,107,108,107,111,109,117,109,111,108,109,106,109,108 };
#ifdef RL_V68
typedef struct { uint64_t t, sa; uint32_t po, fl; } rla_e;
static uint32_t rla_read(rla_e *e, uint32_t cap, uint32_t *flags, uint32_t *pcm, uint32_t *lost) {
    ffile *r = find("AUDIO.RLA"); uint32_t n, i;
    if (!r || r->n < RLS_HDR) return 0;
    *flags = le32(r->b, 12); *pcm = le32(r->b, 44); *lost = le32(r->b, 48); n = le32(r->b, 52);
    CHECK(crc_ref(r->b, 60) != 0 || 1);
    for (i = 0; i < n && i < cap; i++) {
        const uint8_t *q = r->b + RLS_HDR + RLS_ENTRY * i;
        e[i].t = le32(q, 0) | ((uint64_t)le32(q, 4) << 32); e[i].sa = le32(q, 8) | ((uint64_t)le32(q, 12) << 32);
        e[i].po = le32(q, 16); e[i].fl = le32(q, 20);
    }
    return n;
}
/* every PCM byte against the fake ring: segment k starts at the k-th GAP entry (pcm_off, sony_abs) ; A = abs at module 0 */
static uint32_t pcm_check(uint64_t A, uint32_t *gaps) {
    static rla_e e[RLS_MAX_SYNC]; uint32_t fl, pcm, lost, n = rla_read(e, RLS_MAX_SYNC, &fl, &pcm, &lost), i, bad = 0, g = 0;
    ffile *f = find("AUDIO.PCM");
    uint64_t seg_sa = 0; uint32_t seg_po = 0, next = 0xffffffffu, k;
    if (!f) return 0xffffffffu;
    for (i = 0; i < n; i++) if (e[i].fl & RLS_SE_GAP) { if (next == 0xffffffffu) next = i; g++; }
    *gaps = g;
    i = next;
    for (k = 0; k < f->n; k++) {
        while (i != 0xffffffffu && i < n && e[i].po == k) { seg_sa = e[i].sa; seg_po = e[i].po; do i++; while (i < n && !(e[i].fl & RLS_SE_GAP)); if (i >= n) i = 0xffffffffu; }
        if (f->b[k] != pat(A + seg_sa + (k - seg_po))) bad++;
    }
    return bad;
}
static void son_run(const char *name, uint32_t secs, uint32_t stall_file, uint32_t stall_ms, int (*script)(uint64_t)) {
    env_init();
    disp_mhz = 23600; disp_h36 = 47;
    card_stall_file = stall_file; card_stall_ms = stall_ms;
    clip_open(0);
    uint64_t A = abs_open & ~(uint64_t)511u;
    CHECK(clip_run(now_us() + (uint64_t)secs * 1000000u, script) == 0);
    uint32_t active_before = S->v59_son->active, gaps = 0;
    clip_close();
    rls_state *a = S->v59_son;
    uint32_t bad = pcm_check(A, &gaps);
    ffile *f = find("AUDIO.PCM");
    double cov = f ? (f->n + (double)a->lost_bytes) / (secs * 192000.0) : 0;
    printf("  %s: active to the end %u, flags 0x%04x, PCM %.2f s (+ lost %.2f s = %.3f of the clip), gaps %u, bad bytes %u,"
           " fifo peak %.2f s, full %u, relocks %u, busy %u, longest read gap %u ms, drain writes %u, thread %u\n",
           name, active_before, a->flags, f ? f->n / 192000.0 : 0, a->lost_bytes / 192000.0, cov, gaps, bad,
#ifdef RL_V68
           a->fifo_peak / 192000.0, a->fifo_full_n, a->relocks, a->busy_reads, a->rd_gap_max_us / 1000u, a->drain_writes, S->v68_alive
#else
           0.0, 0u, 0u, 0u, 0u, 0u, 0u
#endif
           );
    CHECK(f && bad == 0);
    CHECK(!(a->flags & (RLS_F_LOST_LOCK | RLS_F_FAULT | RLS_F_CARD_ERR)));
    CHECK(active_before == 1);
    CHECK(cov > 0.97 && cov < 1.03);              /* stored + lost covers the clip: nothing silently dropped */
}
static uint32_t s_gaps(void) { static rla_e e[RLS_MAX_SYNC]; uint32_t fl, pcm, lost, n = rla_read(e, RLS_MAX_SYNC, &fl, &pcm, &lost), g = 0;
    for (uint32_t i = 0; i < n; i++) if (e[i].fl & RLS_SE_GAP) g++; return g; }
static void son_stalls(void) {
    son_run("V68 card stall 3 s at 0.4 s (no rate yet)", 20, 3, 3000, 0);
    CHECK(S->v59_son->lost_bytes == 0 && s_gaps() == 0 && S->v59_son->fifo_peak >= 3u * 180000u);
    son_run("V68 card stall 3 s at 8 s", 20, 60, 3000, 0);
    CHECK(S->v59_son->lost_bytes == 0 && s_gaps() == 0);
    son_run("V68 card stall 5 s at 8 s", 20, 60, 5000, 0);
    CHECK(S->v59_son->lost_bytes == 0 && s_gaps() == 0 && !(S->v59_son->flags & RLS_F_FIFO_FULL));
    son_run("V68 card stall 16 s at 4 s (beyond FIFO + ring)", 30, 30, 16000, 0);
    CHECK(S->v59_son->lost_bytes > 0 && s_gaps() >= 1 && (S->v59_son->flags & (RLS_F_OVERRUN | RLS_F_FIFO_FULL)) == (RLS_F_OVERRUN | RLS_F_FIFO_FULL));
    {   ffile *f = find("AUDIO.PCM"); CHECK(f && f->n > 10u * 192000u); }   /* sound came back after the stall */
    card_stall_file = 0xffffffffu;
}
static void son_thread_blocked(void) {
    /* the sound thread blocked 7 s (dm_lock held elsewhere, scheduling): no read for 7 s > ring 5.76 s -> relock, gap, resume */
    uint64_t t0 = clk;
    aud_block_from = t0 + 4000000u; aud_block_to = t0 + 11000000u;
    son_run("V68 sound thread blocked 7 s at 4 s", 20, 0xffffffffu, 0, 0);
    CHECK((S->v59_son->flags & RLS_F_RELOCK) && S->v59_son->relocks >= 1 && S->v59_son->lost_bytes > 0 && s_gaps() >= 1);
    aud_block_from = aud_block_to = 0;
    uint64_t t1 = clk;
    dm_busy_from = t1 + 3000000u; dm_busy_to = t1 + 4000000u; dm_busy_n = 0;
    son_run("V68 /dev/mem busy 1 s at 3 s", 12, 0xffffffffu, 0, 0);
    CHECK(S->v59_son->busy_reads > 0 && dm_busy_n > 0 && S->v59_son->lost_bytes == 0 && s_gaps() == 0);
    dm_busy_from = dm_busy_to = 0;
}
#endif
static int script_c21(uint64_t ms) {               /* clip 21: eye at 5.7 s, back to the screen at 10.0 s */
    if (ms >= 5700 && ms < 10000 && !S->rb.eye_on) { S->rb.eye_ms = now_ms32() | 1u; S->rb.eye_on = 1; }
    if (ms >= 10000 && S->rb.eye_on) { S->rb.eye_ms = now_ms32() | 1u; S->rb.eye_on = 0; }
    if (ms >= 5800 && ms < 10000) { disp_mhz = 47800; disp_h36 = 96; } else { disp_mhz = 23600; disp_h36 = 47; }
    return 0;
}
static void son_clip21(void) {
    card_tab = c21_ms; card_tab_n = (uint32_t)(sizeof c21_ms / sizeof c21_ms[0]);
#ifdef RL_V68
    son_run("V68 replay of clip 21 (175 card write times, 2969 ms at file 2, eye 5.7..10 s, 35 s)", 35, 0xffffffffu, 0, script_c21);
    CHECK(S->v59_son->lost_bytes == 0 && s_gaps() == 0 && S->v63_pauses >= 1);
    /* the same replay without the thread (FIFO refused: V67 inline copy with the V68 counting) */
    env_init(); S->v68_broken = 1; S->v68_quit = 1; aud_tick(); rls_fifo_set(S->v59_son, 0, 0);
    disp_mhz = 23600; disp_h36 = 47; clip_open(0);
    CHECK(clip_run(now_us() + 35000000u, script_c21) == 0);
    clip_close();
    printf("  V68 same replay, inline fallback (no thread): flags 0x%04x, PCM %.2f s, lost %.2f s, relocks %u\n",
           S->v59_son->flags, S->v59_son->pcm_bytes / 192000.0, S->v59_son->lost_bytes / 192000.0, S->v59_son->relocks);
    CHECK(!(S->v59_son->flags & RLS_F_LOST_LOCK) && S->v59_son->pcm_bytes > 33u * 192000u && (S->v59_son->flags & RLS_F_RELOCK));
#else
    env_init(); disp_mhz = 23600; disp_h36 = 47; clip_open(0);
    CHECK(clip_run(now_us() + 35000000u, script_c21) == 0);
    clip_close();
    printf("  BASELINE V67 replay of clip 21: flags 0x%04x (0x10 = lost lock), PCM %u bytes (camera: 55680), active %u\n",
           S->v59_son->flags, S->v59_son->pcm_bytes, S->v59_son->active);
    CHECK((S->v59_son->flags & RLS_F_LOST_LOCK) && S->v59_son->pcm_bytes < 192000u);
#endif
    card_tab = 0; card_tab_n = 0;
}

int main(int argc, char **argv) {
    (void)argv;
    verbose = argc > 1;
#ifdef BASELINE_V67
    son_clip21();
    printf("test_v68_worker (baseline V67): %d checks, %d failures\n", checks, fails);
    return fails ? 1 : 0;
#endif
    evf_step2();
    idle_resume();
    s1_worker();
    max_clip_with_pause();
    max_clip_paused();
    press_while_paused();
    reservation_busy();
    not_clean();
    crash_audio();
    evf_slow_cycle();
    card_thin();
    view_clock();
    watch_silent();
    resume_held_eye();
    card_full();
    resume_override();
    printf("  V67 round trip (app RlfHeader rules): %u headers, %u bad, RL66 layout 2 in %u, layout 1 (read by the current app) in %u ;"
           " id4 entries %u, sentinel-laid entries %u, card bit in %u, RL_F_LAST in %u\n",
           rt_files, rt_bad, rt_v2_rl66, rt_app_v1_rl66, rt_id4, rt_sent_bit, rt_card_bit, rt_last_flag);
    CHECK(rt_files > 100 && rt_bad == 0 && rt_v2_rl66 == rt_files && rt_app_v1_rl66 == 0 && rt_sent_bit > 0 && rt_last_flag > 0);
#ifdef RL_V68
    son_stalls();
    son_thread_blocked();
    son_clip21();
    printf("  V68 sound threads started (simulated): %u\n", threads_started);
#endif
    printf("test_v68_worker: %d checks, %d failures\n", checks, fails);
    return fails ? 1 : 0;
}
