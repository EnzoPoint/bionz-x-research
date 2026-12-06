/* RawLive host tests (clang, ASan/UBSan): RLF1 header, zones and padding to the card cluster, view choice,
 * and the av-cam stub run on simulated registers (arming, end of W0, ring full, disarming). No camera. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "rl_core.h"
#include "rl_shared.h"

volatile uint32_t rl_fake_io[0x12000 / 4];
static int fails;
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); fails++; } } while (0)
#define IO(off) rl_fake_io[(off) >> 2]

static void test_header(void) {
    rl_hdr h, g; uint8_t b[RL_HDR_PAGE];
    memset(&h, 0, sizeof h);
    h.data_off = rl_hdr_zone(6, 1984u * 1120u, 256u << 10); h.clip_id = 3; h.file_index = 7; h.n_frames = 6;
    h.width_px = 1984; h.line_bytes = 1984; h.lines = 1120; h.frame_bytes = 1984u * 1120u; h.compression = 32767;
    h.black = 512; h.white = 16383; h.bits = 11; h.curve[2] = 0x1C200FA0u; h.fps_num = 24000; h.fps_den = 1001;
    h.align_bytes = 256u << 10; h.t0_us = 0x123456789ull;
    for (int i = 0; i < 6; i++) { h.fr[i].seq = 10 + i * 2; h.fr[i].t_us = 1000u * i; h.fr[i].offset = h.data_off + i * h.frame_bytes; h.fr[i].bytes = h.frame_bytes; h.fr[i].slot = i; }
    rl_hdr_build(&h, b);
    CHECK(rl_hdr_check(b, &g) == 0);
    CHECK(g.n_frames == 6 && g.fr[5].seq == 20 && g.t0_us == 0x123456789ull && g.curve[2] == 0x1C200FA0u);
    b[200] ^= 1; CHECK(rl_hdr_check(b, &g) == -3);
}

static void test_zone(void) {
    uint32_t fb = 1984u * 1120u, al[3] = { 256u << 10, 128u << 10, 32u << 10 };
    CHECK(fb % 512u == 0);
    for (int a = 0; a < 3; a++)
        for (uint32_t n = 1; n <= 6; n++) {
            uint32_t hz = rl_hdr_zone(n, fb, al[a]);
            CHECK((hz + n * fb) % al[a] == 0); CHECK(hz >= RL_HDR_PAGE && hz < RL_HDR_PAGE + al[a]); CHECK(hz % 512u == 0);
        }
    {
        uint32_t pa[4] = { 0x96000000u, 0x9621f000u, 0x9643e000u, 0x9665d000u }, idx[3] = { 2, 0, 3 };
        rl_zone z[RL_MAX_ZONES];
        CHECK(rl_zones(0x97000000u, 0x41000u, pa, idx, 3, fb, z) == 4);
        CHECK(z[0].size == 0x41000u && z[1].phys == 0x9643e000u && z[3].phys == 0x9665d000u);
        CHECK(rl_zones(0x97000000u, 0x41000u, pa, idx, 7, fb, z) == 0);
    }
    printf("cluster 32K, 6 views: file %u bytes; 256K: %u\n", rl_hdr_zone(6, fb, 32u << 10) + 6 * fb, rl_hdr_zone(6, fb, 256u << 10) + 6 * fb);
}

static void test_pick(void) {
    uint32_t st[8] = { 2, 0, 2, 2, 1, 2, 3, 2 }, sq[8] = { 50, 0, 12, 40, 0, 13, 0, 11 }, idx[6];
    uint32_t n = rl_pick(st, sq, 8, 2, 3, idx);
    CHECK(n == 3 && idx[0] == 7 && idx[1] == 2 && idx[2] == 5);
    CHECK(rl_pick(st, sq, 8, 2, 6, idx) == 5);
    CHECK(rl_udiv64(10000000000ull, 7) == 1428571428ull);
}

static void frame_end(void) { IO(0x2000 + 0x380) = 2; IO(0x2000) |= 0x1000; }   /* W0 finished */

