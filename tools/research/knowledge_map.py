"""Knowledge map: subject-indexed summaries of evidence records (stdlib only).

Hand-curated sources live in ``docs/map/sources/<area>.toml``. Each source
declares entities (functions, addresses, devices, modules, problems), claims
about them with an explicit status and evidence references, the current
frontier, hazards, and known documentation drift. This tool validates the
sources against ``docs/evidence/`` and renders:

* ``docs/map/<area>.md``  - one readable page per area;
* ``docs/map/index.json`` - a lookup index (entity, address, evidence ID).

Commands (run from the repository root)::

    python -m tools.research.knowledge_map build      # write generated files
    python -m tools.research.knowledge_map check      # validate, fail on drift
    python -m tools.research.knowledge_map query 0x602b253c
    python -m tools.research.knowledge_map query E0379

The map summarises; evidence records stay authoritative. Retracted and
refuted claims are kept and rendered so they are not re-derived.
"""
from __future__ import annotations

import argparse
import hashlib
import inspect
import json
import os
import posixpath
import re
import sys
import tomllib
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path

from project_paths import PROJECT_ROOT

MAP_DIR_REL = Path("docs") / "map"
SOURCES_DIR_REL = MAP_DIR_REL / "sources"
EVIDENCE_DIR_REL = Path("docs") / "evidence"
INDEX_NAME = "index.json"
SCHEMA_VERSION = 1

ENTITY_KINDS = frozenset({
    "problem", "device", "function", "field", "module", "source",
    "usb-identity", "host", "process", "address", "tool",
})
ACTIVE_STATUSES = ("verified-physical", "verified-offline", "inference", "open")
INACTIVE_STATUSES = ("refuted", "retracted")
CLAIM_STATUSES = frozenset(ACTIVE_STATUSES + INACTIVE_STATUSES)
FRONTIER_STATES = frozenset({
    "blocked-on-user-go", "open", "in-progress", "not-started", "done",
})
STATUS_LABEL = {
    "verified-physical": "PHYSICAL",
    "verified-offline": "OFFLINE",
    "inference": "INFERENCE",
    "open": "OPEN",
    "refuted": "REFUTED",
    "retracted": "RETRACTED",
}

EVIDENCE_FILE_RE = re.compile(r"^(\d{4})[a-z0-9]*-.+\.md$")
EVIDENCE_REF_RE = re.compile(r"^E(\d{4})(?::([a-z0-9-]+))?$")
ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*$")


class MapError(ValueError):
    """Raised when sources are invalid; carries every problem found."""

    def __init__(self, problems: list[str]):
        super().__init__("\n".join(problems))
        self.problems = problems


@dataclass(frozen=True)
class Area:
    name: str
    source: Path
    data: dict


# ----------------------------------------------------------------- evidence

def evidence_catalog(evidence_dir: Path) -> dict[str, list[str]]:
    """Map ``E0386`` to every evidence filename that carries that number."""
    catalog: dict[str, list[str]] = {}
    for path in sorted(evidence_dir.glob("*.md")):
        match = EVIDENCE_FILE_RE.match(path.name)
        if match:
            catalog.setdefault(f"E{match.group(1)}", []).append(path.name)
    for path in sorted(evidence_dir.glob("*/**/*")):
        if not path.is_file() or "__pycache__" in path.parts:
            continue
        rel = path.relative_to(evidence_dir).as_posix()
        catalog[f"doc:{rel}"] = [rel]
    return catalog


def evidence_label(ref: str) -> str:
    """Short link label: the E-ID, or the file stem of a ``doc:`` record."""
    if ref.startswith("doc:"):
        return Path(ref[4:]).stem
    return ref.split(":", 1)[0]


def resolve_evidence(ref: str, catalog: dict[str, list[str]]) -> str:
    """Resolve ``E0468``, ``E0386:retraction`` or ``doc:<path>`` to exactly one file."""
    if ref.startswith("doc:"):
        if ref not in catalog:
            raise LookupError(f"evidence {ref!r} has no record in docs/evidence")
        return catalog[ref][0]
    match = EVIDENCE_REF_RE.match(ref)
    if not match:
        raise LookupError(f"malformed evidence reference {ref!r}")
    eid = f"E{match.group(1)}"
    qualifier = match.group(2)
    names = catalog.get(eid, [])
    if qualifier:
        names = [n for n in names if qualifier in n[4:]]
    if not names:
        raise LookupError(f"evidence {ref!r} has no record in docs/evidence")
    if len(names) > 1:
        raise LookupError(
            f"evidence {ref!r} is ambiguous ({', '.join(names)}); add a ':fragment' qualifier")
    return names[0]


# ------------------------------------------------------------------ records
#
# Every file under docs/evidence/ (except the directory README) must belong to at
# least one area through that area's `records` list. Markdown files are records;
# other files (TSV/JSON/PNG receipts) are attachments. The record index on each area
# page is extracted from the files themselves, so it never paraphrases or drops them.

RECORD_RANGE_RE = re.compile(r"^E(\d{4})-E(\d{4})$")
DATE_RE = re.compile(r"\b(20\d\d-\d\d-\d\d)\b")
CORRECTION_RE = re.compile(r"\b(retract\w*|supersed\w*|withdrawn|correct(?:ion|ed|s)\b|refuted)", re.IGNORECASE)
RECORD_ID_RE = re.compile(r"^(\d{4})")
LOCAL_LINK_RE = re.compile(r"\]\((?!https?:|/|\.\./|#|mailto:)([^)\s]+)\)")
# Any relative link target in a note, including the `../` ones LOCAL_LINK_RE skips.
NOTE_LINK_RE = re.compile(r"\]\((?!https?:|/|#|mailto:)([^)\s]+)\)")
# A Markdown code span: a backtick run closed by an equal-length run.
BACKTICK_RUN_RE = re.compile(r"`+")
CODE_SPAN_RE = re.compile(r"(`+)(?:(?!\1).)+?\1", re.DOTALL)
# Characters the note extractor treats as heading/emphasis/list decoration at the edges.
NOTE_STRIP_CHARS = "#*->` \t"
# A wrapped note continues while it does not end a sentence or a closed construct.
NOTE_TERMINAL = ".;:!?)\"'"
# A line that opens a new Markdown block is never a continuation of a note.
NOTE_BLOCK_RE = re.compile(r"^\s*(?:#{1,6}\s|[-*+]\s|\d+[.)]\s|\||>|```|---)")
# Cap for one rendered correction-notes cell.
NOTE_LIMIT = 220
# UTF-8 punctuation that some records store double-encoded (shown only in extracted titles).
MOJIBAKE = {"â€”": "—", "â€“": "–", "â†’": "→"}

