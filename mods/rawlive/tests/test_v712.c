/* Host test of the V71.2 refusal of 4K and of the 736-line band, Mac only, no camera, no adb, no sudo.
 * REAL code copied unchanged out of mod/ by gen_v712.py: v712_mode_ok, v712_read884, v712_mode_line, v712_mode_check, the three
 * guards (ON in worker_run, v57_clip_open, resume in rl_v63.c) and the V56 band tables ; real rl_osd58.c for the message and
 * the K glyph ; real rl_core.c (rl_hdr_zone) for the file sizes. /dev/mem is replaced by a table of CamPig0 registers.
 * Register values from ETUDE-RECADRAGE-1-1 §1 (emulator r4k24, r4k, V39 movie) and ETUDE-VRAI-24P B.2 (firmware descriptors).
 * clang -std=gnu11 -O1 -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -Imod -I<dir of v712_real.inc>
 *   -o t test_v712.c mod/rl_core.c
 * V71.3: the same test with -DRL_V713=1 adds the early ON check (N1), +0x804 read and logged after a good +0x884 read (N2) and
 * the refused resume throttled to one read per 250 ms (N3), real code too. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <stdint.h>
#define RL_V60 1
#define RL_V61 1
#define RL_V62 1
#define RL_V63 1
#define RL_V64 1
#define RL_V66 1
#define RL_V71R 1
#define RL_V71K 1
#define RL_V712 1
#ifdef RL_V713
#define TNAME "test_v713"
#else
#define TNAME "test_v712"
#endif
#include "rl_osd58.h"
#include "rl_osd58.c"
#include "rl_core.h"

static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

/* ---- fake /dev/mem: one CamPig0 page ---- */
#define IO_PIG  0xf3000000u
#define DM_RO   0
#define V56_NB  6u
enum { STAGE_READ = 0, STAGE_HOOK, STAGE_ONE, STAGE_CLIP };
static uint32_t reg884, reg804, map_fail, rd_fail, maps, bad_access, mapped, now;
#ifdef RL_V713
static uint32_t reads804;
#endif
static uint32_t now_ms32(void) { return now; }
static long devmem_map(uint32_t pg, int mode, int allow_after_fault) {
    (void)allow_after_fault; maps++;
    if (pg != (IO_PIG >> 12) || mode != DM_RO || mapped) bad_access++;   /* only page 0xF3000, read only, one page at a time */
    if (map_fail) return -1;
    mapped = 1; return 0x1000;
}
static void devmem_unmap(long m) { (void)m; mapped = 0; }
static int dm_rd(long m, uint32_t off, uint32_t *v) {
    (void)m; *v = 0;
#ifdef RL_V713
    if (off == 0x804u) { reads804++; if (rd_fail) return -1; *v = reg804; return 0; }   /* V71.3 (N2): +0x804, log only */
#endif
    if (off != 0x884u) bad_access++;                                    /* nothing but +0x884 (and +0x804 in V71.3) */
    if (rd_fail) return -1;
    *v = reg884; return 0;
}
typedef struct { char b[240]; int n; } lbuf;
static char last_line[240], last_log1[64];
static void ls(lbuf *l, const char *s) { while (*s && l->n < 239) l->b[l->n++] = *s++; }
static void lkv(lbuf *l, const char *k, uint32_t v) { char t[64]; snprintf(t, sizeof t, " %s=%u", k, v); ls(l, t); }
static void lkx(lbuf *l, const char *k, uint32_t v) { char t[64]; snprintf(t, sizeof t, " %s=0x%08x", k, v); ls(l, t); }
static void lflush(lbuf *l) { l->b[l->n] = 0; memcpy(last_line, l->b, sizeof last_line); }
static void log1(const char *w, uint32_t v) { snprintf(last_log1, sizeof last_log1, "%s %#x", w, v); }
static struct { uint32_t v712_p884, v712_mode_refused, v712_said, clip_id, stop_why, msg, msg_ms, msgs, stage, v713_p804, v713_retry_ms; } ST;
#define S (&ST)
static void v60_msg(uint32_t code, uint32_t ms, const char *txt) { (void)txt; S->msg = code; S->msg_ms = ms; S->msgs++; }
#include "v712_real.inc"

static void reset(uint32_t v) { memset(&ST, 0, sizeof ST); reg884 = v; reg804 = v == 0x7D8u ? 0u : 1u; map_fail = rd_fail = 0; last_line[0] = last_log1[0] = 0; S->stage = STAGE_CLIP; }

