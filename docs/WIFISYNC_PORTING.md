# Porting WiFiSync to another firmware build or body

This guide is for someone who owns a camera that WiFiSync does not cover yet and wants
to make it work there without sending anyone their firmware. It has two parts:

- [Part 1](#part-1-the-suspend-hook-on-another-ilce-6400-build): another firmware
  build of a body WiFiSync already supports (first case: ILCE-6400 2.00 build `8.2.6.0`).
  Only the suspend hook in `im.elf` has to be checked, and a tool does most of it.
- [Part 2](#part-2-porting-wifisync-to-a-new-body): a new body (first case:
  ILCE-6400A 1.01). Every build-specific piece has to be found; the same tool automates
  part of it.

WiFiSync itself is described in [mods/wifisync/README.md](../mods/wifisync/README.md).

## Ground rules

- **No firmware bytes in the repository.** Your `im.elf`, libraries and dumps stay on your
  computer. The repository already ignores them (`*.elf`, `*.so`, `*.bin`, `/firmware`,
  `/dumps`, `/artifacts`); keep them under `artifacts/private/` or outside the clone. What
  you publish is a *hook profile*: addresses, lengths and hashes, never bytes. The header
  generator refuses a profile that carries a long hex string.
- **Read-only on the camera.** The only write is the usual RAM-only install of
  `WiFiSync.mod` through Mod Loader v2. Reading files is fine; reading `/dev/mem` in large
  blocks, `camera_debugger mem` over large ranges, `telnetd`, remounts and flash writes are
  not.
- **First camera test supervised**, with someone watching the camera (Part 1, step 7).

## Part 1: the suspend hook on another ILCE-6400 build

### What the suspend hook needs

When the camera goes to sleep, Sony's `im.elf` writes `mem` or `warm` to
`/sys/power/state`. If WiFiSync's Wi-Fi driver is still loaded then, the camera crashes on
the next suspend. So at ON, WiFiSync redirects two of `im.elf`'s GOT words (its `open` and
`close`) to its own functions, and stops the Wi-Fi when `im.elf` opens that file.

That is only safe if the running `im.elf` is the one the mod expects. A *hook profile*
(`mods/wifisync/hook_profiles/<id>.json`) says where four pieces sit and what they hash to:
the function that writes `/sys/power/state`, its path string, and the `open@plt` and
`close@plt` stubs it calls; plus the two GOT words. At ON the mod uses the first profile
whose four ranges hash the same in the running `im.elf` (and reads nothing that
`/proc/self/maps` does not show as mapped). If none does, there is no hook.

### Step 1: try it as is

Your build may already be covered. Between `8.2.5.7` and `8.2.6.0`, for example, the
WiFiSync hook site in `libmpr.so` has the same 12 original bytes (at another offset) and
the six Fsys entry points have the same offsets and identity bytes
([map, C24](map/mods.md)), so the `im.elf` code may well be unchanged too. Two ways to find
out, both without writing anything:

**Offline, with your `im.elf`** (step 2 says how to get it):

```bash
python tools/wifisync_hook_profile.py check path/to/im.elf
# or straight from a read-only partition dump:
python tools/wifisync_hook_profile.py check --from-dump path/to/nflasha15.bin
```

It hashes every range of every existing profile at that profile's addresses in your file,
checks the two GOT words against your file's relocations, and runs the full analysis of
step 3 on your file to confirm it finds the same thing:

```text
MATCH ilce6400-fw200-8257
The analysis of this file agrees: one function writes /sys/power/state, through these PLT stubs and GOT words.
The mod would use ilce6400-fw200-8257 on this im.elf: expect 'hook_profile 2254907883' then 'suspend_hook 1' in its log at ON. Nothing to port for the suspend hook.
```

Exit code 0 means nothing to port for the hook: build the package for your target (step 5),
run the checks (step 6) and do the supervised test (step 7). Please still report the
result (step 8): a match on a new build is worth recording in the profile's `also_seen_on`.

