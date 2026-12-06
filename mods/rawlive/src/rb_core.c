/* rb_core.c -- trigger logic of RawLive V57 (offline, never run on a camera). See rb_core.h. */
#include "rb_core.h"

static int rb_is_movie(uint32_t id) { return (id & ~0xfu) == 0x15010040u; }

void rb_init(struct rb_state *s, uint32_t trig, uint32_t now_ms) {
    s->trig = trig <= RB_TRIG_REC ? trig : RB_TRIG_C1;
    s->live = 0; s->presses = 0; s->stop_why = 0;
    s->swallowed = 0; s->passed = 0; s->wd_passes = 0;
    s->last_trig_ms = now_ms - RB_DEBOUNCE_MS; s->last_swallow_ms = now_ms - 2u * RB_ANNOUNCE_MS; s->swallow_release = 0;
    s->recording = 0; s->beat_ms = now_ms; s->seen_presses = 0;
#ifdef RL_V60
    s->prep = 0; s->sony_rec = 0; s->sony_known = 0; s->watch_ms = now_ms; s->prep_t0_ms = now_ms;
    s->passed_sony = 0; s->said_presses = 0;
#endif
#ifdef RL_V62
    s->s1_ms = 0; s->dial_ms = 0; s->pend_ms = 0;
#endif
#ifdef RL_V63
    s->scr_ms = 0;
#endif
#ifdef RL_V64
    s->eye_ms = 0; s->eye_on = 0;
#endif
}

int rb_is_trigger(const struct rb_state *s, uint32_t id) {
    return s->trig == RB_TRIG_REC ? id == RB_MOVIE_PRESS : s->trig == RB_TRIG_C2 ? id == RB_C2_PRESS : id == RB_C1_PRESS;
}

static int sw(struct rb_state *s, uint32_t now_ms) { s->swallowed++; s->last_swallow_ms = now_ms; return RB_SWALLOW; }
static int ps(struct rb_state *s) { s->passed++; return RB_PASS; }

static void count_press(struct rb_state *s, uint32_t now_ms) {
    if ((int32_t)(now_ms - s->last_trig_ms) >= (int32_t)RB_DEBOUNCE_MS) { s->last_trig_ms = now_ms; s->presses++; }
}

