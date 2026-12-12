/* RawLive (SMOD v2, ILCE-6400 FW 2.00, av-cam 90d515cf only): one RAW view at every frame of live
 * view or movie standby, written to the card without any copy. PROTOTYPE, NOT INSTALLED, NEVER RUN ON
 * A CAMERA (06/12/2026). Design: video-raw/V40-rawlive.md ; sequence: V24 ; write rules: V22, R2.
 *
 *   ON  : build check (ORIL header FNV + the 8 bytes and 2 literals of F2), ring check in
 *         a DMM unit of our own (mcmn_dmm_alloc 0x347, return code checked), stub page (Linux page, mlock, PA by /proc/self/pagemap), shared block,
 *         then the 8-byte patch of F2 = 0x639afc24 (start of an AIF channel), arm = 1, writer thread.
 *   av-cam, every frame (rl_stub.c): end of the previous W0 -> slot FILLED ; V24 sequence towards the
 *         next FREE slot ; Sony's W1 start skipped.
 *   writer: FILLED slots (lowest frame number first), 1 to 6 per file, one Fsys_WriteDirectFile per
 *         file: header zone (4 KiB header + zero padding to the card cluster) + frames (7 zones max).
 *   OFF : arm = 0 ; the stub waits W0, puts back every register it changed, lets W1 start ; F2 bytes
 *         restored ; remaining frames written ; nothing stays in av-cam.
 * Log: /tmp_bt/mods/rawlive.log
 *
 * Version 2 (06/12/2026, after RELECTURE.md, verdict PAS PRET, blockers B1 to B8):
 *   - every /dev/mem access goes through the SIGBUS guard of the real-camera probe (rl_guard.S), one page at
 *     a time, all of it in the writer thread (ON only checks and starts it) ; F2 checked through a read-only
 *     mapping first, alone, before anything else touches the camera (B2).
 *   - F2 patched through a CACHED mapping (no O_SYNC) whose VA has the I-cache colour of 0x639afc24
 *     (bits 15..12 = 0xF, imposed, refused otherwise), both words back to back, then cacheflush ; pose and
 *     removal proven by the stub's "calls" counter (B1).
 *   - stages in the submenu (B3, B8): 0 read only, 1 hook alone (2 s, no register), 2 one view, 3 clip of 10 s ;
 *     the hook is always removed by the thread itself, never left to the menu.
 *   - ON refused while a previous run is alive or the hook may still be in place (B4).
 *   - W0: "busy" = +0x380 bit 0 or +0x384 bit 31 ; Sony's stop recipe (V46) ; nothing written back under a
 *     live transfer ; +0x008 bit 3 and +0x380 given back (B5).
 *   - card: first error stops everything, card test included, no retry (B6).
 *   - stub page = MAP_SHARED page of a /tmp_bt file (outlives im.elf), heartbeat thread: the stub disarms
 *     itself if Linux stops beating (B7) ; DMM unit given back on every refusal.
 */
#include <stdint.h>
#ifdef RL_V66
/* v6.6 (V1, owner 06/12, viewfinder PRUDENT): no capture in the viewfinder (step-2 resume failed 2 of 2 on the camera, audit V64 #3) */
#define RD64_EVF_RESUME 0u
#endif
#include "rl_core.h"
#include "rl_shared.h"
#ifdef RL_V66
#include "rl_v66.h"
#endif
#ifdef RL_V57
#include "rb_core.h"
#ifdef RL_V62
#include "rd62.h"
#endif
#ifdef RL_V63
#include "rd63.h"
#endif
#ifdef RL_V64
#include "rd64.h"
#endif
#ifdef RL_V65
#include "rd65.h"
#include "rl_thin65.h"
#endif
#ifdef RL_V61
#include "rl_cfg61.h"
#endif
#endif
#ifdef RL_V59
#define RLS_MAX_SYNC 2048u
#include "rl_son.h"
#endif
#if defined(RL_V71K) || defined(RL_V71F)
#include "rl_v71.h"   /* v7.1: card mark, firmware fingerprint (pure helpers) */
#endif
#ifdef RL_V70C
#define V70C_UDIV64(a, b) rl_udiv64((a), (b))
#include "rl_v70c.h"   /* v7.0 carte: drive info at ON, per-clip card statistics (read-only) */
#endif

#ifndef RL_EMU
#define RL_EMU 0          /* emulator build: control file, zeroed padding, EMU flag in headers */
#endif
/* v4.4 variants (06/12, stage 3 failed twice: cRAW2 + reduced height, W0 never past line lines/2). One .mod per
 * variant, same stub blob, to isolate the variables in one session without rebuild:
 *   0 C2RED  cRAW2, height reduced (at most RED_LINES, less if the card asks): the failing v4.3 case
 *   1 C2FULL cRAW2, full 1134 lines, never reduced: the ring absorbs, the card catches up after the clip
 *   2 R16RED raw 16 bits (type 0, proven in stage 2), height reduced to at most RED_LINES
 *   3 R16FULL raw 16 bits, full 1134 lines, stage 3 pipeline: isolates the pipeline (v4) from the type */
#ifndef RL_VARIANT
#define RL_VARIANT 0
#endif
#define RL_V_FULL (RL_VARIANT == 1 || RL_VARIANT == 3)
#define RL_V_R16  (RL_VARIANT == 2 || RL_VARIANT == 3)
#define RED_LINES 768u      /* height of the failed v4.3 run (06/12 06:03, 23.81 Hz) */
#ifndef RL_ZERO_PAD
#define RL_ZERO_PAD RL_EMU /* zeroing 260 KiB of the padding area is a /dev/mem write: the owner's decision on a camera */
#endif

/* ---- syscalls (as RawBurst) ---------------------------------------------------- */
#define SYS_exit 1
#define SYS_read 3
#define SYS_write 4
#define SYS_open 5
#define SYS_close 6
#define SYS_unlink 10
#define SYS_lseek 19
#define SYS_munmap 91
#define SYS_ftruncate 93
#define SYS_clone 120
#define SYS_mprotect 125
#define SYS_mlock 150
#define SYS_prctl 172
#define SYS_rt_sigaction 174
#define SYS_rt_sigprocmask 175
#define SYS_nanosleep 162
#define SYS_mmap2 192
#define SYS_clock_gettime 263
#define SYS_cacheflush 0x0f0002
#define O_RDONLY 0
#define O_WRONLY 01
#define O_RDWR 02
#define O_CREAT 0100
#define O_APPEND 02000
#define O_SYNC 04010000
#define CLONE_FLAGS 0x00050f00u

static long sc3(long n, long a, long b, long c) {
    register long r0 __asm__("r0") = a, r1 __asm__("r1") = b, r2 __asm__("r2") = c;
    register long r7 __asm__("r7") = n;
    __asm__ volatile("svc #0" : "+r"(r0) : "r"(r1), "r"(r2), "r"(r7) : "memory");
    return r0;
}
static long sc6(long n, long a, long b, long c, long d, long e, long f) {
    register long r0 __asm__("r0") = a, r1 __asm__("r1") = b, r2 __asm__("r2") = c,
                  r3 __asm__("r3") = d, r4 __asm__("r4") = e, r5 __asm__("r5") = f;
    register long r7 __asm__("r7") = n;
    __asm__ volatile("svc #0" : "+r"(r0) : "r"(r1), "r"(r2), "r"(r3), "r"(r4), "r"(r5), "r"(r7) : "memory");
    return r0;
}
static int is_err(long v) { return v < 0 && v > -4096; }
static uint64_t now_us(void) {
    uint32_t ts[2] = { 0, 0 };
    sc3(SYS_clock_gettime, 1, (long)ts, 0);
    return (uint64_t)ts[0] * 1000000u + ts[1] / 1000u;
}
static void sleep_ms(uint32_t ms) {
    uint32_t ts[2] = { ms / 1000u, (ms % 1000u) * 1000000u };
    sc3(SYS_nanosleep, (long)ts, 0, 0);
}
#define DMB() __asm__ volatile("dmb" ::: "memory")
#define DSB() __asm__ volatile("dsb" ::: "memory")
static uint32_t rd16(const uint8_t *p) { return (uint32_t)p[0] | ((uint32_t)p[1] << 8); }
static uint32_t rd32(const uint8_t *p) { return rd16(p) | (rd16(p + 2) << 16); }

/* ---- addresses, ILCE-6400 2.00 only (av-cam 90d515cf, av-cam VA = PA + 0x60000000) ----------
 * Kept as page numbers + offsets: a whole PA in the 0x04xxxxxx range would be taken for a library
 * address and relocated by the SMOD v2 packer (same rule as AutoExpert, ax_mod.c:63). */
#define PG_ORIL         0x35c6u      /* av-cam ORIL header, PA 0x035C6000 */
#define ORIL_FNV_8257   0xd377db78u  /* FNV-1a of its first 0xD8 bytes, av-cam 90d515cf (V28) */
#define PG_F2           0x39afu      /* F2 = 0x639afc24, start of an AIF channel (r0 = id), leaf */
#define OFF_F2          0xc24u
#define F2_W0           0x210c4b08u  /* ldr r3,[pc,#32] ; movs r1,#12 */
#define F2_W1           0x447b4a08u  /* ldr r2,[pc,#32] ; add r3,pc */
#define F2_LIT0         0x00bf25b6u  /* literal at +0x24 (0x639afc48) */
#define F2_LIT1         0x00008ed8u  /* literal at +0x28 (0x639afc4c) */
#define F2_ADDPC        0x639afc2eu  /* value of pc read by "add r3,pc" at 0x639afc2a */
#define F2_CONT         0x639afc2du  /* continue after the 8 replaced bytes (Thumb) */
#define PATCH_W0        0xf000f8dfu  /* ldr.w pc, [pc, #0] */
#define KVA_OFF         0x60000000u  /* kernel linear map: av-cam VA = PA + 0x60000000 */
#define IO_PIG          0xf3000000u  /* CamPig0, identity-mapped in av-cam (literal 0xF3002000 at 0x63e2374c) */
#define IO_AIF          0xf3002000u
#define TARGET_ID       4u           /* CamPig0 W1 (V24) */
/* Ring: a DMM unit of our own, 0x347 (48 MiB, the unit C_RAWDATA_MON reserves for its raw frame, V27 /
 * V39), through Sony's wrapper mcmn_dmm_alloc (libInfraMediaCommon, as V35), freed at OFF (R3 G4).
 * Emulator build only: if that unit is refused, fall back to Sony's still RAW unit at 0x96000000
 * (24 MiB, V24), never read from /proc/udm/dmm_units ; the camera build refuses instead. */
#define DMM_UNIT_RAW    0x347u
#define RING_BASE_EMU   0x96000000u
#define RING_SIZE_EMU   0x01800000u
#define RING_MIN        0x01000000u
#define SLOT_STRIDE_ALIGN 0x1000u

#ifdef RL_V60
#define RL_RATE_MS      500u         /* v6.0: rate measured over 0.5 s (21..28 Hz and 45..50 Hz stay apart: 10 to 14 id4 vs 22 to 25) */
#define RL_STEP_MS      50u
#else
#define RL_RATE_MS      1000u
#define RL_STEP_MS      200u
#endif
/* ---- configuration (submenu, cfg at bss + 4) ------------------------------------------------ */
#ifdef RL_V60
/* v6.0 menu (owner, 06/12): Trigger, Geometry, Max clip, Affichage, Son ; the developer items (frames per file, card
 * cluster, Etape) are gone: grouping automatic (V56), cluster read from the card (fallback ALIGN_OF[0]), stage 3. The
 * three old indices point at unused bytes of cfg[8] (always 0). */
#ifdef RL_V61
/* v6.1: sixth item "Bip" (On | Off) at index 5 ; the unused developer indices move to bytes 6 and 7 (always 0) */
#ifdef RL_V69
/* v6.9: seventh item "Viseur" (Pause | Continu (essai)) at index 6 ; the unused card-cluster index moves to byte 7 (always 0) */
enum { CFG_TRIG = 0, CFG_GEOM = 1, CFG_MAXLEN = 2, CFG_DISP = 3, CFG_SON = 4, CFG_BIP = 5, CFG_VIS = 6, CFG_FPF = 7, CFG_ALIGN = 7, CFG_STAGE = 7, CFG_N = 8 };
#else
enum { CFG_TRIG = 0, CFG_GEOM = 1, CFG_MAXLEN = 2, CFG_DISP = 3, CFG_SON = 4, CFG_BIP = 5, CFG_FPF = 7, CFG_ALIGN = 6, CFG_STAGE = 7, CFG_N = 8 };
#endif
#else
enum { CFG_TRIG = 0, CFG_GEOM = 1, CFG_MAXLEN = 2, CFG_DISP = 3, CFG_SON = 4, CFG_FPF = 5, CFG_ALIGN = 6, CFG_STAGE = 7, CFG_N = 8 };
#endif
#else
enum { CFG_GEOM = 0, CFG_FPF, CFG_ALIGN, CFG_STAGE, CFG_N };
#ifdef RL_V57
enum { CFG_TRIG = 4, CFG_MAXLEN = 5 };   /* v5.7: trigger C1 | C2 | REC ; max clip 30 s | 2 min | until card */
#endif
#ifdef RL_V58
enum { CFG_DISP = 6 };                   /* v5.8: menu "Affichage": 0 REC Sony (default), 1 Off ; menu Trigger order REC | C1 | C2 */
#endif
#ifdef RL_V59
enum { CFG_SON = 7 };                    /* v5.9: menu "Son": 0 On (default), 1 Off */
#endif
#endif
/* 24p only (owner, 06/12). The real probe (owner's camera log, not in the repository) reads CamPig0 W1 at
 * 3992 bytes x 1122 lines (1996 x 1122) in movie standby AND while recording, the sensor at 60 i/s in
 * XAVC S HD 60p, IRQ 36 alone. At ON the sensor rate is measured: about 47.95 Hz (24p setting, mode 12)
 * -> one frame in two = 23.976 i/s ; any other rate (25p, 30p, 50p, 60p, 120p) -> refused with the message
 * "Video RAW : passe en 24p (Menu, Reglage enregistrement)". The mode 9 profile is gone.
 * CFG_GEOM : 0 2016 x 1134 (Sony's own raw frame in movie, V39), 1 1984 x 1122 (the 1996 x 1122 reading cut
 *            to 62 cRAW2 blocks of 32) ; the card test can still lower the height (slow card)
 * CFG_FPF  : frames per file 0 -> 6, 1 -> 3, 2 -> 1
 * CFG_ALIGN: file size multiple, used only if the card's cluster cannot be read (Fsys_GetFreeSpace):
 *            0 -> 256 KiB, 1 -> 128 KiB, 2 -> 32 KiB (V22) */
static const uint32_t GEOM_W[2] = { 2016u, 1984u };
static const uint32_t GEOM_LINES[2] = { 1134u, 1122u };
#define LINES_MAX       1134u
#define W_MAX           2016u
#define LB_MAX          4032u        /* type 0: 2 bytes per point (RAW1 measured 0xFC0) */
#define RATE24_LO       45000u       /* mHz window of the 24p reading (47.95 Hz nominal, 47.7 measured, E1896) */
#define RATE24_HI       50000u
#define RATE24F_LO      21000u       /* id4 per output frame in 24p on the real camera: 23.7 to 26.5 Hz measured 06/12 */
#define RATE24F_HI      28000u
static const uint8_t FPF_OF[3] = { 6u, 3u, 1u };
static const uint32_t ALIGN_OF[3] = { 256u << 10, 128u << 10, 32u << 10 };
#define ALIGN_MAX       (512u << 10) /* largest cluster the padding area covers */
#define CARD_RESERVE    (32u << 20)  /* stop when less than this would remain after the next file */
/* V49: a pause of the channel-4 starts is tolerated and counted (the emulator showed pauses that were not
 * caused by RawLive) ; stop only after 3 s without a start, or after 1 s without a start if IRQ 36 has
 * collapsed too (below a quarter of its rate before arming: live view really stopped). */
#define NOFRAME_US      3000000u
#define NOFRAME_IRQ_US  1000000u
#define GAP_US          200000u      /* a hole longer than this is counted as a pause */
#define CURVE0 0x0C8007D0u           /* V24 photo curve (raw2) ; TODO(camera): movie standby curve */
#define CURVE1 0x1FA41644u
#define CURVE2 0x1C200FA0u
#define CURVE3 0x2F2B2742u
#ifdef RL_V49
#define RL_V49_ON 1
#else
#define RL_V49_ON 0
#endif
#ifdef RL_V48
#define RL_V48_ON 1
#else
#define RL_V48_ON 0
#endif
#ifdef RL_V47
#define RL_V47_ON 1
#else
#define RL_V47_ON 0
#endif
#ifdef RL_V46
#define RL_V46_ON 1
#else
#define RL_V46_ON 0
#endif
/* Stages (submenu "Etape", cfg[3], default 0 on the camera build ; RELECTURE §7). */
enum { STAGE_READ = 0, STAGE_HOOK, STAGE_ONE, STAGE_CLIP };
#if defined(RL_V49)
#ifdef RL_V52
#ifdef RL_V53B
#ifdef RL_V55
#define CLIP_US         30000000u    /* v5.5: 30 s in all: mode B continuous, 3 retries after an abort, then V52 bursts */
#define V55_AVG_MIN_MHZ 18000u       /* id4 rate averaged over the last 2 s (4 windows) under 18 per s: abort */
#define V55_WIN_MIN_MHZ 12000u       /* a single 0.5 s window (or the 250 ms early check) under 12 per s: abort */
#define V55_NWIN        4u           /* windows in the sliding average (4 x 0.5 s) */
#define V55_FAIL_RUN    3u           /* view checks (end, W1 idle at take, W1 running, W1 end edges) failing 3 views in a row: abort */
#define V55_RETRY_MAX   3u           /* mode B armed again after an abort at most 3 times, then V52 bursts */
#define V55_REST_US     3000000u     /* stub disarmed (CLEANED) 3 s after an abort */
#define V55_STABLE_US   2000000u     /* pipeline (1 id4 per view) tried after 2 s of stable mode B */
#define V55_STABLE_MHZ  20000u       /* a window under 20 per s is not stable: pipeline off */
#define V55_PIPE_TRIES  3u           /* pipeline switched on at most 3 times per mode B run */
#define V55_GROUP_AT    3u           /* 3 views or more waiting: written together, one file */
#define V55_FPF_MAX     6u           /* at most 6 views per file (7 zones with the header) */
#ifdef RL_V56
/* v5.6 (V55 journal 091741): the pipeline worked (104 takes, 86 views at seq + 1, pnoend 0) but went off at each isolated
 * lost_busy (3 tries used by 13.7 s), and the full-height card rate (about 40 MB/s) cannot carry 24 views per s. */
#define V56_BUSY_N      3u           /* pipeline off only if 3 lost_busy or more within the last 4 windows (2 s) */
#define V56_STABLE_US   1000000u     /* pipeline back on after 1 s without a sign */
#ifdef RL_V71S
#define V71_FAST_MHZ    36000u       /* v7.1: id4 over 250 ms at or above 36 per s within 3 s of an S1 press: pipeline off at once */
#endif
#define V56_PIPE_TRIES  20u          /* switched on at most 20 times per mode B run (on from the arming = try 1) */
#define V56_GROUP_MIN   3u           /* write when 3 views wait (3 to 6 per file), one Flush per file */
#define V56_GROUP_WAIT_US 250000u    /* or when the oldest waiting view is 250 ms old */
#ifdef RL_V65
#define V65_SLOW_WRITE_MS 600u       /* file write logged in detail (camera 15:31: 1311 and 2452 ms) */
#endif
#define V56_RESERVE     3u           /* ring slots never put in a file being written (W0 + prepared + 3 for write spikes) */
#define V56_MAGIC       0x36354c52u  /* "RL56" */
#define V56_OFF         2352u        /* header bytes 2352..2367: unused a390 entries 6..7 (fpf <= 6), covered by the CRC */
#ifdef RL_V57
/* v5.7: 6 choices (the loader's menu takes 6 options at most, mlv2.h SMOD_SUBMENU_MAX_OPTS): 768 removed, 1090 (1.85:1),
 * 1080 (1080p) and 858 (Sony's 2.35:1 marker, lines 128..985, ETUDE-MARQUEUR-ASPECT) added ; same 4 KiB rule */
#define V56_NB          6u
#ifdef RL_V712
/* v7.1.2 (ETUDE-REDUCTION-DONNEES 4.3): 736 lines from line 256 = the same file as 720 (34 clusters of 128 KiB per 3 views),
 * 16 lines more ; 736 x 2016 is a multiple of 512, first line a multiple of 128, last line 991 ; 720 kept ; 6 choices at most,
 * so 1090 (1.85:1, 10 lines from 1080) leaves the menu */
static const uint32_t V56_BAND_LINES[V56_NB] = { 1134u, 1080u, 858u, 844u, 736u, 720u };
static const uint32_t V56_BAND_FIRST[V56_NB] = { 0u, 0u, 128u, 128u, 256u, 256u };
#else
static const uint32_t V56_BAND_LINES[V56_NB] = { 1134u, 1090u, 1080u, 858u, 844u, 720u };
static const uint32_t V56_BAND_FIRST[V56_NB] = { 0u, 0u, 0u, 128u, 128u, 256u };
#endif
#else
#define V56_NB          4u
/* band written to the card (W0 still takes the whole 2016 x 1134 frame, nothing changes in av-cam): lines and first line,
 * first line a multiple of 128 so that the zone starts on a 4 KiB boundary (2016 x 128 = 63 x 4096), as every zone so far */
static const uint32_t V56_BAND_LINES[V56_NB] = { 1134u, 844u, 768u, 720u };
static const uint32_t V56_BAND_FIRST[V56_NB] = { 0u, 128u, 128u, 256u };
#endif
#endif
#ifdef RL_V57
#define V57_HOOK_MAGIC  0x37354c52u  /* "RL57": the push hook may act */
#define V57_EVR_N       32u          /* events noted by the hook for the log (power of two) */
#define V57_IRQ37_MIN   4u           /* IRQ 37 (CamPig1) moves only while Sony films (V44, E1896): more than 4 in 1 s = Sony films */
#define V57_LOG_SOFT    (2u << 20)   /* past 2 MiB of log in this ON, the per-view and per-window lines are dropped */
#define V57_LOG_HARD    (4u << 20)   /* past 4 MiB, only the v57_ stop / clip lines and the alarms */
#define V57_LOG_ROTATE  (1u << 20)   /* at ON, a log larger than 1 MiB becomes rawlive.old.log */
#define V57_IDS_PER_S   48u          /* stub backstop: up to 36 id4 per s seen in mode B, as V55 */
static const uint32_t V57_LIM_S[3] = { 30u, 120u, 0u };   /* menu "Max clip": 30 s, 2 min, until the card is full */
#define V57_UNLIM_S     7200u        /* "until card": stub backstop of 2 h (about 290 GB at 40 MB/s: more than any card) */
#endif
#ifdef RL_V58
#define V58_HOOK_MAGIC  0x38354c52u  /* "RL58": the PPF hook may draw */
#endif
#ifdef RL_V60
#define V60_NS          12u          /* watch samples (100 ms apart) */
#define V60_PD_N        16u          /* distinct PPF job kinds noted for the log */
#define V60_DYN_N       4u           /* dynamic OSD planes (movie mode) */
#define V60_WATCH_STACK (32u << 10)
#define V60_SONY_LO     45000u       /* id4 mHz while Sony films in HD 24p (camera 06/12 12:38: 47.2 to 48.3 Hz) */
#define V60_SONY_HI     50000u
#define V60_SONY_IRQ36  80u          /* IRQ 36 per s while Sony films (95/s ; standby about 48/s) */
#define V60_RDY_MS      2000u        /* "RAWLIVE PRET" shown 2 s */
#define V60_M_READY     1u
#define V60_M_PREP      2u
#define V60_M_24P       3u
#define V60_M_SONY      4u
#define V60_M_ERROR     5u
#define V60_M_CANCEL    6u
#define V60_M_FULL      7u
#endif
#ifdef RL_V61
#define V61_M_APPLIED   8u           /* "REGLAGE / APPLIQUE" 2 s */
#define V61_M_LATER     9u           /* "REGLAGE / APRES LE CLIP" 2.5 s, drawn over our REC screen */
#define V61_MSG_MS      2000u
#define V61_LATER_MS    2500u
/* Beep ids of Sony's movie REC start / stop for AppWidgetBase::beepPlay (libObj 8.2.5.7 +0x3fe88e, 22 bytes, FNV-1a
 * 0x0e1994b1). Sony's beeplist.txt: BEEP_ID_RECSTART 0x05, BEEP_ID_RECSTOP 0x06 (0-based, 0x00..0x39). The "model/BEEP"
 * handler (ModelBeepToInstance, libObj +0x3b9e78) takes the event's int parameter and looks it up in the table at
 * +0xf1f764 (59 entries {key, beeplist id, name}, key = id + 1, search function +0x3bad30), then refuses an id
 * above 0x39 (+0x3bb6fc). So the parameter is 1-based: start = 6, stop = 7. 0 = no beep. */
#define V61_BEEP_START  6u
#define V61_BEEP_STOP   7u
#define V61_BEEP_OFF    0x003fe88eu
#define V61_BEEP_FNV    0x0e1994b1u
#endif
#ifdef RL_V62
#define V62_M_DISP      10u          /* "ECRAN CHANGE / ATTENDS..." (O60_M_DISP) */
#ifdef RL_V71R
#define V71_M_FAIL      14u          /* "RAW : ECHEC / AUCUN FICHIER" (O71_M_FAIL), 4 s */
#define V71_SILENT_MS   1000u        /* clip running, armed, not paused, worker outside any card write: no new file for 1 s */
#define V71_SILENT_T0   2000u        /* not in the first 2 s of a clip */
#define V71_SILENT_VIEWS 6u          /* ... with at least 6 views started meanwhile (a file holds 3 to 6) */
#define V71_SILENT_ALL_MS 3000u      /* or no file and no view for 3 s while armed */
#ifdef RL_V712
#define V712_SILENT_N   10u          /* v7.1.2 (audit V71 R4): 10 watch samples outside card writes (1 s) with 6 views, ... */
#define V712_SILENT_ALL_N 30u        /* ... or 30 samples (3 s) with nothing ; samples inside a card write are not counted */
#endif
#endif
#ifdef RL_V712
#define V712_M_MODE     15u          /* "PASSE EN HD 24P / PAS 4K" (O712_M_MODE), kept until OFF at ON, 4 s at a clip start */
#define V712_P884_HD    0x7D8u       /* CamPig0 +0x884 = input width 2008: Sony's HD movie descriptor (ETUDE-VRAI-24P B.2) */
#define V712_SUB_MS     250u         /* F1: id4 rate per 250 ms sub-window on a fixed grid ... */
#define V712_LATE_MS    20u          /* ... a turn later than 20 ms restarts the grid (card write) and uses the real time */
#endif
#ifdef RL_V713
#define V713_RETRY_MS   250u         /* v7.1.3 (audit V71.2 N3): refused resume: at most one /dev/mem read per 250 ms */
#endif
#ifdef RL_V66
#define V66_M_EVF       11u          /* "VISEUR : PAUSE / RAW A L'ECRAN" (O60_M_EVF) */
#define V66_M_STUCK     12u          /* "ETEINS CAMERA. / RETIRE L'ACCU" (O60_M_STUCK), kept */
#define V66_M_SLOW      13u          /* "CARTE LENTE : / GEOMETRY 720" (O60_M_SLOW) */
#endif
#define V62_DISP_MSG_MS 3000u
#endif
#ifdef RL_V63
#define V63_MAGIC       0x33364c52u  /* "RL63" */
#define V63_OFF         2448u        /* header bytes 2448..2567: unused a390 entries 18..32 (fpf <= 6), covered by the CRC */
#define V63_N           30u
#define V63_NG          4u           /* gap records kept in each header (the most recent ones) */
#define V63_OPEN        0xffffffffu  /* end of a gap still open */
#endif
#ifdef RL_V64
#define V64_MAGIC       0x34364c52u  /* "RL64" */
#define V64_OFF         2368u        /* header bytes 2368..2399: unused a390 entries 8..11 (fpf <= 6), covered by the CRC */
#define V64_N           8u
#define V64_MSG_MS      2000u        /* state messages shown 2 s (persistent states excepted), in their own line */
#endif
#else
#define CLIP_US         15000000u    /* v5.3b: 15 s in all: mode B continuous, after an abort V52 bursts (2 s on, 3 s off) */
#endif
#define V53_MIN_MHZ     20000u       /* id4 under 20 per s in mode B: W1 starved, abort */
#define V53_EARLY_US    250000u      /* first id4 rate check, since mode B started */
#define V53_VIEW_US     700000u      /* no view back by then in mode B: abort */
#define V53_MAGIC       0x42334c52u  /* "RL3B" */
#define V53_OFF         2400u        /* header bytes 2400..2447: unused a390 entries 12..17 (fpf <= 6), covered by the CRC */
#define V53_N           12u
#else
#define CLIP_US         12000000u    /* v5.2: 12 s in all, bursts of 2 s at 0, 5 and 10 s, stub fully disarmed between */
#endif
#define V52_NBURST      3u
#define V52_BURST_US    2000000u     /* views taken for 2.0 s (V51 cycle unchanged) */
#define V52_PERIOD_US   5000000u     /* next burst 5 s after the previous start: 3.0 s of rest */
#define V52_CLEAN_US    1000000u     /* stub must report CLEANED within 1 s of arm = 0, else everything stops */
#define V52_WIN_US      500000u      /* id4 rate window measured by Linux (calls_target / wall clock) */
#define V52_MAGIC       0x32354c52u  /* "RL52" */
#define V52_OFF         2244u        /* header bytes 2244..2303: free in V50 / V51, covered by the CRC */
#define V52_N           15u
#else
#define CLIP_US         10000000u    /* v4.9: one try, 10 s armed (W1 breathing should let it live) */
#endif
#define CARD_TRIES      3u
#define SERIE_N         1u
static const uint8_t SERIE_TYPE[SERIE_N] = { RL_TYPE_CRAW2 };
static const uint8_t SERIE_FIX[SERIE_N]  = { 1u };
static const uint8_t SERIE_PIPE[SERIE_N] = { 0u };
static const uint8_t SERIE_MODE[SERIE_N] = { 6u };   /* informative: the v4.9 stub always runs the relance */
#define SERIE_FRAMES_MAX 128u        /* 10 s at about 4 views/s: about 40 */
#define V49_W1_PASS     3u           /* id4 left to Sony after each take */
#define V49_BUSY_TRIP   3u           /* prepare + start + 2 busy + take = 5 skipped at most */
/* P5 (CONCEPTION-24P): Sony's raw reservation must be idle: ctx 0x64354E18 + 0x1A (MON) and the raw state word
 * 0x643AE5F0, read only from Linux (av-cam VA = PA + 0x60000000), kept as page + offset (no relocation) */
#define PG_RAWCTX       0x4354u
#define OFF_RAWCTX_W    0xE30u       /* word holding byte +0x1A at 0x64354E32 (byte 2 of the word) */
#define PG_RAWST        0x43AEu
#define OFF_RAWST       0x5F0u
#elif defined(RL_SERIE)
#define CLIP_US         3000000u     /* v4.5 SERIE: 3 s armed per try */
#define CARD_TRIES      3u           /* v4.5: the 10 retries of v4.3 never helped (06/12, 3 times) */
/* v4.5 SERIE (06/12, R16FULL failed like cRAW2 in stage 3: the v4 pipeline is in cause, stage 2 v3 path
 * gave C0006): fixed tries in one ON, each its own clip folder, full cleanup between tries. */
#ifdef RL_V48
/* v4.8 (06/12, CRITIQUE-V47, ETUDE-478): route 0x478 / 0xC68 only in start_w0 (none in prepare) ; mode 2 =
 * start only, mode 6 = start + relance while W0 runs ; cRAW2 first (its known fault is starvation). */
#define SERIE_N         3u
static const uint8_t SERIE_TYPE[SERIE_N] = { RL_TYPE_CRAW2, RL_TYPE_CRAW2, RL_TYPE_RAW16 };
static const uint8_t SERIE_FIX[SERIE_N]  = { 1u, 1u, 0u };
static const uint8_t SERIE_PIPE[SERIE_N] = { 0u, 0u, 0u };
static const uint8_t SERIE_MODE[SERIE_N] = { 2u, 6u, 6u };
#elif defined(RL_V47)
/* v4.7 (06/12): V46 + CamPig0 0x478 = 0x101 / 0xC68 = 0x10000 (Sony's raw-frame routing, ETUDE-W0-FIRMWARE.md)
 * at prepare and right before the start ; try 1 type 0 (v3.1 recipe), try 2 cRAW2 with the RDC fixes. */
#define SERIE_N         2u
static const uint8_t SERIE_TYPE[SERIE_N] = { RL_TYPE_RAW16, RL_TYPE_CRAW2 };
static const uint8_t SERIE_FIX[SERIE_N]  = { 0u, 1u };
static const uint8_t SERIE_PIPE[SERIE_N] = { 0u, 0u };
#elif defined(RL_V46)
/* v4.6 (06/12): one try only, v3.1's W0 recipe (type 0, two phases, step 2, +0x3AC = lines - 1, h_plus 0),
 * continued for the clip ; the whole frame carries the sentinel, every slot is written, proven or not. */
#define SERIE_N         1u
static const uint8_t SERIE_TYPE[SERIE_N] = { RL_TYPE_RAW16 };
static const uint8_t SERIE_FIX[SERIE_N]  = { 0u };
static const uint8_t SERIE_PIPE[SERIE_N] = { 0u };
#else
#define SERIE_N         4u
static const uint8_t SERIE_TYPE[SERIE_N] = { RL_TYPE_RAW16, RL_TYPE_CRAW2, RL_TYPE_CRAW2, RL_TYPE_RAW16 };
static const uint8_t SERIE_FIX[SERIE_N]  = { 0u, 1u, 0u, 0u };
static const uint8_t SERIE_PIPE[SERIE_N] = { 0u, 0u, 0u, 1u };
#endif
#ifndef SERIE_FRAMES_MAX
#define SERIE_FRAMES_MAX 128u        /* frames a try can take at most (max_seq 5 s of starts, about 120) */
#endif
#else
#define CLIP_US         10000000u    /* stage 3: 10 s armed, then stop by the thread itself */
#define CARD_TRIES      10u
#endif
#define HOOK_ONLY_MS    2000u        /* stage 1: 2 s of counting */
#define HB_MS           50u          /* heartbeat period */
#define WORKER_STACK    (256u << 10) /* + one guard page (PROT_NONE) at the bottom */
#define HB_STACK        (64u << 10)
#define STUB_FILE       "/tmp_bt/mods/rawlive.page"

/* ---- state ------------------------------------------------------------------------------------ */
typedef struct { uint8_t b[32]; } fsystime_t;
typedef int (*fsys_wdf_t)(const char *path, fsystime_t *t, uint32_t size, const rl_zone *list, uint32_t n);
typedef int (*fsys_mkdir_t)(const char *path);
typedef void (*get_time_t)(fsystime_t *t);
/* Fsys_GetFreeSpace(drive letter, out[10]) : out = totalCluster, freeCluster, freeBlockCluster,
 * bytePerSector, sectorPerCluster, bytesPerDirEnt (labels of IFSYS_Getfreespace, libInfraFsys 0x1499c). */
typedef int (*fsys_free_t)(uint32_t drive, uint32_t *out);
/* After each file: Fsys_Open(path, &h, 6), Fsys_Flush(h), Fsys_Close(h), as IFSYS_Flush does (libInfraFsys
 * 0x14700). Without it the directory entries stay in PrFILE's cache (emulator r3: 77 files written, rc 0,
 * none in the card's directory after eject). */
typedef int (*fsys_open_t)(const char *path, uint32_t *h, uint32_t mode);
typedef int (*fsys_h_t)(uint32_t h);
typedef int (*fsys_remove_t)(const char *path);
#ifdef RL_V70C
typedef int (*fsys_drvinfo_t)(uint32_t drive, uint8_t *out);   /* Fsys_GetDriveInfo, libInfraFsys 0x17e1c */
#endif
#ifdef RL_V59
typedef int (*fsys_write_t)(uint32_t h, const void *buf, uint32_t n);
#endif
typedef int (*dmm_alloc_t)(uint32_t unit, uint32_t unused, void **obj);
typedef int (*dmm_extent_t)(void *obj, uint32_t idx, rl_zone *out);
typedef int (*dmm_free_t)(void *obj);

#define RL_STATE_MAGIC 0x54534c52u   /* "RLST" */
typedef struct {
    uint32_t magic;
    uint8_t  cfg[8];
    volatile uint32_t on, stopping, worker_alive, stopped_once, stop_lock;
    uint32_t stack;
    /* version 2 */
    uint32_t stage;
    volatile uint32_t hb_stop, hb_alive;
    uint32_t hb_stack_base;
    uint32_t sig_old[5], sig_saved, mask_old[2];
    volatile uint32_t faults, faults_other, fault_seen;   /* SIGBUS caught: no more /dev/mem except removal */
    volatile uint32_t card_dead;     /* first card error: no write at all after it (B6) */
    volatile uint32_t hook_stale;    /* calls still moving after removal: reboot before any ON or photo */
    uint32_t patch_tried;            /* a patch write was attempted: removal mandatory */
    fsys_wdf_t wdf; fsys_mkdir_t mkdir_; get_time_t gettime; fsys_free_t getfree;
    fsys_open_t open_; fsys_h_t flush_, close_; fsys_remove_t remove_;
    uint32_t card_Bps, budget_Bps, verdict, free_min;   /* card test at ON (owner, 06/12) */
    uint32_t flush_errors;
    uint32_t cluster, free_clusters, card_ok;
    /* stub page */
    volatile uint8_t *page;          /* our user mapping (cached, same attributes as av-cam's) */
    uint32_t page_pa;
    rl_shared *sh;
    /* F2 patch */
    volatile uint32_t dm_lock;       /* one /dev/mem page at a time */
    uint32_t f2_lit0, f2_lit1, f2_bit12;
    uint32_t patched;
    /* ring and header zone */
    uint32_t ring_size, slot_stride, frame_bytes, frame_stored, nslots, step;
    uint32_t ring_base, dmm_obj, dmm_free, ring_from_dmm, geom, lb, raw_type;
    uint32_t hdr_pa, align;
    uint32_t hdr_zone_max;           /* header page + padding area, zeroed page by page (emulator) */
    /* clip */
    uint32_t clip_id, file_index, lines, fps_num, fps_den, fpf, rate_mhz, stop_why;
    uint64_t t0_us, slot_t[RL_MAX_SLOTS];
    uint32_t tick, last_calls;
    uint64_t last_calls_us;
    uint32_t gaps, gap_max_ms, irq_last_rate;
    uint32_t irq_base_per_s, irq_last, irq_max_per_s;   /* IRQ 36 rate before arming, last count, worst rate armed */
    uint64_t irq_last_us;
    uint32_t files_ok, frames_written, write_errors, write_max_ms;
    uint64_t bytes_written, write_us;
    uint32_t slot_f[RL_MAX_SLOTS], slot_c[RL_MAX_SLOTS];   /* v3.1: flags and sentinel counts of the slot being written */
    uint32_t drop_unproven, proven_sent;
    uint32_t last_seq;               /* v4: highest seq written, for the missed-frame index */
#ifdef RL_SERIE
    uint32_t card_untrusted, serie_k, try_fix, try_pipe;
    uint64_t serie_budget, serie_bytes, test_peak;
#endif
    char path[48];
    rl_hdr hdr;
    uint8_t hdr_tmp[RL_HDR_PAGE];
#ifdef RL_V50
    uint32_t v50_base[43], v50_base_mask[16];   /* v5.0: snapshot before arming (view 0), copied into every header */
    uint32_t v50_view[43], v50_view_mask[16];
#endif
#ifdef RL_V52
    uint32_t v52_burst, v52_rest;               /* burst index 0..2 ; 1 while the stub is disarmed between bursts */
    uint64_t v52_t_phase, v52_win_t;             /* start of the current burst or rest ; start of the rate window */
    uint32_t v52_c_phase, v52_win_c;             /* calls_target at those two moments */
    uint32_t v52_rate_win, v52_rate_min;         /* last window id4 rate (mHz) ; lowest window of this burst */
    uint32_t v52_rest_rate, v52_rest_last;       /* previous rest: whole rest rate, its last window */
    uint32_t v52_armed0;                         /* frames_armed at the start of this burst */
    uint32_t v52_slot_rate[RL_MAX_SLOTS];        /* window rate when the slot was first seen FILLED */
#endif
#ifdef RL_V53B
    uint32_t v53_b;                              /* 1 while mode B (route 0x10101) is armed */
    uint32_t v53_abort;                          /* why mode B stopped (V53_AB_*), 0 none */
    uint64_t v53_t_b, v53_fb_next;               /* mode B start ; next fallback burst event */
    uint32_t v53_c_b, v53_views, v53_early;      /* calls_target at mode B start ; views back in mode B ; early check done */
    uint32_t v53_bw1b, v53_bends, v53_bcalls;    /* baseline before arming: W1 running at id4, W1 end edges, id4 */
    uint32_t v53_w1b_low, v53_ends_seen;         /* baseline says: W1 normally idle at id4 ; W1 end edges visible */
    uint32_t v53_slot_view[RL_MAX_SLOTS], v53_slot_478[RL_MAX_SLOTS], v53_slot_c68[RL_MAX_SLOTS], v53_slot_mode[RL_MAX_SLOTS];
#endif
#ifdef RL_V55
    uint32_t v55_wc[V55_NWIN], v55_wv[V55_NWIN];  /* last windows of this mode B run: id4 calls, views started */
    uint64_t v55_wt[V55_NWIN];                   /* their lengths (us) */
    uint32_t v55_wn, v55_wi;                     /* windows in this mode B run ; next ring index */
    uint32_t v55_armed_win;                      /* frames_armed at the start of the current window */
    uint32_t v55_avg_mhz, v55_view_mhz;          /* id4 rate and view rate over the last 2 s (header fps = view rate) */
    uint32_t v55_fail_run, v55_aborts, v55_retries, v55_retry;   /* failing views in a row ; aborts ; retries done ; retry due */
    uint32_t v55_pipe_tries, v55_pipe_on, v55_busy0; /* pipeline switched on ; on now ; lost_busy at the last check */
    uint64_t v55_t_stable;                       /* start of the current stable stretch */
    uint32_t v55_backlog_max, v55_backlog_win;   /* views waiting for the card: worst of the ON, worst of the window */
    uint32_t v55_grouped, v55_ring0;             /* files with more than one view ; lost_ring at the window start */
    uint64_t v55_wbytes0, v55_wus0;              /* bytes_written and write_us at the window start */
#endif
#ifdef RL_V56
    uint32_t v56_band, v56_first, v56_lines, v56_bytes, v56_stored, v56_off;   /* band choice ; first line, lines, bytes, zone, offset */
    uint32_t v56_lb_hist[V55_NWIN], v56_lb_i;    /* lost_busy at the start of the last 4 windows */
#endif
#ifdef RL_V57
    struct rb_state rb;                          /* trigger logic shared by the push hook and the worker */
    volatile uint32_t v57_hook;                  /* V57_HOOK_MAGIC while the push hook may look at events */
    uint32_t v57_trig, v57_maxlen, v57_lim_us;   /* menu: trigger, max length ; clip limit in us (0: until the card) */
    uint32_t v57_user_stop, v57_why, v57_clip_failed, v57_clips, v57_refused, v57_irq37_clip;
    uint64_t v57_t_clip;
    uint32_t rel_dtor; volatile uint32_t rel_del; uint32_t libobj;   /* Sony's Event::~Event and operator delete (A-14) */
    volatile uint32_t ev_freed, ev_kept, ev_kept_why, ev_kept_first;
    volatile uint32_t evr_w; uint32_t evr_r;     /* events noted by the hook, written to the log by the worker */
    volatile uint32_t evr_id[V57_EVR_N], evr_v[V57_EVR_N], evr_ms[V57_EVR_N];
    uint64_t v57_win_t, v57_win_t1;              /* idle windows of 0.5 s: this one and the previous one (1 s rates) */
    uint32_t v57_win_c, v57_win_c1, v57_irq36_0, v57_irq37_0, v57_irq37_1, v57_wins;
    uint32_t v57_rate1s, v57_irq36_s, v57_irq37_1s, v57_rate24, v57_sonyrec, v57_last_log_win;
    uint32_t susp_installed, got_open_orig, got_close_orig;   /* sleep guard (im.elf GOT words of open and close) */
    volatile uint32_t susp_fd, presuspends, resumes, v57_susp;
    uint32_t v57_log_bytes, v57_log_dropped;
#endif
#ifdef RL_V58
    volatile uint32_t v58_hook, v58_show, v58_in;   /* PPF hook gate ; 1 while our REC screen is wanted ; hook calls running */
    uint32_t v58_disp, v58_pa2va_ok, v58_pa2va;     /* menu Affichage ; Sony's PA to VA checked at ON (FNV + relocated slot) */
    uint64_t v58_t0_us;                             /* clip start, read by the hook for the timer */
    volatile uint32_t v58_jobs, v58_osdjobs, v58_draws, v58_us_max, v58_last_ms, v58_fmt;   /* hook counters (Sony's thread) */
    volatile uint32_t v58_bad_va;
    uint32_t v58_osd_a, v58_osd_b, v58_direct, v58_direct_used, v58_direct_ms;   /* fallback: direct writes in OSD A / B */
    uint32_t v58_draws0, v58_osdjobs0, v58_jobs0;   /* counters at the clip start */
#endif
#ifdef RL_V59
    fsys_write_t write_;                            /* Fsys_Write, for AUDIO.PCM and AUDIO.RLA */
    rls_state *v59_son;                             /* sound module state, anonymous mapping (about 116 KiB) */
    uint32_t v59_son_bytes, v59_son_want, v59_son_open;
    rls_ops v59_ops;
#endif
#ifdef RL_V60
    volatile uint32_t v60_watch_stop, v60_watch_alive; uint32_t v60_watch_stack;
    uint32_t v60_s_ms[V60_NS], v60_s_q36[V60_NS], v60_s_c[V60_NS], v60_s_cv[V60_NS], v60_si, v60_hi_n;   /* watch private */
    volatile uint32_t v60_irq36_hs, v60_id4_mhz, v60_id4_ok;   /* last inputs: IRQ 36 / s over 0.5 s, id4 mHz over 1 s */
    volatile uint32_t v60_clip_t0_ms, v60_rec_end_ms;          /* RAW clip start, end (watch hold-off) */
    uint32_t v60_said_odd, v60_rate_known, v60_first_ready, v60_t_on_ms;
    volatile uint32_t evr_i36[V57_EVR_N], evr_id4[V57_EVR_N];  /* detection inputs at each noted key */
    volatile uint32_t v60_msg, v60_msg_until;                  /* screen message (O60_M_*), hidden at this time (0: kept) */
    volatile uint32_t v60_pd_n; uint32_t v60_pd_logged;
    volatile uint32_t v60_pd[V60_PD_N][8];                      /* dst, src, flags, in_w, in_h, out_w, out_h, done | show<<1 */
    volatile uint32_t v60_dyn_pa[V60_DYN_N], v60_dyn_n, v60_dynjobs; uint32_t v60_dyn_va[V60_DYN_N], v60_dyn_logged;
#endif
#ifdef RL_V61
    struct cf61 v61_cf;                          /* settings the worker runs with (menu bytes compared every turn) */
    uint32_t v61_bip_off, v61_bip_said, v61_beep_fn, v61_applied, v61_deferred;
#endif
#ifdef RL_V62
    struct rd62 v62_rd;                          /* display window and Sony detector (watch thread only) */
    uint32_t v62_s_q37[V60_NS];                  /* IRQ 37 samples of the watch thread */
    volatile uint32_t v62_win, v62_t_open, v62_i37;   /* copies for the worker */
#endif
#ifdef RL_V63
#if defined(RL_V65)
    struct rd65 v63_rd;                          /* v6.5: rd65 in place of rd64, same field names */
    volatile uint32_t v65_slow;                  /* written by the watch thread: slow cycle (step 2 viewfinder, W0 late or dip) */
    uint32_t v65_thin, v65_thin_carry, v65_thinned, v65_thinned_win, v65_thin_ons;   /* card: even skipping */
    uint32_t v65_slow_writes, v65_wdf_max, v65_last_wend_ms;                          /* card: slow writes */
#ifdef RL_V70C
    fsys_drvinfo_t v70_getdrv;                   /* optional: missing symbol = no v70_drive line, nothing refused */
    v70c_stats v70_st;
#endif
#endif
#if defined(RL_V64)
#if !defined(RL_V65)
    struct rd64 v63_rd;                          /* v6.4: rd64 in place of rd63, same field name (fails read by rl_v63.c) */
#endif
    volatile uint32_t v64_s1, v64_resume_step;   /* written by the watch thread: S1 step 2 (pipeline held off), step to resume at */
    volatile uint32_t v64_ok3, v64_m3, v64_h36_3;   /* 0.3 s window of the watch thread */
    volatile uint32_t v64_step;                  /* written by the worker: step of the running capture (1, or 2 = pipeline off) */
    volatile uint32_t v64_no_direct;             /* 1: direct OSD drawing forbidden (V64: always ; eye event: planes forgotten) */
    uint32_t v64_step_changes, v64_step_ms, v64_s1_offs, v64_eye_events, v64_msg_clear_ms, v64_idle_resumes;
#else
    struct rd63 v63_rd;                          /* pause / resume decision (watch thread only) */
#endif
    volatile uint32_t v63_req, v63_why, v63_resume_ok, v63_kind;   /* written by the watch thread */
    volatile uint32_t v63_paused, v63_t_arm_ms, v63_resumed;       /* written by the worker */
    uint32_t v63_pauses, v63_resumes, v63_gap_ms, v63_gap_pending, v63_seq_resume, v63_pause_why, v63_shown;
    uint64_t v63_t_pause;
    uint32_t v63_g[V63_NG][4];                   /* gap index (1-based), start ms, end ms (V63_OPEN), views estimated */
    uint32_t v63_son_t, v63_rla_t, v63_son_flushes, v63_rla_writes, v63_son_err;
    uint8_t *v63_rla;                            /* sidecar image buffer for the periodic AUDIO.RLA (own mapping) */
    uint32_t v63_rla_bytes;
    uint32_t v63_ent[RL_MAX_FPF];                /* gap index carried by each entry of the file being written */
#endif
#ifdef RL_V66
    struct v66_tq v66_tq;                        /* (time, seq) notes of the heartbeat thread: view clock */
    volatile uint32_t v66_busy_ms;               /* worker inside a card write since (ms | 1), 0 none: the watch beats for it */
    volatile uint32_t v66_log_cur, v66_log_rot, v66_log_werr;   /* bytes in rawlive.log ; rotations ; failed log writes */
    volatile uint32_t v66_hk_dis, v66_hk_id, v66_wt_dis, v66_s1_pipe;   /* disarms by the push hook / watch thread ; S1 pipe offs */
    volatile uint32_t v66_ext_dis;               /* 1: disarmed by the hook or the watch thread since the last arming */
    uint32_t v66_pwhy, v66_abort_pauses, v66_card_full, v66_stale_pauses, v66_resume_held;
    uint32_t v66_sent_k, v66_sent_lay_k, v66_sent_checked;
    uint8_t  v66_laid[RL_MAX_SLOTS];             /* 1 sentinel laid in this slot (checked at its next view) */
    uint32_t v66_ts_ok, v66_ts_miss, v66_slow_card, v66_slow_said, v66_advise;
    uint32_t v66_ent_err[RL_MAX_FPF], v66_ent_src[RL_MAX_FPF];
#endif
#ifdef RL_V67
    volatile uint32_t v67_hk_rec;                /* REC events given to Sony mid-clip that disarmed from the hook (audit V66 #2) */
    uint32_t v67_eye0, v67_hk0, v67_wt0;         /* snapshot before the first arming / resume checks (audit V66 #8) */
    uint32_t v67_arm_over, v67_sony_eye, v67_fr_skip, v67_card_low, v67_drain, v67_last_set;
    uint32_t v67_log_rnerr;                      /* failed renames of rawlive.log (log truncated instead) */
#endif
#ifdef RL_V68
    uint8_t *v68_fifo;                           /* sound FIFO, anonymous mapping of V68_FIFO_BYTES (rl_v59.c) */
    uint32_t v68_stack, v68_gen, v68_rla_t, v68_rla_n, v68_rla_w, v68_broken;
    volatile uint32_t v68_alive, v68_quit;       /* sound thread */
    volatile uint32_t v68_cmd, v68_ack;          /* worker -> sound thread order (generation << 2 | op), STOP word done */
    volatile uint32_t v68_rla_ready;             /* 1: v63_rla holds an AUDIO.RLA image for the worker */
#endif
#ifdef RL_V69
    uint32_t v69_on, v69_gate, v69_gate_eye, v69_refused, v69_probes, v69_tokens, v69_thr_on, v69_held, v69_div;
    uint32_t v69_downs, v69_ramps, v69_thr_views, v69_ref_ok, v69_ref_stab, v69_armed_rel, v69_seq_start, v69_tok_out, v69_tok_slot;
    uint32_t v69_lb0, v69_w1b0, v69_t_ok, v69_armed0;
    uint32_t v69_ref[23];                        /* 24p reference of the viewfinder probe (rl_v69.c, V69_N words) */
#endif
#ifdef RL_V71A
    uint32_t v71_son_to;                         /* v7.1: a sound STOP timed out in this ON (not the thread-never-seen fallback) */
#endif
#ifdef RL_V71S
    uint32_t v71_s1_q, v71_fi, v71_fast_offs, v71_quick_ons;   /* v7.1 S1: quick pipeline after S1 ; fast id4 check ring */
    volatile uint32_t v711_wt_s1_offs;           /* v7.1.1: S1 step 2 cuts done by the watch thread in this clip */
    uint32_t v71_fc[6], v71_ft[6];
#endif
#ifdef RL_V71R
    uint32_t v71_files0, v71_file_ms, v71_armed0, v71_fail, v71_fail_n, v71_marks;   /* v7.1: silent failure watch ; RAW mark drawn */
#endif
#ifdef RL_V712
    uint32_t v71_idle_n;                         /* v7.1.2 (R4): silent watch samples outside card writes since the last file */
    uint32_t v712_t, v712_c, v712_lo, v712_last, v712_drops;   /* F1: sub-window start (ms), id4 count, lows in a row, last rate, cuts */
    uint32_t v712_p884, v712_mode_refused, v712_said;           /* 4K refusal: last CamPig0 +0x884 read, refusals, said in this pause */
#endif
#ifdef RL_V713
    uint32_t v713_p804, v713_retry_ms;           /* v7.1.3: last CamPig0 +0x804 read (log only, N2) ; last refused resume read (N3) */
#endif
#ifdef RL_V71F
    uint32_t v71_fp_bad;                         /* v7.1: firmware fingerprint mismatch mask at the last ON */
#endif
#ifdef RL_V71K
    volatile uint32_t v71_spd;                   /* v7.1: card mark 0 none, 1 green (rate fits the band), 2 orange */
    uint32_t v71_kB[4], v71_kus[4], v71_ki, v71_kn, v71_meas_Bps, v71_need_Bps, v71_orange_n;
#endif
} rl_state;
#ifdef RL_V69
/* v6.9: a slot freed while the viewfinder token runs is held by Linux (the stub only prepares FREE slots, rl_v69.c) */
#define V69_SLOT_HELD   4u
#define V69_FREED       (S->v69_thr_on ? (S->v69_held = 1u, V69_SLOT_HELD) : RL_SLOT_FREE)
static void v69_clip_start(void);
static void v69_paused_turn(void);
static void v69_throttle(uint64_t t);
static void v69_unhold(rl_shared *sh);
static void v69_clip_end_line(void);
#else
#define V69_FREED       RL_SLOT_FREE
#endif

#ifdef RL_V71F
static int v71_fingerprint(void);
#endif
#define RL_BSS_BYTES 16384u
_Static_assert(sizeof(rl_state) <= RL_BSS_BYTES, "rl_state larger than the declared bss");
_Static_assert(__builtin_offsetof(rl_state, cfg) == 4, "submenu cfg must sit at bss + 4");
_Static_assert(__builtin_offsetof(rl_shared, orig_cont) == 16 && __builtin_offsetof(rl_shared, orig_r3) == 20 &&
               __builtin_offsetof(rl_shared, orig_r2) == 24, "offsets used by rl_stub_entry.S");
extern uint8_t __smod_bss[] __attribute__((visibility("hidden")));
#define S ((rl_state *)__smod_bss)
extern const uint8_t rl_stub_blob[] __attribute__((visibility("hidden")));
extern const uint8_t rl_stub_blob_end[] __attribute__((visibility("hidden")));

/* ---- log ---------------------------------------------------------------------------------------- */
typedef struct { char b[240]; int n; } lbuf;
static void lc(lbuf *l, char c) { if (l->n < (int)sizeof(l->b) - 1) l->b[l->n++] = c; }
static void ls(lbuf *l, const char *s) { while (*s) lc(l, *s++); }
static void lu(lbuf *l, uint32_t v) {
    char t[10]; int i = 0;
    do { t[i++] = (char)('0' + v % 10u); v /= 10u; } while (v && i < 10);
    while (i) lc(l, t[--i]);
}
static void lx(lbuf *l, uint32_t v) { int i; ls(l, "0x"); for (i = 28; i >= 0; i -= 4) lc(l, "0123456789abcdef"[(v >> i) & 15u]); }
static void lkv(lbuf *l, const char *k, uint32_t v) { lc(l, ' '); ls(l, k); lc(l, '='); lu(l, v); }
static void lkx(lbuf *l, const char *k, uint32_t v) { lc(l, ' '); ls(l, k); lc(l, '='); lx(l, v); }
#if defined(RL_V57) && !defined(RL_V67)
static int v57_pre(const char *b, const char *p) { while (*p) if (*b++ != *p++) return 0; return 1; }
#endif
static void lflush(lbuf *l) {
    long fd;
#if defined(RL_V57) && !defined(RL_V67)   /* v6.7 (audit V66 #15): the circular log of V66 bounds the size, no cumulative cap */
    {   /* v5.7: clips can be long now and the log lives in RAM (tmpfs): the per-view and per-window lines stop at 2 MiB,
         * everything but the v57_ stop / clip lines and the alarms (capital letters) at 4 MiB */
        const char *b = l->b;
        int noisy = v57_pre(b, "v53b_view") || v57_pre(b, "slot_check") || v57_pre(b, "file ") || v57_pre(b, "v55_") ||
                    v57_pre(b, "v52_") || v57_pre(b, "v57_ev") || v57_pre(b, "pause_") || v57_pre(b, "status");
        int vital = (b[0] >= 'A' && b[0] <= 'Z') || v57_pre(b, "v57_stop") || v57_pre(b, "v57_clip") || v57_pre(b, "worker_end");
        if ((noisy && S->v57_log_bytes > V57_LOG_SOFT) || (!vital && S->v57_log_bytes > V57_LOG_HARD)) { S->v57_log_dropped++; return; }
        S->v57_log_bytes += (uint32_t)l->n + 1u;
    }
#endif
#ifdef RL_V64
    if (l->n >= (int)sizeof(l->b) - 1) l->n = (int)sizeof(l->b) - 2;   /* v6.4: a full line keeps its end of line (V63 glued lines) */
    l->b[l->n++] = '\n';
#else
    lc(l, '\n');
#endif
#ifdef RL_V66
    {   /* v6.6 (audit V64 #7): /tmp_bt is about 1 MiB and also holds the .mod: two files of 128 KiB at most, circular ; the
         * thread whose line crosses the limit renames rawlive.log to rawlive.old.log (the older one goes) */
        uint32_t cur = __sync_add_and_fetch(&S->v66_log_cur, (uint32_t)l->n);
        if (cur > V66_LOG_HALF && cur - (uint32_t)l->n <= V66_LOG_HALF) {
            sc3(SYS_unlink, (long)"/tmp_bt/mods/rawlive.old.log", 0, 0);
#ifdef RL_V67
            /* v6.7 (audit V66 #16): a failed rename would let rawlive.log grow without limit: it is emptied instead */
            if (sc3(38 /* SYS_rename */, (long)"/tmp_bt/mods/rawlive.log", (long)"/tmp_bt/mods/rawlive.old.log", 0) != 0) {
                long tf = sc3(SYS_open, (long)"/tmp_bt/mods/rawlive.log", O_WRONLY | O_CREAT | 01000 /* O_TRUNC */, 0644);
                if (tf >= 0) sc3(SYS_close, tf, 0, 0);
                S->v66_log_werr++; S->v67_log_rnerr++;
            }
#else
            sc3(38 /* SYS_rename */, (long)"/tmp_bt/mods/rawlive.log", (long)"/tmp_bt/mods/rawlive.old.log", 0);
#endif
            S->v66_log_cur = (uint32_t)l->n; S->v66_log_rot++;
        }
    }
#endif
    fd = sc3(SYS_open, (long)"/tmp_bt/mods/rawlive.log", O_WRONLY | O_CREAT | O_APPEND, 0644);
#ifdef RL_V66
    if (fd >= 0) { if (sc3(SYS_write, fd, (long)l->b, l->n) != l->n) S->v66_log_werr++; sc3(SYS_close, fd, 0, 0); }
    else S->v66_log_werr++;
#else
    if (fd >= 0) { sc3(SYS_write, fd, (long)l->b, l->n); sc3(SYS_close, fd, 0, 0); }
#endif
}
static void log1(const char *what, uint32_t v) { lbuf l; l.n = 0; ls(&l, what); lkx(&l, "v", v); lflush(&l); }
/* V35 (emulator, 06/12): port of WiFiSync's fail-closed lookup. Base = first mapping at file
 * offset 0 of the library in /proc/self/maps; the symbol is read from the file's .dynsym; the
 * result must fall inside an executable mapping of that library, else 0. */
static int str_eq(const char *a, const char *b) { while (*a && *a == *b) { a++; b++; } return *a == *b; }
static uint32_t hex_u32(const char *s, int *adv) {
    uint32_t v = 0; int n = 0;
    for (;; s++, n++) {
        char c = *s; int h;
        if (c >= '0' && c <= '9') h = c - '0';
        else if (c >= 'a' && c <= 'f') h = c - 'a' + 10;
        else break;
        v = (v << 4) | (uint32_t)h;
    }
    *adv = n;
    return v;
}
/* Scan /proc/self/maps for `lib`. want_x = 0: start of the offset-0 mapping; want_x = addr:
 * returns 1 if addr is inside an r-x mapping of lib. */
static uint32_t maps_scan(const char *lib, uint32_t want_x) {
    long fd = sc3(SYS_open, (long)"/proc/self/maps", O_RDONLY, 0);
    char buf[512], line[200];
    int lp = 0, n, i;
    uint32_t res = 0;
    if (fd < 0) return 0;
    while (!res && (n = (int)sc3(SYS_read, fd, (long)buf, sizeof buf)) > 0) {
        for (i = 0; i < n && !res; i++) {
            if (buf[i] != '\n') { if (lp < (int)sizeof line - 1) line[lp++] = buf[i]; continue; }
            line[lp] = 0;
            {
                int a, k, sl = lp, ll = 0;
                const char *p = line;
                uint32_t lo, hi, off;
                char perm_x;
                while (lib[ll]) ll++;
                lp = 0;
                if (sl < ll || !str_eq(line + sl - ll, lib)) continue;
                lo = hex_u32(p, &a); p += a; if (*p == '-') p++;
                hi = hex_u32(p, &a); p += a; while (*p == ' ') p++;
                perm_x = p[2]; for (k = 0; k < 4 && *p; k++) p++; while (*p == ' ') p++;
                off = hex_u32(p, &a);
                if (!want_x) { if (off == 0 && a == 8) res = lo; }
                else if (perm_x == 'x' && want_x >= lo && want_x + 16u <= hi) res = 1;
            }
        }
    }
    sc3(SYS_close, fd, 0, 0);
    return res;
}
static uint32_t rd32f(const uint8_t *p) { return rd32(p); }
static uint32_t resolve(const char *lib, const char *name) {
    long fd = sc3(SYS_open, (long)lib, O_RDONLY, 0);
    uint8_t eh[52], sh[40], sym[16 * 32];
    char nm[64];
    uint32_t base, shoff, shent, shnum, i, symoff = 0, symsz = 0, link = 0, stroff = 0, strsz = 0, nl = 0;
    uint32_t found = 0;
    while (name[nl]) nl++;
    if (fd < 0) return 0;
    base = maps_scan(lib, 0);
    if (!base || nl + 1u > sizeof nm || sc3(SYS_read, fd, (long)eh, 52) != 52 || rd32f(eh) != 0x464c457fu) goto done;
    shoff = rd32f(eh + 32); shent = rd16(eh + 46); shnum = rd16(eh + 48);
    if (shent != 40u || shnum > 64u) goto done;
    for (i = 0; i < shnum; i++) {
        if (sc3(SYS_lseek, fd, (long)(shoff + i * 40u), 0) < 0 || sc3(SYS_read, fd, (long)sh, 40) != 40) goto done;
        if (rd32f(sh + 4) == 11u) { symoff = rd32f(sh + 16); symsz = rd32f(sh + 20); link = rd32f(sh + 24); break; }
    }
    if (!symoff || link >= shnum) goto done;
    if (sc3(SYS_lseek, fd, (long)(shoff + link * 40u), 0) < 0 || sc3(SYS_read, fd, (long)sh, 40) != 40) goto done;
    stroff = rd32f(sh + 16); strsz = rd32f(sh + 20);
    for (i = 0; i < symsz && !found; i += sizeof sym) {
        uint32_t k, got;
        if (sc3(SYS_lseek, fd, (long)(symoff + i), 0) < 0) goto done;
        got = (uint32_t)sc3(SYS_read, fd, (long)sym, sizeof sym);
        if (is_err((long)got) || got < 16u) goto done;
        for (k = 0; k + 16u <= got && !found; k += 16u) {
            uint32_t st_name = rd32f(sym + k), st_value = rd32f(sym + k + 4);
            long pos;
            if (!st_value || st_name + nl + 1u > strsz) continue;
            pos = sc3(SYS_lseek, fd, (long)(stroff + st_name), 0);
            if (pos < 0 || sc3(SYS_read, fd, (long)nm, (long)(nl + 1u)) != (long)(nl + 1u)) continue;
            if (nm[nl] == 0 && str_eq(nm, name)) found = base + st_value;
        }
    }
    if (found && !maps_scan(lib, found & ~1u)) found = 0;   /* fail closed: must be mapped code */
done:
    sc3(SYS_close, fd, 0, 0);
    return found;
}

/* ---- SIGBUS guard (B2), copy of the real-camera probe (sonde_raw.c on_sigbus / garde_on) -------- */
#define HID __attribute__((visibility("hidden")))
extern HID int rl_safe_ld32(uint32_t addr, uint32_t *out);
extern HID int rl_safe_st32(uint32_t addr, uint32_t val);
extern HID int rl_safe_st2(uint32_t a1, uint32_t v1, uint32_t a2, uint32_t v2);
extern HID const char rl_safe_ld_insn[], rl_safe_st_insn[], rl_safe_st2_insn_a[], rl_safe_st2_insn_b[];
extern HID const char rl_safe_fix[], rl_sig_restorer[];

static void on_sigbus(int sig, void *info, void *uc) {
    uint32_t *pc = (uint32_t *)((char *)uc + 92);   /* ucontext ARM: sigcontext.arm_pc */
    uint32_t v = *pc & ~1u;
    (void)sig; (void)info;
    if (v == ((uint32_t)rl_safe_ld_insn & ~1u) || v == ((uint32_t)rl_safe_st_insn & ~1u) ||
        v == ((uint32_t)rl_safe_st2_insn_a & ~1u) || v == ((uint32_t)rl_safe_st2_insn_b & ~1u)) {
        *pc = (uint32_t)rl_safe_fix & ~1u;
        S->faults++;
        S->fault_seen = 1;
        return;
    }
    S->faults_other++;                               /* not ours: Sony's handler back, the fault replays there */
    sc6(SYS_rt_sigaction, 7 /* SIGBUS */, (long)S->sig_old, 0, 8, 0, 0);
}
/* Installed while one /dev/mem page is mapped (under dm_lock), removed with it ; SIGBUS unblocked for the
 * calling thread only (a blocked synchronous SIGBUS would kill im.elf). */
static int guard_on(void) {
    uint32_t act[5], old[5] = { 0, 0, 0, 0, 0 }, set[2] = { 1u << (7 - 1), 0 }, i;
    act[0] = (uint32_t)on_sigbus;
    act[1] = 4u | 0x04000000u;                      /* SA_SIGINFO | SA_RESTORER */
    act[2] = (uint32_t)rl_sig_restorer;
    act[3] = 0; act[4] = 0;
    S->mask_old[0] = S->mask_old[1] = 0;
    if (sc6(SYS_rt_sigprocmask, 1 /* SIG_UNBLOCK */, (long)set, (long)S->mask_old, 8, 0, 0) != 0) return -1;
    if (sc6(SYS_rt_sigaction, 7, (long)act, (long)old, 8, 0, 0) != 0) {
        sc6(SYS_rt_sigprocmask, 2 /* SIG_SETMASK */, (long)S->mask_old, 0, 8, 0, 0);
        return -1;
    }
    if (old[0] != (uint32_t)on_sigbus) { for (i = 0; i < 5u; i++) S->sig_old[i] = old[i]; S->sig_saved = 1; }
    return 0;
}
static void guard_off(void) {
    if (S->sig_saved) sc6(SYS_rt_sigaction, 7, (long)S->sig_old, 0, 8, 0, 0);
    sc6(SYS_rt_sigprocmask, 2, (long)S->mask_old, 0, 8, 0, 0);
}

/* ---- /dev/mem helpers ---------------------------------------------------------------------- */
/* One /dev/mem page mapped at a time in the whole mod (rule of the cockpit): a lock taken by devmem_map and
 * given back by devmem_unmap. Modes: DM_RO read only O_SYNC (as the probe), DM_RW_IO read-write O_SYNC
 * (registers, header page read by the SD DMA), DM_RW_CACHED read-write WITHOUT O_SYNC (F2 code: same cached
 * view as the one av-cam executes, B1), VA with the I-cache colour of 0x639afc24 imposed (bits 15..12 = 0xF).
 * After a caught fault only the F2 removal may still map (allow_after_fault). */
enum { DM_RO = 0, DM_RW_IO, DM_RW_CACHED };
#define F2_COLOUR 0xf000u
static const uint32_t COLOUR_HINTS[5] = { 0x5e00f000u, 0x5d00f000u, 0x5c00f000u, 0x4e00f000u, 0x4d00f000u };
static long devmem_map(uint32_t pg, int mode, int allow_after_fault) {
    long fd, m = -1;
    uint32_t w = 0, k;
    if (S->fault_seen && !allow_after_fault) return -1;
    while (__atomic_exchange_n(&S->dm_lock, 1u, __ATOMIC_ACQ_REL)) { if (++w > 2000u) return -1; sleep_ms(1); }
    fd = sc3(SYS_open, (long)"/dev/mem", mode == DM_RO ? (O_RDONLY | O_SYNC) : mode == DM_RW_IO ? (O_RDWR | O_SYNC) : O_RDWR, 0);
    if (fd < 0) { __atomic_store_n(&S->dm_lock, 0u, __ATOMIC_RELEASE); return -1; }
    if (mode != DM_RW_CACHED) {
        m = sc6(SYS_mmap2, 0, 4096, mode == DM_RO ? 1 : 3, 1 /* MAP_SHARED */, fd, (long)pg);
        if (is_err(m)) m = -1;
    } else {
        for (k = 0; k < 5u && m == -1; k++) {        /* hint only, never MAP_FIXED ; checked after */
            long t = sc6(SYS_mmap2, (long)COLOUR_HINTS[k], 4096, 3, 1, fd, (long)pg);
            if (is_err(t)) continue;
            if (((uint32_t)t & 0xf000u) == F2_COLOUR) m = t;
            else sc3(SYS_munmap, t, 4096, 0);
        }
        if (m == -1) log1("f2_colour_refused", 0);
    }
    sc3(SYS_close, fd, 0, 0);
    if (m == -1) { __atomic_store_n(&S->dm_lock, 0u, __ATOMIC_RELEASE); return -1; }
    if (guard_on() != 0) {
        sc3(SYS_munmap, m, 4096, 0);
        __atomic_store_n(&S->dm_lock, 0u, __ATOMIC_RELEASE);
        log1("guard_on_failed", 0);
        return -1;
    }
    return m;
}
static void devmem_unmap(long m) {
    guard_off();
    sc3(SYS_munmap, m, 4096, 0);
    __atomic_store_n(&S->dm_lock, 0u, __ATOMIC_RELEASE);
}
/* Guarded word access: 0 ok, -1 SIGBUS (counted, fault_seen set by the handler). */
static int dm_rd(long m, uint32_t off, uint32_t *v) { *v = 0; return rl_safe_ld32((uint32_t)m + off, v); }
static int dm_wr(long m, uint32_t off, uint32_t v) { return rl_safe_st32((uint32_t)m + off, v); }

static uint32_t oril_fnv(void) {
    long m = devmem_map(PG_ORIL, DM_RO, 0);
    uint32_t h = 0x811c9dc5u, o, w, i, bad = 0;
    if (m == -1) return 0;
    for (o = 0; o < 0xd8u && !bad; o += 4u) {
        if (dm_rd(m, o, &w)) { bad = 1; break; }
        for (i = 0; i < 4u; i++) { h ^= (w >> (8u * i)) & 0xffu; h *= 0x01000193u; }
    }
    devmem_unmap(m);
    return bad ? 0 : h;
}

/* /proc/udm/dmm_units is never read (Sony's reader has no lock: kernel crash seen in the emulator, rule of
 * 05/12). The ring comes from a reservation with a return code (ring_get). */

/* /proc/interrupts: total count of one IRQ over all CPU columns (0 if absent). V26: the end of W0 reaches
 * Linux as IRQ 36 (CamPig0) through the CamPig state bits 25 / 27 ; if that line is level-triggered and the
 * end bit is not acked, it fires again and again (recording collapsed in the emulator) -> storm guard. */
static uint32_t irq_count(uint32_t irq) {
    long fd = sc3(SYS_open, (long)"/proc/interrupts", O_RDONLY, 0);
    long bm = sc6(SYS_mmap2, 0, 4096, 3, 0x22, -1, 0);
    char *buf = (char *)bm, line[200];
    int lp = 0, n, i;
    uint32_t res = 0, found = 0;
    if (fd < 0 || is_err(bm)) { if (fd >= 0) sc3(SYS_close, fd, 0, 0); if (!is_err(bm)) sc3(SYS_munmap, bm, 4096, 0); return 0; }
    while (!found && (n = (int)sc3(SYS_read, fd, (long)buf, 4096)) > 0) {
        for (i = 0; i < n && !found; i++) {
            if (buf[i] != '\n') { if (lp < (int)sizeof line - 1) line[lp++] = buf[i]; continue; }
            line[lp] = 0; lp = 0;
            {
                const char *p = line; uint32_t v = 0; int d = 0;
                while (*p == ' ') p++;
                while (*p >= '0' && *p <= '9') { v = v * 10u + (uint32_t)(*p - '0'); p++; d++; }
                if (!d || *p != ':' || v != irq) continue;
                p++;
                for (;;) {            /* one number per CPU, then the controller name */
                    uint32_t c = 0; int k = 0;
                    while (*p == ' ') p++;
                    while (*p >= '0' && *p <= '9') { c = c * 10u + (uint32_t)(*p - '0'); p++; k++; }
                    if (!k) break;
                    res += c;
                }
                found = 1;
            }
        }
    }
    sc3(SYS_close, fd, 0, 0);
    sc3(SYS_munmap, bm, 4096, 0);
    return res;
}
#ifdef RL_V62
/* v6.2: IRQ a returned, IRQ b in *ob, from one read of /proc/interrupts (the watch thread reads both every 100 ms). */
static uint32_t irq_count2(uint32_t a, uint32_t b, uint32_t *ob) {
    long fd = sc3(SYS_open, (long)"/proc/interrupts", O_RDONLY, 0);
    long bm = sc6(SYS_mmap2, 0, 4096, 3, 0x22, -1, 0);
    char *buf = (char *)bm, line[200];
    int lp = 0, n, i;
    uint32_t ra = 0, rb = 0, found = 0;
    *ob = 0;
    if (fd < 0 || is_err(bm)) { if (fd >= 0) sc3(SYS_close, fd, 0, 0); if (!is_err(bm)) sc3(SYS_munmap, bm, 4096, 0); return 0; }
    while (found != 3u && (n = (int)sc3(SYS_read, fd, (long)buf, 4096)) > 0) {
        for (i = 0; i < n && found != 3u; i++) {
            if (buf[i] != '\n') { if (lp < (int)sizeof line - 1) line[lp++] = buf[i]; continue; }
            line[lp] = 0; lp = 0;
            {
                const char *p = line; uint32_t v = 0, res = 0; int d = 0;
                while (*p == ' ') p++;
                while (*p >= '0' && *p <= '9') { v = v * 10u + (uint32_t)(*p - '0'); p++; d++; }
                if (!d || *p != ':' || (v != a && v != b)) continue;
                p++;
                for (;;) {
                    uint32_t c = 0; int k = 0;
                    while (*p == ' ') p++;
                    while (*p >= '0' && *p <= '9') { c = c * 10u + (uint32_t)(*p - '0'); p++; k++; }
                    if (!k) break;
                    res += c;
                }
                if (v == a) { ra = res; found |= 1u; } else { rb = res; found |= 2u; }
            }
        }
    }
    sc3(SYS_close, fd, 0, 0);
    sc3(SYS_munmap, bm, 4096, 0);
    *ob = rb;
    return ra;
}
#endif

/* Physical address of one of our own pages (Linux 3.0: pagemap gives the PFN, bits 0..54, bit 63 present). */
static uint32_t page_pa_of(uint32_t va) {
    long fd = sc3(SYS_open, (long)"/proc/self/pagemap", O_RDONLY, 0);
    uint32_t e[2] = { 0, 0 };
    if (fd < 0) return 0;
    if (sc3(SYS_lseek, fd, (long)((va >> 12) * 8u), 0) < 0 || sc3(SYS_read, fd, (long)e, 8) != 8) e[1] = 0;
    sc3(SYS_close, fd, 0, 0);
    if (!(e[1] & 0x80000000u) || (e[1] & 0x007fffffu)) return 0;   /* not present, or PFN above 4 GiB */
    return e[0] << 12;
}

static long cacheflush(uint32_t a, uint32_t b) { return sc3(SYS_cacheflush, (long)a, (long)b, 0); }

static void say(const char *msg) {
    lbuf l; long fd;
    l.n = 0; ls(&l, msg); lflush(&l);
    fd = sc3(SYS_open, (long)"/tmp_bt/mods/rawlive.txt", O_WRONLY | O_CREAT | 01000 /* O_TRUNC */, 0644);
    if (fd >= 0) { sc3(SYS_write, fd, (long)l.b, l.n); sc3(SYS_close, fd, 0, 0); }
}
#define MSG_W0_STUCK "RawLive : le capteur RAW ne s'est pas arrete. Ne prends pas de photo. Eteins la camera, enleve la batterie 10 secondes, rallume."
#define MSG_HOOK_STALE "RawLive : crochet encore vu apres retrait. Ne prends pas de photo. Eteins la camera, enleve la batterie 10 secondes, rallume."

static void set_geometry(uint32_t lines) {
    S->lines = lines;
    S->frame_bytes = S->lb * lines;                            /* 2016 x 1134 = 2 286 144: not a sector multiple */
    S->frame_stored = (S->frame_bytes + 511u) & ~511u;              /* zone rounded up to 512 (V22), stays in our slot */
    if (S->sh) { S->sh->lines = lines; S->sh->rdc_blocks = S->lb * lines / 32u - 1u;
#ifdef RL_INH
                 S->sh->in_h = lines;   /* v4.4 H: input block height follows the lines, as Sony */
#endif
    }
}

/* ---- ring unit ------------------------------------------------------------------------------- */
static uint32_t ring_get(void) {
    const char *L = "/usr/lib/libInfraMediaCommon.so";
    uint32_t a_alloc = resolve(L, "mcmn_dmm_alloc"), a_ext = resolve(L, "mcmn_dmm_getextent"), a_free = resolve(L, "mcmn_dmm_free");
    void *obj = 0;
    rl_zone e = { 0, 0 };
    int rc = -1;
    if (a_alloc && a_ext && a_free) {
        rc = ((dmm_alloc_t)a_alloc)(DMM_UNIT_RAW, 0, &obj);
        if (rc == 0 && obj) {
            rc = ((dmm_extent_t)a_ext)(obj, 0, &e);
            if (rc != 0 || !e.phys || (e.phys & 0xfffu) || e.size < RING_MIN) { ((dmm_free_t)a_free)(obj); rc = -1; obj = 0; }
        }
    }
    { lbuf l; l.n = 0; ls(&l, "dmm_unit"); lkx(&l, "unit", DMM_UNIT_RAW); lkx(&l, "rc", (uint32_t)rc);
      lkx(&l, "phys", e.phys); lkx(&l, "size", e.size); lflush(&l); }
    if (rc == 0 && obj) {
        S->dmm_obj = (uint32_t)obj; S->dmm_free = a_free; S->ring_from_dmm = 1; S->ring_base = e.phys;
        return e.size;
    }
#if RL_EMU
    S->ring_from_dmm = 0; S->ring_base = RING_BASE_EMU;   /* emulator only, not read from dmm_units */
    return RING_SIZE_EMU;
#else
    return 0;
#endif
}
static void ring_put(void) {
    if (S->dmm_obj && S->dmm_free) log1("dmm_free_rc", (uint32_t)((dmm_free_t)S->dmm_free)((void *)S->dmm_obj));
    S->dmm_obj = 0;
}

/* ---- stub page and F2 patch -------------------------------------------------------------------- */
/* B7: the page is a MAP_SHARED page of a tmpfs file (/tmp_bt is a 1 MiB tmpfs, no swap): the page belongs
 * to the file, not to im.elf, and stays where av-cam may jump until the reboot even if im.elf exits. The
 * file is reused (never truncated, never removed): the same physical page at every ON. */
static int stub_page_init(void) {
    long fd = sc3(SYS_open, (long)STUB_FILE, O_RDWR | O_CREAT, 0600), m;
    uint32_t i, n = (uint32_t)(rl_stub_blob_end - rl_stub_blob);
    if (fd < 0) return -1;
    if (n == 0 || n > RL_SH_OFF) { sc3(SYS_close, fd, 0, 0); return -2; }
    if (sc3(SYS_ftruncate, fd, 4096, 0) != 0) { sc3(SYS_close, fd, 0, 0); return -5; }
    m = sc6(SYS_mmap2, 0, 4096, 3, 1 /* MAP_SHARED */, fd, 0);
    sc3(SYS_close, fd, 0, 0);
    if (is_err(m)) return -6;
    for (i = 0; i < 4096u; i++) ((volatile uint8_t *)m)[i] = 0;          /* fault the page in */
    if (sc3(SYS_mlock, m, 4096, 0) != 0) return -3;
    S->page = (volatile uint8_t *)m;
    S->page_pa = page_pa_of((uint32_t)m);
    if (!S->page_pa || S->page_pa >= 0x14000000u) return -4;            /* must be Linux lowmem (linear map) */
    for (i = 0; i < n; i++) S->page[i] = rl_stub_blob[i];
    S->sh = (rl_shared *)(uintptr_t)((uint32_t)m + RL_SH_OFF);
    return 0;
}

static void shared_init(void) {
    rl_shared *sh = S->sh;
    uint32_t i;
    sh->magic = 0;
    DSB();
    sh->version = RL_SH_VERSION;
    sh->pig = IO_PIG; sh->aif = IO_AIF;                   /* informative: the stub uses its own constants */
    sh->orig_cont = F2_CONT;
    sh->orig_r3 = F2_ADDPC + S->f2_lit0;   /* literal at 0x639afc48, read in place (r3 after add r3,pc) */
    sh->orig_r2 = S->f2_lit1;              /* literal at 0x639afc4c */
    sh->target_id = TARGET_ID;
    sh->line_bytes = S->lb;
    sh->lines = S->lines;
#ifdef RL_INH
    sh->in_h = S->lines;                            /* v4.4 H: input block height = lines (V39) */
#endif
    sh->rdc_blocks = S->lb * S->lines / 32u - 1u;   /* 0x11711 for 2016 x 1134, 0xC5DB for 2016 x 804 (V39) */
    sh->clk_val = 0;                                      /* 0x1C0 untouched, as Sony (V39) */
    sh->curve[0] = CURVE0; sh->curve[1] = CURVE1; sh->curve[2] = CURVE2; sh->curve[3] = CURVE3;
    sh->rdc_430 = 0x30000u; sh->rdc_434 = 0x28A0u;
    sh->stop_w1_path = 1;                                 /* SNAP_004: W1 path (bit 4) off at W0 start */
    sh->raw_type = S->raw_type; sh->phase = RL_PH_IDLE; sh->prep_pa = 0; sh->frames_prepared = 0; sh->start_refused = 0;
    sh->step = 2;                                         /* set by the writer after measuring the rate */
#ifdef RL_V46
    sh->busy_trip = 4;                                    /* v4.6: 4 starts in a row (about 170 ms at 24 Hz) */
#else
    sh->busy_trip = 2;
#endif
    sh->nslots = S->nslots;
    for (i = 0; i < RL_MAX_SLOTS; i++) {
        sh->slot_pa[i] = i < S->nslots ? S->ring_base + i * S->slot_stride : 0;
        sh->slot_state[i] = RL_SLOT_FREE; sh->slot_seq[i] = 0; sh->slot_lost_before[i] = 0;
    }
    sh->ring_lo = S->nslots ? S->ring_base : 0;
    sh->ring_hi = S->nslots ? S->ring_base + S->nslots * S->slot_stride : 0;   /* header zone excluded */
    sh->cur_slot = 0xffffffffu;
    sh->arm = 0;
    sh->state = RL_ST_IDLE;
    sh->calls = sh->calls_target = sh->frames_armed = sh->frames_done = 0;
    sh->lost_ring = sh->lost_busy = sh->lost_nodone = sh->seq = sh->lost_pending = 0;
    sh->saved_valid = 0; sh->clean_wait = 0; sh->next_hint = 0; sh->div = 0; sh->skipped = 0;
    sh->busy_run = 0; sh->w0_stuck = 0; sh->guard_trip = 0;
    sh->pipeline = 0; sh->prep_poll = sh->prep_late = sh->miss_prep = sh->in_frame = sh->reent = 0;
    sh->run_seen = 0; sh->polls = 0;
    /* type 0: the real camera wrote 1133 lines with +0x3AC = 1133 (C0006): one more asked, it lands in the
     * spare line if not needed. Type 2 keeps Sony's lines - 1 (V39, RAWLOOP C001 clean 2016 x 1134): the RDC
     * block count is set for `lines`, a W0 asking one line more might never end. */
#ifdef RL_V46
    sh->h_plus = 0;                                 /* v4.6: v3.1 exactly, +0x3AC = lines - 1 */
#else
    sh->h_plus = S->raw_type == RL_TYPE_RAW16 ? 1u : 0u;
#endif
    for (i = 0; i < RL_MAX_SLOTS; i++) { sh->slot_flag[i] = 0; sh->slot_a390[i] = 0; }
    sh->max_armed = 0; sh->max_seq = 0; sh->hb_limit = 0; sh->hb_seen = sh->hb; sh->hb_age = 0;
    sh->clk_was_on = 0; sh->stop_phase = 0; sh->stop_tries = 0; sh->first_busy = 0;
#ifdef RL_SERIE
    sh->in_h = S->lines;                            /* not read by the SERIE stub */
    sh->rdcfix = S->try_fix ? 1u : 0u;              /* 0 or 1 only, checked again by the stub at arm */
#ifdef RL_V47
    sh->rb478 = sh->rbC68 = sh->p038_start = sh->v47_starts = 0;
#endif
#ifdef RL_V48
    sh->v48_mode = S->serie_k < SERIE_N ? SERIE_MODE[S->serie_k] : 0u;   /* 0 is refused by the stub at arm */
    sh->p478_pre = sh->pC68_pre = sh->p478_take = sh->pC68_take = sh->p038_take = sh->take_done = sh->relances = 0;
#endif
#ifdef RL_V49
    sh->busy_trip = V49_BUSY_TRIP;                  /* checked by the stub: 1 .. 3 */
    sh->w1_pass = V49_W1_PASS;                      /* checked by the stub: 2 or 3 */
    sh->pass_left = sh->w1_skip = sh->w1_skip_max = sh->w1_passed = sh->end_seen = sh->end_acks = 0;
#endif
#ifdef RL_V53B
    sh->v53_mode = 1u;                              /* mode B first ; 0 (V52 recipe) only after an abort, stub CLEANED */
    sh->v53_w1b = sh->v53_w1_ends = sh->v53_cur = sh->v53_view = sh->v53_p478_end = sh->v53_pC68_end = 0;
#endif
#ifdef RL_V55
    sh->v55_pipe = 0u;                              /* 2 id4 per view first ; Linux turns the pipeline on after 2 s stable */
    sh->v55_ptake = sh->v55_pbusy = sh->v55_pnoend = 0;
#endif
#endif
    DMB();
    sh->magic = RL_SH_MAGIC;
    DSB();
    cacheflush((uint32_t)S->page, (uint32_t)S->page + 4096u);
}

#define F2_OFF_W(k) (OFF_F2 + 4u * (k))
/* Read only (DM_RO, as the probe): the 8 bytes and the 2 literals. 1 = stock, 0 = other bytes, -1 = map or fault. */
static int f2_check_stock(void) {
    long m = devmem_map(PG_F2, DM_RO, 0);
    uint32_t w0, w1, l0, l1;
    int bad;
    if (m == -1) return -1;
    bad = dm_rd(m, F2_OFF_W(0), &w0) | dm_rd(m, F2_OFF_W(1), &w1) | dm_rd(m, F2_OFF_W(9), &l0) | dm_rd(m, F2_OFF_W(10), &l1);
    devmem_unmap(m);
    if (bad) return -1;
    S->f2_lit0 = l0; S->f2_lit1 = l1;
    { lbuf l; l.n = 0; ls(&l, "f2_read_only"); lkx(&l, "w0", w0); lkx(&l, "w1", w1); lkx(&l, "lit0", l0); lkx(&l, "lit1", l1); lflush(&l); }
    return (w0 == F2_W0 && w1 == F2_W1 && l0 == F2_LIT0 && l1 == F2_LIT1) ? 1 : 0;
}
/* Write both words of F2 through the cached, coloured view, back to back (no barrier between), then clean /
 * invalidate the 32-byte line. patch = 1: from stock only, address word first, jump word second.
 * patch = 0 (removal): from any mix of stock / patched words, jump word first, address second.
 * 0 ok, -1 map, -2 unexpected bytes (nothing written), -3 fault, -4 readback. */
static int f2_write(int patch, int allow_after_fault) {
    long m = devmem_map(PG_F2, DM_RW_CACHED, allow_after_fault), cf;
    uint32_t va1 = (S->page_pa + KVA_OFF) | 1u, w0 = 0, w1 = 0, l0 = 0, l1 = 0, line, a1, v1, a2, v2;
    int rc = 0;
    if (m == -1) return -1;
    S->f2_bit12 = (uint32_t)m & 0xf000u;
    if (dm_rd(m, F2_OFF_W(0), &w0) | dm_rd(m, F2_OFF_W(1), &w1) | dm_rd(m, F2_OFF_W(9), &l0) | dm_rd(m, F2_OFF_W(10), &l1)) rc = -3;
    else if (l0 != F2_LIT0 || l1 != F2_LIT1) rc = -2;
    else if (patch && (w0 != F2_W0 || w1 != F2_W1)) rc = -2;                       /* re-checked under this mapping */
    else if (!patch && !((w0 == F2_W0 || w0 == PATCH_W0) && (w1 == F2_W1 || w1 == va1))) rc = -2;
    if (!rc) {
        if (patch) { a1 = F2_OFF_W(1); v1 = va1; a2 = F2_OFF_W(0); v2 = PATCH_W0; S->patch_tried = 1; }
        else { a1 = F2_OFF_W(0); v1 = F2_W0; a2 = F2_OFF_W(1); v2 = F2_W1; }
        if (rl_safe_st2((uint32_t)m + a1, v1, (uint32_t)m + a2, v2)) rc = -3;
        DSB();
        line = ((uint32_t)m + OFF_F2) & ~31u;             /* the 8 bytes sit in one 32-byte line (0x639afc20) */
        cf = cacheflush(line, line + 32u);
        if (cf != 0) log1("f2_cacheflush_rc", (uint32_t)cf);
        if (!rc && (dm_rd(m, a1, &w0) | dm_rd(m, a2, &w1))) rc = -3;
        if (!rc && (w0 != v1 || w1 != v2)) rc = -4;
    }
    devmem_unmap(m);
    return rc;
}
static int f2_patch(void) {
    int rc = f2_write(1, 0);
    if (rc == 0 || S->patch_tried) S->patched = 1;        /* something may be written: removal mandatory */
    return rc;
}
/* Removal: up to 3 tries ; allowed even after a caught fault. */
static int f2_unpatch(void) {
    uint32_t t;
    int rc = -1;
    for (t = 0; t < 3u && rc != 0; t++) {
        rc = f2_write(0, 1);
        if (rc != 0) { log1("unpatch_try_failed", (uint32_t)rc); sleep_ms(20); }
    }
    if (rc == 0) S->patched = 0;
    return rc;
}
/* B1 proof on the silicon: "calls" (every F2 call, about 1000 per second) must move within 100 ms of the pose. */
static int hook_seen_after_patch(void) {
    uint32_t c0 = S->sh->calls, i;
    for (i = 0; i < 20u; i++) { sleep_ms(5); if (S->sh->calls != c0) { log1("hook_seen_ms", (i + 1u) * 5u); return 1; } }
    return 0;
}
/* ... and must stop moving after the removal: checked at 50 ms, 250 ms and 1 s ; one extra cacheflush of the
 * line if it still moves at 50 ms. 1 = removal proven. */
static int hook_gone_after_unpatch(void) {
    uint32_t base, ok = 1;
    sleep_ms(10);
    base = S->sh->calls;
    sleep_ms(40);
    if (S->sh->calls != base) {
        long m = devmem_map(PG_F2, DM_RW_CACHED, 1);
        log1("hook_still_seen_50ms", S->sh->calls - base);
        if (m != -1) { uint32_t line = ((uint32_t)m + OFF_F2) & ~31u; cacheflush(line, line + 32u); devmem_unmap(m); }
        sleep_ms(10);
        base = S->sh->calls;
    }
    sleep_ms(200);
    if (S->sh->calls != base) { ok = 0; log1("hook_still_seen_250ms", S->sh->calls - base); }
    sleep_ms(750);
    if (S->sh->calls != base) { ok = 0; log1("hook_still_seen_1s", S->sh->calls - base); }
    if (ok) log1("hook_gone_proven", base);
    return (int)ok;
}

/* Registers put back from Linux only if the stub never got the chance (no frame after arm = 0).
 * B5: V46 §3.2 from Linux ; if W0 does not stop, NOTHING is written back (no W0 address or geometry, no
 * switch, no RDC) ; the end flag is acked and the last slot marked like the stub does. */
static void force_restore(void) {
    static const uint32_t pl[RL_SAVE_PIG_N] = RL_SAVE_LIST;
    static const uint32_t al[RL_SAVE_AIF_N] = RL_SAVE_AIF_LIST;
    rl_shared *sh = S->sh;
    long m;
    uint32_t i, ctl = 0, run = 0, st = 0, busy, stopped = 0, cur;
    int bad = 0;
    if (!sh->saved_valid) { log1("force_restore_nothing_saved", 0); return; }
#ifdef RL_V67
    {   /* v6.7 (audit V66 #4): the route 0x478 is read FIRST, read only ; if it is no longer ours (0x10100 / 0x10101) Sony has
         * reconfigured and may be using W0 in its new mode: nothing at all is written (no W0 stop, no FIFO, no ack, no path),
         * the state is FORCED and the screen asks to switch off and remove the battery */
        uint32_t r478 = 0;
        long mp = devmem_map(0xf3000u, DM_RO, 0);
        if (mp != -1) { if (dm_rd(mp, 0x478u, &r478)) r478 = 0; devmem_unmap(mp); }
        if (r478 != 0x10100u && r478 != 0x10101u) {
            S->v67_fr_skip++;
            log1("v67_force_restore_route_not_ours_nothing_written", r478);
            sh->w0_stuck = 1;                      /* end of session: "ETEINS CAMERA. RETIRE L'ACCU" (V66 #13 path) */
            sh->state = RL_ST_FORCED;
            say(MSG_W0_STUCK);
            return;
        }
    }
#endif
    if ((m = devmem_map(0xf3002u, DM_RW_IO, 0)) == -1) { sh->w0_stuck = 1; log1("force_restore_no_aif_page", 0); say(MSG_W0_STUCK); return; }
    bad |= dm_rd(m, 0x380u, &ctl) | dm_rd(m, 0x384u, &run) | dm_rd(m, 0x000u, &st);
    busy = bad || (ctl & 1u) || (run & 0x80000000u);
    if (busy && !bad) {                                 /* pbl_aif_stop: repeat off, start off, stop request */
        uint32_t v;
        stopped = 1;
        bad |= dm_rd(m, 0x384u, &v) | dm_wr(m, 0x384u, v & ~1u);
        bad |= dm_rd(m, 0x380u, &v) | dm_wr(m, 0x380u, v & ~1u);
        bad |= dm_rd(m, 0x384u, &v) | dm_wr(m, 0x384u, v | 0x40000000u);
        for (i = 0; i < 21u && !bad; i++) {
            sleep_ms(1);
            bad |= dm_rd(m, 0x384u, &run);
            if (!(run & 0x80000000u)) { busy = 0; break; }
        }
        if (!busy && !bad) bad |= dm_rd(m, 0x388u, &v) | dm_wr(m, 0x388u, v | 0x80000000u);   /* FIFO */
    }
    { lbuf l; l.n = 0; ls(&l, "force_restore_w0"); lkx(&l, "ctl", ctl); lkx(&l, "run", run); lkv(&l, "busy", busy);
      lkv(&l, "stop_asked", stopped); lkv(&l, "fault", (uint32_t)bad); lflush(&l); }
    if (busy || bad) {
        devmem_unmap(m);
#ifdef RL_V48
        if ((m = devmem_map(0xf3000u, DM_RW_IO, 0)) != -1) {   /* v4.8: routing registers only, never W0 */
            dm_wr(m, 0x478u, sh->saved_pig[RL_SAVE_I478]);
            dm_wr(m, 0xC68u, sh->saved_pig[RL_SAVE_IC68]);
            devmem_unmap(m);
        }
#endif
        sh->w0_stuck = 1;
        sh->state = RL_ST_FORCED;
        log1("w0_stuck_reboot_needed", 1);
        say(MSG_W0_STUCK);
        return;
    }
    if (st & 0x1000u) dm_wr(m, 0x000u, 0x1000u);           /* ack, as the stub */
    cur = sh->cur_slot;
    if (cur < RL_MAX_SLOTS) { sh->slot_state[cur] = ((st & 0x1000u) && !stopped && sh->phase == RL_PH_STARTED) ? RL_SLOT_FILLED : RL_SLOT_FREE; sh->cur_slot = 0xffffffffu; }
    sh->phase = RL_PH_IDLE;
#ifdef RL_V66
    {   /* v6.6 (audit V64 #11): if the route 0x478 is no longer ours (0x10100 / 0x10101), Sony has already reconfigured for
         * another mode (dial, menu): its new W0 geometry, RDC and input block must not be overwritten with the values saved
         * in movie standby ; only the ack above and the W1 path enables below are written */
        uint32_t r478 = 0;
        long mp;
        devmem_unmap(m);                           /* one /dev/mem page at a time (dm_lock) */
        mp = devmem_map(0xf3000u, DM_RO, 0);
        if (mp != -1) { if (dm_rd(mp, 0x478u, &r478)) r478 = 0; devmem_unmap(mp); }
        if (r478 != 0x10100u && r478 != 0x10101u) {
            log1("v66_force_restore_route_not_ours_saved_block_skipped", r478);
            if ((m = devmem_map(0xf3000u, DM_RW_IO, 0)) != -1) {
                dm_wr(m, 0x004u, 8u);
                if (!sh->clk_was_on) dm_wr(m, 0x00Cu, 8u);
                dm_wr(m, 0x17Cu, 0x38u & ~sh->saved_pig[RL_SAVE_I178]);
                dm_wr(m, 0x11Cu, 0x38u & ~sh->saved_pig[RL_SAVE_I118]);
                dm_wr(m, 0x104u, 0x1D5u & ~sh->saved_pig[RL_SAVE_I100]);
                dm_wr(m, 0x008u, 0x10u);
                dm_wr(m, 0x000u, 0x10u);
                devmem_unmap(m);
            }
            sh->state = RL_ST_FORCED;
            log1("force_restore", S->faults);
            return;
        }
        if ((m = devmem_map(0xf3002u, DM_RW_IO, 0)) == -1) { sh->state = RL_ST_FORCED; log1("v66_force_restore_aif_remap_failed", 0); return; }
    }
#endif
    for (i = 0; i < RL_SAVE_AIF_N; i++) dm_wr(m, al[i] & 0xfffu, al[i] == 0x380u ? (sh->saved_aif[i] & ~1u) : sh->saved_aif[i]);
    devmem_unmap(m);
    if ((m = devmem_map(0xf3010u, DM_RW_IO, 0)) != -1) {   /* RDC page */
        for (i = 0; i < RL_SAVE_PIG_N; i++) if (pl[i] >= 0x10000u && pl[i] < 0x11000u) dm_wr(m, pl[i] & 0xfffu, sh->saved_pig[i]);
        devmem_unmap(m);
    }
    if ((m = devmem_map(0xf3000u, DM_RW_IO, 0)) != -1) {   /* CamPig0 page: switch, then W0 path (W0 ended) */
        for (i = 0; i < RL_SAVE_PIG_N; i++) if (pl[i] < 0x1000u) dm_wr(m, pl[i] & 0xfffu, sh->saved_pig[i]);
#ifndef RL_V48
        if (st & 0x1000u) { dm_wr(m, 0x10404u & 0xfffu, 1u); }
#endif
        /* v4.8: that write hit CamPig0 +0x404 (page 0xF3000), not +0x10404 ; dropped: 0x10404 is in the save
         * list and was just given back on the RDC page 0xF3010 above, with Sony's own saved value */
        dm_wr(m, 0x004u, 8u);
        if (!sh->clk_was_on) dm_wr(m, 0x00Cu, 8u);
#ifdef RL_V49
        /* v4.9: clear registers of the set / clear pairs, touched bits only ; then W1 path on (CamAif::Start) */
        dm_wr(m, 0x17Cu, 0x38u & ~sh->saved_pig[RL_SAVE_I178]);
        dm_wr(m, 0x11Cu, 0x38u & ~sh->saved_pig[RL_SAVE_I118]);
        dm_wr(m, 0x104u, 0x1D5u & ~sh->saved_pig[RL_SAVE_I100]);
        dm_wr(m, 0x008u, 0x10u);
        dm_wr(m, 0x000u, 0x10u);
#endif
        devmem_unmap(m);
    }
    sh->state = RL_ST_FORCED;
    log1("force_restore", S->faults);
}

/* ---- writer ---------------------------------------------------------------------------------- */
static void put_dec(char *o, uint32_t v, int digits) { int i; for (i = digits - 1; i >= 0; i--) { o[i] = (char)('0' + v % 10u); v /= 10u; } }
static const char *clip_dir(uint32_t c) {
    static const char b[] = "A:/RAWLIVE/C";
    int i;
    for (i = 0; b[i]; i++) S->path[i] = b[i];
    put_dec(S->path + i, c, 4); S->path[i + 4] = 0;
    return S->path;
}
static const char *clip_file(uint32_t c, uint32_t f) {
    int i;
    clip_dir(c);
    for (i = 0; S->path[i]; i++) {}
    S->path[i++] = '/'; S->path[i++] = 'F'; put_dec(S->path + i, f, 7); i += 7;
    S->path[i++] = '.'; S->path[i++] = 'R'; S->path[i++] = 'L'; S->path[i++] = 'F'; S->path[i] = 0;
    return S->path;
}

/* Card cluster and free space (Fsys_GetFreeSpace on drive 'A'). */
static int card_query(void) {
    uint32_t o[10], i, c;
    for (i = 0; i < 10u; i++) o[i] = 0;
    if (!S->getfree || S->getfree('A', o) != 0) return -1;
    c = o[3] * o[4];
    if (c < 512u || c > ALIGN_MAX || (c & (c - 1u))) return -2;
    S->cluster = c;
    S->free_clusters = o[1];
    return 0;
}
static int card_room(uint32_t size) {
    uint64_t need, free;
    if (!S->card_ok) return 0;                       /* cluster unknown: refuse (RELECTURE §4) */
#ifdef RL_SERIE
    if (S->card_untrusted) {                         /* v4.5: free space unreadable, card write proven */
        if (!S->serie_budget) return 1;              /* card test itself: its write is the proof */
        return S->serie_bytes + S->bytes_written + size <= S->serie_budget;
    }
#endif
    if (card_query() != 0) return 0;
    free = (uint64_t)S->free_clusters * S->cluster;
    need = (uint64_t)size + CARD_RESERVE;
    return free >= need;
}

/* Header cadence: nearest standard rate within 0.3 %, else the measured one (mHz / 1000). */
static void rate_from_measure(uint32_t mhz) {
    static const uint32_t N[6] = { 24000u, 24u, 25u, 30000u, 30u, 50u }, D[6] = { 1001u, 1u, 1u, 1001u, 1u, 1u };
    static const uint32_t M[6] = { 23976u, 24000u, 25000u, 29970u, 30000u, 50000u };
    uint32_t i;
    for (i = 0; i < 6u; i++) {
        uint32_t d = mhz > M[i] ? mhz - M[i] : M[i] - mhz;
        if (d * 1000u <= M[i] * 3u) { S->fps_num = N[i]; S->fps_den = D[i]; return; }
    }
    S->fps_num = mhz ? mhz : 24000u; S->fps_den = mhz ? 1000u : 1001u;
}

/* v3.1 sentinel: first 64 bytes and the whole last line of a slot, written by Linux through an uncached
 * /dev/mem page before W0 may fill the slot, read back the same way before the card write. A word that no
 * longer matches has been written by W0 (nothing else writes the ring). */
#define SENT_HEAD 64u
static uint32_t sent_word(uint32_t off) { return 0x5E471E00u ^ (off * 0x9E3779B1u); }
/* write = 1: lay the pattern ; 0: count changed words. Returns changed words, or -1 on a map or fault. */
static int sent_region(uint32_t pa, uint32_t off, uint32_t len, int write) {
    uint32_t done = 0, chg = 0;
    while (done < len) {
        uint32_t a = pa + off + done, pg = a >> 12, po = a & 0xfffu, n = 4096u - po, k;
        long m;
        if (n > len - done) n = len - done;
        m = devmem_map(pg, write ? DM_RW_IO : DM_RO, 0);
        if (m == -1) return -1;
        for (k = 0; k < n; k += 4u) {
            uint32_t o = off + done + k, v;
            if (write) { if (dm_wr(m, po + k, sent_word(o))) { devmem_unmap(m); return -1; } }
            else { if (dm_rd(m, po + k, &v)) { devmem_unmap(m); return -1; } if (v != sent_word(o)) chg++; }
        }
        DSB();
        devmem_unmap(m);
        done += n;
    }
    return (int)chg;
}
/* v4.2 zones (real C0006: line 0 head and the whole last line stayed sentinel, lines 1..1132 real):
 * 0 head of line 0 (64 B, info), 1 line lines/2 and 2 line lines - 34 (512 B in the middle: the proof),
 * 3 last line (info: all lines useful), 4 spare line after the frame (info: one line too many). */
#define SENT_ZONE 512u
#define SENT_NZ   5u
#ifndef RL_V49
static uint32_t sent_off(uint32_t z, uint32_t *len) {
    uint32_t mid = (S->lb / 2u - SENT_ZONE / 2u) & ~3u, line;
    *len = SENT_ZONE;
    if (z == 0u) { *len = SENT_HEAD; return 0; }
    line = z == 1u ? S->lines / 2u : z == 2u ? S->lines - 34u : z == 3u ? S->lines - 1u : S->lines;
    return line * S->lb + mid;
}
#endif
#if defined(RL_V49)
/* v4.9 sparse sentinel (project rule: no large /dev/mem scan): 64 bytes at the start of every 32nd line (line 0
 * included: the head), the whole last line, 64 bytes of the spare line. About 4.4 KB per slot, 38 small zones. */
#define SP_STRIDE 32u
static uint32_t sp_nz(void) { return (S->lines + SP_STRIDE - 1u) / SP_STRIDE + 2u; }
static uint32_t sp_off(uint32_t z, uint32_t *len) {
    uint32_t ns = sp_nz() - 2u;
    *len = SENT_HEAD;
    if (z < ns) return z * SP_STRIDE * S->lb;
    if (z == ns) { *len = S->lb; return (S->lines - 1u) * S->lb; }
    return S->lines * S->lb;
}
static int sent_lay(uint32_t pa) {
    uint32_t z, len, off, nz = sp_nz();
    for (z = 0; z < nz; z++) { off = sp_off(z, &len); if (sent_region(pa, off, len, 1) < 0) return -1; }
    return 0;
}
#elif defined(RL_V46)
/* v4.6: C0006 lines 1..1132 are byte for byte RAW1_004 (Sony's RAW1-SNAP frame of 05:26, same memory): stale
 * memory, not W0. So the WHOLE frame and its spare line carry the sentinel: every word that differs on the card
 * was written after the arming. Same pattern by offset, so the zones of sent_check still read the same. */
static int sent_lay(uint32_t pa) { return sent_region(pa, 0, S->lb * (S->lines + 1u), 1) < 0 ? -1 : 0; }
/* changed words over the whole frame (lines + spare), first and last changed byte offset ; -1 read failed */
static int sent_scan(uint32_t pa, uint32_t *first, uint32_t *last) {
    uint32_t len = S->lb * (S->lines + 1u), done = 0, chg = 0;
    *first = 0xffffffffu; *last = 0xffffffffu;
    while (done < len) {
        uint32_t a = pa + done, po = a & 0xfffu, n = 4096u - po, k, v;
        long m;
        if (n > len - done) n = len - done;
        m = devmem_map(a >> 12, DM_RO, 0);
        if (m == -1) return -1;
        for (k = 0; k < n; k += 4u) {
            if (dm_rd(m, po + k, &v)) { devmem_unmap(m); return -1; }
            if (v != sent_word(done + k)) { chg++; if (*first == 0xffffffffu) *first = done + k; *last = done + k; }
        }
        devmem_unmap(m);
        done += n;
    }
    return (int)chg;
}
#else
static int sent_lay(uint32_t pa) {
    uint32_t z, len, off;
    for (z = 0; z < SENT_NZ; z++) { off = sent_off(z, &len); if (sent_region(pa, off, len, 1) < 0) return -1; }
    return 0;
}
#endif
#ifdef RL_V49
/* v4.9: flags HEAD (line 0 zone), TAIL (at least 3/4 of the 32-line zones), LAST (last line), OVER (spare line) ;
 * *chg = head words << 24 | zones changed << 16 | last-line words (255 max) << 8 | spare words ; 0xFF read failed.
 * *first / *last = first and last line whose zone changed (0xFFFFFFFF none). */
static uint32_t sent_check(uint32_t pa, uint32_t *chg, uint32_t *first, uint32_t *last) {
    uint32_t z, len, off, nz = sp_nz(), ns = nz - 2u, f = 0, zc = 0, h = 0, lw = 0, sw = 0;
    *first = *last = 0xffffffffu;
    for (z = 0; z < nz; z++) {
        int n;
        off = sp_off(z, &len);
        n = sent_region(pa, off, len, 0);
        if (n < 0) { *chg = 0xffffffffu; return 0; }
        if ((uint32_t)n * 4u >= (len / 4u) * 3u) {
            uint32_t line = z < ns ? z * SP_STRIDE : z == ns ? S->lines - 1u : S->lines;
            if (z < ns) zc++;
            if (z <= ns) { if (*first == 0xffffffffu) *first = line; *last = line; }
        }
        if (z == 0u) h = (uint32_t)n;
        else if (z == ns) lw = (uint32_t)n;
        else if (z == ns + 1u) sw = (uint32_t)n;
    }
    if (h >= 12u) f |= RL_SF_HEAD;
    if (zc * 4u >= ns * 3u) f |= RL_SF_TAIL;
    if (lw * 4u >= (S->lb / 4u) * 3u) f |= RL_SF_LAST;
    if (sw >= 12u) f |= RL_SF_OVER;
    *chg = (h << 24) | (zc << 16) | ((lw > 255u ? 255u : lw) << 8) | sw;
    return f;
}
#else
/* flags RL_SF_HEAD / TAIL (middle proof) / LAST / OVER ; *chg = changed words: head << 24 | mid1 << 16 |
 * mid2 << 8 | last (0xFF = read failed) */
static uint32_t sent_check(uint32_t pa, uint32_t *chg) {
    static const uint32_t FL[SENT_NZ] = { RL_SF_HEAD, RL_SF_TAIL, RL_SF_TAIL, RL_SF_LAST, RL_SF_OVER };
    uint32_t z, len, off, f = 0, c = 0;
    for (z = 0; z < SENT_NZ; z++) {
        int n;
        off = sent_off(z, &len);
        n = sent_region(pa, off, len, 0);
        if (z < 4u) c |= (n < 0 ? 0xFFu : (uint32_t)n & 0xFFu) << (24u - 8u * z);
        if (n >= 0 && (uint32_t)n * 4u >= (len / 4u) * 3u) f |= FL[z];
    }
    *chg = c;
    return f;
}
#endif

/* v4.4: read-only snapshot of W0 and the CamPig0 switch, from Linux, one /dev/mem page at a time (O_SYNC, SIGBUS
 * guard). Only offsets RAW1-SNAP already read on the real camera (SNAP_004: CamPig0 0x000, 0x008, 0x038, 0x100..0x1FC ;
 * AIF0 0x200..0x4FC). +0x390 - slot address = how far W0 got. Nothing written. */
static void snap_kx(lbuf *l, char c, uint32_t off, uint32_t v) {
    char n[5];
    n[0] = c; n[1] = "0123456789ABCDEF"[(off >> 8) & 15u]; n[2] = "0123456789ABCDEF"[(off >> 4) & 15u];
    n[3] = "0123456789ABCDEF"[off & 15u]; n[4] = 0;
    lkx(l, n, v);
}
static void w0_snap(const char *tag, uint32_t slot_pa) {
    static const uint16_t AO[13] = { 0x380, 0x384, 0x388, 0x38C, 0x390, 0x394, 0x398, 0x39C, 0x3A0, 0x3A4, 0x3A8, 0x3AC, 0x3B0 };
    static const uint16_t PO[8] = { 0x000, 0x008, 0x038, 0x118, 0x11C, 0x178, 0x17C, 0x1C0 };
    uint32_t a[13], q[8], k;
    long m;
    lbuf l;
    for (k = 0; k < 13u; k++) a[k] = 0xdeadbeefu;
    for (k = 0; k < 8u; k++) q[k] = 0xdeadbeefu;
    m = devmem_map(IO_AIF >> 12, DM_RO, 0);
    if (m != -1) { for (k = 0; k < 13u; k++) if (dm_rd(m, AO[k], &a[k])) { a[k] = 0xdeadbeefu; break; } devmem_unmap(m); }
    m = devmem_map(IO_PIG >> 12, DM_RO, 0);
    if (m != -1) { for (k = 0; k < 8u; k++) if (dm_rd(m, PO[k], &q[k])) { q[k] = 0xdeadbeefu; break; } devmem_unmap(m); }
    l.n = 0; ls(&l, tag); lkx(&l, "pa", slot_pa);
    lkv(&l, "done_bytes", (a[4] >= slot_pa && a[4] - slot_pa < 0x01000000u) ? a[4] - slot_pa : 0xffffffffu);
    for (k = 0; k < 13u; k++) {
        if (k == 8u) { lflush(&l); l.n = 0; ls(&l, tag); ls(&l, "_2"); }
        snap_kx(&l, 'a', AO[k], a[k]);
    }
    for (k = 0; k < 8u; k++) snap_kx(&l, 'p', PO[k], q[k]);
    lflush(&l);
}

#ifdef RL_V50
/* v5.0 (ETUDE-PLANTAGE-7, ETUDE-FILE-SONY): av-cam state read at each written view and once before arming, kept
 * in the RLF header (the RAM log is lost at the reboot). Same method as P5: /dev/mem DM_RO (O_SYNC, uncached), one
 * page mapped at a time, single aligned words, read only. PA = av-cam VA - 0x60000000.
 * Header areas, all free in V49 and covered by the CRC (computed again over bytes 0..4091 after them):
 *   3920..4091 (after miss[200], 43 words): this view, layout v50_take ;
 *   2816..3071 (after the a390 table, before RLX1): "RLM5", fails, 16 masks of this view, then the baseline (43 words) ;
 *   2176..2243 (after the 64 entries, before the a390 table): "RLB5", 16 masks of the baseline. */
#define V50_MAGIC   0x35564c52u   /* "RLV5" */
#define V50_MMAGIC  0x354d4c52u   /* "RLM5" */
#define V50_BMAGIC  0x35424c52u   /* "RLB5" */
#define V50_OFF     3920u
#define V50_MOFF    2816u
#define V50_BOFF    2176u
#define V50_N       43u
/* n words of page pg from off0, step bytes apart ; 0xFFFFFFFF where not read. Returns the words not read. */
static uint32_t v50_page(uint32_t pg, uint32_t off0, uint32_t n, uint32_t step, uint32_t *out) {
    uint32_t i;
    long m;
    for (i = 0; i < n; i++) out[i] = 0xffffffffu;
    if ((m = devmem_map(pg, DM_RO, 0)) == -1) return n;
    for (i = 0; i < n; i++) if (dm_rd(m, off0 + i * step, &out[i])) { out[i] = 0xffffffffu; break; }
    devmem_unmap(m);
    return n - i;
}
/* w[0] magic, w[1] kind << 24 | words not read, w[2] ms since arming, w[3] file index (0xFFFFFFFF baseline),
 * w[4] seq, w[5] IRQ 36, w[6] 0x641DCD90, w[7] 0x6452B5E0, w[8] 0x641DCD94, w[9] 0x641DCD98, w[10] word 0x64439E24
 * (0x64439E26 = bits 31..16), w[11] 0x643AE5F0, w[12] word 0x644997D0 (0x644997D1 = bits 15..8), w[13] word +8 of
 * entry 0x643AE598 + 0x2C x idx (+8, +9, +0xA ; 0xFFFFFFFF if idx > 15), w[14..24] 0x643AE598..0x643AE5C0,
 * w[25..33] 0x64354E18..0x64354E38, w[34..38] stub latch (seq, AIF +0x000 at the take, AIF +0x000 at the hook ack,
 * +0x10404, +0x10400, all before the ack), w[39] done, w[40] end_acks, w[41] lost_nodone, w[42] masks not 0.
 * mask[16]: word +0 of 0x641DCC10 + 0x18 x i. */
static void v50_take(uint32_t *w, uint32_t *mask, uint32_t kind, uint32_t file, uint32_t seq) {
    rl_shared *sh = S->sh;
    uint32_t bad = 0, i, idx, nz = 0;
    w[0] = V50_MAGIC;
    w[2] = S->t0_us ? (uint32_t)rl_udiv64(now_us() - S->t0_us, 1000u) : 0;
    w[3] = file; w[4] = seq;
    w[34] = sh->v50_seq; w[35] = sh->v50_st_take; w[36] = sh->v50_st_hook; w[37] = sh->v50_p10404; w[38] = sh->v50_p10400;
    w[39] = sh->frames_done; w[40] = sh->end_acks; w[41] = sh->lost_nodone;
    bad += v50_page(0x41DCu, 0xD90u, 1u, 4u, &w[6]);           /* end callbacks count */
    bad += v50_page(0x452Bu, 0x5E0u, 1u, 4u, &w[7]);           /* start callbacks head */
    bad += v50_page(0x41DCu, 0xD94u, 2u, 4u, &w[8]);           /* start / end ack masks */
    bad += v50_page(0x41DCu, 0xC10u, 16u, 0x18u, mask);
    bad += v50_page(0x4439u, 0xE24u, 1u, 4u, &w[10]);
    bad += v50_page(0x4499u, 0x7D0u, 1u, 4u, &w[12]);
    idx = w[12] == 0xffffffffu ? 0xffu : (w[12] >> 8) & 0xffu;
    bad += v50_page(0x43AEu, 0x598u, 11u, 4u, &w[14]);
    bad += v50_page(0x43AEu, 0x5F0u, 1u, 4u, &w[11]);
    if (idx <= 15u) bad += v50_page(0x43AEu, 0x5A0u + 0x2Cu * idx, 1u, 4u, &w[13]);
    else w[13] = 0xffffffffu;
    bad += v50_page(0x4354u, 0xE18u, 9u, 4u, &w[25]);
    w[5] = irq_count(36);
    for (i = 0; i < 16u; i++) if (mask[i] && mask[i] != 0xffffffffu) nz++;
    w[42] = nz;
    w[1] = (kind << 24) | (bad & 0xffffffu);
}
static void v50_put(uint8_t *o, const uint32_t *w, uint32_t n) {
    uint32_t i;
    for (i = 0; i < n; i++) { o[4 * i] = (uint8_t)w[i]; o[4 * i + 1] = (uint8_t)(w[i] >> 8); o[4 * i + 2] = (uint8_t)(w[i] >> 16); o[4 * i + 3] = (uint8_t)(w[i] >> 24); }
}
static void v50_header(uint8_t *o, uint32_t file, uint32_t seq) {
    uint32_t t[2], crc;
#ifdef RL_V66
    /* v6.6 (audit V64 #9): av-cam state read on 1 file in 10 (11 page mappings each) ; the other files carry the last reading,
     * kind 2 in w[1] bits 31..24, w[3] / w[4] = file and seq it was read at */
    uint32_t take = (file % 10u) == 0u || S->v50_view[0] != V50_MAGIC;
    if (take) v50_take(S->v50_view, S->v50_view_mask, 1u, file, seq);
    else S->v50_view[1] = (2u << 24) | (S->v50_view[1] & 0xffffffu);
#else
    v50_take(S->v50_view, S->v50_view_mask, 1u, file, seq);
#endif
    v50_put(o + V50_OFF, S->v50_view, V50_N);
    t[0] = V50_MMAGIC; t[1] = S->v50_view[1] & 0xffffffu;
    v50_put(o + V50_MOFF, t, 2u);
    v50_put(o + V50_MOFF + 8u, S->v50_view_mask, 16u);
    v50_put(o + V50_MOFF + 72u, S->v50_base, V50_N);           /* 2888..3059 */
    t[0] = V50_BMAGIC;
    v50_put(o + V50_BOFF, t, 1u);
    v50_put(o + V50_BOFF + 4u, S->v50_base_mask, 16u);         /* 2180..2243 */
    crc = rl_crc32(o, RL_HDR_PAGE - 4u);
    v50_put(o + RL_HDR_PAGE - 4u, &crc, 1u);
#ifdef RL_V66
    if (take)
#endif
    { lbuf l; l.n = 0; ls(&l, "v50_state"); lkv(&l, "file", file); lkv(&l, "fails", S->v50_view[1] & 0xffffffu);
      lkv(&l, "endcnt", S->v50_view[6]); lkv(&l, "starthead", S->v50_view[7]); lkx(&l, "dmm", S->v50_view[10]);
      lkx(&l, "st_take", S->v50_view[35]); lkx(&l, "st_hook", S->v50_view[36]); lkx(&l, "p10404", S->v50_view[37]); lflush(&l); }
}
#endif

#ifdef RL_V52
/* v5.2: burst test (one ON, 12 s): 2 s of views, 3 s with the stub disarmed (CLEANED, returns 0, writes nothing),
 * three times. Header bytes 2244..2303, 15 words, mHz = calls x 1000 per second, measured by Linux:
 *   w[0] "RL52", w[1] burst 1..3, w[2] 1 if written during a rest, w[3] ms since arming, w[4] id4 rate of the last
 *   500 ms window, w[5] id4 rate since the start of the current burst or rest, w[6] lowest window of this burst,
 *   w[7] id4 rate over the whole previous rest (0 in burst 1), w[8] last window of that rest, w[9] calls_target,
 *   w[10] frames_armed at this burst start, w[11] frames_armed now, w[12] IRQ 36 per s (last 0.5 s), w[13] id4 rate
 *   before arming, w[14] window rate when this file's view was first seen FILLED. */
static uint32_t v52_mhz(uint32_t dc, uint64_t dt) { return dt ? (uint32_t)rl_udiv64((uint64_t)dc * 1000000000u, dt) : 0; }
static void v52_header(uint8_t *o, uint32_t slot) {
    rl_shared *sh = S->sh;
    uint32_t w[V52_N];
    uint64_t t = now_us();
    w[0] = V52_MAGIC; w[1] = S->v52_burst + 1u; w[2] = S->v52_rest;
    w[3] = (uint32_t)rl_udiv64(t - S->t0_us, 1000u);
    w[4] = S->v52_rate_win; w[5] = v52_mhz(sh->calls_target - S->v52_c_phase, t - S->v52_t_phase);
    w[6] = S->v52_rate_min == 0xffffffffu ? 0u : S->v52_rate_min;
    w[7] = S->v52_rest_rate; w[8] = S->v52_rest_last; w[9] = sh->calls_target;
    w[10] = S->v52_armed0; w[11] = sh->frames_armed; w[12] = S->irq_last_rate; w[13] = S->rate_mhz;
    w[14] = slot < RL_MAX_SLOTS ? S->v52_slot_rate[slot] : 0u;
    v50_put(o + V52_OFF, w, V52_N);
}
static void v52_phase(uint64_t t) {
    S->v52_t_phase = t; S->v52_c_phase = S->sh->calls_target;
    S->v52_win_t = t; S->v52_win_c = S->v52_c_phase;
}
/* every 500 ms: id4 rate of the window, logged in both phases (rest: Sony getting back to ~24 id4/s) */
static void v52_window(uint64_t t) {
    rl_shared *sh = S->sh;
    uint32_t c = sh->calls_target, r = v52_mhz(c - S->v52_win_c, t - S->v52_win_t);
    S->v52_rate_win = r; S->v52_win_t = t; S->v52_win_c = c;
    if (!S->v52_rest && r < S->v52_rate_min) S->v52_rate_min = r;
    { lbuf l; l.n = 0; ls(&l, S->v52_rest ? "v52_rest_win" : "v52_burst_win"); lkv(&l, "burst", S->v52_burst + 1u);
      lkv(&l, "ms_arm", (uint32_t)rl_udiv64(t - S->t0_us, 1000u)); lkv(&l, "ms_phase", (uint32_t)rl_udiv64(t - S->v52_t_phase, 1000u));
      lkv(&l, "id4_mhz", r); lkv(&l, "irq36_s", S->irq_last_rate); lkv(&l, "armed", sh->frames_armed); lkv(&l, "state", sh->state); lflush(&l); }
}
/* end of burst 1 or 2: arm = 0, the stub runs its normal end (cleanup: view taken or W0 stopped, every saved register
 * back, route back, W0 path off, W1 path on), then writes nothing until arm = 1. 0 ok, -1 stop everything. */
static int v52_burst_end(uint64_t t) {
    rl_shared *sh = S->sh;
    uint32_t i;
    sh->arm = 0; DSB();
    for (i = 0; i < V52_CLEAN_US / 5000u && sh->state == RL_ST_RUNNING; i++) sleep_ms(5);
    {
        uint64_t n = now_us();
        lbuf l; l.n = 0; ls(&l, "v52_burst_end"); lkv(&l, "burst", S->v52_burst + 1u);
        lkv(&l, "ms_arm", (uint32_t)rl_udiv64(t - S->t0_us, 1000u)); lkv(&l, "clean_ms", (uint32_t)rl_udiv64(n - t, 1000u));
        lkv(&l, "views", sh->frames_armed - S->v52_armed0); lkv(&l, "armed", sh->frames_armed); lkv(&l, "done", sh->frames_done);
        lkv(&l, "id4_mhz_burst", v52_mhz(sh->calls_target - S->v52_c_phase, t - S->v52_t_phase));
        lkv(&l, "id4_mhz_min", S->v52_rate_min == 0xffffffffu ? 0u : S->v52_rate_min);
        lkv(&l, "state", sh->state); lkv(&l, "stuck", sh->w0_stuck); lkv(&l, "trip", sh->guard_trip);
        lkv(&l, "stop_phase", sh->stop_phase); lkv(&l, "clean_wait", sh->clean_wait); lkv(&l, "skip_max", sh->w1_skip_max); lflush(&l);
        if (sh->state == RL_ST_RUNNING || sh->w0_stuck || sh->guard_trip) { log1("v52_stop_not_clean_at_burst_end", sh->state); return -1; }
        S->v52_rest = 1;
        v52_phase(n);
        if (sh->calls_target != S->last_calls) { S->last_calls = sh->calls_target; S->last_calls_us = n; }   /* no false pause */
    }
    return 0;
}
/* start of burst 2 or 3: same checks as a first arming (the stub saves Sony's registers again at its first id4,
 * W0 at rest, bounds, route values), heartbeat and first_busy counters fresh. 0 ok, -1 stop everything. */
static int v52_burst_start(uint64_t t) {
    rl_shared *sh = S->sh;
    uint32_t rest = v52_mhz(sh->calls_target - S->v52_c_phase, t - S->v52_t_phase);
    { lbuf l; l.n = 0; ls(&l, "v52_rest_end"); lkv(&l, "after_burst", S->v52_burst + 1u);
      lkv(&l, "ms_arm", (uint32_t)rl_udiv64(t - S->t0_us, 1000u)); lkv(&l, "rest_ms", (uint32_t)rl_udiv64(t - S->v52_t_phase, 1000u));
      lkv(&l, "id4_rest", sh->calls_target - S->v52_c_phase); lkv(&l, "id4_mhz_rest", rest); lkv(&l, "id4_mhz_last_win", S->v52_rate_win);
      lkv(&l, "irq36_s", S->irq_last_rate); lkv(&l, "state", sh->state); lkv(&l, "phase", sh->phase); lflush(&l); }
    if (S->stopping || S->card_dead || sh->state != RL_ST_CLEANED || sh->w0_stuck || sh->guard_trip ||
        sh->phase != RL_PH_IDLE || sh->cur_slot != 0xffffffffu) { log1("v52_stop_not_rearmable", sh->state); return -1; }
    S->v52_rest_rate = rest; S->v52_rest_last = S->v52_rate_win;
    S->v52_burst++; S->v52_rest = 0; S->v52_rate_min = 0xffffffffu;
    S->v52_armed0 = sh->frames_armed;
    sh->first_busy = 0; sh->hb_seen = sh->hb; sh->hb_age = 0;
    v52_phase(t);
    DMB();
    sh->arm = 1; DSB();
    { lbuf l; l.n = 0; ls(&l, "v52_burst_start"); lkv(&l, "burst", S->v52_burst + 1u);
      lkv(&l, "ms_arm", (uint32_t)rl_udiv64(t - S->t0_us, 1000u)); lkv(&l, "armed", sh->frames_armed); lkv(&l, "seq", sh->seq); lflush(&l); }
    return 0;
}
#endif
#ifdef RL_V53B
/* v5.3b: mode B "double take". The stub writes 0x478 = 0x10101 (W0 AND W1 fed by the same sensor frame), a value Sony
 * NEVER writes (ETUDE-478: 102 x 0x10100, 4 x 0x101, 0 x 0x10101 in the trace), and lets Sony start W1 at every id4.
 * If the input switch is a mux and not a fan-out, W1 starves as in V48 to V52: id4 halves, IRQ 36 collapses, W1 stays
 * running at the id4. Linux watches those signs from the first 250 ms and the first view, and aborts at the first one:
 * arm = 0, the stub gives every register back (cleanup), then the rest of the ON runs the proven V52 bursts. */
enum { V53_AB_RATE = 1, V53_AB_IRQ = 2, V53_AB_VIEW = 3, V53_AB_W1IDLE = 4, V53_AB_W1RUN = 5, V53_AB_W1END = 6,
       V53_AB_NOVIEW = 7, V53_AB_TRIP = 8 };
static const char *v53_txt(uint32_t w) {        /* no pointer table: it would need absolute relocations */
    return w == V53_AB_RATE ? "id4_rate_low" : w == V53_AB_IRQ ? "irq36_collapsed" : w == V53_AB_VIEW ? "view_not_ended" :
           w == V53_AB_W1IDLE ? "w1_running_at_take" : w == V53_AB_W1RUN ? "w1_running_during_view" :
           w == V53_AB_W1END ? "w1_end_not_seen" : w == V53_AB_NOVIEW ? "no_view_in_time" : w == V53_AB_TRIP ? "stub_guard" :
#ifdef RL_V55
           w == 9u ? "id4_window_under_12hz" : w == 10u ? "id4_2s_avg_under_18hz" :
#endif
           "none";
}
static void v53_header(uint8_t *o, uint32_t slot) {
    rl_shared *sh = S->sh;
    uint32_t w[V53_N], k = slot < RL_MAX_SLOTS ? slot : 0u;
    w[0] = V53_MAGIC; w[1] = slot < RL_MAX_SLOTS ? S->v53_slot_mode[k] : 0xffu; w[2] = S->v53_slot_view[k];
    w[3] = S->v53_slot_478[k]; w[4] = S->v53_slot_c68[k]; w[5] = S->v53_abort;
    w[6] = S->v53_bw1b; w[7] = S->v53_bends; w[8] = S->v53_bcalls;
    w[9] = sh->v53_w1b - S->v53_bw1b; w[10] = sh->v53_w1_ends - S->v53_bends; w[11] = sh->calls_target - S->v53_bcalls;
    v50_put(o + V53_OFF, w, V53_N);
}
#ifdef RL_V66
static int v63_pause(uint64_t t);
static uint32_t now_ms32(void);
#endif
/* mode B -> V52 fallback. 0 ok (rest of 3 s started, bursts follow), -1 stop everything (stub not clean, W0 stuck). */
static int v53_abort(uint64_t t, uint32_t why) {
    rl_shared *sh = S->sh;
    uint32_t i, trip = sh->guard_trip;
    uint64_t n;
    S->v53_abort = why; S->v53_b = 0;
#ifdef RL_V55
    sh->v55_pipe = 0u; S->v55_pipe_on = 0; S->v55_aborts++;
#endif
    sh->arm = 0; DSB();
    for (i = 0; i < V52_CLEAN_US / 5000u && sh->state == RL_ST_RUNNING; i++) sleep_ms(5);
    n = now_us();
    { lbuf l; l.n = 0; ls(&l, "v53b_abort"); ls(&l, " why="); ls(&l, v53_txt(why));
      lkv(&l, "ms_b", (uint32_t)rl_udiv64(t - S->v53_t_b, 1000u)); lkv(&l, "clean_ms", (uint32_t)rl_udiv64(n - t, 1000u));
      lkv(&l, "views", S->v53_views); lkv(&l, "id4_mhz_b", v52_mhz(sh->calls_target - S->v53_c_b, t - S->v53_t_b));
      lkv(&l, "win_mhz", S->v52_rate_win); lkv(&l, "irq36_s", S->irq_last_rate); lkv(&l, "irq36_base", S->irq_base_per_s);
      lkv(&l, "state", sh->state); lkv(&l, "stuck", sh->w0_stuck); lkv(&l, "trip", trip); lkv(&l, "skip_max", sh->w1_skip_max);
      lkx(&l, "p478", sh->p478_take); lkv(&l, "relances", sh->relances); lflush(&l); }
#ifdef RL_V55
    { lbuf l; l.n = 0; ls(&l, "v55_abort"); lkv(&l, "n", S->v55_aborts); lkv(&l, "retries", S->v55_retries);
      lkv(&l, "avg2s_mhz", S->v55_avg_mhz); lkv(&l, "view_mhz", S->v55_view_mhz); lkv(&l, "fail_run", S->v55_fail_run);
      lkv(&l, "wins", S->v55_wn); lkv(&l, "ptake", sh->v55_ptake); lkv(&l, "pbusy", sh->v55_pbusy); lkv(&l, "pnoend", sh->v55_pnoend);
      lkv(&l, "lost_busy", sh->lost_busy); lkv(&l, "lost_ring", sh->lost_ring); lflush(&l); }
#endif
    if (sh->state == RL_ST_RUNNING || sh->w0_stuck) { log1("v53b_stop_not_clean_after_abort", sh->state); return -1; }
    if (trip && trip != RL_TRIP_BUSY && trip != RL_TRIP_START) { log1("v53b_stop_guard_no_fallback", trip); return -1; }
    sh->guard_trip = 0;                            /* stub not running: Linux may clear it (only BUSY / START reach here) */
#ifdef RL_V66
    if (S->stage == STAGE_CLIP) {
        /* v6.6 (audit V64 #5): no blind re-arm 3 s later ; an abort is a V63 pause, re-armed only on the watch thread's resume
         * rules (clean class, IRQ 36 ratio, eye state). 3 aborts of our own in a clip end it as V57 did ; an abort that follows a
         * disarm by the hook or the watch thread is theirs, not counted. */
        int r;
        if (!S->v66_ext_dis && ++S->v66_abort_pauses > V55_RETRY_MAX) {
            S->v55_retry = 0; S->v57_clip_failed = 1;
            log1("v57_clip_mode_b_failed_aborts", S->v66_abort_pauses);
            return 0;
        }
        S->v66_pwhy = V66_WHY_ABORT | (why << 16);
        r = v63_pause(t);
        if (r == 0) return 0;
        if (r == 2) { S->v57_clip_failed = 1; return 0; }
        return -1;
    }
#endif
#ifdef RL_V55
    if (S->v55_aborts <= V55_RETRY_MAX) {          /* v5.5: mode B again after 3 s of rest (stub stays in mode 1) */
        S->v55_retry = 1;
        DMB();
        S->v52_rest = 1; v52_phase(n);
        S->v53_fb_next = n + V55_REST_US;
        if (sh->calls_target != S->last_calls) { S->last_calls = sh->calls_target; S->last_calls_us = n; }
        log1("v55_retry_mode_b_after_rest_ms", V55_REST_US / 1000u);
        return 0;
    }
#ifdef RL_V57
    S->v55_retry = 0;                              /* v5.7: no V52 bursts in a clip (meaningless for a user): the clip ends,
                                                    * the stub is CLEANED, the next trigger press starts a new clip */
    S->v57_clip_failed = 1;
    log1("v57_clip_mode_b_failed_aborts", S->v55_aborts);
    return 0;
#endif
    S->v55_retry = 0; S->v55_view_mhz = 0;         /* bursts: header fps back to the V52 value */
#endif
    sh->v53_mode = 0u;                             /* V52 recipe from the next arming */
    DMB();
    S->v52_rest = 1; v52_phase(n);
    S->v53_fb_next = n + (V52_PERIOD_US - V52_BURST_US);   /* 3 s of rest first, as after a V52 burst */
    if (sh->calls_target != S->last_calls) { S->last_calls = sh->calls_target; S->last_calls_us = n; }
    log1("v53b_fallback_v52_bursts_rest_ms", (V52_PERIOD_US - V52_BURST_US) / 1000u);
    return 0;
}
/* a slot seen FILLED for the first time: latch of the view (valid only if the stub latch is for this seq), and in mode B
 * the first-view and every-view checks. Returns an abort reason or 0. */
static uint32_t v53_view_seen(uint32_t i, uint64_t t) {
    rl_shared *sh = S->sh;
    uint32_t v = sh->v53_view, ok = sh->v50_seq == sh->slot_seq[i], f = sh->slot_flag[i], why = 0;
    S->v53_slot_view[i] = ok ? v : 0xffffffffu; S->v53_slot_478[i] = sh->v53_p478_end; S->v53_slot_c68[i] = sh->v53_pC68_end;
    S->v53_slot_mode[i] = S->v53_b;
    if (S->v53_b) {
        S->v53_views++;
        if ((f & (RL_SF_ENDFLAG | RL_SF_IDLE)) != (RL_SF_ENDFLAG | RL_SF_IDLE)) why = V53_AB_VIEW;
#ifdef RL_V55
        else if (ok && S->v53_w1b_low && !(v & 3u)) why = V53_AB_W1IDLE;   /* v5.5: a view taken by a poll (bit 1) is mid-frame */
#else
        else if (ok && S->v53_w1b_low && !(v & 1u)) why = V53_AB_W1IDLE;
#endif
        else if (ok && S->v53_w1b_low && ((v >> 8) & 0xffu) >= 2u) why = V53_AB_W1RUN;
        else if (ok && S->v53_ends_seen && !((v >> 16) & 0x7fffu)) why = V53_AB_W1END;
    }
#ifdef RL_V66
    if (why || S->v53_views <= 3u)                /* v6.6 (audit #7, #9): first 3 views of a run and failing views only */
#endif
    { lbuf l; l.n = 0; ls(&l, "v53b_view"); lkv(&l, "mode_b", S->v53_b); lkv(&l, "slot", i); lkv(&l, "seq", sh->slot_seq[i]);
      lkv(&l, "latch_ok", ok); lkv(&l, "w1_idle_take", v & 1u); lkv(&l, "w1_run_id4", (v >> 8) & 0xffu);
      lkv(&l, "w1_end_edges", (v >> 16) & 0x7fffu); lkx(&l, "p478_take", sh->v53_p478_end); lkx(&l, "pC68_take", sh->v53_pC68_end);
      lkx(&l, "p478_first", sh->p478_take); lkx(&l, "flags", f); lkv(&l, "win_mhz", S->v52_rate_win);
      lkv(&l, "ms_b", S->v53_b ? (uint32_t)rl_udiv64(t - S->v53_t_b, 1000u) : 0u); lkv(&l, "verdict", why);
#ifdef RL_V55
      lkv(&l, "poll", (v >> 1) & 1u);
#endif
      lflush(&l); }
#ifdef RL_V55
    if (S->v53_b) {                                /* v5.5: abort only after 3 failing views in a row */
        if (why) S->v55_fail_run++; else S->v55_fail_run = 0;
        if (S->v55_fail_run < V55_FAIL_RUN) why = 0;
    }
#endif
    return why;
}
#ifndef RL_V55
/* mode B, every loop turn: id4 rate (early, since mode B started, then every 500 ms window), IRQ 36, first view in time */
static uint32_t v53_rate_check(uint64_t t, int new_win) {
    rl_shared *sh = S->sh;
    uint64_t dt = t - S->v53_t_b;
    if (!S->v53_early && dt >= V53_EARLY_US) {
        uint32_t r = v52_mhz(sh->calls_target - S->v53_c_b, dt);
        S->v53_early = 1;
        log1("v53b_early_id4_mhz", r);
        if (r < V53_MIN_MHZ) return V53_AB_RATE;
    }
    if (new_win && S->v52_rate_win < V53_MIN_MHZ) return V53_AB_RATE;
    if (new_win && dt >= 2u * V52_WIN_US && S->irq_base_per_s >= 8u && S->irq_last_rate * 4u < S->irq_base_per_s * 3u) return V53_AB_IRQ;
    if (!S->v53_views && dt >= V53_VIEW_US) return V53_AB_NOVIEW;
    return 0;
}
#endif
#ifdef RL_V55
/* v5.5: fresh mode B run (first arming or a retry): windows, view checks, pipeline off */
static void v55_b_reset(uint64_t t) {
    rl_shared *sh = S->sh;
    S->v53_b = 1; S->v53_t_b = t; S->v53_c_b = sh->calls_target; S->v53_views = 0; S->v53_early = 0;
    S->v55_wn = S->v55_wi = 0; S->v55_armed_win = sh->frames_armed; S->v55_fail_run = 0;
    S->v55_pipe_tries = 0; S->v55_pipe_on = 0; sh->v55_pipe = 0u; S->v55_busy0 = sh->lost_busy; S->v55_t_stable = t;
    S->v55_avg_mhz = S->v55_view_mhz = 0;
#ifdef RL_V71S
    S->v71_s1_q = 0;                               /* v7.1.1 (audit V71 #1): a quick return asked before a pause is forgotten */
#endif
#ifdef RL_V712
    S->v712_t = 0; S->v712_lo = 0;                 /* F1: the 250 ms sub-windows start again at each arming */
#endif
#ifdef RL_V56
    {   /* v5.6: pipeline on from the arming (104 takes in V55, no fault), lost_busy history starts here */
        uint32_t i;
        for (i = 0; i < V55_NWIN; i++) S->v56_lb_hist[i] = sh->lost_busy;
        S->v56_lb_i = 0;
#ifdef RL_V64
        if (S->v64_step == 2u || S->v64_s1) { log1("v64_pipe_off_from_arming_step2", sh->lost_busy); return; }   /* 2 id4 per view */
#endif
        S->v55_pipe_tries = 1; S->v55_pipe_on = 1;
        DMB(); sh->v55_pipe = 1u; DSB();
        log1("v56_pipe_on_from_arming", sh->lost_busy);
    }
#endif
}
/* every 0.5 s window: in mode B, ring of the last 4 windows (id4 calls, views started, lengths) -> 2 s averages ;
 * always, the card: views waiting (worst of the window), views skipped because the ring was full, write rate */
static void v55_window(uint64_t t, uint32_t dc, uint64_t dt) {
    rl_shared *sh = S->sh;
    uint32_t i, n, sc = 0, sv = 0, armed = sh->frames_armed, dv = armed - S->v55_armed_win;
    uint64_t st = 0, db = S->bytes_written - S->v55_wbytes0, du = S->write_us - S->v55_wus0;
    S->v55_armed_win = armed;
    if (S->v53_b) {
        S->v55_wc[S->v55_wi] = dc; S->v55_wv[S->v55_wi] = dv; S->v55_wt[S->v55_wi] = dt;
        S->v55_wi = S->v55_wi + 1u >= V55_NWIN ? 0u : S->v55_wi + 1u;
        S->v55_wn++;
        n = S->v55_wn < V55_NWIN ? S->v55_wn : V55_NWIN;   /* the ring starts at 0 for each run: entries 0..n-1 */
        for (i = 0; i < n; i++) { sc += S->v55_wc[i]; sv += S->v55_wv[i]; st += S->v55_wt[i]; }
        S->v55_avg_mhz = v52_mhz(sc, st); S->v55_view_mhz = v52_mhz(sv, st);
    }
    { lbuf l; l.n = 0; ls(&l, "v55_win"); lkv(&l, "mode_b", S->v53_b); lkv(&l, "ms_arm", (uint32_t)rl_udiv64(t - S->t0_us, 1000u));
      lkv(&l, "id4_mhz", S->v52_rate_win); lkv(&l, "avg2s_mhz", S->v55_avg_mhz); lkv(&l, "views", dv); lkv(&l, "view_mhz", S->v55_view_mhz);
      lkv(&l, "pipe", sh->v55_pipe); lkv(&l, "ptake", sh->v55_ptake); lkv(&l, "pbusy", sh->v55_pbusy); lkv(&l, "pnoend", sh->v55_pnoend);
      lkv(&l, "lost_busy", sh->lost_busy); lkv(&l, "irq36_s", S->irq_last_rate); lflush(&l); }
    { lbuf l; l.n = 0; ls(&l, "v55_card"); lkv(&l, "backlog_max_win", S->v55_backlog_win); lkv(&l, "backlog_max", S->v55_backlog_max);
      lkv(&l, "skipped_ring_win", sh->lost_ring - S->v55_ring0); lkv(&l, "skipped_ring", sh->lost_ring);
      lkv(&l, "write_kBps", du ? (uint32_t)rl_udiv64(db * 1000u, du) : 0u); lkv(&l, "grouped_files", S->v55_grouped);
      lkv(&l, "files", S->files_ok); lflush(&l); }
#ifdef RL_V65
    { lbuf l; l.n = 0; ls(&l, "v65_card"); lkv(&l, "thin", S->v65_thin); lkv(&l, "thinned_win", S->v65_thinned_win); lkv(&l, "thinned", S->v65_thinned);
      lkv(&l, "slow_writes", S->v65_slow_writes); lkv(&l, "wdf_max", S->v65_wdf_max); lkv(&l, "wmax", S->write_max_ms);
      lkv(&l, "slow", S->v65_slow); lkv(&l, "step", S->v64_step); lflush(&l); }
    S->v65_thinned_win = 0;
#endif
#ifdef RL_V71K
    /* v7.1: card mark of the REC screen: write rate over the last 2 s against the band's need (no band change) */
    if (du) {
        S->v71_kB[S->v71_ki % V71K_WIN] = (uint32_t)(db >> 10); S->v71_kus[S->v71_ki % V71K_WIN] = (uint32_t)du;
        S->v71_ki++; if (S->v71_kn < V71K_WIN) S->v71_kn++;
        S->v71_meas_Bps = v71k_rate(S->v71_kB, S->v71_kus, S->v71_kn, rl_udiv64);
    }
    S->v71_need_Bps = S->v56_stored ? v66_need_Bps(S->v56_stored) : 0u;
    {
        uint32_t k = v71k_mark(S->v71_meas_Bps ? S->v71_meas_Bps : S->card_Bps, S->v71_need_Bps);
        if (k == 2u) S->v71_orange_n++;
        if (k != S->v71_spd) {
            lbuf l; l.n = 0; ls(&l, "v71_card_mark"); lkv(&l, "mark", k); lkv(&l, "meas_kBps", S->v71_meas_Bps >> 10);
            lkv(&l, "on_kBps", S->card_Bps >> 10); lkv(&l, "need_kBps", S->v71_need_Bps >> 10); lflush(&l);
        }
        S->v71_spd = k;
    }
#endif
    S->v55_backlog_win = 0; S->v55_ring0 = sh->lost_ring; S->v55_wbytes0 = S->bytes_written; S->v55_wus0 = S->write_us;
}
/* mode B, every loop turn: early check (250 ms) and single window under 12 per s, 2 s average under 18 per s, IRQ 36 under
 * half its base over 2 s (backstop: IRQ 36 runs at 2 per id4), no view in 700 ms */
static uint32_t v55_rate_check(uint64_t t, int new_win) {
    rl_shared *sh = S->sh;
    uint64_t dt = t - S->v53_t_b;
    if (!S->v53_early && dt >= V53_EARLY_US) {
        uint32_t r = v52_mhz(sh->calls_target - S->v53_c_b, dt);
        S->v53_early = 1;
        log1("v53b_early_id4_mhz", r);
        if (r < V55_WIN_MIN_MHZ) return 9u;
    }
    if (new_win && S->v55_wn && S->v52_rate_win < V55_WIN_MIN_MHZ) return 9u;
    if (new_win && S->v55_wn >= V55_NWIN && S->v55_avg_mhz < V55_AVG_MIN_MHZ) return 10u;
    if (new_win && S->v55_wn >= V55_NWIN && S->irq_base_per_s >= 8u && S->irq_last_rate * 2u < S->irq_base_per_s) return V53_AB_IRQ;
    if (!S->v53_views && dt >= V53_VIEW_US) return V53_AB_NOVIEW;
    return 0;
}
#ifdef RL_V712
/* v7.1.2 (F1, ETUDE-VRAI-24P A.5): Sony sometimes skips 3 jobs at once (one 167 ms gap, then 24 Hz again at once) ; the 0.5 s
 * window then reads 17 Hz and V55 cut the pipeline for 1.2 s (C0020 18.43 to 19.63 s, about 14 views). Here the id4 rate is
 * taken per 250 ms sub-window on a fixed grid (nominal 250 ms: 5 id4 = 20.0 Hz, not under) and the pipeline is cut only when
 * two sub-windows in a row are under V55_STABLE_MHZ. A turn later than V712_LATE_MS (card write) closes one longer sub-window
 * at its real length and restarts the grid. Called at every turn of v55_pipe_ctl ; 1 = two lows in a row, at a closing. */
static uint32_t v712_drop_step(uint64_t t) {
    uint32_t tm = (uint32_t)rl_udiv64(t, 1000u), c = S->sh->calls_target, el, d, m;
    if (!S->v712_t) { S->v712_t = tm | 1u; S->v712_c = c; S->v712_lo = 0; return 0; }
    el = tm - S->v712_t;
    if (el < V712_SUB_MS) return 0;
    d = el > V712_SUB_MS + V712_LATE_MS ? el : V712_SUB_MS;
    m = (uint32_t)rl_udiv64((uint64_t)(c - S->v712_c) * 1000000u, d);
    S->v712_t = d == V712_SUB_MS ? S->v712_t + V712_SUB_MS : tm | 1u;
    S->v712_c = c; S->v712_last = m;
    S->v712_lo = m < V55_STABLE_MHZ ? S->v712_lo + 1u : 0u;
    return S->v712_lo >= 2u;
}
#endif
/* mode B: 1 id4 per view (stub pipeline) after 2 s stable, back to 2 at the first sign: W0 busy at a take id4, a window
 * under 20 per s, a failing view, the ring almost full (card behind) ; at most 3 tries per mode B run */
static void v55_pipe_ctl(uint64_t t, int new_win, uint32_t filled) {
    rl_shared *sh = S->sh;
    uint32_t why = 0, lb = sh->lost_busy;
#ifdef RL_V712
    uint32_t lo2 = v712_drop_step(t);              /* F1: sub-windows kept up to date at every turn, used below only */
#endif
#ifdef RL_V66
    if (S->v55_pipe_on && !sh->v55_pipe) {         /* switched off by the push hook (S1) */
        S->v55_pipe_on = 0; S->v55_t_stable = t;
#ifdef RL_V71S
        S->v71_s1_q = 0;                           /* v7.1.1 (audit V71 #1): a new press cancels a quick return still pending */
#endif
    }
#endif
#ifdef RL_V71S
    /* v7.1: within RD71_S1_WATCH_MS of an S1 press, with the pipeline on, an id4 rate of V71_FAST_MHZ or more over the last
     * 250 ms (worker clock, 50 ms samples) cuts the pipeline at once, before the watch thread's next 0.3 s window */
    {
        uint32_t tm = (uint32_t)rl_udiv64(t, 1000u), c = sh->calls_target, j;
        if (tm - S->v71_ft[S->v71_fi % 6u] >= 50u || !S->v71_fi) { S->v71_fi++; S->v71_fc[S->v71_fi % 6u] = c; S->v71_ft[S->v71_fi % 6u] = tm; }
        j = (S->v71_fi + 1u) % 6u;                  /* oldest of the 6 samples: about 250 ms back */
        if (S->v55_pipe_on && S->rb.s1_ms && now_ms32() - S->rb.s1_ms < RD71_S1_WATCH_MS && S->v71_fi >= 6u) {
            uint32_t dt = tm - S->v71_ft[j], m = dt >= 200u && dt <= 600u ? (uint32_t)rl_udiv64((uint64_t)(c - S->v71_fc[j]) * 1000000u, dt) : 0u;
            if (m >= V71_FAST_MHZ) {
                sh->v55_pipe = 0u; DSB(); S->v55_pipe_on = 0; S->v55_t_stable = t; S->v71_s1_q = 0; S->v71_fast_offs++;
                { lbuf l; l.n = 0; ls(&l, "v71_s1_fast_off"); lkv(&l, "id4_mhz_250", m); lkv(&l, "dt", dt); lkv(&l, "lost_busy", lb); lflush(&l); }
                return;
            }
        }
    }
#endif
#ifdef RL_V64
    /* v6.4: step 2 (viewfinder resume, or S1 held): the pipeline stays off, 2 id4 per view ; the stable time restarts here */
    if (S->v64_step == 2u || S->v64_s1) {
#ifdef RL_V71S
        S->v71_s1_q = S->v64_step != 2u;           /* S1 alone: the pipeline comes back at once when it ends (rd65 checked 0.3 s) */
#endif
        S->v55_t_stable = t; S->v55_busy0 = lb;
        if (new_win) {
            S->v56_lb_hist[S->v56_lb_i] = lb;
            S->v56_lb_i = S->v56_lb_i + 1u >= V55_NWIN ? 0u : S->v56_lb_i + 1u;
        }
        if (S->v55_pipe_on) {
            sh->v55_pipe = 0u; DSB(); S->v55_pipe_on = 0; S->v64_s1_offs++;
            { lbuf l; l.n = 0; ls(&l, "v64_pipe_off_step2"); lkv(&l, "step", S->v64_step); lkv(&l, "s1", S->v64_s1);
              lkv(&l, "ms_b", (uint32_t)rl_udiv64(t - S->v53_t_b, 1000u)); lkv(&l, "lost_busy", lb); lkv(&l, "backlog", filled);
              lkv(&l, "id4_mhz", S->v52_rate_win); lflush(&l); }
        }
        return;
    }
#endif
#ifdef RL_V56
    /* v5.6: an isolated lost_busy (W0 still running at the next id4, also seen with the pipeline off: 3 in 22 s in V55, and
     * in Sony's 35 Hz catch-up bursts) costs one id4 and is not a reason to stop ; 3 in 2 s is. The ring being full is the
     * card's problem: the stub skips and counts the view (lost_ring), the pipeline stays on. */
    if (new_win) {
        S->v56_lb_hist[S->v56_lb_i] = lb;           /* oldest entry replaced: hist[i] = lost_busy 4 windows ago, before */
        S->v56_lb_i = S->v56_lb_i + 1u >= V55_NWIN ? 0u : S->v56_lb_i + 1u;
    }
    if (lb - S->v56_lb_hist[S->v56_lb_i] >= V56_BUSY_N) why = 1;
#ifdef RL_V712
    else if (lo2) {                                /* F1: two 250 ms sub-windows in a row under 20 per s */
        why = 2;
        if (S->v55_pipe_on) { S->v712_drops++; log1("v712_two_low_250ms_mhz", S->v712_last); }
    }
#ifdef RL_V713
    /* v7.1.3 (audit V71.2 N4): 5 id4 in 250 ms read 20.0 Hz, so a steady 18.0 to 19.9 Hz (sub-windows 4, 5, 4, 5) never gave
     * two lows in a row ; the 2 s average (v55_window, 4 windows) under 20 per s cuts it too ; one isolated 3-id4 gap reads
     * 22.5 Hz over 2 s and two 21 Hz, no cut ; under 18 per s the mode B abort (v55_rate_check) comes first, unchanged */
    else if (new_win && S->v55_wn >= V55_NWIN && S->v55_avg_mhz < V55_STABLE_MHZ) {
        why = 2;
        if (S->v55_pipe_on) log1("v713_avg2s_low_mhz", S->v55_avg_mhz);
    }
#endif
#else
    else if (new_win && S->v52_rate_win < V55_STABLE_MHZ) why = 2;
#endif
    else if (S->v55_fail_run) why = 3;
    S->v55_busy0 = lb;
#else
    if (lb != S->v55_busy0) { S->v55_busy0 = lb; why = 1; }
    else if (new_win && S->v52_rate_win < V55_STABLE_MHZ) why = 2;
    else if (S->v55_fail_run) why = 3;
    else if (filled + 2u >= S->nslots) why = 4;
#endif
    if (why) {
        S->v55_t_stable = t;
#ifdef RL_V71S
        S->v71_s1_q = 0;
#endif
        if (S->v55_pipe_on) {
            sh->v55_pipe = 0u; DSB(); S->v55_pipe_on = 0;
            { lbuf l; l.n = 0; ls(&l, "v55_pipe_off"); ls(&l, why == 1u ? " why=w0_busy_at_take" : why == 2u ? " why=window_drop" :
                                                         why == 3u ? " why=view_failed" : " why=ring_almost_full");
              lkv(&l, "ms_b", (uint32_t)rl_udiv64(t - S->v53_t_b, 1000u)); lkv(&l, "ptake", sh->v55_ptake); lkv(&l, "pbusy", sh->v55_pbusy);
              lkv(&l, "pnoend", sh->v55_pnoend); lkv(&l, "lost_busy", lb); lkv(&l, "backlog", filled); lkv(&l, "id4_mhz", S->v52_rate_win); lflush(&l); }
        }
        return;
    }
#if defined(RL_V71S) && defined(RL_V712)
    /* v7.1.2 (audit V71 R1, R2): no return of the pipeline, quick or after 1 s stable, less than V711_S1_SEEN_MS after the last
     * press ; signed difference, the hook stamps the press (ms | 1), so a turn in the same millisecond is not 0xFFFFFFFF */
    uint32_t v71_seen = !S->rb.s1_ms || (int32_t)(now_ms32() - S->rb.s1_ms) >= (int32_t)V711_S1_SEEN_MS;
    uint32_t v71_q = S->v71_s1_q && v71_seen;
    if (!S->v55_pipe_on && S->v55_pipe_tries < V56_PIPE_TRIES && v71_seen && (v71_q || t - S->v55_t_stable >= V56_STABLE_US)) {
        if (S->v71_s1_q) { S->v71_s1_q = 0; if (v71_q) { S->v71_quick_ons++; log1("v71_s1_quick_pipe_on", S->v71_quick_ons); } }
#elif defined(RL_V71S)
    /* v7.1.1 (audit V71 #1): the quick return waits V711_S1_SEEN_MS after the last press, so that the watch thread has seen it */
    uint32_t v71_q = S->v71_s1_q && now_ms32() - S->rb.s1_ms >= V711_S1_SEEN_MS;
    if (!S->v55_pipe_on && S->v55_pipe_tries < V56_PIPE_TRIES && (v71_q || t - S->v55_t_stable >= V56_STABLE_US)) {
        if (S->v71_s1_q) { S->v71_s1_q = 0; if (v71_q) { S->v71_quick_ons++; log1("v71_s1_quick_pipe_on", S->v71_quick_ons); } }
#elif defined(RL_V56)
    if (!S->v55_pipe_on && S->v55_pipe_tries < V56_PIPE_TRIES && t - S->v55_t_stable >= V56_STABLE_US) {
#else
    if (!S->v55_pipe_on && S->v55_pipe_tries < V55_PIPE_TRIES && S->v55_wn >= V55_NWIN && t - S->v55_t_stable >= V55_STABLE_US) {
#endif
        S->v55_pipe_tries++; S->v55_pipe_on = 1;
        DMB(); sh->v55_pipe = 1u; DSB();
        { lbuf l; l.n = 0; ls(&l, "v55_pipe_on"); lkv(&l, "try", S->v55_pipe_tries); lkv(&l, "ms_b", (uint32_t)rl_udiv64(t - S->v53_t_b, 1000u));
          lkv(&l, "avg2s_mhz", S->v55_avg_mhz); lkv(&l, "view_mhz", S->v55_view_mhz); lkv(&l, "ptake", sh->v55_ptake); lkv(&l, "backlog", filled); lflush(&l); }
    }
}
/* retry of mode B after the 3 s rest: same checks as a burst start (the stub saves Sony's registers again, W0 at rest,
 * bounds, route values at its first id4), mode B state fresh. 0 ok, -1 stop everything. */
static int v55_b_start(uint64_t t) {
    rl_shared *sh = S->sh;
    if (S->stopping || S->card_dead || sh->state != RL_ST_CLEANED || sh->w0_stuck || sh->guard_trip ||
        sh->phase != RL_PH_IDLE || sh->cur_slot != 0xffffffffu || sh->v53_mode != 1u) { log1("v55_stop_not_rearmable", sh->state); return -1; }
    S->v55_retries++; S->v55_retry = 0;
    v55_b_reset(t);
    S->v52_rest = 0; S->v52_rate_min = 0xffffffffu; S->v52_armed0 = sh->frames_armed;
    sh->first_busy = 0; sh->hb_seen = sh->hb; sh->hb_age = 0;
    v52_phase(t);
    DMB();
    sh->arm = 1; DSB();
    { lbuf l; l.n = 0; ls(&l, "v55_mode_b_retry"); lkv(&l, "n", S->v55_retries); lkv(&l, "ms_arm", (uint32_t)rl_udiv64(t - S->t0_us, 1000u));
      lkv(&l, "armed", sh->frames_armed); lkv(&l, "seq", sh->seq); lkv(&l, "after", S->v53_abort); lflush(&l); }
    return 0;
}
#endif
#endif

#ifdef RL_V63
static void v63_entries(rl_hdr *h, const uint32_t *idx, uint32_t n);
static void v63_block(uint8_t *o, uint32_t n);
#endif
#ifdef RL_V64
static void v64_block(uint8_t *o);
#endif
#ifdef RL_V66
static void v66_block(uint8_t *o, uint32_t n);
#endif
static int write_batch(uint32_t max) {
    rl_shared *sh = S->sh;
    uint32_t idx[RL_MAX_FPF], slot_pa[RL_MAX_SLOTS], n, i, nz, hz, size, ms;
    rl_zone z[RL_MAX_ZONES];
    rl_hdr *h = &S->hdr;
    fsystime_t tm;
    uint64_t t0;
    int rc;
    if (S->card_dead) return -1;          /* B6: after the first card error, no write at all */
    n = rl_pick(sh->slot_state, sh->slot_seq, S->nslots, RL_SLOT_FILLED, max, idx);
    if (!n) return 0;
    for (i = 0; i < n; i++) sh->slot_state[idx[i]] = RL_SLOT_WRITING;
    DMB();
#ifdef RL_V65
    uint32_t v65_extra[RL_MAX_FPF];
    {   /* v6.5: card behind (V65_THIN_ON views or more waiting, capture running): every other view of this pick is skipped
         * evenly instead of letting the ring fill and the stub drop a burst (camera 15:31: lost_ring +36 and +59 in two
         * windows) ; the skipped view goes back to W0 (sentinel laid again) and counts in the next written view's
         * lost_before (rl_thin65.h) ; off again at V65_THIN_OFF or in a pause */
        uint32_t backlog = n, drop[RL_MAX_FPF], nd, ev;
        for (i = 0; i < S->nslots; i++) if (sh->slot_state[i] == RL_SLOT_FILLED) backlog++;
        n = v65_thin_apply(&S->v65_thin, backlog, S->v63_paused, idx, n, sh->slot_lost_before, &S->v65_thin_carry, v65_extra, drop, &nd, &ev);
        if (ev == V65_THIN_EV_ON) S->v65_thin_ons++;
        if (ev) { lbuf l; l.n = 0; ls(&l, ev == V65_THIN_EV_ON ? "v65_thin_on" : "v65_thin_off"); lkv(&l, "backlog", backlog);
                  lkv(&l, "lost_ring", sh->lost_ring); lkv(&l, "thinned", S->v65_thinned); lkv(&l, "file", S->file_index); lflush(&l); }
        for (i = 0; i < nd; i++) {
            S->slot_t[drop[i]] = 0;
#ifdef RL_V66
            S->v66_laid[drop[i]] = 0;                 /* v6.6: no sentinel laid for a skipped view (sampling, audit #9) */
#else
            if (sent_lay(sh->slot_pa[drop[i]]) != 0) { S->card_dead = 1; sh->arm = 0; log1("sentinel_lay_error", drop[i]); }
#endif
            DMB();
            sh->slot_state[drop[i]] = V69_FREED;
            S->v65_thinned++; S->v65_thinned_win++;
        }
    }
#endif
#ifdef RL_V49
    for (i = 0; i < n; i++) { S->slot_f[idx[i]] = sh->slot_flag[idx[i]]; S->slot_c[idx[i]] = 0; }   /* sentinel read after the write */
#else
    {   /* v3.1: end proven by the flag or the sentinel ; stage 2 writes the slot in every case */
        uint32_t k = 0;
        for (i = 0; i < n; i++) {
            uint32_t s = idx[i], c, f = sh->slot_flag[s] | sent_check(sh->slot_pa[s], &c);
            S->slot_f[s] = f; S->slot_c[s] = c;
            { lbuf l; l.n = 0; ls(&l, "slot_check"); lkv(&l, "slot", s); lkv(&l, "seq", sh->slot_seq[s]); lkx(&l, "flags", f);
              lkv(&l, "head_chg", c >> 24); lkv(&l, "mid1_chg", (c >> 16) & 0xFFu); lkv(&l, "mid2_chg", (c >> 8) & 0xFFu); lkv(&l, "last_chg", c & 0xFFu); lkx(&l, "a390", sh->slot_a390[s]); lkx(&l, "pa", sh->slot_pa[s]); lflush(&l); }
#ifdef RL_V46
            {   /* v4.6: whole-frame count, then written whatever it says */
                uint32_t fo, lo; int w = sent_scan(sh->slot_pa[s], &fo, &lo);
                lbuf l; l.n = 0; ls(&l, "frame_scan"); lkv(&l, "slot", s); lkv(&l, "seq", sh->slot_seq[s]);
                lkv(&l, "chg_words", w < 0 ? 0xffffffffu : (uint32_t)w); lkv(&l, "words", S->lb * (S->lines + 1u) / 4u);
                lkx(&l, "first_off", fo); lkx(&l, "last_off", lo); lkv(&l, "first_line", fo == 0xffffffffu ? fo : (uint32_t)rl_udiv64(fo, S->lb));
                lkv(&l, "last_line", lo == 0xffffffffu ? lo : (uint32_t)rl_udiv64(lo, S->lb)); lflush(&l);
            }
            if (0) {
#else
            if (S->stage == STAGE_CLIP && !(f & (RL_SF_ENDFLAG | RL_SF_TAIL))) {
#endif   /* not proven: dropped, counted */
                S->drop_unproven++;
                sent_lay(sh->slot_pa[s]);
                DMB();
                sh->slot_state[s] = V69_FREED;
                continue;
            }
            if (f & RL_SF_TAIL) S->proven_sent++;
            idx[k++] = s;
        }
        n = k;
        if (!n) return write_batch(max);           /* all dropped: next FILLED ones (bounded by the ring) */
    }
#endif
#ifdef RL_V56
    /* v5.6: only the band goes to the card: zone = slot + first line x 2016 (4 KiB aligned), length rounded up to 512 */
#define WB_STORED S->v56_stored
    hz = rl_hdr_zone(n, WB_STORED, S->align);
    for (i = 0; i < S->nslots; i++) slot_pa[i] = sh->slot_pa[i] + S->v56_off;
#else
#define WB_STORED S->frame_stored
    hz = rl_hdr_zone(n, WB_STORED, S->align);
    for (i = 0; i < S->nslots; i++) slot_pa[i] = sh->slot_pa[i];
#endif
    nz = rl_zones(S->hdr_pa, hz, slot_pa, idx, n, WB_STORED, z);   /* zones: multiples of 512 (V22) */
    size = hz + n * WB_STORED;
#ifdef RL_V71R
    /* v7.1.1 (audit V71 #4): the free-space read is a card access too: the silent-failure watch waits, the watch beats */
    S->v66_busy_ms = now_ms32() | 1u;
    {   int room = card_room(size);
        S->v66_busy_ms = 0;
        if (!room) {
#else
    if (!card_room(size)) {              /* card full soon: stop before Sony's write can fail (V22, V43) */
#endif
        for (i = 0; i < n; i++) sh->slot_state[idx[i]] = RL_SLOT_FREE;
#ifdef RL_V66
        /* v6.6 (audit V64 #8): a full card is the normal end of a clip ("until card"), not a failure: capture off now, the clip
         * closes at the next turn (sound finished in the 32 MB reserve, AUDIO.RLA complete, stop beep, CARTE PLEINE) */
        sh->v55_pipe = 0u; sh->arm = 0; DSB();
        if (!S->v66_card_full) log1("v66_card_full_clip_end", S->free_clusters);
        S->v66_card_full = 1;
        return 0;
#endif
        S->stop_why = 2;
        sh->arm = 0;
        S->card_dead = 1;
        log1("stop_card_full", S->free_clusters);
        return -2;
    }
#ifdef RL_V71R
    }
#endif
    h->data_off = hz; h->clip_id = S->clip_id; h->file_index = S->file_index; h->n_frames = n;
    h->flags = RL_EMU ? RL_F_EMU : 0u;
#ifdef RL_V67
    /* v6.7 (audit app V66 #3): card bit set while this file still fits (card_room has just read the free space) */
    if (!S->v67_card_low) {
        uint64_t fb = (uint64_t)S->free_clusters * S->cluster;
#ifdef RL_SERIE
        if (S->card_untrusted && S->serie_budget)
            fb = S->serie_budget > S->serie_bytes + S->bytes_written ? S->serie_budget - S->serie_bytes - S->bytes_written + CARD_RESERVE : CARD_RESERVE;
#endif
        if (S->card_ok && v67_card_low(fb, CARD_RESERVE, size)) { S->v67_card_low = 1; log1("v67_card_low_flag", S->free_clusters); }
    }
    /* v6.7 (audit app V66, RL_F_LAST): clip close drain, nothing left behind this pick: last file of the clip */
    if (S->v67_drain) {
        uint32_t left = 0;
        for (i = 0; i < S->nslots; i++) if (sh->slot_state[i] == RL_SLOT_FILLED) left++;
        if (!left) { h->flags |= RL_F_LAST; S->v67_last_set++; }
    }
#endif
    h->width_px = S->raw_type == RL_TYPE_RAW16 ? S->lb / 2u : S->lb; h->line_bytes = S->lb; h->lines = S->lines; h->frame_bytes = S->frame_bytes;
#ifdef RL_V56
    h->lines = S->v56_lines; h->frame_bytes = S->v56_bytes;   /* the band as written ; first line in the RL56 words */
#endif
    h->compression = S->raw_type == RL_TYPE_RAW16 ? 0u : 32767u; h->cfa = 0u;   /* TODO(camera): cRAW2 assumed (V24: 0x10414 blocks of 32), phase RGGB unknown */
    h->black = 512u; h->white = 16383u; h->bits = S->raw_type == RL_TYPE_RAW16 ? 16u : 11u;  /* TODO(camera): photo values, movie standby not read */
    h->curve[0] = CURVE0; h->curve[1] = CURVE1; h->curve[2] = CURVE2; h->curve[3] = CURVE3;
    h->fps_num = S->fps_num; h->fps_den = S->fps_den; h->sensor_mode = 0u;   /* rate measured, mode not read */
#ifdef RL_V55
    if (S->v55_view_mhz) { h->fps_num = S->v55_view_mhz; h->fps_den = 1000u; }   /* v5.5: real view rate of the last 2 s */
#endif
#ifdef RL_V66
    if (!S->v55_view_mhz) { h->fps_num = 24000u; h->fps_den = 1001u; }   /* v6.6 (#20): not 11.988 before the first 2 s measure */
#endif
    h->step = S->step; h->rate_mhz = S->rate_mhz; h->skipped = sh->skipped;
    h->lost_ring = sh->lost_ring; h->lost_busy = sh->lost_busy; h->lost_nodone = sh->lost_nodone;
    h->align_bytes = S->align; h->t0_us = S->t0_us;
    {   /* v4 extension: true cadence, missed id4 numbers before the views of this file */
        uint64_t el = now_us() - S->t0_us;
        uint32_t armed = sh->frames_armed, sq = sh->seq;
        h->ext = 1;
        h->cad_mhz = sq ? (uint32_t)rl_udiv64((uint64_t)S->rate_mhz * armed, sq) : 0;
        h->wall_mhz = el ? (uint32_t)rl_udiv64((uint64_t)armed * 1000000000u, el) : 0;
        h->frames_armed = armed; h->frames_done = sh->frames_done; h->miss_prep = sh->miss_prep;
        h->prep_poll = sh->prep_poll; h->prep_late = sh->prep_late;
        h->miss_total = 0; h->n_miss = 0; h->lines_ok = S->lines;
#ifdef RL_V49
        h->prep_poll = sh->relances;               /* v4.9: ext +24 = relances, +28 = id4 skipped worst run */
        h->prep_late = sh->w1_skip_max;
#endif
        for (i = 0; i < n; i++) if (!(S->slot_f[idx[i]] & RL_SF_LAST)) h->lines_ok = S->lines - 1u;
#ifdef RL_V56
        h->lines_ok = S->v56_lines;                 /* band: its last line is the frame's last one only at full height */
        for (i = 0; i < n; i++) if (S->v56_first + S->v56_lines >= S->lines && !(S->slot_f[idx[i]] & RL_SF_LAST)) h->lines_ok = S->v56_lines - 1u;
#endif
        for (i = 0; i < n; i++) {
            uint32_t q = sh->slot_seq[idx[i]], m;
            if (S->step == 1u && q > S->last_seq + 1u)      /* step 1: every id4 after the arming one is a view */
                for (m = S->last_seq + 1u; m < q; m++) { h->miss_total++; if (h->n_miss < RL_MAX_MISS) h->miss[h->n_miss++] = m; }
            if (q > S->last_seq) S->last_seq = q;
        }
    }
    for (i = 0; i < n; i++) {
        h->fr[i].seq = sh->slot_seq[idx[i]]; h->fr[i].lost_before = sh->slot_lost_before[idx[i]];
#ifdef RL_V65
        h->fr[i].lost_before += v65_extra[i];      /* views skipped evenly just before this one */
#endif
        h->fr[i].t_us = S->slot_t[idx[i]]; h->fr[i].offset = hz + i * WB_STORED;
#ifdef RL_V66
        {   /* v6.6 (audit V64 #20): time the id4 counter reached this view's seq (heartbeat notes, 50 ms apart, interpolated),
             * same clock as before (now_us) ; the old "seen by the worker" time stays when the notes do not reach back */
            uint64_t tv; uint32_t e;
#ifdef RL_V67
            if (v67_tq_at(&S->v66_tq, h->fr[i].seq, now_us(), sh->seq, &tv, &e)) { h->fr[i].t_us = tv; S->v66_ent_src[i] = 1u; S->v66_ent_err[i] = e; S->v66_ts_ok++; }
            else { S->v66_ent_src[i] = 0u; S->v66_ent_err[i] = 0xffffffffu; S->v66_ts_miss++; }
            if (S->v66_laid[idx[i]]) S->v66_ent_src[i] |= 2u;   /* v6.7 (audit app V66 #4): bit 1 = sentinel laid before this view */
#else
            if (v66_tq_at(&S->v66_tq, h->fr[i].seq, now_us(), sh->seq, &tv, &e)) { h->fr[i].t_us = tv; S->v66_ent_src[i] = 1u; S->v66_ent_err[i] = e; S->v66_ts_ok++; }
            else { S->v66_ent_src[i] = 0u; S->v66_ent_err[i] = 0xffffffffu; S->v66_ts_miss++; }
#endif
        }
#endif
        h->fr[i].bytes = WB_STORED; h->fr[i].slot = idx[i];
        h->fr[i].flags = S->slot_f[idx[i]]; h->fr[i].a390 = sh->slot_a390[idx[i]]; h->fr[i].chg = S->slot_c[idx[i]];
    }
#ifdef RL_V63
    v63_entries(h, idx, n);                       /* v6.3: first view after a pause: lost_before + views missed */
#endif
    rl_hdr_build(h, S->hdr_tmp);
#ifdef RL_V52
    v52_header(S->hdr_tmp, idx[0]);               /* CRC recomputed by v50_header just below */
#endif
#ifdef RL_V53B
    v53_header(S->hdr_tmp, idx[0]);               /* bytes 2400..2447, CRC recomputed by v50_header just below */
#endif
#ifdef RL_V56
    {   /* bytes 2352..2367: "RL56", first line of the band in the 1134-line frame, band lines, frame lines ; CRC below */
        uint32_t w[4];
        w[0] = V56_MAGIC; w[1] = S->v56_first; w[2] = S->v56_lines; w[3] = S->lines;
        v50_put(S->hdr_tmp + V56_OFF, w, 4u);
    }
#endif
#ifdef RL_V63
    v63_block(S->hdr_tmp, n);                     /* bytes 2448..2567 "RL63", CRC recomputed by v50_header below */
#endif
#ifdef RL_V64
    v64_block(S->hdr_tmp);                        /* bytes 2368..2399 "RL64": step of these views, cadence changes */
#endif
#ifdef RL_V66
    v66_block(S->hdr_tmp, n);                     /* bytes 2568..2631 "RL66": source and error of each t_us, card full, pause why */
#endif
#ifdef RL_V50
    v50_header(S->hdr_tmp, S->file_index, h->fr[0].seq);       /* read-only state of this view, CRC done again */
#endif
#ifdef RL_V71R
    S->v66_busy_ms = now_ms32() | 1u;              /* v7.1.1 (audit V71 #4): header page, then the data write below */
#endif
    {
        long m = devmem_map(S->hdr_pa >> 12, DM_RW_IO, 0);       /* one page, uncached, guarded, unmapped at once */
        int bad = m == -1;
        for (i = 0; !bad && i < RL_HDR_PAGE; i += 4u) bad = dm_wr(m, i, rd32(S->hdr_tmp + i));
        DSB();
        if (m != -1) devmem_unmap(m);
        if (bad) {
#ifdef RL_V71R
            S->v66_busy_ms = 0;
#endif
            for (i = 0; i < n; i++) sh->slot_state[idx[i]] = RL_SLOT_FREE;
            S->card_dead = 1; sh->arm = 0; log1("hdr_page_error", S->faults); return -1;
        }
    }
    S->gettime(&tm);
    t0 = now_us();
#ifdef RL_V66
    S->v66_busy_ms = now_ms32() | 1u;              /* the watch thread feeds the key watchdog until the write returns */
#endif
    rc = nz ? S->wdf(clip_file(S->clip_id, S->file_index), &tm, size, z, nz) : -1;
#ifdef RL_V65
    uint64_t v65_t1 = now_us();                   /* data write done ; flush of the directory entry and FAT after it */
#endif
    if (rc == 0) {                      /* directory entry and FAT out of Sony's cache */
        uint32_t fh = 0;
        int fr = S->open_(S->path, &fh, 6u);
        if (fr == 0) { fr = S->flush_(fh); S->close_(fh); }
        if (fr != 0) { S->flush_errors++; log1("flush_error", (uint32_t)fr); rc = fr ? fr : -1; }
    }
    ms = (uint32_t)rl_udiv64(now_us() - t0, 1000u);
#ifdef RL_V66
    S->v66_busy_ms = 0;
#endif
    if (ms > S->write_max_ms) S->write_max_ms = ms;
    DMB();
    for (i = 0; i < n; i++) {           /* sentinel laid again before the slot goes back to W0 */
        S->slot_t[idx[i]] = 0;
#ifdef RL_V66
        {   /* v6.6 (audit V64 #9): the sentinel is proof instrumentation of V4x (never decides anything since V49): checked only
             * on a slot laid before its view (all slots before each clip, then 1 slot in 24), and on the first 3 views of a clip */
            uint32_t sl = idx[i], k = S->v66_sent_k++;
#ifdef RL_V67
            if (v67_sent_check(S->v66_laid[sl])) {
#else
            if (S->v66_laid[sl] && v66_sent_sample(k)) {
#endif
                uint32_t c, fl, ll, f = sent_check(sh->slot_pa[sl], &c, &fl, &ll);
                lbuf l; l.n = 0; ls(&l, "slot_check"); lkv(&l, "k", k); lkv(&l, "slot", sl); lkv(&l, "seq", sh->slot_seq[sl]);
                lkx(&l, "stub_flags", S->slot_f[sl]); lkx(&l, "sent_flags", f); lkv(&l, "zones_chg", (c >> 16) & 0xFFu);
                lkv(&l, "first_line", fl); lkv(&l, "last_line", ll); lflush(&l);
                if (f & RL_SF_TAIL) S->proven_sent++;
                S->v66_sent_checked++;
            }
            S->v66_laid[sl] = 0;
            if ((S->v66_sent_lay_k++ % V66_SENT_EVERY) == 0u) {
                if (sent_lay(sh->slot_pa[sl]) != 0) { S->card_dead = 1; sh->arm = 0; log1("sentinel_lay_error", sl); }
                else S->v66_laid[sl] = 1;
            }
        }
#elif defined(RL_V49)
        {   /* v4.9: sparse sentinel read here, after the card write (out of the write path), then laid again */
            uint32_t sl = idx[i], c, fl, ll, f = sent_check(sh->slot_pa[sl], &c, &fl, &ll);
            lbuf l; l.n = 0; ls(&l, "slot_check"); lkv(&l, "slot", sl); lkv(&l, "seq", sh->slot_seq[sl]); lkx(&l, "stub_flags", S->slot_f[sl]);
            lkx(&l, "sent_flags", f); lkv(&l, "head_chg", c >> 24); lkv(&l, "zones_chg", (c >> 16) & 0xFFu); lkv(&l, "zones", sp_nz() - 2u);
            lkv(&l, "last_chg", (c >> 8) & 0xFFu); lkv(&l, "spare_chg", c & 0xFFu); lkv(&l, "first_line", fl); lkv(&l, "last_line", ll);
            lkx(&l, "a390", sh->slot_a390[sl]); lkx(&l, "pa", sh->slot_pa[sl]); lflush(&l);
            if (f & RL_SF_TAIL) S->proven_sent++;
        }
#endif
#ifndef RL_V66
        if (sent_lay(sh->slot_pa[idx[i]]) != 0) { S->card_dead = 1; sh->arm = 0; log1("sentinel_lay_error", idx[i]); }
#endif
        DMB();
        sh->slot_state[idx[i]] = V69_FREED;
    }
    {
        lbuf l; l.n = 0; ls(&l, "file"); lkv(&l, "clip", S->clip_id); lkv(&l, "idx", S->file_index);
        lkv(&l, "n", n); lkv(&l, "first", h->fr[0].seq); lkv(&l, "size", size); lkv(&l, "zones", nz);
        lkx(&l, "rc", (uint32_t)rc); lkv(&l, "ms", ms); lflush(&l);
    }
#ifdef RL_V65
    {   /* v6.5: slow write (camera 15:31: 1311 then 2452 ms for 10 MB files in 7 zones, same size and zones as the 262 ms
         * ones): data write and FAT / directory flush timed apart, card free clusters (read just before by card_room),
         * place of the file in the clip, views waiting, time since the previous write ended */
        uint32_t wdf = (uint32_t)rl_udiv64(v65_t1 - t0, 1000u), now = (uint32_t)rl_udiv64(now_us(), 1000u), wait = 0;
        if (wdf > S->v65_wdf_max) S->v65_wdf_max = wdf;
        if (ms >= V65_SLOW_WRITE_MS) {
            for (i = 0; i < S->nslots; i++) if (sh->slot_state[i] == RL_SLOT_FILLED) wait++;
            S->v65_slow_writes++;
            lbuf l; l.n = 0; ls(&l, "v65_slow_write"); lkv(&l, "clip", S->clip_id); lkv(&l, "idx", S->file_index); lkv(&l, "n", n);
            lkv(&l, "size", size); lkv(&l, "zones", nz); lkv(&l, "wdf_ms", wdf); lkv(&l, "flush_ms", ms - wdf); lkv(&l, "ms", ms);
            lkv(&l, "wait", wait); lkv(&l, "lost_ring", sh->lost_ring); lkv(&l, "mb_on", (uint32_t)(S->bytes_written >> 20));
            lkv(&l, "free_cl", S->free_clusters); lkv(&l, "cl", S->cluster); lkv(&l, "gap_ms", now - ms - S->v65_last_wend_ms);
            lkv(&l, "n_slow", S->v65_slow_writes); lflush(&l);
        }
        S->v65_last_wend_ms = now;
    }
#endif
#ifdef RL_V70C
    if (rc == 0 && v70c_note(&S->v70_st, size, ms)) {
        lbuf l; l.n = 0; ls(&l, "v70_slow"); lkv(&l, "clip", S->clip_id); lkv(&l, "idx", S->file_index); lkv(&l, "ms", ms);
        lkv(&l, "mb_since_on", S->v70_st.last_slow_mb_on); lkv(&l, "free_cl", S->free_clusters); lflush(&l);
    }
#endif
    if (rc != 0) {                       /* V22: an error leaves an empty file and lost clusters: stop, no retry */
        S->write_errors++;
        S->card_dead = 1;
        sh->arm = 0;
        return -1;
    }
    S->file_index++; S->files_ok++; S->frames_written += n;
    S->bytes_written += size; S->write_us += now_us() - t0;
    return (int)n;
}

static void status_line(const char *tag) {
    rl_shared *sh = S->sh;
    lbuf l; l.n = 0; ls(&l, tag);
    lkv(&l, "state", sh->state); lkv(&l, "calls", sh->calls); lkv(&l, "id4", sh->calls_target);
    lkv(&l, "armed", sh->frames_armed); lkv(&l, "done", sh->frames_done); lkv(&l, "seq", sh->seq);
    lkv(&l, "skipped", sh->skipped); lkv(&l, "lost_ring", sh->lost_ring); lkv(&l, "lost_busy", sh->lost_busy); lkv(&l, "lost_nodone", sh->lost_nodone); lkv(&l, "prepared", sh->frames_prepared); lkv(&l, "start_refused", sh->start_refused); lkv(&l, "type", sh->raw_type);
    lkv(&l, "pipe", sh->pipeline); lkv(&l, "prep_poll", sh->prep_poll); lkv(&l, "prep_late", sh->prep_late); lkv(&l, "miss_prep", sh->miss_prep); lkv(&l, "reent", sh->reent);
    lkv(&l, "proven", S->proven_sent); lkv(&l, "dropped", S->drop_unproven);
    lkv(&l, "files", S->files_ok); lkv(&l, "written", S->frames_written); lkv(&l, "werr", S->write_errors);
    lkx(&l, "aif_st", sh->last_aif_st); lkv(&l, "irq36", irq_count(36)); lkv(&l, "irq36_max_s", S->irq_max_per_s);
    lflush(&l);
}

/* Disarm and give everything back. Idempotent (stop_lock) ; called by the writer thread (stages, guards,
 * clip end, OFF request) and, as a last resort, by OFF if the thread is stuck in a card write. */
static void stop_all(void) {
    rl_shared *sh = S->sh;
    uint32_t i;
    if (__atomic_exchange_n(&S->stop_lock, 1u, __ATOMIC_ACQ_REL)) return;
    if (!sh || !S->patched) { if (sh) sh->arm = 0; S->stopped_once = 1; return; }
    sh->arm = 0;
    DSB();
    for (i = 0; i < 600u && sh->state == RL_ST_RUNNING; i++) sleep_ms(5);   /* 3 s: the stub cleans at its next frames */
    if (f2_unpatch() != 0) { log1("UNPATCH_FAILED_REBOOT_THE_CAMERA", S->faults); S->hook_stale = 1; say(MSG_HOOK_STALE); }
    else if (!hook_gone_after_unpatch()) { S->hook_stale = 1; say(MSG_HOOK_STALE); }
    if (sh->state == RL_ST_RUNNING && !S->hook_stale) force_restore();   /* hook still seen: the stub cleans itself */
    status_line("disarmed");
    if (sh->w0_stuck) { log1("W0_STUCK_REBOOT_THE_CAMERA", 1); say(MSG_W0_STUCK); }
    S->stopped_once = 1;
}

/* ---- card test and verdict (asked by owner for other users, 06/12) ------------------------------
 * A few seconds of files shaped like the real ones (header zone + 6 slots of the ring, one direct write
 * each, flushed), rate of the second half (the card's cache fills first: the owner's card gave 623 MB/s on its
 * first 512 MB, then 45 to 56, PLAN-OUI-NON), files removed afterwards. Contents = whatever the ring holds,
 * never kept. Done BEFORE the hook is posed. B6: the first error (write or flush) ends the test with 0
 * (refusal), no more write. */
#define TEST_US         5000000u
#define TEST_MAX_FILES  80u
static uint32_t card_test(void) {
    uint32_t idx[RL_MAX_FPF], pa[RL_MAX_SLOTS], i, n = 0, hz, size, nz, failed = 0;
    uint64_t t_start = now_us(), half_bytes = 0, half_us = 0;
    rl_zone z[RL_MAX_ZONES];
    fsystime_t tm;
    char p[32] = "A:/RAWLIVE/T0000000.BIN";
    for (i = 0; i < S->nslots; i++) pa[i] = S->ring_base + i * S->slot_stride;
    for (i = 0; i < RL_MAX_FPF; i++) idx[i] = i < S->nslots ? i : i - S->nslots;   /* nslots >= 4 */
    hz = rl_hdr_zone(RL_MAX_FPF, S->frame_stored, S->align);
    size = hz + RL_MAX_FPF * S->frame_stored;
    nz = rl_zones(S->hdr_pa, hz, pa, idx, RL_MAX_FPF, S->frame_stored, z);
    if (!nz || !card_room(size * 4u)) return 0;
    S->gettime(&tm);
    while (n < TEST_MAX_FILES && now_us() - t_start < TEST_US && !S->stopping) {
        uint64_t t0 = now_us(), dt;
        uint32_t fh = 0;
        int rc, fr;
        put_dec(p + 12, n, 7);
        rc = S->wdf(p, &tm, size, z, nz);
        n++;
        if (rc != 0) { log1("card_test_write_error", (uint32_t)rc); failed = 1; break; }
        fr = S->open_(p, &fh, 6u);
        if (fr == 0) { fr = S->flush_(fh); S->close_(fh); }
        if (fr != 0) { log1("card_test_flush_error", (uint32_t)fr); failed = 1; break; }
        dt = now_us() - t0;
        if (now_us() - t_start >= TEST_US / 2u || n > TEST_MAX_FILES / 2u) { half_bytes += size; half_us += dt; }
    }
    for (i = 0; i < n; i++) { put_dec(p + 12, i, 7); S->remove_(p); }
    if (failed) { S->card_dead = 1; return 0; }
#ifdef RL_SERIE
    S->test_peak = (uint64_t)n * size;               /* all n files were on the card at once */
#endif
    if (!half_us) { half_bytes = (uint64_t)n * size; half_us = now_us() - t_start; }
    return half_us ? (uint32_t)rl_udiv64(half_bytes * 1000000u, half_us) : 0;
}

/* Verdict: 80 % of the measured rate, full width 2016, fixed cadence, height reduced to what fits.
 * 0 = OK, 1 = slow card (smaller frame), 2 = too slow (refused). Text also in /tmp_bt/mods/rawlive.txt. */
#define MIN_LINES       240u
#ifdef RL_V66
/* v6.6 (audit V64 #34): honest verdict: the band's need at 23.976 views per s against the card measured at ON ; slow = the
 * even skipping of V65 will drop about one view in two while the card is behind ; advised band shown on screen and in the text */
static void v66_card_check(void) {
    uint32_t adv = 0, need, slow;
    if (!S->card_Bps || !S->v56_stored) return;
    slow = (uint32_t)v66_card_verdict(S->card_Bps, S->v56_stored, S->lb, V56_BAND_LINES, V56_NB, &adv);
    need = v66_need_Bps(S->v56_stored);
    if (slow != S->v66_slow_card || adv != S->v66_advise) S->v66_slow_said = 0;
    S->v66_slow_card = slow; S->v66_advise = adv;
    {
        lbuf l; long fd;
        l.n = 0;
        ls(&l, slow ? "Carte lente : la bande " : "Carte OK : la bande "); lu(&l, S->v56_lines); ls(&l, " lignes demande ");
        lu(&l, need >> 20); ls(&l, " Mo/s a 23,976 i/s, carte "); lu(&l, S->card_Bps >> 20); ls(&l, " Mo/s");
        if (slow) { ls(&l, " : environ 1 vue sur 2 sautee quand la carte est en retard. Bande conseillee : "); lu(&l, adv); ls(&l, " lignes"); }
        lflush(&l);
        fd = sc3(SYS_open, (long)"/tmp_bt/mods/rawlive.txt", O_WRONLY | O_CREAT | 01000 /* O_TRUNC */, 0644);
        if (fd >= 0) { sc3(SYS_write, fd, (long)l.b, l.n); sc3(SYS_close, fd, 0, 0); }
    }
}
#endif
static void verdict(uint32_t fps_mhz) {
    /* v4: the ring is a reservoir for the whole clip (CLIP_US): its slots, less the one W0 fills and the one
     * being prepared, absorb (nslots - 2) frames over the clip whatever the height: the card only has to
     * carry fps - (nslots - 2) / clip_s frames per second */
    uint32_t res_mhz = S->nslots > 2u ? (uint32_t)rl_udiv64((uint64_t)(S->nslots - 2u) * 1000000000u, CLIP_US) : 0u;
    uint32_t eff_mhz = fps_mhz > res_mhz + 1000u ? fps_mhz - res_mhz : 1000u;
    uint64_t per_line = (uint64_t)S->lb * eff_mhz;               /* bytes per second per line x 1000 */
    uint32_t want = S->lines, fit;
#if !RL_V_FULL
    if (want > RED_LINES) want = RED_LINES;                       /* v4.4: reduced variants always test a reduced height */
#endif
    S->budget_Bps = (uint32_t)rl_udiv64((uint64_t)S->card_Bps * 80u, 100u);

    fit = per_line ? (uint32_t)rl_udiv64((uint64_t)S->budget_Bps * 1000u, per_line) : 0;
    fit &= ~15u;                                                      /* whole 16-line groups */
#if RL_V_FULL
    (void)want; S->verdict = 0;                                       /* v4.4: never reduced, never refused: ring burst */
    { lbuf l; l.n = 0; ls(&l, "v44_full_no_reduction"); lkv(&l, "fit", fit); lkv(&l, "lines", S->lines); lflush(&l); }
#else
    if (fit >= want) { S->verdict = want < S->lines ? 1u : 0u; if (want < S->lines) set_geometry(want); }
    else if (fit >= MIN_LINES) { S->verdict = 1; set_geometry(fit); }
    else S->verdict = 2;
#endif
    {
        uint64_t bps = rl_udiv64((uint64_t)S->frame_stored * fps_mhz, 1000u);
        S->free_min = (S->card_ok && bps) ? (uint32_t)rl_udiv64((uint64_t)S->free_clusters * S->cluster, bps * 60u) : 0;
    }
    {
        lbuf l; long fd;
        l.n = 0;
        ls(&l, S->verdict == 0 ? "Carte OK" : S->verdict == 1 ? "Carte lente : format reduit" : "Carte trop lente : video RAW impossible");
        ls(&l, " | "); lu(&l, S->lb); lc(&l, 'x'); lu(&l, S->lines); ls(&l, " a "); lu(&l, fps_mhz / 1000u); lc(&l, ',');
        lu(&l, (fps_mhz % 1000u) / 10u); ls(&l, " i/s | carte "); lu(&l, S->card_Bps >> 20); ls(&l, " Mo/s | place "); lu(&l, S->free_min); ls(&l, " min");
#ifdef RL_V66
        (void)fd;
        l.n = 0; ls(&l, "v44_verdict_replaced_by_v66");   /* the V44 sentence (whole frame, 11.55 i/s) no longer shown */
        lflush(&l);
    }
    v66_card_check();
}
#else
        lflush(&l);
        fd = sc3(SYS_open, (long)"/tmp_bt/mods/rawlive.txt", O_WRONLY | O_CREAT | 01000 /* O_TRUNC */, 0644);
        if (fd >= 0) { sc3(SYS_write, fd, (long)l.b, l.n); sc3(SYS_close, fd, 0, 0); }
    }
}
#endif

/* ---- threads ------------------------------------------------------------------------------------ */
/* Raw clone (as RawBurst), stack mmap'ed with its lowest page PROT_NONE (guard page). */
static int start_thread(void (*fn)(void), uint32_t size, uint32_t *base_out) {
    long stk = sc6(SYS_mmap2, 0, (long)size, 3, 0x22, -1, 0);
    if (is_err(stk)) return -1;
    if (sc3(SYS_mprotect, stk, 4096, 0) != 0) { sc3(SYS_munmap, stk, (long)size, 0); return -1; }
    *base_out = (uint32_t)stk;
    {
        register long r0 __asm__("r0") = (long)CLONE_FLAGS;
        register long r1 __asm__("r1") = stk + (long)size;
        register long r2 __asm__("r2") = 0;
        register long r3 __asm__("r3") = 0;
        register long r4 __asm__("r4") = (long)fn;
        register long r7 __asm__("r7") = SYS_clone;
        __asm__ volatile("svc #0\n\tcmp r0, #0\n\tbne 1f\n\tblx r4\n\tmov r7, #1\n\tmov r0, #0\n\tsvc #0\n1:\n\t"
                         : "+r"(r0) : "r"(r1), "r"(r2), "r"(r3), "r"(r4), "r"(r7) : "memory", "lr", "cc");
        return is_err(r0) ? -1 : 0;
    }
}

/* B7: heartbeat, independent of card writes (a write can block the writer for hundreds of ms). If im.elf
 * dies, this thread dies with it, sh->hb stops and the stub disarms itself after hb_limit target starts. */
static void heartbeat(void) {
    sc3(SYS_prctl, 15 /* PR_SET_NAME */, (long)"rawlive-hb", 0);
    S->hb_alive = 1;
#ifdef RL_V66
    while (!S->hb_stop) { if (S->sh) { S->sh->hb++; v66_tq_put(&S->v66_tq, now_us(), S->sh->seq); } sleep_ms(HB_MS); }   /* view clock */
#else
    while (!S->hb_stop) { if (S->sh) S->sh->hb++; sleep_ms(HB_MS); }
#endif
    S->hb_alive = 0;
}

/* Rate: target starts counted for 1 s with the hook in place and arm = 0 (passthrough). */
static uint32_t measure_rate(void) {
    rl_shared *sh = S->sh;
    uint32_t c0 = sh->calls_target, c1, w;
    uint64_t a, dt;
    for (w = 0; w < 1500u && sh->calls_target == c0 && !S->stopping; w++) sleep_ms(10);  /* menu closing: 15 s */
    c0 = sh->calls_target; a = now_us();
    S->irq_last = irq_count(36);
    sleep_ms(RL_RATE_MS);
    c1 = sh->calls_target; dt = now_us() - a;
    {   uint32_t q = irq_count(36);
        S->irq_base_per_s = dt ? (uint32_t)rl_udiv64((uint64_t)(q - S->irq_last) * 1000000u, dt) : 0;
        S->irq_last = q; S->irq_last_us = now_us(); }
    return dt ? (uint32_t)rl_udiv64((uint64_t)(c1 - c0) * 1000000000u, dt) : 0;
}

/* Ring, header zone, clip folder (stages 2 and 3). 0 ok ; on refusal the DMM unit is already given back. */
static int ring_setup(void) {
    uint32_t unit, i;
#if RL_ZERO_PAD
    long hm;
#endif
    set_geometry(S->lines);
    /* any geometry of this type fits (v4: type 2 slots are half the size of type 0: twice the reservoir) */
    /* v4.2: one spare line after the frame (h_plus, and the sentinel zone 4) */
    S->slot_stride = (((S->lb * (LINES_MAX + 1u) + 511u) & ~511u) + SLOT_STRIDE_ALIGN - 1u) & ~(SLOT_STRIDE_ALIGN - 1u);
    unit = ring_get();
    if (unit < RING_MIN) { ring_put(); log1("refused_ring_unit", unit); return -1; }
    S->ring_size = unit;
    for (i = 0; i < RL_MAX_SLOTS && (i + 1u) * S->slot_stride + RL_HDR_PAGE + ALIGN_MAX <= unit; i++) {}
    S->nslots = i;
    if (S->nslots < 4u) { ring_put(); log1("refused_ring_small", S->nslots); return -1; }
    S->hdr_pa = S->ring_base + S->nslots * S->slot_stride;          /* header zone after the slots */
    S->hdr_zone_max = RL_HDR_PAGE + ALIGN_MAX;
#if RL_ZERO_PAD
    for (i = 0; i < S->hdr_zone_max; i += 4096u) {              /* page by page, one mapping at a time */
        uint32_t k; int bad = 0;
        hm = devmem_map((S->hdr_pa + i) >> 12, DM_RW_IO, 0);
        if (hm == -1) { ring_put(); log1("refused_hdr_map", i); return -1; }
        for (k = 0; k < 4096u && !bad; k += 4u) bad = dm_wr(hm, k, 0);
        devmem_unmap(hm);
        if (bad) { ring_put(); log1("refused_hdr_fault", i); return -1; }
    }
#endif
#ifdef RL_V57
    if (S->stage == STAGE_CLIP) {         /* v5.7: the clip folder is made at each trigger start (v57_clip_open) */
        S->mkdir_("A:/RAWLIVE");
        return 0;
    }
#endif
    for (i = 0; i < 100u; i++) {          /* new clip folder ; none created -> refused */
        S->mkdir_("A:/RAWLIVE");
        if (S->mkdir_(clip_dir(S->clip_id)) == 0) break;
        S->clip_id++;
    }
    if (i == 100u) { ring_put(); log1("refused_no_clip_folder", 0); return -1; }
    return 0;
}

#ifdef RL_V57
/* ==== v5.7: a button starts and stops the RAW clip ==============================================================
 * ON arms nothing: F2 hook posed, DMM unit reserved, stub at rest (arm = 0: it counts id4 and reads AIF+0x404, no write).
 * The EventManager::push hook (Mod Loader v2, 0x0655a598, 8.2.5.7 only) sees every key: rb_core.c decides. The worker polls
 * rb_poll(): START = new clip folder + mode B armed as V56 ; STOP = arm = 0, CLEANED waited, views drained, clip closed. */
#include "rb_core.c"
#ifdef RL_V62
#include "rd62.c"
#endif
#ifdef RL_V63
#include "rd63.c"
#ifdef RL_V64
#include "rd64.c"
static void v64_eye_seen(void);
#endif
#ifdef RL_V65
#include "rd65.c"
#endif
static void v63_clip_reset(void);
static void v63_clip_end(uint64_t t);
#endif
#ifdef RL_V60
static void v60_msg(uint32_t code, uint32_t ms, const char *txt);
static void v60_msg_clear(uint32_t code);
static void v60_ppf_log(void);
#endif
#ifdef RL_V58
static void v58_show_on(uint64_t t0);
static void v58_show_off(void);
static void v58_log(const char *tag);
#endif

/* Field offsets of rl_state for the offline Unicorn test only (build-v57/test_v57_unicorn.py). */
__attribute__((used)) const uint32_t rl_v57_offsets[10] = {
    __builtin_offsetof(rl_state, magic), __builtin_offsetof(rl_state, v57_hook), __builtin_offsetof(rl_state, rb),
    __builtin_offsetof(rl_state, rel_del), __builtin_offsetof(rl_state, ev_freed), __builtin_offsetof(rl_state, ev_kept),
    __builtin_offsetof(rl_state, presuspends), __builtin_offsetof(rl_state, susp_installed), __builtin_offsetof(rl_state, evr_w),
    sizeof(rl_state) };
#ifdef RL_V66
/* Field offsets for the offline Unicorn test only (build-v66/test_push_sur_v66_unicorn.py): hook disarm. */
__attribute__((used)) const uint32_t rl_v66_offsets[7] = {
    __builtin_offsetof(rl_state, sh), __builtin_offsetof(rl_state, stage), __builtin_offsetof(rl_state, v66_hk_dis),
    __builtin_offsetof(rl_state, v66_ext_dis), __builtin_offsetof(rl_shared, arm), __builtin_offsetof(rl_shared, v55_pipe),
    __builtin_offsetof(rl_state, v66_s1_pipe) };
#endif
static uint32_t now_ms32(void) {
    uint32_t ts[2] = { 0, 0 };
    sc3(SYS_clock_gettime, 1, (long)ts, 0);
    return ts[0] * 1000u + ts[1] / 1000000u;
}

/* Original EventManager::push: the 12 bytes the loader replaced, then the resume word 0x0655a5a5 (reference layout,
 * moved by the RLC1 table: the only relocated word of this mod). Same bytes as arcade/platform/camera/evpush_tramp.S. */
extern uint32_t ev_push_orig(void *mgr, void *ev, uint32_t notify) __attribute__((visibility("hidden")));
__asm__(".pushsection .text\n"
        ".balign 4\n"
        ".global ev_push_orig\n"
        ".hidden ev_push_orig\n"
        ".thumb\n"
        ".thumb_func\n"
        ".type ev_push_orig, %function\n"
        "ev_push_orig:\n"
        "    push.w {r4, r5, r6, r7, r8, lr}\n"
        "    sub sp, #16\n"
        "    mov r4, r0\n"
        "    add r7, sp, #8\n"
        "    mov r0, r1\n"
        "    ldr.w pc, [pc, #0]\n"
        "    .word 0x0655a5a5\n"
        ".popsection\n");

/* A-14 (arcade_mod.c ev_give_back): a swallowed event goes back to Sony's heap by Sony's own Event::~Event then operator
 * delete, only on the proven path (release checked at ON, notify 0, shape 0x0104, counters at 1) ; else it is kept. */
#define EVR_DTOR         0x841042u
#define EVR_DTOR_FNV     0xadb70f96u
#define EVR_PLDTOR       0x84145cu
#define EVR_PLDTOR_FNV   0x354f0885u
#define EVR_DEL_PLT      0x0fef74u
#define EVR_DEL_FNV      0x4559acedu
#define EVR_PLD_PLT      0x101c0cu
#define EVR_PLD_FNV      0x23d3fe65u
static uint32_t v57_fnv(uint32_t a, uint32_t n) {
    const volatile uint8_t *d = (const volatile uint8_t *)a;
    uint32_t h = 0x811c9dc5u;
    while (n--) { h ^= *d++; h *= 0x01000193u; }
    return h;
}
static int v57_lib_range(const char *lib, uint32_t a, uint32_t n, uint32_t fnv) {
    return maps_scan(lib, a) && maps_scan(lib, a + n - 16u) && v57_fnv(a, n) == fnv;
}
static void v57_release_setup(void) {
    const char *L = "/usr/lib/libObj.so";
    uint32_t base = maps_scan(L, 0), bad = 0;
    S->rel_del = 0; S->rel_dtor = 0; S->libobj = base;
    if (!base) bad = 1u;
    else {
        if (!v57_lib_range(L, base + EVR_DTOR, 42u, EVR_DTOR_FNV)) bad |= 2u;
        if (!v57_lib_range(L, base + EVR_PLDTOR, 64u, EVR_PLDTOR_FNV)) bad |= 4u;
        if (!maps_scan(L, base + EVR_DEL_PLT) || v57_fnv(base + EVR_DEL_PLT, 12u) != EVR_DEL_FNV) bad |= 8u;
        if (!maps_scan(L, base + EVR_PLD_PLT) || v57_fnv(base + EVR_PLD_PLT, 12u) != EVR_PLD_FNV) bad |= 16u;
    }
    if (bad) { log1("v57_ev_release_off", bad); return; }
    S->rel_dtor = (base + EVR_DTOR) | 1u;
    DMB();
    S->rel_del = base + EVR_DEL_PLT;               /* ARM code (bit 0 clear) */
    log1("v57_ev_release_on", base);
}
static void v57_give_back(void *ev, uint32_t notify) {
    uint32_t why = 0;
    void (*del)(void *) = (void (*)(void *))S->rel_del;
    if (!del) why = 1u;
    else if (notify & 0xffu) why = 2u;
    else {
        const volatile uint32_t *e = (const volatile uint32_t *)ev;
        uint32_t rc = e[0], pl = e[3];
        if ((e[2] & 0xffffu) != 0x0104u) why = 4u;
        else if (!rc || (rc & 3u) || *(const volatile uint32_t *)rc != 1u) why = 8u;
        else if (pl) {
            uint32_t prc = (pl & 3u) ? 0u : ((const volatile uint32_t *)pl)[1];
            if (!prc || (prc & 3u) || *(const volatile uint32_t *)prc != 1u) why = 16u;
        }
    }
    if (why) {
        if (!S->ev_kept_first) S->ev_kept_first = ((const volatile uint32_t *)ev)[1];
        S->ev_kept_why |= why; S->ev_kept++;
        return;
    }
    ((void (*)(void *))S->rel_dtor)(ev);
    del(ev);
    S->ev_freed++;
}

/* The hook (Sony's input thread). Never blocks: one clock read, rb_on_event, a note in a ring for the log. */
__attribute__((used)) uint32_t rl_event_push(void *mgr, void *ev, uint32_t notify) {
    uint32_t id, now; int r;
    if (S->magic != RL_STATE_MAGIC || S->v57_hook != V57_HOOK_MAGIC || !ev) return ev_push_orig(mgr, ev, notify);
    id = ((const volatile uint32_t *)ev)[1];
    now = now_ms32();
    r = rb_on_event(&S->rb, id, now);
#ifdef RL_V66
    /* v6.6 (audit V64 #1, #11, #37): during a clip, an eye event (display about to switch), the mode dial, or MENU / Playback
     * given to Sony disarm the stub here, on Sony's input thread, before Sony acts: pipeline off, then arm = 0 (one word each,
     * the stub ends its view and gives everything back at its next id4) ; the worker only does the bookkeeping. S1: pipeline off. */
    if (S->rb.recording && S->sh && S->stage == STAGE_CLIP) {
        rl_shared *hsh = S->sh;
        uint32_t e = RB_IS_EYE(id) && (id & 3u) && (id & 3u) != 3u;
#ifdef RL_V67
        /* v6.7 (audit V66 #2): a REC event given to Sony during a clip (C1 / C2 trigger, or the key watchdog passing) starts
         * Sony's film: disarm here too, before Sony acts */
        uint32_t recp = r == RB_PASS && (id & ~0xfu) == 0x15010040u;
        if (recp && hsh->arm) S->v67_hk_rec++;
        if (e || id == RB_EV_MODE_DIAL || recp || (r == RB_PASS && (id == RB_MENU_PRESS || id == RB_PLAY_PRESS))) {
#else
        if (e || id == RB_EV_MODE_DIAL || (r == RB_PASS && (id == RB_MENU_PRESS || id == RB_PLAY_PRESS))) {
#endif
            hsh->v55_pipe = 0u; DMB(); hsh->arm = 0; DSB();
            S->v66_ext_dis = 1; S->v66_hk_id = id; S->v66_hk_dis++;
        } else if (id == RB_S1_PRESS && hsh->v55_pipe) { hsh->v55_pipe = 0u; DSB(); S->v66_s1_pipe++; }
    }
#endif
#ifdef RL_V60
#ifdef RL_V64
    if ((S->rb.live || S->rb.prep) && ((id >> 16) == 0x1501u || id == RB_EV_MODE_DIAL || r == RB_SWALLOW || RB_IS_EYE(id) || id == RB_EV_SCREEN)) {
#else
    if ((S->rb.live || S->rb.prep) && ((id >> 16) == 0x1501u || id == RB_EV_MODE_DIAL || r == RB_SWALLOW)) {
#endif
        uint32_t i = __sync_fetch_and_add(&S->evr_w, 1u) & (V57_EVR_N - 1u);
        S->evr_id[i] = id; S->evr_ms[i] = now;
        S->evr_v[i] = (uint32_t)r | (S->rb.recording << 1) | (S->rb.sony_rec << 2) | (S->rb.prep << 3) | (S->rb.sony_known << 4);
        S->evr_i36[i] = S->v60_irq36_hs; S->evr_id4[i] = S->v60_id4_ok ? S->v60_id4_mhz : 0u;
    }
#else
    if (S->rb.live && ((id >> 16) == 0x1501u || id == RB_EV_MODE_DIAL || r == RB_SWALLOW)) {
        uint32_t i = __sync_fetch_and_add(&S->evr_w, 1u) & (V57_EVR_N - 1u);
        S->evr_id[i] = id; S->evr_ms[i] = now; S->evr_v[i] = (uint32_t)r | (S->rb.recording << 1);
    }
#endif
    if (r == RB_SWALLOW) { v57_give_back(ev, notify); return 0; }   /* EventManager::push always returns 0 */
    return ev_push_orig(mgr, ev, notify);
}
static void v57_ev_drain(void) {
    uint32_t w = S->evr_w;
    if (w - S->evr_r > V57_EVR_N) { log1("v57_ev_lost", w - S->evr_r - V57_EVR_N); S->evr_r = w - V57_EVR_N; }
    while (S->evr_r != w) {
        uint32_t i = S->evr_r & (V57_EVR_N - 1u);
        lbuf l; l.n = 0; ls(&l, "v57_ev"); lkx(&l, "id", S->evr_id[i]); lkv(&l, "swallowed", S->evr_v[i] & 1u);
        lkv(&l, "rec", (S->evr_v[i] >> 1) & 1u); lkv(&l, "ms", S->evr_ms[i]); lkv(&l, "trig", rb_is_trigger(&S->rb, S->evr_id[i]));
#ifdef RL_V60
        lkv(&l, "sony_films", (S->evr_v[i] >> 2) & 1u); lkv(&l, "prep", (S->evr_v[i] >> 3) & 1u); lkv(&l, "sony_known", (S->evr_v[i] >> 4) & 1u);
        lkv(&l, "irq36_hs", S->evr_i36[i]); lkv(&l, "id4_mhz_1s", S->evr_id4[i]);
#endif
        lflush(&l);
        S->evr_r++;
    }
}

/* ---- sleep guard (arcade_mod.c suspend hook, also WiFiSync): im.elf opens /sys/power/state before a sleep. The GOT
 * words of open and close are pointed at us ; at that open the clip and the F2 hook are stopped before Linux sleeps. */
#define IM_SUSP_PATH     0x0000bf5eu
#define IM_SUSP_PATH_FNV 0xed5e4459u
#define IM_SUSP_FN       0x000093d8u
#define IM_SUSP_FN_FNV   0x30bc56dfu
#define IM_OPEN_PLT      0x00008e6cu
#define IM_OPEN_PLT_FNV  0x379a950du
#define IM_CLOSE_PLT     0x00009024u
#define IM_CLOSE_PLT_FNV 0xfcd32f4eu
#define IM_OPEN_GOT      0x00014c20u
#define IM_CLOSE_GOT     0x00014cacu
/* /proc/self/maps: 1 if [a, a + n) lies in one mapping with perm[0] = 'r' (and 'w' if want_w) ; with `plain`, 1 only if a
 * lies in an executable mapping of libc, libpthread or im.elf (a GOT word nobody interposed). */
static int v57_maps(uint32_t a, uint32_t n, int want_w, int plain) {
    long fd = sc3(SYS_open, (long)"/proc/self/maps", O_RDONLY, 0);
    char buf[512], line[200];
    int lp = 0, k, i, res = 0, done = 0;
    if (fd < 0) return 0;
    while (!done && (k = (int)sc3(SYS_read, fd, (long)buf, sizeof buf)) > 0) {
        for (i = 0; i < k && !done; i++) {
            int adv; uint32_t lo, hi; const char *p = line, *perm;
            if (buf[i] != '\n') { if (lp < (int)sizeof line - 1) line[lp++] = buf[i]; continue; }
            line[lp] = 0; lp = 0;
            lo = hex_u32(p, &adv); p += adv; if (*p != '-') continue; p++;
            hi = hex_u32(p, &adv); p += adv; while (*p == ' ') p++;
            perm = p;
            if (a < lo || a >= hi) continue;
            done = 1;
            if (!plain) res = perm[0] == 'r' && (!want_w || perm[1] == 'w') && a + n <= hi;
            else {
                int j, has = 0;
                for (j = 0; line[j]; j++)
                    if ((line[j] == 'l' && line[j + 1] == 'i' && line[j + 2] == 'b' && (line[j + 3] == 'c' || line[j + 3] == 'p')) ||
                        (line[j] == 'i' && line[j + 1] == 'm' && line[j + 2] == '.' && line[j + 3] == 'e')) has = 1;
                res = perm[2] == 'x' && has;
            }
        }
    }
    sc3(SYS_close, fd, 0, 0);
    return res;
}
static int v57_im_is(uint32_t a, uint32_t n, uint32_t fnv) { return v57_maps(a, n, 0, 0) && v57_fnv(a, n) == fnv; }
static void v57_presuspend(void) {
    uint32_t i;
    S->presuspends++;
    if (!S->on) return;
    S->v57_susp = 1;
    S->rb.live = 0;                                /* keys back to Sony at once */
#ifdef RL_V60
    S->rb.prep = 0;
#endif
#ifdef RL_V58
    S->v58_show = 0;
#endif
#ifdef RL_V66
    if (S->sh) { S->sh->v55_pipe = 0u; DMB(); S->sh->arm = 0; }   /* v6.6 (audit #14): disarmed here, not after a card write */
#endif
    S->stopping = 1;                               /* the worker disarms, removes F2 (stop_all) */
    DSB();
    for (i = 0; i < 350u && S->patched; i++) sleep_ms(10);
}
__attribute__((used)) static int v57_open_hook(const char *path, int flags, int mode) {
    int susp = S->magic == RL_STATE_MAGIC && (uint32_t)path == IM_SUSP_PATH;
    long fd;
    if (susp) v57_presuspend();                    /* before the write to /sys/power/state */
    fd = sc3(SYS_open, (long)path, flags, mode);
    if (is_err(fd)) return -1;
    if (susp) S->susp_fd = (uint32_t)fd + 1u;
    return (int)fd;
}
__attribute__((used)) static int v57_close_hook(int fd) {
    uint32_t sf = S->susp_fd;
    if (sf && (uint32_t)fd + 1u == sf) { S->susp_fd = 0; S->resumes++; }
    return is_err(sc3(SYS_close, fd, 0, 0)) ? -1 : 0;
}
#ifdef RL_V60
__attribute__((noinline))   /* v6.0: kept as a symbol for the offline Unicorn test */
#endif
static void v57_susp_install(void) {
    volatile uint32_t *go = (volatile uint32_t *)IM_OPEN_GOT, *gc = (volatile uint32_t *)IM_CLOSE_GOT;
    uint32_t ho = (uint32_t)v57_open_hook, hc = (uint32_t)v57_close_hook, o, c;
    if (!v57_im_is(IM_SUSP_FN, 92u, IM_SUSP_FN_FNV) || !v57_im_is(IM_SUSP_PATH, 17u, IM_SUSP_PATH_FNV) ||
        !v57_im_is(IM_OPEN_PLT, 12u, IM_OPEN_PLT_FNV) || !v57_im_is(IM_CLOSE_PLT, 12u, IM_CLOSE_PLT_FNV) ||
        !v57_maps(IM_OPEN_GOT, 4u, 1, 0) || !v57_maps(IM_CLOSE_GOT, 4u, 1, 0)) { log1("v57_sleep_guard_unmatched", 0); return; }
    o = *go; c = *gc;
    if (!v57_maps(o, 4u, 0, 1) || !v57_maps(c, 4u, 0, 1)) { log1("v57_sleep_guard_busy_other_mod", o); return; }
    S->got_open_orig = o; S->got_close_orig = c; S->susp_fd = 0;
    *gc = hc; DMB();                               /* close first: it only acts once open has */
    *go = ho; DMB();
    if (*go != ho || *gc != hc) {
        if (*go == ho) *go = o;
        DMB();
        if (*gc == hc) *gc = c;
        DMB();
        log1("v57_sleep_guard_lost", 0);
        return;
    }
    S->susp_installed = 1;
    log1("v57_sleep_guard_on", 1);
}
static void v57_susp_remove(void) {
    volatile uint32_t *go = (volatile uint32_t *)IM_OPEN_GOT, *gc = (volatile uint32_t *)IM_CLOSE_GOT;
    if (!S->susp_installed) return;
    if (*go == (uint32_t)v57_open_hook) *go = S->got_open_orig;
    DMB();
    if (*gc == (uint32_t)v57_close_hook) *gc = S->got_close_orig;
    DMB();
    S->susp_installed = 0;
}

/* ---- idle windows (0.5 s): id4 rate over 1 s, IRQ 36 per s, IRQ 37 over 1 s (Sony filming) ---- */
static int v57_in24(uint32_t mhz) {
#if RL_EMU
    return mhz != 0;                               /* the emulator runs at about 7 Hz */
#elif defined(RL_V60)
    /* v6.0: 45..50 Hz is Sony filming in HD 24p (camera 06/12 12:38), never "24p ready" */
    return mhz >= RATE24F_LO && mhz < RATE24F_HI;
#else
    /* v5.7.1: v57_rate1s is the id4 rate (one id4 per Sony job, 23.7 to 26.5 Hz in 24p standby), whatever
     * S->step says: mode B forces step = 2, which made the old test use the 45..50 Hz sensor window and refuse
     * every start ("not_24p" at 23.95 Hz, camera 06/12 10:50). Accept either window. */
    return (mhz >= RATE24F_LO && mhz < RATE24F_HI) || (mhz >= RATE24_LO && mhz < RATE24_HI);
#endif
}
static void v57_win_init(uint64_t t) {
    S->v57_win_t = S->v57_win_t1 = t; S->v57_win_c = S->v57_win_c1 = S->sh->calls_target;
    S->v57_irq36_0 = irq_count(36); S->v57_irq37_0 = S->v57_irq37_1 = irq_count(37);
    S->v57_wins = 0; S->v57_rate24 = 0; S->v57_sonyrec = 0; S->v57_last_log_win = 0;
#ifdef RL_V60
    S->v60_rate_known = 0;
    if (S->v60_first_ready) {                      /* first ready: the rate just measured stands for the first window */
        S->v60_first_ready = 0;
        S->v57_rate1s = S->rate_mhz; S->v57_rate24 = v57_in24(S->rate_mhz); S->v60_rate_known = 1;
    }
#endif
}
static void v57_window(uint64_t t) {
    uint32_t c, q36, q37, r24, sr;
    uint64_t dw = t - S->v57_win_t;
    if (dw < V52_WIN_US) return;
    c = S->sh->calls_target; q36 = irq_count(36); q37 = irq_count(37);
    S->v57_rate1s = v52_mhz(c - S->v57_win_c1, t - S->v57_win_t1);   /* this window and the previous one */
    S->v57_irq37_1s = q37 - S->v57_irq37_1;
    S->v57_irq36_s = (uint32_t)rl_udiv64((uint64_t)(q36 - S->v57_irq36_0) * 1000000u, dw);
    S->v57_win_t1 = S->v57_win_t; S->v57_win_c1 = S->v57_win_c; S->v57_irq37_1 = S->v57_irq37_0;
    S->v57_win_t = t; S->v57_win_c = c; S->v57_irq36_0 = q36; S->v57_irq37_0 = q37;
    S->v57_wins++;
#ifdef RL_V60
    r24 = v57_in24(S->v57_rate1s);                 /* one window of 0.5 s is enough to decide */
    S->v60_rate_known = 1;
    sr = S->rb.sony_rec;                           /* watch thread: id4 45..50 Hz or IRQ 36 >= 80/s (IRQ 37 only logged) */
#else
    r24 = S->v57_wins >= 2u && v57_in24(S->v57_rate1s);
    sr = S->v57_irq37_1s > V57_IRQ37_MIN;
#endif
    if (r24 != S->v57_rate24 || sr != S->v57_sonyrec || S->v57_wins - S->v57_last_log_win >= 20u) {   /* change, or every 10 s */
        lbuf l; l.n = 0; ls(&l, "v57_idle"); lkv(&l, "id4_mhz_1s", S->v57_rate1s); lkv(&l, "rate24", r24);
        lkv(&l, "irq36_s", S->v57_irq36_s); lkv(&l, "irq37_1s", S->v57_irq37_1s); lkv(&l, "sony_rec", sr);
        lkv(&l, "presses", S->rb.presses); lkv(&l, "swallowed", S->rb.swallowed); lkv(&l, "passed", S->rb.passed);
        lkv(&l, "wd_passes", S->rb.wd_passes); lkv(&l, "freed", S->ev_freed); lkv(&l, "kept", S->ev_kept);
        lkx(&l, "kept_why", S->ev_kept_why); lkv(&l, "state", S->sh->state); lkv(&l, "presusp", S->presuspends); lflush(&l);
        S->v57_last_log_win = S->v57_wins;
    }
    S->v57_rate24 = r24; S->v57_sonyrec = sr;
}
static int v57_cleaned(void) {
    rl_shared *sh = S->sh;
    return sh->state != RL_ST_RUNNING && !sh->w0_stuck && !sh->guard_trip && sh->phase == RL_PH_IDLE &&
           sh->cur_slot == 0xffffffffu && sh->v53_mode == 1u && !S->card_dead && !S->fault_seen;
}
static const char *v57_trig_txt(void) { return S->v57_trig == RB_TRIG_REC ? "REC" : S->v57_trig == RB_TRIG_C2 ? "C2" : "C1"; }
static void v57_say_ready(void) {
    lbuf l; long fd;
    l.n = 0; ls(&l, "RawLive pret : "); ls(&l, v57_trig_txt()); ls(&l, " lance et arrete la prise RAW | clips "); lu(&l, S->v57_clips);
#ifdef RL_V67
    /* v6.7 (audit V66 #5): the card verdict stays in rawlive.txt (the ready line used to overwrite it) */
    if (S->v66_slow_card) {
        ls(&l, " | carte lente : bande "); lu(&l, S->v56_lines); ls(&l, " lignes trop lourde, ");
        if (S->v66_advise) { ls(&l, "conseil Geometry "); lu(&l, S->v66_advise); }
        else ls(&l, "meme 720 ne tient pas, autre carte");
    }
#endif
    lflush(&l);
    fd = sc3(SYS_open, (long)"/tmp_bt/mods/rawlive.txt", O_WRONLY | O_CREAT | 01000 /* O_TRUNC */, 0644);
    if (fd >= 0) { sc3(SYS_write, fd, (long)l.b, l.n); sc3(SYS_close, fd, 0, 0); }
}

#ifdef RL_V59
#include "rl_son.c"
#include "rl_v59.c"
#endif
#ifdef RL_V61
/* ---- v6.1: settings applied while ON ---------------------------------------------------------- */
_Static_assert(CF61_GEOM_N == V56_NB && (int)CF61_TRIG == (int)CFG_TRIG && (int)CF61_GEOM == (int)CFG_GEOM &&
               (int)CF61_MAX == (int)CFG_MAXLEN && (int)CF61_DISP == (int)CFG_DISP && (int)CF61_SON == (int)CFG_SON &&
               (int)CF61_BIP == (int)CFG_BIP, "rl_cfg61.h follows the menu order");
/* Band inside the frame (V56 rule, same code as worker_run): first line multiple of 128, length rounded up to 512 bytes.
 * Only the Linux side changes (which lines of the slot go to the card) ; ring, slots and W0 stay 2016 x 1134. */
static void v61_band_set(void) {
    uint32_t b = S->v56_band < V56_NB ? S->v56_band : 0u, f = V56_BAND_FIRST[b], n = V56_BAND_LINES[b];
    if (f + n > S->lines || ((f * S->lb) & 0xfffu)) { f = 0; n = S->lines; log1("v56_band_refused_full_height", b); }
    S->v56_first = f; S->v56_lines = n; S->v56_off = f * S->lb;
    S->v56_bytes = n * S->lb; S->v56_stored = (S->v56_bytes + 511u) & ~511u;
    { lbuf l; l.n = 0; ls(&l, "v56_band"); lkv(&l, "choice", b); lkv(&l, "first_line", f); lkv(&l, "lines", n);
      lkv(&l, "frame_lines", S->lines); lkv(&l, "bytes", S->v56_bytes); lkv(&l, "zone", S->v56_stored);
      lkv(&l, "slots", S->nslots); lkv(&l, "stride", S->slot_stride); lflush(&l); }
#ifdef RL_V66
    v66_card_check();                              /* menu Geometry changed: the verdict follows the band */
#endif
}
static void v61_son_set(uint32_t off) {
    if (off) { S->v59_son_want = 0; log1("v61_son_off", 0); return; }
#ifdef RL_V71A
    if (S->v71_son_to) { log1("v71_son_on_refused_thread_timeout", S->clip_id); return; }   /* audit V68 #6: off until OFF */
#endif
    if (S->v59_son) { S->v59_son_want = 1; log1("v61_son_on", 0); return; }
    v59_init();                                    /* Son was Off at ON: its state is mapped now (reads the menu byte) */
}
/* Idle only (worker, no clip, no card write): the items of mask take the values of now. */
static void v61_apply(const uint8_t now[CF61_N], uint32_t mask) {
    if (mask & (1u << CF61_TRIG)) {
        uint32_t k = now[CF61_TRIG], t = k == 1u ? RB_TRIG_C1 : k == 2u ? RB_TRIG_C2 : RB_TRIG_REC;
        uint32_t queued = (S->rb.presses - S->rb.seen_presses) & 1u;
        S->v57_trig = t;
        S->rb.trig = t;                            /* the push hook reads it at the next event: REC swallowed only with REC */
        DMB();
        rb_resync(&S->rb);                         /* a press counted with the old button starts nothing */
        if (queued) { log1("v61_trig_dropped_queued_press", S->rb.presses); v60_msg_clear(V60_M_PREP); }
        v57_say_ready();
    }
    if (mask & (1u << CF61_GEOM)) { S->v56_band = now[CF61_GEOM]; v61_band_set(); }
    if (mask & (1u << CF61_MAX)) S->v57_maxlen = now[CF61_MAX];
    if (mask & (1u << CF61_DISP)) { S->v58_disp = now[CF61_DISP]; if (S->v58_disp) v60_msg_clear(0); }
    if (mask & (1u << CF61_SON)) v61_son_set(now[CF61_SON]);
    if (mask & (1u << CF61_BIP)) S->v61_bip_off = now[CF61_BIP];
}
/* Every turn of the ready and clip loops: a few byte reads ; something only when the menu changed. */
static void v61_cfg_poll(int recording) {
    uint8_t now[CF61_N];
    uint32_t mask, old = cf61_pack(S->v61_cf.cur), nw;
    int a;
    cf61_norm(S->cfg, now);
    a = cf61_step(&S->v61_cf, now, recording, &mask);
    if (a == CF61_NONE) return;
    nw = cf61_pack(now);
    if (a == CF61_APPLY) {
        v61_apply(now, mask);
        cf61_commit(&S->v61_cf, now);
        S->v61_applied++;
    } else if (a == CF61_DEFER) S->v61_deferred++;
    {
        lbuf l; l.n = 0; ls(&l, "v61_cfg"); ls(&l, a == CF61_APPLY ? " applied" : a == CF61_DEFER ? " after_clip" : " reverted");
        lkx(&l, "old", old); lkx(&l, "new", nw); lkx(&l, "mask", mask); lkv(&l, "clip", (uint32_t)recording);
        ls(&l, " trig="); ls(&l, v57_trig_txt()); lkv(&l, "band", S->v56_band); lkv(&l, "max", S->v57_maxlen);
        lkv(&l, "disp", S->v58_disp); lkv(&l, "son", S->v59_son_want); lkv(&l, "bip_off", S->v61_bip_off); lflush(&l);
    }
#ifdef RL_V67
    /* v6.7 (audit V66 #5): a Geometry the card cannot carry is said at once (4 s, then PRET), not after the next clip */
    if (a == CF61_APPLY && !recording && S->rb.live && S->v66_slow_card && !S->v66_slow_said) {
        S->v66_slow_said = 1; v57_say_ready(); v60_msg(V66_M_SLOW, 4000u, 0);
    } else
#endif
    if (a == CF61_APPLY) v60_msg(V61_M_APPLIED, V61_MSG_MS, "RawLive : reglage applique.");
    else if (a == CF61_DEFER) v60_msg(V61_M_LATER, V61_LATER_MS, "RawLive : reglage applique apres le clip.");
    else v60_msg_clear(V61_M_LATER);
}
/* Beep at clip start / stop (menu Bip On): Sony's beepPlay(0, id), the call its own widgets make ; refused (one log line
 * per ON) when beepPlay is not the expected code. Sony's own beep setting is applied by its sound thread [NV]. */
static void v61_beep_setup(void) {
    const char *L = "/usr/lib/libObj.so";
    uint32_t base;
    S->v61_beep_fn = 0;
    if (!V61_BEEP_START && !V61_BEEP_STOP) return;
    base = maps_scan(L, 0);
    if (base && v57_lib_range(L, base + V61_BEEP_OFF, 22u, V61_BEEP_FNV)) S->v61_beep_fn = (base + V61_BEEP_OFF) | 1u;
    log1("v61_beep_fn", S->v61_beep_fn);
}
static void v61_beep(uint32_t id, const char *tag) {
    if (S->v61_bip_off) return;
    if (!id || !S->v61_beep_fn) {
        if (!S->v61_bip_said) { S->v61_bip_said = 1; log1("v61_bip_unavailable", S->v61_beep_fn); }
        return;
    }
    ((void (*)(void *, int))S->v61_beep_fn)(0, (int)id);   /* queues Sony's "model/BEEP" event ; its thread plays it */
    log1(tag, id);
}
#endif
/* New clip: its folder, per-clip counters, stub backstop. 0 ok, -1 refused (stays ready). */
#ifdef RL_V712
/* v7.1.2 (ETUDE-RECADRAGE-1-1 §3, ETUDE-VRAI-24P B.2): the stub writes Sony's HD movie input block (0x884 = 2008, 0x11204 =
 * 2008 x 1134) at every prepare ; in 4K 24p (sensor mode 16, CamPig0 and CamPig1, 0x884 = 3096) that write would break Sony's
 * job, and the "24p" rate check does not see it (4K 24p also runs about 24 id4 per s). Before any arming (ON, each clip start,
 * each resume) Linux reads CamPig0 +0x884: one word, /dev/mem read only, SIGBUS guard, page 0xF3000 that the worker already
 * maps (route 0x478, w0_snap) ; the stub itself reads this register at every arming (save_regs). Not 0x7D8, or not read:
 * refused, nothing armed. 0x11204 (page 0xF3011, never read from Linux with Viseur on Pause) is not read. */
static int v712_mode_ok(uint32_t p884) { return p884 == V712_P884_HD; }
static uint32_t v712_read884(void) {
    uint32_t v = 0xffffffffu;
#ifdef RL_V713
    /* v7.1.3 (audit V71.2 N2, step 1, log only): +0x804 on the same page, read only, after a good +0x884 read ; the stub
     * never writes nor restores it ; 0 in HD, 1 in 4K in the emulator (ETUDE-RECADRAGE-1-1) ; nothing is decided on it */
    uint32_t w = 0xffffffffu;
    long m = devmem_map(IO_PIG >> 12, DM_RO, 0);
    if (m != -1) {
        if (dm_rd(m, 0x884u, &v)) v = 0xffffffffu;
        else if (dm_rd(m, 0x804u, &w)) w = 0xffffffffu;
        devmem_unmap(m);
    }
    S->v713_p804 = w;
#else
    long m = devmem_map(IO_PIG >> 12, DM_RO, 0);
    if (m != -1) { if (dm_rd(m, 0x884u, &v)) v = 0xffffffffu; devmem_unmap(m); }
#endif
    S->v712_p884 = v;
    return v;
}
static void v712_mode_line(const char *where, uint32_t v) {
    lbuf l; l.n = 0; ls(&l, v712_mode_ok(v) ? "v712_mode_hd" : "v712_mode_refused"); ls(&l, " at="); ls(&l, where);
    lkx(&l, "p884", v);
#ifdef RL_V713
    lkx(&l, "p804", S->v713_p804);                 /* v7.1.3 (N2): logged next to p884, not decided on */
#endif
    lkv(&l, "clip", S->clip_id); lkv(&l, "refused", S->v712_mode_refused); lflush(&l);
}
/* 0 = HD movie input block, -1 = refused (counted, logged) */
static int v712_mode_check(const char *where) {
    uint32_t v = v712_read884();
    if (!v712_mode_ok(v)) S->v712_mode_refused++;
    v712_mode_line(where, v);
    return v712_mode_ok(v) ? 0 : -1;
}
#endif
static int v57_clip_open(void) {
    rl_shared *sh = S->sh;
    uint32_t i, lim_s = V57_LIM_S[S->v57_maxlen < 3u ? S->v57_maxlen : 0u];
#ifdef RL_V712
    if (v712_mode_check("clip") != 0) { v60_msg(V712_M_MODE, 4000u, "RawLive : passe en HD 24p (pas 4K)"); return -1; }
#endif
#if defined(RL_V66) && defined(RL_SERIE)
    if (S->card_untrusted && card_query() == 0 && S->cluster >= 16384u) {   /* v6.6 (audit #24): free space read again */
        S->card_untrusted = 0;
        { lbuf l; l.n = 0; ls(&l, "v66_card_free_readable"); lkv(&l, "cluster", S->cluster); lkv(&l, "free_clusters", S->free_clusters); lflush(&l); }
    }
#endif
#ifdef RL_V60
    if (!card_room(64u << 20)) { log1("v57_refuse_card_full", S->free_clusters); v60_msg(V60_M_FULL, 4000u, "RawLive : carte pleine."); return -1; }
#else
    if (!card_room(64u << 20)) { log1("v57_refuse_card_full", S->free_clusters); say("RawLive : carte pleine."); return -1; }
#endif
    for (i = 0; S->clip_id < 10000u; i++, S->clip_id++) {   /* first free folder (Fsys_Mkdir fails on an existing one) */
        S->mkdir_("A:/RAWLIVE");
        if (S->mkdir_(clip_dir(S->clip_id)) == 0) break;
    }
    if (S->clip_id >= 10000u) { S->clip_id = 1; log1("v57_refuse_no_clip_folder", i); say("RawLive : pas de dossier de clip libre."); return -1; }
    S->files_ok = S->frames_written = S->write_errors = S->write_max_ms = 0;
    S->drop_unproven = S->proven_sent = 0; S->last_seq = sh->seq;
    S->bytes_written = S->write_us = 0; S->file_index = 0; S->irq_max_per_s = 0;
    S->gaps = 0; S->gap_max_ms = 0; S->stop_why = 0;
    S->v57_user_stop = 0; S->v57_why = 0; S->v57_clip_failed = 0;
#ifdef RL_V63
    v63_clip_reset();
#endif
    for (i = 0; i < RL_MAX_SLOTS; i++) S->slot_t[i] = 0;
    if (S->v57_irq36_s >= 8u) S->irq_base_per_s = S->v57_irq36_s;   /* IRQ 36 base of the guards: the last idle window */
    S->irq_last = irq_count(36); S->irq_last_us = now_us(); S->irq_last_rate = S->v57_irq36_s;
    S->v57_irq37_clip = irq_count(37);
    S->v57_lim_us = lim_s * 1000000u;
    sh->max_seq = sh->seq + (lim_s ? lim_s + 2u : V57_UNLIM_S) * V57_IDS_PER_S;   /* stub backstop, 2 s after Linux's limit */
    S->v57_clips++;
    S->v57_t_clip = now_us();
#ifdef RL_V60
    S->v60_clip_t0_ms = now_ms32();
    v60_msg_clear(0);
#endif
#ifdef RL_V67
    S->v67_eye0 = S->rb.eye_ms; S->v67_hk0 = S->v66_hk_dis; S->v67_wt0 = S->v66_wt_dis;   /* audit V66 #8: before any check */
#endif
#ifdef RL_V69
    v69_clip_start();                              /* menu Viseur, 24p reference of the probe (read only) */
#endif
    S->rb.recording = 1; DMB();
#ifdef RL_V58
    v58_show_on(S->v57_t_clip);
#endif
#ifdef RL_V61
    v61_beep(V61_BEEP_START, "v61_beep_start");
#endif
    { lbuf l; l.n = 0; ls(&l, "v57_clip_start"); lkv(&l, "n", S->v57_clips); lkv(&l, "clip", S->clip_id); ls(&l, " trig="); ls(&l, v57_trig_txt());
      lkv(&l, "limit_s", lim_s); lkv(&l, "max_seq", sh->max_seq); lkv(&l, "seq", sh->seq); lkv(&l, "id4_mhz_1s", S->v57_rate1s);
      lkv(&l, "irq36_base", S->irq_base_per_s); lkv(&l, "band_lines", S->v56_lines); lkv(&l, "first_line", S->v56_first); lflush(&l); }
    { lbuf l; long fd; l.n = 0; ls(&l, "RawLive : enregistrement RAW, clip C"); lu(&l, S->clip_id); lflush(&l);
      fd = sc3(SYS_open, (long)"/tmp_bt/mods/rawlive.txt", O_WRONLY | O_CREAT | 01000, 0644);
      if (fd >= 0) { sc3(SYS_write, fd, (long)l.b, l.n); sc3(SYS_close, fd, 0, 0); } }
#ifdef RL_V59
    v59_son_start();                               /* never refuses the clip: no sound at worst */
#endif
    return 0;
}

/* Ready: nothing armed, waits for the trigger. 0 = a clip was opened (arm follows), -1 = stop (OFF, sleep, fault). */
static int v57_ready(void) {
    rl_shared *sh = S->sh;
    uint64_t t = now_us();
    v57_win_init(t);
    S->rb.recording = 0;
#ifdef RL_V60
    /* v6.0: presses made while preparing stay queued (first ready) ; after a clip, rb_resync was done by the close */
    S->rb.beat_ms = now_ms32();
    DMB();
    S->rb.live = 1;
    DMB();
    S->rb.prep = 0;
    v57_say_ready();
#ifdef RL_V62
    if (S->v62_win == RD62_W_HARD) log1("v62_ready_waits_display", S->v62_rd.why);   /* "pret" shown at the rearm */
    else
#endif
#ifdef RL_V66
    if (S->v66_card_full) log1("v66_ready_after_card_full", S->free_clusters);   /* CARTE PLEINE stays on the screen */
    else
#endif
#ifdef RL_V71R
    if (S->v60_msg == V71_M_FAIL) log1("v711_ready_after_fail", S->clip_id);   /* audit V71 #5: RAW : ECHEC stays its 4 s, PRET after */
    else
#endif
    if (((S->rb.presses - S->rb.seen_presses) & 1u) == 0u) v60_msg(V60_M_READY, V60_RDY_MS, 0);
#ifdef RL_V66
    if (S->v66_slow_card && !S->v66_slow_said && ((S->rb.presses - S->rb.seen_presses) & 1u) == 0u) {   /* once per ON and band */
        S->v66_slow_said = 1;
        v60_msg(V66_M_SLOW, 4000u, 0);
    }
#endif
#else
    rb_resync(&S->rb);
    S->rb.beat_ms = now_ms32();
    DMB();
    S->rb.live = 1;
    v57_say_ready();
#endif
    { lbuf l; l.n = 0; ls(&l, "v57_ready"); ls(&l, " trig="); ls(&l, v57_trig_txt()); lkv(&l, "clips", S->v57_clips);
      lkv(&l, "state", sh->state); lkv(&l, "seq", sh->seq); lkv(&l, "release", S->rel_del ? 1u : 0u); lkv(&l, "sleep_guard", S->susp_installed); lflush(&l); }
    for (;;) {
        uint32_t why = 0, cmd;
        t = now_us();
        if (S->stopping || S->hook_stale || S->fault_seen || S->card_dead || sh->w0_stuck) {
            log1("v57_stop_ready_left", (S->stopping ? 1u : 0u) | (S->v57_susp ? 2u : 0u) | (S->card_dead ? 4u : 0u) | (sh->w0_stuck ? 8u : 0u));
            return -1;
        }
        v57_window(t);
        v57_ev_drain();
#ifdef RL_V60
        v60_ppf_log();
#ifdef RL_V61
        v61_cfg_poll(0);                           /* idle: a menu change applies now */
#endif
        {
#ifdef RL_V62
            int rdy = rd62_rdy(&S->v62_rd, (int)S->v60_rate_known, v57_cleaned(), (int)S->v57_rate24);
            uint32_t tn = now_ms32();
            cmd = (uint32_t)rb_poll60(&S->rb, tn, rdy, (int)S->rb.sony_rec, &why);
            if (cmd == RB_CMD_NONE && S->v62_win && (int32_t)(tn - S->v62_t_open) >= (int32_t)RB_PEND_MAX_MS &&
                rb_expire62(&S->rb, tn, RB_PEND_MAX_MS)) {
                log1("v62_queued_dropped_display", S->v62_win);
                v60_msg(V60_M_CANCEL, 2000u, "RawLive : ecran pas stable, depart annule.");
            }
#else
            int rdy = !S->v60_rate_known || !v57_cleaned() ? RB_RDY_WAIT : S->v57_rate24 ? RB_RDY_OK : RB_RDY_NOT_24P;
            cmd = (uint32_t)rb_poll60(&S->rb, now_ms32(), rdy, (int)S->rb.sony_rec, &why);
#endif
        }
        if (cmd != RB_CMD_NONE) {
            lbuf l; l.n = 0; ls(&l, "v60_cmd"); lkv(&l, "cmd", cmd); lkv(&l, "why", why); lkv(&l, "presses", S->rb.presses);
            lkv(&l, "sony_films", S->rb.sony_rec); lkv(&l, "irq36_hs", S->v60_irq36_hs); lkv(&l, "id4_mhz_1s", S->v60_id4_mhz);
            lkv(&l, "rate_win", S->v57_rate1s); lkv(&l, "rate_known", S->v60_rate_known); lkv(&l, "cleaned", (uint32_t)v57_cleaned()); lflush(&l);
        }
#ifdef RL_V62
        if (cmd == RB_CMD_PENDING && S->v62_win) {
            v60_msg(V62_M_DISP, 0u, "RawLive : ecran change, la prise RAW part des que l'ecran est stable.");
            sleep_ms(10); continue;
        }
#endif
        if (cmd == RB_CMD_PENDING) { v60_msg(V60_M_PREP, 0u, "RawLive : prepare... la prise RAW part des que pret."); sleep_ms(10); continue; }
        if (cmd == RB_CMD_CANCEL) { v60_msg(V60_M_CANCEL, 2000u, "RawLive : depart annule."); sleep_ms(10); continue; }
        if (cmd == RB_CMD_START) v60_msg_clear(0);
#else
        cmd = (uint32_t)rb_poll(&S->rb, now_ms32(), v57_cleaned(), (int)S->v57_rate24, (int)S->v57_sonyrec, &why);
#endif
#ifdef RL_V66
        if (cmd == RB_CMD_START && S->rb.eye_ms && S->rb.eye_on) {   /* v6.6 (#10): no RAW start with the eye at the viewfinder */
            log1("v66_refuse_eye_at_viewfinder", S->rb.presses);
            v60_msg(V66_M_EVF, 3000u, "RawLive : viseur, la prise RAW se fait a l'ecran arriere.");
            S->v57_refused++;
            sleep_ms(10); continue;
        }
        if (cmd == RB_CMD_REFUSE && why == RB_REF_NOT_24P && S->rb.eye_ms && S->rb.eye_on) {
            S->v57_refused++;
            v60_msg(V66_M_EVF, 3000u, "RawLive : viseur, la prise RAW se fait a l'ecran arriere.");
            sleep_ms(10); continue;
        }
#endif
        if (cmd == RB_CMD_START) {
            log1("v57_trigger_start", S->rb.presses);
            if (v57_clip_open() == 0) return 0;
            S->v57_refused++;
        } else if (cmd == RB_CMD_REFUSE) {
            S->v57_refused++;
            { lbuf l; l.n = 0; ls(&l, "v57_refuse"); ls(&l, why == RB_REF_NOT_READY ? " why=stub_not_clean" : why == RB_REF_SONY_REC ? " why=sony_films" : " why=not_24p");
              lkv(&l, "id4_mhz_1s", S->v57_rate1s); lkv(&l, "irq37_1s", S->v57_irq37_1s); lkv(&l, "state", sh->state);
              lkv(&l, "trip", sh->guard_trip); lkv(&l, "phase", sh->phase); lflush(&l); }
#ifdef RL_V60
            if (why == RB_REF_SONY_REC) v60_msg(V60_M_SONY, 0u, "RawLive : Sony filme. REC arrete son film, puis REC lance la prise RAW.");
            else if (why == RB_REF_NOT_24P) v60_msg(V60_M_24P, 4000u, "RawLive : pas de visee film 24p, ferme le menu ou passe en 24p.");
            else v60_msg(V60_M_ERROR, 3000u, "RawLive : pas pret, reessaie.");
#else
            say(why == RB_REF_SONY_REC ? "RawLive : Sony filme, arrete son film avant." : why == RB_REF_NOT_24P ?
                "RawLive : pas de visee film 24p, ferme le menu ou passe en 24p." : "RawLive : pas pret, reessaie.");
#endif
        }
        sleep_ms(10);
    }
}

/* Clean end of a clip: arm = 0, CLEANED within 1 s, views drained, clip closed. 0 = back to ready, -1 = full stop. */
static int v57_clip_close(uint64_t t) {
    rl_shared *sh = S->sh;
    uint32_t i, trip;
    uint64_t n;
#ifdef RL_V66
    sh->v55_pipe = 0u; DMB(); sh->arm = 0; DSB();   /* v6.6 (#11): capture off first, the screen and the beep after */
#endif
#ifdef RL_V58
    v58_show_off();                                /* Sony's STBY / 0:00 come back at once */
#endif
#ifdef RL_V61
    v61_beep(V61_BEEP_STOP, "v61_beep_stop");
#endif
    sh->v55_pipe = 0u; S->v55_pipe_on = 0;
    sh->arm = 0; DSB();
    for (i = 0; i < V52_CLEAN_US / 5000u && sh->state == RL_ST_RUNNING; i++) { sleep_ms(5); S->rb.beat_ms = now_ms32(); }
#ifdef RL_V69
    S->v69_thr_on = 0; v69_unhold(sh); v69_clip_end_line();
#endif
#ifdef RL_V63
    v63_clip_end(t);                               /* a pause still open is closed in the record ; the timer stops here */
#endif
#ifdef RL_V59
#ifdef RL_V71A
    S->v66_busy_ms = now_ms32() | 1u;              /* v7.1 (audit V68 #5): the watch feeds the key watchdog while the sound closes */
    v59_son_stop();
    S->v66_busy_ms = 0;
#else
    v59_son_stop();                                /* sound ends with the last view, before the views are drained */
#endif
#endif
    n = now_us();
    trip = sh->guard_trip;
    { lbuf l; l.n = 0; ls(&l, "v57_stop"); lkv(&l, "why", S->v57_why); lkv(&l, "clip", S->clip_id);
      lkv(&l, "ms_clip", (uint32_t)rl_udiv64(t - S->v57_t_clip, 1000u)); lkv(&l, "clean_ms", (uint32_t)rl_udiv64(n - t, 1000u));
      lkv(&l, "state", sh->state); lkv(&l, "stuck", sh->w0_stuck); lkv(&l, "trip", trip); lkv(&l, "views", sh->frames_armed);
      lkv(&l, "aborts", S->v55_aborts); lkv(&l, "irq37_clip", irq_count(37) - S->v57_irq37_clip); lflush(&l); }
    if (sh->state == RL_ST_RUNNING || sh->w0_stuck || S->card_dead || S->fault_seen ||
        (trip && trip != RL_TRIP_BUSY && trip != RL_TRIP_START && trip != RL_TRIP_MAXSEQ)) {
        log1("v57_stop_not_clean_full_stop", sh->state);
        return -1;
    }
    sh->guard_trip = 0;                            /* stub not running: only BUSY / START / MAXSEQ reach here */
    S->v53_b = 0;
    for (i = 0; i < S->nslots; i++) if (sh->slot_state[i] == RL_SLOT_FILLED && !S->slot_t[i]) S->slot_t[i] = now_us();
#ifdef RL_V67
    S->v67_drain = 1;
#endif
    while (write_batch(V55_FPF_MAX) > 0) S->rb.beat_ms = now_ms32();
#ifdef RL_V67
    S->v67_drain = 0;
#endif
    if (S->card_dead) { log1("v57_stop_card_error_at_drain", S->write_errors); return -1; }
#ifdef RL_V66
    if (S->v66_card_full) {                        /* views that no longer fit: dropped, counted, slots back to the stub */
        uint32_t d = 0;
        for (i = 0; i < S->nslots; i++) if (sh->slot_state[i] == RL_SLOT_FILLED) { sh->slot_state[i] = RL_SLOT_FREE; S->slot_t[i] = 0; d++; }
        log1("v66_card_full_views_dropped", d);
        v60_msg(V60_M_FULL, 0u, "RawLive : carte pleine, clip termine et ferme proprement.");
    }
#endif
    {
        uint32_t obs = S->write_us ? (uint32_t)rl_udiv64(S->bytes_written * 1000000u, S->write_us) : 0;
        lbuf l; l.n = 0; ls(&l, "v57_clip_end"); lkv(&l, "n", S->v57_clips); lkv(&l, "clip", S->clip_id); lkv(&l, "files", S->files_ok);
        lkv(&l, "frames", S->frames_written); lkv(&l, "werr", S->write_errors); lkv(&l, "obs_Bps", obs); lkv(&l, "wmax_ms", S->write_max_ms);
        lkv(&l, "ms", (uint32_t)rl_udiv64(now_us() - S->v57_t_clip, 1000u)); lkv(&l, "lost_ring", sh->lost_ring); lkv(&l, "lost_busy", sh->lost_busy);
        lkv(&l, "retries", S->v55_retries); lkv(&l, "pauses", S->gaps); lkv(&l, "log_dropped", S->v57_log_dropped); lflush(&l);
    }
#if defined(RL_V70C) && defined(RL_V71C)
    /* v7.1 (limit of mod-v70-card): the clip's card line comes after the drain, so the last files are in it */
    { lbuf l; l.n = 0; ls(&l, "v70_clip"); lkv(&l, "clip", S->clip_id); lkv(&l, "files", S->v70_st.files); lkv(&l, "slow", S->v70_st.slow);
      lkv(&l, "avg_kBps", v70c_avg_kBps(&S->v70_st)); lkv(&l, "best_kBps", S->v70_st.best_kBps); lkv(&l, "best_size", S->v70_st.best_size);
      lkv(&l, "best_ms", S->v70_st.best_ms); lkv(&l, "over_sdr50", S->v70_st.over_sdr50);
      lkv(&l, "mb_since_on", (uint32_t)(S->v70_st.on_bytes >> 20)); lkv(&l, "last_slow_mb_on", S->v70_st.last_slow_mb_on); lflush(&l); }
#endif
#if defined(RL_V71S) || defined(RL_V71R) || defined(RL_V71K)
    { lbuf l; l.n = 0; ls(&l, "v71_clip"); lkv(&l, "clip", S->clip_id);
#ifdef RL_V71S
      lkv(&l, "s1_n", S->v63_rd.s1_n); lkv(&l, "s1_quick", S->v63_rd.s1_quick); lkv(&l, "s1_rehalf", S->v63_rd.s1_rehalf);
      lkv(&l, "fast_offs", S->v71_fast_offs); lkv(&l, "quick_ons", S->v71_quick_ons); lkv(&l, "wt_s1_offs", S->v711_wt_s1_offs);
#endif
#ifdef RL_V71R
      lkv(&l, "silent_fail", S->v71_fail); lkv(&l, "raw_marks", S->v71_marks);
#endif
#ifdef RL_V71K
      lkv(&l, "card_mark", S->v71_spd); lkv(&l, "meas_kBps", S->v71_meas_Bps >> 10); lkv(&l, "need_kBps", S->v71_need_Bps >> 10);
      lkv(&l, "orange_windows", S->v71_orange_n);
#endif
      lflush(&l); }
#endif
#ifdef RL_V58
    v58_log("v58_osd_clip");
#endif
    S->clip_id++;
#ifdef RL_V60
    S->v60_rec_end_ms = now_ms32();
#endif
    S->rb.recording = 0;
    rb_resync(&S->rb);                             /* presses made during the stop do not start a new clip */
    if (sh->calls_target != S->last_calls) { S->last_calls = sh->calls_target; S->last_calls_us = now_us(); }
    return 0;
}

/* Clip loop, every turn: trigger, stop gestures, length. 1 = clean stop asked (why in v57_why), 0 = go on. */
#ifdef RL_V58
static void v58_tick(void);
#endif
static int v57_clip_tick(uint64_t t) {
    uint32_t why = 0, cmd;
#ifdef RL_V58
    v58_tick();
#endif
#ifdef RL_V59
#ifdef RL_V71R
    S->v66_busy_ms = now_ms32() | 1u;              /* v7.1.1 (audit V71 #4): AUDIO.PCM blocks and flush, AUDIO.RLA: card writes too */
    v59_son_tick();
    S->v66_busy_ms = 0;
#else
    v59_son_tick();
#endif
#endif
    v57_ev_drain();
#ifdef RL_V60
    v60_ppf_log();
#ifdef RL_V61
    v61_cfg_poll(1);                               /* clip running: announced now, applied when the clip has ended */
#endif
    cmd = (uint32_t)rb_poll60(&S->rb, now_ms32(), RB_RDY_OK, (int)S->rb.sony_rec, &why);
    if (cmd == RB_CMD_STOP) {
        if (why == RB_WHY_SONYREC) {
            lbuf l; l.n = 0; ls(&l, "v60_sony_films_mid_clip"); lkv(&l, "clip", S->clip_id); lkv(&l, "irq36_hs", S->v60_irq36_hs);
            lkv(&l, "id4_mhz_1s", S->v60_id4_mhz); lkv(&l, "passed_sony", S->rb.passed_sony); lflush(&l);
            v60_msg(V60_M_SONY, 0u, "RawLive : Sony filme, prise RAW arretee.");
        }
#ifdef RL_V62
        if (why == RB_WHY_DISP) {
            lbuf l; l.n = 0; ls(&l, "v62_disp_clip_stop"); lkv(&l, "clip", S->clip_id); lkx(&l, "why", S->v62_rd.why);
            lkv(&l, "ms_clip", now_ms32() - S->v60_clip_t0_ms); lkv(&l, "ms_since_open", now_ms32() - S->v62_t_open);
            lkv(&l, "irq36_hs", S->v60_irq36_hs); lkv(&l, "id4_mhz_1s", S->v60_id4_mhz); lkv(&l, "irq37_hs", S->v62_i37); lflush(&l);
        }
#endif
        S->v57_why = why; return 1;
    }
#else
    cmd = (uint32_t)rb_poll(&S->rb, now_ms32(), 0, 0, 0, &why);
    if (cmd == RB_CMD_STOP) { S->v57_why = why; return 1; }
#endif
    if (S->v57_clip_failed) { S->v57_why = 10u; return 1; }
#ifdef RL_V71R
    if (S->v71_fail == 1u) { S->v71_fail = 2u; S->v57_why = 14u; return 1; }   /* v7.1: silent failure: clip ended, stop beep */
#endif
#ifdef RL_V66
    if (S->v66_card_full) { S->v57_why = 13u; return 1; }   /* v6.6: card full = normal end of the clip */
#endif
    if (S->v57_lim_us && t - S->v57_t_clip >= S->v57_lim_us) { S->v57_why = 11u; return 1; }
    return 0;
}
#endif
#ifdef RL_V58
#include "rl_v58.c"
#endif
#ifdef RL_V60
#include "rl_v60.c"
#endif
#ifdef RL_V63
#include "rl_v63.c"
#ifdef RL_V69
#include "rl_v69.c"
#endif
#endif

static void worker_run(void) {
    rl_shared *sh;
    uint64_t last_status = 0, t_arm;
    uint32_t i, fnv, mhz, unit;
    int st;
    sc3(SYS_prctl, 15 /* PR_SET_NAME */, (long)"rawlive", 0);
#ifdef RL_V60
    /* v6.0: 1 s instead of 3 (REC is queued by the push hook from rl_on, the menu is usually closing) ; the PPF setup
     * first, so the screen messages work while preparing (libObj read through /proc/self/maps, no /dev/mem) */
    S->v60_t_on_ms = now_ms32();
    if (S->stage == STAGE_CLIP) v58_setup();
#ifdef RL_V61
    if (S->stage == STAGE_CLIP) v61_beep_setup();   /* libObj read through /proc/self/maps, FNV of beepPlay checked */
#endif
    for (i = 0; i < 20u && !S->stopping; i++) sleep_ms(50);
#else
    for (i = 0; i < 60u && !S->stopping; i++) sleep_ms(50);      /* 3 s: menu closed before any /dev/mem read */
#endif
    if (S->stopping) return;
    /* B2, step 0 in every stage: ORIL header (page already read on the camera), then F2 read only, alone */
    fnv = oril_fnv();
    if (fnv != ORIL_FNV_8257) { log1("refused_unknown_build_fnv", fnv); say("RawLive : firmware non reconnu, rien n'a ete fait."); return; }
    log1("oril_90d515cf_ok", fnv);
#ifdef RL_V59
    v59_init();
#endif
    sleep_ms(RL_STEP_MS);
    st = f2_check_stock();
    if (st != 1) { log1("refused_f2_not_stock_or_fault", (uint32_t)st); say("RawLive : code d'av-cam inattendu, rien n'a ete fait."); return; }
#ifdef RL_V713
    /* v7.1.3 (audit V71.2 N1): 4K refused here, before the DMM ring, the card test, the stub page, the heartbeat and the F2
     * patch: an ON in 4K reserves nothing and poses no hook ; the check after the rate wait stays (the menu may go to 4K) */
    if (S->stage != STAGE_READ && v712_mode_check("on_early") != 0) {
        v60_msg(V712_M_MODE, 0u, "RawLive : passe en HD 24p (pas 4K)");
        log1("stop_not_hd24p_input_block", S->v712_p884); S->stop_why = 8; return;
    }
#endif
    sleep_ms(RL_STEP_MS);
    S->card_ok = card_query() == 0;                                 /* cluster and free space of the card */
    /* v4.3: right after a reboot or a card insertion, Fsys_GetFreeSpace once answered cluster=2048
     * free_clusters=506 (about 1 MiB) on a card with 12 GiB free, while Fsys_Mkdir on the card had just
     * worked (06/12, stages 2 and 3); the next ON read the true values. Re-read up to 10 times, 1 s apart,
     * while the answer is implausible (no answer, cluster under 16 KiB, or less room than needed). */
    {
        uint32_t tries = 0;
        while (tries < CARD_TRIES && (!S->card_ok || S->cluster < 16384u ||
               (uint64_t)S->free_clusters * S->cluster < (uint64_t)CARD_RESERVE + (64u << 20))) {
            if (tries == 0) { lbuf l; l.n = 0; ls(&l, "card_retry"); lkv(&l, "ok", S->card_ok); lkv(&l, "cluster", S->cluster); lkv(&l, "free_clusters", S->free_clusters); lflush(&l); }
            sleep_ms(1000);
            S->card_ok = card_query() == 0;
            tries++;
        }
        if (tries) log1("card_retries", tries);
    }
    S->align = S->card_ok ? S->cluster : ALIGN_OF[S->cfg[CFG_ALIGN] < 3u ? S->cfg[CFG_ALIGN] : 0u];
    { lbuf l; l.n = 0; ls(&l, "card"); lkv(&l, "ok", S->card_ok); lkv(&l, "cluster", S->cluster); lkv(&l, "free_clusters", S->free_clusters); lflush(&l); }
#ifdef RL_V70C
    if (S->v70_getdrv) {   /* v7.0: one read-only query of the drive table, same family as Fsys_GetFreeSpace just above */
#ifdef RL_V71C
        uint8_t b[V70C_DRV_BYTES];                 /* v7.1: on the stack (a static array is .bss, refused by the SMOD v2 linker) */
#else
        static uint8_t b[V70C_DRV_BYTES];
#endif
        v70c_drive d; uint32_t i; int r;
        for (i = 0; i < V70C_DRV_BYTES; i++) b[i] = 0;
        r = S->v70_getdrv('A', b);
        v70c_drive_parse(b, &d);
        { lbuf l; l.n = 0; ls(&l, "v70_drive"); lkx(&l, "rc", (uint32_t)r); lkx(&l, "status", d.status); lkx(&l, "type", d.type);
          lkv(&l, "block", d.block); lkx(&l, "speed", d.speed); lkv(&l, "rate", d.rate); lkx(&l, "fs", d.fs);
          lkx(&l, "id0", v70c_le32(d.id)); lkx(&l, "id1", v70c_le32(d.id + 4)); lkx(&l, "id2", v70c_le32(d.id + 8)); lflush(&l); }
    }
#endif
#ifdef RL_SERIE
    S->card_untrusted = 0; S->serie_budget = 0; S->serie_bytes = 0; S->test_peak = 0;
    if (S->card_ok && S->cluster < 16384u) {        /* first ON after install: 2048 / 506 for the whole ON */
        S->card_untrusted = 1;
        S->align = ALIGN_OF[S->cfg[CFG_ALIGN] < 3u ? S->cfg[CFG_ALIGN] : 0u];
        log1("card_free_implausible_test_decides", S->cluster);
    }
#define CARD_UNTRUSTED S->card_untrusted
#else
#define CARD_UNTRUSTED 0
#endif
    if (S->stage == STAGE_READ) {                                   /* step 0: read only, then reserve / free the unit */
        unit = ring_get();
        ring_put();
        { lbuf l; l.n = 0; ls(&l, "stage0_done"); lkx(&l, "ring_pa", S->ring_base); lkx(&l, "ring_size", unit); lkv(&l, "faults", S->faults); lflush(&l); }
        say(unit ? "RawLive etape 0 : lecture OK, rien n'a ete ecrit dans la camera." : "RawLive etape 0 : lecture OK, unite DMM refusee.");
        return;
    }
    if (S->stage >= STAGE_ONE) {
        if (!S->card_ok) { log1("refused_card_unknown", 0); say("RawLive : carte illisible, rien n'a ete fait."); return; }
        if (!CARD_UNTRUSTED && (uint64_t)S->free_clusters * S->cluster < (uint64_t)CARD_RESERVE + (64u << 20)) { log1("refused_card_full", S->free_clusters); say("RawLive : carte pleine ou place libre illisible, rien n'a ete fait. OFF puis ON pour reessayer."); return; }
        /* type 2 cRAW2 (V39, film 2016 x 1134): 1 byte per point, line_bytes = width ; the 4032-byte lines of
         * RAW1 are type 0 (raw 16 bits), not programmed here. */
        if (S->lb != GEOM_W[S->geom] * (S->raw_type == RL_TYPE_RAW16 ? 2u : 1u) || (S->lb & 31u) || S->lb > LB_MAX ||
            S->lines > LINES_MAX || S->lb * S->lines / 32u * 32u != S->lb * S->lines) { log1("refused_geometry", S->lb); return; }
        log1("raw_type", S->raw_type);
        { lbuf l; l.n = 0; ls(&l, "geom_type2_craw2"); lkv(&l, "width", S->lb); lkv(&l, "line_bytes", S->lb); lkv(&l, "lines", S->lines);
          lkx(&l, "rdc_blocks", S->lb * S->lines / 32u - 1u); lflush(&l); }
        if (ring_setup() != 0) return;
        if (S->stage == STAGE_CLIP) {                               /* card test BEFORE the hook */
#ifdef RL_V60
            /* v6.0: once per boot and per card (result in /tmp_bt, RAM) ; an untrusted free space always tests */
            S->card_Bps = CARD_UNTRUSTED ? 0u : v60_card_cached();
            if (S->card_Bps) log1("v60_card_test_cached_Bps", S->card_Bps);
            else {
                uint32_t t0 = now_ms32();
                S->card_Bps = card_test();
                log1("v60_card_test_ms", now_ms32() - t0);
                if (S->card_Bps && !CARD_UNTRUSTED) v60_card_save(S->card_Bps);
            }
#else
            S->card_Bps = card_test();
#endif
            if (!S->card_Bps) { ring_put(); log1("refused_card_test", S->card_dead); say("RawLive : erreur ou echec du test de carte, arret."); return; }
#ifdef RL_SERIE
            if (S->card_untrusted) {                /* v4.5: re-read after the proven write */
                uint64_t need = (uint64_t)SERIE_N * SERIE_FRAMES_MAX * (S->slot_stride + ALIGN_MAX);
                lbuf l; l.n = 0;
                if (card_query() == 0 && S->cluster >= 16384u) {
                    S->card_untrusted = 0; S->align = S->cluster;
                    ls(&l, "card_free_after_test"); lkv(&l, "cluster", S->cluster); lkv(&l, "free_clusters", S->free_clusters); lflush(&l);
                    if ((uint64_t)S->free_clusters * S->cluster < (uint64_t)CARD_RESERVE + (64u << 20)) { ring_put(); log1("refused_card_full", S->free_clusters); say("RawLive : carte pleine, rien n'a ete fait."); return; }
                } else {
                    S->serie_budget = S->test_peak < need ? S->test_peak : need;   /* proven room, at most the series */
                    ls(&l, "card_free_untrusted"); lkv(&l, "cluster", S->cluster); lkv(&l, "free_clusters", S->free_clusters);
                    lkv(&l, "budget_mib", (uint32_t)(S->serie_budget >> 20)); lkv(&l, "test_peak_mib", (uint32_t)(S->test_peak >> 20));
                    lkv(&l, "need_mib", (uint32_t)(need >> 20)); lkv(&l, "align", S->align); lflush(&l);
                    if (!S->serie_budget) { ring_put(); log1("refused_card_budget", 0); return; }
                }
            }
#endif
        }
    }
    /* stub page, shared block, heartbeat, hook */
    if ((i = (uint32_t)(-stub_page_init())) != 0) { ring_put(); log1("refused_stub_page", i); return; }
    shared_init();
    sh = S->sh;
    S->hb_stop = 0;
#ifdef RL_V66
    v66_tq_init(&S->v66_tq);
#endif
    if (start_thread(heartbeat, HB_STACK, &S->hb_stack_base) != 0) { ring_put(); log1("refused_heartbeat_thread", 0); return; }
    for (i = 0; i < 100u && !S->hb_alive; i++) sleep_ms(2);
    {
        lbuf l; l.n = 0; ls(&l, "ready"); lkv(&l, "stage", S->stage); lkx(&l, "page_pa", S->page_pa); lkx(&l, "stub_va", S->page_pa + KVA_OFF);
        lkv(&l, "lines", S->lines); lkv(&l, "slots", S->nslots); lkx(&l, "ring_lo", sh->ring_lo); lkx(&l, "ring_hi", sh->ring_hi);
        lkx(&l, "hdr_pa", S->hdr_pa); lkv(&l, "align", S->align); lkv(&l, "hb", S->hb_alive);
        lkx(&l, "r3", sh->orig_r3); lkv(&l, "blob", (uint32_t)(rl_stub_blob_end - rl_stub_blob)); lflush(&l);
    }
#ifdef RL_SERIE
    S->serie_k = 0;
serie_next:
    {   /* v4.5: one try = its recipe, its own clip folder, a fresh shared block (hook not posed here) */
        uint32_t k = S->serie_k;
        S->raw_type = SERIE_TYPE[k]; S->try_fix = SERIE_FIX[k]; S->try_pipe = SERIE_PIPE[k];
        S->lb = GEOM_W[0] * (S->raw_type == RL_TYPE_RAW16 ? 2u : 1u);
        set_geometry(LINES_MAX);
#ifdef RL_V61
        v61_band_set();                             /* v6.1: same code, also called when the menu changes */
#elif defined(RL_V56)
        {   /* band inside the frame: first line multiple of 128 (zone on a 4 KiB boundary), length rounded up to 512 bytes */
            uint32_t b = S->v56_band < V56_NB ? S->v56_band : 0u, f = V56_BAND_FIRST[b], n = V56_BAND_LINES[b];
            if (f + n > S->lines || ((f * S->lb) & 0xfffu)) { f = 0; n = S->lines; log1("v56_band_refused_full_height", b); }
            S->v56_first = f; S->v56_lines = n; S->v56_off = f * S->lb;
            S->v56_bytes = n * S->lb; S->v56_stored = (S->v56_bytes + 511u) & ~511u;
            { lbuf l; l.n = 0; ls(&l, "v56_band"); lkv(&l, "choice", b); lkv(&l, "first_line", f); lkv(&l, "lines", n);
              lkv(&l, "frame_lines", S->lines); lkv(&l, "bytes", S->v56_bytes); lkv(&l, "zone", S->v56_stored);
              lkv(&l, "slots", S->nslots); lkv(&l, "stride", S->slot_stride); lflush(&l); }
        }
#endif
        S->stop_lock = 0; S->stopped_once = 0; S->patched = 0; S->patch_tried = 0; S->stop_why = 0;
        S->files_ok = S->frames_written = S->write_errors = S->write_max_ms = 0;
        S->drop_unproven = S->proven_sent = 0; S->last_seq = 0;
        S->bytes_written = S->write_us = 0; S->file_index = 0; S->irq_max_per_s = 0;
        S->gaps = 0; S->gap_max_ms = 0; S->irq_last_rate = 0;
        for (i = 0; i < RL_MAX_SLOTS; i++) S->slot_t[i] = 0;
        if (k) {
            S->clip_id++;
            for (i = 0; i < 100u; i++) { S->mkdir_("A:/RAWLIVE"); if (S->mkdir_(clip_dir(S->clip_id)) == 0) break; S->clip_id++; }
            if (i == 100u) { log1("serie_end_no_clip_folder", k); return; }
        }
        shared_init();
        { lbuf l; l.n = 0; ls(&l, "serie_try"); lkv(&l, "n", k + 1u); ls(&l, " recipe="); ls(&l, RL_V49_ON ? "C2_V49_ROUTE_RELANCE_W1BREATH" : RL_V48_ON ? (k == 0u ? "C2_V48_START" : k == 1u ? "C2_V48_START_RELANCE" : "R16_V48_START_RELANCE") : RL_V47_ON ? (k == 0u ? "R16_V47_ROUTE" : "C2_V47_ROUTE_RDCFIX") : RL_V46_ON ? "R16_V31_FULLSENT" : k == 0u ? "R16_V3" : k == 1u ? "C2_V3_RDCFIX" : k == 2u ? "C2_V3" : "R16_PIPE");
          lkv(&l, "type", S->raw_type); lkv(&l, "lines", S->lines); lkv(&l, "line_bytes", S->lb); lkv(&l, "rdcfix", S->try_fix);
          lkv(&l, "pipe", S->try_pipe); lkv(&l, "clip", S->clip_id); lflush(&l); }
    }
#endif
    if ((st = f2_patch()) != 0) { log1("refused_patch", (uint32_t)st); return; }   /* caller: stop_all removes what may be there */
    log1("patched_f2_colour", S->f2_bit12);
    if (!hook_seen_after_patch()) { log1("stop_hook_not_seen_100ms", sh->calls); S->stop_why = 9; return; }
    if (S->stage == STAGE_HOOK) {                                   /* step 1: count, then the thread removes the hook */
        uint32_t c0 = sh->calls, t0 = sh->calls_target;
        uint64_t a = now_us();
        for (i = 0; i < HOOK_ONLY_MS / 10u && !S->stopping; i++) sleep_ms(10);
        { uint64_t dt = now_us() - a; lbuf l; l.n = 0; ls(&l, "stage1_count"); lkv(&l, "calls", sh->calls - c0); lkv(&l, "id4", sh->calls_target - t0);
          lkv(&l, "ms", (uint32_t)rl_udiv64(dt, 1000u));
          lkv(&l, "id4_mhz", dt ? (uint32_t)rl_udiv64((uint64_t)(sh->calls_target - t0) * 1000000000u, dt) : 0); lkv(&l, "irq36", irq_count(36)); lflush(&l); }
        return;
    }
    /* stages 2 and 3: rate, 24p check, verdict, arm */
    mhz = measure_rate();
#ifdef RL_V58
    /* v5.8.1: camera 06/12 12:30, ON from the Sony menu: the first measure was not in a 24p window (menu still
     * open, live view paused), the mod stopped at "passe en 24p", REC then went to Sony (2 MP4). Re-measure up to
     * 30 times (about 30 s) while the user closes the menu, instead of stopping at the first reading. */
#ifdef RL_V60
    {   /* v6.0: only the true 24p standby reading (21..28 Hz) ; 45..50 Hz = Sony films (its REC goes through to stop it) */
        uint32_t tries = 0, last = 0;
        while (!S->stopping && tries < 60u && !(mhz >= RATE24F_LO && mhz < RATE24F_HI)) {
#ifdef RL_V62
            uint32_t kind = S->rb.sony_rec ? 2u : 1u;   /* v6.2: 45..50 Hz alone is also the S1 / viewfinder state */
#else
            uint32_t kind = (mhz >= V60_SONY_LO && mhz < V60_SONY_HI) ? 2u : 1u;
#endif
            if (kind != last) {
                log1(kind == 2u ? "v60_rate_wait_sony_films" : "v581_rate_wait_menu", mhz);
                if (kind == 2u) v60_msg(V60_M_SONY, 0u, "RawLive : Sony filme. REC arrete son film, j'attends...");
                else v60_msg(V60_M_24P, 0u, "RawLive : ferme le menu (film 24p), j'attends...");
                last = kind;
            }
            sleep_ms(RL_RATE_MS);
            mhz = measure_rate();
            tries++;
        }
        if (tries) { log1("v581_rate_tries", tries); v60_msg_clear(V60_M_24P); }
    }
#else
    {
        uint32_t tries = 0;
        while (!S->stopping && tries < 30u && !((mhz >= RATE24_LO && mhz < RATE24_HI) || (mhz >= RATE24F_LO && mhz < RATE24F_HI))) {
            if (tries == 0u) { log1("v581_rate_wait_menu", mhz); say("RawLive : ferme le menu (film 24p), j'attends..."); }
            sleep_ms(500);
            mhz = measure_rate();
            tries++;
        }
        if (tries) log1("v581_rate_tries", tries);
    }
#endif
#endif
    S->rate_mhz = mhz;
    /* Real camera 06/12 (XAVC S HD 24p): the id4 hook fires once per OUTPUT frame, measured 23.7 to 26.5 Hz,
     * IRQ 36 about 48/s. So 24p reads as about 24 Hz here: step 1. The old 47.95 Hz window (step 2) is kept. */
    S->step = (mhz >= RATE24_LO && mhz < RATE24_HI) ? 2u : 1u;
#ifdef RL_SERIE
    sh->pipeline = S->try_pipe;         /* v4.5: 0 = v3 two phases as stage 2 (C0006), continued for the clip */
    if (!S->try_pipe && S->step < 2u) S->step = 2u;
#else
    if (S->stage == STAGE_CLIP) {
        sh->pipeline = 1;               /* v4: next view prepared after the end of W0, one view at every id4 */
    } else if (S->step < 2u) S->step = 2u;   /* stage 2 stays v3 (prepare N, start N+1) */
#endif
    sh->step = S->step;
    DMB();
    rate_from_measure((uint32_t)rl_udiv64(mhz, S->step));
    if ((mhz >= RATE24F_LO && mhz < RATE24F_HI) || (mhz >= RATE24_LO && mhz < RATE24_HI)) {
        S->fps_num = 24000u; S->fps_den = 1001u;                  /* 24p menu = 23.976, the measure is noisy */
        if (mhz < RATE24F_HI && S->step == 2u) S->fps_num = 12000u;   /* stage 2, id4 at 24 Hz, step 2 */
    }
    { lbuf l; l.n = 0; ls(&l, "rate"); lkv(&l, "mhz", mhz); lkv(&l, "step", S->step);
      lkv(&l, "lines", S->lines); lkv(&l, "fps_num", S->fps_num); lkv(&l, "fps_den", S->fps_den); lkv(&l, "irq36_per_s", S->irq_base_per_s); lflush(&l); }
    if (!mhz) { log1("stop_no_frames_before_arm", 0); S->stop_why = 3; return; }
#ifdef RL_V60
    if (!(mhz >= RATE24F_LO && mhz < RATE24F_HI)) {
#else
    if (!((mhz >= RATE24_LO && mhz < RATE24_HI) || (mhz >= RATE24F_LO && mhz < RATE24F_HI))) {
#endif
#if RL_EMU
        log1("emu_rate_not_24p_accepted_for_the_test", mhz);   /* the emulator runs at about 7 Hz */
#elif defined(RL_V60)
#ifdef RL_V62
        if (S->rb.sony_rec) v60_msg(V60_M_SONY, 0u, "RawLive : Sony filme, RawLive arrete. OFF puis ON apres son film.");
#else
        if (mhz >= V60_SONY_LO && mhz < V60_SONY_HI) v60_msg(V60_M_SONY, 0u, "RawLive : Sony filme, RawLive arrete. OFF puis ON apres son film.");
#endif
        else v60_msg(V60_M_24P, 0u, "RawLive : passe en 24p (Menu, Reglage enregistrement), puis OFF et ON.");
        log1("stop_not_24p", mhz); S->stop_why = 8; return;
#else
        say("Video RAW : passe en 24p (Menu, Reglage enregistrement)");
        log1("stop_not_24p", mhz); S->stop_why = 8; return;
#endif
    }
#ifdef RL_V712
    if (v712_mode_check("on") != 0) {   /* 4K (or another input block): refused before any arming */
        v60_msg(V712_M_MODE, 0u, "RawLive : passe en HD 24p (pas 4K)");
        log1("stop_not_hd24p_input_block", S->v712_p884); S->stop_why = 8; return;
    }
#endif
    if (S->stage == STAGE_CLIP) {
        verdict((uint32_t)rl_udiv64(S->rate_mhz, S->step));
        if (S->verdict == 2) { S->stop_why = 7; return; }
#ifdef RL_SERIE
#if defined(RL_V55)
        sh->max_seq = (uint32_t)rl_udiv64((uint64_t)mhz * 48u, 1000u);    /* v5.5: armed id4 of 30 s, up to 36 per s seen in mode B */
        if (sh->max_seq > 1200u) sh->max_seq = 1200u;
#elif defined(RL_V53B)
        sh->max_seq = (uint32_t)rl_udiv64((uint64_t)mhz * 16u, 1000u);    /* v5.3b: mode B counts every id4 for 15 s */
        if (sh->max_seq > 420u) sh->max_seq = 420u;
#elif defined(RL_V49)
        sh->max_seq = (uint32_t)rl_udiv64((uint64_t)mhz * 12u, 1000u);    /* v4.9 stub backstop: 12 s of starts */
        if (sh->max_seq > 400u) sh->max_seq = 400u;
#else
        sh->max_seq = (uint32_t)rl_udiv64((uint64_t)mhz * 5u, 1000u);     /* v4.5 stub backstop: 5 s of starts */
        if (sh->max_seq > 2u * SERIE_FRAMES_MAX) sh->max_seq = 2u * SERIE_FRAMES_MAX;
#endif
#else
        sh->max_seq = (uint32_t)rl_udiv64((uint64_t)mhz * 12u, 1000u);    /* stub backstop: 12 s of starts */
#endif
    } else {
        sh->max_armed = 1;                                                /* step 2: one view */
    }
#ifdef RL_V57
    if (S->stage == STAGE_CLIP) {                  /* v5.7: nothing armed until the trigger */
        v57_release_setup();
        v57_susp_install();
#if defined(RL_V58) && !defined(RL_V60)
        v58_setup();
#endif
#ifdef RL_V60
        S->v60_first_ready = 1;
        { lbuf l; l.n = 0; ls(&l, "v60_ready_ms_after_on"); lkv(&l, "ms", now_ms32() - S->v60_t_on_ms); lkv(&l, "queued", S->rb.presses - S->rb.seen_presses);
          lkv(&l, "sony_films", S->rb.sony_rec); lkv(&l, "rate_mhz", mhz); lflush(&l); }
#endif
v57_again:
        if (v57_ready() != 0) { S->stop_why = 21; goto v57_out; }
    }
#endif
    sh->hb_limit = (uint32_t)rl_udiv64((uint64_t)mhz + 999u, 1000u);      /* about 1 s of target starts */
    if (sh->hb_limit < 8u) sh->hb_limit = 8u;
    sh->hb_seen = sh->hb; sh->hb_age = 0;
    S->t0_us = now_us();
    DMB();
    for (i = 0; i < S->nslots; i++) {              /* v3.1: sentinel in every slot before arming */
        if (sent_lay(sh->slot_pa[i]) != 0) { log1("stop_sentinel_lay", i); S->stop_why = 14; return; }
        sh->slot_flag[i] = 0; sh->slot_a390[i] = 0;
#ifdef RL_V66
        S->v66_laid[i] = 1;
#endif
    }
    log1("sentinel_laid", S->nslots);
#ifdef RL_V49
    {   /* P5: Sony's raw reservation idle (read only), else never armed */
        uint32_t wc = 0xffffffffu, ws = 0xffffffffu;
        long m = devmem_map(PG_RAWCTX, DM_RO, 0);
        if (m != -1) { if (dm_rd(m, OFF_RAWCTX_W, &wc)) wc = 0xffffffffu; devmem_unmap(m); }
        m = devmem_map(PG_RAWST, DM_RO, 0);
        if (m != -1) { if (dm_rd(m, OFF_RAWST, &ws)) ws = 0xffffffffu; devmem_unmap(m); }
        { lbuf l; l.n = 0; ls(&l, "v49_raw_reservation"); lkx(&l, "ctx_word", wc); lkx(&l, "raw_state", ws); lflush(&l); }
        if (((wc >> 16) & 0xffu) || ws) { log1("stop_sony_raw_reservation_busy", 1); say("RawLive : capture RAW de Sony en cours, rien n'a ete fait. Redemarre la camera."); S->stop_why = 15; return; }
    }
#endif
#ifdef RL_V50
    sh->v50_hk_run = sh->v50_seq = sh->v50_st_take = sh->v50_st_hook = sh->v50_p10404 = sh->v50_p10400 = 0;
    v50_take(S->v50_base, S->v50_base_mask, 0u, 0xffffffffu, sh->seq);   /* view 0 baseline, read only, before arming */
    { lbuf l; l.n = 0; ls(&l, "v50_base"); lkv(&l, "fails", S->v50_base[1] & 0xffffffu); lkv(&l, "endcnt", S->v50_base[6]);
      lkv(&l, "starthead", S->v50_base[7]); lkx(&l, "m94", S->v50_base[8]); lkx(&l, "m98", S->v50_base[9]);
      lkx(&l, "dmm", S->v50_base[10]); lkx(&l, "rawst", S->v50_base[11]); lkv(&l, "masks_nz", S->v50_base[42]); lflush(&l); }
    DMB();
#endif
    sh->arm = 1; DSB();
#ifdef RL_V67
    /* v6.7 (audit V66 #8c): an eye event, a disarm by the hook or the watch thread, or a stop asked between the clip opening
     * and arm = 1 (sound start, 11 sentinels): their disarm wins at once (the worker's bookkeeping follows from v63_req / stop_why) */
    if (S->rb.eye_ms != S->v67_eye0 || S->v66_hk_dis != S->v67_hk0 || S->v66_wt_dis != S->v67_wt0 || S->rb.stop_why) {
        sh->v55_pipe = 0u; DMB(); sh->arm = 0; DSB(); S->v66_ext_dis = 1; S->v67_arm_over++;
        log1("v67_first_arm_overridden", (S->rb.eye_ms != S->v67_eye0) | ((S->v66_hk_dis != S->v67_hk0) << 1) |
                                         ((S->v66_wt_dis != S->v67_wt0) << 2) | ((S->rb.stop_why != 0) << 3));
    }
#endif
    log1("armed_clip", S->clip_id);
    t_arm = now_us();
#ifdef RL_V52
    S->v52_burst = 0; S->v52_rest = 0; S->v52_rate_min = 0xffffffffu; S->v52_rate_win = 0;
    S->v52_rest_rate = 0; S->v52_rest_last = 0; S->v52_armed0 = sh->frames_armed;
    for (i = 0; i < RL_MAX_SLOTS; i++) S->v52_slot_rate[i] = 0;
    v52_phase(t_arm);
    { lbuf l; l.n = 0; ls(&l, "v52_burst_start"); lkv(&l, "burst", 1u); lkv(&l, "ms_arm", 0u); lkv(&l, "armed", sh->frames_armed); lkv(&l, "seq", sh->seq); lflush(&l); }
#endif
#ifdef RL_V53B
    S->v53_bw1b = sh->v53_w1b; S->v53_bends = sh->v53_w1_ends; S->v53_bcalls = sh->calls_target;   /* hook pose -> arm */
    S->v53_w1b_low = S->v53_bcalls >= 8u && S->v53_bw1b * 8u < S->v53_bcalls;       /* W1 idle at >= 7 id4 in 8 normally */
    S->v53_ends_seen = S->v53_bcalls >= 8u && S->v53_bends * 4u >= S->v53_bcalls;   /* an end edge every 4 id4 or better */
    S->v53_b = sh->v53_mode == 1u; S->v53_abort = 0; S->v53_t_b = t_arm; S->v53_c_b = sh->calls_target;
    S->v53_views = 0; S->v53_early = 0; S->v53_fb_next = 0;
    for (i = 0; i < RL_MAX_SLOTS; i++) { S->v53_slot_view[i] = S->v53_slot_478[i] = S->v53_slot_c68[i] = 0; S->v53_slot_mode[i] = 0; }
#ifdef RL_V55
    S->v55_aborts = S->v55_retries = S->v55_retry = 0; S->v55_backlog_max = S->v55_backlog_win = 0; S->v55_grouped = 0;
    S->v55_ring0 = sh->lost_ring; S->v55_wbytes0 = S->bytes_written; S->v55_wus0 = S->write_us;
    if (S->v53_b) v55_b_reset(t_arm);
#endif
    { lbuf l; l.n = 0; ls(&l, "v53b_base"); lkv(&l, "mode_b", S->v53_b); lkv(&l, "id4", S->v53_bcalls); lkv(&l, "w1_run_id4", S->v53_bw1b);
      lkv(&l, "w1_end_edges", S->v53_bends); lkv(&l, "w1_idle_check", S->v53_w1b_low); lkv(&l, "w1_end_check", S->v53_ends_seen);
      lkv(&l, "irq36_base", S->irq_base_per_s); lkv(&l, "id4_mhz_base", S->rate_mhz); lflush(&l); }
#endif
    S->last_calls = sh->calls_target; S->last_calls_us = now_us();
    {
    uint32_t snap_run = 0, snap_busy = 0;   /* v4.4: two read-only W0 snapshots per clip */
    uint64_t t_run = 0;
    while (!S->stopping && !S->stopped_once) {
        uint64_t t = now_us(), oldest = 0;
        uint32_t filled = 0;
#ifdef RL_V53B
        uint32_t v53_why = 0;
#endif
#ifdef RL_V55
        int v55_nw = 0;
#endif
#ifdef RL_V63
        if (S->stage == STAGE_CLIP) {              /* v6.3: display switch = pause inside the same clip, not a clip end */
            int r = v63_turn(t);
            if (r < 0) { if (!S->stop_why) S->stop_why = 23; break; }
            if (r == 2) { S->v57_user_stop = 1; break; }
            if (r == 1) {
#ifdef RL_V69
                v69_paused_turn();
                v69_throttle(t);                   /* paused: gives every held slot back */
#endif
                if (t - last_status > 2000000u) { status_line("status_paused"); last_status = t; }
                sleep_ms(2);
                continue;
            }
        }
#endif
#ifdef RL_V69
        if (S->stage == STAGE_CLIP) v69_throttle(t);
#endif
        if (!snap_run && sh->phase == RL_PH_STARTED && !sh->guard_trip) {   /* first view running: progress after ~5 ms */
            if (!t_run) t_run = t;
            else if (t - t_run >= 5000u) { snap_run = 1; w0_snap("w0_snap_run", sh->prep_pa);
#ifdef RL_V47
                { lbuf l; l.n = 0; ls(&l, "v47_start"); lkx(&l, "rb478", sh->rb478); lkx(&l, "rbC68", sh->rbC68);
                  lkx(&l, "p038", sh->p038_start); lkv(&l, "starts", sh->v47_starts); lflush(&l); }
#endif
            }
        }
        if (!snap_busy && sh->lost_busy && !sh->guard_trip) { snap_busy = 1; w0_snap("w0_snap_busy", sh->prep_pa); }
#ifdef RL_V53B
        if (S->v53_b && (sh->guard_trip == RL_TRIP_BUSY || sh->guard_trip == RL_TRIP_START)) {   /* mode B view failed */
            if (v53_abort(t, V53_AB_TRIP) != 0) { S->stop_why = 18; break; }
            continue;
        }
#endif
#ifdef RL_V57
        if (S->stage == STAGE_CLIP && sh->guard_trip == RL_TRIP_MAXSEQ) {   /* stub backstop: a clip end, cleaned in close */
            S->v57_why = 12u; S->v57_user_stop = 1; break;
        }
#endif
        if (sh->guard_trip) {                       /* stub disarmed itself: one view done, clip length, guards */
            log1(sh->guard_trip == RL_TRIP_MAXARMED ? "stage2_one_view_done" : "stop_stub_guard", sh->guard_trip);
            for (i = 0; i < 100u && sh->state == RL_ST_RUNNING; i++) sleep_ms(5);
            S->stop_why = 4; break;
        }
#ifdef RL_V57
        if (S->stage == STAGE_CLIP && v57_clip_tick(t)) { S->v57_user_stop = 1; break; }
#endif
        if (sh->calls_target != S->last_calls) {
            uint64_t hole = t - S->last_calls_us;
            if (hole > GAP_US) {                     /* pause tolerated, counted */
                uint32_t ms = (uint32_t)rl_udiv64(hole, 1000u);
                S->gaps++; if (ms > S->gap_max_ms) S->gap_max_ms = ms;
                log1("pause_tolerated_ms", ms);
            }
            S->last_calls = sh->calls_target; S->last_calls_us = t;
        } else if (t - S->last_calls_us > NOFRAME_US) { log1("stop_no_frames_3s", sh->calls_target); S->stop_why = 5; break; }
        else if (t - S->last_calls_us > NOFRAME_IRQ_US && S->irq_base_per_s >= 8u && S->irq_last_rate * 4u < S->irq_base_per_s) {
            log1("stop_no_frames_irq36_collapsed", S->irq_last_rate); S->stop_why = 13; break;
        }
#ifdef RL_V53B
        if (S->stage == STAGE_CLIP) {
            int nw = t - S->v52_win_t >= V52_WIN_US;
#ifdef RL_V55
            if (nw) {
                uint32_t c0 = S->v52_win_c; uint64_t tw = S->v52_win_t;
                v52_window(t);
                v55_window(t, S->v52_win_c - c0, t - tw);
            }
            v55_nw = nw;
            if (S->v53_b) {                         /* mode B: abort on the 2 s average, a very low window, or 3 failing views */
                uint32_t why = v55_rate_check(t, nw);
                if (why) { if (v53_abort(t, why) != 0) { S->stop_why = 18; break; } continue; }
            } else if (S->v55_retry) {              /* rest of 3 s after an abort, then mode B again */
#ifdef RL_V57
                if (S->v52_rest && t >= S->v53_fb_next && (!S->v57_lim_us || t - t_arm + V55_STABLE_US < S->v57_lim_us)) {
#else
                if (S->v52_rest && t >= S->v53_fb_next && t - t_arm + V55_STABLE_US < CLIP_US) {
#endif
                    if (v55_b_start(t) != 0) { S->stop_why = 19; break; }
                    continue;
                }
#ifdef RL_V66
            } else if (0) {                         /* v6.6 (audit #44): no V52 bursts any more, an abort is a pause */
#else
            } else if (S->v53_abort) {
#endif
#else
            if (nw) v52_window(t);
            if (S->v53_b) {                         /* mode B: continuous, abort at the first sign of W1 starving */
                uint32_t why = v53_rate_check(t, nw);
                if (why) { if (v53_abort(t, why) != 0) { S->stop_why = 18; break; } continue; }
            } else if (S->v53_abort) {
#endif              /* fallback: V52 bursts, 2 s on, 3 s off, until the end of the 15 s */
                if (S->v52_rest && t >= S->v53_fb_next && t - t_arm + 1000000u < CLIP_US) {
                    if (v52_burst_start(t) != 0) { S->stop_why = 17; break; }
                    S->v53_fb_next = t + V52_BURST_US;
                    continue;
                }
                if (!S->v52_rest && t >= S->v53_fb_next) {
                    if (v52_burst_end(t) != 0) { S->stop_why = 16; break; }
                    S->v53_fb_next = now_us() + (V52_PERIOD_US - V52_BURST_US);
                    continue;
                }
            }
        }
#if defined(RL_V57)
        /* v5.7: the clip length is the menu's (v57_clip_tick) */
#elif defined(RL_V55)
        if (S->stage == STAGE_CLIP && t - t_arm >= CLIP_US) { log1("stop_clip_30s", sh->frames_armed); S->stop_why = 10; break; }
#else
        if (S->stage == STAGE_CLIP && t - t_arm >= CLIP_US) { log1("stop_clip_15s", sh->frames_armed); S->stop_why = 10; break; }
#endif
#elif defined(RL_V52)
        if (S->stage == STAGE_CLIP) {
            if (t - S->v52_win_t >= V52_WIN_US) v52_window(t);
            if (!S->v52_rest && S->v52_burst + 1u < V52_NBURST && t - t_arm >= S->v52_burst * V52_PERIOD_US + V52_BURST_US) {
                if (v52_burst_end(t) != 0) { S->stop_why = 16; break; }
                continue;
            }
            if (S->v52_rest && t - t_arm >= (S->v52_burst + 1u) * V52_PERIOD_US) {
                if (v52_burst_start(t) != 0) { S->stop_why = 17; break; }
                continue;
            }
        }
        if (S->stage == STAGE_CLIP && t - t_arm >= CLIP_US) { log1("stop_clip_12s_burst3_end", sh->frames_armed); S->stop_why = 10; break; }
#else
        if (S->stage == STAGE_CLIP && t - t_arm >= CLIP_US) { log1("stop_clip_10s", sh->frames_armed); S->stop_why = 10; break; }
#endif
        if (S->stage == STAGE_ONE && t - t_arm >= 4000000u) { log1("stop_stage2_timeout", sh->frames_armed); S->stop_why = 11; break; }
        if (t - S->irq_last_us >= 500000u) {        /* IRQ 36 storm guard (V26), every 0.5 s */
            uint32_t q = irq_count(36), r = (uint32_t)rl_udiv64((uint64_t)(q - S->irq_last) * 1000000u, t - S->irq_last_us);
            S->irq_last = q; S->irq_last_us = t; S->irq_last_rate = r;
            if (r > S->irq_max_per_s) S->irq_max_per_s = r;
            if (r > 3u * S->irq_base_per_s + 200u) { log1("stop_irq36_storm", r); S->stop_why = 6; break; }
        }
        if (S->stage == STAGE_CLIP) {
            for (i = 0; i < S->nslots; i++) {
                if (sh->slot_state[i] != RL_SLOT_FILLED) continue;
                if (!S->slot_t[i]) {
                    S->slot_t[i] = t;                         /* time first seen: within 2 ms (TODO: av-cam timer) */
#ifdef RL_V52
                    S->v52_slot_rate[i] = S->v52_rate_win;    /* id4 cadence when this view came back */
#endif
#ifdef RL_V55
                    { uint32_t w = v53_view_seen(i, t); if (w) v53_why = w; }
#elif defined(RL_V53B)
                    v53_why = v53_view_seen(i, t);
#endif
                }
                if (!oldest || S->slot_t[i] < oldest) oldest = S->slot_t[i];
                filled++;
            }
#ifdef RL_V53B
            if (v53_why && S->v53_b) { if (v53_abort(t, v53_why) != 0) { S->stop_why = 18; break; } continue; }
#endif
#ifdef RL_V55
            if (S->v53_b) v55_pipe_ctl(t, v55_nw, filled);
            if (filled > S->v55_backlog_win) S->v55_backlog_win = filled;
            if (filled > S->v55_backlog_max) S->v55_backlog_max = filled;
#ifdef RL_V56
            /* v5.6: 3 to 6 views per file (card study: +9 to 14 % over 1 per file), at most nslots - 2 - 3 so that 3 slots
             * stay free for the views arriving during a slow write (70 to 300 ms spikes) ; a lone view after 250 ms */
            if (filled && (filled >= V56_GROUP_MIN || t - oldest >= V56_GROUP_WAIT_US)) {
                uint32_t cap = S->nslots > 2u + V56_RESERVE + 1u ? S->nslots - 2u - V56_RESERVE : 1u, g;
                if (cap > V55_FPF_MAX) cap = V55_FPF_MAX;
                g = filled < cap ? filled : cap;
                if (g > 1u) S->v55_grouped++;
                if (write_batch(g) < 0) { log1("stop_card_error", S->write_errors); S->stop_why = 12; break; }
                continue;
            }
#else
            if (filled) {                           /* card behind (3 views or more waiting): up to 6 views in one file */
                uint32_t g = filled >= V55_GROUP_AT ? (filled < V55_FPF_MAX ? filled : V55_FPF_MAX) : 1u;
                if (g > 1u) S->v55_grouped++;
                if (write_batch(g) < 0) { log1("stop_card_error", S->write_errors); S->stop_why = 12; break; }
                continue;
            }
#endif
#else
            if (filled >= S->fpf || (filled && t - oldest > 400000u)) {
                if (write_batch(S->fpf) < 0) { log1("stop_card_error", S->write_errors); S->stop_why = 12; break; }
                continue;
            }
#endif
        }
#if RL_EMU
        {   /* emulator only: "off" in /tmp_bt/mods/rawlive.cmd runs the same stop as OFF */
            if (++S->tick % 50u == 0) {
                char c[4] = { 0, 0, 0, 0 };
                long fd = sc3(SYS_open, (long)"/tmp_bt/mods/rawlive.cmd", O_RDONLY, 0);
                if (fd >= 0) {
                    sc3(SYS_read, fd, (long)c, 3); sc3(SYS_close, fd, 0, 0);
                    sc3(SYS_unlink, (long)"/tmp_bt/mods/rawlive.cmd", 0, 0);
                    if (c[0] == 'o' && c[1] == 'f' && c[2] == 'f') { log1("cmd_off", 0); break; }
                }
            }
        }
#endif
        if (t - last_status > 2000000u) { status_line("status"); last_status = t; }
        sleep_ms(2);
    }
    }
#ifdef RL_V57
    if (S->stage == STAGE_CLIP && S->v57_user_stop && !S->stopping) {
        if (v57_clip_close(now_us()) == 0) goto v57_again;
        S->stop_why = 22;
    }
v57_out:
#if defined(RL_V59) && !defined(RL_V71A)
    v59_son_stop();                                /* a clip left by a full stop: files closed if the card is fine */
#endif
    S->rb.live = 0; S->rb.recording = 0;           /* keys back to Sony */
#ifdef RL_V60
    S->rb.prep = 0;
#endif
    DMB();
#ifdef RL_V58
    v58_show_off();
#endif
#endif
    stop_all();                                    /* hook removed by the thread itself, never left to the menu */
#if defined(RL_V57) && defined(RL_V59) && defined(RL_V71A)
    v59_son_stop();                                /* v7.1 (audit V68 #2): the sound closes once F2 is removed (V64 #14) */
#endif
#if defined(RL_V48) && !defined(RL_V66)   /* v6.6 (audit #45): V48..V55 end lines dropped */
    if (sh->guard_trip == RL_TRIP_ROUTE) log1("v48_refused_route_values", sh->saved_pig[RL_SAVE_I478]);
    { lbuf l; l.n = 0; ls(&l, "v48_route"); lkv(&l, "mode", sh->v48_mode);
      lkx(&l, "saved478", sh->saved_pig[RL_SAVE_I478]); lkx(&l, "savedC68", sh->saved_pig[RL_SAVE_IC68]);
      lkx(&l, "p478_pre", sh->p478_pre); lkx(&l, "pC68_pre", sh->pC68_pre); lkx(&l, "rb478", sh->rb478); lkx(&l, "rbC68", sh->rbC68);
      lkx(&l, "p038_start", sh->p038_start); lkv(&l, "take_done", sh->take_done); lkx(&l, "p478_take", sh->p478_take);
      lkx(&l, "pC68_take", sh->pC68_take); lkx(&l, "p038_take", sh->p038_take); lkv(&l, "relances", sh->relances);
      lkv(&l, "starts", sh->v47_starts); lflush(&l); }
#endif
#if defined(RL_V53B) && !defined(RL_V66)
    { lbuf l; l.n = 0; ls(&l, "v53b_end"); ls(&l, " abort="); ls(&l, v53_txt(S->v53_abort));
      lkv(&l, "mode_b_left", S->v53_b); lkv(&l, "views_b", S->v53_views); lkv(&l, "views_all", sh->frames_armed);
      lkv(&l, "w1_run_id4", sh->v53_w1b - S->v53_bw1b); lkv(&l, "w1_end_edges", sh->v53_w1_ends - S->v53_bends);
      lkv(&l, "id4", sh->calls_target - S->v53_bcalls); lkv(&l, "skip_max", sh->w1_skip_max); lkv(&l, "relances", sh->relances); lflush(&l); }
#endif
#if defined(RL_V55) && !defined(RL_V66)
    { lbuf l; l.n = 0; ls(&l, "v55_end"); lkv(&l, "aborts", S->v55_aborts); lkv(&l, "retries", S->v55_retries);
      lkv(&l, "ptake", sh->v55_ptake); lkv(&l, "prep_poll", sh->prep_poll); lkv(&l, "pbusy", sh->v55_pbusy); lkv(&l, "pnoend", sh->v55_pnoend);
      lkv(&l, "lost_busy", sh->lost_busy); lkv(&l, "skipped_ring", sh->lost_ring); lkv(&l, "backlog_max", S->v55_backlog_max);
      lkv(&l, "grouped_files", S->v55_grouped); lkv(&l, "views_all", sh->frames_armed); lflush(&l); }
#endif
#if defined(RL_V49) && !defined(RL_V66)
    { lbuf l; l.n = 0; ls(&l, "v49_w1"); lkv(&l, "skip_max", sh->w1_skip_max); lkv(&l, "passed", sh->w1_passed);
      lkv(&l, "end_acks", sh->end_acks); lkv(&l, "relances", sh->relances); lkv(&l, "armed", sh->frames_armed);
      lkv(&l, "done", sh->frames_done); lkv(&l, "seq", sh->seq); lkv(&l, "irq36", irq_count(36)); lflush(&l); }
#endif
    for (i = 0; i < S->nslots; i++) if (sh->slot_state[i] == RL_SLOT_FILLED && !S->slot_t[i]) {
        S->slot_t[i] = now_us();
#ifdef RL_V52
        S->v52_slot_rate[i] = S->v52_rate_win;
#endif
    }
    if (S->stage == STAGE_ONE && sh->w0_stuck && sh->cur_slot < RL_MAX_SLOTS) {   /* v3.1: written as it is */
        sh->slot_flag[sh->cur_slot] = RL_SF_STUCK; DMB(); sh->slot_state[sh->cur_slot] = RL_SLOT_FILLED;
        S->slot_t[sh->cur_slot] = now_us();
    }
#ifdef RL_V57
    if (S->v57_susp) { for (i = 0; i < S->nslots; i++) if (sh->slot_state[i] == RL_SLOT_FILLED) sh->slot_state[i] = RL_SLOT_FREE; log1("v57_sleep_views_dropped", 1); }
    else
#endif
    if (!S->card_dead) { while (write_batch(S->fpf) > 0) {} }
    else for (i = 0; i < S->nslots; i++) if (sh->slot_state[i] == RL_SLOT_FILLED) sh->slot_state[i] = RL_SLOT_FREE;   /* B6: dropped */
    {
        uint32_t obs = S->write_us ? (uint32_t)rl_udiv64(S->bytes_written * 1000000u, S->write_us) : 0;
        lbuf l; l.n = 0; ls(&l, "clip_end"); lkv(&l, "clip", S->clip_id); lkv(&l, "files", S->files_ok);
        lkv(&l, "frames", S->frames_written); lkv(&l, "werr", S->write_errors); lkv(&l, "obs_Bps", obs); lkv(&l, "wmax_ms", S->write_max_ms);
        lkx(&l, "aif_st", sh->last_aif_st); lkx(&l, "aif_run", sh->last_aif_run); lkv(&l, "trip", sh->guard_trip);
        lkv(&l, "pauses", S->gaps); lkv(&l, "pause_max_ms", S->gap_max_ms);
        lkv(&l, "proven_sentinel", S->proven_sent); lkv(&l, "dropped_unproven", S->drop_unproven); lflush(&l);
    }
#ifdef RL_SERIE
    S->serie_bytes += S->bytes_written;
    {   /* next try only after a clean end: clip time or a stub guard (not the heartbeat), hook gone, W0 stopped */
        uint32_t ok = S->serie_k + 1u < SERIE_N && !S->stopping && !S->hook_stale && !sh->w0_stuck && !S->card_dead &&
                      !S->fault_seen && !S->patched && sh->state != RL_ST_RUNNING &&
                      (S->stop_why == 10 || (S->stop_why == 4 && sh->guard_trip != RL_TRIP_HEARTBEAT));
#ifdef RL_V48
        if (sh->w0_stuck) log1("v48_series_stop_w0_stuck", S->serie_k + 1u);
#endif
        lbuf l; l.n = 0; ls(&l, ok ? "serie_next" : "serie_end"); lkv(&l, "done", S->serie_k + 1u); lkv(&l, "why", S->stop_why);
        lkv(&l, "trip", sh->guard_trip); lkv(&l, "stale", S->hook_stale); lkv(&l, "stuck", sh->w0_stuck); lkv(&l, "card_dead", S->card_dead);
        lkv(&l, "bytes_mib", (uint32_t)(S->serie_bytes >> 20)); lflush(&l);
        if (ok) {
            for (i = 0; i < 20u && !S->stopping; i++) sleep_ms(50);   /* 1 s of plain live view between tries */
            if (!S->stopping) { S->serie_k++; goto serie_next; }
        }
    }
#endif
}

static void worker(void) {
    S->worker_alive = 1;
    worker_run();
#ifdef RL_V57
    S->rb.live = 0; S->rb.recording = 0; DMB();
#endif
#ifdef RL_V60
    S->rb.prep = 0; DMB();                         /* keys back to Sony: a queued press is dropped */
    if (S->rb.presses != S->rb.seen_presses) log1("v60_queued_dropped_at_stop", S->rb.presses - S->rb.seen_presses);
#endif
    if (S->patched) stop_all();                    /* every exit path: the hook never stays posed */
#ifdef RL_V57
    v57_susp_remove();
    if (S->stage == STAGE_CLIP) {
        lbuf l; l.n = 0; ls(&l, "v57_end"); lkv(&l, "clips", S->v57_clips); lkv(&l, "refused", S->v57_refused);
        lkv(&l, "presses", S->rb.presses); lkv(&l, "swallowed", S->rb.swallowed); lkv(&l, "passed", S->rb.passed);
        lkv(&l, "wd_passes", S->rb.wd_passes); lkv(&l, "freed", S->ev_freed); lkv(&l, "kept", S->ev_kept); lkx(&l, "kept_why", S->ev_kept_why);
        lkx(&l, "kept_first", S->ev_kept_first); lkv(&l, "presusp", S->presuspends); lkv(&l, "resumes", S->resumes);
        lkv(&l, "log_dropped", S->v57_log_dropped); lflush(&l);
#ifdef RL_V66
        { lbuf l2; l2.n = 0; ls(&l2, "v66_end"); lkv(&l2, "hook_disarms", S->v66_hk_dis); lkx(&l2, "hook_last_id", S->v66_hk_id);
          lkv(&l2, "watch_disarms", S->v66_wt_dis); lkv(&l2, "s1_pipe_offs", S->v66_s1_pipe); lkv(&l2, "ts_ok", S->v66_ts_ok);
          lkv(&l2, "ts_miss", S->v66_ts_miss); lkv(&l2, "sent_checked", S->v66_sent_checked); lkv(&l2, "log_rot", S->v66_log_rot);
          lkv(&l2, "log_werr", S->v66_log_werr); lkv(&l2, "slow_card", S->v66_slow_card); lkv(&l2, "advise", S->v66_advise); lflush(&l2); }
#endif
#ifdef RL_V67
        { lbuf l3; l3.n = 0; ls(&l3, "v67_end"); lkv(&l3, "hook_rec_disarms", S->v67_hk_rec); lkv(&l3, "arm_overridden", S->v67_arm_over);
          lkv(&l3, "sony_held_eye", S->v67_sony_eye); lkv(&l3, "force_restore_skipped", S->v67_fr_skip); lkv(&l3, "card_low", S->v67_card_low);
          lkv(&l3, "last_flags", S->v67_last_set); lkv(&l3, "log_rename_err", S->v67_log_rnerr); lflush(&l3); }
#endif
#ifdef RL_V58
        v58_show_off();
        v58_log("v58_osd_end");
#endif
#ifdef RL_V60
        if (S->v57_susp) say("RawLive : arrete par la mise en veille. OFF puis ON.");
#ifdef RL_V66
        /* v6.6 (audit #13): W0 stuck or hook still seen: the instruction on the screen, kept until OFF */
        else if ((S->sh && S->sh->w0_stuck) || S->hook_stale)
            v60_msg(V66_M_STUCK, 0u, "RawLive : ne prends pas de photo, eteins la camera et retire la batterie.");
#endif
        else if (S->stop_why >= 21u || S->card_dead || S->hook_stale) v60_msg(V60_M_ERROR, 0u, "RawLive : arrete. Lis le journal, puis OFF et ON.");
        else if (S->stop_why != 8u && !S->stopping) v60_msg(V60_M_ERROR, 5000u, 0);
#else
        if (S->v57_susp) say("RawLive : arrete par la mise en veille. OFF puis ON.");
        else if (S->stop_why >= 21u || S->card_dead || S->hook_stale) say("RawLive : arrete. Lis le journal, puis OFF et ON.");
#endif
    }
#endif
#ifdef RL_V66
    if (S->stage == STAGE_CLIP) v60_watch_stop();  /* v6.6 (audit #46): nothing left to watch ; messages stay (PPF hook) */
#endif
#ifdef RL_V59
    v59_fini();
#endif
    S->hb_stop = 1;
    if (S->sh && !S->patched && !S->hook_stale && S->sh->state != RL_ST_RUNNING && !S->sh->w0_stuck) ring_put();
    else if (S->dmm_obj) log1("ring_kept_w0_or_hook", S->sh ? S->sh->w0_stuck : 0);
    { lbuf l; l.n = 0; ls(&l, "worker_end"); lkv(&l, "stage", S->stage); lkv(&l, "patched", S->patched); lkv(&l, "stale", S->hook_stale);
      lkv(&l, "faults", S->faults); lkv(&l, "faults_other", S->faults_other); lkv(&l, "why", S->stop_why); lflush(&l); }
    S->worker_alive = 0;
}

/* ---- SMOD v2 entry points ------------------------------------------------------------------- */
/* ON (menu thread): checks only, no /dev/mem ; everything else runs in the writer thread. */
__attribute__((visibility("default"), used))
void rl_on(int on) {
    (void)on;
    /* B4: refuse while a previous run is alive or the hook may still be posed ; nothing reset before this */
    if (S->magic == RL_STATE_MAGIC && (S->on || S->worker_alive || S->hb_alive || S->patched || S->hook_stale ||
#ifdef RL_V68
                                       S->v68_alive ||
#endif
                                       S->dm_lock || (S->sh && S->sh->state == RL_ST_RUNNING))) {
        log1("on_refused_previous_run_alive", (S->worker_alive ? 1u : 0u) | (S->patched ? 2u : 0u) | (S->hook_stale ? 4u : 0u) |
             (S->hb_alive ? 8u : 0u) | (S->on ? 16u : 0u));
        if (S->hook_stale) say(MSG_HOOK_STALE);
        return;
    }
    S->magic = RL_STATE_MAGIC;
    S->stopping = 0; S->stopped_once = 0; S->stop_lock = 0; S->patched = 0; S->patch_tried = 0;
    S->fault_seen = 0; S->card_dead = 0; S->stop_why = 0; S->hb_stop = 0;
#ifdef RL_V68
    S->v68_broken = 0; S->v68_quit = 0;
#endif
#ifdef RL_V71A
    S->v71_son_to = 0;
#endif
    S->files_ok = S->frames_written = S->write_errors = S->write_max_ms = 0;
    S->drop_unproven = S->proven_sent = 0; S->last_seq = 0;
    S->bytes_written = S->write_us = 0; S->file_index = 0; S->irq_max_per_s = 0; S->flush_errors = 0;
    S->gaps = 0; S->gap_max_ms = 0; S->irq_last_rate = 0;
    S->nslots = 0; S->ring_base = 0; S->dmm_obj = 0;
    for (unsigned k = 0; k < RL_MAX_SLOTS; k++) S->slot_t[k] = 0;
    if (!S->clip_id) S->clip_id = 1;
#ifdef RL_V60
    S->stage = STAGE_CLIP;                         /* v6.0: menu "Etape" removed, always the clip stage */
#else
    S->stage = S->cfg[CFG_STAGE] < 4u ? S->cfg[CFG_STAGE] : STAGE_READ;
#endif
#ifdef RL_SERIE
    if (S->stage == STAGE_ONE) S->stage = STAGE_CLIP;   /* v4.5: the SERIE stub has no one-view guard: 2 runs the series */
#endif
    S->wdf = (fsys_wdf_t)resolve("/usr/lib/libInfraFsys.so", "Fsys_WriteDirectFile");
    S->mkdir_ = (fsys_mkdir_t)resolve("/usr/lib/libInfraFsys.so", "Fsys_Mkdir");
    S->gettime = (get_time_t)resolve("/usr/lib/libInfraFsys.so", "_ZN13InfraFsysMcmd14GetCuttentTimeER8FSYSTIME");
    S->getfree = (fsys_free_t)resolve("/usr/lib/libInfraFsys.so", "Fsys_GetFreeSpace");
    S->open_ = (fsys_open_t)resolve("/usr/lib/libInfraFsys.so", "Fsys_Open");
    S->flush_ = (fsys_h_t)resolve("/usr/lib/libInfraFsys.so", "Fsys_Flush");
    S->close_ = (fsys_h_t)resolve("/usr/lib/libInfraFsys.so", "Fsys_Close");
    S->remove_ = (fsys_remove_t)resolve("/usr/lib/libInfraFsys.so", "Fsys_Remove");
#ifdef RL_V70C
    S->v70_getdrv = (fsys_drvinfo_t)resolve("/usr/lib/libInfraFsys.so", "Fsys_GetDriveInfo");
    S->v70_st.on_bytes = 0; S->v70_st.last_slow_mb_on = 0; v70c_clip_reset(&S->v70_st);
#endif
    if (!S->open_ || !S->flush_ || !S->close_ || !S->remove_ || !S->getfree) { log1("on_refused_resolve_flush", 0); return; }
    if (!S->wdf || !S->mkdir_ || !S->gettime) { log1("on_refused_resolve", 0); return; }
#ifdef RL_V71F
    if (v71_fingerprint() != 0) return;            /* v7.1: not 8.2.5.7 at our hook addresses: nothing armed, nothing written */
#endif
    {
        uint32_t g = S->cfg[CFG_GEOM] < 2u ? S->cfg[CFG_GEOM] : 0u, f = S->cfg[CFG_FPF] < 3u ? S->cfg[CFG_FPF] : 0u;
        S->geom = g; S->lines = GEOM_LINES[g];
        S->raw_type = (S->stage == STAGE_CLIP && !RL_V_R16) ? RL_TYPE_CRAW2 : RL_TYPE_RAW16;   /* v3: type 0 for stage 2 ; v4.4 R16 variants: type 0 in stage 3 too */
        S->lb = GEOM_W[g] * (S->raw_type == RL_TYPE_RAW16 ? 2u : 1u);
        S->fps_num = 24000u; S->fps_den = 1001u; S->step = 1; S->fpf = FPF_OF[f];
    }
#ifdef RL_SERIE
    S->geom = 0; S->lines = GEOM_LINES[0]; S->lb = GEOM_W[0] * 2u;   /* v4.5: tries are 2016 x 1134, ring sized for type 0 */
#endif
#ifdef RL_V56
    /* v5.6: the only try is cRAW2: ring sized for 2016-byte lines (2.29 MB slots instead of 4.58), so 11 slots (the
     * shared block's maximum) instead of 10 ; menu "Geometry" = band written to the card, W0 always 2016 x 1134 */
    S->raw_type = RL_TYPE_CRAW2; S->lb = GEOM_W[0];
    S->v56_band = S->cfg[CFG_GEOM] < V56_NB ? S->cfg[CFG_GEOM] : 0u;
#endif
#ifdef RL_V49
    S->fpf = 1;                                    /* v4.9: one view per file, each file a progress marker */
#endif
#ifdef RL_V57
    {   /* v5.7: trigger and max length from the menu ; log rotated when large (it lives in RAM) ; hook may act from here */
        long fd = sc3(SYS_open, (long)"/tmp_bt/mods/rawlive.log", O_RDONLY, 0);
        S->v57_log_bytes = 0; S->v57_log_dropped = 0;
        if (fd >= 0) {
            long sz = sc3(SYS_lseek, fd, 0, 2 /* SEEK_END */);
            sc3(SYS_close, fd, 0, 0);
#ifdef RL_V66
            S->v66_log_cur = sz > 0 ? (uint32_t)sz : 0u; S->v66_log_rot = 0; S->v66_log_werr = 0;
            if (sz > (long)V66_LOG_HALF) {
#else
            if (sz > (long)V57_LOG_ROTATE) {
#endif
                sc3(SYS_unlink, (long)"/tmp_bt/mods/rawlive.old.log", 0, 0);
                sc3(38 /* SYS_rename */, (long)"/tmp_bt/mods/rawlive.log", (long)"/tmp_bt/mods/rawlive.old.log", 0);
#ifdef RL_V66
                S->v66_log_cur = 0;
#endif
            }
        }
#ifdef RL_V66
        else { S->v66_log_cur = 0; S->v66_log_rot = 0; S->v66_log_werr = 0; }
#endif
#ifdef RL_V58
        {   /* v5.8: menu order REC | C1 | C2, REC first = default (owner, 06/12) */
            uint32_t k = S->cfg[CFG_TRIG];
            S->v57_trig = k == 1u ? RB_TRIG_C1 : k == 2u ? RB_TRIG_C2 : RB_TRIG_REC;
        }
        v58_on();
#else
        S->v57_trig = S->cfg[CFG_TRIG] < 3u ? S->cfg[CFG_TRIG] : RB_TRIG_C1;
#endif
        S->v57_maxlen = S->cfg[CFG_MAXLEN] < 3u ? S->cfg[CFG_MAXLEN] : 0u;
        S->v57_clips = S->v57_refused = 0; S->v57_susp = 0; S->presuspends = S->resumes = 0; S->susp_installed = 0;
        S->ev_freed = S->ev_kept = S->ev_kept_why = S->ev_kept_first = 0; S->evr_w = S->evr_r = 0;
        S->rel_del = 0; S->rel_dtor = 0;
#ifdef RL_V66
        S->v66_slow_card = S->v66_slow_said = S->v66_advise = 0; S->v66_hk_dis = S->v66_wt_dis = S->v66_s1_pipe = 0;
        S->v66_ext_dis = 0; S->v66_busy_ms = 0; S->v66_ts_ok = S->v66_ts_miss = 0; S->v66_sent_checked = 0; S->v66_sent_lay_k = 0;
        S->v66_card_full = 0;
#ifdef RL_V67
        S->v67_card_low = 0; S->v67_hk_rec = 0; S->v67_arm_over = 0; S->v67_sony_eye = 0; S->v67_fr_skip = 0;
        S->v67_drain = 0; S->v67_last_set = 0; S->v67_log_rnerr = 0;
#endif
#endif
        rb_init(&S->rb, S->v57_trig, now_ms32());
#ifdef RL_V61
        {   /* v6.1: the settings just read are the running ones ; later menu changes are compared with them */
            uint8_t now[CF61_N];
            cf61_norm(S->cfg, now);
            now[CF61_TRIG] = S->v57_trig == RB_TRIG_C1 ? 1u : S->v57_trig == RB_TRIG_C2 ? 2u : 0u;
            now[CF61_GEOM] = (uint8_t)S->v56_band; now[CF61_MAX] = (uint8_t)S->v57_maxlen; now[CF61_DISP] = (uint8_t)S->v58_disp;
            cf61_init(&S->v61_cf, now);
            S->v61_bip_off = now[CF61_BIP]; S->v61_bip_said = 0; S->v61_applied = S->v61_deferred = 0;
        }
#endif
#ifdef RL_V60
        S->v60_first_ready = 0; S->v60_rate_known = 0; S->v60_clip_t0_ms = 0;
        S->rb.prep = S->stage == STAGE_CLIP;       /* from here the push hook queues the trigger: never lost, REC never Sony's */
#endif
        DMB();
        S->v57_hook = V57_HOOK_MAGIC;
        { lbuf l; l.n = 0; ls(&l, "v57_on"); ls(&l, " trig="); ls(&l, v57_trig_txt()); lkv(&l, "max_clip_s", V57_LIM_S[S->v57_maxlen]);
          lkv(&l, "band", S->v56_band); lkv(&l, "stage", S->stage);
#ifdef RL_V58
          lkv(&l, "disp", S->v58_disp);
#endif
          lflush(&l); }
    }
#endif
    S->on = 1;
#ifdef RL_V60
#ifdef RL_V66
    if (v60_watch_start() != 0) {                  /* v6.6: refused, keys back to Sony, gates closed */
        S->rb.prep = 0; S->v57_hook = 0; S->v58_hook = 0; DMB(); S->on = 0;
        say("RawLive : fil de surveillance absent, ON refuse.");
        return;
    }
#else
    v60_watch_start();                             /* Sony-films detection, prep heartbeat, screen messages */
#endif
#endif
    if (start_thread(worker, WORKER_STACK, &S->stack) != 0) {
#ifdef RL_V60
        S->rb.prep = 0; v60_watch_stop();
#endif
        S->on = 0; log1("on_refused_thread", 0); return;
    }
    log1("on_stage", S->stage);
#if defined(RL_V57)
    log1("v57_trigger_armed_wait_modeB_band_clip_menu", S->v57_maxlen);
#elif defined(RL_V56)
    log1("v56_pipe_from_arming_busy3in2s_band_group3to6_clip_s", CLIP_US / 1000000u);
#elif defined(RL_V55)
    log1("v55_modeB_30s_retry3_pipe_adaptive_group_clip_s", CLIP_US / 1000000u);
#elif defined(RL_V53B)
    log1("v53b_modeB_route_10101_never_used_by_sony_fallback_v52_clip_s", CLIP_US / 1000000u);
#elif defined(RL_V52)
    log1("v52_v51_bursts_2s_rest_3s_x3_clip_s", CLIP_US / 1000000u);
#elif defined(RL_V51)
    log1("v51_v50_plus_sony_rdc_end_clip_s", CLIP_US / 1000000u);
#elif defined(RL_V50)
    log1("v50_v49_plus_state_per_view_clip_s", CLIP_US / 1000000u);
#elif defined(RL_V49)
    log1("v49_one_try_w1_breathing_clip_s", CLIP_US / 1000000u);
#elif defined(RL_V48)
    log1("v48_route_start_relance_tries", SERIE_N);
#elif defined(RL_V47)
    log1("v47_route_478_c68_tries", SERIE_N);
#elif defined(RL_V46)
    log1("v46_r16_v31_fullsent", SERIE_N);
#elif defined(RL_SERIE)
    log1("v45_serie_tries", SERIE_N);
#else
    log1("v44_variant", RL_VARIANT);
#endif
#ifdef RL_INH
    log1("v44_input_height_follows_lines", 1);
#endif
#ifdef RL_RDCFIX
    log1("v44_rdcfix", 1);                         /* RDC held to start_w0, no 0x1040C, end sequence always */
#endif
}

#ifdef RL_V71F
/* v7.1: firmware fingerprint at ON (menu thread), before the push / PPF gates open, the watch thread or the worker start:
 * read only (/proc/self/maps, libObj code bytes, SIGBUS-guarded). Any mismatch: ON refused with a log line and an on-screen
 * message. 0 ok, -1 refused. v7.1.1 (audit V71 #6, #7): no /dev/mem from the menu thread ; the av-cam checks (ORIL, F2 stock)
 * stay where they were, in worker_run, before any hook is laid, with their own messages. */
static int v71_fingerprint(void) {
    const char *L = "/usr/lib/libObj.so";
    uint32_t base = maps_scan(L, 0), bad = 0;
    if (!base) bad |= V71F_BAD_LIBOBJ;
    else {
        if (!v57_lib_range(L, base + V71F_PUSH_TAIL, V71F_PUSH_TAIL_N, V71F_PUSH_TAIL_FNV)) bad |= V71F_BAD_PUSH;
        if (!v57_lib_range(L, base + V71F_PPF_TAIL, V71F_PPF_TAIL_N, V71F_PPF_TAIL_FNV)) bad |= V71F_BAD_PPF;
        if (!v57_lib_range(L, base + V61_BEEP_OFF, 22u, V61_BEEP_FNV)) bad |= V71F_BAD_BEEP;
    }
    S->v71_fp_bad = bad;
    { lbuf l; l.n = 0; ls(&l, bad ? "v71_fingerprint_refused" : "v71_fingerprint_ok"); lkx(&l, "bad", bad); lkx(&l, "libobj", base); lflush(&l); }
    if (!bad) return 0;
    say("RawLive : firmware non reconnu (pas 8.2.5.7 aux adresses des crochets), ON refuse, rien n'a ete fait.");
    return -1;
}

#endif
__attribute__((visibility("default"), used))
void rl_off(int on) {
    uint32_t i;
    (void)on;
    if (!S->on) { log1("off_not_on", 0); return; }
    S->stopping = 1;                                /* the thread stops, removes the hook, drains, gives the unit back */
    for (i = 0; i < 4000u && S->worker_alive; i++) sleep_ms(2);          /* 8 s */
    if (S->worker_alive) {                          /* stuck in a card write: remove the hook from here */
        log1("off_worker_still_running", S->patched);
        stop_all();
    }
#ifdef RL_V57
    S->rb.live = 0;
#ifdef RL_V60
    S->rb.prep = 0;
    v60_watch_stop();
    S->v60_msg = 0;
#endif
    v57_susp_remove();                             /* worker already did it, unless it is stuck */
    S->v57_hook = 0;                               /* the loader removes the push hook after this call */
    DMB();
#endif
#ifdef RL_V58
    v58_off();                                     /* PPF hook gate closed, its running calls waited (1 s at most) */
#endif
#ifdef RL_V68
    S->v68_quit = 1;                               /* worker stuck in a card write: the sound thread stops reading the ring */
    for (i = 0; i < 1500u && S->v68_alive; i++) sleep_ms(2);
    if (S->v68_alive) log1("v68_off_sound_thread_still_running", 0);
#endif
#ifdef RL_V66
    for (i = 0; i < 50u && S->hb_alive; i++) sleep_ms(2);   /* v6.6 (audit #17): heartbeat thread gone before OFF returns */
    if (S->hb_alive) log1("v66_off_heartbeat_still_running", 0);
#endif
    S->on = 0;
    log1("off", S->patched | (S->hook_stale << 1));
    /* The stub page stays (tmpfs file, mlocked): no av-cam CPU can ever run freed memory. */
}

__attribute__((visibility("default"), used))
#ifdef RL_V61
void rl_cfg(int reason) {                          /* menu thread, bytes already updated: the worker applies them */
    uint8_t now[CF61_N];
    cf61_norm(S->cfg, now);
    { lbuf l; l.n = 0; ls(&l, "v61_cfg_cb"); lkv(&l, "reason", (uint32_t)reason); lkx(&l, "menu", cf61_pack(now));
      lkx(&l, "running", cf61_pack(S->v61_cf.cur)); lkv(&l, "on", S->on); lkv(&l, "clip", S->rb.recording); lflush(&l); }
}
#else
void rl_cfg(int reason) { log1("cfg_applies_at_next_on", (uint32_t)reason); }
#endif
