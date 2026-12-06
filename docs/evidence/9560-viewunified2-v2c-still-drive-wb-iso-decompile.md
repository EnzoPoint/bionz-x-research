# E9560 - viewUnified2.so V2C: eight still/drive/WB/ISO predicates and accessors read in full

Date: 2026-12-05. Offline static analysis of the packaged ILCE-6400 2.00 updater.
No camera, USB or network access; no firmware code was executed. This record raises,
in shard V2C (`docs/viewunified2-map/shards/V2C_still_drive_wb_iso.json`), eight
exports `UNMAPPED -> DECOMPILED` and moves the shard function block
`unmapped 57 -> 49`, `decompiled 0 -> 8` (shard lines 56-57, 168-169, 176-177,
184-185, 192-193, 200-201, 208-209, 240-241, 529, 531).

The checkpoint brief names `docs/map/viewunified2.md` and
`docs/map/sources/viewunified2.toml`. Neither path exists: the tracked
viewUnified2 map is `docs/viewunified2-map/` (README, `denominators.json`, ten
`shards/V*.json`, `viewunified2_progress.{json,md}`), and the knowledge-map area
that carries viewUnified2 claims is `docs/map/sources/l3-userspace.toml`
(`lib.viewunified2` at line 152; claims C1248/C1255). This record follows those
real paths. V2C is not receipt-blocked, so no V2D fallback was taken.

## Inputs and tools

| Input | Bytes | SHA-256 |
| --- | ---: | --- |
| `nflasha15_unpacked/lib/viewUnified2.so` (updater 2.00, `0700_part_image`) | 11,530,552 | `1e2867b6bff2d4fd4d3b93bacf8c7da0b9a86f266b4ba1763230e33badb6e7f2` |

The hash and size are `01_image_identity.log:2,4`. Addresses are file addresses
(load base 0: the executable segment maps at its link address, so a vaddr is its
file offset). The pinned copy is the same `firmware/extracted_a6400/...` artifact
that `denominators.json` pins.

Analysis used Capstone 5.0.7 through `venv/bin/python`, the repository reader
`tools.research.elf32_lite.Elf32Image` for sections, symbols, `.ARM.exidx` rows,
relocations and the PLT map, and the repository Phase 0 decoder
`tools.research.libmpr_image` (the module `viewunified2_indexer` itself calls) for
the baseline. No new ELF parser was written. Receipts are under
`artifacts/tests/sl2/` (git-ignored) and are cited as `file:line` for every number
below (D-010).

| Receipt | Content |
| --- | --- |
| `01_image_identity.log` | image SHA-256 and byte size |
| `02_index_build.log` | full Phase 0 index rebuild into a scratch directory |
| `index/viewunified2_index_report.json` | raw-ELF counts (sections, exports, imports, exidx rows, functions, tags) |
| `03_v2c_baseline_compare.log` | rebuilt V2C shard vs tracked V2C shard, address range |
| `04_probe_candidates.log`, `05_probe_more.log`, `06_probe_leaf.log` | candidate pool: extent, exact end, listing |
| `07_callsites.log` | `bl`/`blx` callers, direct and through the library PLT |
| `08_probe_selected.log` | the eight selected bodies, annotated, with literals |
| `09_literals.log` | resolved GOT slots and `.rodata` byte table |
| `10_addpc_calibration.log` | `add rX, pc` PC-value calibration |
| `13_symbol_state.log` | raw `st_value` (Thumb bit), size, type per symbol |
| `14_plt_identities.log` | PLT stub identity for the imports called out |
| `15_helpers.log` | shared setter and predicate helpers reached by the subset |

## Positive control: raw-ELF baseline

`02_index_build.log:1` rebuilds the whole Phase 0 index from the raw bytes into
`artifacts/tests/sl2/index/` (a scratch directory, not the tracked map):

```
viewunified2 index built: {'abi': 10, 'exports': 1951, 'imports': 1639, 'tags': 42, 'functions': 31062}, overall maturity 0.00 %
```