# --- frozen debt baselines -------------------------------------------------
#
# The map grew with per-area claim numbering: `C01` is the first claim of *every*
# area, so one id names many different statements. Claims are referenced inside
# their own area only (`superseded_by` and `entities` never cross), so this is
# debt, not breakage: renaming 1600 references would be a separate mechanical
# change. `check` fails only on a reuse that is *not* listed here, so a new
# collision cannot be introduced, and a deliberate fix can only shrink the list.
#
# `shared_claim_ids` maps "sorted area names" -> space-separated claim ids reused
# by exactly that set of areas. Regenerate it with `python -m
# tools.research.knowledge_map debt` after a rename; never widen it by hand.
SHARED_CLAIM_IDS: dict[str, str] = {
    "a6000-emulator,a6400a-acquisition,bionz-xr,firmware-dumps,ghidra-a6700,hardware-live,imaging-pipeline,l2-kernel-boot,l3-userspace,menu-touch-ui,mods,native-debugger,platform-multidevice,qemu-a6400,qemu-a6700,storage-sd-backup,usb-composite,usb-emulated,usb-ep0,wifi-and-remote":
        "C01 C02 C03 C04 C05",
    "a6000-emulator,a6400a-acquisition,firmware-dumps,ghidra-a6700,hardware-live,imaging-pipeline,l2-kernel-boot,l3-userspace,menu-touch-ui,mods,native-debugger,platform-multidevice,qemu-a6400,qemu-a6700,storage-sd-backup,usb-composite,usb-emulated,usb-ep0,wifi-and-remote":
        "C06 C07 C08 C09",
    "a6000-emulator,a6400a-acquisition,firmware-dumps,ghidra-a6700,hardware-live,imaging-pipeline,l2-kernel-boot,l3-userspace,menu-touch-ui,mods,native-debugger,platform-multidevice,qemu-a6400,qemu-a6700,usb-composite,usb-emulated,usb-ep0,wifi-and-remote":
        "C10 C11",
    "a6000-emulator,firmware-dumps,ghidra-a6700,hardware-live,imaging-pipeline,l2-kernel-boot,l3-userspace,menu-touch-ui,mods,native-debugger,platform-multidevice,qemu-a6400,qemu-a6700,usb-composite,usb-emulated,usb-ep0":
        "C12",
    "a6000-emulator,hardware-live,l2-kernel-boot,l3-userspace,platform-multidevice,qemu-a6400,usb-composite,usb-emulated,usb-ep0,wifi-and-remote":
        "R01",
    "firmware-dumps,ghidra-a6700,hardware-live,imaging-pipeline,l2-kernel-boot,l3-userspace,menu-touch-ui,mods,native-debugger,platform-multidevice,qemu-a6400,qemu-a6700,usb-composite,usb-emulated,usb-ep0":
        "C13",
    "ghidra-a6700,hardware-live,imaging-pipeline,l2-kernel-boot,l3-userspace,menu-touch-ui,mods,platform-multidevice,qemu-a6400,qemu-a6700,usb-composite,usb-emulated,usb-ep0":
        "C14",
    "ghidra-a6700,hardware-live,imaging-pipeline,l2-kernel-boot,l3-userspace,menu-touch-ui,mods,platform-multidevice,qemu-a6400,qemu-a6700,usb-composite,usb-ep0":
        "C15 C16 C17 C18 C19 C20 C21",
    "ghidra-a6700,hardware-live,imaging-pipeline,l2-kernel-boot,l3-userspace,menu-touch-ui,mods,qemu-a6400,qemu-a6700,usb-composite,usb-ep0":
        "C22 C23 C24 C25 C26",
    "hardware-live,imaging-pipeline,l2-kernel-boot,l3-userspace,menu-touch-ui,mods,qemu-a6400,qemu-a6700,usb-composite,usb-ep0":
        "C27 C28 C29",
    "hardware-live,imaging-pipeline,l2-kernel-boot,l3-userspace,mods,qemu-a6400,qemu-a6700,usb-composite,usb-ep0":
        "C30 C31 C32 C33 C34",
    "hardware-live,imaging-pipeline,l2-kernel-boot,l3-userspace,mods,qemu-a6400,qemu-a6700,usb-ep0":
        "C35 C36 C37 C38 C39 C40 C41 C43 C44 C45 C46 C47",
    "hardware-live,imaging-pipeline,l3-userspace,mods,qemu-a6400,qemu-a6700":
        "C49 C50 C51",
    "hardware-live,imaging-pipeline,l3-userspace,mods,qemu-a6400,qemu-a6700,usb-ep0":
        "C48",
    "hardware-live,imaging-pipeline,l3-userspace,qemu-a6400,qemu-a6700":
        "C52 C53 C54 C55 C56 C57 C58 C59 C60 C61 C62 C63 C65 C66",
    "hardware-live,l3-userspace,qemu-a6400,qemu-a6700":
        "C64",
    "imaging-pipeline,l2-kernel-boot,l3-userspace,mods,qemu-a6400,qemu-a6700,usb-ep0":
        "C42",
    "imaging-pipeline,l3-userspace":
        "C0812 C0812-2",
    "imaging-pipeline,l3-userspace,qemu-a6400,qemu-a6700":
        "C67 C68",
    "imaging-pipeline,qemu-a6400":
        "C141 C142 C144 C145 C146 C147 C150 C152 C153 C154 C155 C157 C161 C167 C168 C169 C175 C182 C183 C184 C186 C189 C190 C191 C192 C193 C195 C199 C201 C205 C207 C211 C214 C217 C219 C220 C221 C225 C227 C228 C231 C232 C233 C236 C238 C239 C242 C243 C244 C245 C246 C248 C249 C252 C253 C254 C255 C256 C258 C259 C260 C262 C263 C264 C265 C266 C267 C269 C270 C271 C272 C273 C274 C275 C276 C277 C278 C279 C280 C281 C282 C283 C284 C285 C286 C287 C288 C289 C290 C291 C292 C293 C295 C296 C298 C299 C300 C301 C302 C303 C304 C305 C307 C308 C309 C310 C311 C312 C313 C314 C315 C316 C317 C318 C319 C320 C321 C322 C323 C324 C325 C326 C327 C328 C329 C330 C331 C332 C333 C334 C335 C336 C337 C339 C340 C341 C342 C343 C345 C346 C348 C350 C351 C352 C353 C354 C355 C356 C363 C364 C366 C367 C368 C369 C370 C371 C372 C374 C375 C377 C378 C380 C381 C382 C383 C384 C386 C387 C388 C389 C390 C391 C392 C393 C394 C396 C397 C399 C400 C401 C408 C409 C412 C413 C414 C416 C417 C418 C419 C420 C421 C422 C423 C424 C425 C426 C427 C428 C429 C430 C431 C432 C433 C434 C435 C436 C437 C438 C439 C440 C441 C442 C443 C444 C445 C446 C447 C448 C449 C450 C451 C452 C453 C454 C455 C457 C458 C459 C460 C461 C462 C463 C464 C465 C466 C468 C469 C470 C471 C472 C473 C474 C476 C477 C478 C481 C482 C484 C485 C486 C487 C489 C490 C491 C492 C493 C495 C2591 C2592 C2593 C2594 C2595 C2596 C2597 C2598 C2599 C2600 C2601 C2602 C2603 C2604 C2606 C2607 C2608 C2609 C2610 C2611 C2612 C2613 C2614 C2615 C2616 C2617 C2618 C2619 C2620 C2622 C2623 C2628 C2629 C2630 C2633 C2634 C2635 C2636 C2637 C2639 C2640 C2641 C2642 C2643 C2645 C2646 C2647 C2648 C2649 C2650 C2651 C2654 C2655 C2656 C2657 C2658 C2659 C2660 C2661 C2662 C2663 C2664 C2665 C2666 C2667 C2668 C2669 C7939 C7940 C7941 C7943",
    "imaging-pipeline,qemu-a6400,qemu-a6700":
        "C69 C70 C71 C72 C73 C74 C75 C76 C77 C78 C79 C80 C81 C82 C83 C84 C85 C86 C87 C88 C89 C90 C91 C92 C93 C94 C95 C96 C97 C98 C99 C100 C101 C102 C103 C104 C105 C106 C107 C108 C109 C110 C111 C113 C114 C115 C116 C117 C118 C119 C120 C121 C122 C123 C124 C126 C127 C130 C131 C132 C135 C136 C138 C139",
    "imaging-pipeline,qemu-a6700":
        "C995",
    "l2-kernel-boot,l3-userspace,qemu-a6400,usb-composite,usb-emulated,usb-ep0":
        "R02",
    "l2-kernel-boot,l3-userspace,qemu-a6400,usb-ep0":
        "R03 R04 R05",
    "l2-kernel-boot,qemu-a6400,usb-ep0":
        "R06",
    "l2-kernel-boot,usb-ep0":
        "R07 R08 R09 R10",
    "l3-userspace,qemu-a6700":
        "C8543 C8544 C8545 C8546 C8547 C8548 C8549 C8550 C8551 C8552",
    "mods,platform-multidevice":
        "C9106",
    "mods,qemu-a6700":
        "C997 C998",
    "qemu-a6400,qemu-a6700":
        "C112 C125 C128 C129 C133 C134 C137 C977 C978 C979 C980 C981 C982 C983 C984 C1201 C1202 C1203 C1204 C1205 C1211 C1212 C8862 C8863 C8864 C8865 C8866 C8867 C8868",
}

# Rendered rows whose source text already carries an odd number of backticks before this
# check existed. Measured empty at TOOL-1 (2026-12-04) after the C8529 source repair: the
# note extraction, truncation and the span-aware claim text now balance, and fenced code
# blocks are skipped by the check itself rather than frozen here. A new odd row fails.
ODD_BACKTICK_BASELINE: dict[str, list[int]] = {}


def evidence_files(evidence_dir: Path) -> list[str]:
    """Every evidence file as a path relative to docs/evidence (README excluded)."""
    # os.walk yields files directly; no per-file stat or Path arithmetic (called once per area).
    found: list[str] = []
    for root, dirs, names in os.walk(evidence_dir):
        dirs[:] = [name for name in dirs if name != "__pycache__"]
        prefix = Path(root).relative_to(evidence_dir).as_posix()
        prefix = "" if prefix == "." else prefix + "/"
        found.extend(prefix + name for name in names)
    return sorted(name for name in found if name != "README.md")


def _file_number(rel: str) -> int | None:
    if "/" in rel:
        return None
    match = RECORD_ID_RE.match(rel)
    return int(match.group(1)) if match else None


def expand_records(entries, files: list[str], catalog: dict[str, list[str]]) -> tuple[set[str], list[str]]:
    """Expand ``records`` entries to files; return (files, problems).

    Entry forms: ``E0001-E0055`` (every file numbered in the range), ``E0386:runb16`` or
    ``E0468`` (one record, via resolve_evidence), ``path/glob*`` (files under
    docs/evidence), and any of those prefixed with ``-`` to exclude.
    """
    import fnmatch

    chosen: set[str] = set()
    problems: list[str] = []
    for raw in _as_list(entries):
        entry = str(raw)
        exclude = entry.startswith("-")
        body = entry[1:] if exclude else entry
        span = RECORD_RANGE_RE.match(body)
        if span:
            low, high = int(span.group(1)), int(span.group(2))
            found = {f for f in files if (n := _file_number(f)) is not None and low <= n <= high
                     and f.endswith(".md")}
        elif body.startswith("E"):
            try:
                found = {resolve_evidence(body, catalog)}
            except LookupError as exc:
                problems.append(f"records entry {entry!r}: {exc}")
                continue
        else:
            found = {f for f in files if fnmatch.fnmatchcase(f, body)}
        if not found:
            problems.append(f"records entry {entry!r} matches no evidence file")
        if exclude:
            chosen -= found
        else:
            chosen |= found
    return chosen, problems


