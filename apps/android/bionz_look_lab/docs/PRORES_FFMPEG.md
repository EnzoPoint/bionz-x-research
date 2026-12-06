# ProRes export: FFmpeg in Look Lab

Android has no ProRes encoder, so Look Lab carries a reduced FFmpeg that only writes
ProRes in a QuickTime `.mov`.

## What is built

- FFmpeg 9.0.3, unmodified official release tarball, pinned by SHA-256 in
  `tool/build_ffmpeg_prores.sh`.
- Kept: `libavutil`, `libavcodec` with the `prores_ks` encoder only, `libavformat`
  with the `mov` muxer only. Everything else is disabled (decoders, demuxers,
  filters, protocols, devices, network, swscale, swresample, external libraries).
- The app converts RGB to Y'CbCr itself and writes through its own `AVIOContext`
  (a file descriptor), so no FFmpeg protocol and no libswscale are needed.
- arm64-v8a, NDK 28.2, API 29, 16 KB page alignment, stripped.
- Size in the APK (stored uncompressed): libavutil.so 545 KB, libavformat.so 392 KB,
  libavcodec.so 264 KB, plus our libbionz_prores.so 18 KB: about 1.2 MB in all.

The Gradle task `buildFfmpegProres` runs the script before `ndk-build`. The first run
downloads the tarball (about 12 MB, needs network) and builds in about a minute; a
stamp in the prefix makes later runs a no-op. The prefix is
`~/.cache/bionz-look-lab/ffmpeg-prores-android` (or `/tmp/...` when the home path
has a space, which ndk-build cannot handle).

## Licence

- The configuration is LGPL only: no `--enable-gpl`, no `--enable-nonfree`. The script
  checks `config.h` and stops if the licence is anything but "LGPL version 2.1 or later".
- FFmpeg is linked dynamically: three separate `.so` files that a user can replace with
  their own build (same script, or any compatible configuration).
- The APK carries `assets/licenses/FFmpeg-NOTICE.txt` (version, source, build, how to
  replace the libraries) and `assets/licenses/FFmpeg-LGPL-2.1.txt` (licence text); both
  are added to Flutter's licence list by `lib/licenses.dart`.
- The source is the public FFmpeg release named in the notice; the build script is in
  this repository.
- ProRes is an Apple trademark; `prores_ks` is an independent encoder, not certified
  by Apple. The UI should say "ProRes (FFmpeg)" or similar, not imply an Apple product.

## Interface

- C: `android/app/src/main/cpp/prores/prores_writer.h` (open, add a frame, finish,
  abort). Input: RGB48 (16 bits per channel, already in the Rec.709 look) converted to
  10-bit Y'CbCr BT.709 video range, or YUV 4:2:2 10-bit planes as they are.
- Kotlin: `com.bionz.looklab.video.ProResWriter` (JNI) and `ProResExport.run`, which
  asks a `FrameSource` for each frame, reports progress, and aborts cleanly on cancel or
  error (no partial file left).
- Profiles: 422 HQ (`apch`, yuv422p10) and 4444 (`ap4h`, yuv444p10). The 4444
  bitstream allows 12 bits, but `prores_ks` only takes 10-bit samples, so 4444 here
  means full chroma, not more luma precision.
- Colour tags written: BT.709 primaries, transfer and matrix, video range.

## Tests

- `tool/test_prores_host.sh`: builds the same reduced FFmpeg for the build machine,
  compiles `prores_writer.c` with `src/test/cpp/prores_writer_test.c`, writes 24-frame
  1920x1080 gradient clips (RGB48 to 422 HQ, YUV to 422 HQ, RGB48 to 4444), and checks
  with ffprobe and ffmpeg: codec, profile, tag, pixel format, 24000/1001, frame count,
  colour tags, a decoded frame against the expected values (PSNR over 70 dB, more than
  256 luma levels), and error paths. Needs ffprobe and ffmpeg on PATH.
- `ProResExportTest` (JVM): order, progress, cancel, errors, settings checks.
- Not yet measured: encoding speed on a phone.