**On the camera**, if you already run WiFiSync: switch it ON and read `/status`
(`"suspend_hook":1` and `"suspend_protection":"hook"` = protected) or the log
(`hook_profile <n>`, then `suspend_hook 1`). When no profile matches, WiFiSync still starts,
without the hook: `suspend_hook_unavailable` in `/tmp_bt/mods/wifisync.log`,
`"suspend_hook":0` and `"suspend_protection":"unavailable for this firmware build"` in
`/status`. Then turn WiFiSync OFF before the camera sleeps, and after a sleep with WiFiSync
ON restart the camera instead of pressing OFF (what that mode covers and what it does not:
[README, Without the suspend hook](../mods/wifisync/README.md#without-the-suspend-hook)).

When no profile matches, `check` also runs the analysis of step 3 on your file and says
either where the suspend writer is (make a profile: steps 3 and 4) or why there is none
(`NO PROFILE:`, see [When the writer is not found](#when-the-writer-is-not-found)). It ends
with exit code 1 in both cases, and 2 when the file is not an ARM ELF32 executable.

If neither way shows a match, continue with step 2.

### Step 2: get your `im.elf`, read-only

`im.elf` lives in `/usr/bin` on the camera, which is partition `nflasha15` (ext2) mounted at
`/usr`. Any of these gives the same file; pick the one you can do.

**A. From a partition dump** you already have (for the ILCE-6400, the E0477 set under
`dumps/a6400-nflasha-readonly/`). The tool reads it with `debugfs -c`, which opens the image
read-only, and checks that the dump did not change:

```bash
python tools/wifisync_hook_profile.py analyze --from-dump dumps/a6400-nflasha-readonly/nflasha15.bin \
    --id ilce6400-fw200-8260 --label "ILCE-6400 FW 2.00, Sony CE Linux 8.2.6.0" --target ilce_6400 \
    --keep-im-elf artifacts/private/im.elf
```

`debugfs` comes with e2fsprogs (`brew install e2fsprogs` on macOS, `sudo apt install
e2fsprogs` on Debian, Ubuntu and WSL). By hand: `debugfs -c -R "dump /bin/im.elf im.elf"
nflasha15.bin`. Never mount the image read-write.

**B. From the running camera**, with the native USB debugger already running (ILCE-6400
only; see [NATIVE_USB_DEBUGGER.md](NATIVE_USB_DEBUGGER.md); installing it is a separate step
with its own rules). Its `read` command opens the file read-only on the camera and streams
it; nothing is written there:

```bash
python tools/camera_debugger.py read /usr/bin/im.elf --output artifacts/private/im.elf --limit 1048576
python tools/camera_debugger.py read /proc/version
```

A line `[Read limit reached]` means the file was cut: raise `--limit`. Read it twice and
compare the SHA-256 if the USB link was unstable. `/proc/version` tells you the build:
`Sony CE Linux 8.2.6.0` or `8.2.5.7`. Do not use `mem`, `exec` or anything that reads
`/dev/mem` for this.

**C. From Sony's public updater**, only if your camera runs exactly the updater's build
(compare `/proc/version`): the ILCE-6400 2.00 updater installs `8.2.5.7`, while cameras
that came with or were serviced to `8.2.6.0` show the same 2.00 in the menu. The repository
already holds the `8.2.5.7` profile.

### Step 3: make the profile

```bash
python tools/wifisync_hook_profile.py analyze artifacts/private/im.elf \
    --id ilce6400-fw200-8260 --label "ILCE-6400 FW 2.00, Sony CE Linux 8.2.6.0" \
    --target ilce_6400 --out mods/wifisync/hook_profiles/ilce6400-fw200-8260.json
```

- `--id` becomes the file name: body, firmware and build, letters, digits, `.`, `_`, `-`.
- `--target` is the `build_wsl.sh` target whose libraries your camera has: `ilce_6400` for
  the live `8.2.6.0` libraries, `ilce_6400_8257` for the public updater's. Not sure? Run
  `python tools/wifisync_hook_profile.py libs <folder with libmpr.so and libInfraFsys.so>`
  (Part 2 has the details); its last line names the matching target.

The tool prints a report, the method it used, and writes the JSON. It refuses (prints
`NO PROFILE:` and why, exit code 1) when your `im.elf` does not fit the hook, for example
when a second function also uses `/sys/power/state`, when `im.elf` reads `errno`, when the
GOT is read-only, or when the writer is not in `im.elf` at all (next section). Do not work
around a refusal: open an issue with the report.

**Review the report** before going on. On the `8.2.5.7` file it reads:

```text
'power/state' occurs 1 time(s); NUL-terminated '/sys/power/state' in a loaded segment: 0x0000bf5e
search: 20396 loaded bytes for words, 6196 Thumb and 3097 ARM decode offsets, 5 ADD Rd, PC (5 resolved to other addresses, 0 unresolved and unable to reach the string)
references: 1 load(s) and 1 literal word(s), all inside one function 0x000093d8..0x00009434 (bounds from .ARM.exidx)
suspend function 0x000093d8: loads 0x0000bf5e into r0 at 0x000093e2, calls open@plt at 0x000093e4; PLT calls close, open, write; internal calls 0x0000a9ac, 0x0000a9e8
strings passed to write: warm, mem
open@plt 0x00008e6c (12 bytes) jumps through GOT 0x00014c20 = .rel.plt R_ARM_JUMP_SLOT 'open'; 4 Thumb call(s) in im.elf go through it
close@plt 0x00009024 (12 bytes) jumps through GOT 0x00014cac = .rel.plt R_ARM_JUMP_SLOT 'close'; 4 Thumb call(s) in im.elf go through it
no __errno_location or errno import: the hooks' raw open/close cannot mislead errno readers
call at 0x00009c60 in function 0x00009a5c: after the compare with upm message 0x0092014f loaded at 0x00009c48
```

Check that on yours:

- the string occurs once, or every other occurrence is listed and unreferenced;
- all references sit in one function, and `PLT calls` are `close, open, write`;
- the strings passed to `write` are `warm` and `mem`;
- there is exactly one call, after the compare with upm message `0x0092014f`;
- no line starts with `WARNING`. A warning does not block the profile but must be explained
  in the pull request.

The JSON holds addresses, lengths, FNV-1a hashes, the SHA-256 and size of your `im.elf`, and
the evidence above. It holds no firmware bytes; check with `git diff` before committing.

### When the writer is not found

`NO PROFILE: no '/sys/power/state' string ...` or `... no instruction loads
'/sys/power/state' ...` means this `im.elf` does not write the file the way the hook
expects. On that build another program or a library may write it, or `im.elf` reaches it
in a way the GOT hook cannot follow (the hook only sees `im.elf`'s own calls to `open` and
`close`). That is not a profile problem and no option of the tool changes it:

- the suspend hook cannot be used on that build: WiFiSync runs there without it
  (`suspend_hook_unavailable`), so turn it OFF before the camera sleeps;
- to find out who writes the file, search the extracted root and `/usr` trees read-only,
  for example `grep -rl --binary-files=binary "/sys/power/state" path/to/usr path/to/root`,
  and note the programs and libraries listed;
- report it (issue or pull request) with the tool's output and that list. Hooking another
  program is new work, a different interposition, not a profile.

### Step 4: add the profile to the mod

```bash
python -m tools.research.wifisync_hook_header           # regenerates mods/wifisync/wifisync_hook_profiles.h
python -m tools.research.wifisync_hook_header --check   # exit 0: valid and up to date
python tools/wifisync_hook_profile.py verify mods/wifisync/hook_profiles/ilce6400-fw200-8260.json artifacts/private/im.elf
```

`git status` should show two changes only: your JSON and the regenerated header. The
generator refuses a profile identical to an existing one (same ranges and GOT words): then
add your build to that profile's `also_seen_on` list instead.

### Step 5: build the package for your target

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

Build (`--target ilce_6400` for `8.2.6.0`, `ilce_6400_8257` for `8.2.5.7`):

```bash
docker run --rm -v "$PWD":/repo -w /repo wifisync-build:24.04 \
    bash mods/wifisync/build_wsl.sh artifacts/tests/wifisync-build --target ilce_6400
```

The output is `artifacts/tests/wifisync-build/WiFiSync.mod` and its `.sha256`. Build twice:
the two SHA-256 must be equal. On Windows with WSL, `wsl.exe --exec bash
mods/wifisync/build_wsl.sh artifacts/tests/wifisync-build --target ilce_6400` does the same
([README, Build](../mods/wifisync/README.md#build)).

### Step 6: run the checks

The Unicorn suite runs the mod's own compiled profile check on your `im.elf` (the file is
mounted read-only and never leaves your computer):

```bash
docker run --rm -v "$PWD":/repo -v "$PWD/artifacts/private":/private:ro -w /repo wifisync-build:24.04 bash -c '
  bash mods/wifisync/build_checks_arm_wsl.sh artifacts/tests/wifisync-unicorn >/dev/null &&
  python3 mods/wifisync/test_wifisync_unicorn.py artifacts/tests/wifisync-build --no-build \
      --target ilce_6400 --im-elf /private/im.elf --allow-skip'
```

For your profile it must print `PASS hook_profile_<id>:...` lines, among them
`mod_accepts_it`, `mod_first_match_is_it` and `mod_refuses_a_changed_byte_in_each_range`,
and end with `failures=0`. Without `--im-elf` your profile is skipped with a message.
`--allow-skip` covers the two `libmpr.so` checks that need the captured library; for
`ilce_6400_8257` with the public updater unpacked at `firmware/extracted_a6400`, leave it
out. Given an `im.elf` that has no profile of its own, the same command reports
`NOTE im_elf_<sha>: ... the mod would use <id>` when an existing profile fits (step 1), or
`SKIP im_elf_<sha>:mod_selects_a_profile` with the reason when none does.

Then the tool and generator tests and the repository guardrails (standard library only):

```bash
python -m unittest tests.test_wifisync_hook_profile
python -m tools.research.ci_check
```

The host suites in the [README](../mods/wifisync/README.md#tests-and-receipts) need Linux
and `gcc` (WSL, or any Linux container with `gcc` and `python3`); a profile changes nothing
they test, so run them if you also changed code.

### Step 7: supervised first camera test

1. Install `WiFiSync.mod`, `wifisync.cfg` and Mod Loader v2 as in the
   [README](../mods/wifisync/README.md#install-ram-only). Battery above 50%. Set the camera's
   power-save time to 1 minute so the test sleep comes quickly; nothing else should be
   plugged in except what you use to read the log.
2. Switch WiFiSync ON. In `/tmp_bt/mods/wifisync.log` (or `http://192.168.122.1:8765/log`
   from the phone) expect `hook_profile <n>` with the number `check` or `analyze` printed,
   then `suspend_hook 1`, `mod_active 0`. `/status` shows `"suspend_hook": 1`.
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
5. Switch WiFiSync OFF before powering the camera off.

Warning signs: stop, switch OFF and restart the camera, then report the log:

- `suspend_hook_unavailable` at ON (`"suspend_hook":0` in `/status`): no profile matched
  (back to step 1); `on_refused_hook` or `suspend_hook_refused`: the GOT words were not as
  expected;
- `presuspend_rc` other than 0 (122 the Wi-Fi chip was already dead, 123 an older
  `ap.sh` call was still alive, 124 the call timed out), `presuspend_busy`;
- `wake 2`, `chip_dead`, `restart_camera`, `restart_needed 1` in `/status`,
  `kmsg_sdio_fail`;
- `ap_recover` other than 0 (the AP did not come back);
- the log ends at `presuspend` and the camera restarted or froze: the case the hook exists
  to prevent. Report it before trying again.

Read the log file over USB with the native debugger (`camera_debugger.py read
/tmp_bt/mods/wifisync.log`) or over Wi-Fi with `/log`.

### Step 8: open a pull request

Commit only `mods/wifisync/hook_profiles/<id>.json` and the regenerated
`mods/wifisync/wifisync_hook_profiles.h`. In the description, paste the tool's report (it has
addresses and hashes only), the commands of steps 4 to 6 with their last lines, and the log
lines of step 7. Never attach `im.elf`, a dump or a library. The project's other rules are in
[CONTRIBUTING.MD](../CONTRIBUTING.MD).

## Part 2: porting WiFiSync to a new body

A new body (first case: ILCE-6400A 1.01, Sony CE Linux `8.2.7.6` per
[mods/ilce_6400a](../mods/ilce_6400a/README.md)) needs every build-specific value of the
mod, not only the suspend hook. This part lists what to find and how; the
[last section](#ilce-6400a-101-what-the-tool-reports) gives what the tool reports on one
ILCE-6400A 1.01 file set, as an example to compare yours with.

The tool runs on your computer, on files you already have; nothing is searched for on the
camera. It finds each piece in this order and says how it found it:

1. by its **exported name** (`.dynsym`), then checks that its first bytes are the ones the
   mod pins;
2. if the name is not exported, by **the bytes the mod pins**, with the bytes that hold a
   PC-relative offset masked: only a single match counts, and it is flagged for review;
3. in `im.elf`, by the **unique string** `/sys/power/state` (Part 1).

Anything doubtful (identity bytes that differ, a pattern that matches several places or
none, a missing program) is printed as a `REVIEW:` line and left for a person to settle. The
tool never picks one candidate among several.

### The per-target pieces

| Piece | Where in the code | How it is found | Automated by the tool |
| --- | --- | --- | --- |
| Suspend hook (function, path, PLT stubs, GOT words) | `mods/wifisync/hook_profiles/*.json` | Part 1 | yes: `check`, `analyze`, `verify` |
| `libmpr.so` size and FNV-1a of its first 4096 bytes | `wifisync_mod.c`, `LIBMPR_LEN`, `LIBMPR_FNV4096` (per-target `#ifdef` block near the top) | file size; FNV | yes: `libs` |
| `libInfraFsys.so` size and FNV | `LIBFSYS_LEN`, `LIBFSYS_FNV4096` (same block) | file size; FNV | yes: `libs` |
| Capture hook offset `MprMonCtrl::ConPutWriteStill` | `wifisync_mod.c`, `MPR_CON_PUT_WS_OFF` | dynsym | yes: `libs` |
| Its 12 original bytes, which the trampoline replays | `build_wsl.sh` (`--hook ...:2de9f0410d4600af04464049:`), `wifisync_hook.S` (the replayed `push.w`/`mov`/`add`/`mov`/`ldr`), `fsys_resolve()` (8-byte check) | bytes at the symbol | compared: `libs` says whether they equal the pinned ones; a different prologue means rewriting `wifisync_hook.S` by hand |
| `ws_lit_r1` (literal of `LDR r1,[pc,#0x100]` at hook `+0x0A`) | `wifisync_hook.S` | word at hook `+0x10C` | yes: `libs` prints it |
| `ws_resume` and `--hook` target address | `wifisync_hook.S`, `build_wsl.sh` `HOOK_TARGET` | layout base of `libmpr.so` + offset (`+0x0C`, Thumb bit, for the resume) | yes: `libs --layout` |
| Reference bases `MPR_REF_BASE`, `FSY_REF_BASE` and the relocation layout | `wifisync_mod.c`; `build_wsl.sh` `--reloc-layout` | the body's `tools/native_camera/mlv2/reference_layout_*.txt` (ILCE-6400A: `reference_layout_ilce6400a.txt`, from E0679) | yes: `libs --layout` |
| Six Fsys entry offsets | `FSY_OPEN_OFF` ... `FSY_FINDNEXT_OFF` (common to both ILCE-6400 targets today) | dynsym | yes: `libs` |
| Fsys identity bytes (6 to 8 per entry) | `fsys_resolve()` | bytes at the symbols | compared: `libs` says whether they equal the pinned ones, and notes a common shift of the six offsets |
| Fsys calling contract (buffer sizes, flags) | `fsys_resolve()`, `wfs_*`, `find_buf` | disassembly of each function ([receipt, section 3](evidence/external-wifisync-retail-200/README.md)) | no |
| Wi-Fi modules, firmware, nvram | `wifisync_ap.sh` (`/usr/kmod/*.ko`, `/usr/wlan/bcm/bcm4339.bin`, `/usr/share/network/nvram/high/...`) | files in `/usr` | presence, size and SHA-256: `libs` on an `/usr` tree |
| Programs the AP script runs: `wpa_supplicant`, `wpa_cli` (AP readiness, `ap_completed()`; without it the script falls back to `ap_seen()`), `wl`, `dhcpd` | `wifisync_ap.sh` | files in `/usr` and the root tree | presence: `libs` (with `--root` for `/bin` and `/sbin`); a missing one is a `REVIEW:` line, its replacement is manual (not for `wpa_cli`) |
| Driver behaviour: module names in `/proc/modules`, kernel log lines of an SDIO failure | `wifisync_ap.sh`, `ws_kmsg_sdio_fail_ms()` in `wifisync_core.c` | strings of the body's `bcmdhd.ko`, `/proc/modules` on the camera | no |
| WL_REG_ON GPIO (group 9, bit 18 on the ILCE-6400) | `wifisync_mod.c`, `WLAN_GPIO_GROUP`, `WLAN_GPIO_BIT`, `SONY_GPIO_CMD_SET_MODE` | Backup IDs `0x00F905ED`/`0x00F905EE` (`tools/native_camera/wifi_5ghz_bootstrap.sh`) | no |
| `camera_id` in `/status` | derived from `LIBFSYS_FNV4096` | none | nothing to do |
| Unicorn targets | `test_wifisync_unicorn.py`: `MPR, CON_PUT_OFF` table and `RETAIL_LIB` | as above | no |
| Contract pins | `tools/research/wifisync_contracts.py` (`EXPECT`) | as above | no |

Syscall numbers, `/proc/self/maps`, `/tmp_bt/...` and the TCP port are not build-specific
on the bodies seen so far (same ARM EABI); check `/proc/version` anyway, since a new kernel
version is exactly where such assumptions break.

### Getting the files, read-only

You need `/usr/bin/im.elf`, `/usr/lib/libmpr.so`, `/usr/lib/libInfraFsys.so`, the Wi-Fi files
of the table, and `/proc/version`.

- **From Sony's updater, when it is your camera's build.** For the ILCE-6400A 1.01,
  [E0679](evidence/0679-ilce-6400a-mod-loader-v2-and-mods-port.md) found the user-space
  libraries of a captured 1.01 camera bit-for-bit identical to `Update_ILCE6400AV101.exe`,
  which `tools/research/extract_reference_firmware.py` unpacks as data (it never runs the
  updater). Check before relying on it: E0679's table gives `libmpr.so` as 11,363,404
  bytes, while its own reference layout maps about 12.5 MB of it and the 1.01 file set of
  the last section has 12,666,664 bytes. Compare the size and SHA-256 that `libs` prints
  for your files; as on the ILCE-6400 2.00, two builds may show the same menu version.
- **From a partition dump**: `debugfs -c -R "dump /lib/libmpr.so libmpr.so" nflasha15.bin`,
  and the same for the other files (paths inside the image drop the `/usr` prefix).
- **From the running camera**: on the ILCE-6400, `tools/camera_debugger.py read <path>
  --output <file> --limit <bytes>` as in Part 1 (`libmpr.so` is about 12 MB: use
  `--limit 16000000`). On the ILCE-6400A the native debugger is **not** qualified
  ([NATIVE_USB_DEBUGGER.md](NATIVE_USB_DEBUGGER.md), E0506 to E0675): file reads from a
  running 6400A are research-only there, and this guide does not give a procedure for them.
  Do not improvise one, and do not sweep `/dev/mem`.

Then:

```bash
python tools/wifisync_hook_profile.py libs path/to/usr --layout tools/native_camera/mlv2/reference_layout_ilce6400a.txt
python tools/wifisync_hook_profile.py check path/to/usr/bin/im.elf
```

`libs` accepts the extracted `/usr` tree or a flat folder with the two libraries (add
`--root path/to/root` to look for the AP programs in `/bin` and `/sbin` too). It prints,
for each library, size, SHA-256, FNV of the first 4096 bytes, and for each symbol its
offset, how it was found (`found_by`) and whether its identity bytes equal the ones the mod
pins (it never prints the bytes); then which existing target matches (`same_as_target`), a
`draft_defines` block with the numbers for a new `TARGET_` block, the addresses derived from
the layout, the Wi-Fi files and AP programs found, `note:` lines (such as a common shift of
the Fsys entries) and `REVIEW:` lines.

### How the two ILCE-6400 targets were derived

- `ilce_6400` (`8.2.6.0`) pins the libraries captured from the maintainer's camera
  (`artifacts/dumps/a6400-live-lib/`, see [E0698](evidence/0698-wifisync-camera-side-mod.md)
  and [E0757](evidence/0757-opengate-a1-captured-libmpr-hooks-and-fast-loop-kit.md)).
- `ilce_6400_8257` (`8.2.5.7`) was added from Sony's public updater in commit `61801007`
  ("feat(wifisync): add ilce_6400_8257 target for the public-updater FW 2.00 build", files
  `wifisync_mod.c`, `wifisync_hook.S`, `build_wsl.sh`, `test_wifisync_unicorn.py`,
  `wifisync_contracts.py`, `README.md`) and its receipt `b6e9335a`,
  [docs/evidence/external-wifisync-retail-200](evidence/external-wifisync-retail-200/README.md),
  both merged by pull request #691 (`03364958`). The receipt's *Method* and *Inventory of
  build-specific values* are the template for a new body; [map C24](map/mods.md) is the
  one-line summary.

### What the tool does and what stays manual

Automated: the suspend hook (Part 1, all of it); library sizes, FNV, symbol offsets (by
exported name, else by pinned bytes when they match once), and whether the identity bytes
and the 12 hook bytes equal the pinned ones; `ws_lit_r1`; the layout bases, `HOOK_TARGET`
and `ws_resume` from a reference layout; the presence and hashes of the Wi-Fi files and the
presence of the AP programs.

Manual: a `ConPutWriteStill` prologue that differs (rewrite the trampoline in
`wifisync_hook.S` and the 8-byte check in `fsys_resolve()`); Fsys identity bytes that differ
(copy the new ones into `fsys_resolve()`, as the existing targets do); the Fsys calling
contract; the Wi-Fi driver, module list, nvram choice and kernel log patterns; a replacement
for a missing AP program; the WL_REG_ON GPIO; the reference layout itself if the body has
none (a `/proc/<pid>/maps` of `im.elf`, see E0679); the Unicorn target table; every
`REVIEW:` line; and the camera test.

### Adding a `TARGET_` block

Follow `61801007` file by file, with `ilce_6400a` and `TARGET_ILCE6400A` (the define the
other ILCE-6400A mods already use, for example `mods/open_gate/build_wsl.sh`):

1. `wifisync_mod.c`: an `#elif defined(TARGET_ILCE6400A)` branch in both per-target blocks
   (`MPR_CON_PUT_WS_OFF`; `LIBMPR_*`, `LIBFSYS_*`), the reference bases and Fsys offsets if
   they differ (they are common today: make them per-target), the identity bytes in
   `fsys_resolve()` if `libs` says they differ.
2. `wifisync_hook.S`: a branch with `ws_lit_r1` and `ws_resume`; a new trampoline only if
   the prologue differs.
3. `build_wsl.sh`: accept `--target ilce_6400a`, set `-DTARGET_ILCE6400A=1`, `HOOK_TARGET`,
   the `--hook` original bytes if they differ, and
   `--reloc-layout tools/native_camera/mlv2/reference_layout_ilce6400a.txt`.
4. `test_wifisync_unicorn.py`: an entry in the `MPR, CON_PUT_OFF` table and the path of the
   body's unpacked `libmpr.so`.
5. `tools/research/wifisync_contracts.py`: the body's `EXPECT` values.
6. `wifisync_ap.sh` (or an SD override, `A:/mods/wifisync_ap.sh`) if the Wi-Fi files differ.
7. A hook profile with `--target ilce_6400a` (Part 1, steps 3 and 4); for the 1.01 file
   set of the last section it exists, `ilce6400a-fw101-8276.json`.
8. A receipt in `docs/evidence/` written like the 8.2.5.7 one, with hashes and offsets only.

Build and check as in Part 1, steps 5 and 6, with `--target ilce_6400a`. The Unicorn suite
then checks the packaging against the body's `libmpr.so`, and the hook profile against its
`im.elf`. The repository also boots the ILCE-6400A 1.01 firmware in QEMU
([mods/ilce_6400a](../mods/ilce_6400a/README.md#run-in-qemu-ilce-6400a-101)); an ON/OFF
there exercises Mod Loader v2, the hooks and the Fsys calls, not the Wi-Fi chip.

### First camera test on a new body

Same as Part 1, step 7, plus a first ON with the AP alone before any sleep. One blocker on
the ILCE-6400A today: E0679 records that a physical ILCE-6400A needs an active native
debugger session or a service-shell bootstrap to load Mod Loader v2, and neither is
qualified yet. Until that changes, a 6400A port can be built and checked offline and in
QEMU, not run on a camera.

### ILCE-6400A 1.01: what the tool reports

On one ILCE-6400A 1.01 file set (Sony CE Linux `8.2.7.6`: `im.elf`, `libmpr.so`,
`libInfraFsys.so`), read offline, the tool reports the following. Compare with what it
prints for your own files before using any of it; the files themselves are not in the
repository.

| Piece | ILCE-6400 2.00 (`8.2.5.7`, pinned) | ILCE-6400A 1.01 (tool output) |
| --- | --- | --- |
| `libmpr.so` size, FNV of 4096 bytes | 12,740,352, `0x7A4ED0D1` | 12,666,664, `0xB8343B5E` |
| `libInfraFsys.so` size, FNV | 411,548, `0x61E41F02` | 411,536, `0x70BB59F6` |
| `ConPutWriteStill` | exported, `+0x008791A4` | exported, `+0x00869F18`; the 12 hook bytes equal the pinned ones; `ws_lit_r1` word `0x00B1B8CC` |
| Six Fsys entries | exported, `0x0001BF84` (Open) ... | exported, all shifted by `+0x60`; identity bytes equal the pinned ones |
| Layout bases (`reference_layout_ilce6400a.txt`) | `0x07144000`, `0x04CDE000` | `0x075CE000`, `0x0481D000`; `HOOK_TARGET` `0x07E37F18`, `ws_resume` `0x07E37F25` |
| Suspend writer in `im.elf` | `0x93D8`, path `0xBF5E` | `0x9548` (`0x5C` bytes), path `0xC22E`; one caller, after the upm `0x0092014F` compare |
| `open@plt` / GOT, `close@plt` / GOT | `0x8E6C` / `0x14C20`, `0x9024` / `0x14CAC` | `0x912C` / `0x151E8`, `0x90E4` / `0x151D0` |

The hook profile is committed as `mods/wifisync/hook_profiles/ilce6400a-fw101-8276.json`
(addresses and hashes only): `check` on that `im.elf` names it. Left for a person: that
build's root and `/usr` trees have no `wpa_cli` (not checked by the tool on this file set,
which has no `/usr` tree; `libs` with the trees reports it), so the AP readiness check
uses the script's fallback (`ap_seen()`: `wpa.log` and `wlan0`'s operstate, not yet seen on
a camera); the WL_REG_ON pin must be read from that camera's configuration, not
copied from the ILCE-6400; Mod Loader v2 has never run on a physical ILCE-6400A (previous
section).
