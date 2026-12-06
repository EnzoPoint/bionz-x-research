#!/usr/bin/env bash
# Build the smallest FFmpeg that writes ProRes in a QuickTime .mov, from the official
# release tarball (pinned by SHA-256). LGPL only: no --enable-gpl, no --enable-nonfree.
#
#   tool/build_ffmpeg_prores.sh --ndk <ndk dir> --prefix <dir>   # Android arm64-v8a, shared libs
#   tool/build_ffmpeg_prores.sh --host --prefix <dir>            # this machine, static libs (tests)
#
# Kept: libavutil, libavcodec (encoder prores_ks only), libavformat (muxer mov only).
# Dropped: every decoder, demuxer, filter, protocol, device, swscale, swresample, network,
# external library. The app writes through its own AVIOContext and converts RGB to
# Y'CbCr itself, so neither the file protocol nor libswscale is needed.
#
# The work tree lives in a cache folder without spaces (FFmpeg's configure refuses
# whitespace in paths); a stamp makes a second run a no-op. The stamp key covers the
# FFmpeg version, this script and the target, so any change rebuilds from scratch.
# The prefix gets include/, lib/ and share/ffmpeg-prores/{COPYING.LGPLv2.1,CONFIG.txt}.
# See docs/PRORES_FFMPEG.md.
set -euo pipefail

FFMPEG_VERSION="9.0.3"
FFMPEG_SHA256="ca9648b3add91f598ae8fecdddc18d8e58adc210efff22fd14a3ed39664aa7da"
FFMPEG_URL="https://ffmpeg.org/releases/ffmpeg-${FFMPEG_VERSION}.tar.xz"
ANDROID_API=29

ndk="" prefix="" host=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --ndk) ndk="$2"; shift 2 ;;
    --prefix) prefix="$2"; shift 2 ;;
    --host) host=1; shift ;;
    *) echo "build_ffmpeg_prores: unknown argument $1" >&2; exit 2 ;;
  esac
done
if [[ -z "$prefix" ]]; then echo "build_ffmpeg_prores: --prefix is required" >&2; exit 2; fi
if [[ $host -eq 0 && -z "$ndk" ]]; then echo "build_ffmpeg_prores: --ndk or --host is required" >&2; exit 2; fi

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

script_sum=$(sha256 "${BASH_SOURCE[0]}")
target=$([[ $host -eq 1 ]] && echo host || echo android-arm64)
key="${FFMPEG_VERSION}-${target}-${script_sum:0:12}"
if [[ -f "$prefix/share/ffmpeg-prores/STAMP" && "$(cat "$prefix/share/ffmpeg-prores/STAMP")" == "$key" ]]; then
  exit 0
fi

cache="${BIONZ_FFMPEG_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/bionz-look-lab/ffmpeg}"
if [[ "$cache" == *" "* ]]; then cache="/tmp/bionz-look-lab-ffmpeg-$(id -u)"; fi
mkdir -p "$cache"
tarball="$cache/ffmpeg-${FFMPEG_VERSION}.tar.xz"
if [[ ! -f "$tarball" || "$(sha256 "$tarball")" != "$FFMPEG_SHA256" ]]; then
  echo "build_ffmpeg_prores: downloading $FFMPEG_URL" >&2
  curl -fsSL -o "$tarball.part" "$FFMPEG_URL"
  mv "$tarball.part" "$tarball"
fi
got=$(sha256 "$tarball")
if [[ "$got" != "$FFMPEG_SHA256" ]]; then
  echo "build_ffmpeg_prores: SHA-256 mismatch for $tarball: $got" >&2
  rm -f "$tarball"; exit 1
fi

work="$cache/build-$key"
rm -rf "$work"; mkdir -p "$work"
tar -xJf "$tarball" -C "$work"
src="$work/ffmpeg-${FFMPEG_VERSION}"
stage="$work/prefix"