def _read_text(path: Path) -> str:
    raw = path.read_bytes()
    try:
        return raw.decode("utf-8")
    except UnicodeDecodeError:
        return raw.decode("cp1252", errors="replace")


@dataclass(frozen=True)
class RecordInfo:
    file: str
    label: str
    title: str
    date: str
    corrections: tuple[str, ...]


def record_info(evidence_dir: Path, rel: str) -> RecordInfo:
    """Title, date and correction notes extracted verbatim from one evidence file."""
    if not rel.endswith(".md"):
        return _record_info_from_text(rel, "")
    return _record_info_from_text(rel, _read_text(evidence_dir / rel))


def _decode(raw: bytes) -> str:
    try:
        return raw.decode("utf-8")
    except UnicodeDecodeError:
        return raw.decode("cp1252", errors="replace")


def _open_spans(text: str) -> list[str]:
    """Backtick runs that are still open as code-span delimiters in ``text``.

    Mirrors CommonMark: a run of backticks closes the nearest open run of the same
    length. Used to keep extraction and truncation from splitting a span.
    """
    open_runs: list[str] = []
    for run in BACKTICK_RUN_RE.findall(text):
        if open_runs and len(run) == len(open_runs[-1]):
            open_runs.pop()
        else:
            open_runs.append(run)
    return open_runs


def _strip_note_markup(text: str) -> str:
    """Strip heading/emphasis/list decoration at the edges without touching code spans.

    The old extractor ran ``str.strip('#*->` ')`` over the whole line, so a note that
    started with a code span lost its leading delimiter and left an odd backtick behind.
    The verified shape is ``docs/evidence/0387-own-code-and-uvc-descriptor-audit.md``,
    whose raw line starts ``` `vmlinux`/DWC3 disassembly... ``` and used to render as
    ``` vmlinux`/DWC3 disassembly... ``` (one open run); the span-aware strip keeps the
    opener and closes the span. Of the 342 correction notes the old pipeline extracted
    as damaged, 54 lost a delimiter this way; the remaining 288 were cut mid-span by the
    220-character cap, which ``_truncate_note`` now closes. Only text outside the
    outermost spans is stripped; spans pass through verbatim.
    """
    spans = list(CODE_SPAN_RE.finditer(text))
    if not spans:
        return text.strip(NOTE_STRIP_CHARS)
    first, last = spans[0].start(), spans[-1].end()
    return (text[:first].lstrip(NOTE_STRIP_CHARS) + text[first:last]
            + text[last:].rstrip(NOTE_STRIP_CHARS))


def _note_lines(lines: list[str], start: int) -> tuple[str, int]:
    """One correction line plus its wrapped continuations, joined; returns (note, last index).

    Wrapped prose used to lose everything after the first physical line. A line joins
    while the note so far has not ended a sentence and the next line is not blank and
    does not open a new Markdown block; at most four lines are joined.
    """
    parts = [_strip_note_markup(lines[start])]
    index = start
    while index + 1 < len(lines) and len(parts) < 4:
        following = lines[index + 1]
        tail = following.strip()
        if not tail or NOTE_BLOCK_RE.match(following):
            break
        if parts[-1].rstrip().endswith(tuple(NOTE_TERMINAL)):
            break
        index += 1
        parts.append(_strip_note_markup(following))
    return _one_line(" ".join(parts)), index


def _truncate_note(text: str, limit: int = NOTE_LIMIT) -> str:
    """Cut at the cap without leaving a code span open; ``…`` marks the cut.

    A cut that lands inside a span either closes the span (when its opening delimiter
    is the innermost one) or drops the empty opener, so a rendered cell never carries
    an odd backtick. Text at or below the cap is returned unchanged.
    """
    if len(text) <= limit:
        return text
    cut = limit
    while 0 < cut < len(text) and text[cut - 1] == "`" and text[cut] == "`":
        cut -= 1  # never split a backtick run
    head = text[:cut].rstrip()
    for _attempt in range(4):
        open_runs = _open_spans(head)
        if not open_runs:
            break
        opener = open_runs[-1]
        if head.endswith(opener):
            head = head[:-len(opener)].rstrip()  # the span had no content before the cut
        else:
            head += opener  # close the open span at the cut
    else:  # pathological nesting: keep only the text before the first delimiter
        head = head.split("`", 1)[0].rstrip()
    return head + "…"


def _rebase_note_links(note: str, rel: str) -> str:
    """Point every relative link in a note at the evidence file's real location.

    A record's links are written relative to that record's own directory. The rendered
    page lives in ``docs/map/``, so a note link must become ``../evidence/<record dir>/<target>``.
    The old extractor only rebased plain same-directory targets and left ``../`` links alone,
    which happened to be invisible because a wrapped note kept just its first physical line.
    Joining wrapped lines (``_note_lines``) surfaces them, so normalise all of them here:
    resolve against the record directory, then make the path relative to ``docs/evidence``.
    """
    record_dir = Path(rel).parent.as_posix()
    record_dir = "" if record_dir == "." else record_dir + "/"
    prefix = "../evidence/"

    def fix(match: re.Match) -> str:
        target = match.group(1)
        if target.startswith("/"):
            return match.group(0)  # already repository-absolute
        path_part, separator, fragment = target.partition("#")
        if not path_part:
            return match.group(0)  # a bare fragment stays on this page
        resolved = posixpath.normpath(record_dir + path_part)
        if resolved == ".." or resolved.startswith("../"):
            # The target escapes docs/evidence. Keep the author's spelling: guessing would
            # invent a path the record never wrote.
            return match.group(0)
        if resolved.startswith("evidence/"):
            # The author already wrote the path against docs/ (a `../evidence/...` link),
            # so the render only needs one `../` to reach docs/.
            return f"](../{resolved}{separator}{fragment})"
        return f"]({prefix}{resolved}{separator}{fragment})"

    return NOTE_LINK_RE.sub(fix, note)


def _record_info_from_text(rel: str, text: str) -> RecordInfo:
    number = _file_number(rel)
    label = f"E{number:04d}" if number is not None else Path(rel).name
    if not rel.endswith(".md"):
        return RecordInfo(rel, label, "attachment", "", ())
    lines = text.splitlines()
    title = next((line.lstrip("#").strip() for line in lines if line.startswith("#")), rel)
    for broken, fixed in MOJIBAKE.items():
        title = title.replace(broken, fixed)
    title = re.sub(r"^(?:E|Evidence(?: Record)?\s*)?0*\d{1,4}[a-z0-9]*\s*[:\-—–�]+\s*", "", title)
    date = next((m.group(1) for line in lines[:15] if (m := DATE_RE.search(line))), "")
    if not date:
        found = DATE_RE.search(rel)
        date = found.group(1) if found else ""
    notes = []
    index = 1
    while index < len(lines) and len(notes) < 2:
        line = lines[index]
        if CORRECTION_RE.search(line):
            note, index = _note_lines(lines, index)
            notes.append(_rebase_note_links(note, rel))
        index += 1
    return RecordInfo(rel, label, _one_line(title), date, tuple(notes))


CACHE_REL = Path("artifacts") / "cache" / "knowledge-map" / "record-info.json"
USE_CACHE = True  # cleared by --no-cache


def _cache_version() -> str:
    """Identity of the extraction code: any edit to it or its patterns invalidates the cache."""
    parts = (inspect.getsource(_record_info_from_text), inspect.getsource(_decode),
             inspect.getsource(_strip_note_markup), inspect.getsource(_note_lines),
             inspect.getsource(_truncate_note), inspect.getsource(_rebase_note_links),
             DATE_RE.pattern, CORRECTION_RE.pattern, LOCAL_LINK_RE.pattern, NOTE_LINK_RE.pattern,
             CODE_SPAN_RE.pattern, BACKTICK_RUN_RE.pattern, NOTE_BLOCK_RE.pattern,
             NOTE_STRIP_CHARS, NOTE_TERMINAL, str(NOTE_LIMIT), repr(sorted(MOJIBAKE.items())))
    return hashlib.sha256("\0".join(parts).encode("utf-8")).hexdigest()


