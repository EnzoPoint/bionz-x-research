/* RawLive core: pure logic shared by the mod (Linux side) and the host tests. No syscall, no
 * camera address. PROTOTYPE (06/12/2026), never run on a camera.
 *   - RLF1 file header (rl_hdr_build / rl_hdr_check)
 *   - zone list of one file: header zone (header + zero padding to the card cluster) + up to 6 frames
 *   - which FILLED ring slots go into the next file
 */
#ifndef RL_CORE_H
#define RL_CORE_H
#include <stdint.h>

#define RL_HDR_PAGE      4096u
#define RL_MAX_ZONES     7u      /* 8 zones only with a cluster-multiple total; 7 keeps R2's margin */
#define RL_MAX_FPF       6u      /* 7 zones - 1 header zone */
#define RL_MAX_TABLE     64u
#define RL_MAGIC         0x31464c52u   /* "RLF1" */
#define RL_VERSION       1u
#define RL_EXT_MAGIC     0x31584c52u   /* "RLX1": v4 extension at byte 3072, absent in older files */
#define RL_MAX_MISS      200u

#define RL_F_STOP_ERR    0x0004u /* the clip stopped on a write error */
#define RL_F_LAST        0x0008u /* last file of the clip */
#define RL_F_EMU         0x4000u /* written in the emulator */
#define RL_F_SIMULATED   0x8000u /* made on the Mac (tests) */

typedef struct { uint32_t phys, size; } rl_zone;

typedef struct {
    uint32_t seq, lost_before;
    uint64_t t_us;
    uint32_t offset, bytes, slot;
    uint32_t flags;              /* RL_SF_* (rl_shared.h), entry + 28 */
    uint32_t a390, chg;          /* AIF +0x390 when taken ; head words changed << 16 | last-line words changed */
} rl_entry;

typedef struct {
    uint32_t data_off;           /* header zone bytes = offset of frame 0 */
    uint32_t clip_id, file_index, n_frames, flags;
    uint32_t width_px, line_bytes, lines, frame_bytes;
    uint32_t compression, cfa, black, white, bits;
    uint32_t curve[4];
    uint32_t fps_num, fps_den, sensor_mode;
    uint32_t lost_ring, lost_busy, lost_nodone;
    uint32_t align_bytes, step, rate_mhz, skipped;
    uint64_t t0_us;
    rl_entry fr[RL_MAX_TABLE];
    /* v4 extension (RLX1): true cadence and index of the frames not taken */
    uint32_t ext;                /* 1 present */
    uint32_t cad_mhz;            /* views per second x 1000: id4 rate x views started / id4 counted */
    uint32_t wall_mhz;           /* views started per second x 1000 over the wall clock since arming */
    uint32_t frames_armed, frames_done, miss_prep, prep_poll, prep_late;
    uint32_t miss_total;         /* frames missing before the views of this file (all of them) */
    uint32_t lines_ok;           /* useful lines in every view of this file (lines, or lines - 1 if a last line stayed sentinel) */
    uint32_t n_miss;             /* how many of them are listed in miss[] (first RL_MAX_MISS) */
    uint32_t miss[RL_MAX_MISS];  /* id4 numbers (seq) with no view, step 1 only */
} rl_hdr;

/* 64-bit division without __aeabi_uldivmod (no runtime helper in a mod, no hardware divide). */
uint64_t rl_udiv64(uint64_t n, uint64_t d);

uint32_t rl_crc32(const uint8_t *p, uint32_t n);
void     rl_hdr_build(const rl_hdr *h, uint8_t *out);     /* RL_HDR_PAGE bytes */
int      rl_hdr_check(const uint8_t *in, rl_hdr *h);      /* 0 ok, < 0 bad */

/* Header zone size so that the whole file is a multiple of align (power of two, >= 512):
 * Fsys_WriteDirectFile fails (0x80010003, empty file, lost clusters) otherwise (V22). */
uint32_t rl_hdr_zone(uint32_t n_frames, uint32_t frame_bytes, uint32_t align);

/* Up to max FILLED slots, lowest seq first. Returns how many; idx[] in seq order. */
uint32_t rl_pick(const volatile uint32_t *state, const volatile uint32_t *seq, uint32_t nslots,
                 uint32_t filled_value, uint32_t max, uint32_t *idx);

/* Zones of one file: z[0] = header zone, then one zone per frame. Returns the zone count, 0 if bad. */
uint32_t rl_zones(uint32_t hdr_pa, uint32_t hdr_zone, const uint32_t *slot_pa, const uint32_t *idx,
                  uint32_t n, uint32_t frame_bytes, rl_zone *z);

#endif
