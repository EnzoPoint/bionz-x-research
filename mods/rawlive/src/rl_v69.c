/* rl_v69.c -- RawLive V69, EXPERIMENTAL: RAW capture through the viewfinder (menu "Viseur": Pause | Continu (essai), default
 * Pause = V68 exactly). Included by rl_mod.c after rl_v63.c. Offline, never run on a camera. Analysis: build-v69/NOTE-V69.md.
 *
 * Why V64's viewfinder resume failed (camera 15:31, clip 17), read again:
 *   - the eye event paused at once ; Sony's viewfinder cadence then moved for 1 to 1.5 s (27 -> 49 Hz) ;
 *   - resumed at step 2 (pipeline off, 1 view per 2 id4) after 0.7 s of 45..50 Hz: 2 of the 3 views had Sony's W1 still running
 *     at the next id4 (w1_run_id4 = 1, never seen at 24p nor at S1), lost_busy +3, then Sony dropped to 24..27 Hz with IRQ 36
 *     at 1.1..1.4 per id4 and needed 0.5 to 1 s to come back, even after our disarm ;
 *   - disarmed, the viewfinder cadence is a steady 47.4..48.7 Hz, IRQ 36 2.0 per id4 (14:58) ; at S1 (48 Hz too, same 24p
 *     sensor mode) V62 captured 1 view per 2 id4 for 3.7 s without trouble (C0011).
 *   So the capture disturbs Sony only in the viewfinder mode (ee_frate_mode_by_evf = 1), not at 48 Hz as such. Two causes fit
 *   and the logs cannot split them: (H1) the stub writes the 24p input block (0x1C0 timing, 0x884, 0x11204 size 2008 x 1134,
 *   selectors 0x118 / 0x178) at every prepare, and the viewfinder mode may use other values ; (H2) the viewfinder readout is
 *   faster, W0 (cRAW2 through the RDC) and W1 share the input stream (route 0x10101) and W0 slows W1 past its 20.8 ms job.
 *
 * What V69 does with menu Continu (nothing at all with Pause):
 *   1. probe   at clip start (24p) and once per eye stay in the viewfinder (paused, class EVF held 1 s, eye present 1 s), Linux
 *              reads Sony's input block, selectors, route and the size words (/dev/mem read only, single words, 3 passes 15 ms
 *              apart: the same registers the stub itself reads at every arming, save_regs) ; any register stable in both and
 *              different, or stable in one state only, refuses the viewfinder for this eye stay (H1: we would write 24p values
 *              into Sony's live viewfinder job) ; refused = V68 behaviour (pause until the rear screen) ;
 *   2. settle  rd65 (V69 part): 2 s of EVF class, eye present and unchanged 1.5 s, probe equal ;
 *   3. sparse  resume at step 2 (pipeline off) with a slot token: every FREE slot but one is held by Linux (state HELD, never
 *              prepared by the stub), one slot is given back RD69 div - 2 id4 after the last view start, so at most one view
 *              per `div` Sony jobs: 4 at first (12 views/s), one less after 2 s clean (3: 16 views/s, then 2: 24 views/s), one
 *              more at once on any W1 overrun or W0 busy id4 (up to 6: 8 views/s) ; fewer views when the worker is late ;
 *   4. canary  rd65: 2 W1 overruns in 0.5 s pause (CANARY) ; RATIO, RATIO3, BUSY, LO, HARD, HI, EYE as in V64 ; two failed
 *              viewfinder resumes block until the eye leaves (V67 rule).
 * The stub d20fa002 is unchanged: the token only decides when a FREE slot exists, which the stub already checks before writing
 * anything (prepare: no free slot = nothing written, Sony's W1 runs). */

