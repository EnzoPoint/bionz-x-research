#!/bin/bash
# Host tests of RawLive V71.3 (no camera). clang with AddressSanitizer, UndefinedBehaviorSanitizer and ThreadSanitizer.
#   test_core.c          : the pure core (rl_core.c) and the av-cam stub logic (rl_stub.c) in host mode.
#   test_v71_worker.c    : the real sound and worker code (rl_v59.c, rl_son.c, rl_v63.c, rd65.c, rb_core.c) in a fake camera
#                          (fake clock, stub, sound ring, card), card stalls, gap entries, and a replay of the card write
#                          times of a real 35 s clip; every PCM byte is checked against the fake ring.
#   test_v71_son.c       : the real rl_son.c: 64 KiB blocks only during a clip, a 3 s card stall, two clips with an error in
#                          the first, "busy" at start, AUDIO.RLA image bounded by what the card holds.
#   test_v68_fifo_tsan.c : real POSIX threads over the real rl_son.c FIFO (V71 fixes on), under ThreadSanitizer (about 9 s).
#   test_v71.c           : the real rl_osd58.c: the white RAW mark and the card mark only in their boxes, REC and timer intact.
#   test_v711.c          : real code of the audit fixes (copied out of src/ by gen_v711.py): half-press quick return,
#                          watch-thread pipeline cut, busy flag around the sound, "RAW : ECHEC" message expiry.
#   test_v712.c          : real code of the 4K refusal (gen_v712.py) on a fake CamPig0 page, screen message, 736 / 720 bands;
#                          built twice, the second time with -DRL_V713=1 (early ON check, +0x804 logged, throttled resume).
#   test_v712_f1.c       : the pipeline cut on two 250 ms sub-windows (synthetic cases), and with -DRL_V713=1 the 2 s average.
#   test_v71_s1.c        : half-press (S1) model through the real rd64.c / rd65.c, V68 and V71 rules, on a synthetic clip
#                          where Sony doubles its rate 1 s after the press (data/s1_synthetic_doubling.log).
# Not here (they need the owner's camera logs, card copies or Sony firmware files): the replays of real clips C0018, C0020,
# C0021, the v70c card-diagnostics replay, and the firmware fingerprint table check.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/../src"
B="$(mktemp -d)"
trap 'rm -rf "$B"' EXIT
CC="${CC:-clang}"
PY="${PYTHON:-python3}"
SAN=(-std=gnu11 -O1 -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -I"$SRC")
fail_tail() {   # $1 = output file: print its last line, fail if it reports failures
  tail -n 1 "$1"
  if tail -n 1 "$1" | grep -qE "[1-9][0-9]* failures|FAIL"; then echo "failures in $1" >&2; exit 1; fi
}

"$CC" -std=c11 -O1 -Wall -Wextra -Werror -fsanitize=address,undefined -DRL_HOST -I"$SRC" \
  -o "$B/test_core" "$HERE/test_core.c" "$SRC/rl_core.c" "$SRC/rl_stub.c"
"$B/test_core"

"$CC" "${SAN[@]}" -o "$B/test_v71_worker" "$HERE/test_v71_worker.c" "$SRC/rl_core.c"
"$B/test_v71_worker" > "$B/worker.out"; fail_tail "$B/worker.out"

"$CC" "${SAN[@]}" -o "$B/test_v71_son" "$HERE/test_v71_son.c"
"$B/test_v71_son" > "$B/son.out"; fail_tail "$B/son.out"

"$CC" -std=gnu11 -O1 -g -Wall -Wextra -Werror -fsanitize=thread -DRL_V71A=1 -I"$SRC" \
  -o "$B/test_v68_fifo_tsan" "$HERE/test_v68_fifo_tsan.c"
"$B/test_v68_fifo_tsan" > "$B/tsan.out"; fail_tail "$B/tsan.out"

"$CC" "${SAN[@]}" -o "$B/test_v71" "$HERE/test_v71.c"
"$B/test_v71" > "$B/osd.out"; fail_tail "$B/osd.out"

"$PY" -I "$HERE/gen_v711.py" "$SRC" "$B/v711_real.inc"
"$CC" "${SAN[@]}" -I"$B" -o "$B/test_v711" "$HERE/test_v711.c"
"$B/test_v711" > "$B/v711.out"; fail_tail "$B/v711.out"

"$PY" -I "$HERE/gen_v712.py" "$SRC" "$B/v712_real.inc"
"$CC" "${SAN[@]}" -I"$B" -o "$B/test_v712" "$HERE/test_v712.c" "$SRC/rl_core.c"
"$B/test_v712" > "$B/v712.out"; fail_tail "$B/v712.out"
"$CC" "${SAN[@]}" -DRL_V713=1 -I"$B" -o "$B/test_v713" "$HERE/test_v712.c" "$SRC/rl_core.c"
"$B/test_v713" > "$B/v713.out"; fail_tail "$B/v713.out"

"$CC" "${SAN[@]}" -I"$B" -o "$B/test_v712_f1" "$HERE/test_v712_f1.c"
"$B/test_v712_f1" > "$B/f1.out"; fail_tail "$B/f1.out"
"$CC" "${SAN[@]}" -DRL_V713=1 -I"$B" -o "$B/test_v713_f1" "$HERE/test_v712_f1.c"
"$B/test_v713_f1" > "$B/f13.out"; fail_tail "$B/f13.out"

for v in "" "-DRL_V71S=1"; do
  "$CC" "${SAN[@]}" $v -o "$B/test_v71_s1" "$HERE/test_v71_s1.c"
  "$B/test_v71_s1" "$HERE/data/s1_synthetic_doubling.log" | grep -v "^VIEWS"
done
echo "rawlive host tests: all passed"
