/* rl_v60.c -- RawLive V60: instant and foolproof trigger. Included by rl_mod.c (RL_V60 only), after rl_v58.c.
 * Offline, never run on a camera yet.
 *
 * Camera 06/12 12:38 (V58.1): REC pressed before "ready" went to Sony, which filmed ; the next press, meant to stop
 * Sony, started a RAW clip while Sony was still filming. The log showed that a Sony recording in HD 24p doubles the
 * id4 rate (47-48 Hz instead of 23-26 Hz) and IRQ 36 (95/s instead of about 48/s), while IRQ 37 does not move.
 *
 *   - watch thread (from rl_on to rl_off, every 100 ms): IRQ 36 over 0.5 s, id4 over 1 s and 0.5 s once the F2 hook
 *     counts ; "Sony films" = id4 in 45..50 Hz or IRQ 36 >= 80/s when no RAW clip runs ; during a RAW clip (mode B
 *     makes IRQ 36 reach 83/s and id4 35-36 Hz) only id4 >= 45 Hz for 1 s ; 1 s of hold-off after a clip ;
 *     it also beats for the push hook while the worker prepares, and shows / hides the screen messages ;
 *   - card test once per boot: result kept in /tmp_bt/mods/rawlive_card.txt (RAM, gone at reboot) with the card's
 *     Fsys_GetFreeSpace words (free count excepted) ; another card = a new test ;
 *   - screen messages in the REC / timer boxes through the PPF hook (small font, rl_osd58.c o60_msg) ;
 *   - PPF job descriptors: the first V60_PD_N distinct (dst, size, flags) are noted by the hook, read only, and
 *     logged by the worker ; 640 x 480 RGBA4444 copies towards another plane than OSD A / B (movie mode) are
 *     learned as dynamic OSD planes (FilmSimulations' dyn_osd_pa) and drawn on as OSD A / B. */

#define V60_CARD_FILE   "/tmp_bt/mods/rawlive_card.txt"
#define V60_CARD_MAGIC  0x30364c52u   /* "RL60" */

/* Field offsets of rl_state for the offline Unicorn test only (build-v60/test_v60_unicorn.py). */
__attribute__((used)) const uint32_t rl_v60_offsets[8] = {
    __builtin_offsetof(rl_state, v60_pd_n), __builtin_offsetof(rl_state, v60_pd), __builtin_offsetof(rl_state, v60_dyn_n),
    __builtin_offsetof(rl_state, v60_dyn_pa), __builtin_offsetof(rl_state, v60_msg), __builtin_offsetof(rl_state, v58_show),
    __builtin_offsetof(rl_state, v60_dynjobs), sizeof(rl_state) };

/* ---- screen messages ---- */
static void v60_msg(uint32_t code, uint32_t ms, const char *txt) {
    if (txt) say(txt);
#ifdef RL_V64
    /* v6.4: messages shown 2 s ; states kept while true: Sony films, start queued, waiting for a stable screen or 24p */
#ifdef RL_V66
#if defined(RL_V71R) && defined(RL_V712)
    /* v7.1.2: "PASSE EN HD 24P / PAS 4K" kept (ms 0) at ON, 4 s at a clip start */
    if (code != V60_M_SONY && code != V60_M_PREP && code != V66_M_STUCK &&
        !((code == V62_M_DISP || code == V60_M_24P || code == V60_M_FULL || code == V712_M_MODE) && !ms) &&
        (!ms || ms > V64_MSG_MS) && !((code == V66_M_SLOW || code == V66_M_EVF || code == V71_M_FAIL || code == V712_M_MODE) && ms <= 4000u))
        ms = V64_MSG_MS;
#elif defined(RL_V71R)
    if (code != V60_M_SONY && code != V60_M_PREP && code != V66_M_STUCK && !((code == V62_M_DISP || code == V60_M_24P || code == V60_M_FULL) && !ms) &&
        (!ms || ms > V64_MSG_MS) && !((code == V66_M_SLOW || code == V66_M_EVF || code == V71_M_FAIL) && ms <= 4000u)) ms = V64_MSG_MS;
#else
    if (code != V60_M_SONY && code != V60_M_PREP && code != V66_M_STUCK && !((code == V62_M_DISP || code == V60_M_24P || code == V60_M_FULL) && !ms) &&
        (!ms || ms > V64_MSG_MS) && !((code == V66_M_SLOW || code == V66_M_EVF) && ms <= 4000u)) ms = V64_MSG_MS;
#endif
#else
    if (code != V60_M_SONY && code != V60_M_PREP && !((code == V62_M_DISP || code == V60_M_24P) && !ms) && (!ms || ms > V64_MSG_MS)) ms = V64_MSG_MS;
#endif
#endif
    S->v60_msg_until = ms ? now_ms32() + ms : 0u;
    DMB();
    S->v60_msg = code;
}
static void v60_msg_clear(uint32_t code) { if (!code || S->v60_msg == code) { S->v60_msg = 0; S->v60_msg_until = 0; } }