static void test_values(void) {
    static const struct { uint32_t v; int ok; const char *what; } T[] = {
        { 0x7D8u, 1, "HD movie 2008 x 1134 (descriptor 0x63e03044, V39 movie, what the stub writes)" },
        { 0xC18u, 0, "4K 24p, mode 16 (r4k24: 3096 on CamPig0 and CamPig1)" },
        { 0xAB8u, 0, "4K 30p, mode 15 (r4k: 2744 on CamPig0)" },
        { 0xAB0u, 0, "4K 30p, mode 15 (r4k: 2736 on CamPig1)" },
        { 0x3F8u, 0, "descriptor width 1016" }, { 0x3F0u, 0, "descriptor width 1008" }, { 0x420u, 0, "descriptor width 1056" },
        { 0x0u, 0, "zero" }, { 0xffffffffu, 0, "not read" },
    };
    for (unsigned k = 0; k < sizeof T / sizeof T[0]; k++) {
        CHECK(v712_mode_ok(T[k].v) == T[k].ok);
        printf("  +0x884 = 0x%03x : %s : %s\n", T[k].v, T[k].ok ? "accepted" : "refused", T[k].what);
    }
    printf("  limit: 0x884 = 0x7D8 also in the photo viewfinder (2008 x 804, mode 9) and other 2008-wide descriptors ; those are not 24p\n"
           "         movie standby and the 21..28 Hz rate check refuses them before this check\n");
}

static void test_guards(void) {
    /* ON: HD passes, nothing said ; 4K refused, message kept (0 ms), stop_why 8, one log line */
    reset(0x7D8u); maps = 0; bad_access = 0; real_on_guard();
    CHECK(S->stop_why == 0u && S->msgs == 0u && S->v712_p884 == 0x7D8u && strstr(last_line, "v712_mode_hd at=on"));
    reset(0xC18u); real_on_guard();
    printf("  ON in 4K 24p: \"%s\" ; %s\n", last_line, last_log1);
    CHECK(S->stop_why == 8u && S->msg == V712_M_MODE && S->msg_ms == 0u && S->v712_mode_refused == 1u);
    CHECK(strstr(last_line, "v712_mode_refused at=on p884=0x00000c18") != 0 && strstr(last_log1, "stop_not_hd24p_input_block 0xc18"));
    reset(0x7D8u); map_fail = 1; real_on_guard(); CHECK(S->stop_why == 8u);            /* page not mapped: refused */
    reset(0x7D8u); rd_fail = 1; real_on_guard(); CHECK(S->stop_why == 8u);             /* SIGBUS on the read: refused */
    /* clip start: the user went to 4K while ON */
    reset(0x7D8u); CHECK(real_clip_open_guard() == 0 && S->msgs == 0u);
    reset(0xC18u); CHECK(real_clip_open_guard() == -1 && S->msg == V712_M_MODE && S->msg_ms == 4000u && S->v712_mode_refused == 1u);
    reset(0xAB8u); CHECK(real_clip_open_guard() == -1);
    /* resume: waits while 4K, said once, resumes when back in HD */
    reset(0xC18u);
    CHECK(real_resume_guard() == 1 && S->msgs == 1u && S->v712_said == 1u);
    CHECK(real_resume_guard() == 1 && real_resume_guard() == 1 && S->msgs == 1u && S->v712_mode_refused == 1u);
    reg884 = 0x7D8u; now += 250u;                                                        /* V71.3: next read 250 ms later */
    CHECK(real_resume_guard() == 0 && S->v712_said == 0u && strstr(last_line, "v712_mode_hd at=resume"));
    CHECK(bad_access == 0u && !mapped);                                                  /* page 0xF3000, +0x884 only, unmapped */
    printf("  maps: %u, accesses outside CamPig0 +0x884 read only: %u\n", maps, bad_access);
}

static void test_message(void) {
    char t[O64_MAX + 1u];
    o64_text(t, O712_M_MODE, 0u);
    printf("  message: \"%s\" (split \"%.15s\" | \"%s\"), white %d\n", t, t, t + 15, o64_colour(O712_M_MODE) == O58_WHITE);
    CHECK(strcmp(t, "PASSE EN HD 24P PAS 4K") == 0);
    CHECK(strncmp(t, "PASSE EN HD 24P", 15) == 0);                                     /* the first box holds line 0 whole */
    for (const char *p = t; *p; p++) CHECK(*p == ' ' || o60_glyph(*p) != 0);           /* every letter has a glyph, K included */
    CHECK(o60_glyph('K') != 0 && o60_glyph('K')[0] == 0x7F);
    CHECK(strlen(o60_line(O712_M_MODE, 0)) <= 15u && strlen(o60_line(O712_M_MODE, 1)) <= 15u);
    CHECK(V712_M_MODE == O712_M_MODE);
}

