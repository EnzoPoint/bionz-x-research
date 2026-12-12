# RawLive V71.3 (RAW video, ILCE-6400 firmware 2.00 build 8.2.5.7)

> [!WARNING]
> **Experimental.** RawLive records RAW video with a variable frame rate: on a card writing about 40 MB/s, 16 to 27 % of the output frames are repeats of the previous real view (more during viewfinder pauses). Use it for planned, slow shots, not for anything you cannot film again.

> [!IMPORTANT]
> **V71.3 has not run on a real camera yet.** Its host tests are green and the code was reviewed, but the first camera session is still to come. V1 (V68), the version tried on a camera, stays on the `feat/rawlive-v1` branch and in the V1 release.

New to it? Read the step-by-step **[user guide](GUIDE.md)** first. This page is the technical summary.

## What changed since V1 (V68)

- **Geometry menu**: 1134 | 1080 | 858 | **844** (default) | 736 | 720. 1090 is gone and 736 is new: Mod Loader takes 6 choices per item at most. 736 makes the same file size as 720 with 16 more lines.
- **New setting "Viseur" (viewfinder)**: **Pause** (default, as in V1) or **Continu (essai)**, a trial that tries to resume a sparse capture in the viewfinder once Sony's viewfinder rate has been steady for 2 s, and stays paused otherwise.
- **"RAW" mark**: a small white "RAW" next to the REC timer, so the fake REC screen cannot be taken for Sony's.
- **Card mark**: a small square right of REC, green when the measured card speed covers the chosen lines, orange when it does not. Nothing changes on its own.
- **Silent failure caught**: if a clip writes nothing, a red **"RAW : ECHEC / AUCUN FICHIER"** shows for 4 s and the clip is closed cleanly (with the stop beep).
- **4K and anything but HD 24p are refused at ON, before anything is hooked**: "PASSE EN HD 24P / PAS 4K". The same check runs at every clip start and before every resume after a pause.
- **Firmware fingerprint at ON**: the bytes around both hook sites and Sony's beep function must match build 8.2.5.7, or ON is refused and nothing is done.
- **Shorter loss after a half-press**: after the shutter half-press the capture comes back sooner (about 40 more frames, 484 instead of 444 out of 533, on one replayed 22 s clip with two half-presses). The pipeline is cut on two low 250 ms windows in a row instead of one 0.5 s window, so an isolated hiccup of Sony no longer costs a second, and a 2 s average under 20 per second also cuts it.
- **Sound fixes** (audit of V68): only full 64 KiB blocks during a clip (about 3 writes a second instead of 6), counters reset at each clip so a card error in one clip no longer leaves the next ones silent, a "busy" sound start handled cleanly.
- **Card diagnostics in the log**: card info at ON, each slow write, and a per-clip summary.

## What it does

- In 24p movie mode, the record button (REC, or C1 / C2 if you choose them) starts a **RAW clip instead of Sony's 8-bit movie**.
- Each view is Sony's own live RAW readout: **11-bit Bayer, 2016 pixels wide**, 1134 lines at most, without Sony's sharpening, noise reduction or white balance.
- The views go straight to the SD card, a few per `.RLF` file, under `RAWLIVE/Cnnnn/`. Each view carries its time from the camera clock, so the app places it at the right moment.
- **Sound**: the camera microphone, 48 kHz stereo 16-bit (the same sound Sony puts in its MP4), in `AUDIO.PCM`, with a sync table `AUDIO.RLA`. A dedicated thread copies it every 150 ms into an 8-second RAM buffer, so a slow card write does not lose sound.
- **Screen**: a fake Sony REC display (red REC, timer, a small white "RAW" and the card mark) while a clip runs, and a short beep at start and stop.
- **Viewfinder**: putting your eye to the viewfinder **pauses the RAW capture** (the frozen image is held in the clip, sound and timer go on); it resumes when you go back to the rear screen. "Viseur: Continu (essai)" is a trial that may resume in the viewfinder.
- **HD 24p only.** Any other frame rate or 4K is refused with a message, before anything is hooked.
- At ON the mod checks the firmware (fingerprint of the hook sites) and refuses anything but 8.2.5.7, then tests the card speed and shows advice for the line choice.

## RAM only

- RawLive is loaded by Mod Loader v2 into the camera's RAM. Nothing is written to flash, to `Backup.bin` or to `/setting`.
- While it runs it changes capture registers and places a small routine in av-cam's RAM; OFF puts them back.
- **OFF in MENU -> Mods, or a restart, undoes everything.** After every restart it is gone and must be turned ON again.
- Do not run it together with WiFiSync: both use the camera's memory and the card.
- Worst case seen during development: the camera freezes and you must pull the battery. Nothing permanent was ever left behind.

