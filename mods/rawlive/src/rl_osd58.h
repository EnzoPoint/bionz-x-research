/* rl_osd58.h -- RawLive V58: Sony-style "REC" + clip timer drawn over Sony's "STBY" / "0:00" in movie standby.
 * Pure drawing, no syscall, no libc, host-testable (build-v58/test_osd58.c). Offline, never run on a camera yet.
 *
 * Canvas: the 640 x 480 RGBA4444 OSD, either
 *   - tiled: the source buffer of a Sony PPF copy job towards OSD A / B (8x8 tiles in Morton order, 16 or 32 bits per
 *     pixel, maybe flipped), drawn just before Sony's copy (Starter Pack / FilmSimulations method), or
 *   - direct: OSD A and OSD B themselves (Arcade method), written only, never read.
 *
 * Calibration (06/12, emulator capture t0_12_rec_61s.png = true 640x480 OSD, same layout as the owner's two photos of the
 * real A6400 screen, owner's camera files, not in the repository):
 *   Sony "REC" red glyphs x 75..116, y 353..375 (2-px black outline) ; Sony timer "0:00" white x 76..121, y 395..416 ;
 *   "STBY" (photos) same left edge and line as REC, about 1.25 x the width of "0:00" -> x 76..133.
 *   Erase boxes (transparent): STBY/REC line x 68..159, y 348..381 ; timer line x 68..159, y 389..422.
 *   Nothing else of Sony's lies in those boxes (CH2 meter ends at y 340, PP icon at x < 48, "1/50" starts at y 435). */
#ifndef RL_OSD58_H
#define RL_OSD58_H
#include <stdint.h>

#define O58_W 640u
#define O58_H 480u
#define O58_RGBA(r, g, b, a) ((uint16_t)(((r) << 12) | ((g) << 8) | ((b) << 4) | (a)))
#define O58_RED    O58_RGBA(15, 1, 1, 15)
#define O58_WHITE  O58_RGBA(15, 15, 15, 15)
#define O58_BLACK  O58_RGBA(0, 0, 0, 15)

#define O58_LINE1_X 68u
#define O58_LINE1_Y 348u
#define O58_LINE2_Y 389u
#define O58_BOX_W   92u   /* x 68..159 */
#define O58_BOX_H   34u   /* line 1: y 348..381 ; line 2: y 389..422 */
#define O58_REC_X   75u
#define O58_REC_Y   354u
#define O58_TIM_X   76u
#define O58_TIM_Y   395u

struct o58_cv {
    uint32_t tiled, flip, fmt32;
    volatile uint16_t *a, *b;      /* direct */
    volatile uint16_t *t16;        /* tiled, 16 bits */
    volatile uint32_t *t32;        /* tiled, 32 bits */
};

/* "m:ss" under 10 min, "mm:ss" under 1 h, else "h:mm:ss" (h capped at 9). Returns the length, o gets a 0. */
uint32_t o58_fmt(char *o, uint32_t secs);
/* One frame of our screen: both boxes erased to transparent, then red "REC" and the white timer, Sony's style. */
void o58_frame(const struct o58_cv *cv, uint32_t secs);
/* Both boxes back to transparent (direct mode, end of a clip): Sony's STBY / 0:00 come back at its next copy. */
void o58_erase(const struct o58_cv *cv);
#ifdef RL_V60
/* v6.0 state messages, small font (5 x 14, 6 px per letter, 15 letters per line), white with a black outline,
 * in the same two boxes as REC and the timer. code: O60_M_* ; unknown code: boxes erased. */
#if defined(RL_V66)
enum { O60_M_NONE = 0, O60_M_READY, O60_M_PREP, O60_M_24P, O60_M_SONY, O60_M_ERROR, O60_M_CANCEL, O60_M_FULL,
       O60_M_APPLIED, O60_M_LATER, O60_M_DISP, O60_M_EVF, O60_M_STUCK, O60_M_SLOW, O60_M_N };   /* v6.6: viewfinder, W0 stuck, slow card */
