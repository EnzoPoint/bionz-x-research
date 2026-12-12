/* rl_v59.c -- RawLive V59 = V58 + sound (included by rl_mod.c under RL_V59). NEVER RUN ON A CAMERA (06/12/2026).
 *
 * Per clip, the bytes Sony's AudioIp channel 0 writes into its ring go to A:/RAWLIVE/Cnnnn/AUDIO.PCM, and the
 * sync table (ring write position against the worker clock, the clock of every RLF frame's t_us) to AUDIO.RLA.
 * The module is video-raw/audio/rl-son/rl_son.c (copied here, host tests there: test_rl_son.c).
 *
 * Camera facts used (SONDE-SON on the real A6400, 06/12, owner's camera files, not in the repository): channel 0 and
 * channel 1 share the ring 0x3e842400, size 0x10e000 (5.76 s), ctl 0x7c ; channel 0's +0x14 is the address of
 * the last word written (values end in 0x3c / 0xfc: 64-byte bursts), moving 190208 B/s, always inside the ring ;
 * 48 kHz stereo 16-bit, real microphone content. Rules (photo/CLAUDE.md, decisions of 06/12 on sound):
 *   - registers: channel 0 +0x00, +0x04 once at clip start, then +0x14 of channels 0 and 1 only ; never +0x1C
 *     nor +0x3C ; channel 1 trails channel 0 by 0x3C00 bytes (80 ms) in SON.TXT: the copy stays behind BOTH
 *     (either may be the real writer) and both raw pointers go into every sync entry ;
 *   - ring bytes: only inside 0x3e842400..0x3e9503ff, behind channel 1's pointer plus 1 KiB (at least 8 KiB behind channel 0), one /dev/mem page at a time
 *     (devmem_map: O_SYNC, read-only, SIGBUS guard), about 47 pages per second ;
 *   - another ring address or size, or a pointer that does not move within 400 ms: no sound, the clip goes on ;
 *   - menu "Son": On (default) | Off.
 * A SIGBUS on an AudioIp page or on the ring sets fault_seen like any other guarded read: the clip then ends
 * the way every fault ends it (full stop), the safest answer to a bus error.
 * Card: about 0.19 MB/s more (one Fsys_Write of up to 64 KiB every third of a second), next to 30 to 50 MB/s of
 * RLF files.
 */
#define V59_RING_BASE   0x3e842400u
#define V59_RING_SIZE   0x0010e000u

static int v59_rd_run(void *ctx, uint32_t pa, uint32_t n, uint32_t *out) {
    long m;
    uint32_t i, off = pa & 4095u;
    (void)ctx;
    if (!n || off + 4u * n > 4096u) return 1;                 /* never across a page (rl_son splits) */
    m = devmem_map(pa >> 12, DM_RO, 0);
#ifdef RL_V68
    if (m == -1) return S->fault_seen ? 1 : RLS_RD_BUSY;      /* v6.8: lock busy or map refused, no fault: retried next tick */
#else
    if (m == -1) return 1;
#endif
    for (i = 0; i < n; i++) if (dm_rd(m, off + 4u * i, &out[i])) { devmem_unmap(m); return 1; }
    devmem_unmap(m);
    return 0;
}
static uint64_t v59_now(void *ctx) { (void)ctx; return now_us(); }
static int v59_open(void *ctx, const char *path, uint32_t *h) { (void)ctx; return S->open_(path, h, 6u); }
static int v59_write(void *ctx, uint32_t h, const void *b, uint32_t n) { (void)ctx; return S->write_(h, b, n); }
static int v59_close(void *ctx, uint32_t h) {
    int f;
    (void)ctx;
    f = S->flush_(h);                                         /* directory entry and FAT out of Sony's cache */
    S->close_(h);
    return f;
}

