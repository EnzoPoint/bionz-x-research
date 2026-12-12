/* rl_son.h -- RawLive sound module (Linux side, worker thread). STANDALONE, NOT YET INTEGRATED, NEVER RUN ON A
 * CAMERA (06/12/2026). Design and integration plan: video-raw/audio/rl-son/NOTE-RL-SON.md.
 *
 * During a RawLive clip, copies the bytes Sony's AudioIp DMA channel writes into its ring (48 kHz, 16-bit stereo
 * expected, 192000 B/s, ring about 5.76 s) and stores them in the clip folder, with a sync table that ties
 * Sony's ring position to the worker's clock (the same now_us() as the RLF frames' t_us).
 *
 * Camera rules carried by this module (photo/CLAUDE.md, decisions of 06/12 on sound):
 *   - AudioIp registers read only at +0x00 (ring address), +0x04 (size), +0x14 (write position) of ONE channel;
 *     never +0x1C nor +0x3C (no code path builds those offsets: see rls_reg_runs and the host test).
 *   - ring bytes read only inside [base, base + size), base and size validated once at clip start
 *     (uncached reserved zone 0x14000000..0x40000000, size 4 KiB..4 MiB, multiple of 512), one /dev/mem page at
 *     a time (the read callback maps one page, O_SYNC, under the SIGBUS guard, like RawLive's devmem_map).
 *   - no write to any register nor to av-cam memory: the module only reads, then writes card files.
 *   - first read fault: sound stops for the rest of the clip (frames go on), flag in the sidecar.
 *
 * Pure logic (rls_ring_ok .. rls_side_build) has no syscall and no camera address: host tests in test_rl_son.c.
 * No libc, no 64-bit division helper, no VFP: same build constraints as the mods.
 */
#ifndef RL_SON_H
#define RL_SON_H
#include <stdint.h>

#define RLS_AUDIO_BASE     0xf3421000u   /* AudioIp channel 0 ; channel c at + c x 0x400 */
#define RLS_CH_STEP        0x400u
#define RLS_REG_ADDR       0x00u
#define RLS_REG_SIZE       0x04u
#define RLS_REG_WP         0x14u
#define RLS_ZONE_LO        0x14000000u   /* uncached reserved zone Linux already reads by /dev/mem (V1:24) */
#define RLS_ZONE_HI        0x40000000u
#define RLS_SIZE_MIN       0x1000u
#define RLS_SIZE_MAX       0x400000u
#define RLS_PAGE           4096u

#define RLS_LAG_BYTES      8192u         /* never copy the last 8 KiB behind Sony's pointer (~43 ms at 192000 B/s) */
#define RLS_TICK_US        150000u       /* copy period inside rls_tick (callers may call more often: no-op) */
#define RLS_SYNC_EVERY_US  1000000u      /* one sync entry per second, plus every discontinuity */
#ifndef RLS_MAX_SYNC
#define RLS_MAX_SYNC       2048u
#endif
/* past RLS_MAX_SYNC entries the table halves its density (see rls_sync_add) */
#define RLS_STAGE_BYTES    (64u * 1024u) /* copy mode: staging buffer flushed with one Fsys_Write */
#define RLS_MOVE_US        400000u       /* the write position must move within 400 ms of the start */
#define RLS_LOST_LOCK_US   20000000u     /* > 20 s between two position reads: sound stops (wraps counted by time below) */
#define RLS_RATE_MIN       100000u       /* plausible byte rates: 48 kHz stereo 16-bit = 192000, 32-bit = 384000 */
#define RLS_RATE_MAX       800000u

/* wp_bias: bytes to add to the decoded write position to get the END (exclusive) of the written data.
 * Emulator (cxd90045_audio.c) and av-cam's own reply (0x63d6440c: position + 3 = last byte) say +0x14 is the
 * address of the last word written: bias 4. To be confirmed by SONDE-SON on the camera. */
#define RLS_WP_BIAS_LAST_WORD 4u

enum { RLS_MODE_COPY = 0, RLS_MODE_WDF = 1 };