def record_infos(evidence_dir: Path, rels, cache_path: Path | None = None) -> dict[str, RecordInfo]:
    """``record_info`` for each distinct file once, on a small thread pool.

    A record listed under several areas used to be read once per area. Extraction is cached per
    file under ``artifacts/cache/knowledge-map/`` (git-ignored), keyed by the SHA-256 of the file
    bytes plus a hash of the extraction code; every file is still read and hashed on each run, so
    an edited record can never be served from a stale entry. ``--no-cache`` bypasses it.
    """
    ordered = sorted(set(rels))
    version = _cache_version()
    path = cache_path if cache_path is not None else evidence_dir.parents[1] / CACHE_REL
    stored: dict = {}
    if USE_CACHE:
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
            if data.get("version") == version:
                stored = data.get("records", {})
        except (OSError, ValueError, AttributeError):
            stored = {}

    def one(rel: str):
        if not rel.endswith(".md"):
            return rel, None, record_info(evidence_dir, rel)
        raw = (evidence_dir / rel).read_bytes()
        digest = hashlib.sha256(raw).hexdigest()
        hit = stored.get(rel) if USE_CACHE else None
        if isinstance(hit, dict) and hit.get("sha256") == digest:
            return rel, digest, RecordInfo(rel, hit["label"], hit["title"], hit["date"],
                                           tuple(hit["corrections"]))
        return rel, digest, _record_info_from_text(rel, _decode(raw))

    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(one, ordered))
    infos = {rel: info for rel, _digest, info in results}
    if USE_CACHE:
        fresh = {rel: {"sha256": digest, "label": info.label, "title": info.title, "date": info.date,
                       "corrections": list(info.corrections)}
                 for rel, digest, info in results if digest is not None}
        if fresh != stored:
            try:
                path.parent.mkdir(parents=True, exist_ok=True)
                tmp = path.with_name(f"{path.name}.{os.getpid()}.tmp")
                tmp.write_text(json.dumps({"version": version, "records": fresh}, sort_keys=True),
                               encoding="utf-8")
                os.replace(tmp, path)
            except OSError:
                pass  # the cache is an optimisation only
    return infos


def unassigned_records(root: Path, areas: list["Area"]) -> list[str]:
    evidence_dir = root / EVIDENCE_DIR_REL
    files = evidence_files(evidence_dir)
    catalog = evidence_catalog(evidence_dir)
    assigned: set[str] = set()
    for area in areas:
        chosen, _ = expand_records(area.data.get("meta", {}).get("records"), files, catalog)
        assigned |= chosen
    return [f for f in files if f not in assigned]


# ------------------------------------------------------------------ loading

TOML_CACHE_REL = Path("artifacts") / "cache" / "knowledge-map" / "sources.json"


def _json_roundtrips(data) -> bool:
    try:
        return json.loads(json.dumps(data)) == data
    except (TypeError, ValueError):
        return False


def load_areas(sources_dir: Path) -> list[Area]:
    """Parse every map source. Parsed TOML is cached as JSON keyed by the SHA-256 of the file.

    Only the real ``docs/map/sources`` directory uses the cache, which lives under git-ignored
    ``artifacts/``. A file whose parsed value does not survive a JSON round trip unchanged (for
    example one holding TOML dates) is parsed on every run. ``--no-cache`` bypasses the cache.
    """
    paths = sorted(sources_dir.glob("*.toml"))
    cache_path = None
    if USE_CACHE and sources_dir.parts[-3:] == SOURCES_DIR_REL.parts:
        cache_path = sources_dir.parents[2] / TOML_CACHE_REL
    stored: dict = {}
    if cache_path is not None:
        try:
            loaded = json.loads(cache_path.read_text(encoding="utf-8"))
            if loaded.get("tomllib") == sys.version:
                stored = loaded.get("files", {})
        except (OSError, ValueError, AttributeError):
            stored = {}
    areas, fresh = [], {}
    for path in paths:
        raw = path.read_bytes()
        digest = hashlib.sha256(raw).hexdigest()
        hit = stored.get(path.name)
        if isinstance(hit, dict) and hit.get("sha256") == digest:
            data = hit["data"]
        else:
            data = tomllib.loads(raw.decode("utf-8"))
        if cache_path is not None and _json_roundtrips(data):
            fresh[path.name] = {"sha256": digest, "data": data}
        areas.append(Area(name=path.stem, source=path, data=data))
    if cache_path is not None and fresh != stored:
        try:
            cache_path.parent.mkdir(parents=True, exist_ok=True)
            tmp = cache_path.with_name(f"{cache_path.name}.{os.getpid()}.tmp")
            tmp.write_text(json.dumps({"tomllib": sys.version, "files": fresh}), encoding="utf-8")
            os.replace(tmp, cache_path)
        except OSError:
            pass  # the cache is an optimisation only
    return areas


def _as_list(value) -> list:
    return list(value) if isinstance(value, list) else []


def validate_area(area: Area, catalog: dict[str, list[str]], root: Path) -> list[str]:
    problems: list[str] = []
    where = area.source.name
    data = area.data
    meta = data.get("meta", {})
    for key in ("area", "title", "scope", "evidence_span", "reviewed"):
        if not isinstance(meta.get(key), str) or not meta.get(key).strip():
            problems.append(f"{where}: meta.{key} is required")
    if meta.get("area") and meta.get("area") != area.name:
        problems.append(f"{where}: meta.area {meta.get('area')!r} must equal the file stem")

    entities = {e.get("id"): e for e in _as_list(data.get("entity"))}
    claims = {c.get("id"): c for c in _as_list(data.get("claim"))}
    seen: set[str] = set()
    for table in ("entity", "claim", "frontier", "hazard"):
        for item in _as_list(data.get(table)):
            item_id = item.get("id")
            if not isinstance(item_id, str) or not ID_RE.match(item_id):
                problems.append(f"{where}: {table} has invalid id {item_id!r}")
                continue
            if item_id in seen:
                problems.append(f"{where}: duplicate id {item_id!r}")
            seen.add(item_id)

    def check_evidence(owner: str, refs, required: bool = True) -> None:
        refs = _as_list(refs)
        if required and not refs:
            problems.append(f"{where}: {owner} cites no evidence")
        for ref in refs:
            try:
                resolve_evidence(ref, catalog)
            except LookupError as exc:
                problems.append(f"{where}: {owner}: {exc}")

    def check_entities(owner: str, refs) -> None:
        for ref in _as_list(refs):
            if ref not in entities:
                problems.append(f"{where}: {owner} references unknown entity {ref!r}")

    for eid, entity in entities.items():
        if entity.get("kind") not in ENTITY_KINDS:
            problems.append(f"{where}: entity {eid} has unknown kind {entity.get('kind')!r}")
        for key in ("name", "summary"):
            if not isinstance(entity.get(key), str) or not entity.get(key).strip():
                problems.append(f"{where}: entity {eid} needs {key}")
        check_entities(f"entity {eid}.related", entity.get("related"))

    for cid, claim in claims.items():
        status = claim.get("status")
        if status not in CLAIM_STATUSES:
            problems.append(f"{where}: claim {cid} has unknown status {status!r}")
        if not isinstance(claim.get("text"), str) or not claim.get("text").strip():
            problems.append(f"{where}: claim {cid} needs text")
        if not _as_list(claim.get("entities")):
            problems.append(f"{where}: claim {cid} names no entity")
        check_entities(f"claim {cid}", claim.get("entities"))
        check_evidence(f"claim {cid}", claim.get("evidence"))
        successor = claim.get("superseded_by")
        if successor:
            if status in ACTIVE_STATUSES:
                problems.append(
                    f"{where}: claim {cid} is {status} but has superseded_by; mark it retracted or refuted")
            target = claims.get(successor)
            if target is None:
                problems.append(f"{where}: claim {cid} superseded_by unknown claim {successor!r}")
            elif target.get("status") not in ACTIVE_STATUSES:
                problems.append(
                    f"{where}: claim {cid} superseded_by {successor}, which is itself inactive")

    for entity_id in entities:
        if not any(entity_id in _as_list(c.get("entities")) for c in claims.values()) \
                and not any(entity_id in _as_list(f.get("entities"))
                            for f in _as_list(data.get("frontier"))):
            problems.append(f"{where}: entity {entity_id} has no claim or frontier item")

    for item in _as_list(data.get("frontier")):
        fid = item.get("id")
        if item.get("state") not in FRONTIER_STATES:
            problems.append(f"{where}: frontier {fid} has unknown state {item.get('state')!r}")
        for key in ("title", "next"):
            if not isinstance(item.get(key), str) or not item.get(key).strip():
                problems.append(f"{where}: frontier {fid} needs {key}")
        check_entities(f"frontier {fid}", item.get("entities"))
        check_evidence(f"frontier {fid}", item.get("evidence"))

    for item in _as_list(data.get("hazard")):
        hid = item.get("id")
        for key in ("title", "effect", "rule"):
            if not isinstance(item.get(key), str) or not item.get(key).strip():
                problems.append(f"{where}: hazard {hid} needs {key}")
        check_evidence(f"hazard {hid}", item.get("evidence"))

    for item in _as_list(data.get("drift")):
        doc = item.get("doc", "")
        if not doc or not (root / doc).is_file():
            problems.append(f"{where}: drift entry names missing document {doc!r}")

    evidence_dir = root / EVIDENCE_DIR_REL
    files = evidence_files(evidence_dir)
    chosen, record_problems = expand_records(data.get("meta", {}).get("records"), files, catalog)
    problems.extend(f"{where}: {problem}" for problem in record_problems)
    deep, deep_problems = expand_records(data.get("meta", {}).get("deep_reviewed"), files, catalog)
    problems.extend(f"{where}: deep_reviewed {problem}" for problem in deep_problems)
    problems.extend(f"{where}: deep_reviewed names {rel}, which is not in this area's records"
                    for rel in sorted(deep - chosen))
    return problems


