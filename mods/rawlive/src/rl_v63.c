/* rl_v63.c -- RawLive V63: pause and resume inside the same clip around a display switch. Included by rl_mod.c under
 * RL_V63, after rl_v60.c. Offline, never run on a camera.
 *
 * The watch thread (rd63_step, rl_v60.c) asks a pause (v63_req) and says when a resume is allowed (v63_resume_ok).
 * The worker's clip loop calls v63_turn at every turn:
 *   pause:  arm = 0, CLEANED waited (the stub's normal end gives W0, the route 0x478 and every saved register back, the
 *           same path as a V52 burst end and a V55 abort), guard trips BUSY / START cleared as in v53_abort ; the clip
 *           stays open: folder, file numbering, sound (v59_son_tick in v57_clip_tick), REC screen and timer (wall time
 *           since the clip start), trigger and max clip length (wall time, pauses included) ; no beep ;
 *   paused: views taken before the pause drained to the card, no "no frames" / IRQ 36 stop (id4 may stop for seconds) ;
 *   resume: same checks and steps as v55_b_start (V55 retry, proven on the camera), P5 read again (Sony's raw reservation
 *           idle), mode B armed in the same clip ; the gap goes into the RL63 header block and lost_before. */

/* v6.3: per-clip pause state, at every clip opening */
static void v63_clip_reset(void) {
    uint32_t k;
    S->v63_paused = 0; S->v63_kind = 0; S->v63_resumed = 0; S->v63_t_arm_ms = now_ms32();
    S->v63_pauses = S->v63_resumes = S->v63_gap_ms = S->v63_gap_pending = S->v63_seq_resume = S->v63_pause_why = 0;
    S->v63_shown = 0; S->v63_t_pause = 0;
    for (k = 0; k < V63_NG; k++) S->v63_g[k][0] = S->v63_g[k][1] = S->v63_g[k][2] = S->v63_g[k][3] = 0;
    for (k = 0; k < RL_MAX_FPF; k++) S->v63_ent[k] = 0;
#ifdef RL_V64
    S->v64_step = 1u; S->v64_step_changes = 0; S->v64_step_ms = 0; S->v64_s1_offs = 0; S->v64_idle_resumes = 0;
#endif
#ifdef RL_V65
    S->v65_thin = 0; S->v65_thin_carry = 0; S->v65_thinned = 0; S->v65_thinned_win = 0; S->v65_thin_ons = 0;
    S->v65_slow_writes = 0; S->v65_wdf_max = 0;
#endif
#ifdef RL_V70C
    v70c_clip_reset(&S->v70_st);
#endif
#ifdef RL_V71S
    S->v71_s1_q = 0; S->v71_fi = 0; S->v71_fast_offs = 0; S->v71_quick_ons = 0; S->v711_wt_s1_offs = 0;
#endif
#ifdef RL_V71R
    S->v71_files0 = S->files_ok; S->v71_file_ms = now_ms32(); S->v71_fail = 0;
#endif
#ifdef RL_V712
    S->v71_idle_n = 0; S->v712_said = 0;
#endif
#ifdef RL_V71K
    S->v71_ki = S->v71_kn = 0; S->v71_orange_n = 0;
    S->v71_spd = 0; S->v71_meas_Bps = 0;           /* v7.1.1 (audit V71 #10): no rate of the previous clip on the screen */
#endif
#ifdef RL_V66
    S->v66_pwhy = 0; S->v66_abort_pauses = 0; S->v66_card_full = 0; S->v66_stale_pauses = 0; S->v66_resume_held = 0;
    S->v66_ext_dis = 0; S->v66_sent_k = 0;
#endif
}

static void v63_gap_close(uint64_t t, uint32_t extra) {
    uint32_t k = (S->v63_pauses - 1u) % V63_NG, ms = (uint32_t)rl_udiv64(t - S->v63_t_pause, 1000u);
    S->v63_g[k][2] = (uint32_t)rl_udiv64(t - S->v57_t_clip, 1000u);
    S->v63_g[k][3] = rd63_gap_views(t - S->v63_t_pause) + extra;
    S->v63_gap_ms += ms;
}