/* fresh block, registers at their live-view values (real-camera probe: +0x008 bit 3 on) */
static void setup(rl_shared *sh, uint32_t type) {
    memset(sh, 0, sizeof *sh);
    memset((void *)rl_fake_io, 0, sizeof rl_fake_io);
    IO(0x008) = 0x7FCD; IO(0x11C) = 0x40; IO(0x17C) = 0x40; IO(0x10404) = 1; IO(0x10414) = 0x9C3F; IO(0x1000C) = 7;
    IO(0x11204) = 0x11111111u; IO(0x2000 + 0x3A0) = 0x12340000u; IO(0x2000 + 0x3B8) = 0x55u;
    sh->magic = RL_SH_MAGIC; sh->target_id = 4; sh->raw_type = type;
    sh->line_bytes = type == RL_TYPE_RAW16 ? 4032 : 2016; sh->lines = 1134;
    sh->rdc_blocks = sh->line_bytes * 1134 / 32 - 1; sh->nslots = 4; sh->step = 2; sh->busy_trip = 2; sh->stop_w1_path = 1;
    for (int i = 0; i < 4; i++) sh->slot_pa[i] = 0x0A000000u + i * 0x460000u;
    sh->ring_lo = 0x0A000000u; sh->ring_hi = 0x0C000000u;
    sh->cur_slot = 0xffffffffu;
}