#ifdef RL_V68
/* v6.8 (camera 06/12 19:43, clip 21: a 2.97 s card write stopped the sound for the whole 35 s clip, flags 0x10): the ring is
 * read by a sound thread of its own ("rawlive-son"), every 150 ms whatever the card does, into a RAM FIFO of V68_FIFO_BYTES
 * (8.2 s at 192000 B/s ; with the 5.76 s ring, 13.9 s of card stall without a lost byte). The worker only writes the FIFO to
 * AUDIO.PCM (rls_drain, at most V68_DRAIN_MAX per turn) and flushes it. Ownership: the ring cursor, the sync table and every
 * field rls_tick touches belong to the sound thread while v68_cmd = RUN ; the worker takes them back only after the thread
 * acknowledged STOP (its last read done). The FIFO is single producer / single consumer (f_head / f_tail, release /
 * acquire). The periodic AUDIO.RLA image is built by the sound thread into v63_rla and handed over by v68_rla_ready (1: the
 * worker writes it, then 0). Rules unchanged: one /dev/mem page at a time (dm_lock, shared with the worker), read only,
 * inside the confirmed ring, registers +0x00 / +0x04 once and +0x14 of channels 0 and 1, never +0x1C nor +0x3C (rl_son.c).
 * No FIFO memory or no thread: the V67 path (copy in the worker) with the V68 counting (no stop on a long read gap). */
