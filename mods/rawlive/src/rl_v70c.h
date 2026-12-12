/* rl_v70c.h : V70 "carte" (study video-raw/rawlive/ETUDE-DEBIT-CARTE-2.md), read-only diagnostics, no behaviour change.
 *
 * 1. Fsys_GetDriveInfo('A', out) once at ON: what Sony's IFSYS getdriveinfo prints (libInfraFsys 8.2.5.7, 0x1583c):
 *    +0x00 u16 status, +0x02 u16 type, +0x04 u32 blockSize (AU), +0x08 u16 speedClass, +0x0a..+0x21 id (24 bytes),
 *    +0x24 u32 transferRate, +0x28 u16 filesystemType. Fsys_GetDriveInfo (0x17e1c) zeroes 56 bytes of out first;
 *    the caller gives 256 bytes. No file, no write: a query of the drive table (the maintainer's camera answered it, E0234).
 * 2. Per-clip card statistics from the "file" lines' numbers: best per-file rate (proves the bus is faster than SDR50 if
 *    any file goes over 48 MB/s: SDR50 runs at 96 MHz on 4 lines, 48 MB/s raw, mmc_drv.ko clk_info_tbl), files over
 *    48 MB/s, fast-file sums for an average rate, bytes written since ON at each slow write (stall period).
 * Pure functions, host-tested by tests/test_v70c.c. Integer math, unsigned 64-bit division only through V70C_UDIV64. */
#ifndef RL_V70C_H
#define RL_V70C_H
#include <stdint.h>

#ifndef V70C_UDIV64
#define V70C_UDIV64(a, b) ((a) / (b))
#endif

#define V70C_DRV_BYTES   256u
#define V70C_SLOW_MS     600u          /* same threshold as V65_SLOW_WRITE_MS */
#define V70C_SDR50_KBPS  48000u        /* 96 MHz x 4 bits / 8 = 48 000 kB/s raw */

typedef struct {
    uint32_t status, type, block, speed, rate, fs;
    uint8_t id[24];
} v70c_drive;

static inline uint32_t v70c_le16(const uint8_t *p) { return (uint32_t)p[0] | ((uint32_t)p[1] << 8); }
static inline uint32_t v70c_le32(const uint8_t *p) { return v70c_le16(p) | (v70c_le16(p + 2) << 16); }

static inline void v70c_drive_parse(const uint8_t *b, v70c_drive *d) {
    uint32_t i;
    d->status = v70c_le16(b + 0x00); d->type = v70c_le16(b + 0x02); d->block = v70c_le32(b + 0x04);
    d->speed = v70c_le16(b + 0x08); d->rate = v70c_le32(b + 0x24); d->fs = v70c_le16(b + 0x28);
    for (i = 0; i < 24u; i++) d->id[i] = b[0x0a + i];
}

typedef struct {
    uint32_t files, fast, slow, over_sdr50, best_kBps, best_size, best_ms;
    uint64_t fast_bytes, fast_ms;
    uint64_t on_bytes;                 /* since ON, never reset at clip start */
    uint32_t last_slow_mb_on;          /* MiB since ON at the last slow write */
} v70c_stats;

static inline void v70c_clip_reset(v70c_stats *s) {
    uint64_t keep = s->on_bytes;
    uint32_t ls = s->last_slow_mb_on;
    s->files = s->fast = s->slow = s->over_sdr50 = s->best_kBps = s->best_size = s->best_ms = 0;
    s->fast_bytes = s->fast_ms = 0;
    s->on_bytes = keep; s->last_slow_mb_on = ls;
}

/* One file written (rc 0 only). Returns 1 for a slow write. A rate is counted only from 20 ms on (timer resolution). */
static inline int v70c_note(v70c_stats *s, uint32_t size, uint32_t ms) {
    s->files++;
    s->on_bytes += size;
    if (ms >= V70C_SLOW_MS) { s->slow++; s->last_slow_mb_on = (uint32_t)(s->on_bytes >> 20); return 1; }
    s->fast++; s->fast_bytes += size; s->fast_ms += ms;
    if (ms >= 20u) {
        uint32_t k = (uint32_t)V70C_UDIV64((uint64_t)size, (uint64_t)ms);   /* bytes per ms = kB/s */
        if (k > s->best_kBps) { s->best_kBps = k; s->best_size = size; s->best_ms = ms; }
        if (k > V70C_SDR50_KBPS) s->over_sdr50++;
    }
    return 0;
}

static inline uint32_t v70c_avg_kBps(const v70c_stats *s) {
    return s->fast_ms ? (uint32_t)V70C_UDIV64(s->fast_bytes, s->fast_ms) : 0u;
}

#endif