def cross_area_claim_problems(areas: list[Area], baseline: dict[str, str] | None = None) -> list[str]:
    """Reject a claim id reused across areas unless the frozen debt baseline lists it.

    ``validate_area`` only sees one area, so the same claim id could otherwise label two
    unrelated statements in two pages (``query C495`` then answers twice). Reuse that
    predates this check is frozen in ``SHARED_CLAIM_IDS``; a new one names both files.
    Entities, frontier items and hazards are not checked: the rendered pages anchor them
    per area and no field cross-references them between areas, so reuse is not ambiguous
    there today (see the baseline note).
    """
    frozen = SHARED_CLAIM_IDS if baseline is None else baseline
    owners: dict[str, list[str]] = {}
    for area in areas:
        for claim in _as_list(area.data.get("claim")):
            cid = claim.get("id")
            if isinstance(cid, str) and ID_RE.match(cid):
                owners.setdefault(cid, []).append(area.source.stem)
    # The baseline is keyed by the exact set of areas, so a *new* area joining an already
    # shared id is a new collision too: the id alone must never excuse it.
    known = {cid: set(key.split(",")) for key, ids in frozen.items() for cid in ids.split()}
    problems: list[str] = []
    for cid, files in sorted(owners.items()):
        if len(files) < 2:
            continue
        if known.get(cid) == set(files):
            continue
        named = ", ".join(f"{name}.toml" for name in sorted(files))
        problems.append(f"claim {cid} is defined in more than one area: {named}")
    return problems


def odd_backtick_problems(rendered: list[tuple[str, str]], baseline: dict | None = None) -> list[str]:
    """Flag rendered rows that leave a backtick run open (a Markdown code span split in two).

    Extraction keeps note text verbatim, so an unbalanced run would silently italicise or
    swallow the rest of the page. ``check`` fails on such a row unless it is frozen in
    ``ODD_BACKTICK_BASELINE`` as a hand-authored source defect awaiting repair. Fenced
    code blocks are skipped: their own delimiter lines are legitimately unbalanced.
    """
    frozen = ODD_BACKTICK_BASELINE if baseline is None else baseline
    known = {(path, line) for path, lines in frozen.items() for line in lines}
    problems: list[str] = []
    for path, text in rendered:
        fenced = False
        for number, line in enumerate(text.splitlines(), 1):
            if line.lstrip().startswith("```"):
                fenced = not fenced
                continue
            if fenced or not _open_spans(line) or (path, number) in known:
                continue
            problems.append(f"{path}:{number}: odd backtick run (code span left open)")
    return problems


# ---------------------------------------------------------------- rendering

def _one_line(text: str) -> str:
    return " ".join(str(text).split())


def _cell(text: str) -> str:
    return _one_line(text).replace("|", r"\|")


def _evidence_links(refs, catalog: dict[str, list[str]]) -> str:
    links = []
    for ref in _as_list(refs):
        name = resolve_evidence(ref, catalog)
        label = evidence_label(ref)
        links.append(f"[{label}](../evidence/{name})")
    return ", ".join(links)


def _anchor(item_id: str) -> str:
    return re.sub(r"[^a-z0-9-]", "-", item_id.lower())


def render_area(area: Area, catalog: dict[str, list[str]], records: list[RecordInfo] | None = None,
                deep: set[str] | None = None) -> str:
    data = area.data
    meta = data["meta"]
    entities = _as_list(data.get("entity"))
    claims = _as_list(data.get("claim"))
    claim_by_id = {c["id"]: c for c in claims}
    out: list[str] = []
    add = out.append

    add(f"# Knowledge map: {meta['title']}")
    add("")
    add(f"<!-- Generated by `python -m tools.research.knowledge_map build` from "
        f"`{SOURCES_DIR_REL.as_posix()}/{area.source.name}`. Do not edit by hand. -->")
    add("")
    add(f"- **Scope:** {_one_line(meta['scope'])}")
    if meta.get("body"):
        add(f"- **Target:** {_one_line(meta['body'])}")
    add(f"- **Evidence span:** {meta['evidence_span']}; last reviewed {meta['reviewed']}.")
    if records:
        md_records = [info for info in records if info.file.endswith(".md")]
        done = sum(1 for info in md_records if info.file in (deep or set()))
        add(f"- **Deep review:** {done} of {len(md_records)} records read in full and checked claim by "
            "claim ([curation plan](CURATION_PLAN.md)); the rest are curated from titles, lead "
            "paragraphs and consolidated documents.")
    if meta.get("not_covered"):
        add(f"- **Not covered here:** {_one_line(meta['not_covered'])}")
    add("- **Status legend:** PHYSICAL = observed on the camera/host; OFFLINE = disassembly, "
        "Unicorn or static proof; INFERENCE = argued from evidence, not observed directly; "
        "RETRACTED/REFUTED = do not rely on, kept to prevent re-derivation.")
    add("")
    add("The evidence records are authoritative; follow the links before acting on a claim.")
    add("")

    frontier = _as_list(data.get("frontier"))
    if frontier:
        add("## Frontier")
        add("")
        for item in frontier:
            add(f"### <a id=\"{_anchor(item['id'])}\"></a>{item['id']} - {item['title']}")
            add("")
            add(f"- **State:** `{item['state']}`")
            if item.get("candidate"):
                add(f"- **Candidate:** {_one_line(item['candidate'])}")
            if item.get("verified"):
                add(f"- **Verified so far:** {_one_line(item['verified'])}")
            if item.get("preflight"):
                add(f"- **Preflight:** {_one_line(item['preflight'])}")
            add(f"- **Next:** {_one_line(item['next'])}")
            if item.get("read_in_result"):
                add(f"- **Read in the result:** {_one_line(item['read_in_result'])}")
            for hypothesis in _as_list(item.get("hypotheses")):
                add(f"- {_one_line(hypothesis)}")
            add(f"- **Evidence:** {_evidence_links(item.get('evidence'), catalog)}")
            add("")

    hazards = _as_list(data.get("hazard"))
    if hazards:
        add("## Hazards (read before any camera run)")
        add("")
        add("| ID | Hazard | Effect | Rule | Evidence |")
        add("| --- | --- | --- | --- | --- |")
        for item in hazards:
            add(f"| <a id=\"{_anchor(item['id'])}\"></a>{item['id']} | {_cell(item['title'])} | "
                f"{_cell(item['effect'])} | {_cell(item['rule'])} | "
                f"{_evidence_links(item.get('evidence'), catalog)} |")
        add("")

    addressed = [e for e in entities if e.get("address")]
    if addressed:
        add("## Address lookup")
        add("")
        add("| Address | Entity |")
        add("| --- | --- |")
        for entity in sorted(addressed, key=lambda e: str(e["address"])):
            add(f"| `{entity['address']}` | [{entity['name']}](#{_anchor(entity['id'])}) |")
        add("")

    add("## Entities")
    add("")
    for entity in entities:
        eid = entity["id"]
        add(f"### <a id=\"{_anchor(eid)}\"></a>{entity['name']}")
        add("")
        facts = [f"`{eid}`", entity["kind"]]
        if entity.get("address"):
            facts.append(f"address `{entity['address']}`")
        if entity.get("inventory"):
            facts.append("inventory " + ", ".join(f"`{ref}`" for ref in entity["inventory"]))
        add(" | ".join(facts))
        add("")
        add(_one_line(entity["summary"]))
        add("")
        if entity.get("aliases"):
            add("Aliases: " + ", ".join(f"`{a}`" for a in entity["aliases"]))
            add("")
        mine = [c for c in claims if eid in _as_list(c.get("entities"))]
        active = [c for c in mine if c.get("status") in ACTIVE_STATUSES]
        inactive = [c for c in mine if c.get("status") in INACTIVE_STATUSES]
        if active:
            add("Current knowledge:")
            add("")
            for claim in active:
                line = (f"- **{claim['id']}** `{STATUS_LABEL[claim['status']]}` "
                        f"{_one_line(claim['text'])} ({_evidence_links(claim['evidence'], catalog)})")
                if claim.get("note"):
                    line += f" *Note: {_one_line(claim['note'])}*"
                add(line)
            add("")
        if inactive:
            add("Do not rely on:")
            add("")
            for claim in inactive:
                line = (f"- ~~{_one_line(claim['text'])}~~ **{claim['id']}** "
                        f"`{STATUS_LABEL[claim['status']]}` ({_evidence_links(claim['evidence'], catalog)})")
                successor = claim.get("superseded_by")
                if successor:
                    line += f"; see {successor}: {_one_line(claim_by_id[successor]['text'])}"
                if claim.get("note"):
                    line += f" *Note: {_one_line(claim['note'])}*"
                add(line)
            add("")
        related = [r for r in _as_list(entity.get("related"))]
        if related:
            names = {e["id"]: e["name"] for e in entities}
            add("Related: " + ", ".join(f"[{names[r]}](#{_anchor(r)})" for r in related))
            add("")

    if records:
        add(f"## Record index ({len(records)} files)")
        add("")
        add("Extracted from the files themselves: title, first date, and up to two lines that "
            "mention a correction, retraction or supersession. Every file under `docs/evidence/` "
            "belongs to at least one area.")
        add("")
        add("| Record | Date | Title | Deep | Correction notes |")
        add("| --- | --- | --- | --- | --- |")
        for info in records:
            notes = " / ".join(_truncate_note(_cell(note)) for note in info.corrections)
            mark = "yes" if info.file in (deep or set()) else ""
            add(f"| [{info.label}](../evidence/{info.file}) | {info.date} | {_cell(info.title)} | {mark} | {notes} |")
        add("")

    drift = _as_list(data.get("drift"))
    if drift:
        add("## Documentation drift")
        add("")
        add("| Document | Section | Says | Current |")
        add("| --- | --- | --- | --- |")
        for item in drift:
            doc_link = f"[{item['doc']}](../../{item['doc']})"
            add(f"| {doc_link} | {_cell(item.get('section', ''))} | "
                f"{_cell(item.get('observed', ''))} | {_cell(item.get('current', ''))} |")
        add("")
    return "\n".join(out).rstrip() + "\n"