#define V68_FIFO_BYTES 0x180000u                  /* 1.5 MiB = 8.19 s at 192000 B/s */
#define V68_AUD_MS     20u                        /* thread period ; rls_tick works every RLS_TICK_US (150 ms) */
#define V68_AUD_STACK  (64u << 10)
#define V68_DRAIN_MAX  (256u << 10)               /* per worker turn: 1.3 s of sound, in 64 KiB writes */
#define V68_STOP_WAIT  1500u                      /* x 2 ms: 3 s for the last read (dm_lock wait is 2 s at most) */
#define V68_RLA_MS     2000u                      /* = V63_RLA_MS */
enum { V68_IDLE = 0, V68_RUN = 1, V68_STOP = 2 };   /* v68_cmd = generation << 2 | order ; v68_ack = the STOP word done */
static void v59_son_log(const char *tag);
static void v68_rla_image(rls_state *a) {         /* sound thread only, while RUN */
    uint32_t t = now_ms32();
    if (!S->v63_rla || __atomic_load_n(&S->v68_rla_ready, __ATOMIC_ACQUIRE) || t - S->v68_rla_t < V68_RLA_MS) return;
    S->v68_rla_t = t;
    S->v68_rla_n = rls_side_build(a, S->v63_rla, S->v63_rla_bytes);
#ifdef RL_V71A
    /* v7.1 (audit V68 #9): f_tail counts the bytes already written to AUDIO.PCM in this clip (zeroed at rls_start) */
    if (S->v68_rla_n) rls_side_clamp(S->v63_rla, S->v68_rla_n, __atomic_load_n(&a->f_tail, __ATOMIC_ACQUIRE));
#endif
    if (S->v68_rla_n) __atomic_store_n(&S->v68_rla_ready, 1u, __ATOMIC_RELEASE);
}
static void v68_aud_step(void) {
    rls_state *a = S->v59_son;
    uint32_t c = __atomic_load_n(&S->v68_cmd, __ATOMIC_ACQUIRE);
    if (!a) return;
    if ((c & 3u) == V68_RUN) {
        if (a->active && rls_tick(a, &S->v59_ops) < 0) v59_son_log("v68_son_stopped");   /* once: active is 0 afterwards */
        v68_rla_image(a);
    } else if ((c & 3u) == V68_STOP && S->v68_ack != c) {   /* the worker waits for this exact word: state handed back */
        rls_final(a, &S->v59_ops);
        __atomic_store_n(&S->v68_ack, c, __ATOMIC_RELEASE);
    }
}
static void v68_order(uint32_t op) { S->v68_gen++; __atomic_store_n(&S->v68_cmd, (S->v68_gen << 2) | op, __ATOMIC_RELEASE); }
static void v68_aud(void) {
    sc3(SYS_prctl, 15 /* PR_SET_NAME */, (long)"rawlive-son", 0);
    S->v68_alive = 1;
    while (!S->v68_quit) { v68_aud_step(); sleep_ms(V68_AUD_MS); }
    S->v68_alive = 0;
}
static void v68_init(void) {                      /* after v59_init mapped the state ; once per ON (thread kept) */
    long m;
    uint32_t i;
    if (S->v68_broken) return;
    if (!S->v68_fifo) {
        m = sc6(SYS_mmap2, 0, (long)V68_FIFO_BYTES, 3, 0x22 /* MAP_PRIVATE | MAP_ANONYMOUS */, -1, 0);
        if (is_err(m)) { log1("v68_son_fifo_no_memory_inline", V68_FIFO_BYTES); return; }
        S->v68_fifo = (uint8_t *)m;
    }
    if (!S->v68_alive) {
        S->v68_quit = 0; S->v68_cmd = V68_IDLE; S->v68_ack = 0xffffffffu; S->v68_rla_ready = 0;
        if (start_thread(v68_aud, V68_AUD_STACK, &S->v68_stack) != 0) {
            sc3(SYS_munmap, (long)S->v68_fifo, (long)V68_FIFO_BYTES, 0); S->v68_fifo = 0;
            log1("v68_son_thread_refused_inline", 0); return;
        }
        for (i = 0; i < 150u && !S->v68_alive; i++) sleep_ms(2);
        if (!S->v68_alive) {                      /* never seen: it may still start ; the FIFO stays mapped, inline copy */
            S->v68_quit = 1; S->v68_broken = 1; log1("v68_son_thread_not_alive_inline", 0); return;
        }
    }
    rls_fifo_set(S->v59_son, S->v68_fifo, V68_FIFO_BYTES);
    { lbuf l; l.n = 0; ls(&l, "v68_son_init"); lkv(&l, "fifo_bytes", V68_FIFO_BYTES); lkv(&l, "thread", S->v68_alive); lflush(&l); }
}
static int v68_fifo_mode(void) { return S->v59_son && S->v59_son->fifo && S->v68_alive && !S->v68_broken; }
/* Worker: take the state back from the sound thread (its last read done). 0 ok, -1 timeout (sound off for the next clips). */
static int v68_take_back(void) {
    uint32_t i, c;
    v68_order(V68_STOP);
    c = S->v68_cmd;
    for (i = 0; i < V68_STOP_WAIT && __atomic_load_n(&S->v68_ack, __ATOMIC_ACQUIRE) != c; i++) sleep_ms(2);
    if (__atomic_load_n(&S->v68_ack, __ATOMIC_ACQUIRE) == c) return 0;
    S->v68_broken = 1; S->v59_son_want = 0;       /* never touch the state again while the thread may */
#ifdef RL_V71A
    S->v71_son_to = 1;                            /* v7.1: sound off until OFF, menu Son On refused (audit V68 #6) */
#endif
    log1("v68_son_stop_timeout_sound_off", S->clip_id);
    return -1;
}
static void v68_end_log(const char *tag) {
    rls_state *a = S->v59_son;
    lbuf l; l.n = 0; ls(&l, tag); lkv(&l, "clip", S->clip_id); lkv(&l, "fifo", a->fifo ? 1u : 0u); lkx(&l, "flags", a->flags);
    lkv(&l, "pcm", a->pcm_bytes); lkv(&l, "lost", (uint32_t)a->lost_bytes); lkv(&l, "fifo_peak", a->fifo_peak);
    lkv(&l, "fifo_full", a->fifo_full_n); lkv(&l, "busy_reads", a->busy_reads); lkv(&l, "relocks", a->relocks);
    lkv(&l, "rd_gap_max_ms", a->rd_gap_max_us / 1000u); lkv(&l, "drain_writes", a->drain_writes); lkv(&l, "rla_handoffs", S->v68_rla_w);
    lflush(&l);
}
#endif
/* Worker start: the module's state (sync table + 64 KiB staging) in an anonymous mapping of its own. */
static void v59_init(void) {
    long m;
    uint32_t sz = (sizeof(rls_state) + 4095u) & ~4095u;
    S->v59_son_want = S->cfg[CFG_SON] != 1u;                  /* menu "Son": 0 On (default), 1 Off */
    S->v59_son = 0;
    if (!S->v59_son_want) { log1("v59_son_off_menu", 0); return; }
    S->write_ = (fsys_write_t)resolve("/usr/lib/libInfraFsys.so", "Fsys_Write");
    if (!S->write_) { S->v59_son_want = 0; log1("v59_son_refuse_no_fsys_write", 0); return; }
    m = sc6(SYS_mmap2, 0, (long)sz, 3, 0x22 /* MAP_PRIVATE | MAP_ANONYMOUS */, -1, 0);
    if (is_err(m)) { S->v59_son_want = 0; log1("v59_son_refuse_no_memory", sz); return; }
    S->v59_son = (rls_state *)m;
    S->v59_son_bytes = sz;
    /* callbacks filled at run time: a static initialiser would need absolute relocations (refused by build.sh) */
    S->v59_ops.ctx = 0;
    S->v59_ops.rd_run = v59_rd_run;
    S->v59_ops.now_us = v59_now;
    S->v59_ops.f_open = v59_open;
    S->v59_ops.f_write = v59_write;
    S->v59_ops.f_close = v59_close;
    S->v59_ops.f_wdf = 0;                                     /* copy mode only in V59 (zero-copy: see NOTE-V59) */
    { lbuf l; l.n = 0; ls(&l, "v59_son_init"); lkv(&l, "state_bytes", sz); lkv(&l, "sync_max", RLS_MAX_SYNC); lflush(&l); }
#ifdef RL_V68
    v68_init();
#endif
#ifdef RL_V63
    if (!S->v63_rla) {                            /* v6.3: buffer of the periodic AUDIO.RLA image (the staging buffer is busy) */
        uint32_t rb = (RLS_HDR + RLS_ENTRY * RLS_MAX_SYNC + 4095u) & ~4095u;
        m = sc6(SYS_mmap2, 0, (long)rb, 3, 0x22 /* MAP_PRIVATE | MAP_ANONYMOUS */, -1, 0);
        if (is_err(m)) log1("v63_rla_no_memory", rb);
        else { S->v63_rla = (uint8_t *)m; S->v63_rla_bytes = rb; }
    }
#endif
}

