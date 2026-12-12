/* rl_osd58.c -- RawLive V58 screen: see rl_osd58.h. No syscall, no libc, no division (Cortex-A5 has no udiv). */
#include "rl_osd58.h"

/* 5x7 glyphs in columns, bit 0 at the top (copy of OEIL_FONT, af-ia/dev/s-starter/ext/c/oeil_osd.c): 0-9, ':', R, E, C.
 * One data symbol for the packer (--data-symbol o58_font). */
__attribute__((used, aligned(4), visibility("hidden"))) const uint8_t o58_font[14u * 5u] = {
    0x3E, 0x51, 0x49, 0x45, 0x3E,   /* 0 */
    0x00, 0x42, 0x7F, 0x40, 0x00,   /* 1 */
    0x42, 0x61, 0x51, 0x49, 0x46,   /* 2 */
    0x21, 0x41, 0x45, 0x4B, 0x31,   /* 3 */
    0x18, 0x14, 0x12, 0x7F, 0x10,   /* 4 */
    0x27, 0x45, 0x45, 0x45, 0x39,   /* 5 */
    0x3C, 0x4A, 0x49, 0x49, 0x30,   /* 6 */
    0x01, 0x71, 0x09, 0x05, 0x03,   /* 7 */
    0x36, 0x49, 0x49, 0x49, 0x36,   /* 8 */
    0x06, 0x49, 0x49, 0x29, 0x1E,   /* 9 */
    0x00, 0x36, 0x36, 0x00, 0x00,   /* : */
    0x7F, 0x09, 0x19, 0x29, 0x46,   /* R */
    0x7F, 0x49, 0x49, 0x49, 0x41,   /* E */
    0x3E, 0x41, 0x41, 0x41, 0x22,   /* C */
};

static uint32_t glyph_of(char c) {
    if (c >= '0' && c <= '9') return (uint32_t)(c - '0');
    return c == ':' ? 10u : c == 'R' ? 11u : c == 'E' ? 12u : 13u;
}

static void put2(char *o, uint32_t v) {      /* v < 100 */
    uint32_t t = (v * 103u) >> 10;           /* v / 10, exact under 179 */
    o[0] = (char)('0' + t); o[1] = (char)('0' + v - t * 10u);
}

uint32_t o58_fmt(char *o, uint32_t secs) {
    uint32_t h = 0, m = 0, n = 0;
    while (secs >= 3600u && h < 9u) { secs -= 3600u; h++; }
    while (secs >= 60u && m < 99u) { secs -= 60u; m++; }
    if (secs > 59u) secs = 59u;
    if (h) { o[n++] = (char)('0' + h); o[n++] = ':'; put2(o + n, m); n += 2; }
    else if (m >= 10u) { put2(o, m); n = 2; }
    else o[n++] = (char)('0' + m);
    o[n++] = ':'; put2(o + n, secs); n += 2;
    o[n] = 0;
    return n;
}

/* ---- 1-bit masks of one box line: 34 rows of 92 bits (3 words) ---- */
#define MW 3u
typedef uint32_t o58_mask[O58_BOX_H][MW];