## Menu (MENU -> Mods -> RawLive)

The menu labels are the ones of the frozen file (four of them are French; translating them would change its SHA-256).

| Item | Choices (default first in bold) | Meaning |
| :--- | :--- | :--- |
| Trigger | **REC** / C1 / C2 | The button that starts and stops a RAW clip. With C1 or C2, REC still films Sony's movie. |
| Geometry (24p only) | 1134 full / 1080 1080p / 858 2.35:1 / **844 2.39:1** / 736 band / 720 band | Lines kept per view (all 2016 wide). Fewer lines = wider shape, less data, more real views per second. |
| Max clip | 30 s / 2 min / **until card** | Clip length limit. |
| Affichage (Display) | **REC Sony** / Off | Fake Sony REC screen during a clip. |
| Son (Sound) | **On** / Off | Record the microphone. |
| Bip (Beep) | **On** / Off | Beep at start and stop. |
| Viseur (Viewfinder) | **Pause** / Continu (essai) | Pause: the viewfinder pauses capture (as in V1). Continu: trial, may resume a sparse capture in the viewfinder. |

### Real views per second (measured on one card, about 40 MB/s)

| Lines | Shape | Real views per second | Repeated frames in the output |
| :--- | :--- | :--- | :--- |
| 720 / 736 | about 2.8:1 / 2.7:1 band | about 20 (736 not measured) | about 16 % |
| 844 | 2.39:1 | about 17.5 | about 27 % |
| 858 to 1134 | 2.35:1 to 16:9 | fewer; needs a faster card | not measured |

Measured on 4 clips with V67 (same capture code as V68) on 2026-12-06, not yet with V71.3. Even at 720 lines the capture tops out near 20 views per second: the card is not the only limit.

## Known limits

