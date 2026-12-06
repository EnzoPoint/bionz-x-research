# E9559 - libObj.so O2B: the six `ObjMovieRecorderMprAcsr.cpp` encoder and recorder bridges

Date: 2026-12-04. Offline static analysis of the packaged ILCE-6400 2.00 updater.
No camera, USB or network access; no firmware code was executed. This record raises,
in shard O2B (`docs/libobj-map/shards/O2B_movie_encoder_mpracsr.json`), only six
imports `LOCATED -> DECOMPILED`:

| Import | PLT | Caller row | Bridge call | Terminating instruction |
| --- | ---: | --- | --- | --- |
| `MprIf::EncOpen` | `0x000fcb50` | `0x008f6c7c` | `0x008f6cd4` | `0x008f6d7c pop {r4,r5,r6,r7,pc}` |
| `MprIf::EncStart` | `0x00102b1c` | `0x008f63cc` | `0x008f63f6` | `0x008f642c pop {r4,r5,r6,r7,pc}` |
| `MprIf::EncStop` | `0x001036a4` | `0x008f6b7c` | `0x008f6bb4` | `0x008f6c5c pop {r4,r5,r6,r7,pc}` |
| `MprIf::EncClose` | `0x001037a8` | `0x008f6a7c` | `0x008f6aac` | `0x008f6b5a pop {r4,r5,r7,pc}` |
| `MprIf::RecStart` | `0x00103950` | `0x008f6218` | `0x008f6246` | `0x008f627c pop {r4,r5,r6,r7,pc}` |
| `MprIf::RecStop` | `0x00102ccc` | `0x008f70b8` | `0x008f70fc` | `0x008f71ac pop.w {r4,r5,r6,r7,r8,sb,pc}` |

The six PLT entries are `abi-tables.json` entries at lines 413, 2353, 2587, 2607, 2641
and 2388 of that file (EncOpen index 0, EncStart index 1940, EncStop index 2174,
EncClose index 2194, RecStart index 2228, RecStop index 1975), each carrying
`"provider": "libmpr.so"`. Each caller row is
one `.ARM.exidx` row, decoded from its start to its last instruction, and the totals
are 1,204 B of code over six bodies (`14_spans.log:3,8,13,18,23,28,32`).

Nothing is executed, so nothing is raised above `DECOMPILED`. `inf-movie-encoder-abi`
is **not** promoted: it is already `DECOMPILED`, and the `InfMovieEncoder` (413) and
`MprAcsr` (244) consumer sets are too large for this slice, as recorded in E8546.
Function counts, tag states, exports, the ABI item and every other O2B import are
unchanged.

## Inputs and tools

| Input | Bytes | SHA-256 |
| --- | ---: | --- |
| `nflasha15_unpacked/lib/libObj.so` (updater 2.00, `0700_part_image`) | 20,860,436 | `60ffd2b0f31f4bc139a7c13a4f62c25cdeb6a531ad5ef35df48471e6e36e88b1` |

The hash is checked in `01_image_sha.log:1` (`shasum -a 256 -c -`, output `OK`).
Addresses are file addresses (load base 0: the executable segment maps at its link
address, so a vaddr is its file offset).

Analysis used Capstone 5.0.7 through `venv/bin/python` (the system interpreter has no
Capstone), the repository reader `tools.research.elf_abi_tables.ElfImage` for sections,
symbols and `.ARM.exidx` rows, and `tools.research.bl_disasm` for instruction listings.
Receipts are under `artifacts/tests/sl1b/` (git-ignored) and are cited as `file:line`
for every number below (D-010).

| Receipt | Content |
| --- | --- |
| `01_image_sha.log` | image SHA-256 check |
| `02_callsites.log` | Thumb `bl`/`blx` sites per PLT entry (11 sites over 11 imports) |
| `03_rows.log` | the containing `.ARM.exidx` row per bridge call site |
| `07_bodies.log` | recursive-descent reach and last instruction per row |
| `08_refs.log` | `bl` callers and relocated pointer words per row |
| `09_caller_rows.log` | caller sites mapped to their own rows |
| `10_annotated.log` | full annotated listings with resolved calls and literals |
| `12_exidx_pads.log` | `.ARM.exidx` row, second word and row extent per body |
| `13_helpers.log` | helper bodies reachable from the six rows |
| `14_spans.log` | code span, cold pad, pool extent, pool-reference check |
| `15_literals.log` | every PC-relative C string per body |
| `18_helper_rows.log` | helper row extents and row-start status |
| `19_contract.log` | per-body prologue, guards, bridge arguments, trace constants |