def build_index(areas: list[Area], catalog: dict[str, list[str]],
                records_by_area: dict[str, list[str]] | None = None) -> dict:
    index: dict = {"schema": SCHEMA_VERSION, "areas": {}, "entities": {},
                   "addresses": {}, "evidence": {}}
    for area in areas:
        data = area.data
        meta = data["meta"]
        index["areas"][area.name] = {
            "title": meta["title"],
            "doc": f"{MAP_DIR_REL.as_posix()}/{area.name}.md",
            "reviewed": meta["reviewed"],
            "evidence_span": meta["evidence_span"],
        }
        claims = _as_list(data.get("claim"))
        for entity in _as_list(data.get("entity")):
            eid = entity["id"]
            mine = [c for c in claims if eid in _as_list(c.get("entities"))]
            index["entities"][eid] = {
                "area": area.name,
                "name": entity["name"],
                "kind": entity["kind"],
                "address": entity.get("address"),
                "aliases": _as_list(entity.get("aliases")),
                "anchor": f"{area.name}.md#{_anchor(eid)}",
                "active_claims": [c["id"] for c in mine if c.get("status") in ACTIVE_STATUSES],
                "inactive_claims": [c["id"] for c in mine if c.get("status") in INACTIVE_STATUSES],
            }
            if entity.get("address"):
                index["addresses"][str(entity["address"])] = eid
        for table, kind in (("claim", "claim"), ("frontier", "frontier"), ("hazard", "hazard")):
            for item in _as_list(data.get(table)):
                for ref in _as_list(item.get("evidence")):
                    eid = evidence_label(ref)
                    entry = {"area": area.name, "kind": kind, "id": item["id"],
                             "file": resolve_evidence(ref, catalog)}
                    if kind == "claim":
                        entry["status"] = item.get("status")
                    index["evidence"].setdefault(eid, []).append(entry)
    index["addresses"] = dict(sorted(index["addresses"].items()))
    index["evidence"] = dict(sorted(index["evidence"].items()))
    if records_by_area is not None:
        owners: dict[str, list[str]] = {}
        for area_name, files in records_by_area.items():
            for rel in files:
                owners.setdefault(rel, []).append(area_name)
        index["records"] = {rel: sorted(names) for rel, names in sorted(owners.items())}
    return index


def area_deep_reviewed(root: Path, areas: list[Area]) -> dict[str, set[str]]:
    """Records each area marks as deep-reviewed (see docs/map/CURATION_PLAN.md)."""
    evidence_dir = root / EVIDENCE_DIR_REL
    files = evidence_files(evidence_dir)
    catalog = evidence_catalog(evidence_dir)
    return {area.name: expand_records(area.data.get("meta", {}).get("deep_reviewed"), files, catalog)[0]
            for area in areas}


def area_records(root: Path, areas: list[Area]) -> dict[str, list[str]]:
    """Sorted evidence files per area, from each area's ``records`` list."""
    evidence_dir = root / EVIDENCE_DIR_REL
    files = evidence_files(evidence_dir)
    catalog = evidence_catalog(evidence_dir)
    return {area.name: sorted(expand_records(area.data.get("meta", {}).get("records"), files, catalog)[0]) for area in areas}


def generate(root: Path = PROJECT_ROOT) -> dict[Path, str]:
    """Validate every source and return {absolute output path: text}."""
    evidence_dir = root / EVIDENCE_DIR_REL
    catalog = evidence_catalog(evidence_dir)
    areas = load_areas(root / SOURCES_DIR_REL)
    problems: list[str] = []
    for area in areas:
        problems.extend(validate_area(area, catalog, root))
    problems.extend(cross_area_claim_problems(areas))
    problems.extend(coverage_problems(root, areas, load_inventories(root)))
    problems.extend(f"evidence file {rel} belongs to no map area (add it to a `records` list)"
                    for rel in unassigned_records(root, areas))
    if problems:
        raise MapError(problems)
    per_area = area_records(root, areas)
    deep_by_area = area_deep_reviewed(root, areas)
    infos = record_infos(evidence_dir, {rel for rels in per_area.values() for rel in rels})
    outputs = {
        root / MAP_DIR_REL / f"{area.name}.md": render_area(
            area, catalog, [infos[rel] for rel in per_area[area.name]],
            deep_by_area[area.name])
        for area in areas
    }
    outputs[root / MAP_DIR_REL / INDEX_NAME] = (
        json.dumps(build_index(areas, catalog, per_area), indent=2, sort_keys=False) + "\n")
    # Last gate: a rendered row must not leave a Markdown code span open.
    lint = odd_backtick_problems(
        [(path.relative_to(root).as_posix(), text)
         for path, text in outputs.items() if path.suffix == ".md"])
    if lint:
        raise MapError(lint)
    return outputs


def stale_outputs(root: Path = PROJECT_ROOT) -> list[Path]:
    stale = []
    for path, text in generate(root).items():
        current = path.read_text(encoding="utf-8") if path.is_file() else None
        if current != text:
            stale.append(path)
    return stale


# -------------------------------------------------------------------- query

def query(term: str, root: Path = PROJECT_ROOT) -> str:
    """Return a plain-text answer for an entity, alias, address, word, or E-ID."""
    catalog = evidence_catalog(root / EVIDENCE_DIR_REL)
    areas = load_areas(root / SOURCES_DIR_REL)
    needle = term.strip().lower()
    lines: list[str] = []
    eid_match = re.fullmatch(r"e(\d{4})", needle)
    for area in areas:
        data = area.data
        claims = _as_list(data.get("claim"))
        claim_by_id = {c["id"]: c for c in claims}
        for entity in _as_list(data.get("entity")):
            haystack = [entity["id"], entity["name"], str(entity.get("address", ""))]
            haystack += _as_list(entity.get("aliases"))
            if not any(needle in str(h).lower() for h in haystack):
                continue
            lines.append(f"[{area.name}] {entity['name']} ({entity['id']}, {entity['kind']}"
                         + (f", {entity['address']}" if entity.get("address") else "") + ")")
            lines.append(f"  {_one_line(entity['summary'])}")
            for claim in claims:
                if entity["id"] in _as_list(claim.get("entities")):
                    lines.append(_claim_line(claim, claim_by_id))
            lines.append("")
        for table in ("claim", "frontier", "hazard"):
            for item in _as_list(data.get(table)):
                refs = [evidence_label(r).lower() for r in _as_list(item.get("evidence"))]
                text_fields = " ".join(str(item.get(k, "")) for k in
                                       ("text", "title", "effect", "rule", "next", "note"))
                hit = (eid_match and needle in refs) or (not eid_match and needle in text_fields.lower())
                if not hit:
                    continue
                if table == "claim":
                    lines.append(f"[{area.name}] " + _claim_line(item, claim_by_id).lstrip())
                else:
                    lines.append(f"[{area.name}] {table} {item['id']}: {_one_line(item['title'])}")
                    detail = item.get("next") or item.get("rule")
                    if detail:
                        lines.append(f"  {_one_line(detail)}")
    if eid_match:
        files = catalog.get(f"E{eid_match.group(1)}", [])
        lines.append("Evidence files: " + (", ".join(files) if files else "none"))
    if not lines:
        return f"No map entry for {term!r}. Areas mapped: {', '.join(a.name for a in areas)}.\n"
    return "\n".join(lines).rstrip() + "\n"


def _claim_line(claim: dict, claim_by_id: dict) -> str:
    label = STATUS_LABEL.get(claim.get("status"), "?")
    refs = ", ".join(_as_list(claim.get("evidence")))
    line = f"  {claim['id']} {label}: {_one_line(claim['text'])} [{refs}]"
    successor = claim.get("superseded_by")
    if successor and successor in claim_by_id:
        line += f" -> superseded by {successor}"
    return line


# ----------------------------------------------------------------- coverage

INVENTORY_KINDS = frozenset({"kallsyms", "json", "status"})
DEPTH_VERIFIED = "verified"
DEPTH_DECODED = "decoded"
DEPTH_BOUNDARY = "boundary"
DEPTH_ORDER = (DEPTH_VERIFIED, DEPTH_BOUNDARY, DEPTH_DECODED)