static void test_v3(void) {
    static rl_shared sh;
    /* type 0, two phases: prepare (W0 opened, not started), start at the next target start */
    setup(&sh, RL_TYPE_RAW16);
    CHECK(rl_frame(4, &sh) == 0);                     /* not armed */
    sh.arm = 1;
    CHECK(rl_frame(5, &sh) == 0);
    CHECK(rl_frame(4, &sh) == 1);                     /* frame N: prepare */
    CHECK(sh.phase == RL_PH_PREPARED && sh.frames_armed == 0 && sh.frames_prepared == 1);
    CHECK(IO(0x2000 + 0x380) == 2 && IO(0x2000 + 0x3A0) == 0x0A000000u && IO(0x2000 + 0x3A4) == 4032);
    CHECK(IO(0x2000 + 0x3AC) == 1133 && IO(0x2000 + 0x3B8) == 0 && IO(0x2000 + 0x3DC) == 0);
    CHECK(IO(0x1000C) == 0 && IO(0x10404) == 1 && IO(0x11C) == 0x38 && IO(0x10414) == 0x9C3F);   /* RDC bypassed */
    CHECK(IO(0x11204) == 0x046E07D8u && IO(0x100) == 0x1D4 && IO(0x1C0) == 0x68B4 && IO(0x1D4) == 0x303);
    CHECK(IO(0x004) == 0x10 || IO(0x004) == 0);       /* W1 path off was asked before the W0 path */
    CHECK(rl_frame(4, &sh) == 1);                     /* frame N+1: start only */
    CHECK(IO(0x2000 + 0x380) == 3 && sh.phase == RL_PH_STARTED && sh.frames_armed == 1);
    frame_end();
    CHECK(rl_frame(4, &sh) == 1);                     /* end seen, slot 0 FILLED, next prepare on slot 1 */
    CHECK(sh.slot_state[0] == RL_SLOT_FILLED && sh.frames_done == 1 && sh.phase == RL_PH_PREPARED);
    CHECK(IO(0x2000 + 0x3A0) == 0x0A460000u && IO(0x2000 + 0x380) == 2);
    /* disarm while prepared: slot given back without a lost count, every register back */
    sh.arm = 0;
    CHECK(rl_frame(4, &sh) == 0 && sh.state == RL_ST_CLEANED && sh.lost_nodone == 0 && sh.slot_state[1] == RL_SLOT_FREE);
    CHECK(IO(0x1000C) == 7 && IO(0x11C) == 0x40 && IO(0x11204) == 0x11111111u && IO(0x2000 + 0x3A0) == 0x12340000u);
    CHECK(IO(0x2000 + 0x3B8) == 0x55u && IO(0x2000 + 0x380) == 0);
    CHECK(rl_frame(4, &sh) == 0);

    /* type 2: RDC armed in the prepare frame */
    setup(&sh, RL_TYPE_CRAW2); sh.arm = 1;
    CHECK(rl_frame(4, &sh) == 1 && IO(0x1000C) == 1 && IO(0x10414) == 0x11711u && IO(0x11C) == 0x30 && IO(0x2000 + 0x3A4) == 2016);
    CHECK(rl_frame(4, &sh) == 1 && IO(0x2000 + 0x380) == 3);

    /* start refused when W0 was re-aimed between prepare and start */
    setup(&sh, RL_TYPE_RAW16); sh.arm = 1;
    rl_frame(4, &sh); IO(0x2000 + 0x3A0) = 0xdead0000u;
    CHECK(rl_frame(4, &sh) == 1 && sh.start_refused == 1 && IO(0x2000 + 0x380) == 2 && sh.slot_state[0] == RL_SLOT_FREE);

    /* busy: +0x384 bit 31 alone, then busy guard */
    setup(&sh, RL_TYPE_RAW16); sh.arm = 1;
    rl_frame(4, &sh); rl_frame(4, &sh);
    IO(0x2000 + 0x380) = 2; IO(0x2000 + 0x384) = 0x80000000u;
    CHECK(rl_frame(4, &sh) == 1 && sh.lost_busy == 1);
    /* V46 stop that fails: nothing written back */
    sh.arm = 0; IO(0x2000 + 0x3A0) = 0xdead0000u;
    for (int k = 0; k < 5; k++) CHECK(rl_frame(4, &sh) == 1);
    CHECK(rl_frame(4, &sh) == 0 && sh.w0_stuck == 1 && IO(0x2000 + 0x3A0) == 0xdead0000u && IO(0x1000C) == 0);

    /* first armed frame with W0 not at rest; bounds; step 1 refused */
    setup(&sh, RL_TYPE_RAW16); sh.arm = 1; IO(0x2000 + 0x384) = 0x80000000u;
    CHECK(rl_frame(4, &sh) == 0 && rl_frame(4, &sh) == 0 && sh.guard_trip == RL_TRIP_FIRST_BUSY);
    setup(&sh, RL_TYPE_RAW16); sh.arm = 1; sh.slot_pa[3] = 0x0BFFF000u;
    CHECK(rl_frame(4, &sh) == 0 && sh.guard_trip == RL_TRIP_BOUNDS && IO(0x2000 + 0x380) == 0);
    setup(&sh, RL_TYPE_RAW16); sh.arm = 1; sh.step = 1;
    CHECK(rl_frame(4, &sh) == 0 && sh.guard_trip == RL_TRIP_BOUNDS);
    setup(&sh, RL_TYPE_CRAW2); sh.arm = 1; sh.line_bytes = 4032; sh.rdc_blocks = 4032 * 1134 / 32 - 1;
    CHECK(rl_frame(4, &sh) == 0 && sh.guard_trip == RL_TRIP_BOUNDS);

    /* stage 2: one view, then disarm alone, slot FILLED */
    setup(&sh, RL_TYPE_RAW16); sh.arm = 1; sh.max_armed = 1;
    rl_frame(4, &sh); CHECK(rl_frame(4, &sh) == 1 && sh.frames_armed == 1);
    frame_end();
    CHECK(rl_frame(4, &sh) == 0 && sh.guard_trip == RL_TRIP_MAXARMED && sh.state == RL_ST_CLEANED && sh.slot_state[0] == RL_SLOT_FILLED);

    /* heartbeat lost */
    setup(&sh, RL_TYPE_RAW16); sh.arm = 1; sh.hb_limit = 3; sh.hb = 7;
    for (int f = 0; f < 3; f++) { rl_frame(4, &sh); if (IO(0x2000 + 0x380) == 3) frame_end(); }
    CHECK(sh.guard_trip == 0);
    rl_frame(4, &sh);
    CHECK(sh.guard_trip == RL_TRIP_HEARTBEAT);

    /* divider 4: prepare at d = 3, start at d = 0, only these frames taken */
    setup(&sh, RL_TYPE_RAW16); sh.arm = 1; sh.step = 4;
    for (int f = 0; f < 12; f++) {
        rl_frame(4, &sh); if (IO(0x2000 + 0x380) == 3) frame_end();
        for (int i = 0; i < 4; i++) if (sh.slot_state[i] == RL_SLOT_FILLED) sh.slot_state[i] = RL_SLOT_FREE;
    }
    CHECK(sh.frames_armed == 3 && sh.frames_prepared == 3 && sh.seq == 12);
    printf("v3: two phases, type 0 and 2, start refused, busy, V46 stop, bounds, one view, heartbeat, divider: %u taken\n", sh.frames_armed);
}