Two method notes, both repeatable failures of a naive sweep:

- Capstone's decoder iterator stops at the first undecodable byte unless `skipdata` is
  set. The first call-site sweep returned **zero** sites for all six entries; with
  `md.skipdata = True` it returned all eleven (`02_callsites.log:2-19`). `bl_disasm`
  already sets it.
- A linear decode of a row mislabels the cold landing pad as data. The bytes after the
  body's `pop` decode as `stm`/`ldrh`/`lsls`-looking words in a linear pass
  (`10_annotated.log:114-122` for `0x008f6c7c`), but they are real instructions reached
  only through the `.ARM.exidx` extab. They are counted as code below.

## Shared shape of the six bodies

Each body is the `MprIf` bridge method of one `ObjMovieRecorderMprAcsr` object. The
translation-unit name is proven by the error path: every body that reaches the logging
helper loads the string `ObjMovieRecorderMprAcsr.cpp` at `0x0104b837`
(`15_literals.log:9,13,23,31,35,45,49,59,67,71`), ten `add r2,pc` sites in all.

Common state, read from `19_contract.log`:

- `r4 = this` (`0x008f6c86`, `0x008f63d8`, `0x008f6b88`, `0x008f6a86`, `0x008f6222`,
  `0x008f70c8`; `19_contract.log:5,28,50,72,94,116`).
- `[this+0x34]` is the `MonCtrl*` used for tracing
  (`19_contract.log:6,29,51,73,95,117`); the first action of every body is a
  `MonCtrl::ConPutMessage` (`0x000fe1d4`, `libMWF.so`) with the `[<Name>] Call` string
  (`10_annotated.log:11,139,192,304,418`; `RecStop` uses the printf variant instead,
  `10_annotated.log:475` `0x008f70d4 blx #0x1036dc`
  `MonCtrl::ConPrintfMessage`).
- `[this+0x2c]` is the `MprIf*` receiver: every bridge call is
  `blx <PLT>` with `r0 = [r4+0x2c]` (`19_contract.log:14,36,59,81,102,126`, i.e.
  `0x008f6cd2`, `0x008f63f4`, `0x008f6bb2`, `0x008f6aaa`, `0x008f6242`, `0x008f70f6`).
- `this+4` is a busy byte, but only the four guarded bodies touch it:
  `EncOpen`, `EncStop`, `EncClose` and `RecStop` store 1 before the drain and 0 on
  every exit — `movs r3,#1` / `strb r3,[r4,#4]` at `10_annotated.log:33,35`
  (`0x008f6cc6`,`0x008f6cca`), `:200,202`, `:310,312`, `:483,485`; cleared by
  `movs r3,#0` / `strb` at `:99,101` (`0x008f6d70`,`0x008f6d74`), `:262,264`,
  `:374,376`, `:554,556`. `EncStart` and `RecStart` have **no** busy-byte store and
  **no** drain: their bridge call follows the trace directly
  (`19_contract.log:24-44` for `EncStart`, `:91-111` for `RecStart`; the annotated
  listings at `10_annotated.log:139-147` and `:418-427` show no `strb` and no
  `bl 0x8f6a3c`).
- The pre-call drain `0x008f6a3c` (`13_helpers.log:145-166`) empties the event queue:
  it constructs an `MWF::ObjMsg` (`blx #0xfff30`, `13_helpers.log:150`), reads
  `EventReceiver::GetEvtCount` (`0x00104348`, `:152`) once, then loops
  `EventReceiver::RecvEvent` (`0x00101fc0`, `:158`) that many times
  (`cmp r4,r6` / `blo`, `:160-161`) and destroys the message (`:163`).