@dataclass(frozen=True)
class InventoryCoverage:
    id: str
    title: str
    unit: str
    total: int
    verified: int
    decoded: int
    boundary: int
    source: str

    @property
    def mapped(self) -> int:
        return self.verified + self.decoded + self.boundary


@dataclass(frozen=True)
class FrontierItem:
    area: str
    id: str
    title: str
    state: str


@dataclass(frozen=True)
class AreaSummary:
    name: str
    title: str
    entities: int
    active_claims: int
    inactive_claims: int
    hazards: int
    evidence_records: int
    evidence_span: str
    reviewed: str
    records: int = 0
    deep_reviewed: int = 0


@dataclass(frozen=True)
class MapCoverage:
    areas: tuple[AreaSummary, ...]
    inventories: tuple[InventoryCoverage, ...]
    frontier: tuple[FrontierItem, ...]
    evidence_cited: int
    evidence_total: int
    evidence_indexed: int = 0
    evidence_deep: int = 0

    @property
    def entities(self) -> int:
        return sum(a.entities for a in self.areas)

    @property
    def active_claims(self) -> int:
        return sum(a.active_claims for a in self.areas)

    @property
    def inactive_claims(self) -> int:
        return sum(a.inactive_claims for a in self.areas)

    @property
    def hazards(self) -> int:
        return sum(a.hazards for a in self.areas)


def load_inventories(root: Path) -> list[dict]:
    path = root / MAP_DIR_REL / "inventories.toml"
    if not path.is_file():
        return []
    with path.open("rb") as handle:
        return list(tomllib.load(handle).get("inventory", []))


def _kallsyms_members(path: Path, scope: str, match: str) -> set[str]:
    members: set[str] = set()
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        fields = line.split()
        if len(fields) < 3 or fields[1] not in ("t", "T"):
            continue
        if scope == "vmlinux" and len(fields) == 3:
            if match in fields[2]:
                members.add(fields[2])
        elif scope == "modules" and len(fields) == 4:
            members.add(fields[3].strip("[]"))
    return members


def _status_total(category: str) -> int | None:
    from tools.research.a6400_status_data import status_categories

    found = status_categories().get(category)
    return None if found is None else found.total


def inventory_totals(root: Path, inventories: list[dict]) -> tuple[dict[str, int], dict[str, set[str] | None], list[str]]:
    """Return totals, locally known member sets (None = source absent), and problems."""
    import hashlib

    totals: dict[str, int] = {}
    members: dict[str, set[str] | None] = {}
    problems: list[str] = []
    catalog = evidence_catalog(root / EVIDENCE_DIR_REL)
    for item in inventories:
        iid = item.get("id")
        kind = item.get("kind")
        where = f"inventories.toml: {iid}"
        if not isinstance(iid, str) or not ID_RE.match(iid):
            problems.append(f"inventories.toml: invalid id {iid!r}")
            continue
        if kind not in INVENTORY_KINDS:
            problems.append(f"{where}: unknown kind {kind!r}")
            continue
        for key in ("title", "unit"):
            if not isinstance(item.get(key), str) or not item.get(key):
                problems.append(f"{where}: needs {key}")
        if item.get("evidence"):
            try:
                resolve_evidence(item["evidence"], catalog)
            except LookupError as exc:
                problems.append(f"{where}: {exc}")
        members[iid] = None
        if kind == "status":
            total = _status_total(item.get("category", ""))
            if total is None:
                problems.append(f"{where}: unknown status category {item.get('category')!r}")
                continue
            totals[iid] = total
            continue
        total = item.get("total")
        if not isinstance(total, int) or total <= 0:
            problems.append(f"{where}: needs a positive integer total")
            continue
        totals[iid] = total
        source = root / item.get("source", "")
        if not item.get("source") or not source.is_file():
            continue  # untracked source: keep the recorded total
        digest = hashlib.sha256(source.read_bytes()).hexdigest()
        if digest != item.get("source_sha256"):
            problems.append(f"{where}: {item['source']} SHA-256 is {digest}, not the recorded value")
            continue
        if kind == "kallsyms":
            found = _kallsyms_members(source, item.get("scope", ""), item.get("match", ""))
            members[iid] = found
            if len(found) != total:
                problems.append(f"{where}: source counts {len(found)}, recorded total is {total}")
        else:
            document = json.loads(source.read_text(encoding="utf-8"))
            if item.get("list"):
                entries = document.get(item["list"], [])
                field = item.get("member_field", "path")
                # Members are matched by path suffix, e.g. "nflasha15_unpacked/bin/im.elf".
                members[iid] = {str(entry.get(field, "")) for entry in entries}
                value = len(entries)
            else:
                value = document.get(item.get("key", ""))
            if value != total:
                problems.append(f"{where}: {item['source']} counts {value!r}, recorded total is {total}")
    return totals, members, problems


def _entity_depth(entity_id: str, data: dict) -> str:
    statuses = {c.get("status") for c in _as_list(data.get("claim"))
                if entity_id in _as_list(c.get("entities"))}
    if statuses & {"verified-physical", "verified-offline"}:
        return DEPTH_VERIFIED
    if any(entity_id in _as_list(f.get("entities")) and f.get("state") != "done"
           for f in _as_list(data.get("frontier"))):
        return DEPTH_BOUNDARY
    return DEPTH_DECODED


def coverage_problems(root: Path, areas: list[Area], inventories: list[dict]) -> list[str]:
    _totals, members, problems = inventory_totals(root, inventories)
    known = {item.get("id") for item in inventories}
    for area in areas:
        for entity in _as_list(area.data.get("entity")):
            for ref in _as_list(entity.get("inventory")):
                iid, _, member = str(ref).partition(":")
                owner = f"{area.source.name}: entity {entity.get('id')}"
                if iid not in known or not member:
                    problems.append(f"{owner}: invalid inventory reference {ref!r}")
                elif members.get(iid) is not None and member not in members[iid] and not any(
                        full.endswith("/" + member) for full in members[iid]):
                    problems.append(f"{owner}: {member!r} is not a member of inventory {iid}")
    return problems


def compute_coverage(root: Path = PROJECT_ROOT) -> MapCoverage:
    """Join mapped entities with firmware inventories (raises MapError on bad input)."""
    catalog = evidence_catalog(root / EVIDENCE_DIR_REL)
    areas = load_areas(root / SOURCES_DIR_REL)
    inventories = load_inventories(root)
    problems = coverage_problems(root, areas, inventories)
    for area in areas:
        problems.extend(validate_area(area, catalog, root))
    if problems:
        raise MapError(problems)
    totals, _members, _ = inventory_totals(root, inventories)

    per_area = area_records(root, areas)
    deep_by_area = area_deep_reviewed(root, areas)
    best: dict[str, dict[str, str]] = {item["id"]: {} for item in inventories}
    rank = {depth: index for index, depth in enumerate(DEPTH_ORDER)}
    summaries = []
    frontier = []
    cited: set[str] = set()
    for area in areas:
        data = area.data
        claims = _as_list(data.get("claim"))
        area_files: set[str] = set()
        for table in ("claim", "frontier", "hazard"):
            for item in _as_list(data.get(table)):
                for ref in _as_list(item.get("evidence")):
                    area_files.add(resolve_evidence(ref, catalog))
        cited |= area_files
        for entity in _as_list(data.get("entity")):
            depth = _entity_depth(entity["id"], data)
            for ref in _as_list(entity.get("inventory")):
                iid, _, member = str(ref).partition(":")
                current = best[iid].get(member)
                if current is None or rank[depth] < rank[current]:
                    best[iid][member] = depth
        summaries.append(AreaSummary(
            name=area.name,
            title=data["meta"]["title"],
            entities=len(_as_list(data.get("entity"))),
            active_claims=sum(1 for c in claims if c.get("status") in ACTIVE_STATUSES),
            inactive_claims=sum(1 for c in claims if c.get("status") in INACTIVE_STATUSES),
            hazards=len(_as_list(data.get("hazard"))),
            evidence_records=sum(1 for name in area_files if name.endswith(".md")),
            evidence_span=data["meta"]["evidence_span"],
            reviewed=data["meta"]["reviewed"],
            records=sum(1 for rel in per_area[area.name] if rel.endswith(".md")),
            deep_reviewed=sum(1 for rel in deep_by_area[area.name] if rel.endswith(".md")),
        ))
        frontier.extend(FrontierItem(area.name, f["id"], f["title"], f["state"])
                        for f in _as_list(data.get("frontier")))

    rows = []
    for item in inventories:
        depths = list(best[item["id"]].values())
        source = item.get("evidence") or f"status:{item.get('category')}"
        rows.append(InventoryCoverage(
            id=item["id"], title=item["title"], unit=item["unit"], total=totals[item["id"]],
            verified=depths.count(DEPTH_VERIFIED), decoded=depths.count(DEPTH_DECODED),
            boundary=depths.count(DEPTH_BOUNDARY), source=source,
        ))
    evidence_total = len({name for names in catalog.values() for name in names if name.endswith(".md")})
    indexed = {rel for files in per_area.values() for rel in files if rel.endswith(".md")}
    cited = {name for name in cited if name.endswith(".md")}
    deep_all = {rel for files in deep_by_area.values() for rel in files if rel.endswith(".md")}
    return MapCoverage(tuple(summaries), tuple(rows), tuple(frontier), len(cited), evidence_total,
                       len(indexed), len(deep_all))