static void v63_line(const char *tag, uint64_t t) {
    rl_shared *sh = S->sh;
    lbuf l; l.n = 0; ls(&l, tag); lkv(&l, "clip", S->clip_id); lkv(&l, "n", S->v63_pauses); lkx(&l, "why", S->v63_pause_why);
    lkv(&l, "ms_clip", (uint32_t)rl_udiv64(t - S->v57_t_clip, 1000u)); lkv(&l, "id4_mhz_1s", S->v60_id4_mhz);
    lkv(&l, "irq36_hs", S->v60_irq36_hs); lkv(&l, "irq37_hs", S->v62_i37); lkv(&l, "lost_busy", sh->lost_busy);
    lkv(&l, "lost_ring", sh->lost_ring); lkv(&l, "views", sh->frames_armed); lkv(&l, "files", S->file_index);
    lkv(&l, "son", S->v59_son_open); lkv(&l, "gap_ms_clip", S->v63_gap_ms); lflush(&l);
}

/* 0 paused, 2 clip end asked (v57_why set), -1 full stop (stub not clean). */
static int v63_pause(uint64_t t) {
    rl_shared *sh = S->sh;
    uint32_t i, trip, k, carry = 0;
    uint64_t n;
#ifdef RL_V66
    S->v63_pause_why = S->v66_pwhy ? S->v66_pwhy : S->v63_why;   /* v6.6: watch stale, mode B abort: the worker's own reason */
    S->v66_pwhy = 0;
#else
    S->v63_pause_why = S->v63_why;
#endif
    sh->v55_pipe = 0u; S->v55_pipe_on = 0;
    sh->arm = 0; DSB();
    for (i = 0; i < V52_CLEAN_US / 5000u && sh->state == RL_ST_RUNNING; i++) { sleep_ms(5); S->rb.beat_ms = now_ms32(); }
#ifdef RL_V69
    S->v69_thr_on = 0; if (S->v69_held) { uint32_t j; for (j = 0; j < S->nslots && j < RL_MAX_SLOTS; j++) if (sh->slot_state[j] == V69_SLOT_HELD) sh->slot_state[j] = RL_SLOT_FREE; S->v69_held = 0; }
#endif
    n = now_us();
    trip = sh->guard_trip;
    { lbuf l; l.n = 0; ls(&l, "v63_pause_clean"); lkv(&l, "clip", S->clip_id); lkv(&l, "clean_ms", (uint32_t)rl_udiv64(n - t, 1000u));
      lkv(&l, "state", sh->state); lkv(&l, "stuck", sh->w0_stuck); lkv(&l, "trip", trip); lkv(&l, "mode_b", S->v53_b);
      lkv(&l, "retry", S->v55_retry); lkv(&l, "aborts", S->v55_aborts); lflush(&l); }
    if (sh->state == RL_ST_RUNNING || sh->w0_stuck) { log1("v63_stop_not_clean_at_pause", sh->state); return -1; }
    if (trip == RL_TRIP_MAXSEQ) { S->v57_why = 12u; return 2; }   /* stub backstop reached: the clip ends as in V57 */
    if (trip && trip != RL_TRIP_BUSY && trip != RL_TRIP_START) { log1("v63_stop_guard_at_pause", trip); return -1; }
    sh->guard_trip = 0;                            /* stub not running: only BUSY / START reach here (as v53_abort) */
    S->v53_b = 0; S->v55_retry = 0;                /* a pending V55 retry is replaced by the resume */
    S->v52_rest = 1; v52_phase(n);
    if (S->v63_gap_pending) {                      /* the previous gap had no view after it yet: its views go with this one */
        carry = S->v63_g[(S->v63_gap_pending - 1u) % V63_NG][3];
        S->v63_gap_pending = 0;
    }
    S->v63_pauses++;
    k = (S->v63_pauses - 1u) % V63_NG;
    S->v63_g[k][0] = S->v63_pauses; S->v63_g[k][1] = (uint32_t)rl_udiv64(t - S->v57_t_clip, 1000u);
    S->v63_g[k][2] = V63_OPEN; S->v63_g[k][3] = carry;
    S->v63_t_pause = t;                            /* gap start: the decision ; no view is started after arm = 0 */
    DMB();
    S->v63_paused = 1;
    DMB();
#ifdef RL_V66
    S->v66_ext_dis = 0;
#endif
    v63_line("v63_pause", t);
    say("RawLive : ecran change, prise RAW en pause, le son continue.");
    return 0;
}