/* Sidecar flags */
#define RLS_F_FAULT        0x0001u  /* a guarded read faulted: sound stopped there */
#define RLS_F_NOT_MOVING   0x0002u  /* write position did not move at the start: no sound in this clip */
#define RLS_F_BAD_RING     0x0004u  /* ring address/size refused at the start */
#define RLS_F_OVERRUN      0x0008u  /* the worker fell more than one ring behind: bytes lost (see gap entries) */
#define RLS_F_LOST_LOCK    0x0010u  /* too long between two reads: sound stopped */
#define RLS_F_CARD_ERR     0x0020u  /* a card write failed: sound stopped (frames are the worker's business) */
#define RLS_F_RATE_ODD     0x0040u  /* measured byte rate outside 100000..800000 B/s: sound stopped */
#define RLS_F_WP_OUTSIDE   0x0080u  /* a write position outside the ring: sound stopped */
#define RLS_F_TAIL_DROPPED 0x0100u  /* WDF mode: the last partial cluster was not written */
#define RLS_F_CH2_ODD      0x0200u  /* the second channel was not behind the first by less than half a ring: not used */
#ifdef RL_V68
#define RLS_F_RELOCK       0x0400u  /* v6.8: Sony's progress counted by time (no measured rate yet, or > RLS_RELOCK_US without a
                                     * ring read) ; sound went on (gap entries if bytes were lost). V68 never sets RLS_F_LOST_LOCK */
#define RLS_F_FIFO_FULL    0x0800u  /* v6.8: the RAM FIFO was full (card stalled longer than FIFO + ring): bytes left in the ring */
#define RLS_RATE_NOMINAL   192000u  /* 48 kHz stereo 16-bit (SONDE-SON 06/12: 190208 ; camera clips 19 to 21: 192014..192067) */
#define RLS_RELOCK_US      4500000u /* > 4.5 s between two ring reads: flagged RLS_F_RELOCK (ring 5.76 s minus the lag) */
#define RLS_RD_BUSY        2        /* rd_run: page not mapped (lock busy), no fault: retried at the next tick */
#endif
#define RLS_F_EMU          0x4000u
#define RLS_F_SIMULATED    0x8000u

/* Sync entry flags */
#define RLS_SE_START       0x1u
#define RLS_SE_GAP         0x2u     /* pcm_off continues, but sony_abs jumped: bytes between were not stored */
#define RLS_SE_END         0x4u

typedef struct { uint32_t phys, size; } rls_zone;    /* same layout as rl_zone (Fsys_WriteDirectFile) */

typedef struct {
    uint64_t t_us;       /* worker clock when the write position was read (midpoint of the read) */
    uint64_t sony_abs;   /* bytes Sony had written since the clip's reference point (wraps counted) */
    uint32_t pcm_off;    /* bytes we had stored when Sony was at sony_abs - (sony_abs - copied end) ; see NOTE */
    uint32_t flags;      /* RLS_SE_* */
    uint32_t ch0_wp;     /* raw +0x14 of the channel followed (channel 0) at this read */
    uint32_t ch1_wp;     /* raw +0x14 of the second channel on the same ring (channel 1), 0 if not read */
} rls_sync;              /* 32 bytes in the sidecar */

/* Callbacks given by the RawLive worker. All run in the worker thread. */
typedef struct {
    void *ctx;
    /* Guarded read of n words starting at physical address pa ; pa..pa + 4n - 1 never crosses a page (the module
     * splits). 0 ok, nonzero = refused or SIGBUS caught. */
    int (*rd_run)(void *ctx, uint32_t pa, uint32_t n, uint32_t *out);
    uint64_t (*now_us)(void *ctx);
    /* Card, buffered path (Fsys_Open mode 6 / Fsys_Write / Fsys_Flush + Fsys_Close). write returns bytes written. */
    int (*f_open)(void *ctx, const char *path, uint32_t *h);
    int (*f_write)(void *ctx, uint32_t h, const void *buf, uint32_t n);
    int (*f_close)(void *ctx, uint32_t h);
    /* Card, zero-copy path (Fsys_WriteDirectFile + its open/flush/close), NULL if not offered. 0 ok. */
    int (*f_wdf)(void *ctx, const char *path, uint32_t size, const rls_zone *z, uint32_t nz);
} rls_ops;