The report behind that line (`index/viewunified2_index_report.json:2-12`) gives
`image_sha256` `1e2867b6...`, `image_bytes` 11530552, 25 sections, 1,429
`.init_array` constructors, 1,951 exports, 1,639 imports, 30,463 `.ARM.exidx`
rows, 31,062 functions (rows plus exports not covered by a row), 4,981
`.rodata` strings and 42 unique tags. These equal the tracked denominators
(`docs/viewunified2-map/denominators.json`: `export_count` 1951, `import_count`
1639, `tag_count` 42, `function_count` 31062) and the tracked dashboard line
(`viewunified2_progress.md:10-14`). The rebuilt V2C shard equals the tracked one
before the edit: 57 functions and 57 exports, with an export-identity difference
of 0 (`03_v2c_baseline_compare.log:1-4`). No total disagrees, so the tripwire's
3x clause is not triggered.

## Region

V2C's exported range is `0x0019e1cc` (ViewStlrecToInstance) through
`0x005592e2` (ACT_ISOSensitivity::WidgetUpdateSync, size 20), end
`0x005592f6` (`03_v2c_baseline_compare.log:5`). The shard holds 57 exports and
57 function rows, 8 tags, 0 ABI items, 0 imports (`03:1-3,6`). Before this
round the function block read `unmapped 57 / located 0 / decompiled 0`
(`03:2`), so there were no `LOCATED` entries to raise: the real frontier step is
`UNMAPPED -> DECOMPILED`, and that is what was done.

## Subset choice

Eight bodies were selected from a probe pool of 18 V2C exports
(`04:7-163`; `05:7-163`; `06:7-87`). The eight are the small
predicates, state setters and byte accessors whose linear decode ends exactly on
the last byte of the `dynsym` size (`08`; `probe_rows.json` `ends_exactly` true
for all eight). Together they cover five V2C classes and both shapes in this
domain: leaf predicates/accessors and thin wrappers over a shared setter. Total
code read: 176 B (18+14+14+20+40+22+24+24). Eight is inside the 3-8 intended
size and keeps every body short enough to publish instruction by instruction;
larger V2C bodies (`getWhiteBalanceRange` 264 B, `convertProcToModelIso` 132 B)
were deferred. All eight resolved (extent, state, calls, literals), so the
tripwire's unresolved share is 0/8 = 0%.

## Per-function evidence

All eight symbols have odd `dynsym` `st_value` (Thumb bit set) and type `T`
(`13:1-8`). Extents are the `dynsym` sizes; `.ARM.exidx` rows are sparse and
several rows cover more than one exported body, so the row start and row extent
are quoted only where they differ (`08:7,18,25,32,41,62,74,90`).

| Symbol | Entry (shard) | `st_value` | Size | Prologue -> epilogue | Calls out | Calls in (n, PLT) |
| --- | --- | ---: | ---: | --- | --- | --- |
| `CmnViewIsoDataMgr::isMfNR(int)` | `0x002c65b4` | `0x002c65b5` | 18 | `push {r7,lr}` -> `pop {r7,pc}` (`08:7-16`) | none | 2, `0x0014fbfc` (`07:2`) |
| `CmnViewStillAFSlectionStateMgr::setStateAFSelection()` | `0x003f50c8` | `0x003f50c9` | 14 | `push {r7,lr}` -> `pop.w {r7,lr}` then `b.w 0x003f50a8` (`08:18-23`) | shared setter `0x003f50a8` | 17, `0x00150920` (`07:3`) |
| `CmnViewStillAFSlectionStateMgr::setStateNormal()` | `0x003f50d6` | `0x003f50d7` | 14 | same, `r0=0` (`08:25-30`) | shared setter `0x003f50a8` | 29, `0x001507d4` (`07:4`) |
| `CmnViewStillAFSlectionStateMgr::isStateAFSelection()` | `0x003f5118` | `0x003f5119` | 20 | `push {r7,lr}` -> `pop {r7,pc}` on the false path (`08:32-39`) | `bl 0x003f5080`; tail `b.w 0x003f50e4` | 101, `0x00152f4c` (`07:5`) |
| `CmnViewBigModelUtil::isSimultaneousStillOn()` | `0x00419540` | `0x00419541` | 40 | `push {r7,lr}` -> `pop {r7,pc}` (`08:41-57`) | `blx 0x001550f4` `checkRecordingMode()` (`14:4`) | 11, `0x0014f75c` (`07:6`) |
| `CmnViewIsoUtil::isAutoAct(int)` | `0x00438f40` | `0x00438f41` | 22 | `push {r7,lr}` -> `pop {r7,pc}` (`08:62-72`) | none | 0 (`07:7`) |
| `CmnForUseMultipleViewStatus::getStillShootingStatus()` | `0x00411c4c` | `0x00411c4d` | 24 | `push {r7,lr}` -> `pop {r7,pc}` (`08:74-84`) | none (GOT load) | 1, `0x00153424` (`07:8`) |
| `CmnForUseMultipleViewStatus::setViewIntervalShoot(bool)` | `0x004120fc` | `0x004120fd` | 24 | `push {r7,lr}` -> `pop {r7,pc}` (`08:90-100`) | none (GOT store) | 0 (`07:9`) |