/* 0 resumed, 1 still paused (Sony's raw reservation busy), 2 clip end asked. */
static int v63_resume(uint64_t t) {
    rl_shared *sh = S->sh;
    uint32_t k = (S->v63_pauses - 1u) % V63_NG, carry = S->v63_g[k][3];
#ifdef RL_V67
    uint32_t eye0 = S->rb.eye_ms, hk0 = S->v66_hk_dis, wt0 = S->v66_wt_dis;   /* audit V66 #8a: snapshot before the checks */
#endif
#ifdef RL_V64
    /* v6.4: a pause asked before the stub's first armed id4 leaves it IDLE (camera 14:58, clips 12 and 13: 0 views, why=24):
     * nothing of Sony's was saved or changed, the resume is a first arming (the stub saves and checks everything itself) */
    uint32_t idle = sh->state == RL_ST_IDLE;
    if (S->stopping || S->card_dead || (sh->state != RL_ST_CLEANED && !idle) || sh->w0_stuck || sh->guard_trip ||
        (!idle && (sh->phase != RL_PH_IDLE || sh->cur_slot != 0xffffffffu)) || sh->v53_mode != 1u) {
        log1("v63_not_rearmable_clip_end", sh->state); S->v57_why = 24u; return 2;
    }
#else
    if (S->stopping || S->card_dead || sh->state != RL_ST_CLEANED || sh->w0_stuck || sh->guard_trip ||
        sh->phase != RL_PH_IDLE || sh->cur_slot != 0xffffffffu || sh->v53_mode != 1u) {
        log1("v63_not_rearmable_clip_end", sh->state); S->v57_why = 24u; return 2;
    }
#endif
#ifdef RL_V713
    /* v7.1.3 (audit V71.2 N3): while a refusal of 4K is said, at most one /dev/mem read per V713_RETRY_MS (neither P5 nor
     * +0x884 in between) ; signed difference, the stamp is set at each refused read */
    if (S->v712_said && (int32_t)(now_ms32() - S->v713_retry_ms) < (int32_t)V713_RETRY_MS) return 1;
#endif
    {   /* P5 again: Sony's raw reservation idle (read only, the V49 check before every first arming) */
        uint32_t wc = 0xffffffffu, ws = 0xffffffffu;
        long m = devmem_map(PG_RAWCTX, DM_RO, 0);
        if (m != -1) { if (dm_rd(m, OFF_RAWCTX_W, &wc)) wc = 0xffffffffu; devmem_unmap(m); }
        m = devmem_map(PG_RAWST, DM_RO, 0);
        if (m != -1) { if (dm_rd(m, OFF_RAWST, &ws)) ws = 0xffffffffu; devmem_unmap(m); }
        if (((wc >> 16) & 0xffu) || ws) {
            if (!S->v63_shown) { S->v63_shown = 1; lbuf l; l.n = 0; ls(&l, "v63_resume_wait_raw_reservation"); lkx(&l, "ctx_word", wc); lkx(&l, "raw_state", ws); lflush(&l); }
            return 1;
        }
    }
#ifdef RL_V712
    {   /* v7.1.2: the menu may have switched Sony to 4K during the pause: no arming unless CamPig0 +0x884 is the HD 24p width ;
         * waits (still paused, said once per pause), the user stops the clip or goes back to HD 24p */
        uint32_t v = v712_read884();
        if (!v712_mode_ok(v)) {
            if (!S->v712_said) {
                S->v712_said = 1; S->v712_mode_refused++; v712_mode_line("resume", v);
                v60_msg(V712_M_MODE, 4000u, "RawLive : passe en HD 24p (pas 4K)");
            }
#ifdef RL_V713
            S->v713_retry_ms = now_ms32();         /* N3: next read 250 ms later at the earliest */
#endif
            return 1;
        }
        if (S->v712_said) { S->v712_said = 0; v712_mode_line("resume", v); }
#ifdef RL_V713
        else v712_mode_line("resume", v);          /* N2: p884 and p804 logged at every resume */
#endif
    }
#endif
#ifdef RL_V66
    /* v6.6: resume only on a decision of a live watch thread that has seen the last eye event (else the eye event just
     * received by the push hook may not be in resume_ok yet) */
    if (v66_watch_stale(S->rb.watch_ms, now_ms32()) || S->v63_rd.last_eye != S->rb.eye_ms) { S->v66_resume_held++; return 1; }
#endif
    v63_gap_close(t, carry);
    S->v63_gap_pending = S->v63_pauses;
    S->v63_seq_resume = sh->seq;                   /* views with a seq at or after this one come after the gap */
    S->v55_retry = 0;
#ifdef RL_V64
    {   /* v6.4: step decided by the watch thread's class: 2 in the viewfinder (pipeline off: 2 id4 per view, about 24 views/s) */
        uint32_t step = S->v64_resume_step == 2u ? 2u : 1u;
        if (step != S->v64_step) { S->v64_step_changes++; S->v64_step_ms = (uint32_t)rl_udiv64(t - S->v57_t_clip, 1000u); }
        S->v64_step = step;
        if (idle) S->v64_idle_resumes++;
        { lbuf l; l.n = 0; ls(&l, "v64_resume"); lkv(&l, "clip", S->clip_id); lkv(&l, "n", S->v63_pauses); lkv(&l, "step", step);
          lkv(&l, "from_idle", idle); lkv(&l, "step_changes", S->v64_step_changes); lkv(&l, "evf_flag", RD64_EVF_RESUME);
          lkv(&l, "s1_flag", RD64_S1_ADAPT); lkv(&l, "id4_mhz_03", S->v64_m3); lkv(&l, "irq36_hs", S->v60_irq36_hs); lflush(&l); }
    }
#endif
    v55_b_reset(t);                                /* mode B state fresh, pipeline on from the arming (V56) */
    S->v52_rest = 0; S->v52_rate_min = 0xffffffffu; S->v52_armed0 = sh->frames_armed;
    sh->first_busy = 0; sh->hb_seen = sh->hb; sh->hb_age = 0;
    v52_phase(t);
    S->last_calls = sh->calls_target; S->last_calls_us = t;
    S->irq_last = irq_count(36); S->irq_last_us = now_us();
    S->v63_resumes++; S->v63_resumed = 1; S->v63_t_arm_ms = now_ms32(); S->v63_shown = 0;
    DMB();
    S->v63_paused = 0; S->v63_kind = 0;
    DMB();
#ifdef RL_V66
    S->v66_ext_dis = 0;
#ifdef RL_V67
    {   /* v6.7 (audit V66 #8a, #8b): the snapshot was taken before every check of this resume ; eye, hook and watch disarms,
         * a pause request or a stop asked since then win */
        sh->arm = 1; DSB();
        if (S->rb.eye_ms != eye0 || S->v66_hk_dis != hk0 || S->v66_wt_dis != wt0 || S->v63_req || S->rb.stop_why) {
            sh->v55_pipe = 0u; DMB(); sh->arm = 0; DSB(); S->v66_ext_dis = 1; S->v67_arm_over++;
            log1("v66_resume_overridden", (S->rb.eye_ms != eye0) | ((S->v66_hk_dis != hk0) << 1) | ((S->v66_wt_dis != wt0) << 2) |
                                          ((S->v63_req != 0) << 3) | ((S->rb.stop_why != 0) << 4));
        }
    }
#else
    {
        uint32_t eye0 = S->rb.eye_ms;
        sh->arm = 1; DSB();
        /* the hook or the watch thread may have disarmed between the checks and arm = 1: their disarm wins */
        if (S->rb.eye_ms != eye0 || S->v63_req) { sh->v55_pipe = 0u; DMB(); sh->arm = 0; DSB(); S->v66_ext_dis = 1; log1("v66_resume_overridden", S->rb.eye_ms != eye0); }
    }
#endif
#else
    sh->arm = 1; DSB();
#endif
    v63_line("v63_resume", t);
    { lbuf l; l.n = 0; ls(&l, "v63_gap_ms"); lkv(&l, "clip", S->clip_id); lkv(&l, "n", S->v63_g[k][0]); lkv(&l, "start_ms", S->v63_g[k][1]);
      lkv(&l, "end_ms", S->v63_g[k][2]); lkv(&l, "gap_ms", S->v63_g[k][2] - S->v63_g[k][1]); lkv(&l, "views_est", S->v63_g[k][3]);
      lkv(&l, "seq_resume", S->v63_seq_resume); lkv(&l, "next_file", S->file_index); lflush(&l); }
    say("RawLive : ecran stable, prise RAW reprise dans le meme clip.");
    return 0;
}