#define V69_SLOT_HELD   4u            /* Linux only: the stub prepares RL_SLOT_FREE (0) slots only */
#define V69_DIV0        4u
#define V69_DIV_MIN     2u            /* the stub's own step 2 (pipeline off): take and prepare at the same id4 */
#define V69_DIV_MAX     6u
#define V69_RAMP_MS     2000u
#define V69_PROBE_EYE_MS 1000u
#define V69_PROBE_RUN_MS 1000u
#define V69_NPIG        15u
#define V69_N11         4u
#define V69_NAIF        4u
#define V69_N           (V69_NPIG + V69_N11 + V69_NAIF)
/* CamPig0 page 0xF3000: input block, selectors (set registers), route ; page 0xF3011: input size words ; AIF page 0xF3002:
 * W1 words +0x420..+0x42C, logged only (layout of W0 +0x80 supposed, never used to decide) */
static const uint16_t V69_PIG[V69_NPIG] = { 0x100, 0x1C0, 0x884, 0x120, 0x128, 0x1C4, 0x1C8, 0x1D4, 0x1D8, 0x1DC, 0x1E0,
                                            0x118, 0x178, 0x478, 0xC68 };
static const uint16_t V69_P11[V69_N11] = { 0x200, 0x204, 0x208, 0x20C };
static const uint16_t V69_AIF[V69_NAIF] = { 0x420, 0x424, 0x428, 0x42C };
/* registers that decide (input block, selectors, size words): bits 0..12 and 15..18 ; route 13, 14 and AIF 19..22 logged only */
#define V69_GATE_MASK   (0x1fffu | (0xfu << 15))

static uint32_t rd69_evf(void) { return S->v69_on; }

/* one pass over the probe list ; 0xFFFFFFFF where not read */
static void v69_pass(uint32_t *v) {
    uint32_t k;
    long m;
    for (k = 0; k < V69_N; k++) v[k] = 0xffffffffu;
    if ((m = devmem_map(IO_PIG >> 12, DM_RO, 0)) != -1) {
        for (k = 0; k < V69_NPIG; k++) if (dm_rd(m, V69_PIG[k], &v[k])) { v[k] = 0xffffffffu; break; }
        devmem_unmap(m);
    }
    if ((m = devmem_map((IO_PIG + 0x11000u) >> 12, DM_RO, 0)) != -1) {
        for (k = 0; k < V69_N11; k++) if (dm_rd(m, V69_P11[k], &v[V69_NPIG + k])) { v[V69_NPIG + k] = 0xffffffffu; break; }
        devmem_unmap(m);
    }
    if ((m = devmem_map(IO_AIF >> 12, DM_RO, 0)) != -1) {
        for (k = 0; k < V69_NAIF; k++) if (dm_rd(m, V69_AIF[k], &v[V69_NPIG + V69_N11 + k])) { v[V69_NPIG + V69_N11 + k] = 0xffffffffu; break; }
        devmem_unmap(m);
    }
}
/* three passes 15 ms apart: values of the last pass, *stab bit k = the three passes agree and were read */
static void v69_probe(uint32_t *v, uint32_t *stab) {
    uint32_t a[V69_N], b[V69_N], k, s = 0;
    v69_pass(a); sleep_ms(15); S->rb.beat_ms = now_ms32();
    v69_pass(b); sleep_ms(15); S->rb.beat_ms = now_ms32();
    v69_pass(v);
    for (k = 0; k < V69_N; k++) if (a[k] == b[k] && b[k] == v[k] && v[k] != 0xffffffffu) s |= 1u << k;
    *stab = s;
    S->v69_probes++;
}
static void v69_probe_line(const char *tag, const uint32_t *v, uint32_t stab) {
    lbuf l; uint32_t k;
    l.n = 0; ls(&l, tag); lkv(&l, "clip", S->clip_id); lkx(&l, "stab", stab);
    for (k = 0; k < V69_N; k++) {
        if (k == 9u || k == 18u) { lflush(&l); l.n = 0; ls(&l, tag); ls(&l, "_"); lu(&l, k); }
        lkx(&l, "v", v[k]);
    }
    lflush(&l);
}
/* 0 = same, else mask of the deciding registers that differ or are stable in one state only */
static uint32_t v69_diff(const uint32_t *r, uint32_t rs, const uint32_t *e, uint32_t es) {
    uint32_t k, d = 0;
    for (k = 0; k < V69_N; k++) {
        uint32_t bit = 1u << k;
        if (!(V69_GATE_MASK & bit)) continue;
        if ((rs & bit) != (es & bit)) d |= bit;
        else if ((rs & bit) && r[k] != e[k]) d |= bit;
    }
    return d;
}