typedef struct {
    /* configuration (rls_start) */
    uint32_t ch, mode, wp_bias, align, flags_cfg;
    uint32_t ch2nd;                    /* second channel on the same ring (A6400: channel 1, 0x3C00 behind), 0xffffffff none */
    uint32_t wp0_raw, wp1_raw;         /* last raw positions read */
    uint32_t behind2_max;              /* largest distance seen between the two channels */
    char dir[24];                      /* "A:/RAWLIVE/Cnnnn" */
    char path[40];
    /* ring */
    uint32_t base, size;
    /* positions, as ring offsets of END of written data, and absolute counters */
    uint32_t last_end;                 /* Sony's end at the last read */
    uint64_t sony_abs;                 /* Sony's bytes since the reference (the first read) */
    uint64_t copied_abs;               /* how far (in Sony bytes) we have stored or skipped */
    uint32_t pcm_bytes;                /* bytes stored in the clip's audio stream */
    uint64_t lost_bytes;
    uint64_t t_start, t_last_read, t_last_tick, t_last_sync;
    uint32_t moved, active, flags, fh, fh_open, chunks, card_writes, reads;
    uint32_t rate_Bps;                 /* measured over the clip so far */
    /* sync table */
    uint32_t n_sync, sync_stride, sync_skip;
    rls_sync sync[RLS_MAX_SYNC];
#ifdef RL_V68
    /* v6.8 RAM FIFO between the sound thread (producer: copy_out) and the worker (consumer: rls_drain). Set by rls_fifo_set,
     * kept by rls_start. f_head is written by the producer only, f_tail and card_err by the consumer only (release / acquire). */
    uint8_t *fifo;                     /* 0 = V67 inline staging (no thread) */
    uint32_t fifo_cap;                 /* multiple of 4 */
    uint32_t f_wr, f_rd;               /* offsets in the FIFO: f_wr producer, f_rd consumer */
    volatile uint32_t f_head, f_tail;  /* free-running byte counts */
    volatile uint32_t card_err;        /* consumer: a card write failed */
    uint32_t fifo_peak, fifo_full_n, busy_reads, relocks, drain_writes, rd_gap_max_us;
#endif
    /* copy staging */
    uint32_t stage_n;
    uint32_t stage[RLS_STAGE_BYTES / 4u];
} rls_state;

/* ---- pure logic ---------------------------------------------------------------------------------- */
int      rls_ring_ok(uint32_t base, uint32_t size);
/* Write position register -> ring offset of the END of the written data, or 0xffffffff if outside the ring.
 * Accepts an address inside the ring or an offset smaller than the size (the probe's rule). */
uint32_t rls_wp_end(uint32_t base, uint32_t size, uint32_t wp, uint32_t bias);
/* Bytes Sony wrote from end a to end b (both ring offsets), modulo the ring. */
uint32_t rls_fwd(uint32_t size, uint32_t a, uint32_t b);
/* Split [off, off + len) of the ring into at most 2 contiguous runs (wrap). Returns the run count. */
uint32_t rls_split(uint32_t size, uint32_t off, uint32_t len, uint32_t run_off[2], uint32_t run_len[2]);
/* Bytes from ring offset off to the next page boundary or ring end, at most len. */
uint32_t rls_page_run(uint32_t base, uint32_t size, uint32_t off, uint32_t len);
/* Register runs read for channel ch: (pa, nwords) pairs, 2 runs: {+0x00, 2} and {+0x14, 1}. Returns 2. */
uint32_t rls_reg_runs(uint32_t ch, uint32_t pa[2], uint32_t nw[2]);
/* WDF mode: zones for [off, off + len) of the ring, len a multiple of 512 and off 512-aligned. 0 if refused. */
uint32_t rls_wdf_zones(uint32_t base, uint32_t size, uint32_t off, uint32_t len, rls_zone z[2]);
/* Sync table append with density halving when full. */
void     rls_sync_add(rls_state *s, uint64_t t_us, uint64_t sony_abs, uint32_t pcm_off, uint32_t flags);
/* Sidecar AUDIO.RLA image; returns its byte count (<= cap), 0 if cap is too small. */
uint32_t rls_side_bytes(const rls_state *s);
uint32_t rls_side_build(const rls_state *s, uint8_t *out, uint32_t cap);
uint64_t rls_udiv64(uint64_t n, uint64_t d);