/* ---- watch thread ---- */
static uint32_t v60_mhz(uint32_t dc, uint32_t dms) { return dms ? (uint32_t)rl_udiv64((uint64_t)dc * 1000000u, dms) : 0u; }
#ifdef RL_V62
static void v62_watch_detect(uint32_t t, uint32_t ok5, uint32_t m5, uint32_t ok10, uint32_t m10, uint32_t h36, uint32_t i37) {
    struct rd62_in in;
    uint32_t ev, sr;
    in.t = t; in.ok5 = ok5; in.m5 = m5; in.ok10 = ok10; in.m10 = m10; in.h36 = h36; in.i37 = i37;
    in.s1_ms = S->rb.s1_ms; in.dial_ms = S->rb.dial_ms;
    in.recording = S->rb.recording; in.clip_t0 = S->v60_clip_t0_ms; in.rec_end = S->v60_rec_end_ms;
    in.trig_rec = S->rb.trig == RB_TRIG_REC;
#ifdef RL_V63
    /* v6.3: paused clip = nothing armed, the display may sit at 47 Hz (viewfinder, S1): no mid-clip "Sony films" (C1 / C2) ;
     * a REC press with C1 / C2 still ends the clip through the hook */
    if (S->v63_paused) in.trig_rec = 1;
#endif
    ev = rd62_step(&S->v62_rd, &in);
    S->v62_t_open = S->v62_rd.t_open; DMB();
    S->v62_win = S->v62_rd.win;
    sr = S->v62_rd.sony;
#if defined(RL_V64)
    {   /* v6.4: rd64 in place of rd63: no pause on the screen announcement, eye events, step 2 in the viewfinder and at S1 */
        struct rd64_in q;
        uint32_t e4;
        q.t = t; q.recording = in.recording; q.paused = S->v63_paused; q.t_arm = S->v63_t_arm_ms; q.resumed = S->v63_resumed;
        q.step = S->v64_step == 2u ? 2u : 1u;
        q.ok3 = S->v64_ok3; q.m3 = S->v64_m3; q.ok5 = ok5; q.m5 = m5; q.ok10 = ok10; q.m10 = m10; q.h36 = h36; q.i37 = i37;
        q.h36_3 = S->v64_h36_3;
        q.lost_busy = S->sh ? S->sh->lost_busy : 0u; q.scr_ms = S->rb.scr_ms; q.s1_ms = S->rb.s1_ms;
        q.eye_ms = S->rb.eye_ms; q.eye_on = S->rb.eye_on;
#ifdef RL_V65
        {   /* v6.5: rd65 (EVF settle 1.3 s, slow cycle instead of BUSY in the viewfinder, dip with the eye kept) */
            struct rd65_in q5;
            q5.b = q; q5.armed = S->sh ? S->sh->frames_armed : 0u;
#ifdef RL_V69
            q5.w1b = S->sh ? S->sh->v53_w1b : 0u; q5.evf_gate = S->v69_gate;
#endif
            e4 = rd65_step(&S->v63_rd, &q5);
            S->v65_slow = S->v63_rd.slow;
            if (e4 & (RD65_EV_SLOW_ON | RD65_EV_SLOW_OFF | RD65_EV_DIP | RD64_EV_PAUSE | RD64_EV_RESUME_OK)) {
                lbuf l; l.n = 0; ls(&l, "v65_watch");
                ls(&l, (e4 & RD64_EV_PAUSE) ? " ev=pause" : (e4 & RD64_EV_RESUME_OK) ? " ev=resume" : (e4 & RD65_EV_SLOW_ON) ? " ev=slow_on" :
                       (e4 & RD65_EV_SLOW_OFF) ? " ev=slow_off" : " ev=dip");
                lkx(&l, "why", S->v63_rd.why); lkv(&l, "slow", S->v63_rd.slow); lkx(&l, "sw", S->v63_rd.slow_why);
                lkv(&l, "dlb", S->v63_rd.dlb); lkv(&l, "darm", S->v63_rd.darm); lkv(&l, "need", S->v63_rd.run_need);
                lkv(&l, "acls", S->v63_rd.arm_cls); lkv(&l, "step", q.step); lkv(&l, "eye", q.eye_on);
                lkv(&l, "m3", q.m3); lkv(&l, "m5", m5); lkv(&l, "q3", q.h36_3); lkv(&l, "q5", h36); lkv(&l, "lb", q.lost_busy); lflush(&l);
            }
        }
#else
        e4 = rd64_step(&S->v63_rd, &q);
#endif
        S->v63_why = S->v63_rd.why; S->v64_resume_step = S->v63_rd.resume_step; DMB();
        S->v64_s1 = S->v63_rd.s1;
#if defined(RL_V71S) && defined(RL_V712)
        /* v7.1.2 (audit V71 R3): cut on the level, not on the event: at every step while the S1 step 2 holds, clip open and not
         * paused, a pipeline found on (the worker may have put 1 just after reading v64_s1 = 0) is put off here ; the counter
         * counts only the real cuts (pipeline found on) */
        if (S->v63_rd.s1 && q.recording && !q.paused && S->sh && S->sh->v55_pipe) { S->sh->v55_pipe = 0u; DSB(); S->v711_wt_s1_offs++; }
#elif defined(RL_V71S)
        /* v7.1.1 (audit V71 #2): an S1 step 2 (press seen, or id4 back at 30 Hz within 3 s) cuts the pipeline here at once, one
         * word as the push hook does, not at the worker's next turn, which may sit in a card write for seconds ; the worker
         * does the bookkeeping (v55_pipe_ctl, "switched off by the push hook") */
        if ((e4 & RD64_EV_S1) && q.recording && !q.paused && S->sh) { S->sh->v55_pipe = 0u; DSB(); S->v711_wt_s1_offs++; }
#endif
        S->v63_req = S->v63_rd.req; S->v63_resume_ok = S->v63_rd.resume_ok;
#ifdef RL_V66
        /* v6.6 (audit V64 #1): the pause is executed here at once (pipeline off, arm = 0), not at the worker's next turn,
         * which may sit in a card write for seconds ; the worker does the bookkeeping (v63_pause) */
        if ((e4 & RD64_EV_PAUSE) && q.recording && !q.paused && S->sh) {
            S->sh->v55_pipe = 0u; DMB(); S->sh->arm = 0; DSB();
            S->v66_ext_dis = 1; S->v66_wt_dis++;
        }
#endif
        if (q.paused) S->v63_kind = S->v63_rd.kind;
        if (e4 & RD64_EV_EYE) v64_eye_seen();     /* direct drawing forbidden, learned planes forgotten (K3) */
        if (e4) {
            lbuf l; l.n = 0; ls(&l, "v64_watch");
            ls(&l, (e4 & RD64_EV_PAUSE) ? " ev=pause_asked" : (e4 & RD64_EV_RESUME_OK) ? " ev=resume_ok" : (e4 & RD64_EV_BLOCK) ? " ev=blocked" :
                   (e4 & RD64_EV_UNBLOCK) ? " ev=unblocked" : (e4 & RD64_EV_RUN_BROKEN) ? " ev=run_broken" : (e4 & RD64_EV_S1) ? " ev=s1_step2" :
                   (e4 & RD64_EV_S1_END) ? " ev=s1_end" : (e4 & RD64_EV_EYE) ? " ev=eye" : (e4 & RD64_EV_SCREEN) ? " ev=screen_seen" : " ev=kind");
            /* short keys (240-byte line): m3 / m5 / m10 id4 mHz over 0.3 / 0.5 / 1 s, q3 / q5 IRQ 36 per s, lb lost_busy */
            lkx(&l, "evs", e4); lkx(&l, "why", S->v63_rd.why); lkv(&l, "kind", S->v63_rd.kind); lkv(&l, "fail", S->v63_rd.fail_n);
            lkv(&l, "step", q.step); lkv(&l, "rstep", S->v63_rd.resume_step); lkv(&l, "s1", S->v63_rd.s1);
            lkv(&l, "eye", q.eye_on); lkv(&l, "eye_ago", q.eye_ms ? t - q.eye_ms : 0xffffffffu);
            lkv(&l, "m3", q.m3); lkv(&l, "m5", m5); lkv(&l, "m10", m10); lkv(&l, "q3", q.h36_3); lkv(&l, "q5", h36); lkv(&l, "i37", i37);
            lkv(&l, "lb", q.lost_busy); lkv(&l, "paused", q.paused); lkv(&l, "ms_arm", t - q.t_arm); lflush(&l);
        }
    }
#elif defined(RL_V63)
    {   /* v6.3: the clip is paused, not stopped (rd62's STOP is one of rd63's triggers through its own HARD copy) */
        struct rd63_in q;
        uint32_t e3;
        q.t = t; q.recording = in.recording; q.paused = S->v63_paused; q.t_arm = S->v63_t_arm_ms; q.resumed = S->v63_resumed;
        q.ok5 = ok5; q.m5 = m5; q.ok10 = ok10; q.m10 = m10; q.h36 = h36; q.i37 = i37;
        q.lost_busy = S->sh ? S->sh->lost_busy : 0u; q.scr_ms = S->rb.scr_ms;
        e3 = rd63_step(&S->v63_rd, &q);
        S->v63_why = S->v63_rd.why; DMB();
        S->v63_req = S->v63_rd.req; S->v63_resume_ok = S->v63_rd.resume_ok;
        if (q.paused) S->v63_kind = S->v63_rd.kind;
        if (e3) {
            lbuf l; l.n = 0; ls(&l, "v63_watch");
            ls(&l, (e3 & RD63_EV_PAUSE) ? " ev=pause_asked" : (e3 & RD63_EV_RESUME_OK) ? " ev=resume_ok" : (e3 & RD63_EV_BLOCK) ? " ev=blocked" :
                   (e3 & RD63_EV_UNBLOCK) ? " ev=unblocked" : (e3 & RD63_EV_RUN_BROKEN) ? " ev=run_broken" : " ev=kind");
            lkx(&l, "evs", e3); lkx(&l, "why", S->v63_rd.why); lkv(&l, "kind", S->v63_rd.kind); lkv(&l, "fail_n", S->v63_rd.fail_n);
            lkv(&l, "id4_mhz_hs", m5); lkv(&l, "id4_mhz_1s", m10); lkv(&l, "irq36_hs", h36); lkv(&l, "irq37_hs", i37);
            lkv(&l, "lost_busy", q.lost_busy); lkv(&l, "paused", q.paused); lkv(&l, "ms_arm", t - q.t_arm); lflush(&l);
        }
    }
#else
    if (ev & RD62_EV_STOP) { S->rb.stop_why = RB_WHY_DISP; DMB(); }   /* the worker's clip loop stops at its next turn */
#endif
    S->v62_i37 = i37;
    if (ev & (RD62_EV_OPEN | RD62_EV_SOFT | RD62_EV_STABLE | RD62_EV_REARM | RD62_EV_SOFT_END | RD62_EV_BACK)) {
        lbuf l; l.n = 0;
        ls(&l, (ev & RD62_EV_REARM) ? "v62_rearm" : "v62_disp_switch");
        ls(&l, (ev & RD62_EV_OPEN) ? " ev=open_hard" : (ev & RD62_EV_SOFT) ? " ev=open_soft" : (ev & RD62_EV_STABLE) ? " ev=stable_24p" :
               (ev & RD62_EV_REARM) ? " ev=rearm" : (ev & RD62_EV_SOFT_END) ? " ev=soft_end" : " ev=settle_broken");
        lkv(&l, "win", S->v62_rd.win); lkx(&l, "why", S->v62_rd.why); lkv(&l, "ms_open", t - S->v62_rd.t_open);
        lkv(&l, "id4_mhz_hs", m5); lkv(&l, "id4_mhz_1s", m10); lkv(&l, "irq36_hs", h36); lkv(&l, "irq37_hs", i37);
        lkv(&l, "raw_clip", in.recording); lkv(&l, "stop", (ev & RD62_EV_STOP) ? 1u : 0u); lkv(&l, "sony", sr);
        lkv(&l, "live", S->rb.live); lkv(&l, "opens", S->v62_rd.opens); lflush(&l);
    }
#ifndef RL_V63
    if (ev & RD62_EV_STOP) v60_msg(V62_M_DISP, V62_DISP_MSG_MS, "RawLive : ecran change (viseur ou ecran), prise RAW arretee.");
#endif
    if ((ev & RD62_EV_REARM) && S->rb.live && !S->rb.recording) {
        if (((S->rb.presses - S->rb.seen_presses) & 1u) == 0u) v60_msg(V60_M_READY, V60_RDY_MS, "RawLive : ecran stable, pret.");
        else v60_msg_clear(V62_M_DISP);
    }
#ifdef RL_V67
    /* v6.7 (audit V66 #3): the eye test comes first: with the eye at the viewfinder the 47 Hz there is never Sony filming,
     * "SONY FILME" is never posted and any such message is cleared */
    if (S->rb.eye_ms && S->rb.eye_on) {
        if (sr) { sr = 0; S->v67_sony_eye++; }
        v60_msg_clear(V60_M_SONY);
    }
#endif
    if ((ev & RD62_EV_SONY) || !S->rb.sony_known) {
        lbuf l; l.n = 0; ls(&l, "v62_sony_detect"); lkv(&l, "films", sr); lkv(&l, "id4_mhz_1s", m10); lkv(&l, "id4_mhz_hs", m5);
        lkv(&l, "irq36_hs", h36); lkv(&l, "irq37_hs", i37); lkv(&l, "id4_ok", ok10); lkv(&l, "win", S->v62_rd.win);
        lkv(&l, "raw_clip", in.recording); lkv(&l, "trig_rec", in.trig_rec); lkv(&l, "prep", S->rb.prep); lkv(&l, "live", S->rb.live); lflush(&l);
        if (sr && (S->rb.live || S->rb.prep)) v60_msg(V60_M_SONY, 0u, "RawLive : Sony filme. REC arrete son film.");
        else if (!sr) v60_msg_clear(V60_M_SONY);
    }
#if defined(RL_V66) && !defined(RL_V67)
    if (sr && S->rb.eye_ms && S->rb.eye_on) {     /* v6.6 (audit V64 #10): the viewfinder's 47 Hz is not Sony filming */
        sr = 0;
        if (S->rb.sony_rec) v60_msg_clear(V60_M_SONY);
    }
#endif
    S->rb.sony_rec = sr;
    DMB();
    S->rb.sony_known = 1;
}
#endif
#ifdef RL_V71R
/* v7.1: recording that fails silently (REC shown, nothing written): clip open, capture armed and not paused, the worker outside
 * any card write and not draining, the clip older than 2 s, and no new file for V71_SILENT_MS. Then the screen says so (red,
 * 4 s) and the worker ends the clip (why 14) with Sony's stop beep. Once per clip ; nothing written anywhere from here. */