def todo(area_name: str | None = None, root: Path = PROJECT_ROOT) -> str:
    """Records not yet deep-reviewed, per area, with sizes (oldest first)."""
    evidence_dir = root / EVIDENCE_DIR_REL
    areas = load_areas(root / SOURCES_DIR_REL)
    names = [area.name for area in areas]
    if area_name and area_name not in names:
        return f"Unknown area {area_name!r}. Areas: {', '.join(names)}." + "\n"
    per_area = area_records(root, areas)
    deep = area_deep_reviewed(root, areas)
    lines = []
    infos = record_infos(evidence_dir, {
        rel for area in areas if not area_name or area.name == area_name
        for rel in per_area[area.name] if rel.endswith(".md") and rel not in deep[area.name]})
    for area in areas:
        if area_name and area.name != area_name:
            continue
        records = [rel for rel in per_area[area.name] if rel.endswith(".md")]
        waiting = [rel for rel in records if rel not in deep[area.name]]
        kib = sum((evidence_dir / rel).stat().st_size for rel in waiting) / 1024
        lines.append(f"[{area.name}] {len(records) - len(waiting)}/{len(records)} deep-reviewed; "
                     f"{len(waiting)} waiting ({kib:.0f} KiB)")
        for rel in waiting:
            info = infos[rel]
            size = (evidence_dir / rel).stat().st_size / 1024
            lines.append(f"  {info.label:8} {size:6.1f} KiB  {info.title[:90]}")
    return "\n".join(lines) + "\n"


# ---------------------------------------------------------------------- IDs

CLAIM_ID_RE = re.compile(r'^id = "C(\d+)"', re.M)


def shared_claim_ids(areas: list["Area"]) -> dict[str, list[str]]:
    """Measured cross-area claim reuse: {claim id: sorted area file stems}, repeats only.

    The single source of truth for ``SHARED_CLAIM_IDS``; ``debt`` prints it and can rewrite
    the frozen baseline from it, so the baseline is data-derived and never hand-edited.
    """
    owners: dict[str, set[str]] = {}
    for area in areas:
        for claim in _as_list(area.data.get("claim")):
            cid = claim.get("id")
            if isinstance(cid, str) and ID_RE.match(cid):
                owners.setdefault(cid, set()).add(area.source.stem)
    return {cid: sorted(names) for cid, names in sorted(owners.items()) if len(names) > 1}


def baseline_from_shared(shared: dict[str, list[str]]) -> dict[str, str]:
    """Group measured reuse into the frozen {sorted area names: space-separated ids} form."""
    grouped: dict[str, list[str]] = {}
    for cid, names in shared.items():
        grouped.setdefault(",".join(sorted(names)), []).append(cid)
    return {key: " ".join(sorted(ids, key=lambda i: (len(i), i)))
            for key, ids in sorted(grouped.items())}


def render_baseline_constant(frozen: dict[str, str]) -> str:
    """The ``SHARED_CLAIM_IDS = {...}`` literal, so ``debt --write`` edits real code."""
    lines = ["SHARED_CLAIM_IDS: dict[str, str] = {"]
    for key, ids in frozen.items():
        lines.append(f'    "{key}":')
        lines.append(f'        "{ids}",')
    lines.append("}")
    return "\n".join(lines)


def replace_baseline_constant(source: str, frozen: dict[str, str]) -> str:
    """Swap only the ``SHARED_CLAIM_IDS`` literal in ``source``, leaving the rest untouched."""
    match = re.search(r"SHARED_CLAIM_IDS: dict\[str, str\] = \{.*?\n\}", source, re.DOTALL)
    if match is None:
        raise MapError(["SHARED_CLAIM_IDS literal not found in the module source"])
    return source[:match.start()] + render_baseline_constant(frozen) + source[match.end():]


def debt_report(areas: list["Area"]) -> str:
    """Measured cross-area claim-ID reuse, annotated against the frozen baseline."""
    shared = shared_claim_ids(areas)
    frozen = baseline_from_shared(shared)
    known = {cid for ids in SHARED_CLAIM_IDS.values() for cid in ids.split()}
    lines = [f"cross-area shared claim ids: {len(shared)} "
             f"(frozen baseline: {len(known)})"]
    new = sorted(cid for cid in shared if cid not in known)
    stale = sorted(cid for cid in known if cid not in shared)
    for cid in new:
        lines.append(f"  NEW    {cid}: {', '.join(shared[cid])}")
    for cid in stale:
        lines.append(f"  GONE   {cid}: recorded in the baseline, no longer shared")
    if not new and not stale:
        lines.append("baseline matches the measured sources")
    return "\n".join(lines) + "\n"


def next_ids(area: str, series: int, root: Path = PROJECT_ROOT) -> str:
    """Next free evidence number in ``series`` (thousands block) and next claim in ``area``.

    Reads the working tree, untracked files included, so a parallel agent's unstaged
    record counts.  It reserves nothing: two agents asking at once get the same answer,
    so the session owner still hands out ranges for parallel work.
    """
    numbers = [int(m.group(1)) for f in (root / EVIDENCE_DIR_REL).iterdir()
               if (m := EVIDENCE_FILE_RE.match(f.name)) and int(m.group(1)) // 1000 == series]
    evidence = max(numbers, default=series * 1000 - 1) + 1
    source = root / SOURCES_DIR_REL / f"{area}.toml"
    if not source.is_file():
        raise MapError([f"no map source {source.relative_to(root).as_posix()}"])
    claims = [int(n) for n in CLAIM_ID_RE.findall(source.read_text(encoding="utf-8"))]
    claim = f"C{max(claims) + 1}" if claims else "none yet (pick a range with the owner)"
    return (f"next evidence: E{evidence:04d}  (series {series}xxx, docs/evidence)\n"
            f"next claim:    {claim}  (area {area})\n"
            "not a reservation: check again right before writing\n")


# ---------------------------------------------------------------------- CLI

def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("build", help="validate sources and write docs/map outputs")
    sub.add_parser("check", help="validate sources and fail if outputs are stale")
    q = sub.add_parser("query", help="look up an entity, address, word, or E-ID")
    q.add_argument("term")
    t = sub.add_parser("todo", help="list records still waiting for a deep review")
    t.add_argument("area", nargs="?", help="limit to one area")
    parser.add_argument("--no-cache", action="store_true",
                        help="do not read or write artifacts/cache/knowledge-map (slower, always fresh)")
    n = sub.add_parser("next-ids", help="next free evidence and claim IDs (not a reservation)")
    n.add_argument("--area", default="qemu-a6700", help="map source area (default qemu-a6700)")
    n.add_argument("--series", type=int, default=9,
                   help="evidence thousands block (default 9: the a6700 E9xxx records)")
    d = sub.add_parser("debt", help="measure cross-area claim-ID reuse against the frozen baseline")
    d.add_argument("--write", action="store_true",
                   help="rewrite SHARED_CLAIM_IDS in this module from the measured sources")
    args = parser.parse_args(argv)
    global USE_CACHE
    USE_CACHE = not args.no_cache
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(errors="replace")  # titles may hold characters a legacy console lacks
    try:
        if args.command == "build":
            for path, text in generate().items():
                path.parent.mkdir(parents=True, exist_ok=True)
                with path.open("w", encoding="utf-8", newline="\n") as handle:
                    handle.write(text)
                print(path.relative_to(PROJECT_ROOT).as_posix())
            return 0
        if args.command == "check":
            stale = stale_outputs()
            if stale:
                for path in stale:
                    print(f"stale: {path.relative_to(PROJECT_ROOT).as_posix()}", file=sys.stderr)
                print("run: python -m tools.research.knowledge_map build", file=sys.stderr)
                return 1
            print("knowledge map OK")
            return 0
        if args.command == "todo":
            sys.stdout.write(todo(args.area))
            return 0
        if args.command == "next-ids":
            sys.stdout.write(next_ids(args.area, args.series))
            return 0
        if args.command == "debt":
            areas = load_areas(PROJECT_ROOT / SOURCES_DIR_REL)
            if args.write:
                frozen = baseline_from_shared(shared_claim_ids(areas))
                path = Path(__file__).resolve()
                path.write_text(replace_baseline_constant(path.read_text(encoding="utf-8"), frozen),
                                encoding="utf-8")
                print(f"rewrote SHARED_CLAIM_IDS in {path.name}: "
                      f"{sum(len(ids.split()) for ids in frozen.values())} ids, "
                      f"{len(frozen)} area sets")
            sys.stdout.write(debt_report(areas))
            return 0
        sys.stdout.write(query(args.term))
        return 0
    except MapError as exc:
        for problem in exc.problems:
            print(f"error: {problem}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
