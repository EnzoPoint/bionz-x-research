/* rl_thin65.h -- RawLive V65: even skipping of views when the card is behind. Pure C, host-testable
 * (build-v65/test_v65_worker.c). Offline, never run on a camera.
 * Called by write_batch with the views just picked (oldest first, at most 6). Switch: on at V65_THIN_ON views waiting
 * (picked + still FILLED) while the capture runs, off at V65_THIN_OFF or in a pause. On: entries 1, 3, 5 of the pick are
 * skipped (one view in two, evenly), entries 0, 2, 4 kept ; a skipped view adds 1 + its own lost_before to the next kept
 * view's lost_before (carry kept across files). Returns the number kept ; idx[0..kept-1] kept, drop[0..*nd-1] skipped. */
#ifndef RL_THIN65_H
#define RL_THIN65_H
#include <stdint.h>
#ifndef V65_THIN_ON
#define V65_THIN_ON       8u
#define V65_THIN_OFF      4u
#endif
enum { V65_THIN_EV_ON = 1u, V65_THIN_EV_OFF = 2u };
static uint32_t v65_thin_apply(uint32_t *thin, uint32_t backlog, uint32_t paused, uint32_t *idx, uint32_t n,
                               const volatile uint32_t *lost_before, uint32_t *carry, uint32_t *extra,
                               uint32_t *drop, uint32_t *nd, uint32_t *ev) {
    uint32_t i, k = 0, c = *carry;
    *ev = 0; *nd = 0;
    if (!*thin && backlog >= V65_THIN_ON && !paused) { *thin = 1; *ev = V65_THIN_EV_ON; }
    else if (*thin && (backlog <= V65_THIN_OFF || paused)) { *thin = 0; *ev = V65_THIN_EV_OFF; }
    for (i = 0; i < n; i++) {
        uint32_t s = idx[i];
        if (*thin && (i & 1u)) { c += 1u + lost_before[s]; drop[(*nd)++] = s; continue; }
        extra[k] = c; c = 0; idx[k++] = s;
    }
    *carry = c;
    return k;
}
#endif