### isMfNR

`subs r0,#0x42`, `cmp r0,#0x78`, `it hi/movhi r0,#0`, `it ls/movls r0,#1`
(`08:8-15`). Supported behaviour: returns 1 exactly when the unsigned value
`arg-0x42` is `<= 0x78`, i.e. for `arg` in `[0x42,0xBA]`, and 0 otherwise.

### setStateAFSelection / setStateNormal

Each sets `r0` to 1 or 0 and tail-branches to the shared 32-byte setter at
`0x003f50a8` (`08:20-23,27-30`). That setter stores the byte on its frame and
calls the PLT import `0x001509f0`, which is the ARM body of the
`0x001509ec` entry `BackupManager::Bkup_Write(int, void const*)`
(`15:8-15`; `14:1,5`), with `r0 = 0x0107154f` and `r1 = &byte`
(`15:13-14`). Supported behaviour: each is a one-byte backup write of 1
(AF-selection) or 0 (normal) under backup id `0x0107154f`; the setter itself is
not graded.

### isStateAFSelection

Calls `0x003f5080`; on a zero result it returns 0, otherwise it tail-branches to
`0x003f50e4` and returns that result (`08:33-39`). `0x003f5080` calls
`0x003f505c` and returns 1 exactly when the value is 1 (`15:23-29`);
`0x003f50e4` first calls `CmnViewModelWrpCamAfMode::getAfAreaMode()` and
`CmnViewFeatureManager::isGPMAPhaseDetectSensorAvailable()` (`15:42-44`;
`14:2-3`). Supported behaviour: a guarded predicate that defers to
`0x003f50e4` only when the state test at `0x003f5080` is true.

### isSimultaneousStillOn

Calls `CmnViewBigModelUtil::checkRecordingMode()` (`08:44`), rejects any mode
outside `{3,4,5}` (`08:45-50`), and otherwise returns `table[mode-3]` from a
3-byte `.rodata` table at `0x007aed7c` = `01 00 01` (`08:49-54`; `09:5-6`).
Supported behaviour: true for recording mode 3 and 5, false for 4 and for every
other mode. The sibling `isSimultaneousRecOn` at `0x00419568` returns true for
modes 4 and 5 (`15:84-94`), which is consistent with mode 5 being the
simultaneous state.

The table address depends on the Thumb `add r3, pc` PC value. A calibration
sweep of 25 `add rX, pc` sites shows the compiler's literals resolve on
`PC = instruction address + 4` without `Align(PC,4)`; for example
`0x001565aa` yields the GOT base `0x009446a0` (`.got`), not the 2-byte-earlier
`.dynamic` address (`10:3,7`). The same rule gives `0x00395822 + 0x0041955a =
0x007aed7c`, the `01 00 01` table.

### isAutoAct

`cmp r0,#0x3a` returns 1 on equality; otherwise `r0 = 1-arg` and a borrow
(`arg > 1`) forces 0 (`08:63-72`). Supported behaviour: returns 1 for `arg == 0`
and `arg == 0x3a`, 0 for every other value.