/* v4: pipeline on two staggered frames, step 1 */
static void free_filled(rl_shared *sh) { for (int i = 0; i < 4; i++) if (sh->slot_state[i] == RL_SLOT_FILLED) sh->slot_state[i] = RL_SLOT_FREE; }

static void test_v4(void) {
    static rl_shared sh;
    uint32_t a;
    setup(&sh, RL_TYPE_CRAW2); sh.pipeline = 1; sh.step = 1; sh.arm = 1;
    CHECK(rl_frame(4, &sh) == 1 && sh.phase == RL_PH_PREPARED && sh.frames_armed == 0);   /* arming id4: prepare */
    for (int f = 0; f < 48; f++) {
        CHECK(rl_frame(4, &sh) == 1);                 /* every id4 starts a view */
        CHECK(IO(0x2000 + 0x380) == 3 && sh.phase == RL_PH_STARTED);
        a = IO(0x2000 + 0x3A0);
        CHECK(rl_frame(1, &sh) == 0 && rl_frame(5, &sh) == 0);   /* same moment: W0 busy, nothing touched */
        CHECK(IO(0x2000 + 0x3A0) == a && sh.phase == RL_PH_STARTED);
        IO(0x2000 + 0x384) = 0x80000000u; IO(0x2000 + 0x380) = 2; IO(0x2000) |= 0x1000;   /* end flag, still running */
        CHECK(rl_frame(2, &sh) == 0 && IO(0x2000 + 0x3A0) == a && sh.phase == RL_PH_STARTED);
        IO(0x2000 + 0x384) = 0;                       /* transfer over */
        CHECK(rl_frame(2, &sh) == 0 && sh.phase == RL_PH_PREPARED && IO(0x2000 + 0x380) == 2);
        CHECK(IO(0x2000 + 0x3A0) != a);               /* next slot of the ring */
        CHECK(rl_frame(3, &sh) == 0 && sh.prep_poll == (uint32_t)f + 1u);   /* already prepared: no double */
        free_filled(&sh);
    }
    CHECK(sh.frames_armed == 48 && sh.frames_done == 48 && sh.miss_prep == 0 && sh.lost_ring == 0 && sh.lost_busy == 0);
    CHECK(sh.seq == 49 && sh.skipped == 1);           /* the arming start only */
    sh.arm = 0; CHECK(rl_frame(4, &sh) == 0 && sh.state == RL_ST_CLEANED && IO(0x1000C) == 7 && IO(0x2000 + 0x3A0) == 0x12340000u);
    printf("v4: 48 id4 hooks -> %u views, %u missed\n", sh.frames_armed, sh.miss_prep);

    /* end too late (after the id4): that frame is skipped and counted, synchro kept, next view tells the hole */
    setup(&sh, RL_TYPE_CRAW2); sh.pipeline = 1; sh.step = 1; sh.arm = 1;
    rl_frame(4, &sh); rl_frame(4, &sh);               /* prepare, start view 0 (seq 1) */
    frame_end();                                      /* end, but no other call before the next id4 */
    CHECK(rl_frame(4, &sh) == 1 && sh.miss_prep == 1 && sh.prep_late == 1 && sh.phase == RL_PH_PREPARED);
    CHECK(sh.slot_state[0] == RL_SLOT_FILLED && sh.slot_seq[0] == 1);
    CHECK(rl_frame(4, &sh) == 1 && sh.frames_armed == 2 && sh.slot_seq[1] == 3 && sh.slot_lost_before[1] == 1 && sh.seq == 4);

    /* ring full: polls do not count, the id4 counts once, nothing aimed outside, then it starts again */
    setup(&sh, RL_TYPE_CRAW2); sh.pipeline = 1; sh.step = 1; sh.arm = 1;
    rl_frame(4, &sh);
    for (int f = 0; f < 4; f++) { rl_frame(4, &sh); frame_end(); rl_frame(1, &sh); }
    CHECK(sh.frames_armed == 4 && sh.phase == RL_PH_IDLE);
    for (int k = 0; k < 10; k++) rl_frame(1, &sh);
    CHECK(sh.lost_ring == 0 && sh.phase == RL_PH_IDLE);
    CHECK(rl_frame(4, &sh) == 1 && sh.miss_prep == 1 && sh.lost_ring == 1);
    free_filled(&sh); rl_frame(1, &sh);
    CHECK(sh.phase == RL_PH_PREPARED && rl_frame(4, &sh) == 1 && sh.frames_armed == 5);

    /* W0 still busy at the id4 (no end): lost_busy then busy guard, cleanup through the V46 stop */
    setup(&sh, RL_TYPE_CRAW2); sh.pipeline = 1; sh.step = 1; sh.arm = 1;
    rl_frame(4, &sh); rl_frame(4, &sh); rl_frame(1, &sh);
    CHECK(sh.phase == RL_PH_STARTED);
    CHECK(rl_frame(4, &sh) == 1 && sh.lost_busy == 1);
    rl_frame(4, &sh);
    CHECK(sh.guard_trip == RL_TRIP_BUSY);

    /* reentrancy: a call that lands inside rl_frame touches nothing, id4 keeps the count */
    setup(&sh, RL_TYPE_CRAW2); sh.pipeline = 1; sh.step = 1; sh.arm = 1;
    rl_frame(4, &sh); sh.in_frame = 1;
    CHECK(rl_frame(1, &sh) == 0 && rl_frame(4, &sh) == 1 && sh.reent == 2 && sh.seq == 2 && sh.frames_armed == 0);
    sh.in_frame = 0;

    /* stage 2 with the pipeline: one view, no second prepare after it */
    setup(&sh, RL_TYPE_RAW16); sh.pipeline = 1; sh.step = 1; sh.arm = 1; sh.max_armed = 1;
    rl_frame(4, &sh); rl_frame(4, &sh); frame_end(); rl_frame(1, &sh);
    CHECK(sh.phase == RL_PH_IDLE && sh.slot_state[0] == RL_SLOT_FILLED && sh.frames_prepared == 1);
    CHECK(rl_frame(4, &sh) == 0 && sh.guard_trip == RL_TRIP_MAXARMED && sh.state == RL_ST_CLEANED);
}

