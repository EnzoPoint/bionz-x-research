/* RawLive: block shared between the av-cam stub (rl_stub.c, runs inside av-cam at every
 * CamPig0 AIF channel start) and the Linux side of the mod (rl_mod.c, im.elf).
 * PROTOTYPE, NEVER RUN ON A CAMERA (06/12/2026). ILCE-6400 FW 2.00 (av-cam 90d515cf) only.
 *
 * The stub page is one 4 KiB page of Linux memory owned by the mod (mlock), code at +0,
 * this block at +RL_SH_OFF. av-cam reaches it through the kernel linear map (VA = PA + 0x60000000).
 * Ownership of a ring slot: the stub moves FREE -> ARMED -> FILLED, Linux moves FILLED -> WRITING -> FREE.
 * Every word has one writer at a time; both sides use dmb around state changes.
 */
#ifndef RL_SHARED_H
#define RL_SHARED_H
#include <stdint.h>

#define RL_SH_OFF        0xC80u   /* v4: pipeline stub > 3 KiB ; entry .S and rl_stub.ld follow */
#define RL_SH_MAGIC      0x48534c52u   /* "RLSH" */
#define RL_SH_VERSION    4u
#if defined(RL_V53B)
#define RL_MAX_SLOTS     11u   /* v5.3b: two slots less (12 words) for the mode B fields (block <= 896 bytes) ; V52 used 10 */
#elif defined(RL_V50)
#define RL_MAX_SLOTS     13u   /* v5.0: one slot less (6 words) for the per-view stub latch (block <= 896 bytes) */
#elif defined(RL_V48)
#define RL_MAX_SLOTS     14u   /* v4.8: 6 slot arrays x 2 words freed for the v4.8 fields (block <= 896 bytes) */
#else
#define RL_MAX_SLOTS     16u
#endif
#define RL_NSAVE         24u

enum { RL_SLOT_FREE = 0, RL_SLOT_ARMED, RL_SLOT_FILLED, RL_SLOT_WRITING };
/* slot flags (v3.1), also in the file header entry: stub bits 0, 1, 4 ; Linux bits 2, 3, 5 */
#define RL_SF_ENDFLAG   0x01u   /* AIF +0x000 bit 0x1000 seen */
#define RL_SF_IDLE      0x02u   /* W0 idle (+0x380 bit 0, +0x384 bit 31 at 0) after the start, normal path */
#define RL_SF_TAIL      0x04u   /* sentinel of the last line overwritten (>= 3/4 of its words) */
#define RL_SF_HEAD      0x08u   /* sentinel of the first 64 bytes overwritten (>= 3/4) */
#define RL_SF_FORCED    0x10u   /* taken after Sony's stop request (V46) */
#define RL_SF_STUCK     0x20u   /* W0 still running at disarm: written as it was (stage 2 only) */
/* v4.2 (real C0006: line 0 head and the last line stayed sentinel): proof now in the middle of the frame.
 * RL_SF_TAIL means "a middle zone overwritten" (line lines/2 or lines - 34), the last line is information. */
#define RL_SF_LAST      0x40u   /* last line (lines - 1) overwritten: all lines useful, else lines - 1 */
#define RL_SF_OVER      0x80u   /* spare line after the frame overwritten: W0 wrote one line more */
enum { RL_ST_IDLE = 0, RL_ST_RUNNING, RL_ST_CLEANED, RL_ST_FORCED };

/* Registers the stub writes (Sony's own raw frame, V39 §4, emulator trace v39/movie lines 97939..98915),
 * offsets from CamPig0 (0xF3000000). Their values before the first armed frame are saved and put back at
 * disarm. Version 3: input block (0x100 .. 0x1E0, 0x884, 0x11200 .. 0x1120C), 0x1C0 and 0x1040C added,
 * written by the stub in the prepare frame as Sony does every frame. 0x11200 .. 0x1120C sit in page
 * 0xF3011: given back by the stub only (force_restore from Linux skips them, Sony rewrites them per frame). */
#ifdef RL_V49
/* v4.9: set / clear pairs (0x100 / 0x104, 0x118 / 0x11C, 0x178 / 0x17C): the clear registers are no longer saved
 * nor written back with a saved value (that cleared every bit set in the state read). At restore only the bits the
 * stub touches are cleared again: 0x17C = 0x38 & ~saved178, 0x11C = 0x38 & ~saved118, 0x104 = 0x1D5 & ~saved100. */