static void v59_son_log(const char *tag) {
    rls_state *a = S->v59_son;
    lbuf l; l.n = 0; ls(&l, tag); lkv(&l, "clip", S->clip_id); lkx(&l, "flags", a->flags); lkx(&l, "base", a->base); lkx(&l, "size", a->size);
    lkv(&l, "pcm", a->pcm_bytes); lkv(&l, "rate_Bps", a->rate_Bps); lkv(&l, "lost", (uint32_t)a->lost_bytes);
    lkv(&l, "sync", a->n_sync); lkv(&l, "writes", a->card_writes); lkv(&l, "reads", a->reads); lkv(&l, "active", a->active);
    lkx(&l, "wp0", a->wp0_raw); lkx(&l, "wp1", a->wp1_raw); lkv(&l, "ch1_behind_max", a->behind2_max); lflush(&l);
}

/* Clip opened (folder made): sound starts. Never refuses the clip. */
static void v59_son_start(void) {
    int r;
    S->v59_son_open = 0;
    if (!S->v59_son_want || !S->v59_son || S->fault_seen) return;
#ifdef RL_V71A
    if (S->v71_son_to) return;                    /* v7.1 (audit V68 #6): a STOP timed out, the sound thread may still own the state */
#endif
#ifdef RL_V68
    if (!v68_fifo_mode()) rls_fifo_set(S->v59_son, 0, 0);     /* no thread: V67 inline copy */
    S->v68_rla_ready = 0; S->v68_rla_t = now_ms32(); S->v68_rla_w = 0;
#endif
    r = rls_start(S->v59_son, &S->v59_ops, clip_dir(S->clip_id), 0u, RLS_MODE_COPY, S->align, RLS_WP_BIAS_LAST_WORD,
                  RL_EMU ? RLS_F_EMU : 0u, V59_RING_BASE, V59_RING_SIZE, 1u);   /* copy stays behind channel 1 too */
    S->v59_son_open = 1;                                      /* rls_stop writes AUDIO.RLA even after a refusal */
#ifdef RL_V68
    if (r == 0 && v68_fifo_mode()) v68_order(V68_RUN);        /* the ring cursor is the sound thread's now */
#endif
#ifdef RL_V63
    S->v63_son_t = S->v63_rla_t = now_ms32(); S->v63_son_flushes = S->v63_rla_writes = S->v63_son_err = 0;
#endif
    v59_son_log(r == 0 ? "v59_son_start" : "v59_son_refuse");
}