#elif defined(RL_V62)
enum { O60_M_NONE = 0, O60_M_READY, O60_M_PREP, O60_M_24P, O60_M_SONY, O60_M_ERROR, O60_M_CANCEL, O60_M_FULL,
       O60_M_APPLIED, O60_M_LATER, O60_M_DISP, O60_M_N };   /* v6.2: "ECRAN CHANGE / ATTENDS..." */
#elif defined(RL_V61)
enum { O60_M_NONE = 0, O60_M_READY, O60_M_PREP, O60_M_24P, O60_M_SONY, O60_M_ERROR, O60_M_CANCEL, O60_M_FULL,
       O60_M_APPLIED, O60_M_LATER, O60_M_N };   /* v6.1: "REGLAGE / APPLIQUE", "REGLAGE / APRES LE CLIP" */
#else
enum { O60_M_NONE = 0, O60_M_READY, O60_M_PREP, O60_M_24P, O60_M_SONY, O60_M_ERROR, O60_M_CANCEL, O60_M_FULL, O60_M_N };
#endif
void o60_msg(const struct o58_cv *cv, uint32_t code);
const char *o60_line(uint32_t code, uint32_t line);
#endif
#ifdef RL_V64
/* v6.4 (owner 06/12: "the REC look is gone, it is a message"): during a clip the STBY box always shows the red REC and the
 * timer box the clip timer, pause included ; every state message goes to its own line right of REC / STBY.
 * Calibration [I] (photos owner's camera files, not in the repository and ecran-rec-sony.png, scale from the REC /
 * timer boxes): x 176..359, y 348..381 is empty in movie standby and recording (CH2 meter ends at y 340, the picture
 * profile icons start near x 380 lower down, at y >= 398). Not yet seen on the camera with our text. */
#define O64_MSG_X 176u
#define O64_HALF  15u
#define O64_MAX   30u
void o64_line(const struct o58_cv *cv, const char *s, uint16_t col);
void o64_clear(const struct o58_cv *cv);
uint32_t o64_text(char *out, uint32_t code, uint32_t pause_kind);
uint16_t o64_colour(uint32_t code);
#endif
#ifdef RL_V63
/* v6.3: clip paused (display switch): line 1 "PAUSE" over the reason (1 ECRAN, 2 CADENCE, 3 VISEUR ; other: ECRAN), small
 * white font ; line 2 the clip timer as o58_frame (wall time since the clip start, pauses included). Same glyphs as V62. */
void o63_pause(const struct o58_cv *cv, uint32_t secs, uint32_t kind);
const char *o63_word(uint32_t kind);
#endif
#if defined(RL_V71R) || defined(RL_V71K)
/* v7.1: Sony's REC screen plus our marks, drawn only through the PPF hook (no direct OSD drawing, V62 crash cause K3):
 *   raw = 1: small white "RAW" right of the timer (timer box x 140..157, y 399..412), left out past 59:59 (no room) ;
 *   spd: card mark right of REC, 8 x 8 square x 146..153, y 361..368 with a 2-pixel black border: 1 green (measured card
 *   rate covers the band), 2 orange (below what the band needs), 0 none. Same boxes as o58_frame, nothing else touched. */
#define O71_GREEN  O58_RGBA(2, 14, 2, 15)
#define O71_ORANGE O58_RGBA(15, 9, 0, 15)
#define O71_RAW_X  72u                 /* in the 92-pixel box */
#define O71_RAW_Y  10u
#define O71_SQ_X   146u
#define O71_SQ_Y   361u
#define O71_SQ     8u
void o71_frame(const struct o58_cv *cv, uint32_t secs, uint32_t raw, uint32_t spd);
#endif
#ifdef RL_V71R
#define O71_M_FAIL 14u                 /* "RAW : ECHEC / AUCUN FICHIER" (red), after O60_M_SLOW */
#endif
#ifdef RL_V712
#define O712_M_MODE 15u                /* "PASSE EN HD 24P / PAS 4K" (white): 4K or another input block, refused */
#endif
#endif