static void test_band(void) {
    const uint32_t lb = 2016u, frame = 1134u, align = 131072u;
    uint32_t k, size[V56_NB];
    for (k = 0; k < V56_NB; k++) {
        uint32_t n = V56_BAND_LINES[k], f = V56_BAND_FIRST[k], bytes = n * lb, stored = (bytes + 511u) & ~511u;
        size[k] = rl_hdr_zone(3u, stored, align) + 3u * stored;                         /* a 3-view file, as on the card */
        printf("  band %u: %4u lines from %3u, view %7u bytes (%s512), file of 3 views %8u bytes = %u clusters\n",
               k, n, f, bytes, bytes % 512u ? "not " : "", size[k], size[k] / align);
        CHECK(f % 128u == 0u && ((f * lb) & 0xfffu) == 0u && f + n <= frame);          /* v61_band_set: else full height */
        CHECK(n % 2u == 0u && f <= frame - n);                                           /* app: whole Bayer cells, band inside */
        CHECK(size[k] % align == 0u);
    }
    CHECK(V56_BAND_LINES[4] == 736u && V56_BAND_FIRST[4] == 256u && V56_BAND_LINES[5] == 720u && V56_BAND_FIRST[5] == 256u);
    CHECK((736u * lb) % 512u == 0u);
    CHECK(size[4] == size[5] && size[4] / align == 34u);                                 /* 736 = same file as 720 */
    CHECK(V56_BAND_LINES[3] == 844u);                                                    /* default index 3 in build.sh */
}

#ifdef RL_V713
static void test_v713(void) {
    uint32_t m0, t, last_read = 0, reads = 0, min_gap = 0xffffffffu, back = 0;
    /* N1: early ON check, before ring, card test and patch ; same refusal as the later check (stop_why 8, message kept) */
    reset(0x7D8u); maps = 0; bad_access = 0; real_on_early_guard();
    printf("  early ON in HD: \"%s\"\n", last_line);
    CHECK(S->stop_why == 0u && S->msgs == 0u && strstr(last_line, "v712_mode_hd at=on_early p884=0x000007d8 p804=0x00000000"));
    reset(0xC18u); real_on_early_guard();
    printf("  early ON in 4K 24p: \"%s\" ; %s\n", last_line, last_log1);
    CHECK(S->stop_why == 8u && S->msg == V712_M_MODE && S->msg_ms == 0u && S->v712_mode_refused == 1u);
    CHECK(strstr(last_line, "v712_mode_refused at=on_early p884=0x00000c18 p804=0x00000001") != 0);
    CHECK(strstr(last_log1, "stop_not_hd24p_input_block 0xc18") != 0);
    reset(0x7D8u); map_fail = 1; real_on_early_guard(); CHECK(S->stop_why == 8u);
    reset(0x7D8u); rd_fail = 1; real_on_early_guard(); CHECK(S->stop_why == 8u);
    reset(0xC18u); S->stage = STAGE_READ; m0 = maps; real_on_early_guard(); CHECK(S->stop_why == 0u && maps == m0);   /* step 0: untouched */
    /* N2: +0x804 read only after a good +0x884 read, logged, never decided on */
    reset(0x7D8u); reg804 = 1u; CHECK(real_clip_open_guard() == 0 && S->v713_p804 == 1u && strstr(last_line, "p804=0x00000001"));
    reset(0xC18u); reg804 = 0u; CHECK(real_clip_open_guard() == -1);                    /* p804 = 0 does not accept 4K */
    reset(0x7D8u); rd_fail = 1; m0 = reads804; v712_read884(); CHECK(reads804 == m0 && S->v713_p804 == 0xffffffffu);
    reset(0x7D8u); map_fail = 1; v712_read884(); CHECK(S->v713_p804 == 0xffffffffu);
    reset(0x7D8u); last_line[0] = 0; CHECK(real_resume_guard() == 0 && strstr(last_line, "v712_mode_hd at=resume p884=0x000007d8 p804=0x00000000"));
    /* N3: refused resume, worker turn every 2 ms for 3 s in 4K, then back to HD: one read per 250 ms at most */
    reset(0xC18u); now = 1000u;
    for (t = 0; t < 3000u; t += 2u, now += 2u) {
        m0 = maps;
        CHECK(real_resume_guard() == 1);
        if (maps != m0) { if (reads) { if (now - last_read < min_gap) min_gap = now - last_read; } reads++; last_read = now; }
    }
    printf("  refused resume, 3 s of 2 ms turns: %u reads of CamPig0, shortest gap %u ms, %u message(s)\n", reads, min_gap, S->msgs);
    CHECK(reads <= 13u && min_gap >= 250u && S->msgs == 1u);
    reg884 = 0x7D8u; reg804 = 0u;
    for (t = 0; t < 600u && !back; t += 2u, now += 2u) if (real_resume_guard() == 0) back = t + 2u;
    printf("  back in HD: resumed after %u ms\n", back);
    CHECK(back > 0u && back <= 252u && S->v712_said == 0u && strstr(last_line, "v712_mode_hd at=resume"));
    CHECK(bad_access == 0u && !mapped);
}
#endif

int main(void) {
    printf("== +0x884 values\n"); test_values();
    printf("== guards (ON, clip start, resume)\n"); test_guards();
    printf("== screen message\n"); test_message();
    printf("== bands\n"); test_band();
#ifdef RL_V713
    printf("== V71.3: early ON check (N1), +0x804 logged (N2), refused resume throttled (N3)\n"); test_v713();
#endif
    printf(TNAME ": %d checks, %d failures\n", checks, fails);
    return fails != 0;
}