static void v71_silent_watch(uint32_t t) {
    uint32_t f = S->files_ok, a;
    if (!S->rb.recording || S->v71_fail) return;
#ifdef RL_V712
    /* v7.1.2 (audit V71 R4): a sample inside a card write of the worker (views or sound) waits: nothing reset, nothing counted ;
     * the decision counts the samples taken outside card writes since the last file (10 = 1 s, 30 = 3 s) */
    if (S->v66_busy_ms) return;
    if (f != S->v71_files0 || S->v63_paused || S->v67_drain || !S->sh || !S->sh->arm || t - S->v60_clip_t0_ms < V71_SILENT_T0) {
        S->v71_files0 = f; S->v71_file_ms = t; S->v71_armed0 = S->sh ? S->sh->frames_armed : 0u; S->v71_idle_n = 0; return;
    }
    S->v71_idle_n++;
    a = S->sh->frames_armed - S->v71_armed0;
    if (!((S->v71_idle_n >= V712_SILENT_N && a >= V71_SILENT_VIEWS) || S->v71_idle_n >= V712_SILENT_ALL_N)) return;
#else
    if (f != S->v71_files0 || S->v63_paused || S->v66_busy_ms || S->v67_drain || !S->sh || !S->sh->arm ||
        t - S->v60_clip_t0_ms < V71_SILENT_T0) { S->v71_files0 = f; S->v71_file_ms = t; S->v71_armed0 = S->sh ? S->sh->frames_armed : 0u; return; }
    a = S->sh->frames_armed - S->v71_armed0;
    /* views started but none written for 1 s (worker side), or nothing at all for 3 s while armed (capture side) */
    if (!((t - S->v71_file_ms >= V71_SILENT_MS && a >= V71_SILENT_VIEWS) || t - S->v71_file_ms >= V71_SILENT_ALL_MS)) return;
#endif
    S->v71_fail = 1; S->v71_fail_n++;
    { lbuf l; l.n = 0; ls(&l, "v71_silent_fail"); lkv(&l, "clip", S->clip_id); lkv(&l, "ms_no_file", t - S->v71_file_ms);
      lkv(&l, "files", f); lkv(&l, "armed", S->sh->frames_armed); lkv(&l, "lost_ring", S->sh->lost_ring); lkv(&l, "state", S->sh->state); lflush(&l); }
    v60_msg(V71_M_FAIL, 4000u, "RawLive : prise RAW en echec, aucun fichier ecrit. Clip arrete.");
}
#endif
static void v60_watch_step(void) {
#ifdef RL_V62
    uint32_t q37s[1];
    uint32_t t = now_ms32(), n = S->v60_si, i = n % V60_NS, q = irq_count2(36, 37, q37s), c = 0, cv = 0, sr;
#else
    uint32_t t = now_ms32(), n = S->v60_si, i = n % V60_NS, q = irq_count(36), c = 0, cv = 0, sr;
#endif
    if (S->sh && S->patched) { c = S->sh->calls_target; cv = 1u; }
    S->v60_s_ms[i] = t; S->v60_s_q36[i] = q; S->v60_s_c[i] = c; S->v60_s_cv[i] = cv;
#ifdef RL_V62
    S->v62_s_q37[i] = q37s[0];
#endif
    S->v60_si = ++n;
    S->rb.watch_ms = t;
#ifdef RL_V71R
    v71_silent_watch(t);
#endif
#ifdef RL_V66
    /* v6.6 (audit V64 #2): the worker is alive inside a card write (2.45 s seen): the key watchdog is fed from here, up to 15 s */
    if (S->rb.live && v66_may_beat(S->worker_alive, S->v66_busy_ms, t)) S->rb.beat_ms = t;
#endif
#ifdef RL_V62
    if (n >= 6u) {
        uint32_t j5 = (n - 6u) % V60_NS, j10 = n >= 11u ? (n - 11u) % V60_NS : j5;
        uint32_t d5 = t - S->v60_s_ms[j5], d10 = t - S->v60_s_ms[j10];
        uint32_t ok5 = cv && S->v60_s_cv[j5] && d5 >= 300u, ok10 = cv && S->v60_s_cv[j10] && d10 >= 300u;
        uint32_t h36 = v60_mhz(q - S->v60_s_q36[j5], d5) / 1000u, i37 = q37s[0] - S->v62_s_q37[j5];
        uint32_t m5 = ok5 ? v60_mhz(c - S->v60_s_c[j5], d5) : 0u, m10 = ok10 ? v60_mhz(c - S->v60_s_c[j10], d10) : 0u;
        S->v60_irq36_hs = h36; S->v60_id4_mhz = m10; S->v60_id4_ok = ok10;
#ifdef RL_V64
        {   /* v6.4: 0.3 s window (3 samples) for the quick resume and the IRQ 36 per id4 rule of ETUDE-BASCULE-VISEUR */
            uint32_t j3 = (n - 4u) % V60_NS, d3 = t - S->v60_s_ms[j3], ok3 = cv && S->v60_s_cv[j3] && d3 >= 200u;
            S->v64_ok3 = ok3; S->v64_m3 = ok3 ? v60_mhz(c - S->v60_s_c[j3], d3) : 0u;
            S->v64_h36_3 = v60_mhz(q - S->v60_s_q36[j3], d3) / 1000u;
        }
#endif
        v62_watch_detect(t, ok5, m5, ok10, m10, h36, i37);
    }
    if (0) {
#else
    if (n >= 6u) {
#endif
        uint32_t j5 = (n - 6u) % V60_NS, j10 = n >= 11u ? (n - 11u) % V60_NS : j5;
        uint32_t d5 = t - S->v60_s_ms[j5], d10 = t - S->v60_s_ms[j10];
        uint32_t ok5 = cv && S->v60_s_cv[j5] && d5 >= 300u, ok10 = cv && S->v60_s_cv[j10] && d10 >= 300u;
        uint32_t h36 = v60_mhz(q - S->v60_s_q36[j5], d5) / 1000u;
        uint32_t m5 = ok5 ? v60_mhz(c - S->v60_s_c[j5], d5) : 0u, m10 = ok10 ? v60_mhz(c - S->v60_s_c[j10], d10) : 0u;
        S->v60_irq36_hs = h36; S->v60_id4_mhz = m10; S->v60_id4_ok = ok10;
        sr = S->rb.sony_rec;
        if (S->rb.recording) {             /* RAW clip: id4 only (mode B: IRQ 36 up to 83/s, id4 35-36 Hz) */
            if (t - S->v60_clip_t0_ms >= 1500u) {
                S->v60_hi_n = (ok5 && m5 >= V60_SONY_LO) ? S->v60_hi_n + 1u : 0u;
                sr = S->v60_hi_n >= 5u;
            }
        } else if (t - S->v60_rec_end_ms >= 1000u || !S->v60_rec_end_ms) {
            S->v60_hi_n = 0;
            sr = (ok10 && m10 >= V60_SONY_LO && m10 < V60_SONY_HI) || h36 >= V60_SONY_IRQ36;
        }
        if (sr != S->rb.sony_rec || !S->rb.sony_known) {
            lbuf l; l.n = 0; ls(&l, "v60_sony"); lkv(&l, "films", sr); lkv(&l, "irq36_hs", h36); lkv(&l, "id4_mhz_1s", m10);
            lkv(&l, "id4_mhz_hs", m5); lkv(&l, "id4_ok", ok10); lkv(&l, "raw_clip", S->rb.recording); lkv(&l, "prep", S->rb.prep);
            lkv(&l, "live", S->rb.live); lflush(&l);
            if (sr && (S->rb.live || S->rb.prep)) v60_msg(V60_M_SONY, 0u, "RawLive : Sony filme. REC arrete son film.");
            else if (!sr) v60_msg_clear(V60_M_SONY);
        }
        S->rb.sony_rec = sr;
        DMB();
        S->rb.sony_known = 1;
    }
    if (S->rb.prep && !S->rb.live) {        /* queued start shown while the worker prepares */
        uint32_t odd = (S->rb.presses - S->rb.seen_presses) & 1u;
        if (odd != S->v60_said_odd) {
            S->v60_said_odd = odd;
            log1(odd ? "v60_queued_start" : "v60_queued_cancel", S->rb.presses);
            if (odd) v60_msg(V60_M_PREP, 0u, "RawLive : prepare... la prise RAW part des que pret.");
            else v60_msg(V60_M_CANCEL, 2000u, "RawLive : depart annule.");
        }
    }
#ifdef RL_V67
    if (S->v60_msg && S->v60_msg_until && (int32_t)(t - S->v60_msg_until) >= 0) {
        uint32_t was = S->v60_msg;
        S->v60_msg = 0; S->v60_msg_until = 0;
        /* v6.7 (audit V66 #5, #27): "CARTE LENTE" shown 4 s, then "RAWLIVE PRET" again while nothing is going on */
        if ((was == V66_M_SLOW
#ifdef RL_V71R
             || was == V71_M_FAIL                  /* v7.1.1 (audit V71 #5): same for "RAW : ECHEC" */
#endif
            ) && S->rb.live && !S->rb.recording && !S->rb.prep &&
            ((S->rb.presses - S->rb.seen_presses) & 1u) == 0u) v60_msg(V60_M_READY, V60_RDY_MS, 0);
    }
#else
    if (S->v60_msg && S->v60_msg_until && (int32_t)(t - S->v60_msg_until) >= 0) { S->v60_msg = 0; S->v60_msg_until = 0; }
#endif
}
static void v60_watch(void) {
    sc3(SYS_prctl, 15 /* PR_SET_NAME */, (long)"rawlive-watch", 0);
    S->v60_watch_alive = 1;
    while (!S->v60_watch_stop) { v60_watch_step(); sleep_ms(100); }
    S->v60_watch_alive = 0;
}
#ifdef RL_V66
static int v60_watch_start(void) {
#else
static void v60_watch_start(void) {
#endif
    S->v60_watch_stop = 0; S->v60_si = 0; S->v60_hi_n = 0; S->v60_rec_end_ms = 0; S->v60_said_odd = 0;
#ifdef RL_V62
    rd62_init(&S->v62_rd); S->v62_win = 0; S->v62_t_open = 0; S->v62_i37 = 0;
#endif
#if defined(RL_V64)
#ifdef RL_V65
    rd65_init(&S->v63_rd); S->v65_slow = 0;
#else
    rd64_init(&S->v63_rd);
#endif
    S->v63_req = 0; S->v63_why = 0; S->v63_resume_ok = 0; S->v63_kind = 0; S->v63_paused = 0;
    S->v64_s1 = 0; S->v64_resume_step = 1u; S->v64_ok3 = S->v64_m3 = S->v64_h36_3 = 0;
#elif defined(RL_V63)
    rd63_init(&S->v63_rd); S->v63_req = 0; S->v63_why = 0; S->v63_resume_ok = 0; S->v63_kind = 0; S->v63_paused = 0;
#endif
    S->v60_irq36_hs = S->v60_id4_mhz = S->v60_id4_ok = 0;
#ifdef RL_V66
    {   /* v6.6 (audit V64 #6): no clip without the watch thread: the ON is refused if it does not start within 300 ms */
        uint32_t i;
        if (start_thread(v60_watch, V60_WATCH_STACK, &S->v60_watch_stack) != 0) { log1("v60_watch_thread_refused", 0); return -1; }
        for (i = 0; i < 150u && !S->v60_watch_alive; i++) sleep_ms(2);
        if (!S->v60_watch_alive) { log1("v66_watch_thread_not_alive", 0); S->v60_watch_stop = 1; return -1; }
        return 0;
    }
#else
    if (start_thread(v60_watch, V60_WATCH_STACK, &S->v60_watch_stack) != 0) log1("v60_watch_thread_refused", 0);
#endif
}
static void v60_watch_stop(void) {
    uint32_t i;
    S->v60_watch_stop = 1;
    for (i = 0; i < 200u && S->v60_watch_alive; i++) sleep_ms(5);
    if (S->v60_watch_alive) log1("v60_watch_still_running", 0);
}

/* ---- card test once per boot ---- */
static int v60_fs(uint32_t o[10]) {
    uint32_t i;
    for (i = 0; i < 10u; i++) o[i] = 0;
    return S->getfree && S->getfree('A', o) == 0 ? 0 : -1;
}
static uint32_t v60_card_cached(void) {
    uint32_t o[10], f[13], i;
    long fd, n;
    if (v60_fs(o) != 0) return 0;
    fd = sc3(SYS_open, (long)V60_CARD_FILE, O_RDONLY, 0);
    if (fd < 0) { log1("v60_card_cache_none", 0); return 0; }
    n = sc3(SYS_read, fd, (long)f, sizeof f);
    sc3(SYS_close, fd, 0, 0);
    if (n != (long)sizeof f || f[0] != V60_CARD_MAGIC || f[12] != S->cluster) { log1("v60_card_cache_bad", (uint32_t)n); return 0; }
    for (i = 0; i < 10u; i++) if (i != 1u && f[1u + i] != o[i]) { log1("v60_card_cache_other_card", i); return 0; }
    return f[11];
}
static void v60_card_save(uint32_t bps) {
    uint32_t o[10], f[13], i;
    long fd;
    if (v60_fs(o) != 0) return;
    f[0] = V60_CARD_MAGIC;
    for (i = 0; i < 10u; i++) f[1u + i] = o[i];
    f[11] = bps; f[12] = S->cluster;
    fd = sc3(SYS_open, (long)V60_CARD_FILE, O_WRONLY | O_CREAT | 01000 /* O_TRUNC */, 0644);
    if (fd >= 0) { sc3(SYS_write, fd, (long)f, sizeof f); sc3(SYS_close, fd, 0, 0); }
}

/* ---- PPF descriptors (noted by the hook in rl_v58.c, logged here by the worker) ---- */
static void v60_ppf_log(void) {
    uint32_t n = S->v60_pd_n, k;
    if (n > V60_PD_N) n = V60_PD_N;
    for (k = S->v60_pd_logged; k < n; k++) {
        volatile uint32_t *d = S->v60_pd[k];
        lbuf l;
        if (!d[7]) break;                  /* entry claimed, not yet complete */
        l.n = 0; ls(&l, "v60_ppf"); lkv(&l, "k", k); lkx(&l, "dst", d[0]); lkx(&l, "src", d[1]); lkx(&l, "flags", d[2]);
        lkv(&l, "in_w", d[3]); lkv(&l, "in_h", d[4]); lkv(&l, "out_w", d[5]); lkv(&l, "out_h", d[6]);
        lkv(&l, "ifmt", (d[2] >> 8) & 7u); lkv(&l, "ofmt", (d[2] >> 12) & 7u); lkv(&l, "show", d[7] >> 1); lflush(&l);
        S->v60_pd_logged = k + 1u;
    }
    for (k = 0; k < V60_DYN_N; k++) {      /* a new dynamic OSD plane: logged, its mapping looked for (direct fallback) */
        uint32_t pa = S->v60_dyn_pa[k];
        if (!pa || (S->v60_dyn_logged & (1u << k))) continue;
        S->v60_dyn_logged |= 1u << k;
#ifdef RL_V66
        S->v60_dyn_va[k] = 0;                      /* v6.6 (audit #43): logged only, no mapping looked for */
#else
        S->v60_dyn_va[k] = v58_maps_off(pa);
#endif
        { lbuf l; l.n = 0; ls(&l, "v60_osd_dyn"); lkv(&l, "k", k); lkx(&l, "pa", pa); lkx(&l, "va", S->v60_dyn_va[k]); lflush(&l); }
        if (!S->v58_osd_a && S->v60_dyn_va[k]) S->v58_osd_a = S->v60_dyn_va[k];
        else if (!S->v58_osd_b && S->v60_dyn_va[k]) S->v58_osd_b = S->v60_dyn_va[k];
    }
    if (S->v58_osd_a && !S->v58_osd_b) S->v58_osd_b = S->v58_osd_a;   /* one plane only: written twice, same pixels */
}
