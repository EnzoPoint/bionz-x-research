# Porting WiFiSync to another firmware build or body

This guide is for someone who owns a camera that WiFiSync does not cover yet and wants
to make it work there without sending anyone their firmware. It has two parts:

- [Part 1](#part-1-another-build-of-a-covered-body): another firmware build of a body
  WiFiSync already supports (first case: ILCE-6400 2.00 build `8.2.6.0`). The build needs a
  *camera profile*; a tool checks whether an existing one fits and makes a new one from the
  build's files.
- [Part 2](#part-2-porting-wifisync-to-a-new-body): a new body (first case: ILCE-6400A
  1.01, whose profile is committed). The same tool makes its profile; what a profile does
  not cover is listed there and stays manual.

WiFiSync itself is described in [mods/wifisync/README.md](../mods/wifisync/README.md). One
package serves every body and build: at ON the mod picks the camera profile whose libraries
are the running ones ([README, Camera profiles](../mods/wifisync/README.md#camera-profiles)).

## Ground rules

- **No firmware bytes in the repository.** Your `im.elf`, libraries and dumps stay on your
  computer. The repository already ignores them (`*.elf`, `*.so`, `*.bin`, `/firmware`,
  `/dumps`, `/artifacts`); keep them under `artifacts/private/` or outside the clone. What
  you publish is a *camera profile*: sizes, offsets, hashes and one pointer-sized literal
  word, never code bytes. The header generator refuses a profile that carries a long hex
  string outside its SHA-256 fields.
- **Read-only on the camera.** The only write is the usual RAM-only install of
  `WiFiSync.mod` through Mod Loader v2 (at ON the mod itself changes, in RAM only, 12 bytes
  of `libmpr.so` and two `im.elf` GOT words; OFF puts them back). Reading files is fine;
  reading `/dev/mem` in large blocks, `camera_debugger mem` over large ranges, `telnetd`,
  remounts and flash writes are not.
- **First camera test supervised**, with someone watching the camera (Part 1, step 7).

## Part 1: another build of a covered body

### What a build needs

At ON, WiFiSync reads the size and the FNV-1a of the first 4096 bytes of
`/usr/lib/libInfraFsys.so` and `/usr/lib/libmpr.so`, and uses the first camera profile
(`mods/wifisync/camera_profiles/<id>.json`, in file name order) that has both. A build whose
libraries no profile has is refused at ON (`camera_profile_none`), before anything else of a
profile is used. The chosen profile then gives the offsets and hashes of the six Fsys entry
points and of the capture site (`MprMonCtrl::ConPutWriteStill` in `libmpr.so`), which the
mod checks before it uses them, and, when the build has one, a suspend-hook section.

The suspend hook: when the camera goes to sleep, Sony's `im.elf` writes `mem` or `warm` to
`/sys/power/state`. If WiFiSync's Wi-Fi driver is still loaded then, the camera crashes on
the next suspend. So at ON, WiFiSync redirects two of `im.elf`'s GOT words (its `open` and
`close`) to its own functions, and stops the Wi-Fi when `im.elf` opens that file.

That is only safe if the running `im.elf` is the one the mod expects. The suspend-hook
section of a profile (`suspend_hook`) says where four pieces sit and what they hash to: the
function that writes `/sys/power/state`, its path string, and the `open@plt` and `close@plt`
stubs it calls; plus the two GOT words. At ON the mod tries the section of the profile its
libraries matched first, then the other profiles' sections in table order, and uses the
first whose four ranges hash the same in the running `im.elf` (it reads nothing that
`/proc/self/maps` does not show as mapped). If none does, WiFiSync runs without the hook.

So a build raises two questions: does a profile have its libraries (if not, ON is refused),
and does a suspend-hook section fit its `im.elf` (if not, there is no hook).

### Step 1: try it as is

Your build may already be covered. Between `8.2.5.7` and `8.2.6.0`, for example, the
WiFiSync hook site in `libmpr.so` has the same 12 original bytes (at another offset) and
the six Fsys entry points have the same offsets and identity bytes
([map, C24](map/mods.md)), so the `im.elf` code may well be unchanged too. Two ways to find
out, both without writing anything:

**Offline, with your files** (step 2 says how to get them):

```bash
python tools/wifisync_hook_profile.py check --firmware-dir path/to/firmware
# im.elf alone (its libraries are looked for in ../lib next to a bin/im.elf, else beside it; --libs DIR names them):
python tools/wifisync_hook_profile.py check path/to/im.elf
# or straight from a read-only partition dump:
python tools/wifisync_hook_profile.py check --from-dump path/to/nflasha15.bin
```

`--firmware-dir` takes an extracted `/usr` tree (`bin/im.elf`, `lib/libmpr.so`,
`lib/libInfraFsys.so`), a flat folder with the three files, or an unpacked Sony updater. The
root file system's `version.txt` (`/version.txt` on the camera, in `nflasha7`) names the
body: the tool looks for it next to the files, in `root/` beside an extracted `usr/`, or in
the unpacked updater (else `analyze --system-version`).

`check` first says whether the two libraries match a profile. Then it hashes every range of
every suspend-hook section at that section's addresses in your file, checks the two GOT
words against your file's relocations, and runs the analysis of step 3 on your file to
confirm it finds the same thing. On the public `8.2.5.7` files (lines shortened with `...`):

```text
libmpr.so: 12740352 bytes, FNV-1a 4096 0x7a4ed0d1
libInfraFsys.so: 411548 bytes, FNV-1a 4096 0x61e41f02
LIBRARIES MATCH ilce6400-fw200-8257: the mod would pick this profile at ON (expect 'camera_profile 2799968002' in its log). Check its offsets with: verify camera_profiles/ilce6400-fw200-8257.json
im.elf: ... (21868 bytes, SHA-256 866729eb0bc1e6f5...)
MATCH ilce6400-fw200-8257 suspend hook (the same file)
no    ilce6400a-fw101-8276 suspend hook: differs at ...
The analysis of this file agrees: one function writes /sys/power/state, through these PLT stubs and GOT words.
The mod would use the suspend hook of ilce6400-fw200-8257 on this im.elf: expect 'hook_profile 2254907883' then 'suspend_hook 1' in its log at ON.
```

- `LIBRARIES MATCH <id>`: the mod would choose that profile on your body. `No camera
  profile has these libraries` means ON is refused on this build: make a profile (steps 2
  to 4).
- `MATCH <id> suspend hook`: that section fits your `im.elf`, even when it belongs to
  another profile (the mod tries the others after its own). `No camera profile's suspend
  hook fits this im.elf.` is followed either by where the analysis finds the suspend writer
  (the profile you make in step 3 gets a suspend-hook section) or by `NO PROFILE:` and why
  (see [When the writer is not found](#when-the-writer-is-not-found)).
- Exit code 0: the libraries match (or were not given) and a section fits (or no `im.elf`
  was given). 1: no profile has the libraries, or no section fits. 2: the `im.elf` is not
  an ARM ELF32 executable.

On `8.2.6.0`: the committed `ilce6400-fw200-8260` profile was made from a read-only
`8.2.6.0` dump, and its library values equal the ones the former single-build `8.2.6.0`
package pinned, so `LIBRARIES MATCH ilce6400-fw200-8260` (`camera_profile 2797975078`)
means your libraries are those. That dump's `im.elf` (21,820 bytes) differs from the
`8.2.5.7` one but has the same suspend writer, path, PLT stubs and GOT words, so on such an
`im.elf` both the `8.2.5.7` and the `8.2.6.0` sections print `MATCH`; the mod uses its own
profile's first (`hook_profile 2877222145`).

Exit code 0 means nothing to port: build the package (step 5), run the checks (step 6) and
do the supervised test (step 7). Please still report the result (step 8): a match on a new
build is worth recording in the profile's `also_seen_on`.

**On the camera**, if you already run WiFiSync: switch it ON and read `/status`
(`"camera_profile"` names the profile in use; `"suspend_hook":1` and
`"suspend_protection":"hook"` = protected) or the log (`camera_profile <n>`, then
`hook_profile <n>` and `suspend_hook 1`). Two other outcomes:

- No profile has the libraries: ON is refused before anything of a profile is used. The
  log `/tmp_bt/mods/wifisync.log` has `lib_fsys_len`, `lib_fsys_fnv`, `lib_mpr_len`,
  `lib_mpr_fnv` (your body's fingerprint, in decimal), then `camera_profile_none <number of
  profiles>` and `on_refused_profile`. The menu still shows ON and there is no `/status`.
- A profile has the libraries but no section fits the `im.elf`: WiFiSync still starts,
  without the hook: `suspend_hook_unavailable` in the log, `"suspend_hook":0` and
  `"suspend_protection":"unavailable for this firmware build"` in `/status`. Then turn
  WiFiSync OFF before the camera sleeps, and after a sleep with WiFiSync ON restart the
  camera instead of pressing OFF (what that mode covers and what it does not:
  [README, Without the suspend hook](../mods/wifisync/README.md#without-the-suspend-hook)).

If neither way shows a full match, continue with step 2.

### Step 2: get your files, read-only

You need `im.elf` (in `/usr/bin`) and the two libraries `libmpr.so` and `libInfraFsys.so`
(in `/usr/lib`). All three are on partition `nflasha15` (ext2), mounted at `/usr`. Put them
in one folder under `artifacts/private/`, flat (`im.elf`, `libmpr.so`, `libInfraFsys.so`)
or as `bin/` and `lib/`: that folder is the `--firmware-dir` of the next steps. The examples
use `artifacts/private/fw-8260/`. Any of these gives the same files; pick the one you can
do.

**A. From a partition dump** you already have (for the ILCE-6400, the E0477 set under
`dumps/a6400-nflasha-readonly/`). The tool reads `/bin/im.elf`, `/lib/libmpr.so` and
`/lib/libInfraFsys.so` from it with `debugfs -c`, which opens the image read-only, into a
temporary folder, and checks that the dump did not change:

```bash
python tools/wifisync_hook_profile.py analyze --from-dump dumps/a6400-nflasha-readonly/nflasha15.bin \
    --id ilce6400-fw200-8260 --label "ILCE-6400 FW 2.00, Sony CE Linux 8.2.6.0 (camera dump)" \
    --body ILCE-6400 --firmware 2.00 --build 8.2.6.0 --target ilce_6400 \
    --keep-im-elf artifacts/private/fw-8260/im.elf
```

`--keep-im-elf` keeps a copy of `im.elf` only. The checks of step 6 need all three files in
a folder: extract them by hand, read-only (paths inside the image drop the `/usr` prefix):

```bash
mkdir -p artifacts/private/fw-8260
debugfs -c -R "dump /bin/im.elf artifacts/private/fw-8260/im.elf" nflasha15.bin
debugfs -c -R "dump /lib/libmpr.so artifacts/private/fw-8260/libmpr.so" nflasha15.bin
debugfs -c -R "dump /lib/libInfraFsys.so artifacts/private/fw-8260/libInfraFsys.so" nflasha15.bin
```

`debugfs` comes with e2fsprogs (`brew install e2fsprogs` on macOS, `sudo apt install
e2fsprogs` on Debian, Ubuntu and WSL). Never mount the image read-write.

**B. From the running camera**, with the native USB debugger already running (ILCE-6400
only; see [NATIVE_USB_DEBUGGER.md](NATIVE_USB_DEBUGGER.md); installing it is a separate step
with its own rules). Its `read` command opens a file read-only on the camera and streams
it; nothing is written there:

```bash
python tools/camera_debugger.py read /usr/bin/im.elf --output artifacts/private/fw-8260/im.elf --limit 1048576
python tools/camera_debugger.py read /usr/lib/libInfraFsys.so --output artifacts/private/fw-8260/libInfraFsys.so --limit 1048576
python tools/camera_debugger.py read /usr/lib/libmpr.so --output artifacts/private/fw-8260/libmpr.so --limit 16000000
python tools/camera_debugger.py read /proc/version
```

A line `[Read limit reached]` means the file was cut: raise `--limit` (`libmpr.so` is about
12 MB). Read each file twice and compare the SHA-256 if the USB link was unstable.
`/proc/version` tells you the build: `Sony CE Linux 8.2.6.0` or `8.2.5.7`. Do not use
`mem`, `exec` or anything that reads `/dev/mem` for this.

**C. From Sony's public updater**, only if your camera runs exactly the updater's build
(compare `/proc/version`): the ILCE-6400 2.00 updater installs `8.2.5.7`, while cameras
that came with or were serviced to `8.2.6.0` show the same 2.00 in the menu. The repository
already holds the `8.2.5.7` profile. `tools/research/extract_reference_firmware.py` unpacks
an updater as data (it never runs it), and `--firmware-dir` accepts the unpacked folder as
it is.

### Step 3: make the camera profile

```bash
python tools/wifisync_hook_profile.py analyze --firmware-dir artifacts/private/fw-8260 \
    --id ilce6400-fw200-8260 --label "ILCE-6400 FW 2.00, Sony CE Linux 8.2.6.0 (camera dump)" \
    --body ILCE-6400 --firmware 2.00 --build 8.2.6.0 --target ilce_6400 \
    --out mods/wifisync/camera_profiles/ilce6400-fw200-8260.json
```

`analyze artifacts/private/fw-8260/im.elf --libs artifacts/private/fw-8260 ...` and
`analyze --from-dump nflasha15.bin ...` do the same. A camera profile needs both
libraries.

- `--id` becomes the file name: body, firmware and build; letters, digits, `.`, `_`, `-`;
  23 characters at most.
- `--label` is body, firmware and build in words (120 characters at most).
- `--body` (also accepted as `--model`), `--firmware` (the menu version), `--build` (Sony CE
  Linux, from `/proc/version`) and `--target` (lowercase letters, digits and `_`) go to the
  profile's `identity` and are what `/status` reports (`model` is the body), up to 11, 7, 7
  and 15 characters; all four are required. They choose nothing at
  build time (there is one package). The profile also records `identity.system_version`,
  the first line of `version.txt` (or `--system-version`): the mod uses the profile only on
  the body its digits before `_` name, so two bodies with the same libraries (the ILCE-6100
  and ILCE-6400 `8.2.6.0`) need two profiles. For a covered body keep the existing names: target
  `ilce_6400` for `8.2.6.0`, `ilce_6400_8257` for `8.2.5.7`.

The tool prints a report and the method it used, and writes the JSON (without `--out` it
prints it). It refuses (prints `NO PROFILE:` and why, exit code 1) when a library is missing
or unreadable, when `ConPutWriteStill` or one of the six Fsys entry points is not found
(not exported, and its pattern matches no place or several: the tool never picks one), or
when an option is out of bounds. Do not work around a refusal: open an issue with the
report.

The `im.elf` part does not stop the profile. When the analysis of the suspend writer fails,
the profile is written with `"suspend_hook": null` and the report has a `NOTE: no
suspend-hook section: <why>` line: for example when a second function also uses
`/sys/power/state`, when `im.elf` imports `errno`, when the GOT is read-only, or when the
writer is not in `im.elf` at all (next section). Such a build runs without the suspend hook
unless another profile's section fits its `im.elf`. Explain the note in the pull request.

**On `8.2.6.0`.** The committed `ilce6400-fw200-8260.json` was made with this command
from a read-only `8.2.6.0` dump (system version `38111_06.2021081003`). Every library
value in it (sizes and FNV-1a, the capture site and its literal word, the six Fsys entries,
the `camera_id`) equals the one the former single-build `8.2.6.0` package pinned from the
libraries captured from the maintainer's camera (`artifacts/dumps/a6400-live-lib/`, see
[E0698](evidence/0698-wifisync-camera-side-mod.md) and
[E0757](evidence/0757-opengate-a1-captured-libmpr-hooks-and-fast-loop-kit.md)), and the
unit tests of step 6 check them. If your `8.2.6.0` files give another `size`,
`fnv1a32_first_4096`, `value`, `len`, `fnv1a32` or `literal_word`, they are not that build:
keep the committed file and report it.

**Review the report** before going on. On the `8.2.5.7` files it reads (SHA-256 shortened,
other lines left out where `...` stands):

```text
libmpr.so: 12740352 bytes, SHA-256 40a86215a4a03d30..., FNV-1a 4096 0x7a4ed0d1
libInfraFsys.so: 411548 bytes, SHA-256 75f24fd03f4a1875..., FNV-1a 4096 0x61e41f02
ConPutWriteStill 0x008791a4 (exported name), 12 bytes FNV-1a 0x955cb16f, literal word 0x00b2d17c
Fsys_Open       0x0001bf84 (exported name), 6 bytes FNV-1a 0x7a7ee8e5
Fsys_Read       0x00018588 (exported name), 6 bytes FNV-1a 0x99be8b36
Fsys_Close      0x00018388 (exported name), 8 bytes FNV-1a 0xc97c947e
Fsys_Stat       0x0001a544 (exported name), 6 bytes FNV-1a 0x536e3b2c
Fsys_FindFirst  0x00019478 (exported name), 6 bytes FNV-1a 0xebef8ecc
Fsys_FindNext   0x00019634 (exported name), 6 bytes FNV-1a 0x3713bc6a
...
'power/state' occurs 1 time(s); NUL-terminated '/sys/power/state' in a loaded segment: 0x0000bf5e
search: 20396 loaded bytes for words, 6196 Thumb and 3097 ARM decode offsets, 5 ADD Rd, PC (5 resolved to other addresses, 0 unresolved and unable to reach the string)
references: 1 load(s) and 1 literal word(s), all inside one function 0x000093d8..0x00009434 (bounds from .ARM.exidx)
suspend function 0x000093d8: loads 0x0000bf5e into r0 at 0x000093e2, calls open@plt at 0x000093e4; PLT calls close, open, write; internal calls 0x0000a9ac, 0x0000a9e8
strings passed to write: warm, mem
open@plt 0x00008e6c (12 bytes) jumps through GOT 0x00014c20 = .rel.plt R_ARM_JUMP_SLOT 'open'; 4 Thumb call(s) in im.elf go through it
close@plt 0x00009024 (12 bytes) jumps through GOT 0x00014cac = .rel.plt R_ARM_JUMP_SLOT 'close'; 4 Thumb call(s) in im.elf go through it
no __errno_location or errno import: the hooks' raw open/close cannot mislead errno readers
call at 0x00009c60 in function 0x00009a5c: after the compare with upm message 0x0092014f loaded at 0x00009c48
...
expected /log line at ON with this profile: hook_profile 2254907883
```

Check that on yours:

- `ConPutWriteStill` and the six Fsys entries were found by `(exported name)`. A `masked
  pattern` result comes with a `REVIEW:` line: confirm it by disassembly;
- no `REVIEW:` line is left unexplained. `does not start with the 12 bytes the trampoline
  replays` and `is not 4-byte aligned` mean the generator of step 4 will refuse the profile;
  `exported, but its first bytes differ from the ones the mod checks` on an Fsys entry needs
  a person to read its code (Part 2, [What stays manual](#what-stays-manual));
- in the `im.elf` part: the string occurs once, or every other occurrence is listed and
  unreferenced; all references sit in one function, and `PLT calls` are `close, open,
  write`; the strings passed to `write` are `warm` and `mem`; there is exactly one call,
  after the compare with upm message `0x0092014f`;
- no line starts with `WARNING`. A warning does not block the profile but must be explained
  in the pull request;
- a `NOTE:` line, if any, says why there is no suspend-hook section.

The JSON holds sizes, offsets, FNV-1a hashes, the raw literal word, the SHA-256 and size of
your files, and the evidence above. It holds no code bytes; check with `git diff` before
committing.

### When the writer is not found

`no '/sys/power/state' string ...` or `... no instruction loads '/sys/power/state' ...`
(after `NOTE: no suspend-hook section:` from `analyze`, after `NO PROFILE:` from `check`)
means this `im.elf` does not write the file the way the hook expects. On that build another
program or a library may write it, or `im.elf` reaches it in a way the GOT hook cannot
follow (the hook only sees `im.elf`'s own calls to `open` and `close`). That is not a
profile problem and no option of the tool changes it. The camera profile is still made,
with `"suspend_hook": null`: its library part is what lets WiFiSync start on that build.
Then:

- the suspend hook cannot be used on that build unless another profile's section fits its
  `im.elf`: WiFiSync runs there without it (`suspend_hook_unavailable`), so turn it OFF
  before the camera sleeps;
- to find out who writes the file, search the extracted root and `/usr` trees read-only,
  for example `grep -rl --binary-files=binary "/sys/power/state" path/to/usr path/to/root`,
  and note the programs and libraries listed;
- report it (issue or pull request) with the tool's output and that list. Hooking another
  program is new work, a different interposition, not a profile.

### Step 4: add the profile to the mod

```bash
python -m tools.research.wifisync_camera_header           # rewrites mods/wifisync/wifisync_camera_profiles.h
python -m tools.research.wifisync_camera_header --check   # exit 0: "camera profiles ok: N profile(s), header up to date"
python tools/wifisync_hook_profile.py verify mods/wifisync/camera_profiles/ilce6400-fw200-8260.json \
    --firmware-dir artifacts/private/fw-8260
```

The header holds every profile as one table, in file name order, and one capture
trampoline per profile for `wifisync_hook.S`. `verify` recomputes every value from your
files (library size, SHA-256 and FNV-1a, the capture site, the six Fsys entries, the
`camera_id`, and with the `im.elf` every range and GOT word of the suspend-hook section plus
a fresh analysis), prints `PASS` or `FAIL` for each check, then `N/N checks pass for <id> on
<folder>`, and exits with 1 on any difference.

`git status` should show two changes only: your JSON and the regenerated header.

The generator refuses a profile (exit code 1, `camera profiles: <file>: <why>`) with, among
other reasons:

- a long hex run outside its SHA-256 fields (a profile carries no firmware bytes);
- an id that is not its file name or is longer than 23 characters, a label longer than 120
  characters, or `identity` names longer than the lengths of step 3;
- a capture site that is not 12 bytes at a 4-byte aligned offset hashing as the 12 bytes
  `wifisync_hook.S` replays (another start needs its own trampoline: Part 2);
- a code range past the end of its library; a suspend-hook section whose `log_id` is not
  the first 4 bytes of its `im.elf` SHA-256, whose path range is not 17 bytes, or whose two
  GOT words are the same;
- a trampoline word (the `libmpr.so` base of
  `tools/native_camera/mlv2/reference_layout_ilce6400.txt`, plus the capture offset, plus
  `0x0C` with the Thumb bit set for the resume word, plus `0x10C` for the address of the
  literal word) outside `libmpr.so` in that layout, a literal word past the end of the
  library, or any table word, strings included, that falls inside a library of that layout:
  `pack_mod_v2` would relocate it;
- the same libraries as another profile (size and FNV-1a of both): the first would always
  win. Add your build to that profile's `also_seen_on` list instead. If that profile's
  section does not fit your `im.elf`, open an issue with the output of `check`.

### Step 5: build the package

With Docker (Linux, macOS, or Windows with Docker Desktop), from the repository root. The
image (ARM cross-compiler, Python, Unicorn, Capstone):

```bash
docker build -t wifisync-build:24.04 - <<'EOF'
FROM ubuntu:24.04
RUN apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      gcc-arm-linux-gnueabi binutils-arm-linux-gnueabi python3 python3-pip ca-certificates \
 && pip3 install --break-system-packages -q unicorn==2.1.4 pyelftools capstone==5.0.7 \
 && rm -rf /var/lib/apt/lists/*
EOF
```

Build:

```bash
docker run --rm -v "$PWD":/repo -w /repo wifisync-build:24.04 \
    bash mods/wifisync/build_wsl.sh artifacts/tests/wifisync-build
```

One package holds every profile, so there is no target to choose (`--target ilce_6400`,
`ilce_6400_8257` and `ilce_6400a` are still accepted and build the same file). The build
runs the generator's `--check`, and stops on a package that has a hook record or relocated
words other than the two `libmpr.so` words of each profile's trampoline; it prints
`profiles=N reloc_words=2N (libmpr.so: a literal address and a resume word each)`. The output is
`artifacts/tests/wifisync-build/WiFiSync.mod` and its `.sha256`. Build twice: the two
SHA-256 must be equal. On Windows with WSL, `wsl.exe --exec bash mods/wifisync/build_wsl.sh
artifacts/tests/wifisync-build` does the same ([README, Build](../mods/wifisync/README.md#build)).

### Step 6: run the checks

The Unicorn suite runs the mod's own compiled code on your files (the folder is mounted
read-only and never leaves your computer):

```bash
docker run --rm -v "$PWD":/repo -v "$PWD/artifacts/private":/private:ro -w /repo wifisync-build:24.04 bash -c '
  bash mods/wifisync/build_checks_arm_wsl.sh artifacts/tests/wifisync-unicorn >/dev/null &&
  python3 mods/wifisync/test_wifisync_unicorn.py artifacts/tests/wifisync-build --no-build \
      --firmware-dir /private/fw-8260 --allow-skip'
```

`--firmware-dir` can be repeated, or the folders listed in `WIFISYNC_FIRMWARE_DIRS`
(separated by `:` on Linux and macOS, `;` on Windows); `--im-elf PATH` adds a lone
`im.elf`. Files are matched to profiles by their SHA-256, so folder names do not matter.
For each profile whose files are found, the suite recomputes the profile with the tool and
runs the mod's `camera_profile_pick()`, `camera_code_check()` and `hook_ranges_match()` in
Unicorn on those files, mapped as data. For your profile it must print `PASS
profile_<id>:...` lines, among them `mod_picks_it_from_its_libraries`,
`mod_accepts_its_code`, `mod_accepts_its_own_jump`,
`mod_refuses_a_changed_byte_in_each_fsys_entry`, `literal_is_the_file_word` and
`trampoline_arrives_as_the_original_code` (the start of your `ConPutWriteStill` run as it is
and through the jump and trampoline: same registers and stack at `+0x0E`); with a
suspend-hook section also `PASS profile_<id>_suspend:mod_accepts_it` and
`mod_refuses_a_changed_byte_in_each_range`; and end with `failures=0`.

A profile whose files are not given is a `SKIP profile_<id>`, which fails the run without
`--allow-skip` (the `8.2.5.7` profile's files are found without an option when the public
updater is unpacked at `firmware/extracted_a6400`). A profile that records no file hashes
(none at this revision) is only a `NOTE`. An `im.elf` that no profile records reports
`NOTE im_elf_<sha>: ... the mod would use the section of <id>` when another section fits
(step 1), or `SKIP im_elf_<sha>:mod_selects_a_section` when none does.

Then the tool and generator tests and the repository guardrails (standard library only):

```bash
WIFISYNC_FIRMWARE_DIRS=artifacts/private/fw-8260 python -m unittest tests.test_wifisync_hook_profile
python -m tools.research.ci_check
```

The unit tests check the committed profiles (the pinned `8.2.5.7` and `8.2.6.0` values, the
ILCE-6400A ones), the generator, and the tool on small synthetic ELF images. From the
folders in `WIFISYNC_FIRMWARE_DIRS` they use those whose `libmpr.so` is the one of the
`8.2.5.7`, `8.2.6.0` or ILCE-6400A profile, and run `analyze`, `verify` and `check` there; a profile of
your own is checked against its files by `verify` (step 4) and the Unicorn suite.

The host suites in the [README](../mods/wifisync/README.md#tests-and-receipts) need Linux
and `gcc` (WSL, or any Linux container with `gcc` and `python3`); a profile changes nothing
they test, so run them if you also changed code.

### Step 7: supervised first camera test

1. Install `WiFiSync.mod`, `wifisync.cfg` and Mod Loader v2 as in the
   [README](../mods/wifisync/README.md#install-ram-only). Battery above 50%. Set the camera's
   power-save time to 1 minute so the test sleep comes quickly; nothing else should be
   plugged in except what you use to read the log.
2. Switch WiFiSync ON. In `/tmp_bt/mods/wifisync.log` (or `http://192.168.122.1:8765/log`
   from the phone) expect, in this order: `camera_profile <n>` (your profile's
   `camera_id` in decimal, as `check` printed it: `2797975078` for `ilce6400-fw200-8260`),
   `capture_hook 1`, `hook_profile <n>` (the number `check` or `analyze` printed),
   `suspend_hook 1`, `mod_active 0`. `/status` shows `"camera_profile":"<id>"` and
   `"suspend_hook":1`.
3. Leave the camera alone until it sleeps. Wake it with a half-press of the shutter.
4. Read the log (the file keeps everything; `/log` only the last 32 lines). Expected, in
   this order:

   ```text
   presuspend 1
   presuspend_rc 0
   wake 1
   ap_rc 0
   ap_recover 0
   ```

   and the phone reaches `http://192.168.122.1:8765/status` again.
5. Switch WiFiSync OFF before powering the camera off. Expect `capture_hook_removed 0` then
   `mod_off 0`.

Warning signs: stop, switch OFF and restart the camera, then report the log:

- `camera_profile_none` and `on_refused_profile` at ON: no profile has these libraries
  (back to step 1); `fsys_prologue_refused` or `mpr_hook_refused`, then `on_refused_fsys`:
  the Fsys entries or the capture site are not what the profile says;
  `capture_hook_refused`, then `on_refused_capture_hook`: the capture jump was not written
  or did not read back;
- `suspend_hook_unavailable` at ON (`"suspend_hook":0` in `/status`): no section fits this
  `im.elf` (back to step 1); `on_refused_hook` or `suspend_hook_refused`: the GOT words were
  not as expected;
- `presuspend_rc` other than 0 (122 the Wi-Fi chip was already dead, 123 an older
  `ap.sh` call was still alive, 124 the call timed out), `presuspend_busy`;
- `wake 2`, `chip_dead`, `restart_camera`, `restart_needed 1` in `/status`,
  `kmsg_sdio_fail`;
- `ap_recover` other than 0 (the AP did not come back);
- `capture_hook_lost` or `capture_hook_restore_failed` at OFF;
- the log ends at `presuspend` and the camera restarted or froze: the case the hook exists
  to prevent. Report it before trying again.

Read the log file over USB with the native debugger (`camera_debugger.py read
/tmp_bt/mods/wifisync.log`) or over Wi-Fi with `/log`.

### Step 8: open a pull request

Commit only `mods/wifisync/camera_profiles/<id>.json` and the regenerated
`mods/wifisync/wifisync_camera_profiles.h`. In the description, paste the tool's report (it
has addresses and hashes only), the commands of steps 4 to 6 with their last lines, and the
log lines of step 7. Never attach `im.elf`, a dump or a library. The project's other rules
are in [CONTRIBUTING.MD](../CONTRIBUTING.MD).

## Part 2: porting WiFiSync to a new body

A new body (first case: ILCE-6400A 1.01, Sony CE Linux `8.2.7.6` per
[mods/ilce_6400a](../mods/ilce_6400a/README.md)) gets a camera profile the same way as a
new build (Part 1, steps 2 to 8), with its own `--body`, `--firmware`, `--build` and
`--target`. A profile covers the values that differ between the builds seen so far; what it
does not cover is listed below and stays manual. The
[last section](#ilce-6400a-101-the-committed-profile) describes the committed ILCE-6400A
1.01 profile, as an example to compare yours with.

The tool runs on your computer, on files you already have; nothing is searched for on the
camera. It finds each piece in this order and says how it found it:

1. by its **exported name** (`.dynsym`), then checks that its first bytes are the ones the
   mod expects (the 12 bytes the trampolines replay; for Fsys, the identity bytes the mod
   compared before camera profiles);
2. if the name is not exported, by **those bytes**, with the byte that holds a PC-relative
   offset masked (byte 10 of `ConPutWriteStill`): only a single match counts, and it is
   flagged for review;
3. in `im.elf`, by the **unique string** `/sys/power/state` (Part 1).

Anything doubtful (identity bytes that differ, a pattern that matches several places or
none, a missing program) is printed as a `REVIEW:` line and left for a person to settle. The
tool never picks one candidate among several.

### What a camera profile covers

| Piece | Profile field | How the tool finds it | What the mod does with it at ON |
| --- | --- | --- | --- |
| `libmpr.so` and `libInfraFsys.so`: size, SHA-256, FNV-1a of the first 4096 bytes | `files` | file read | size and FNV-1a choose the profile; with no match, ON is refused |
| `MprMonCtrl::ConPutWriteStill`: offset, FNV-1a of its first 12 bytes, the raw word its `ldr r1, [pc, #0x100]` reads | `sites`, `WiFiSync.CON_PUT` (`value`, `patch`, `literal_word`) | exported name, else masked pattern | checks the 12 bytes, then writes its jump there; the trampoline loads the word at `+0x10C` of the running library in place of that `ldr` (`literal_word` is for the offline checks) |
| Six Fsys entry points (`Open`, `Read`, `Close`, `Stat`, `FindFirst`, `FindNext`): offset, length and FNV-1a of the bytes checked | `sites`, `WiFiSync.FSYS_OPEN` ... `WiFiSync.FSYS_FINDNEXT` (`value`, `identity`) | exported name, else identity bytes as a pattern | hashes each entry before any call |
| Suspend hook: function, path, PLT stubs, GOT words | `suspend_hook`, or `null` | Part 1 | hashes the four ranges, then redirects the two GOT words |
| `camera_id` in `/status` | `camera_id` | `0xA6400000` OR the low 24 bits of `libInfraFsys.so`'s FNV-1a, as before camera profiles | reports it (`/status` in hex, the log in decimal) |
| `target`, `model` (the body), `firmware`, `build` in `/status` | `identity` (`body`, `firmware`, `build`, `target`) | the options of `analyze` | reports them |
| The body: `/version.txt`, digits before `_` | `identity.system_version` | `version.txt` of the root file system | reads `/version.txt` at ON; a profile is used only on its body |

The log lines of each check are in [README, Camera profiles](../mods/wifisync/README.md#camera-profiles).

### One package for every body

Before camera profiles, each build had its own package with a hook record: Mod Loader v2
wrote the 12-byte jump at one address before ON. A package for several builds cannot name
one address, so it has no hook record. At ON the mod writes the same 12-byte jump itself at
the chosen profile's `ConPutWriteStill` (page made RWX, every CPU's cache flushed, read
back), and OFF writes the original bytes back, only over its own jump.

The profile table holds no word that looks like a library address (hashes and the
`camera_id` are stored as two 16-bit halves, and the generator checks every word), so the
only words the loader relocates are the two of each profile's trampoline (the address of
`ConPutWriteStill`'s literal word and the resume address), all in
`libmpr.so`. The relocation table (RLC1) names the library, and the loader takes its running
base from `/proc/self/maps` by name. So the same file loads on every body's Mod Loader v2
build. Those words are computed on `tools/native_camera/mlv2/reference_layout_ilce6400.txt`
for every profile: WiFiSync needs no reference layout of the new body.
`libs --layout <layout>` prints the `ConPutWriteStill`, `trampoline literal` and
`trampoline resume` addresses in any layout, for comparison with a `/proc/<pid>/maps` of `im.elf`.

### What stays manual

| Piece | Where in the code | How it is found |
| --- | --- | --- |
| WL_REG_ON GPIO (group 9, bit 18 on the ILCE-6400) | `wifisync_mod.c`, `WLAN_GPIO_GROUP`, `WLAN_GPIO_BIT`, `SONY_GPIO_CMD_SET_MODE`: one value for every body, not in a profile | Backup IDs `0x00F905ED`/`0x00F905EE` (`tools/native_camera/wifi_5ghz_bootstrap.sh`) |
| Wi-Fi modules, firmware, nvram | `wifisync_ap.sh` (`/usr/kmod/*.ko`, `/usr/wlan/bcm/bcm4339.bin`, `/usr/share/network/nvram/high/...`) | files in `/usr`; presence, size and SHA-256: `libs` on an `/usr` tree |
| Programs the AP script runs: `wpa_supplicant`, `wpa_cli` (AP readiness, `ap_completed()`; without it the script falls back to `ap_seen()`), `wl`, `dhcpd` | `wifisync_ap.sh` | presence: `libs` (with `--root` for `/bin` and `/sbin`); a missing one is a `REVIEW:` line, its replacement is manual (in the script, or an SD override `A:/mods/wifisync_ap.sh`), not for `wpa_cli` |
| Driver behaviour: module names in `/proc/modules`, kernel log lines of an SDIO failure | `wifisync_ap.sh`, `ws_kmsg_sdio_fail_ms()` in `wifisync_core.c` | strings of the body's `bcmdhd.ko`, `/proc/modules` on the camera |
| Mod Loader v2 for that body | `tools/native_camera/mlv2/build_wsl.sh --target <body>` ([mods/ilce_6400a](../mods/ilce_6400a/README.md) for the ILCE-6400A) | [E0679](evidence/0679-ilce-6400a-mod-loader-v2-and-mods-port.md) for the ILCE-6400A |
| A `ConPutWriteStill` whose first 12 bytes differ | `wifisync_hook.S` (every trampoline replays `push.w`/`mov`/`add`/`mov`/`ldr`), `ws_con_put_orig` in `wifisync_mod.c` | the tool's `REVIEW:` line; the generator refuses such a profile: a trampoline of its own, written by hand |
| Fsys entries whose first bytes differ | the profile records the hash of whatever bytes are there, and the mod accepts them | the tool's `REVIEW:` line (`exported, but its first bytes differ ...`): read the code before accepting the profile |
| Fsys calling contract (buffer sizes, flags) | `fsys_resolve()`, `wfs_*`, the card listing walk (`Fsys_FindFirst`/`FindNext`) | disassembly of each function ([receipt, section 3](evidence/external-wifisync-retail-200/README.md)) |
| Phase 0 contract pins | `tools/research/wifisync_contracts.py` (`EXPECT`, `LIVE_EXPECT`: the two ILCE-6400 builds only) | as above |

Syscall numbers, `/proc/self/maps`, `/tmp_bt/...` and the TCP port are not build-specific
on the bodies seen so far (same ARM EABI); check `/proc/version` anyway, since a new kernel
version is exactly where such assumptions break.

### Getting the files, read-only

You need `/usr/bin/im.elf`, `/usr/lib/libmpr.so`, `/usr/lib/libInfraFsys.so`, `/version.txt`,
the Wi-Fi files of the table, and `/proc/version`.

- **From Sony's updater, when it is your camera's build.** For the ILCE-6400A 1.01,
  [E0679](evidence/0679-ilce-6400a-mod-loader-v2-and-mods-port.md) found the user-space
  libraries of a captured 1.01 camera bit-for-bit identical to `Update_ILCE6400AV101.exe`,
  which `tools/research/extract_reference_firmware.py` unpacks as data (it never runs the
  updater). Check before relying on it: E0679's table gives `libmpr.so` as 11,363,404
  bytes, while its own reference layout maps about 12.5 MB of it and the committed 1.01
  profile records 12,666,664 bytes. Compare the size and SHA-256 that `libs` prints for
  your files; as on the ILCE-6400 2.00, two builds may show the same menu version.
- **From a partition dump**: `analyze --from-dump nflasha15.bin` reads the three files
  itself; by hand, `debugfs -c -R "dump /lib/libmpr.so libmpr.so" nflasha15.bin`, and the
  same for the other files (paths inside the image drop the `/usr` prefix).
- **From the running camera**: on the ILCE-6400, `tools/camera_debugger.py read <path>
  --output <file> --limit <bytes>` as in Part 1. On the ILCE-6400A the native debugger is
  **not** qualified ([NATIVE_USB_DEBUGGER.md](NATIVE_USB_DEBUGGER.md), E0506 to E0675):
  file reads from a running 6400A are research-only there, and this guide does not give a
  procedure for them. Do not improvise one, and do not sweep `/dev/mem`.

Then:

```bash
python tools/wifisync_hook_profile.py check --firmware-dir path/to/usr
python tools/wifisync_hook_profile.py libs path/to/usr --root path/to/root
python tools/wifisync_hook_profile.py analyze --firmware-dir path/to/usr \
    --id ID --label "TEXT" --body BODY --firmware VERSION --build BUILD --target NAME \
    --out mods/wifisync/camera_profiles/ID.json
```

`libs` accepts the extracted `/usr` tree, a flat folder with the two libraries, or an
unpacked updater (add `--root path/to/root` to look for the AP programs in `/bin` and
`/sbin` too). It prints a JSON report: for each library its size, SHA-256, FNV-1a of the
first 4096 bytes, and the `sites` a profile would hold (offsets,
how each was found, hashes; never bytes); `profile_match`, the existing profile with these
libraries; with `--layout`, the library bases of that layout and the `ConPutWriteStill`,
`trampoline literal` and `trampoline resume` addresses in it; the Wi-Fi files and AP programs found. Then come the
lines `libraries match the camera profile: <id>` (or `none: a new camera profile is
needed`), `note:` lines (such as `the six Fsys entries are those of <id> shifted by
+0x60`) and `REVIEW:` lines.

For a new body, also write a receipt in `docs/evidence/`, hashes and offsets only. Before
camera profiles, the `8.2.5.7` build was added as a compile-time target in commit
`61801007` with its receipt `b6e9335a`,
[docs/evidence/external-wifisync-retail-200](evidence/external-wifisync-retail-200/README.md),
both merged by pull request #691 (`03364958`); that receipt's *Method* and *Inventory of
build-specific values* remain the template, and [map C24](map/mods.md) is its one-line
summary.

### First camera test on a new body

Same as Part 1, step 7, plus a first ON with the AP alone before any sleep. One blocker on
the ILCE-6400A today: E0679 records that a physical ILCE-6400A needs an active native
debugger session or a service-shell bootstrap to load Mod Loader v2, and neither is
qualified yet. Until that changes, a 6400A port can be built and checked offline and in
QEMU, not run on a camera. The repository boots the ILCE-6400A 1.01 firmware in QEMU
([mods/ilce_6400a](../mods/ilce_6400a/README.md#run-in-qemu-ilce-6400a-101)); an ON/OFF
there exercises Mod Loader v2, the hooks and the Fsys calls, not the Wi-Fi chip.

### ILCE-6400A 1.01: the committed profile

`analyze` made `mods/wifisync/camera_profiles/ilce6400a-fw101-8276.json` from one
ILCE-6400A 1.01 file set (Sony CE Linux `8.2.7.6`: `im.elf`, `libmpr.so`,
`libInfraFsys.so`), read offline. Compare with what the tool prints for your own files
before relying on it; the files themselves are not in the repository.

| Piece | ILCE-6400 2.00 (`8.2.5.7`, `ilce6400-fw200-8257`) | ILCE-6400A 1.01 (`ilce6400a-fw101-8276`) |
| --- | --- | --- |
| `libmpr.so` size, FNV of 4096 bytes | 12,740,352, `0x7A4ED0D1` | 12,666,664, `0xB8343B5E` |
| `libInfraFsys.so` size, FNV | 411,548, `0x61E41F02` | 411,536, `0x70BB59F6` |
| `camera_id` (log `camera_profile`) | `0xA6E41F02` (2799968002) | `0xA6FB59F6` (2801490422) |
| `ConPutWriteStill` | exported, `+0x008791A4`; literal word `0x00B2D17C` | exported, `+0x00869F18`; the same 12 bytes (FNV-1a `0x955CB16F`); literal word `0x00B1B8CC` |
| Six Fsys entries | exported, `+0x0001BF84` (Open) ... | exported, each `+0x60` from the ILCE-6400 offsets (`+0x0001BFE4` for Open); same lengths and FNV-1a |
| Trampoline literal address and resume word (`reference_layout_ilce6400.txt`) | `0x079BD2B0`, `0x079BD1B1` | `0x079AE024`, `0x079ADF25` |
| Suspend writer in `im.elf` | `0x93D8` (`0x5C` bytes), path `0xBF5E` | `0x9548` (`0x5C` bytes), path `0xC22E`; one caller, after the upm `0x0092014F` compare |
| `open@plt` / GOT, `close@plt` / GOT | `0x8E6C` / `0x14C20`, `0x9024` / `0x14CAC` | `0x912C` / `0x151E8`, `0x90E4` / `0x151D0` |
| `hook_profile` in the log | 2254907883 | 3727082674 |

On those files, `check --firmware-dir` prints `LIBRARIES MATCH ilce6400a-fw101-8276` and
`MATCH ilce6400a-fw101-8276 suspend hook`, and the package built in Part 1, step 5 already
holds this profile. Still unverified on a real ILCE-6400A:

- the WL_REG_ON pin: the mod drives group 9, bit 18 on every body. The 6400A's two
  configuration values (Backup IDs `0x00F905ED` = 9, `0x00F905EE` = 18), read in a separate
  study, are the ILCE-6400's, so no per-body value is needed; WiFiSync has not driven the
  pin on a real 6400A yet;
- `wpa_cli`: that build's root and `/usr` trees have no `wpa_cli` (`libs` reports it when
  given both trees, with `--root`), so `ap.sh` checks the AP with its fallback
  (`ap_seen()`: `wpa.log` and `wlan0`'s operstate, `no_wpa_cli` lines in `ap.log`), not
  yet seen on a camera;
- Mod Loader v2 has never run on a physical ILCE-6400A (previous section);
- a call through the trampoline: none was seen in the emulator (it delivered no still
  capture). Offline, the start of this `libmpr.so`'s `ConPutWriteStill` reaches `+0x0E` with
  the same registers and stack through the jump and trampoline as on its own (Unicorn,
  `trampoline_arrives_as_the_original_code`), the literal word included: in this file it
  carries `R_ARM_RELATIVE` and the trampoline reads it from the running library
  ([README, Camera profiles](../mods/wifisync/README.md#camera-profiles)).

### More bodies from camera dumps

Four more bodies were read offline from owners' dumps: their `/usr` and root partitions,
in a container without network, never executed; from the settings partition, only the two
Wi-Fi power-pin units. Nothing below has run on one of these cameras or in an emulator.

| | ILCE-6100 | ILCE-7RM3A | ILCE-7C 2.00 | ZV-E10 2.02 |
| --- | --- | --- | --- | --- |
| Root `version.txt` | `38115_03.2021040601` | `37161_01.2021032401` | `39119_05.2021111501` | `30110_05.2025031501` |
| Sony CE Linux | `8.2.6.0` | `8.2.6.0` | `8.2.6.0` | `8.2.7.6` |
| `libInfraFsys.so` | the `8.2.6.0` file (same SHA-256) | the `8.2.6.0` file | 427,984 bytes, a newer generation | 428,492 bytes, the 7C's code |
| `libmpr.so` | its own file (`2a6ed00d...`), but the `8.2.6.0` size, FNV-1a of 4096 bytes and `ConPutWriteStill` (`+0x00869D24`, literal word `0x00B1B624`) | its own file; `ConPutWriteStill` `+0x0084AA04` | `+0x0089D4B4` | `+0x0089D740` |
| `ConPutWriteStill` first 12 bytes | the replayed ones | the replayed ones | the replayed ones | the replayed ones |
| `im.elf` | the `8.2.6.0` file | the `8.2.6.0` file | its own; one writer at `0x94CC` | its own; one writer at `0x9548` |
| `libWlanResource.so`, the six modules, `wpa_supplicant`, `wpa_cli`, `wl`, `dhcpd`, BusyBox, the 30 nvram files | the `8.2.6.0` files | the `8.2.6.0` files, but `compat`, `cfg80211`, `mmc_core` and `bcmdhd.ko` rebuilt (same vermagic; `mmc_core` differs only in its build ID) | new; no `wpa_cli` | new; no `wpa_cli`, no `iw` |
| WL_REG_ON, Backup `0x00F905ED` / `0x00F905EE` | 9 / 18 (`Backup.bin` and `.bak`) | 9 / 18 (`Backup.bin` and `.bak`) | no settings partition in the dump | settings removed from the image |
| Profile | `ilce6100-fwunk-8260` | `ilce7rm3a-fwunk-8260` | not added: see below | not added: see below |

**ILCE-7RM3A and ILCE-6100.** `analyze` made `ilce7rm3a-fwunk-8260.json` and
`ilce6100-fwunk-8260.json` (the tool reads `root/version.txt` beside the `/usr` tree); `verify`
passes on each dump's files, and the Unicorn suite passes every `profile_<id>` check on them,
`mod_picks_it_from_its_libraries_and_body` included. The menu version is not in the files
read (`firmware` is `unknown`). Both have the `8.2.6.0` suspend-hook section (same `im.elf`).
Their `camera_id`s are `0xA6442AD5` (ILCE-6100) and `0xA6E7A869` (ILCE-7RM3A): on any body but
the ILCE-6400 the tool mixes the body code in, where `libInfraFsys.so` alone would give both
the ILCE-6400 `8.2.6.0`'s `0xA6C5B626`. In both `libmpr.so` files `ConPutWriteStill` has one
direct caller (`+0x52B152`, `+0x51BCDC`) that ignores `r0` and keeps only callee-saved
registers, and no other library or program in `/usr/lib` or `/usr/bin` names the symbol, so
the capture hook's `bx lr` stub is as harmless there as on the three other builds. The ILCE-6100's `libmpr.so` differs from the ILCE-6400 `8.2.6.0` one
but has its size, first 4096 bytes and `ConPutWriteStill`: only the body code (`38115`
against `38111`) tells the two profiles apart, and the suite checks that the `8.2.6.0`
libraries pick the ILCE-6100 profile on body `38115` and the ILCE-6400 one on `38111`
(`firmware_<version>:not_taken_for_<id>`).

**ILCE-7C and ZV-E10: Fsys entries not accepted.** `analyze` flags `Fsys_Open`, `Fsys_Close`
and `Fsys_FindNext` (first bytes differ). The rule is to accept new identity bytes only
when the function is the 6400's with nothing but addresses, register allocation or
scheduling changed. The 7C and ZV-E10 functions are the same code as each other (literal
pools aside), but against ILCE-6400 `8.2.6.0`:

- `Fsys_FindNext`: the same instruction sequence. The first instruction loads a literal
  4 bytes further (`ldr r1, [pc, #332]` becomes `#336`: the identity bytes), and the
  offsets inside Sony's per-drive structure moved (`+0x954` to `+0xE1C` for the device
  mutex, `+0x1340`+`0x1C` to `+0x5700`+`0xE4`, `+0x920` to `+0xDE8`, `+0x1440`+`0x18` to
  `+0x5800`+`0xE0`). Equivalent.
- `Fsys_Read` (identity bytes unchanged): the same sequence with the same structure offsets
  moved, and one table index computed differently.
- `Fsys_Open`: 2,192 bytes on the 6400, 256 on the 7C. The 7C function keeps the argument
  checks and the error codes (`0x80000030` null path or handle, `0x80000010` not
  initialised), then calls an unexported helper (`+0x1C988`, 1,848 bytes, also called from
  two other functions). Wrapper and helper make the same named calls as the 6400 function
  (one more `fsysDepLog_FuncOut_FsysOpen`), but after normalising addresses and registers
  only 116 of the 6400's 761 lines line up. Not equivalent under the rule.
- `Fsys_Close`: 512 bytes on the 6400, 200 on the 7C, the body moved into an unexported
  helper (`+0x175AC`). Not equivalent under the rule.
- `Fsys_Stat` (identity bytes unchanged): its stack frame grows from 88 to 1,056 bytes (the
  path work buffer) before `PrFILE_fstat` fills the caller's buffer; whether that buffer
  still holds the size at `+0` and the time at `+0x18`, as `wfs_stat()` reads them, was not
  checked. `Fsys_FindFirst` (444 to 492 bytes) was not compared in detail.
- The library gains an asynchronous write queue, `Fsys_WriteFile`, `Fsys_FTruncate` and a
  UTF-8 code page in place of the ASCII one.

So no 7C or ZV-E10 profile is in the package: on those bodies the mod refuses ON
(`camera_profile_none`), as `check` predicts. What would settle it: compare the two helpers
with the 6400 function bodies, and the buffers `PrFILE_fstat`, `PrFILE_fsfirst` and
`PrFILE_fsnext` fill with what the mod reads (size at `+0` and time at `+0x18` of the
32-byte stat buffer; the name pointer at `+0` of the 2,112-byte find buffer).

**Radio file.** Sony's `libWlanResource.so` builds the `bcmdhd` arguments from templates
([E0407](evidence/0407-bcm4339-insmod-args-and-zve10-diff.md)); the index comes from Backup
`0xA50006` and was not read.

- ILCE-6100 and ILCE-7RM3A: the default `high/bcm4339_H_14.txt` is there with the ILCE-6400's
  SHA-256 (`ccode=XR`, `regrev=88`). Nothing to change.
- ILCE-7C and ZV-E10: there is no `high/` folder. The templates use
  `2_4GHz_high_5GHz_high/bcm4339_H_H_%02d.txt`, `2_4GHz_low_5GHz_high/bcm4339_L_H_%02d.txt`
  and `2_4GHz_low_5GHz_low/bcm4339_L_L_%02d.txt` (27 files each, plus a `rank*.txt` the
  templates never name). The file with the 6400 file's `ccode=XR` and `regrev=88`, at the
  same index, is `2_4GHz_high_5GHz_high/bcm4339_H_H_14.txt` on both. Every profile now
  names its radio file (`radio.nvram`, default `high/bcm4339_H_14.txt`), and the mod passes
  it to `ap.sh` as `nvram=` unless `wifisync.cfg` sets one
  ([README, Camera profiles](../mods/wifisync/README.md#camera-profiles)); a 7C or ZV-E10
  profile would carry `2_4GHz_high_5GHz_high/bcm4339_H_H_14.txt`. On a camera,
  `cat /sys/module/bcmdhd/parameters/nvram_path` while Sony's own Wi-Fi is on shows the
  file Sony chose.
- Seen on the way, fixed since: `write_effective_cfg()` wrote `ssid`, `psk`, `channel`,
  `width` and `standby` only, so `nvram=`, `country=` and `allow_2g=` in
  `A:/mods/wifisync.cfg` never reached `ap.sh`. It now passes them on, in a safe shape only.

**AP programs.** No body has `tee` or `printf`; all have `usleep`, `insmod`, `rmmod` and
`ifconfig` as BusyBox applets. BusyBox is 1.29.3 (the ILCE-6400 binary) on the ILCE-6100 and
ILCE-7RM3A, 1.29.3 rebuilt in 2021 on the ILCE-7C, 1.34.1 (the ILCE-6400A binary) on the
ZV-E10. Every Wi-Fi module has the vermagic `3.0.27_nl-rt106+ SMP preempt mod_unload ARMv7`.

**WL_REG_ON.** The ILCE-6100 and ILCE-7RM3A `libWlanResource.so` is the ILCE-6400 `8.2.6.0`
file. `initializePort_bcm4339` on the ILCE-7C is the 6400's but for its trace line number,
and on the ZV-E10 the 6400A's; all read Backup `0x00F905ED`/`0x00F905EE` and call ioctl
`0xC0104702`, as the mod does with its fixed group 9, bit 18.

**Emulators.** None was tried. `emulators/qemu-a6400` defines a `sony-a6100` machine, never
booted with real ILCE-6100 firmware; booting this dump there and building Mod Loader v2 for
it is a task of its own. There is no ILCE-7RM3A machine, and Mod Loader v2 has no ILCE-7RM3A
target yet, so WiFiSync cannot be loaded on that body today. `emulators/qemu-a7c` needs the settings partition, which the
ILCE-7C dump does not have, and no 7C profile is in the package.