/* Every turn of the clip loop. 0 = not paused (normal turn), 1 = paused turn done, 2 = clip end asked (v57_why),
 * -1 = full stop (stop_why set by the caller). */
static int v63_turn(uint64_t t) {
    rl_shared *sh = S->sh;
    uint32_t i, filled = 0;
    if (!S->v63_paused) {
        int r;
#ifdef RL_V66
        /* v6.6 (audit V64 #6): watch thread silent for more than 500 ms: nobody watches the eye, the cadence or W0, pause */
        if (!S->v63_req) {
            if (!v66_watch_stale(S->rb.watch_ms, now_ms32())) return 0;
            S->v66_pwhy = V66_WHY_WATCH; S->v66_stale_pauses++;
            log1("v66_watch_stale_pause_ms", now_ms32() - S->rb.watch_ms);
        }
#else
        if (!S->v63_req) return 0;
#endif
        r = v63_pause(t);
        if (r) return r;
    }
    if (v57_clip_tick(t)) return 2;                /* trigger, Sony films, MENU / dial, max clip (wall time), sound, screen */
    S->last_calls = sh->calls_target; S->last_calls_us = t;
    for (i = 0; i < S->nslots; i++)
        if (sh->slot_state[i] == RL_SLOT_FILLED) { if (!S->slot_t[i]) S->slot_t[i] = t; filled++; }
    if (filled && write_batch(V55_FPF_MAX) < 0) { log1("v63_stop_card_error_paused", S->write_errors); S->stop_why = 12; return -1; }
    if (S->v63_resume_ok) {
        int r = v63_resume(t);
        if (r == 2) return 2;
        if (r == 0) return 1;
    }
    return 1;
}