common=(
  --prefix="$stage"
  --disable-everything --disable-autodetect
  --disable-programs --disable-doc --disable-network
  --disable-avdevice --disable-avfilter --disable-swscale --disable-swresample
  --disable-debug --enable-small
  --enable-avutil --enable-avcodec --enable-avformat
  --enable-encoder=prores_ks --enable-muxer=mov
  --enable-pthreads
)

if [[ $host -eq 1 ]]; then
  extra=(--enable-static --disable-shared)
else
  case "$(uname -s)" in
    Darwin) tc_host=darwin-x86_64 ;;
    Linux) tc_host=linux-x86_64 ;;
    *) echo "build_ffmpeg_prores: unsupported build machine $(uname -s)" >&2; exit 1 ;;
  esac
  tc="$ndk/toolchains/llvm/prebuilt/$tc_host"
  cc="$tc/bin/aarch64-linux-android${ANDROID_API}-clang"
  [[ -x "$cc" ]] || { echo "build_ffmpeg_prores: no NDK compiler at $cc" >&2; exit 1; }
  extra=(
    --enable-shared --disable-static --enable-pic
    --enable-cross-compile --target-os=android --arch=aarch64 --cpu=armv8-a
    --cc="$cc" --cxx="$cc++" --ld="$cc"
    --ar="$tc/bin/llvm-ar" --nm="$tc/bin/llvm-nm" --ranlib="$tc/bin/llvm-ranlib"
    --strip="$tc/bin/llvm-strip" --sysroot="$tc/sysroot"
    --extra-cflags="-Os -ffunction-sections -fdata-sections"
    # 16 KB pages: required for apps targeting Android 15 and later.
    --extra-ldflags="-Wl,--gc-sections -Wl,-z,max-page-size=16384"
  )
fi

(
  cd "$src"
  ./configure "${common[@]}" "${extra[@]}" > "$work/configure.log" 2>&1 \
    || { tail -40 "$work/configure.log" >&2; echo "build_ffmpeg_prores: configure failed, see $work/configure.log" >&2; exit 1; }
  # Refuse anything but an LGPL build.
  license=$(grep -E '^#define FFMPEG_LICENSE ' config.h | cut -d'"' -f2)
  if [[ "$license" != "LGPL version 2.1 or later" ]]; then
    echo "build_ffmpeg_prores: unexpected licence '$license'" >&2; exit 1
  fi
  grep -q '^#define CONFIG_GPL 0' config.h && grep -q '^#define CONFIG_NONFREE 0' config.h \
    || { echo "build_ffmpeg_prores: GPL or nonfree enabled" >&2; exit 1; }
  jobs=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)
  make -j"$jobs" > "$work/make.log" 2>&1 \
    || { tail -40 "$work/make.log" >&2; echo "build_ffmpeg_prores: make failed, see $work/make.log" >&2; exit 1; }
  make install > "$work/install.log" 2>&1
  mkdir -p "$stage/share/ffmpeg-prores"
  cp COPYING.LGPLv2.1 "$stage/share/ffmpeg-prores/"
  # The configuration line names local folders: keep only their role.
  configuration=$(grep -E '^#define FFMPEG_CONFIGURATION ' config.h | cut -d'"' -f2)
  configuration=${configuration//"$stage"/<prefix>}
  [[ -n "$ndk" ]] && configuration=${configuration//"$ndk"/<ndk>}
  {
    echo "FFmpeg $FFMPEG_VERSION ($FFMPEG_URL, SHA-256 $FFMPEG_SHA256)"
    echo "License: $license"
    echo "Configuration: $configuration"
  } > "$stage/share/ffmpeg-prores/CONFIG.txt"
)

if [[ $host -eq 0 ]]; then
  for lib in "$stage"/lib/*.so; do "$tc/bin/llvm-strip" --strip-unneeded "$lib"; done
fi
echo "$key" > "$stage/share/ffmpeg-prores/STAMP"
rm -rf "$prefix"; mkdir -p "$(dirname "$prefix")"
cp -R "$stage" "$prefix"
rm -rf "$work"
