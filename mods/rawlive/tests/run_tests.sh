#!/bin/bash
# Host tests of RawLive V68 (no camera). clang with AddressSanitizer, UndefinedBehaviorSanitizer and ThreadSanitizer.
#   test_core.c          : the pure core (rl_core.c) and the av-cam stub logic (rl_stub.c) in host mode.
#   test_v68_worker.c    : the real sound and worker code (rl_v59.c, rl_son.c, rl_v63.c, rd65.c, rb_core.c) in a fake camera
#                          (fake clock, stub, sound ring, card), card stalls, gap entries, and a replay of the card write
#                          times of a real 35 s clip; every PCM byte is checked against the fake ring.
#   test_v68_fifo_tsan.c : real POSIX threads over the real rl_son.c FIFO, under ThreadSanitizer (about 9 s).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/../src"
B="$(mktemp -d)"
trap 'rm -rf "$B"' EXIT
CC="${CC:-clang}"
"$CC" -std=c11 -O1 -Wall -Wextra -Werror -fsanitize=address,undefined -DRL_HOST -I"$SRC" \
  -o "$B/test_core" "$HERE/test_core.c" "$SRC/rl_core.c" "$SRC/rl_stub.c"
"$B/test_core"
"$CC" -std=gnu11 -O1 -Wall -Wextra -Werror -Wno-unused-function -fsanitize=address,undefined -I"$SRC" \
  -o "$B/test_v68_worker" "$HERE/test_v68_worker.c" "$SRC/rl_core.c"
"$B/test_v68_worker" > "$B/worker.out"
tail -n 3 "$B/worker.out"
"$CC" -std=gnu11 -O1 -g -Wall -Wextra -Werror -fsanitize=thread -I"$SRC" \
  -o "$B/test_v68_fifo_tsan" "$HERE/test_v68_fifo_tsan.c"
"$B/test_v68_fifo_tsan" > "$B/tsan.out"
tail -n 3 "$B/tsan.out"
echo "rawlive host tests: all passed"
