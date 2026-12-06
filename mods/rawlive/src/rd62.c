/* rd62.c -- RawLive V62 display window and Sony detector (offline, never run on a camera). See rd62.h. */
#include "rd62.h"
#include "rb_core.h"

void rd62_init(struct rd62 *d) {
    d->win = RD62_W_NONE; d->settle = 0; d->why = 0;
    d->t_open = d->t_run0 = d->t_settle0 = 0; d->run = 0;
    d->sony = 0; d->sig_n = 0; d->off_n = 0;
    d->last_s1 = d->last_dial = d->last_rec = d->last_end = 0;
    d->opens = d->stops = d->rearms = 0;
}

static int in_r(uint32_t m, uint32_t lo, uint32_t hi) { return m >= lo && m < hi; }

uint32_t rd62_step(struct rd62 *d, const struct rd62_in *in) {
    uint32_t ev = 0, hard = 0, soft = 0, t = in->t, in24, sig;
    /* ---- triggers ---- */
    if (in->ok5 && in->m5 < RD62_COLLAPSE_MHZ && (!in->recording || t - in->clip_t0 >= RD62_CLIP_GRACE_MS)) hard |= RD62_WHY_COLLAPSE;
    if (in->i37 >= RD62_IRQ37_MIN) hard |= RD62_WHY_IRQ37;
    if (in->s1_ms != d->last_s1) { d->last_s1 = in->s1_ms; soft |= RD62_WHY_S1; }
    if (in->dial_ms != d->last_dial) { d->last_dial = in->dial_ms; soft |= RD62_WHY_DIAL; }
    if (d->last_rec && !in->recording && in->rec_end != d->last_end) soft |= RD62_WHY_CLIPEND;
    d->last_rec = in->recording; d->last_end = in->rec_end;
    if (hard) {
        if (d->win != RD62_W_HARD) {
            ev |= RD62_EV_OPEN; d->opens++; d->t_open = t; d->why = 0;
            if (in->recording) { ev |= RD62_EV_STOP; d->stops++; }
        } else if (d->settle) ev |= RD62_EV_BACK;          /* settle broken: back to reconfiguring */
        d->win = RD62_W_HARD; d->settle = 0; d->run = 0; d->why |= hard | soft;
    } else if (soft) {
        if (d->win == RD62_W_NONE) { ev |= RD62_EV_SOFT; d->win = RD62_W_SOFT; d->t_open = t; d->why = 0; }
        if (d->win == RD62_W_SOFT || !d->settle) d->run = 0;   /* a hard window in settle is not reset by S1 */
        d->why |= soft;
    }
    /* ---- closing: 24p held 1 s (and 2 s more for a hard window) ---- */
    in24 = in->ok5 && in->ok10 && in_r(in->m5, RD62_R24_LO, RD62_R24_HI) && in_r(in->m10, RD62_R24_LO, RD62_R24_HI) && in->i37 == 0;
    if (d->win && !hard && !soft) {
        if (in24) {
            if (!d->run) { d->run = 1; d->t_run0 = t; }
            if (!d->settle && t - d->t_run0 >= RD62_STABLE_MS) {
                if (d->win == RD62_W_SOFT) {
                    d->win = RD62_W_NONE; d->run = 0; ev |= RD62_EV_SOFT_END; d->sig_n = 0;
                    if (d->sony) { d->sony = 0; ev |= RD62_EV_SONY; }
                }
                else { d->settle = 1; d->t_settle0 = t; ev |= RD62_EV_STABLE; if (d->sony) { d->sony = 0; ev |= RD62_EV_SONY; } }
            } else if (d->settle && t - d->t_settle0 >= RD62_SETTLE_MS) {
                d->win = RD62_W_NONE; d->settle = 0; d->run = 0; ev |= RD62_EV_REARM; d->rearms++; d->sig_n = 0;
            }
        } else {
            if (d->settle) ev |= RD62_EV_BACK;
            d->run = 0; d->settle = 0;
        }
    }
    /* ---- Sony films ---- */
    if (in->recording)
        sig = in->ok5 && in->ok10 && in->m5 >= RD62_SONY_LO && in->m10 >= RD62_SONY_LO && in->i37 == 0 && !in->trig_rec &&
              t - in->clip_t0 >= 1500u;
    else
        sig = in->ok10 && in_r(in->m10, RD62_SONY_LO, RD62_SONY_HI) && in->h36 >= RD62_SONY_IRQ36 && in->i37 == 0 &&
              (!in->rec_end || t - in->rec_end >= RD62_END_HOLD_MS);
    if (d->win != RD62_W_NONE) {
        d->sig_n = 0; d->off_n = 0;                        /* frozen */
    } else if (sig) {
        d->off_n = 0;
        if (d->sig_n < RD62_SONY_N) d->sig_n++;
        if (!d->sony && d->sig_n >= RD62_SONY_N) { d->sony = 1; ev |= RD62_EV_SONY; }
    } else {
        d->sig_n = 0;
        if (d->sony && ++d->off_n >= RD62_SONY_OFF_N) { d->sony = 0; d->off_n = 0; ev |= RD62_EV_SONY; }
    }
    return ev;
}

int rd62_rdy(const struct rd62 *d, int rate_known, int cleaned, int rate24) {
    if (d->win == RD62_W_HARD) return RB_RDY_WAIT;
    if (!rate_known || !cleaned) return RB_RDY_WAIT;
    if (rate24) return RB_RDY_OK;
    return d->win == RD62_W_SOFT ? RB_RDY_WAIT : RB_RDY_NOT_24P;
}