static void test_v31(void) {
    static rl_shared sh; static rl_hdr h, g; static uint8_t b[RL_HDR_PAGE];
    /* end flag acked by Sony before us: W0 idle after the start -> FILLED with RL_SF_IDLE, no end flag */
    setup(&sh, RL_TYPE_RAW16); sh.arm = 1; sh.max_armed = 1;
    IO(0x2000 + 0x390) = 0x0A45A000u;
    rl_frame(4, &sh); rl_frame(4, &sh);
    IO(0x2000 + 0x380) = 2;                           /* finished, flag already cleared */
    CHECK(rl_frame(4, &sh) == 0 && sh.state == RL_ST_CLEANED && sh.slot_state[0] == RL_SLOT_FILLED);
    CHECK(sh.slot_flag[0] == RL_SF_IDLE && sh.lost_nodone == 1 && sh.frames_done == 0 && sh.slot_a390[0] == 0x0A45A000u);
    /* forced stop: FILLED with RL_SF_FORCED */
    setup(&sh, RL_TYPE_RAW16); sh.arm = 1;
    rl_frame(4, &sh); rl_frame(4, &sh); IO(0x2000 + 0x384) = 0x80000000u; IO(0x2000 + 0x380) = 2;
    sh.arm = 0; for (int k = 0; k < 4; k++) rl_frame(4, &sh);
    IO(0x2000 + 0x384) = 0x40000000u;                 /* stop obeyed */
    CHECK(rl_frame(4, &sh) == 0 && sh.slot_state[0] == RL_SLOT_FILLED && sh.slot_flag[0] == RL_SF_FORCED);
    /* header entry carries flags, a390, counts */
    memset(&h, 0, sizeof h); h.data_off = RL_HDR_PAGE; h.n_frames = 1;
    h.fr[0].flags = RL_SF_IDLE | RL_SF_TAIL; h.fr[0].a390 = 0x1234u; h.fr[0].chg = (16u << 16) | 1008u;
    rl_hdr_build(&h, b);
    CHECK(rl_hdr_check(b, &g) == 0 && g.fr[0].flags == (RL_SF_IDLE | RL_SF_TAIL) && g.fr[0].a390 == 0x1234u && g.fr[0].chg == ((16u << 16) | 1008u));
    printf("v3.1: end without flag made FILLED with its flags, forced stop, header\n");
}