- Trace helper `0x00913f30` forwards `(id, line)` to the trace sink
  (`13_helpers.log:38-44`: it moves `r1` into `r2`, sets `r1=0x100` and tail-branches
  `b.w 0x00913efc`); `0x00913ea8` stores its 16-bit argument
  (`ldr r3,[r3,r2]` then `strh r0,[r3]`, `13_helpers.log:7-8`);
  `0x009140b2` is the exit helper (`13_helpers.log:72-86`: sets `r1=0x200`, tail to
  `0x00913efc`, and only when the status is nonzero (`cbz r4,0x9140d8`, `:78`) calls
  `0x00914040` and tail-branches `0x00913f42` with `(2, hi, lo)`).
- The error path `0x009129ac` (`13_helpers.log:108-142`, entry at `:109`) takes
  `(id, status, file, line)` and is followed by the exit helper `0x009140b2`.

Per-body trace constants. `19_contract.log:21,66,88,135` carry the complete triple for
`EncOpen`, `EncStop`, `EncClose` and `RecStop`; for `EncStart` and `RecStart` the
constant table omits the first line, so the pairs below are cited from the annotated
listing (`10_annotated.log:140-141` = `0x809`/`0xd5`, `:161-163` = `0x814` for
`EncStart`; `:419-420` = `0x5d7`/`0xc3`, `:438` = `0x5e0` for `RecStart`):

| Body | first `(id, line)` | success line | error line | error id |
| --- | --- | ---: | ---: | ---: |
| `EncOpen` | `(0xd4, 0x7a9)` | `0x7ec` | `0x7cb` | `0xd4` |
| `EncStart` | `(0xd5, 0x809)` | `0x814` | `0x811` | `0xd5` |
| `EncStop` | `(0xd6, 0x82d)` | `0x867` | `0x842` | `0xd6` |
| `EncClose` | `(0xd7, 0x880)` | `0x8c6` | `0x895` | `0xd7` |
| `RecStart` | `(0xc3, 0x5d7)` | `0x5e0` | `0x5df` | `0xc3` |
| `RecStop` | `(0xc5, 0x61d)` | `0x653` | `0x632` | `0xc5` |

`EncStart` and `RecStart` take a second small argument that is widened and traced
(`uxth r0,r6` at `0x008f63ec`, `10_annotated.log:143`; `movw r0,#0xffff` at
`0x008f6238`, `19_contract.log:99` — the value `-1` for `RecStart`). `RecStop` takes
four register arguments plus one byte on the stack (`ldrb.w sb,[r7,#0x28]` at
`0x008f70c4`, `10_annotated.log:468`).

### Guard asymmetry

Four bodies reject a null request pointer and return 2; two do not check at all:

| Body | guard | null result |
| --- | --- | --- |
| `EncOpen` | `cmp r6,#0` at `0x008f6c9a` (`19_contract.log:7`) | `movs r5,#2` at `0x008f6d5e` (`10_annotated.log:92`) |
| `EncStop` | `cmp r5,#0` at `0x008f6ba2` (`19_contract.log:52`) | `movs r5,#2` at `0x008f6c3e` (`10_annotated.log:259`) |
| `EncClose` | `cmp r5,#0` at `0x008f6a9a` (`19_contract.log:74`) | `movs r5,#2` at `0x008f6b40` (`10_annotated.log:373`) |
| `RecStop` | `cmp r6,#0` `0x008f70e2`, `cmp r5,#0` `0x008f70e6` (`19_contract.log:120,121`) | `movs r5,#2` at `0x008f718e` (`10_annotated.log:547`) |
| `EncStart` | none (`19_contract.log:24-43`) | n/a |
| `RecStart` | none (`19_contract.log:91-111`) | n/a |