- **Variable frame rate.** Missing views are counted in the files and the app fills them by repeating the previous view; a pan shows the stutter.
- **Half-press still costs frames**, fewer than in V1 (model of a replayed clip, not measured on a camera). Focus before REC, or use manual focus.
- **Viewfinder pauses capture** for as long as your eye is there (with Viseur on Pause; Continu is untested on a camera).
- **Slow or nearly full card**: writes of 3 s happen; the capture drops views meanwhile. When the card is full the clip ends and is closed cleanly. Use a freshly formatted, dedicated card.
- **Resolution**: 2016 wide is a reduced sensor readout; real detail is probably below Sony's 1080p and fine patterns can show moiré. Not yet compared side by side.
- **No playback in the camera.** You see your clips only in the app or on a computer.
- **MENU and Playback** are swallowed by the first press while REC is the trigger.
- **On-screen messages are in French** (see the guide's troubleshooting for what they mean).
- **The fake REC screen can mislead**: the "RAW" mark and the "RAW : ECHEC" message help, but check the RAWLIVE folder before assuming the shot is safe.
- **Untested**: clips longer than about 40 s, heat, low battery, cards of other brands.
- **One body, one build**: ILCE-6400 firmware 2.00, build 8.2.5.7 (Sony's public updater). Every address is fixed; the mod refuses other builds at ON (fingerprint checked against 8.2.6.0, ILCE-6400A, 7C and ZV-E10 firmware files: all refused).
- File size: about 2.3 MB per view at 844 lines, about 2.4 GB per minute.

## Getting clips into Look Lab

1. Turn RawLive OFF (or switch the camera off) so the last files are closed.
2. Read the card in a **USB card reader** on the phone (recommended, 30 to 60 s for a 40 s clip). WiFiSync also lists RAWLIVE clips but is slow (about 4 MB/s, several minutes per clip).
3. Look Lab -> Gallery -> RAW video -> choose the SD card, pick the clip, Get it, then Develop and Export (HEVC 10-bit, ProRes (FFmpeg) or a DNG sequence, with sound).
4. The clip screen shows the share of real views and the longest still. Frame fill: **Repeat** (default, real images only, a view is held until the next), **Blend** (smoother, but the cross-faded frames are not real images) or **Variable frame rate** (HEVC MP4 only, each real view at its own time; muxing not yet verified on a real phone). DNG exports list repeated frames in `_frames.csv`.

## Files on the card

```
RAWLIVE/
  C0001/
    F0000000.RLF   a few RAW views each: a 4 KiB header (geometry, view times, dropped-view counts) and the views
    F0000001.RLF   ...
    AUDIO.PCM      sound, 48 kHz stereo 16-bit little-endian
    AUDIO.RLA      sync table between sound bytes and camera time (gap entries where sound was lost)
```

The camera log is `/tmp_bt/mods/rawlive.log` (RAM, gone at restart).

## Install

- **Phone**: Look Lab -> Mods -> RawLive (ILCE-6400 build 8.2.5.7 only), after Mod Loader v2 is installed. The app shows the RAM warning before anything is sent.
- **Computer**: copy `RAWLIVE-24P-V713.mod` to `mods/` on the card or push it to `/tmp_bt/mods/` with the debugger, as for any SMOD v2 mod ([mods/README.md](../README.md)).
- Then MENU -> Mods -> RawLive -> ON.

## Rebuild

```bash
bash mods/rawlive/build_docker.sh      # offline, mlv2-build:24.04 image, --network none
cat mods/rawlive/out/SHA256SUMS
```

Expected (the committed `RAWLIVE-24P-V713.mod`):

```
6ec3571faecc8173f84551d670c9d76d78074ec15db4bd102da0f958b5339a92  RAWLIVE-24P-V713.mod  (202,596 bytes)
d20fa0021bb59d86f425d95e354f3e94a1afbc1986773dddbb79c7538f082752  rl_stub_v71.bin       (3,180 bytes, av-cam stub, unchanged since V55)
```

`build.sh` uses `tools/research/pack_mod_v2.py` and `tools/native_camera/mlv2/mod_v2.ld` of this repository and checks that the package has exactly three relocated words, all in `libObj.so`. The sources keep their `RL_Vxx` blocks: V71.3 is built with all of them on (up to `RL_V713`), and removing the older ones by hand would risk changing the frozen file.

## Host tests

```bash
bash mods/rawlive/tests/run_tests.sh   # clang; ASan, UBSan, TSan; about 25 s; no camera
```

- `test_core.c`: RLF header, zones and card-cluster padding, view choice, and the av-cam stub on simulated registers.
- `test_v71_worker.c`: the real sound and writer code in a fake camera (card stalls of 3, 5 and 16 s, sound thread blocked, `/dev/mem` busy, replay of the card write times of a real 35 s clip); every PCM byte is checked; 3,044 checks.
- `test_v71_son.c`: the real sound module: 64 KiB blocks, a 3 s card stall, two clips with an error in the first (the second keeps its sound), "busy" at start; 14 checks.
- `test_v68_fifo_tsan.c`: real threads over the real sound FIFO (V71 fixes on) under ThreadSanitizer.
- `test_v71.c`: the "RAW" mark and the card mark stay in their boxes, REC and timer intact; 38 checks.
- `test_v711.c`: real code of the audit fixes, copied out of `src/` by `gen_v711.py` (half-press quick return, watch-thread pipeline cut, silent-failure watch, "RAW : ECHEC" message); 35 checks.
- `test_v712.c`: real code of the 4K refusal (`gen_v712.py`) on a fake capture register page (HD accepted, 4K 24p and 30p refused, unmapped page or fault refused), messages, 736 / 720 bands; 70 checks, and 1,585 with `-DRL_V713=1` (early ON check, throttled resume).
- `test_v712_f1.c`: the pipeline cut on two low 250 ms windows and the 2 s average (synthetic cases); 42 and 43 checks.
- `test_v71_s1.c`: half-press model through the real `rd64.c` / `rd65.c`, V68 and V71 rules, on a synthetic clip (`data/s1_synthetic_doubling.log`).

Left out because they need files that are not in this repository: the replays of the owner's real clips (camera logs and card copies), the card-diagnostics replay, the firmware fingerprint table check (Sony firmware files), and the Unicorn tests of the two hooks (Sony's `libObj.so` and `im.elf`).

## Hooks and what is touched

- `libObj.so` + `0x0655a598` (event push: REC / C1 / C2) and `+ 0x06443430` (PPF submit: fake REC display), both checked against their original bytes by Mod Loader v2 before ON.
- Read-only `/dev/mem` page reads of the sound ring (address and size confirmed on the camera) and of the AudioIp channel pointers; never `+0x1C` or `+0x3C`.
- Read-only reads of CamPig0 `+0x884` (input width: HD or 4K) and `+0x804` (logged only), on a page the writer already maps.
- Read-only reads of `libObj.so` bytes at the two hook sites and at `beepPlay` for the firmware fingerprint.
- Capture route registers (CamPig0 W0/W1) and an av-cam stub page while armed, restored at OFF.

## Status

- **V71.3: host tests green, code reviewed, not yet run on a camera.** It is not yet tried in the emulator either.
- Its base: V67 run on one ILCE-6400 8.2.5.7 on 2026-12-06 (4 clips, about 2 min 20 s, no crash); V68 (V1, sound thread) tried by the owner the same evening, sound kept across slow card writes (owner's observation). No camera log is published.
- Not yet: a first camera session with V71.3, endurance run, other cards, other builds and bodies.