static void test_v41(void) {
    static rl_shared sh;
    uint32_t a;
    /* end flag acked by Sony: run bit seen, then idle -> taken (RL_SF_IDLE, no end flag), next prepared */
    setup(&sh, RL_TYPE_CRAW2); sh.pipeline = 1; sh.step = 1; sh.arm = 1;
    rl_frame(4, &sh); rl_frame(4, &sh); a = IO(0x2000 + 0x3A0);
    IO(0x2000 + 0x380) = 2; IO(0x2000 + 0x384) = 0x80000000u;
    CHECK(rl_frame(1, &sh) == 0 && sh.run_seen == 1 && sh.phase == RL_PH_STARTED);
    IO(0x2000 + 0x384) = 0;
    CHECK(rl_frame(1, &sh) == 0 && sh.phase == RL_PH_PREPARED && sh.slot_state[0] == RL_SLOT_FILLED && sh.slot_flag[0] == RL_SF_IDLE);
    CHECK(IO(0x2000 + 0x3A0) != a && rl_frame(4, &sh) == 1 && sh.frames_armed == 2 && sh.miss_prep == 0);
    /* idle at once after the start (start bit dropped, run never seen): not taken before 4 calls */
    IO(0x2000 + 0x380) = 2; a = IO(0x2000 + 0x3A0);
    for (int k = 0; k < 3; k++) CHECK(rl_frame(1, &sh) == 0 && sh.phase == RL_PH_STARTED && IO(0x2000 + 0x3A0) == a);
    CHECK(rl_frame(1, &sh) == 0 && sh.phase == RL_PH_PREPARED);
    printf("v4.1: end without flag (run bit seen, or 4 calls), slot FILLED, next prepared\n");
}


static void test_v42(void) {
    static rl_shared sh; static rl_hdr h, g; static uint8_t b[RL_HDR_PAGE];
    setup(&sh, RL_TYPE_RAW16); sh.h_plus = 1; sh.arm = 1;
    CHECK(rl_frame(4, &sh) == 1 && IO(0x2000 + 0x3AC) == 1134);          /* type 0: one line more asked */
    setup(&sh, RL_TYPE_RAW16); sh.h_plus = 1; sh.arm = 1; sh.slot_pa[3] = sh.ring_hi - 4032u * 1134u;   /* no spare line */
    CHECK(rl_frame(4, &sh) == 0 && sh.guard_trip == RL_TRIP_BOUNDS);
    setup(&sh, RL_TYPE_CRAW2); sh.h_plus = 2; sh.arm = 1;
    CHECK(rl_frame(4, &sh) == 0 && sh.guard_trip == RL_TRIP_BOUNDS);
    memset(&h, 0, sizeof h); h.data_off = RL_HDR_PAGE; h.ext = 1; h.lines_ok = 1133; h.n_miss = 2; h.miss[0] = 5; h.miss[1] = 9; h.cad_mhz = 23976;
    rl_hdr_build(&h, b);
    CHECK(rl_hdr_check(b, &g) == 0 && g.ext && g.lines_ok == 1133 && g.n_miss == 2 && g.miss[1] == 9 && g.cad_mhz == 23976);
    printf("v4.2: height +1 in type 0 with a spare line, bounds, header useful lines\n");
}

int main(void) {
    test_header(); test_zone(); test_pick(); test_v3(); test_v31(); test_v4(); test_v41(); test_v42();
    printf(fails ? "%d FAILURE(S)\n" : "all tests passed\n", fails);
    return fails != 0;
}