The bridge call itself is unconditional where a guard exists, and for the four guarded
bodies the `strb ... ,[r4,#4]` busy-flag set and the `bl 0x008f6a3c` drain both sit
between the guard and the `blx` (`19_contract.log:9-14`, `54-59`, `76-81`,
`123-128`). `EncStart` and `RecStart` reach their `blx` directly after the trace with
neither store nor drain (`19_contract.log:30`, `:97`). A nonzero bridge status goes to
the error path and is returned through the exit helper; a zero status returns directly.
`EncStop`, `EncClose`, `EncOpen` and `RecStop` also poll the receiver on the success
path: `EventHandlerWrapper::WaitEvent(-1)` (`0x000fec28`), then
`GetEvtCount` / `RecvEvent` / `ObjMsg::GetParam(0,0x28)` / `Struct::GetVersion` (`==1`)
/ `Struct::GetValue`, and map a nonconforming reply to `0x6001`
(`10_annotated.log:53-73` for `EncOpen`, reply check at `:89`
`0x008f6d54 movw r5,#0x6001`; the same block repeats in `EncStop` from
`10_annotated.log:220` and in `EncClose` from `:331`). `EncStart` and `RecStart`
have no such poll.

## Cold landing pad

Four of the six rows carry a landing pad after the terminating `pop`; only
`0x008f63cc` (`EncStart`) and `0x008f6218` (`RecStart`) do not need one, and both of
those end with a `nop` and no pad (`14_spans.log:9,24`). The pad is
`mov r0,r7` / `blx 0x000ff798` (`MWF::ObjMsg::~ObjMsg`) /
`blx 0x000fee50` (`__cxa_end_cleanup`), reachable only from the `.ARM.exidx` extab
(`14_spans.log:4,14,19,29`; row and second word in `12_exidx_pads.log:2,10,14,22`):

| Body | exidx row | second word | unwinder | pad |
| --- | --- | --- | --- | --- |
| `EncOpen` | `0x012e00d8` | `0x7ff57590` | `extab:0x0123766c` | `0x008f6d7e..0x008f6d88` |
| `EncStart` | `0x012e0098` | `0x809700ab` | inline compact | `nop` only |
| `EncStop` | `0x012e00d0` | `0x7ff57578` | `extab:0x0123764c` | `0x008f6c5e..0x008f6c68` |
| `EncClose` | `0x012e00c8` | `0x7ff5755c` | `extab:0x01237628` | `0x008f6b5c..0x008f6b68` |
| `RecStart` | `0x012e0078` | `0x809700ab` | inline compact | `nop` only |
| `RecStop` | `0x012e00f8` | `0x7ff575f4` | `extab:0x012376f0` | `0x008f71b0..0x008f71bc` |

Published code spans therefore include the pad: 268 / 100 / 236 / 236 / 104 / 260 B,
total 1,204 B (`14_spans.log:3,8,13,18,23,28,32`). After the pad each row continues
with a literal pool whose every word is referenced by an `ldr rX,[pc,#imm` in the code
span (`14_spans.log:5,10,15,20,25,30`, all `every word referenced: True`), so the row
end is not the function end and the pool is not code.

Two tools disagree here, and the disagreement is the finding. The recursive-descent
pass in `07_bodies.py` stops at the first `pop {..,pc}`: for `0x008f6c7c` it reports
"reachable insns 102, highest instruction end 0x008f6d7e"
(`07_bodies.log:3-4`), i.e. 34 B of the row left unexplained. The annotated listing
declares the same bytes `pool/non-code` from `0x008f6d7e`
(`10_annotated.log:118`) while printing them at `:105-117`, where
`0x008f6d7e: mov r0, r7` and `0x008f6d80/0x008f6d84`'s two `blx` are real code and
`0x008f6d88` onward is a linear decode of literal words (`stm r0!,{...}`, `lsls`) that
are not instructions at all. `14_spans.log:4` settles it: the three-instruction pad is
code and the pool begins at `0x008f6d88` (`14_spans.log:5`). The pad is reachable only
through the extab, so neither a "stop at `pop`" rule nor a linear row sweep finds it
correctly.

Literal strings resolved per body (`15_literals.log`):

| Body | trace string | file string | name string |
| --- | --- | --- | --- |
| `EncOpen` | `[EncOpen] Call` (`:4`) and `[SetCallbackForMprLibSync] Call` (`:6`) | `ObjMovieRecorderMprAcsr.cpp` (`:9,13`) | `EncOpen` (`:10,14`) |
| `EncStart` | `[EncStart] Call` (`:20`) | `:23` | `EncStart` (`:24`) |
| `EncStop` | `[EncStop] Call` (`:28`) | `:31,35` | `EncStop` (`:32,36`) |
| `EncClose` | `[EncClose] Call` (`:42`) | `:45,49` | `EncClose` (`:46,50`) |
| `RecStart` | `[RecStart] Call` (`:56`) | `:59` | `RecStart` (`:60`) |
| `RecStop` | `[RecStop] Call Conclusive:%d\n` (`:64`) | `:67,71` | `RecStop` (`:68,72`) |