/* Hook side. Order matters: gate, then watchdog, so a dead or absent worker gives the camera back to Sony. */
int rb_on_event(struct rb_state *s, uint32_t id, uint32_t now_ms) {
    int rec = s->trig == RB_TRIG_REC;
#ifdef RL_V62
    if (id == RB_S1_PRESS) s->s1_ms = now_ms | 1u;           /* noted for the display window, whatever the state */
    else if (id == RB_EV_MODE_DIAL) s->dial_ms = now_ms | 1u;
#endif
#ifdef RL_V63
    if (id == RB_EV_SCREEN && (int32_t)(now_ms - s->last_swallow_ms) >= (int32_t)RB_ANNOUNCE_MS) s->scr_ms = now_ms | 1u;
#endif
#ifdef RL_V64
    if (RB_IS_EYE(id) && (id & 3u) && (id & 3u) != 3u) {   /* noted, never swallowed: the pause starts before Sony switches */
        uint32_t on = (id & 3u) == 2u;
        if (on != s->eye_on || !s->eye_ms || (int32_t)(now_ms - s->eye_ms) >= 50) { s->eye_on = on; s->eye_ms = now_ms | 1u; }
    }
#endif
#ifdef RL_V60
    if (!s->live) {
        if (!s->prep) return ps(s);
        /* preparing: the watch thread beats (the worker may sit in a card write) ; hard cap on the whole prep */
        if ((int32_t)(now_ms - s->watch_ms) > (int32_t)RB_WATCHDOG_MS ||
            (int32_t)(now_ms - s->prep_t0_ms) > (int32_t)RB_PREP_MAX_MS) { s->wd_passes++; return ps(s); }
        if (rec && rb_is_movie(id)) {
#ifdef RL_V66
            if (s->sony_rec && !(s->eye_ms && s->eye_on)) { if (id == RB_MOVIE_PRESS) s->passed_sony++; return ps(s); }
#else
            if (s->sony_rec) { if (id == RB_MOVIE_PRESS) s->passed_sony++; return ps(s); }   /* Sony films: its REC stops it */
#endif
            if (id == RB_MOVIE_PRESS) count_press(s, now_ms);   /* queued: the clip starts once ready */
            return sw(s, now_ms);
        }
        if (!rec && rb_is_trigger(s, id)) { count_press(s, now_ms); return ps(s); }
        if (rec && id == RB_EV_SCREEN && (int32_t)(now_ms - s->last_swallow_ms) < (int32_t)RB_ANNOUNCE_MS)
            return sw(s, now_ms);
        return ps(s);
    }
    if ((int32_t)(now_ms - s->beat_ms) > (int32_t)RB_WATCHDOG_MS) {
#ifdef RL_V66
        /* v6.6 (audit V64 #2): the press still counts, so the clip stops as soon as the worker answers again */
        if (s->recording && rb_is_trigger(s, id)) count_press(s, now_ms);
#endif
        s->wd_passes++; return ps(s);
    }
#ifdef RL_V66
    /* v6.6 (audit V64 #10): eye at the viewfinder: the 47 Hz there looks like Sony filming ; REC is never Sony's then */
    if (rec && rb_is_movie(id) && s->sony_rec && !(s->eye_ms && s->eye_on)) {
#else
    if (rec && rb_is_movie(id) && s->sony_rec) {
#endif   /* Sony films (never our doing): REC is Sony's, our clip stops */
        if (id == RB_MOVIE_PRESS) { s->passed_sony++; if (s->recording) s->stop_why = RB_WHY_SONYREC; }
        return ps(s);
    }
#else
    if (!s->live) return ps(s);
    if ((int32_t)(now_ms - s->beat_ms) > (int32_t)RB_WATCHDOG_MS) { s->wd_passes++; return ps(s); }
#endif

    if (rec && rb_is_movie(id)) {                  /* REC belongs to RawLive while it is ready, in every mode */
        if (id == RB_MOVIE_PRESS) count_press(s, now_ms);
        return sw(s, now_ms);
    }
    if (!rec && rb_is_trigger(s, id)) { count_press(s, now_ms); return ps(s); }   /* C1 / C2: listened, Sony keeps it */
    if (s->swallow_release && id == s->swallow_release) { s->swallow_release = 0; return sw(s, now_ms); }

    if (s->recording) {
        if (id == RB_EV_MODE_DIAL) { s->stop_why = RB_WHY_DIAL; return ps(s); }   /* the dial moved: cannot be undone */
        if (!rec) {                                /* C1 / C2: nothing swallowed, the gestures that change mode stop */
            if (id == RB_MOVIE_PRESS) s->stop_why = RB_WHY_SONYREC;
            else if (id == RB_MENU_PRESS) s->stop_why = RB_WHY_MENU;
            else if (id == RB_PLAY_PRESS) s->stop_why = RB_WHY_PLAY;
            return ps(s);
        }
        switch (id) {
        case RB_MENU_PRESS: s->stop_why = RB_WHY_MENU; s->swallow_release = RB_MENU_RELEASE; return sw(s, now_ms);
        case RB_PLAY_PRESS: s->stop_why = RB_WHY_PLAY; s->swallow_release = RB_PLAY_RELEASE; return sw(s, now_ms);
        case RB_FN_PRESS:   s->swallow_release = RB_FN_RELEASE; return sw(s, now_ms);   /* no Fn menu mid-clip */
        case RB_S2_PRESS:   s->swallow_release = RB_S2_RELEASE; return sw(s, now_ms);
        case RB_EV_SCREEN:
            if ((int32_t)(now_ms - s->last_swallow_ms) < (int32_t)RB_ANNOUNCE_MS) return sw(s, now_ms);
            return ps(s);
        default: return ps(s);                     /* S1 (AF), touch, wheels, C1, C2, AEL go to Sony */
        }
    }
    if (rec && id == RB_EV_SCREEN && (int32_t)(now_ms - s->last_swallow_ms) < (int32_t)RB_ANNOUNCE_MS)
        return sw(s, now_ms);                      /* announcement of a swallowed REC */
    return ps(s);
}

/* Worker side, called every loop. One command at most per call. */
int rb_poll(struct rb_state *s, uint32_t now_ms, int cleaned, int rate24, int sony_rec, uint32_t *why) {
    uint32_t p = s->presses, w = s->stop_why;
    s->beat_ms = now_ms;
    *why = RB_REF_NONE;
    if (s->recording) {
        if (w) { s->stop_why = 0; s->seen_presses = p; *why = w; return RB_CMD_STOP; }
        if (p != s->seen_presses) { s->seen_presses = p; *why = RB_WHY_TRIG; return RB_CMD_STOP; }
        return RB_CMD_NONE;
    }
    s->stop_why = 0;                               /* a stop asked after the clip ended means nothing */
    if (p == s->seen_presses) return RB_CMD_NONE;
    s->seen_presses = p;                           /* several presses while idle count as one request */
    if (!cleaned)  { *why = RB_REF_NOT_READY; return RB_CMD_REFUSE; }
    if (sony_rec)  { *why = RB_REF_SONY_REC;  return RB_CMD_REFUSE; }
    if (!rate24)   { *why = RB_REF_NOT_24P;   return RB_CMD_REFUSE; }
    return RB_CMD_START;
}

/* After a stop: presses made while the clip was being closed are dropped (a double press does not restart). */
void rb_resync(struct rb_state *s) {
    s->seen_presses = s->presses; s->stop_why = 0;
#ifdef RL_V60
    s->said_presses = s->seen_presses;
#endif
}

#ifdef RL_V60
int rb_poll60(struct rb_state *s, uint32_t now_ms, int rdy, int sony_rec, uint32_t *why) {
    uint32_t p = s->presses, w = s->stop_why, odd;
    s->beat_ms = now_ms;
    *why = RB_REF_NONE;
    if (s->recording) {
        if (w) { s->stop_why = 0; s->seen_presses = p; s->said_presses = p; *why = w; return RB_CMD_STOP; }
        if (sony_rec) { s->seen_presses = p; s->said_presses = p; *why = RB_WHY_SONYREC; return RB_CMD_STOP; }
        if (p != s->seen_presses) { s->seen_presses = p; s->said_presses = p; *why = RB_WHY_TRIG; return RB_CMD_STOP; }
        return RB_CMD_NONE;
    }
    s->stop_why = 0;
    if (p == s->seen_presses) { s->said_presses = p; return RB_CMD_NONE; }
    if (sony_rec) { s->seen_presses = p; s->said_presses = p; *why = RB_REF_SONY_REC; return RB_CMD_REFUSE; }
    odd = (p - s->seen_presses) & 1u;
    if (!odd) { s->seen_presses = p; s->said_presses = p; *why = RB_REF_CANCEL; return RB_CMD_CANCEL; }   /* pressed twice */
    if (rdy == RB_RDY_WAIT) {
        if (s->said_presses == p) return RB_CMD_NONE;
        s->said_presses = p;
#ifdef RL_V62
        s->pend_ms = now_ms;
#endif
        return RB_CMD_PENDING;
    }
    s->seen_presses = p; s->said_presses = p;
    if (rdy == RB_RDY_NOT_CLEAN) { *why = RB_REF_NOT_READY; return RB_CMD_REFUSE; }
    if (rdy == RB_RDY_NOT_24P)   { *why = RB_REF_NOT_24P;   return RB_CMD_REFUSE; }
    return RB_CMD_START;
}
#endif

#ifdef RL_V62
int rb_expire62(struct rb_state *s, uint32_t now_ms, uint32_t max_ms) {
    uint32_t p = s->presses;
    if (s->recording || p == s->seen_presses || s->said_presses != p) return 0;   /* nothing announced as queued */
    if ((int32_t)(now_ms - s->pend_ms) < (int32_t)max_ms) return 0;
    s->seen_presses = p; s->said_presses = p;
    return 1;
}
#endif