#define RL_SAVE_LIST { 0x10504u, 0x10600u, 0x178u, 0x118u, \
                       0x10404u, 0x1000Cu, 0x10400u, 0x10414u, \
                       0x10420u, 0x10424u, 0x10428u, 0x1042Cu, 0x10430u, 0x10434u, 0x1040Cu, \
                       0x100u, 0x1C0u, 0x884u, 0x120u, 0x128u, 0x1C4u, 0x1C8u, \
                       0x1D4u, 0x1D8u, 0x1DCu, 0x1E0u, \
                       0x11200u, 0x11204u, 0x11208u, 0x1120Cu, 0x478u, 0xC68u }
#define RL_SAVE_PIG_N    32u
#define RL_SAVE_I178     2u
#define RL_SAVE_I118     3u
#define RL_SAVE_I100     15u
#define RL_SAVE_I478     30u
#define RL_SAVE_IC68     31u
#define RL_V49_W1_SKIP_MAX 5u   /* id4 skipped in a row per view at most (prepare, start, busy, take) */
#elif defined(RL_V47)
/* v4.7: + CamPig0 0x478 (input stream to W1 bit 16 / to W0 bit 0) and 0xC68, written by Sony only in a raw
 * frame (ETUDE-W0-FIRMWARE.md): saved, given back at every W0 end and at cleanup. Last two entries. */
#define RL_SAVE_LIST { 0x10504u, 0x10600u, 0x11Cu, 0x17Cu, 0x178u, 0x118u, \
                       0x10404u, 0x1000Cu, 0x10400u, 0x10414u, \
                       0x10420u, 0x10424u, 0x10428u, 0x1042Cu, 0x10430u, 0x10434u, 0x1040Cu, \
                       0x100u, 0x104u, 0x1C0u, 0x884u, 0x120u, 0x128u, 0x1C4u, 0x1C8u, \
                       0x1D4u, 0x1D8u, 0x1DCu, 0x1E0u, \
                       0x11200u, 0x11204u, 0x11208u, 0x1120Cu, 0x478u, 0xC68u }
#define RL_SAVE_PIG_N    35u
#define RL_SAVE_I478     33u
#define RL_SAVE_IC68     34u
#else
#define RL_SAVE_LIST { 0x10504u, 0x10600u, 0x11Cu, 0x17Cu, 0x178u, 0x118u, \
                       0x10404u, 0x1000Cu, 0x10400u, 0x10414u, \
                       0x10420u, 0x10424u, 0x10428u, 0x1042Cu, 0x10430u, 0x10434u, 0x1040Cu, \
                       0x100u, 0x104u, 0x1C0u, 0x884u, 0x120u, 0x128u, 0x1C4u, 0x1C8u, \
                       0x1D4u, 0x1D8u, 0x1DCu, 0x1E0u, \
                       0x11200u, 0x11204u, 0x11208u, 0x1120Cu }
#define RL_SAVE_PIG_N    33u
#endif
/* AIF W0 registers saved too (offsets from AIF 0xF3002000): full geometry (v3). +0x380 last, written back
 * with bit 0 (start) cleared, and only once W0 is confirmed idle (+0x380 bit 0 and +0x384 bit 31 both 0, V46). */
#define RL_SAVE_AIF_LIST { 0x38Cu, 0x3A4u, 0x3A0u, 0x3A8u, 0x3ACu, 0x3B0u, 0x3B4u, 0x3B8u, 0x3BCu, \
                           0x3C0u, 0x3C4u, 0x3D0u, 0x3D4u, 0x3D8u, 0x3DCu, 0x380u }
#define RL_SAVE_AIF_N    16u
/* Output of W0 (v3). Type 0 = raw 16 bits, RDC bypassed (0x1000C = 0), 2 bytes per point: what RAW1 used
 * on the real camera with success. Type 2 = cRAW2 through the RDC (0x1000C = 1), 1 byte per point. */
#define RL_TYPE_RAW16    0u
#define RL_TYPE_CRAW2    2u
#define RL_LB_MAX_T0     4032u
#define RL_LB_MAX_T2     2016u
/* Two-phase frame (v3), as Sony: prepare everything in frame N (before the latch 0x038 of frame N+1),
 * start W0 only at the id4 hook of frame N+1, i.e. right after the latch, where Sony starts W0. */