`EncOpen` additionally calls `MprIf::SetCallbackForMprLibSync` (`0x00104678`,
`libmpr.so`) through the helper at `0x008f6368` before its own bridge: that helper
tests `[this+8]` (`cbnz r3,0x8f63b4`, `16_helper_8f6368.log:7`) and returns 0 without
tracing when it is already nonzero (`movs r5,#0` at `0x008f63b4`,
`16_helper_8f6368.log:32`); otherwise it traces, calls the setter
(`16_helper_8f6368.log:13`), and increments the counter at `[this+8]`
(`ldr r3,[r4,#8]` / `str r3,[r4,#8]`, `16_helper_8f6368.log:33,36`). The `EncOpen` body
then re-runs the same helper with argument 3 and proceeds only when it yields 0
(`10_annotated.log:23-24`: `bl 0x8f6368` then `cbz r0,0x8f6cc6`). The decrement at
`0x008f643c` (`subs r3,#1` at `0x008f6450`, `17_helper_8f643c.log:10`) is called from
`0x008f6cb4` (`10_annotated.log:26`) only on the **nonzero-result path**: `cbz` at
`0x008f6cb0` jumps to `0x008f6cc6` when the retry already returns 0, so `0x008f6cb4`
runs only when the retry returned nonzero, and the helper is then retried again
(`0x008f6cbc`, `10_annotated.log:29`) with the result checked at `0x008f6cc2`
(`bne 0x8f6d64`, `10_annotated.log:31-32`). `EncClose` calls the same decrement at
`0x008f6b3a` (`10_annotated.log:371`).

## Callers

Each row is reached by direct `bl` only, and no relocated pointer word anywhere in the
image holds any of the six row addresses (`08_refs.log:2-18`, every row line ends
`ptr=0`). The callers are inside the recorder state machine, not in these bridges
(`09_caller_rows.log:1-11`):

| Body | caller rows |
| --- | --- |
| `EncOpen` | `0x0090965c` (site `0x00909d24`) |
| `EncStart` | `0x0090965c` (site `0x00909e2c`) |
| `EncStop` | `0x00902928` (`0x00902c96`), `0x0090761c` (`0x00907f7c`) |
| `EncClose` | `0x00902928` (`0x00902cb2`, `0x00902cce`), `0x0090761c` (`0x00907faa`) |
| `RecStart` | `0x009084f8` (`0x00908b88`), `0x0090965c` (`0x0090a2c8`) |
| `RecStop` | `0x008ffaac` (`0x008ffb66`), `0x00902928` (`0x00902d5e`) |

`0x009084f8` and `0x0090965c` are the `ProcSeparateRecStart` and `ProcRecStart` bodies
already read in full in E8568 (`docs/evidence/8568-libobj-o2b-mp4-tags.md`, items 6 and
7 of its per-function reading). Those consumptions are not re-derived or promoted here.

## Counts

- Imports promoted: 6 (`EncOpen`, `EncStart`, `EncStop`, `EncClose`, `RecStart`,
  `RecStop`).
- Bodies read to their last instruction: 6 rows; code 1,204 B total; 4 of the rows
  carry a cold landing pad (`14_spans.log:4,14,19,29`; the other two end in `nop`,
  `:9,24`).
- Bridge call sites: one per import (`02_callsites.log:4,7,10,13,16,19`).
- Caller rows: 5 distinct rows over 11 `bl` sites (`09_caller_rows.log:1-11`).
- Trace strings: 7 distinct `[...] Call` strings resolved (`15_literals.log:4,6,20,
  28,42,56,64`); file string `ObjMovieRecorderMprAcsr.cpp` at 10 sites
  (`15_literals.log:9,13,23,31,35,45,49,59,67,71`).