/* ---- with callbacks ------------------------------------------------------------------------------ */
/* Clip start: reads the 3 registers once, validates, opens the audio file. 0 = sound armed, < 0 = sound off
 * for this clip (the reason is in s->flags ; the clip itself goes on). */
int rls_start(rls_state *s, const rls_ops *o, const char *clip_dir, uint32_t ch, uint32_t mode, uint32_t align,
              uint32_t wp_bias, uint32_t flags_cfg, uint32_t want_base, uint32_t want_size, uint32_t ch2nd);
/* ch2nd: a second channel on the same ring whose position is read at every step too (+0x14 only) ; the copy
 * stops behind BOTH positions (A6400: channel 1 trails channel 0 by 0x3C00 bytes, either may be the real writer).
 * 0xffffffff = none. want_base / want_size: the ring SONDE-SON confirmed (0x3e842400 / 0x10e000 on the A6400, 06/12) ; another
 * value refuses the sound for this clip (RLS_F_BAD_RING). 0 = any ring that passes rls_ring_ok. */
/* Call from the worker loop (every turn is fine: works only every RLS_TICK_US). Returns 0, or < 0 once sound has
 * stopped for this clip (never fatal for the clip). */
int rls_tick(rls_state *s, const rls_ops *o);
/* Clip end: last copy, closes the audio file, writes AUDIO.RLA. 0 ok. */
int rls_stop(rls_state *s, const rls_ops *o);
#ifdef RL_V68
/* v6.8: give the state a RAM FIFO (before rls_start ; kept across clips). Copy then goes to the FIFO, never to the card. */
void rls_fifo_set(rls_state *s, uint8_t *fifo, uint32_t cap);
/* Sound side (the thread that owns the ring cursor): the last read and copy of a clip, then active = 0. */
void rls_final(rls_state *s, const rls_ops *o);
/* Card side (worker): write what the FIFO holds to AUDIO.PCM, at most max bytes. Returns bytes written, < 0 on a card error. */
int rls_drain(rls_state *s, const rls_ops *o, uint32_t max);
#ifdef RL_V71A
/* v7.1: cap the pcm_bytes of an AUDIO.RLA image to what AUDIO.PCM holds (CRC recomputed). Returns n. */
uint32_t rls_side_clamp(uint8_t *out, uint32_t n, uint32_t pcm_max);
#endif
/* FIFO mode: rls_stop never reads the ring (rls_final did, on the sound side) ; it drains the FIFO, closes, writes AUDIO.RLA. */
#endif

/* Sidecar layout (little-endian), AUDIO.RLA:
 *   0 magic "RLA1"   4 version 1    8 header bytes (64)   12 flags      16 channel   20 ring base   24 ring size
 *  28 rate_Bps measured   32 sample_rate guess (48000)   36 channels guess (2)   40 bits guess (16)
 *  44 pcm_bytes    48 lost_bytes (low 32)   52 n_sync   56 mode | wp_bias << 8 | chunks << 16
 *  60 CRC-32 of bytes 0..59 and of every entry
 *  64 + 32 i : rls_sync { t_us u64, sony_abs u64, pcm_off u32, flags u32, ch0_wp u32, ch1_wp u32 }
 * Audio data: COPY mode = AUDIO.PCM ; WDF mode = A0000000.PCM, A0000001.PCM ... concatenated in order. */
#define RLS_MAGIC   0x31414c52u   /* "RLA1" */
#define RLS_VERSION 1u
#define RLS_HDR     64u
#define RLS_ENTRY   32u

#endif