#ifdef RL_V63
/* v6.3: camera 06/12, clip C0011: the reboot left AUDIO.PCM at 0 bytes and no AUDIO.RLA (both are only completed at the
 * clip end). Every V63_SON_FLUSH_MS the open AUDIO.PCM handle is flushed (Fsys_Flush, as after every RLF file: directory
 * entry and FAT out of Sony's cache), and every V63_RLA_MS the sync table so far is written as AUDIO.RLA (same image as
 * at the end, without its END entry). After a crash: the PCM up to the last flush (at most about 1.5 s + 0.34 s staged
 * lost) and a table up to 2 s old. The end of the clip rewrites both as V59. */
#define V63_SON_FLUSH_MS 1500u
#define V63_RLA_MS       2000u
static void v63_son_persist(void) {
    rls_state *a = S->v59_son;
    uint32_t t = now_ms32();
    if (!S->v59_son_open || !a || S->card_dead) return;
    if (a->fh_open && a->active && t - S->v63_son_t >= V63_SON_FLUSH_MS) {
        int f;
        S->v63_son_t = t;
        f = S->flush_(a->fh);
        S->v63_son_flushes++;
        if (f && !S->v63_son_err++) log1("v63_son_flush_error", (uint32_t)f);
    }
#ifdef RL_V68
    if (a->fifo) {                                /* image built by the sound thread, written here */
        if (__atomic_load_n(&S->v68_rla_ready, __ATOMIC_ACQUIRE)) {
            uint32_t h = 0;
            path_of(a, "AUDIO.RLA");
            if (S->open_(a->path, &h, 6u) == 0) {
                int w = S->write_(h, S->v63_rla, S->v68_rla_n), f = v59_close(0, h);
                if (w != (int)S->v68_rla_n || f) { if (!S->v63_son_err++) log1("v63_rla_write_error", (uint32_t)w); }
                else { S->v63_rla_writes++; S->v68_rla_w++; }
            } else if (!S->v63_son_err++) log1("v63_rla_open_error", S->v68_rla_n);
            __atomic_store_n(&S->v68_rla_ready, 0u, __ATOMIC_RELEASE);
        }
        return;
    }
#endif
    if (S->v63_rla && a->size && t - S->v63_rla_t >= V63_RLA_MS) {
        uint32_t n, h = 0;
        S->v63_rla_t = t;
        n = rls_side_build(a, S->v63_rla, S->v63_rla_bytes);
        path_of(a, "AUDIO.RLA");
        if (n && S->open_(a->path, &h, 6u) == 0) {
            int w = S->write_(h, S->v63_rla, n), f = v59_close(0, h);
            if (w != (int)n || f) { if (!S->v63_son_err++) log1("v63_rla_write_error", (uint32_t)w); }
            else S->v63_rla_writes++;
        } else if (!S->v63_son_err++) log1("v63_rla_open_error", n);
    }
}
#endif
/* Every turn of the clip loop (works every 150 ms). */
static void v59_son_tick(void) {
#ifdef RL_V68
    if (S->v59_son_open && S->v59_son->fifo) {    /* the sound thread reads the ring ; here only the card side */
        if (!S->card_dead && rls_drain(S->v59_son, &S->v59_ops, V68_DRAIN_MAX) < 0) log1("v68_son_card_error", S->clip_id);
        v63_son_persist();
        return;
    }
#endif
    if (S->v59_son_open && S->v59_son->active && rls_tick(S->v59_son, &S->v59_ops) < 0) v59_son_log("v59_son_stopped");
#ifdef RL_V63
    v63_son_persist();
#endif
}