### getStillShootingStatus / setViewIntervalShoot

Both build the same GOT base `0x009446a0` from `0x00532a4c`/`0x0053259c` plus
the PC value (`08:75-79,91-95`), then read or write through a GOT slot:
`0x00947c98` holds pointer `0x00b2fbdb` and `0x009478c8` holds pointer
`0x00b2fb2f`, both in `.bss` (`09:1-4`). Supported behaviour:
`getStillShootingStatus` returns the byte at `.bss` `0x00b2fbdb`
(`08:82-83`), and `setViewIntervalShoot` stores its byte argument at `.bss`
`0x00b2fb2f` (`08:98-99`). No symbol names the two globals; they are reported
by address only.

## Calls in

The linear `bl`/`blx` sweep covers the whole 5,309,396-byte `.text`
(`07:1`). Six of the eight are called through the library's own PLT stubs
(`07:2-6,8`); `isAutoAct` and `setViewIntervalShoot` have no in-library caller
at all and no `.rel.plt` entry (`07:7,9`). Call counts are 2, 17, 29, 101, 11,
0, 1, 0 in the table above. No direct branch to any of the eight exists; every
internal call goes through the PLT, which is why the first sweep against the
function addresses alone returned zero sites.

## Coverage movement

`viewunified2_progress.md` before: overall 6.74 %, V2C 0.00 %
(`viewunified2_progress.md` at the base commit, lines 6 and 25). After the
sanctioned write (`11_dashboard_write.log:1`):

- overall `6.737709085268153 -> 6.79155051040221` (`viewunified2_progress.json`
  `overall_pct`; `viewunified2_progress.md:6` prints 6.79 %)
- V2C `0.00 -> 7.868852459016393` (`viewunified2_progress.md:25` prints 7.87 %)
- functions metric `0.007726482518833301 -> 0.0231794475564999`
  (`viewunified2_progress.json` `metrics.functions.maturity_pct`)
- exports metric `0.1230138390568939 -> 0.3690415171706816`
  (`viewunified2_progress.json` `metrics.exports.maturity_pct`)

The shard check stays fail-closed at rc=0 with the same denominators
(`viewunified2_dashboard --check`: abi 10, exports 1951, tags 42, functions
31062, imports 1639). The SVG is regenerated only because overall maturity
moved (`12_svg_write.log:1`).

## What did not move

49 of the 57 V2C exports remain `UNMAPPED`, and every V2C tag (8), ABI item (0)
and import (0) is unchanged. No function outside V2C moved. Nothing is
`SPEC_READY`: no original byte was executed, and no runtime, UI or camera
behaviour is claimed.

## Assumptions and limits

- The `dynsym` size is treated as the authoritative extent for an exported
  function. For all eight the linear decode consumes exactly that many bytes and
  ends on the terminating `pop`/`b.w` (`08`), so the extent is not inferred from
  the next `.ARM.exidx` row.
- The two `.bss` globals reached through the GOT are reported by address only;
  their names are not in the image.
- `0x003f50a8`, `0x003f5080` and `0x003f50e4` are local helpers without
  `dynsym` names. They are described only as far as the instructions show; no
  class or method name is invented.
- The `add rX, pc` PC rule is calibrated on 25 sites in this image
  (`10_addpc_calibration.log`), not taken from recollection. If a future round
  finds a counterexample, the `0x007aed7c` table address would need rechecking.

## Repeatability

Every number above comes from a receipt that can be regenerated from the pinned
image with `venv/bin/python artifacts/tests/sl2/{probe,callsites,literals}.py`
and the indexer command in `02_index_build.log`. The scripts are deterministic
linear sweeps with no execution and no network access.

## Next boundary

The remaining 49 V2C exports are the next candidates. The natural continuation
is the ISO conversion family (`convertProcToModelIso` 132 B, `convertModelToProcIso`
100 B) and the WhiteBalance wrapper (`getWhiteBalanceRange` 264 B), each of which
needs its helper targets resolved before it can be published at the same
standard. No runtime claim is possible from this record; execution remains out
of scope for a documentation-map slice.