#ifdef RL_V64
/* write_batch, after rl_hdr_build: header bytes 2368..2399 (unused a390 entries 8..11), 8 words:
 *   w0 "RL64", w1 layout 1, w2 step of the capture when this file was written (1: up to 1 view per id4 ; 2: 1 view every
 *   2 id4, viewfinder or S1 ; 0: written while paused), w3 step changes in the clip so far, w4 ms since the clip start of the
 *   last step change, w5 view rate (mHz, last 2 s, same as fps_num / fps_den), w6 id4 rate (mHz, last 2 s), w7 flags:
 *   bit 0 viewfinder resume allowed, bit 1 S1 step 2 allowed, bit 2 S1 step 2 active, bit 3 eye present (last event). */
static void v64_block(uint8_t *o) {
    uint32_t w[V64_N];
    w[0] = V64_MAGIC; w[1] = 1u;
    w[2] = S->v63_paused ? 0u : (S->v64_step == 2u || S->v64_s1) ? 2u : 1u;
    w[3] = S->v64_step_changes; w[4] = S->v64_step_ms; w[5] = S->v55_view_mhz; w[6] = S->v55_avg_mhz;
    w[7] = (RD64_EVF_RESUME ? 1u : 0u) | (RD64_S1_ADAPT ? 2u : 0u) | (S->v64_s1 ? 4u : 0u) | (S->rb.eye_on ? 8u : 0u);
#ifdef RL_V65
    w[7] |= (S->v65_slow ? 16u : 0u) | (S->v65_thin ? 32u : 0u);   /* v6.5: bit 4 slow cycle, bit 5 even skipping on */
#endif
#ifdef RL_V66
    w[7] |= 64u;                                   /* v6.6: bit 6 t_us = time the id4 counter reached the seq (RL66 block) */
#endif
    v50_put(o + V64_OFF, w, V64_N);
}
#ifdef RL_V66
/* write_batch, after rl_hdr_build: header bytes 2568..2643 (unused a390 entries 33..42), 19 words, CRC done by v50_header:
 *   w0 "RL66", w1 layout 1, w2 flags (bit 0 card full: this clip ends here, bit 1 no capture in the viewfinder (V1, always 1),
 *   bit 2 a pause of this clip came from a silent watch thread), w3 reason of the last pause (rd64 bits, 0x200 watch silent,
 *   0x400 | abort << 16 mode B abort), w4 mode B aborts turned into pauses in this clip, w5..w10 entry i: 1 = t_us is the
 *   time the id4 counter reached the view's seq (heartbeat notes 50 ms apart, interpolated), 0 = time the worker saw the view
 *   (older behaviour, notes too old), w11..w16 entry i: error bound of that t_us in us (half the time per id4 between the
 *   two notes ; 0xFFFFFFFF unknown), w17 note period ms, w18 views written in the clip before this file. */