/* clip start (worker, before the first arming): menu read, 24p reference */
static void v69_clip_start(void) {
    S->v69_on = S->cfg[CFG_VIS] == 1u ? 1u : 0u;
    S->v69_gate = 0; S->v69_gate_eye = 0; S->v69_refused = 0; S->v69_tokens = 0; S->v69_thr_on = 0; S->v69_held = 0;
    S->v69_div = V69_DIV0; S->v69_downs = 0; S->v69_ramps = 0; S->v69_thr_views = 0; S->v69_ref_ok = 0;
    if (!S->v69_on) return;
    v69_probe(S->v69_ref, &S->v69_ref_stab);
    S->v69_ref_ok = 1;
    v69_probe_line("v69_ref", S->v69_ref, S->v69_ref_stab);
}

/* paused turn: once per eye stay, when Sony's viewfinder cadence has held 1 s, compare with the 24p reference */
static void v69_paused_turn(void) {
    uint32_t t = now_ms32(), e[V69_N], es, d;
    if (!S->v69_on) return;
    if (S->v69_gate && S->v69_gate_eye != S->rb.eye_ms) S->v69_gate = 0;   /* a new eye event: probe again */
    if (S->v69_gate || !S->v69_ref_ok || !S->rb.eye_on || !S->rb.eye_ms || t - S->rb.eye_ms < V69_PROBE_EYE_MS) return;
    if (!S->v63_rd.run || S->v63_rd.run_cls != RD64_C_EVF || t - S->v63_rd.t_run0 < V69_PROBE_RUN_MS) return;
    S->v69_gate_eye = S->rb.eye_ms;
    v69_probe(e, &es);
    d = v69_diff(S->v69_ref, S->v69_ref_stab, e, es);
    v69_probe_line("v69_evf", e, es);
    if (S->v69_gate_eye != S->rb.eye_ms) { S->v69_gate = 0; return; }        /* the eye moved during the probe */
    DMB();
    S->v69_gate = d ? 2u : 1u;
    if (d) S->v69_refused++;
    { lbuf l; l.n = 0; ls(&l, "v69_gate"); lkv(&l, "clip", S->clip_id); lkv(&l, "ok", d == 0u); lkx(&l, "diff", d);
      lkx(&l, "ref_stab", S->v69_ref_stab); lkx(&l, "evf_stab", es); lkv(&l, "eye_ago", t - S->rb.eye_ms); lflush(&l); }
    if (d) say("RawLive : viseur, reglages Sony differents, prise RAW en pause jusqu a l ecran.");
}

static void v69_unhold(rl_shared *sh) {
    uint32_t i;
    for (i = 0; i < S->nslots && i < RL_MAX_SLOTS; i++) if (sh->slot_state[i] == V69_SLOT_HELD) sh->slot_state[i] = RL_SLOT_FREE;
    DMB();
    S->v69_held = 0;
}

