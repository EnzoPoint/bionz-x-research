/* Host test of the V71 screen marks (real mod/rl_osd58.c with RL_V71R + RL_V71K: o71_frame against o58_frame, direct canvas)
 * and of the card mark helpers (mod/rl_v71.h). Mac only, no camera:
 *   clang -std=gnu11 -O1 -Wall -Wextra -Werror -fsanitize=address,undefined -Imod -o test_v71 test_v71.c */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#define RL_V60 1
#define RL_V61 1
#define RL_V62 1
#define RL_V63 1
#define RL_V64 1
#define RL_V66 1
#define RL_V71R 1
#define RL_V71K 1
#include "rl_osd58.h"
#include "rl_osd58.c"
#include "rl_v71.h"

static int checks, fails;
#define CHECK(c) do { checks++; if (!(c)) { fails++; printf("FAIL line %d: %s\n", __LINE__, #c); } } while (0)
static uint64_t udiv(uint64_t a, uint64_t b) { return a / b; }

#define N (640u * 480u)
static uint16_t A1[N], B1[N], A2[N], B2[N];
static void fill(uint16_t *p) { for (uint32_t i = 0; i < N; i++) p[i] = 0x1234u; }
static int in_box(uint32_t x, uint32_t y) {
    return x >= O58_LINE1_X && x < O58_LINE1_X + O58_BOX_W &&
           ((y >= O58_LINE1_Y && y < O58_LINE1_Y + O58_BOX_H) || (y >= O58_LINE2_Y && y < O58_LINE2_Y + O58_BOX_H));
}

int main(void) {
    struct o58_cv c1 = { 0, 0, 0, A1, B1, 0, 0 }, c2 = { 0, 0, 0, A2, B2, 0, 0 };
    uint32_t x, y, outside = 0, diff_l1 = 0, diff_l2_left = 0, raw_px = 0, sq_ok = 1;
    /* 1. RAW mark, no card mark: line 1 identical to Sony-style REC, line 2 differs only right of the timer */
    fill(A1); fill(B1); fill(A2); fill(B2);
    o58_frame(&c1, 754u);                          /* 12:34 */
    o71_frame(&c2, 754u, 1u, 0u);
    for (y = 0; y < 480u; y++) for (x = 0; x < 640u; x++) {
        uint32_t i = y * 640u + x;
        if (!in_box(x, y)) { if (A2[i] != 0x1234u || B2[i] != 0x1234u) outside++; continue; }
        if (A1[i] != A2[i]) {
            if (y < O58_LINE2_Y) diff_l1++;
            else if (x < O58_LINE1_X + O71_RAW_X - 2u) diff_l2_left++;
            else if (A2[i] == O58_WHITE) raw_px++;
        }
        if (A2[i] != B2[i]) outside++;
    }
    printf("  RAW mark at 12:34: pixels outside the two boxes touched %u, line 1 changes %u, timer changes %u, white RAW pixels %u\n",
           outside, diff_l1, diff_l2_left, raw_px);
    CHECK(outside == 0 && diff_l1 == 0 && diff_l2_left == 0 && raw_px >= 60u);
    /* 2. past 59:59 the timer needs the room: no RAW, same pixels as o58_frame */
    fill(A1); fill(B1); fill(A2); fill(B2);
    o58_frame(&c1, 3700u); o71_frame(&c2, 3700u, 1u, 0u);
    CHECK(memcmp(A1, A2, sizeof A1) == 0);
    /* 3. card mark: green / orange square with a black border right of REC, inside the line 1 box, REC untouched */
    for (uint32_t k = 1; k <= 2u; k++) {
        uint16_t want = k == 1u ? O71_GREEN : O71_ORANGE;
        fill(A1); fill(B1); fill(A2); fill(B2);
        o71_frame(&c1, 5u, 1u, 0u); o71_frame(&c2, 5u, 1u, k);
        outside = 0; diff_l1 = 0;
        for (y = 0; y < 480u; y++) for (x = 0; x < 640u; x++) {
            uint32_t i = y * 640u + x, sq = x >= O71_SQ_X - 2u && x < O71_SQ_X + O71_SQ + 2u && y >= O71_SQ_Y - 2u && y < O71_SQ_Y + O71_SQ + 2u;
            if (A1[i] != A2[i] && !sq) diff_l1++;
            if (sq && !in_box(x, y)) outside++;
        }
        for (y = O71_SQ_Y; y < O71_SQ_Y + O71_SQ; y++) for (x = O71_SQ_X; x < O71_SQ_X + O71_SQ; x++) if (A2[y * 640u + x] != want) sq_ok = 0;
        if (A2[(O71_SQ_Y - 1u) * 640u + O71_SQ_X] != O58_BLACK) sq_ok = 0;
        CHECK(outside == 0 && diff_l1 == 0 && sq_ok);
        /* the square does not touch REC (glyphs end at x 116 plus a 2-pixel border) */
        CHECK(O71_SQ_X - 2u > O58_REC_X + 3u * 14u + 2u);
    }
    printf("  card mark: green and orange squares inside the REC box, REC and timer unchanged: %s\n", sq_ok ? "yes" : "no");
    /* 4. failure message: line 0 padded so the 15-letter split falls between the words */
    {
        char t[O64_MAX + 1u];
        o64_text(t, O71_M_FAIL, 0u);
        printf("  failure message: \"%s\" (split \"%.15s\" | \"%s\"), colour red %d\n", t, t, t + 15, o64_colour(O71_M_FAIL) == O58_RED);
        CHECK(strncmp(t + 15, "AUCUN FICHIER", 13) == 0 && o64_colour(O71_M_FAIL) == O58_RED);
        for (const char *p = t; *p; p++) CHECK(*p == ' ' || o60_glyph(*p) != 0);   /* every letter has a glyph */
    }
    /* 5. card mark helpers: band 720 lines needs 1 485 482 B per view x 23.976 */
    {
        uint32_t need = (uint32_t)((uint64_t)1485482u * 24000u / 1001u);
        uint32_t kB[4] = { 20000, 20000, 20000, 20000 }, us[4] = { 500000, 500000, 500000, 500000 };
        uint32_t r = v71k_rate(kB, us, 4, udiv);
        printf("  card mark: need %u B/s at 720 lines ; 40 MB/s measured -> %u ; 30 MB/s -> %u ; nothing measured -> %u\n",
               need, v71k_mark(r, need), v71k_mark(30000000u, need), v71k_mark(0, need));
        CHECK(r == 40960000u && v71k_mark(r, need) == 1u && v71k_mark(30000000u, need) == 2u && v71k_mark(0, need) == 0u);
        uint32_t us0[4] = { 10000, 10000, 10000, 10000 };
        CHECK(v71k_rate(kB, us0, 4, udiv) == 0u);   /* under 50 ms of writing: unknown */
        CHECK(v71k_rate(kB, us, 1, udiv) == 40960000u);
    }
    printf("test_v71: %d checks, %d failures\n", checks, fails);
    return fails ? 1 : 0;
}