/* Clip end (or any exit with a clip open): last copy, AUDIO.PCM closed, AUDIO.RLA written. */
static void v59_son_stop(void) {
    int r;
    if (!S->v59_son_open) return;
    S->v59_son_open = 0;
#ifdef RL_V68
    {   int fm = S->v59_son->fifo != 0;
        if (fm && v68_take_back() != 0) {         /* the thread did not answer: files closed, the state left alone */
            if (S->v59_son->fh_open) { S->close_(S->v59_son->fh); S->v59_son->fh_open = 0; }
            return;
        }
        __atomic_store_n(&S->v68_rla_ready, 0u, __ATOMIC_RELEASE);   /* the final image below replaces a pending one */
        if (fm && S->card_dead) {
            if (S->v59_son->fh_open) { S->close_(S->v59_son->fh); S->v59_son->fh_open = 0; }
            v59_son_log("v59_son_end_card_dead"); v68_end_log("v68_son_end");
            v68_order(V68_IDLE);
            return;
        }
        if (fm) {
            r = rls_stop(S->v59_son, &S->v59_ops);           /* drains the FIFO, closes AUDIO.PCM, writes AUDIO.RLA */
            v59_son_log(r == 0 ? "v59_son_end" : "v59_son_end_error");
            v68_end_log("v68_son_end");
            { lbuf l; l.n = 0; ls(&l, "v63_son_persist"); lkv(&l, "clip", S->clip_id); lkv(&l, "pcm_flushes", S->v63_son_flushes);
              lkv(&l, "rla_writes", S->v63_rla_writes); lkv(&l, "errors", S->v63_son_err); lflush(&l); }
            v68_order(V68_IDLE);
            return;
        }
    }
#endif
    if (S->card_dead) {                                       /* V22: nothing more on a card that failed */
        if (S->v59_son->fh_open) { S->close_(S->v59_son->fh); S->v59_son->fh_open = 0; }
        S->v59_son->active = 0;
        v59_son_log("v59_son_end_card_dead");
        return;
    }
    r = rls_stop(S->v59_son, &S->v59_ops);
    v59_son_log(r == 0 ? "v59_son_end" : "v59_son_end_error");
#ifdef RL_V68
    v68_end_log("v68_son_end");                   /* inline path: fifo=0 */
#endif
#ifdef RL_V63
    { lbuf l; l.n = 0; ls(&l, "v63_son_persist"); lkv(&l, "clip", S->clip_id); lkv(&l, "pcm_flushes", S->v63_son_flushes);
      lkv(&l, "rla_writes", S->v63_rla_writes); lkv(&l, "errors", S->v63_son_err); lflush(&l); }
#endif
}

#ifdef RL_V68
/* Sound thread gone (end of the worker, OFF). 0 = not running ; -1 = still running after 3 s (logged, memory kept). */
static int v68_stop_thread(void) {
    uint32_t i;
    S->v68_quit = 1;
    for (i = 0; i < V68_STOP_WAIT && S->v68_alive; i++) sleep_ms(2);
    if (!S->v68_alive) return 0;
    log1("v68_son_thread_still_running", 0);
    return -1;
}
#endif
static void v59_fini(void) {
    v59_son_stop();
#ifdef RL_V68
    if (v68_stop_thread() != 0) return;           /* still running: nothing unmapped under it */
#endif
    if (S->v59_son) sc3(SYS_munmap, (long)S->v59_son, (long)S->v59_son_bytes, 0);
    S->v59_son = 0;
#ifdef RL_V63
    if (S->v63_rla) sc3(SYS_munmap, (long)S->v63_rla, (long)S->v63_rla_bytes, 0);
    S->v63_rla = 0;
#endif
#ifdef RL_V68
    if (S->v68_fifo) sc3(SYS_munmap, (long)S->v68_fifo, (long)V68_FIFO_BYTES, 0);
    S->v68_fifo = 0;
#endif
}