static void mset(o58_mask f, uint32_t x, uint32_t y) {
    if (x < O58_BOX_W && y < O58_BOX_H) f[y][x >> 5] |= 1u << (x & 31u);
}
/* glyph scaled x2 horizontally, x3 vertically: 10 x 21 pixels (Sony's glyphs: 12 x 22) */
static void mglyph(o58_mask f, uint32_t gx, uint32_t gy, char ch, uint32_t c0, uint32_t c1) {
    const uint8_t *g = &o58_font[glyph_of(ch) * 5u];
    for (uint32_t c = c0; c <= c1; c++)
        for (uint32_t r = 0; r < 7u; r++)
            if (g[c] & (1u << r))
                for (uint32_t dy = 0; dy < 3u; dy++) {
                    mset(f, gx + (c - c0) * 2u, gy + r * 3u + dy);
                    mset(f, gx + (c - c0) * 2u + 1u, gy + r * 3u + dy);
                }
}
static uint32_t mtext(o58_mask f, uint32_t x, uint32_t y, const char *s, uint32_t pitch) {
    for (; *s; s++) {
        if (*s == ':') { mglyph(f, x, y, ':', 1u, 2u); x += 7u; }
        else { mglyph(f, x, y, *s, 0u, 4u); x += pitch; }
    }
    return x;
}
static void shl1(const uint32_t *w, uint32_t *o) { o[0] = w[0] << 1; o[1] = (w[1] << 1) | (w[0] >> 31); o[2] = (w[2] << 1) | (w[1] >> 31); }
static void shr1(const uint32_t *w, uint32_t *o) { o[0] = (w[0] >> 1) | (w[1] << 31); o[1] = (w[1] >> 1) | (w[2] << 31); o[2] = w[2] >> 1; }
/* outline = fill dilated by 2 pixels (square), like Sony's 2-pixel black border */
static void mdilate(o58_mask f, o58_mask out) {
    o58_mask h;
    for (uint32_t y = 0; y < O58_BOX_H; y++) {
        uint32_t a[MW], b[MW], c[MW], d[MW];
        shl1(f[y], a); shl1(a, b); shr1(f[y], c); shr1(c, d);
        for (uint32_t k = 0; k < MW; k++) h[y][k] = f[y][k] | a[k] | b[k] | c[k] | d[k];
    }
    for (uint32_t y = 0; y < O58_BOX_H; y++)
        for (uint32_t k = 0; k < MW; k++) {
            uint32_t v = h[y][k];
            if (y >= 1u) v |= h[y - 1u][k];
            if (y >= 2u) v |= h[y - 2u][k];
            if (y + 1u < O58_BOX_H) v |= h[y + 1u][k];
            if (y + 2u < O58_BOX_H) v |= h[y + 2u][k];
            out[y][k] = v;
        }
}

static inline void px(const struct o58_cv *cv, uint32_t x, uint32_t y, uint16_t c) {
    if (x >= O58_W || y >= O58_H) return;
    if (!cv->tiled) {
        uint32_t o = y * O58_W + x;
        cv->a[o] = c;
        cv->b[o] = c;
        return;
    }
    /* osd_put_px of FilmSimulations, as af-ia/dev/s-starter/ext/c/oeil_osd.c (proven on the camera) */
    uint32_t sy = cv->flip ? (O58_H - 1u - y) : y;
    uint32_t lx = x & 7u, ly = sy & 7u;
    uint32_t m = (lx & 1u) | ((ly & 1u) << 1) | ((lx & 2u) << 1) | ((ly & 2u) << 2) | ((lx & 4u) << 2) | ((ly & 4u) << 3);
    uint32_t idx = (((sy >> 3) * (O58_W >> 3) + (x >> 3)) << 6) | m;
    if (cv->fmt32) {
        uint32_t r = ((c >> 12) & 0xfu) * 0x11u, g = ((c >> 8) & 0xfu) * 0x11u;
        uint32_t b = ((c >> 4) & 0xfu) * 0x11u, a = (c & 0xfu) * 0x11u;
        cv->t32[idx] = (r << 24) | (g << 16) | (b << 8) | a;
    } else {
        cv->t16[idx] = c;
    }
}

/* every pixel of the box written exactly once: colour, black outline, or transparent */
static void mblit(const struct o58_cv *cv, uint32_t y0, o58_mask f, o58_mask o, uint16_t col) {
    for (uint32_t y = 0; y < O58_BOX_H; y++)
        for (uint32_t x = 0; x < O58_BOX_W; x++) {
            uint32_t bit = 1u << (x & 31u), k = x >> 5;
            px(cv, O58_LINE1_X + x, y0 + y, (f[y][k] & bit) ? col : (o[y][k] & bit) ? O58_BLACK : 0u);
        }
}

#ifdef RL_V64
static void mblit_x(const struct o58_cv *cv, uint32_t x0, uint32_t y0, o58_mask f, o58_mask o, uint16_t col) {
    for (uint32_t y = 0; y < O58_BOX_H; y++)
        for (uint32_t x = 0; x < O58_BOX_W; x++) {
            uint32_t bit = 1u << (x & 31u), k = x >> 5;
            px(cv, x0 + x, y0 + y, (f[y][k] & bit) ? col : (o[y][k] & bit) ? O58_BLACK : 0u);
        }
}
#endif
static void mzero(o58_mask f) { for (uint32_t y = 0; y < O58_BOX_H; y++) for (uint32_t k = 0; k < MW; k++) f[y][k] = 0; }