#define V66_MAGIC 0x36364c52u
#define V66_OFF   2568u
#define V66_N     19u
static void v66_block(uint8_t *o, uint32_t n) {
    uint32_t w[V66_N], k;
    for (k = 0; k < V66_N; k++) w[k] = 0;
#ifdef RL_V67
    /* v6.7: layout 2: t_us aims at the instant the counter reached seq (no half id4 late), bound = whole time per id4,
     * w2 bit 0 set as soon as the card may not take two more files (so it reaches the card), w5..w10 bit 1 sentinel laid */
    w[0] = V66_MAGIC; w[1] = 2u;
#ifdef RL_V69
    w[2] = (S->v66_card_full || S->v67_card_low ? 1u : 0u) | (S->v69_on ? 0u : 2u) | (S->v66_stale_pauses ? 4u : 0u);   /* v6.9: bit 1 = 0 with Viseur Continu */
#else
    w[2] = (S->v66_card_full || S->v67_card_low ? 1u : 0u) | 2u | (S->v66_stale_pauses ? 4u : 0u);
#endif
#else
    w[0] = V66_MAGIC; w[1] = 1u;
    w[2] = (S->v66_card_full ? 1u : 0u) | 2u | (S->v66_stale_pauses ? 4u : 0u);
#endif
    w[3] = S->v63_pause_why; w[4] = S->v66_abort_pauses;
    for (k = 0; k < n && k < RL_MAX_FPF; k++) { w[5u + k] = S->v66_ent_src[k]; w[11u + k] = S->v66_ent_err[k]; }
    w[17] = HB_MS; w[18] = S->frames_written;
    v50_put(o + V66_OFF, w, V66_N);
}
#endif
/* Watch thread, at every eye sensor event (ETUDE-BASCULE-VISEUR cause K3): no direct OSD write from now on, learned planes
 * forgotten (they may belong to the panel Sony is leaving) ; the fake REC screen goes on only through the PPF hook, which
 * draws into the buffer Sony is copying at that moment. */
static void v64_eye_seen(void) {
    S->v64_no_direct = 1;
    DMB();
    S->v58_osd_a = 0; S->v58_osd_b = 0; S->v58_direct_used = 0;
    S->v60_dyn_n = 0;
    S->v64_eye_events++;
}
#endif