enum { RL_PH_IDLE = 0, RL_PH_PREPARED = 1, RL_PH_STARTED = 2 };
/* Stub self-disarm reasons (guard_trip). */
enum { RL_TRIP_NONE = 0, RL_TRIP_BUSY = 1, RL_TRIP_BOUNDS = 2, RL_TRIP_HEARTBEAT = 3, RL_TRIP_MAXSEQ = 4,
       RL_TRIP_FIRST_BUSY = 5, RL_TRIP_MAXARMED = 6
#ifdef RL_V48
       , RL_TRIP_ROUTE = 7   /* v4.8: saved 0x478 / 0xC68 not Sony's normal 0x00010100 / 0x00010001: never armed */
#endif
#ifdef RL_V49
       , RL_TRIP_START = 8   /* v4.9: W0 changed between prepare and start: cleanup at once */
#endif
       };

typedef struct {
    uint32_t magic, version;
    /* ---- parameters, written by Linux before arm = 1, never by the stub ---- */
    uint32_t pig;            /* av-cam VA of CamPig0 registers (0xF3000000, identity in av-cam) */
    uint32_t aif;            /* av-cam VA of the CamPig0 AIF (0xF3002000) */
    uint32_t orig_cont;      /* 0x639afc2d: original F2 after its first 8 bytes (Thumb) */
    uint32_t orig_r3;        /* value the 4 replayed instructions leave in r3 (GOT base) */
    uint32_t orig_r2;        /* value they leave in r2 (literal 0x8ed8) ; r1 = 12 */
    uint32_t target_id;      /* 4 = CamPig0 W1 (V24) */
    uint32_t line_bytes;     /* +0x3A4: bytes per line, 1984 for cRAW2 blocks of 32 points */
    uint32_t lines;          /* +0x3AC + 1 */
    uint32_t rdc_blocks;     /* 0x10414 = line_bytes * lines / 32 - 1 */
    uint32_t clk_val;        /* 0 = 0x1C0 untouched (Sony's raw frame, V39) ; else written each frame (V24 0x7FBC) */
    uint32_t curve[4];       /* 0x10420..0x1042C */
    uint32_t rdc_430, rdc_434;
    uint32_t stop_w1_path;   /* 1: also switch the W1 path (bit 0x10) off, as V24 m3 ; 0 = Sony's recipe (V39) */
    uint32_t step;           /* take one frame every step target starts (2: 47.95 -> 23.976, 59.94 -> 29.97) */
    uint32_t busy_trip;      /* W0 still busy this many starts in a row: the stub disarms itself (0 = never) */
    uint32_t nslots;
    uint32_t slot_pa[RL_MAX_SLOTS];
    /* ---- control, written by Linux ---- */
    volatile uint32_t arm;   /* 1: take a frame at each target start ; 0: clean up and pass through */
    /* ---- status, written by the stub ---- */
    volatile uint32_t state;
    volatile uint32_t calls, calls_target, frames_armed, frames_done;
    volatile uint32_t lost_ring;   /* no FREE slot at frame start: frame not taken (card too slow) */
    volatile uint32_t lost_busy;   /* W0 still busy at the next frame start: not re-armed */
    volatile uint32_t lost_nodone; /* W0 idle but no end flag: slot given back as FREE */
    volatile uint32_t cur_slot;    /* slot W0 targets now, 0xFFFFFFFF none */
    volatile uint32_t seq;         /* frame number of the next armed frame (counts target starts) */
    volatile uint32_t slot_state[RL_MAX_SLOTS];
    volatile uint32_t slot_seq[RL_MAX_SLOTS];
    volatile uint32_t slot_lost_before[RL_MAX_SLOTS];
    volatile uint32_t lost_pending;  /* frames not taken since the last taken one */
    volatile uint32_t saved_valid;
    uint32_t saved_pig[RL_SAVE_PIG_N];
    uint32_t saved_aif[RL_SAVE_AIF_N];
    volatile uint32_t clean_wait;    /* frames waited for W0 at disarm */
    volatile uint32_t last_aif_st;
    volatile uint32_t next_hint;     /* slot searched first at the next frame */
    volatile uint32_t div;           /* 0 .. step-1: frame taken when 0 */
    volatile uint32_t skipped;       /* frames skipped on purpose by the divider (not lost) */
    volatile uint32_t busy_run;      /* consecutive starts with W0 still busy */
    volatile uint32_t w0_stuck;      /* disarm found W0 still running after 3 frames: reboot needed (R3 G5) */
    volatile uint32_t guard_trip;    /* != 0: the stub disarmed itself, reason RL_TRIP_* */
    /* ---- version 2 (06/12, RELECTURE B3 to B8) ---- */
    uint32_t ring_lo, ring_hi;       /* PA bounds of the ring: every slot + one frame must stay inside (checked per frame) */
    uint32_t max_armed;              /* stage 2: arm this many frames, then disarm alone (0 = no limit) */
    uint32_t max_seq;                /* clip length in target starts: disarm alone past it (0 = no limit) */
    volatile uint32_t hb;            /* heartbeat, bumped by Linux every 50 ms */
    uint32_t hb_limit;               /* target starts without a heartbeat change before self-disarm (0 = off) */
    volatile uint32_t hb_seen, hb_age;
    volatile uint32_t clk_was_on;    /* CamPig0 +0x008 bit 3 before the first armed frame: given back */
    volatile uint32_t stop_phase;    /* V46 stop: 0 none, 1 stop requested (bit 30 written) */
    volatile uint32_t last_aif_run;  /* last +0x384 read */
    volatile uint32_t first_busy;    /* first armed frame refused: W0 not at rest */
    volatile uint32_t stop_tries;    /* frames waited after the stop request */
    /* ---- version 3 (06/12, W0 never started on the camera: two phases, type 0) ---- */
    uint32_t raw_type;               /* RL_TYPE_RAW16 (stage 2 default) or RL_TYPE_CRAW2 */
    volatile uint32_t phase;         /* RL_PH_* */
    volatile uint32_t prep_pa;       /* slot address written to +0x3A0 in the prepare frame */
    volatile uint32_t frames_prepared;
    volatile uint32_t start_refused; /* start frame found +0x3A0 / +0x3A4 changed: never started */
    /* ---- version 3.1 (06/12, real camera: armed 1, done 0, aif_st 0: Sony's IRQ 36 handler acks every AIF
     * end, so the end flag 0x1000 is likely gone before the stub reads it). A started slot found with W0 idle
     * is handed to Linux as FILLED with its flags ; Linux proves the end by a sentinel written in the slot. */
    volatile uint32_t slot_flag[RL_MAX_SLOTS];   /* RL_SF_* */
    volatile uint32_t slot_a390[RL_MAX_SLOTS];   /* AIF +0x390 (current address, unproven) when taken */
    /* ---- version 4 (06/12, one view at every id4: pipeline on two staggered frames) ---- */
    uint32_t pipeline;               /* 1: the next view is prepared at the first hook call (any channel id)
                                      * that finds W0 ended (AIF +0x000 bit 0x1000, +0x380 bit 0 and +0x384
                                      * bit 31 at 0), so every id4 can start one ; step 1 allowed */
    volatile uint32_t prep_poll;     /* views prepared on a non-target call, after the end of W0 */
    volatile uint32_t prep_late;     /* views prepared at an id4 (end not seen before it): next id4 starts */
    volatile uint32_t miss_prep;     /* id4 with nothing prepared: frame skipped, counted, synchro kept */
    volatile uint32_t in_frame;      /* reentrancy guard of rl_frame */
    volatile uint32_t reent;         /* calls that found rl_frame already running */
    volatile uint32_t run_seen;      /* +0x384 bit 31 seen set since the last start */
    volatile uint32_t polls;         /* non-target calls since the last start */
    uint32_t h_plus;                 /* 0 or 1 added to +0x3AC (lines - 1). Real camera v3.1 type 0: 1133 lines
                                      * written with lines - 1 ; each slot keeps one spare line for it */
    /* ---- v4.4 H stub only (RL_INH): input block 0x11204 / 0x11208 / 0x1120C height, as Sony (V39 §2.3 and
     * §2.5: height = W0 lines, 2008 x 804 -> 0x032407D8, 2008 x 1134 -> 0x046E07D8). Must equal lines. The
     * default stub never reads it. */
    uint32_t in_h;
#ifdef RL_SERIE
    /* ---- v4.5 SERIE stub only: RDC fixes (v4.4 X) as a runtime flag, 0 or 1, written by Linux before arm = 1,
     * checked by the stub (bounds_ok and every prepare). 1 only for type 2 tries. */
    uint32_t rdcfix;
#endif
#ifdef RL_V47
    /* ---- v4.7: read back by the stub right after its writes at the last start (logging only) */
    volatile uint32_t rb478, rbC68, p038_start, v47_starts;
#endif
#ifdef RL_V48
    /* ---- v4.8: route only at start (mode 2) or start + relance while W0 runs (mode 6), checked at arm */
    uint32_t v48_mode;
    volatile uint32_t p478_pre, pC68_pre;            /* read just before our write at the last start */
    volatile uint32_t p478_take, pC68_take, p038_take, take_done;   /* first hook call after the start */
    volatile uint32_t relances;                      /* rewrites by the relance (values found changed) */
#endif
#ifdef RL_V49
    /* ---- v4.9: W1 breathing, end flag ack */
    uint32_t w1_pass;                /* id4 left to Sony after each take (2 or 3, checked at arm) */
    volatile uint32_t pass_left;     /* pass-through id4 still due before the next prepare */
    volatile uint32_t w1_skip;       /* id4 skipped in a row now (returned 1) */
    volatile uint32_t w1_skip_max;   /* worst run of skipped id4 */
    volatile uint32_t w1_passed;     /* pass-through id4 while running (stub wrote nothing, returned 0) */
    volatile uint32_t end_seen;      /* 0 or 1: end flag 0x1000 acked by the hook for the running view */
    volatile uint32_t end_acks;      /* end flags acked by the hook */
#endif
#ifdef RL_V50
    /* ---- v5.0: read-only latch of the last view end (logging only, never read back by the stub) */
    volatile uint32_t v50_hk_run;    /* AIF +0x000 read by the hook when it acks the end flag of the running view */
    volatile uint32_t v50_seq;       /* seq of the view the latch below belongs to */
    volatile uint32_t v50_st_take;   /* AIF +0x000 read by take_previous, before its ack */
    volatile uint32_t v50_st_hook;   /* v50_hk_run of that view (0: the hook did not ack its end) */
    volatile uint32_t v50_p10404;    /* CamPig0 +0x10404 read by take_previous, before it writes 1 */
    volatile uint32_t v50_p10400;    /* CamPig0 +0x10400 read by take_previous */
#endif
#ifdef RL_V53B
    /* ---- v5.3b: mode B "double take" (ETUDE-478, CONCEPTION-24P 5.4): route 0x478 = 0x10101, a value Sony NEVER
     * writes (bit 0 to W0 and bit 16 to W1 from the same sensor frame), 0xC68 left at Sony's 0x10001, W1 never skipped.
     * Mode 0 = the V52 recipe exactly (W1 skipped around each view, route 0x101 / 0x10000), used as fallback. */
    uint32_t v53_mode;               /* 1 mode B, 0 V52 recipe ; Linux changes it only with state != RUNNING */
    volatile uint32_t v53_w1b;       /* id4 calls that found W1 running (AIF +0x404 bit 31), armed or not */
    volatile uint32_t v53_w1_ends;   /* rising edges of the W1 end flag (AIF +0x000 bit 0x10000) seen by hook calls */
    volatile uint32_t v53_cur;       /* running view: bits 8..15 W1-running id4, bits 16..30 W1 end edges, bit 31 last flag */
    volatile uint32_t v53_view;      /* latched at the take: v53_cur bits 8..30, bit 0 W1 idle at the take id4 */
    volatile uint32_t v53_p478_end;  /* 0x478 read at the take, before the route is given back */
    volatile uint32_t v53_pC68_end;  /* 0xC68 read at the take */
#endif
#ifdef RL_V55
    /* ---- v5.5: one view per id4 in mode B (pipeline): take + prepare on the first hook call of another channel that finds
     * W0 ended (end flag), so the next id4 starts the next view ; off = V53B cycle (take + prepare at the id4, 2 id4 per view) */
    volatile uint32_t v55_pipe;      /* Linux, any time: 1 pipeline on (mode B only), 0 off */
    volatile uint32_t v55_ptake;     /* views taken by such a call */
    volatile uint32_t v55_pbusy;     /* calls of other channels that found W0 still running (view started, not ended) */
    volatile uint32_t v55_pnoend;    /* calls that found W0 idle without the end flag: nothing taken */
#endif
} rl_shared;

_Static_assert(sizeof(rl_shared) <= 4096u - RL_SH_OFF, "shared block must fit after the stub code");

/* av-cam side entry, C part (rl_stub.c). Returns 1 when the original start must be skipped. */
int rl_frame(uint32_t id, rl_shared *sh);

#endif