void o58_frame(const struct o58_cv *cv, uint32_t secs) {
    o58_mask f, o;
    char t[12];
    mzero(f);
    mtext(f, O58_REC_X - O58_LINE1_X, O58_REC_Y - O58_LINE1_Y, "REC", 14u);
    mdilate(f, o);
    mblit(cv, O58_LINE1_Y, f, o, O58_RED);
    mzero(f);
    o58_fmt(t, secs);
    mtext(f, O58_TIM_X - O58_LINE1_X, O58_TIM_Y - O58_LINE2_Y, t, 13u);
    mdilate(f, o);
    mblit(cv, O58_LINE2_Y, f, o, O58_WHITE);
}

void o58_erase(const struct o58_cv *cv) {
    for (uint32_t y = 0; y < O58_BOX_H; y++)
        for (uint32_t x = 0; x < O58_BOX_W; x++) {
            px(cv, O58_LINE1_X + x, O58_LINE1_Y + y, 0u);
            px(cv, O58_LINE1_X + x, O58_LINE2_Y + y, 0u);
        }
}

#ifdef RL_V60
/* v6.0: letters for the state messages (5x7 columns, bit 0 at the top, classic 5x7 font) ; one more data symbol. */
#if defined(RL_V712)
__attribute__((used, aligned(4), visibility("hidden"))) const uint8_t o60_font[20u * 5u] = {   /* v7.1.2: + K ("PAS 4K") */
#elif defined(RL_V62)
__attribute__((used, aligned(4), visibility("hidden"))) const uint8_t o60_font[19u * 5u] = {
#elif defined(RL_V61)
__attribute__((used, aligned(4), visibility("hidden"))) const uint8_t o60_font[18u * 5u] = {
#else
__attribute__((used, aligned(4), visibility("hidden"))) const uint8_t o60_font[16u * 5u] = {
#endif
    0x7E, 0x11, 0x11, 0x11, 0x7E,   /* A */
    0x7F, 0x41, 0x41, 0x22, 0x1C,   /* D */
    0x7F, 0x09, 0x09, 0x09, 0x01,   /* F */
    0x00, 0x41, 0x7F, 0x41, 0x00,   /* I */
    0x7F, 0x40, 0x40, 0x40, 0x40,   /* L */
    0x7F, 0x02, 0x0C, 0x02, 0x7F,   /* M */
    0x7F, 0x04, 0x08, 0x10, 0x7F,   /* N */
    0x3E, 0x41, 0x41, 0x41, 0x3E,   /* O */
    0x7F, 0x09, 0x09, 0x09, 0x06,   /* P */
    0x46, 0x49, 0x49, 0x49, 0x31,   /* S */
    0x01, 0x01, 0x7F, 0x01, 0x01,   /* T */
    0x3F, 0x40, 0x40, 0x40, 0x3F,   /* U */
    0x1F, 0x20, 0x40, 0x20, 0x1F,   /* V */
    0x3F, 0x40, 0x38, 0x40, 0x3F,   /* W */
    0x07, 0x08, 0x70, 0x08, 0x07,   /* Y */
    0x00, 0x60, 0x60, 0x00, 0x00,   /* . */
#ifdef RL_V61
    0x3E, 0x41, 0x49, 0x49, 0x7A,   /* G */
    0x3E, 0x41, 0x51, 0x21, 0x5E,   /* Q */
#endif
#ifdef RL_V62
    0x7F, 0x08, 0x08, 0x08, 0x7F,   /* H */
#endif
#ifdef RL_V712
    0x7F, 0x08, 0x14, 0x22, 0x41,   /* K */
#endif
};
static const uint8_t *o60_glyph(char c) {
#if defined(RL_V712)
    static const char L[] = "ADFILMNOPSTUVWY.GQHK";
#elif defined(RL_V62)
    static const char L[] = "ADFILMNOPSTUVWY.GQH";
#elif defined(RL_V61)
    static const char L[] = "ADFILMNOPSTUVWY.GQ";
#else
    static const char L[] = "ADFILMNOPSTUVWY.";
#endif
    uint32_t k;
    if ((c >= '0' && c <= '9') || c == ':' || c == 'R' || c == 'E' || c == 'C') return &o58_font[glyph_of(c) * 5u];
    for (k = 0; L[k]; k++) if (L[k] == c) return &o60_font[k * 5u];
    return 0;                                 /* space and anything else: blank */
}
#ifdef RL_V67
/* v6.7 (audit V66 #5): band actually advised by the card verdict (S->v66_advise ; no writable data outside the bss) */
static const char *o67_slow_line(void) {
    switch (S->v66_advise) {
    case 1134u: return "GEOMETRY 1134";
    case 1090u: return "GEOMETRY 1090";
    case 1080u: return "GEOMETRY 1080";
    case 858u:  return "GEOMETRY 858";
    case 844u:  return "GEOMETRY 844";
#ifdef RL_V712
    case 736u:  return "GEOMETRY 736";
#endif
    case 720u:  return "GEOMETRY 720";
    default:    return "AUTRE CARTE";   /* even 720 lines do not fit */
    }
}
#endif
const char *o60_line(uint32_t code, uint32_t line) {
    switch (code) {
    case O60_M_READY:  return line ? "PRET" : "RAWLIVE";
    case O60_M_PREP:   return line ? "PREPARE..." : "RAWLIVE";
    case O60_M_24P:    return line ? "FERME LE MENU" : "PASSE EN 24P";
    case O60_M_SONY:   return line ? "FILME" : "SONY";
    case O60_M_ERROR:  return line ? "ERREUR" : "RAWLIVE";
    case O60_M_CANCEL: return line ? "ANNULE" : "DEPART";
    case O60_M_FULL:   return line ? "PLEINE" : "CARTE";
#ifdef RL_V61
    case O60_M_APPLIED: return line ? "APPLIQUE" : "REGLAGE";
    case O60_M_LATER:   return line ? "APRES LE CLIP" : "REGLAGE";
#endif
#ifdef RL_V62
    case O60_M_DISP:    return line ? "ATTENDS..." : "ECRAN CHANGE";
#endif
#ifdef RL_V66
    /* v6.6: line 0 padded to 14 letters so that the 15-letter split of o64_line falls between the two words (no B, J, K, X, Z) */
    case O60_M_EVF:     return line ? "RAW A L'ECRAN" : "VISEUR : PAUSE";
    case O60_M_STUCK:   return line ? "RETIRE L'ACCU" : "ETEINS CAMERA.";
#ifdef RL_V71R
    case O71_M_FAIL:    return line ? "AUCUN FICHIER" : "RAW : ECHEC   ";   /* line 0 padded to 14: the split falls between the words */
#endif
#ifdef RL_V712
    case O712_M_MODE:   return line ? "PAS 4K" : "PASSE EN HD 24P";   /* 15 letters: the 15-letter split falls between the lines */
#endif
#ifdef RL_V67
    case O60_M_SLOW:    return line ? o67_slow_line() : "CARTE LENTE : ";
#else
    case O60_M_SLOW:    return line ? "GEOMETRY 720" : "CARTE LENTE : ";
#endif
#endif
    default:           return "";
    }
}
static void mtext_s(o58_mask f, uint32_t x, uint32_t y, const char *s) {
    for (; *s && x + 5u <= O58_BOX_W; s++, x += 6u) {
        const uint8_t *g = o60_glyph(*s);
        if (!g) continue;
        for (uint32_t c = 0; c < 5u; c++)
            for (uint32_t r = 0; r < 7u; r++)
                if (g[c] & (1u << r)) { mset(f, x + c, y + r * 2u); mset(f, x + c, y + r * 2u + 1u); }
    }
}
void o60_msg(const struct o58_cv *cv, uint32_t code) {
    o58_mask f, o;
    for (uint32_t k = 0; k < 2u; k++) {
        mzero(f);
        mtext_s(f, 3u, 10u, o60_line(code, k));
        mdilate(f, o);
        mblit(cv, k ? O58_LINE2_Y : O58_LINE1_Y, f, o, code == O60_M_SONY || code == O60_M_ERROR || code == O60_M_FULL ? O58_RED : O58_WHITE);
    }
}
#endif
#ifdef RL_V64
/* v6.4: one line of small white text (red for alarms) right of Sony's REC / STBY, in an area Sony leaves empty in movie
 * standby and recording (two 92-pixel boxes, 15 letters each) ; REC and the timer are never covered. */
void o64_line(const struct o58_cv *cv, const char *s, uint16_t col) {
    o58_mask f, o;
    uint32_t n = 0;
    while (s[n]) n++;
    for (uint32_t h = 0; h < 2u; h++) {
        char part[O64_HALF + 1u];
        uint32_t k = 0;
        for (uint32_t i = h * O64_HALF; i < n && k < O64_HALF; i++) part[k++] = s[i];
        part[k] = 0;
        mzero(f);
        mtext_s(f, 2u, 10u, part);
        mdilate(f, o);
        mblit_x(cv, O64_MSG_X + h * O58_BOX_W, O58_LINE1_Y, f, o, col);
    }
}
void o64_clear(const struct o58_cv *cv) {
    for (uint32_t y = 0; y < O58_BOX_H; y++)
        for (uint32_t x = 0; x < 2u * O58_BOX_W; x++) px(cv, O64_MSG_X + x, O58_LINE1_Y + y, 0u);
}
/* "LINE1 LINE2" of a state message, or "PAUSE <reason>" ; out holds at least O64_MAX + 1 bytes */
uint32_t o64_text(char *out, uint32_t code, uint32_t pause_kind) {
    uint32_t n = 0;
    const char *a, *b;
#ifdef RL_V66
    if (pause_kind == 4u) { a = o60_line(O60_M_EVF, 0); b = o60_line(O60_M_EVF, 1); }   /* v6.6: eye at the viewfinder */
    else
#endif
    if (pause_kind) { a = "PAUSE"; b = o63_word(pause_kind); }
    else { a = o60_line(code, 0); b = o60_line(code, 1); }
    for (; *a && n < O64_MAX; a++) out[n++] = *a;
    if (*b && n && n < O64_MAX) out[n++] = ' ';
    for (; *b && n < O64_MAX; b++) out[n++] = *b;
    out[n] = 0;
    return n;
}
uint16_t o64_colour(uint32_t code) {
#ifdef RL_V71R
    if (code == O71_M_FAIL) return O58_RED;
#endif
#ifdef RL_V66
    if (code == O60_M_STUCK || code == O60_M_SLOW) return O58_RED;
#endif
    return code == O60_M_SONY || code == O60_M_ERROR || code == O60_M_FULL ? O58_RED : O58_WHITE;
}
#endif
#ifdef RL_V63
const char *o63_word(uint32_t kind) { return kind == 2u ? "CADENCE" : kind == 3u ? "VISEUR" : "ECRAN"; }
void o63_pause(const struct o58_cv *cv, uint32_t secs, uint32_t kind) {
    o58_mask f, o;
    char t[12];
    mzero(f);
    mtext_s(f, 3u, 2u, "PAUSE");
    mtext_s(f, 3u, 18u, o63_word(kind));
    mdilate(f, o);
    mblit(cv, O58_LINE1_Y, f, o, O58_WHITE);
    mzero(f);
    o58_fmt(t, secs);
    mtext(f, O58_TIM_X - O58_LINE1_X, O58_TIM_Y - O58_LINE2_Y, t, 13u);
    mdilate(f, o);
    mblit(cv, O58_LINE2_Y, f, o, O58_WHITE);
}
#endif
#if defined(RL_V71R) || defined(RL_V71K)
void o71_frame(const struct o58_cv *cv, uint32_t secs, uint32_t raw, uint32_t spd) {
    o58_mask f, o;
    char t[12];
    uint32_t n;
    mzero(f);
    mtext(f, O58_REC_X - O58_LINE1_X, O58_REC_Y - O58_LINE1_Y, "REC", 14u);
    mdilate(f, o);
    mblit(cv, O58_LINE1_Y, f, o, O58_RED);
    mzero(f);
    n = o58_fmt(t, secs);
    mtext(f, O58_TIM_X - O58_LINE1_X, O58_TIM_Y - O58_LINE2_Y, t, 13u);
    if (raw && n <= 5u) mtext_s(f, O71_RAW_X, O71_RAW_Y, "RAW");   /* "mm:ss" ends at x 66 with its border */
    mdilate(f, o);
    mblit(cv, O58_LINE2_Y, f, o, O58_WHITE);
    if (spd == 1u || spd == 2u) {
        uint16_t c = spd == 1u ? O71_GREEN : O71_ORANGE;
        for (uint32_t y = 0; y < O71_SQ + 4u; y++)
            for (uint32_t x = 0; x < O71_SQ + 4u; x++) {
                uint32_t in = x >= 2u && x < O71_SQ + 2u && y >= 2u && y < O71_SQ + 2u;
                px(cv, O71_SQ_X - 2u + x, O71_SQ_Y - 2u + y, in ? c : O58_BLACK);
            }
    }
}
#endif