/* Clip close (v57_clip_close, stub already CLEANED): a pause still open ends here in the record. */
static void v63_clip_end(uint64_t t) {
    if (S->v63_paused) {
        v63_gap_close(t, S->v63_g[(S->v63_pauses - 1u) % V63_NG][3]);
        v63_line("v63_clip_end_paused", t);
    }
    S->v63_paused = 0; S->v63_kind = 0; S->v63_gap_pending = 0;
    { lbuf l; l.n = 0; ls(&l, "v63_clip_gaps"); lkv(&l, "clip", S->clip_id); lkv(&l, "pauses", S->v63_pauses); lkv(&l, "resumes", S->v63_resumes);
      lkv(&l, "gap_ms", S->v63_gap_ms); lkv(&l, "fails", S->v63_rd.fails); lflush(&l); }
#ifdef RL_V65
    { lbuf l; l.n = 0; ls(&l, "v65_clip"); lkv(&l, "clip", S->clip_id); lkv(&l, "slow_n", S->v63_rd.slow_n); lkv(&l, "dips", S->v63_rd.dip_n);
      lkv(&l, "busy_kept", S->v63_rd.busy_kept); lkv(&l, "thinned", S->v65_thinned); lkv(&l, "thin_ons", S->v65_thin_ons);
      lkv(&l, "slow_writes", S->v65_slow_writes); lkv(&l, "wdf_max", S->v65_wdf_max); lkv(&l, "wmax", S->write_max_ms); lflush(&l); }
#endif
#if defined(RL_V70C) && !defined(RL_V71C)
    { lbuf l; l.n = 0; ls(&l, "v70_clip"); lkv(&l, "clip", S->clip_id); lkv(&l, "files", S->v70_st.files); lkv(&l, "slow", S->v70_st.slow);
      lkv(&l, "avg_kBps", v70c_avg_kBps(&S->v70_st)); lkv(&l, "best_kBps", S->v70_st.best_kBps); lkv(&l, "best_size", S->v70_st.best_size);
      lkv(&l, "best_ms", S->v70_st.best_ms); lkv(&l, "over_sdr50", S->v70_st.over_sdr50);
      lkv(&l, "mb_since_on", (uint32_t)(S->v70_st.on_bytes >> 20)); lkv(&l, "last_slow_mb_on", S->v70_st.last_slow_mb_on); lflush(&l); }
#endif
#ifdef RL_V67
    { lbuf l; l.n = 0; ls(&l, "v67_clip"); lkv(&l, "clip", S->clip_id); lkv(&l, "blocks_unblocked", S->v63_rd.unblocks);
      lkv(&l, "blocked_at_end", S->v63_rd.blocked); lkv(&l, "eye_seen", S->v63_rd.eye_clip); lflush(&l); }
#endif
}

/* write_batch, before rl_hdr_build: the first view after a pause adds the views missed over the pause (estimate at 23.976)
 * to its lost_before ; the RL63 block gives the exact pause times, in the worker clock of t_us. */
static void v63_entries(rl_hdr *h, const uint32_t *idx, uint32_t n) {
    rl_shared *sh = S->sh;
    uint32_t i, k;
    for (k = 0; k < RL_MAX_FPF; k++) S->v63_ent[k] = 0;
    for (i = 0; i < n && i < RL_MAX_FPF; i++)
        if (S->v63_gap_pending && sh->slot_seq[idx[i]] >= S->v63_seq_resume) {
            uint32_t g = S->v63_gap_pending;
            h->fr[i].lost_before += S->v63_g[(g - 1u) % V63_NG][3];
            S->v63_ent[i] = g; S->v63_gap_pending = 0;
        }
}
/* write_batch, after rl_hdr_build: header bytes 2448..2567 (unused a390 entries 18..32), 30 words:
 *   w0 "RL63", w1 layout 1, w2 pauses of the clip so far, w3 gap ms of the clip so far (an open pause counted to now),
 *   w4 1 if written while paused (views taken before the pause), w5..w6 clip start in the worker clock (us, as t_us),
 *   w7 bit i = entry i is the first view after a pause, w8..w13 gap index (1-based) before entry i, 0 none,
 *   w14..w29 the last 4 gap records, 4 words each: index (1-based, 0 unused), start ms and end ms since the clip start
 *   (end 0xFFFFFFFF while open), views missed (estimate at 23.976, also added to that entry's lost_before). */
static void v63_block(uint8_t *o, uint32_t n) {
    uint32_t w[V63_N], k, m = 0;
    for (k = 0; k < V63_N; k++) w[k] = 0;
    w[0] = V63_MAGIC; w[1] = 1u; w[2] = S->v63_pauses;
    w[3] = S->v63_gap_ms + (S->v63_paused ? (uint32_t)rl_udiv64(now_us() - S->v63_t_pause, 1000u) : 0u);
    w[4] = S->v63_paused;
    w[5] = (uint32_t)S->v57_t_clip; w[6] = (uint32_t)(S->v57_t_clip >> 32);
    for (k = 0; k < n && k < RL_MAX_FPF; k++) { w[8u + k] = S->v63_ent[k]; if (S->v63_ent[k]) m |= 1u << k; }
    w[7] = m;
    for (k = 0; k < V63_NG; k++) {
        w[14u + 4u * k] = S->v63_g[k][0]; w[15u + 4u * k] = S->v63_g[k][1];
        w[16u + 4u * k] = S->v63_g[k][2]; w[17u + 4u * k] = S->v63_g[k][3];
    }
    v50_put(o + V63_OFF, w, V63_N);
}