- Shard `imports`: `LOCATED 437 -> 431`, `DECOMPILED 5 -> 11` (442 unchanged);
  `functions` block 14/0/14/0 and the 9 tags untouched.

## Not claimed

- No runtime behaviour. No original byte was executed; nothing is `SPEC_READY`. The
  actual encoder, encoder state machine, file writer and movie path in `libmpr.so` are
  not observed here — only the libObj.so caller-side request construction and status
  handling.
- No camera, USB, QEMU or emulator run. No `/dev/mem` access.
- `inf-movie-encoder-abi` is not promoted. It is already `DECOMPILED`
  (`E0795:O2B:manifest`) and the `InfMovieEncoder` (413) / `MprAcsr` (244) consumer
  sets remain larger than this slice, per E8546.
- The `EnterRec`, `ExitRec`, `PreRecStart`, `PostRecStop` and `SetMovieRecMode` bridges
  were located (`02_callsites.log:20-35`) but are **not** promoted: their bodies were
  not read in this slice.
- Helpers used but not attributed: `0x009129ac`, `0x00913f30`, `0x00913ea8`,
  `0x009140b2`, `0x008f6a3c`, `0x008f6368`, `0x008f643c`. `0x009140b2` and `0x009129ac`
  are not `.ARM.exidx` row starts (`18_helper_rows.log:6,7`); `0x008f6368`,
  `0x008f643c`, `0x008f6a3c`, `0x00913f30` and `0x00913ea8` are (`18_helper_rows.log:1-5`).
- `[this+4]`, `[this+8]`, `[this+0x24]`, `[this+0x28]`, `[this+0x2c]` and `[this+0x34]`
  are described by the accesses recorded above; the object layout, the concrete class
  and the meaning of the busy byte and the open counter are not established.
- Callers are as the direct-`bl` scan reports them; indirect calls and vtable dispatch
  are not indexed.

## Reproduction

Measured 2026-12-04 at HEAD `d82372484e9ac8ba7fbe812a3e05f9c5965ae7ee` with
CPython 3.15.2 and Capstone 5.0.7. The image hash matched.

```sh
cd /Users/taylptrsn/bionz-x-research
IMG=firmware/extracted_a6400/firmware.tar_unpacked/0700_part_image/dev/nflasha15_unpacked/lib/libObj.so
printf '%s  %s\n' 60ffd2b0f31f4bc139a7c13a4f62c25cdeb6a531ad5ef35df48471e6e36e88b1 "$IMG" | shasum -a 256 -c - | tee artifacts/tests/sl1b/01_image_sha.log
export PYTHONPATH=.
./venv/bin/python artifacts/tests/sl1b/scan_callsites.py 2>&1 | tee artifacts/tests/sl1b/02_callsites.log
./venv/bin/python artifacts/tests/sl1b/03_rows.py      2>&1 | tee artifacts/tests/sl1b/03_rows.log
./venv/bin/python artifacts/tests/sl1b/07_bodies.py    2>&1 | tee artifacts/tests/sl1b/07_bodies.log
./venv/bin/python artifacts/tests/sl1b/08_refs.py      2>&1 | tee artifacts/tests/sl1b/08_refs.log
./venv/bin/python artifacts/tests/sl1b/09_caller_rows.py 2>&1 | tee artifacts/tests/sl1b/09_caller_rows.log
./venv/bin/python artifacts/tests/sl1b/10_annotate.py  > artifacts/tests/sl1b/10_annotated.log 2>&1
./venv/bin/python artifacts/tests/sl1b/14_spans.py     2>&1 | tee artifacts/tests/sl1b/14_spans.log
./venv/bin/python artifacts/tests/sl1b/15_literals.py  2>&1 | tee artifacts/tests/sl1b/15_literals.log
./venv/bin/python artifacts/tests/sl1b/19_contract.py  2>&1 | tee artifacts/tests/sl1b/19_contract.log
```

Every script reads the SHA-checked image and the tracked
`docs/libobj-map/abi-tables.json`; none writes to the image. Deterministic: re-running
the five core scripts reproduced the same spans, literals, guard table and caller rows
on 2026-12-04 (`14_spans.log:32` `total code bytes: 1204`).