/* every clip turn not paused: slot token in the viewfinder (see the head of this file) */
static void v69_throttle(uint64_t t) {
    rl_shared *sh = S->sh;
    uint32_t i, ms = (uint32_t)rl_udiv64(t, 1000u), cur = sh->cur_slot, active;
    active = S->v69_on && S->v64_step == 2u && S->v63_rd.arm_cls == RD64_C_EVF && !S->v64_s1 && !S->v63_paused && sh->arm;
    if (!active) {
        if (S->v69_held) v69_unhold(sh);
        if (S->v69_thr_on) { S->v69_thr_on = 0; log1("v69_thr_off", S->v69_div); }
        return;
    }
    if (!S->v69_thr_on) {
        S->v69_thr_on = 1; S->v69_armed_rel = sh->frames_armed; S->v69_seq_start = sh->seq; S->v69_tok_out = 0;
        S->v69_lb0 = sh->lost_busy; S->v69_w1b0 = sh->v53_w1b; S->v69_t_ok = ms; S->v69_armed0 = sh->frames_armed;
        { lbuf l; l.n = 0; ls(&l, "v69_thr_on"); lkv(&l, "div", S->v69_div); lkv(&l, "seq", sh->seq); lkv(&l, "armed", sh->frames_armed); lflush(&l); }
    }
    /* every FREE slot is held, except the stub's current one (never touched) */
    for (i = 0; i < S->nslots && i < RL_MAX_SLOTS; i++)
        if (i != cur && sh->slot_state[i] == RL_SLOT_FREE && !(S->v69_tok_out && i == S->v69_tok_slot)) { sh->slot_state[i] = V69_SLOT_HELD; S->v69_held = 1; }
    /* feedback: W0 busy at an id4 or W1 overrun -> one view less per Sony job at once ; 2 s clean -> one more */
    if (sh->lost_busy != S->v69_lb0 || sh->v53_w1b != S->v69_w1b0) {
        S->v69_lb0 = sh->lost_busy; S->v69_w1b0 = sh->v53_w1b; S->v69_t_ok = ms;
        if (S->v69_div < V69_DIV_MAX) { S->v69_div++; S->v69_downs++; log1("v69_thr_down", S->v69_div); }
    } else if (ms - S->v69_t_ok >= V69_RAMP_MS && S->v69_div > V69_DIV_MIN) {
        S->v69_div--; S->v69_ramps++; S->v69_t_ok = ms; log1("v69_thr_up", S->v69_div);
    }
    /* token consumed (a view started since the release): the next one waits div - 2 id4 from here */
    if (sh->frames_armed != S->v69_armed_rel) { S->v69_armed_rel = sh->frames_armed; S->v69_seq_start = sh->seq; S->v69_tok_out = 0; }
    if (!S->v69_tok_out && sh->seq - S->v69_seq_start + 2u >= S->v69_div) {
        for (i = 0; i < S->nslots && i < RL_MAX_SLOTS; i++) if (i != cur && sh->slot_state[i] == V69_SLOT_HELD) break;
        if (i < S->nslots && i < RL_MAX_SLOTS) {
            DMB(); sh->slot_state[i] = RL_SLOT_FREE; DMB();
            S->v69_tok_slot = i; S->v69_tok_out = 1; S->v69_tokens++;
        }
    }
    S->v69_thr_views = sh->frames_armed - S->v69_armed0;
}

static void v69_clip_end_line(void) {
    if (!S->v69_on) return;
    { lbuf l; l.n = 0; ls(&l, "v69_clip"); lkv(&l, "clip", S->clip_id); lkv(&l, "evf_resumes", S->v63_rd.evf_resumes);
      lkv(&l, "canary", S->v63_rd.canary_n); lkv(&l, "gate_wait", S->v63_rd.gate_wait); lkv(&l, "gate", S->v69_gate);
      lkv(&l, "refused", S->v69_refused); lkv(&l, "probes", S->v69_probes); lkv(&l, "tokens", S->v69_tokens);
      lkv(&l, "div", S->v69_div); lkv(&l, "downs", S->v69_downs); lkv(&l, "ramps", S->v69_ramps); lkv(&l, "thr_views", S->v69_thr_views);
      lkv(&l, "w1b", S->sh->v53_w1b); lflush(&l); }
}
