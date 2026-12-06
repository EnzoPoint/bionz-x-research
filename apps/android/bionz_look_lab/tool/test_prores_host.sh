#!/usr/bin/env bash
# Host test of the ProRes writer: build the same minimal FFmpeg for this machine
# (tool/build_ffmpeg_prores.sh --host), compile prores_writer.c with the test driver,
# write synthetic 16-bit gradient clips and check them with ffprobe and ffmpeg.
#
#   tool/test_prores_host.sh [work dir]
#
# Needs a C compiler, curl, and ffprobe/ffmpeg on PATH (any recent build; they only
# read the files). Exits 1 on the first failed check.
set -euo pipefail

app="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="${1:-$(mktemp -d)}"
mkdir -p "$work"
prefix="$work/ffmpeg-host"
for tool in ffprobe ffmpeg cc; do
  command -v "$tool" >/dev/null || { echo "test_prores_host: $tool not found" >&2; exit 1; }
done

bash "$app/tool/build_ffmpeg_prores.sh" --host --prefix "$prefix"

libs=(-lavformat -lavcodec -lavutil -lpthread -lm)
[[ "$(uname -s)" == Darwin ]] && libs+=(-framework CoreFoundation)
cc -std=c11 -O2 -Wall -Wextra -Werror -I"$prefix/include" \
  -o "$work/prores_writer_test" \
  "$app/android/app/src/test/cpp/prores_writer_test.c" \
  "$app/android/app/src/main/cpp/prores/prores_writer.c" \
  -L"$prefix/lib" "${libs[@]}"
t="$work/prores_writer_test"

"$t" colour
"$t" errors

fail() { echo "FAIL: $*" >&2; exit 1; }
probe() { ffprobe -v error -select_streams v:0 -show_entries "stream=$2" -of default=nw=1:nk=1 "$1"; }

check_clip() {  # file kind frames width height profile pix_fmt tag
  local f="$1" kind="$2" frames="$3" w="$4" h="$5" profile="$6" pix="$7" tag="$8"
  [[ "$(probe "$f" codec_name)" == prores ]] || fail "$f: not ProRes"
  [[ "$(probe "$f" profile)" == "$profile" ]] || fail "$f: profile $(probe "$f" profile), want $profile"
  [[ "$(probe "$f" pix_fmt)" == "$pix" ]] || fail "$f: pix_fmt $(probe "$f" pix_fmt), want $pix"
  [[ "$(probe "$f" codec_tag_string)" == "$tag" ]] || fail "$f: tag $(probe "$f" codec_tag_string), want $tag"
  [[ "$(probe "$f" r_frame_rate)" == 24000/1001 ]] || fail "$f: frame rate $(probe "$f" r_frame_rate)"
  [[ "$(probe "$f" avg_frame_rate)" == 24000/1001 ]] || fail "$f: average rate $(probe "$f" avg_frame_rate)"
  [[ "$(probe "$f" width)x$(probe "$f" height)" == "${w}x${h}" ]] || fail "$f: size"
  [[ "$(probe "$f" nb_frames)" == "$frames" ]] || fail "$f: $(probe "$f" nb_frames) frames, want $frames"
  [[ "$(probe "$f" color_space)" == bt709 && "$(probe "$f" color_transfer)" == bt709 \
     && "$(probe "$f" color_primaries)" == bt709 && "$(probe "$f" color_range)" == tv ]] || fail "$f: colour tags"
  local decoded_fmt=yuv422p10le
  [[ "$kind" == 4444 ]] && decoded_fmt=yuv444p10le
  local frame=5
  ffmpeg -v error -y -i "$f" -vf "select=eq(n\,$frame)" -frames:v 1 -pix_fmt "$decoded_fmt" -f rawvideo "$f.yuv"
  local verify_kind=$kind; [[ "$kind" == yuv ]] && verify_kind=hq
  "$t" verify "$f.yuv" "$verify_kind" "$w" "$h" "$frame"
  ffmpeg -v error -i "$f" -f null - || fail "$f: full decode failed"
  echo "ok: $f ($(probe "$f" profile), $(probe "$f" pix_fmt), $(probe "$f" r_frame_rate), $frames frames, $(wc -c < "$f" | tr -d ' ') bytes)"
}

W=1920 H=1080 N=24
"$t" write "$work/gradient_hq.mov" hq "$N" "$W" "$H"
check_clip "$work/gradient_hq.mov" hq "$N" "$W" "$H" HQ yuv422p10le apch
"$t" write "$work/gradient_yuv.mov" yuv "$N" "$W" "$H"
check_clip "$work/gradient_yuv.mov" yuv "$N" "$W" "$H" HQ yuv422p10le apch
"$t" write "$work/gradient_4444.mov" 4444 "$N" "$W" "$H"
# FFmpeg's ProRes decoder reports 4444 as 12-bit; prores_ks is fed 10-bit samples.
check_clip "$work/gradient_4444.mov" 4444 "$N" "$W" "$H" 4444 yuv444p12le ap4h
# Sound track: 16-bit PCM stored as is, aligned to the frames (the click lands on frame 12's first sample).
"$t" sound "$work/sound_hq.mov" "$N" 640 360
aprobe() { ffprobe -v error -select_streams a:0 -show_entries "stream=$1" -of default=nw=1:nk=1 "$work/sound_hq.mov"; }
[[ "$(aprobe codec_name)" == pcm_s16le ]] || fail "sound: codec $(aprobe codec_name)"
[[ "$(aprobe sample_rate)" == 48000 && "$(aprobe channels)" == 2 ]] || fail "sound: $(aprobe sample_rate) Hz $(aprobe channels) ch"
[[ "$(probe "$work/sound_hq.mov" nb_frames)" == "$N" ]] || fail "sound: video frames"
ffmpeg -v error -y -i "$work/sound_hq.mov" -map 0:a -f s16le -acodec pcm_s16le "$work/sound.s16"
want=$(( N * 48000 * 1001 / 24000 )); click=$(( 12 * 48000 * 1001 / 24000 ))
got=$(( $(wc -c < "$work/sound.s16") / 4 ))
[[ "$got" == "$want" ]] || fail "sound: $got sample frames, want $want"
read -r first right < <(python3 -I -c '
import struct, sys
d = open(sys.argv[1], "rb").read()
s = struct.unpack("<%dh" % (len(d) // 2), d)
first = next((i for i in range(0, len(s), 2) if s[i] != 0), -1) // 2
print(first, sum(1 for i in range(1, len(s), 2) if s[i] != 1000))' "$work/sound.s16")
[[ "$first" == "$click" ]] || fail "sound: click at sample $first, want $click"
[[ "$right" == 0 ]] || fail "sound: $right right-channel samples changed"
echo "ok: $work/sound_hq.mov (pcm_s16le 48000 Hz stereo, $got sample frames, click at $first)"
echo "test_prores_host: all checks passed ($work)"
