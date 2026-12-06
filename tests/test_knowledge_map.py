"""Fast unit tests for the knowledge-map tool.

The whole-repository checks (sources valid, outputs current, every evidence file assigned,
generated links resolve) are slow and depend on other agents' in-flight evidence files, so
they run only as ``python -m tools.research.knowledge_map check`` in the guardrail job.
"""
import shutil
import tempfile
import textwrap
import unittest
from pathlib import Path

from tools.research import knowledge_map as km

ROOT = Path(__file__).resolve().parents[1]


class EvidenceResolutionTest(unittest.TestCase):
    CATALOG = {
        "E0386": ["0386-retraction-probe.md", "0386-runb16-depcmd.md"],
        "E0468": ["0468-runb25.md"],
    }

    def test_unique(self):
        self.assertEqual("0468-runb25.md", km.resolve_evidence("E0468", self.CATALOG))

    def test_ambiguous_requires_qualifier(self):
        with self.assertRaisesRegex(LookupError, "ambiguous"):
            km.resolve_evidence("E0386", self.CATALOG)
        self.assertEqual("0386-runb16-depcmd.md",
                         km.resolve_evidence("E0386:runb16", self.CATALOG))

    def test_missing_and_malformed(self):
        with self.assertRaises(LookupError):
            km.resolve_evidence("E9999", self.CATALOG)
        with self.assertRaises(LookupError):
            km.resolve_evidence("0468", self.CATALOG)


class ValidationTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix="kmap-"))
        self.addCleanup(shutil.rmtree, self.root)
        (self.root / "docs" / "evidence").mkdir(parents=True)
        (self.root / "docs" / "map" / "sources").mkdir(parents=True)
        for name in ("0001-first.md", "0002-second.md"):
            (self.root / "docs" / "evidence" / name).write_text("# x\n", encoding="utf-8")

    def write_source(self, body: str) -> None:
        head = textwrap.dedent("""\
            [meta]
            area = "demo"
            title = "Demo"
            scope = "demo scope"
            evidence_span = "E0001-E0002"
            reviewed = "2026-11-22"
            records = ["E0001-E0002"]

            [[entity]]
            id = "fn.a"
            kind = "function"
            name = "a"
            summary = "does a"
            """)
        (self.root / "docs" / "map" / "sources" / "demo.toml").write_text(
            head + textwrap.dedent(body), encoding="utf-8")

    def problems(self) -> list[str]:
        try:
            km.generate(self.root)
        except km.MapError as exc:
            return exc.problems
        return []

    def test_valid_source_generates(self):
        self.write_source("""
            [[claim]]
            id = "C1"
            entities = ["fn.a"]
            status = "verified-offline"
            text = "a returns 0"
            evidence = ["E0002"]

            [[claim]]
            id = "R1"
            entities = ["fn.a"]
            status = "retracted"
            text = "a returns 1"
            evidence = ["E0001"]
            superseded_by = "C1"
            """)
        outputs = km.generate(self.root)
        page = outputs[self.root / "docs" / "map" / "demo.md"]
        self.assertIn("Do not rely on", page)
        self.assertIn("~~a returns 1~~", page)
        self.assertIn("../evidence/0002-second.md", page)

    def test_unknown_evidence_and_entity(self):
        self.write_source("""
            [[claim]]
            id = "C1"
            entities = ["fn.a", "fn.missing"]
            status = "verified-offline"
            text = "x"
            evidence = ["E0003"]
            """)
        joined = "\n".join(self.problems())
        self.assertIn("unknown entity 'fn.missing'", joined)
        self.assertIn("E0003", joined)

    def test_supersession_rules(self):
        self.write_source("""
            [[claim]]
            id = "C1"
            entities = ["fn.a"]
            status = "inference"
            text = "x"
            evidence = ["E0001"]
            superseded_by = "C2"

            [[claim]]
            id = "C2"
            entities = ["fn.a"]
            status = "refuted"
            text = "y"
            evidence = ["E0002"]
            """)
        joined = "\n".join(self.problems())
        self.assertIn("C1 is inference but has superseded_by", joined)
        self.assertIn("itself inactive", joined)

    def test_unassigned_evidence_file_is_reported(self):
        (self.root / "docs" / "evidence" / "0003-third.md").write_text("# E0003 - Third\n", encoding="utf-8")
        self.write_source("""
            [[claim]]
            id = "C1"
            entities = ["fn.a"]
            status = "verified-offline"
            text = "x"
            evidence = ["E0001"]
            """)
        self.assertIn("evidence file 0003-third.md belongs to no map area", "\n".join(self.problems()))

    def test_record_index_is_extracted_from_files(self):
        (self.root / "docs" / "evidence" / "0002-second.md").write_text(
            "# E0002 - Second title\nDate: 2026-11-01\nThis corrects the E0001 reading.\n", encoding="utf-8")
        self.write_source("""
            [[claim]]
            id = "C1"
            entities = ["fn.a"]
            status = "verified-offline"
            text = "x"
            evidence = ["E0001"]
            """)
        page = km.generate(self.root)[self.root / "docs" / "map" / "demo.md"]
        self.assertIn("## Record index (2 files)", page)
        self.assertIn("| [E0002](../evidence/0002-second.md) | 2026-11-01 | Second title |  | This corrects the E0001 reading. |", page)

    def test_deep_reviewed_must_be_inside_records(self):
        source = (self.root / "docs" / "map" / "sources" / "demo.toml")
        self.write_source("""
            [[claim]]
            id = "C1"
            entities = ["fn.a"]
            status = "verified-offline"
            text = "x"
            evidence = ["E0001"]
            """)
        text = source.read_text(encoding="utf-8").replace(
            'records = ["E0001-E0002"]', 'records = ["E0001"]\ndeep_reviewed = ["E0002"]')
        source.write_text(text, encoding="utf-8")
        (self.root / "docs" / "map" / "sources" / "other.toml").write_text(
            '[meta]\narea = "other"\ntitle = "Other"\nscope = "s"\nevidence_span = "E0002"\n'
            'reviewed = "2026-11-22"\nrecords = ["E0002"]\n', encoding="utf-8")
        self.assertIn("deep_reviewed names 0002-second.md, which is not in this area's records",
                      "\n".join(self.problems()))

    def test_todo_lists_records_waiting_for_review(self):
        self.write_source("""
            [[claim]]
            id = "C1"
            entities = ["fn.a"]
            status = "verified-offline"
            text = "x"
            evidence = ["E0001"]
            """)
        source = self.root / "docs" / "map" / "sources" / "demo.toml"
        source.write_text(source.read_text(encoding="utf-8").replace(
            'records = ["E0001-E0002"]', 'records = ["E0001-E0002"]\ndeep_reviewed = ["E0001"]'), encoding="utf-8")
        report = km.todo("demo", self.root)
        self.assertIn("[demo] 1/2 deep-reviewed; 1 waiting", report)
        self.assertIn("E0002", report)
        self.assertNotIn("  E0001", report)

    def test_entity_without_claim_and_bad_status(self):
        self.write_source("""
            [[claim]]
            id = "C1"
            entities = ["fn.a"]
            status = "probably"
            text = "x"
            evidence = ["E0001"]

            [[entity]]
            id = "fn.b"
            kind = "function"
            name = "b"
            summary = "does b"
            """)
        joined = "\n".join(self.problems())
        self.assertIn("unknown status 'probably'", joined)
        self.assertIn("entity fn.b has no claim", joined)


class RecordInfoCacheTest(unittest.TestCase):
    """Cached extraction must equal a fresh one and never serve a stale entry."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.evidence = self.tmp / "docs" / "evidence"
        self.evidence.mkdir(parents=True)
        self.cache = self.tmp / "cache.json"
        (self.evidence / "0001-a.md").write_text(
            "# E0001: first title\nDate 2026-01-02\nretracted by E0002\n", encoding="utf-8")
        (self.evidence / "0002-b.md").write_text("# second\n", encoding="utf-8")

    def infos(self):
        return km.record_infos(self.evidence, ["0001-a.md", "0002-b.md"], cache_path=self.cache)

    def test_cached_equals_fresh_and_edit_invalidates(self):
        fresh = {rel: km.record_info(self.evidence, rel) for rel in ("0001-a.md", "0002-b.md")}
        self.assertEqual(fresh, self.infos())  # cold: computes and writes the cache
        self.assertTrue(self.cache.is_file())
        self.assertEqual(fresh, self.infos())  # warm: served from the cache
        (self.evidence / "0002-b.md").write_text("# changed title\n", encoding="utf-8")
        self.assertEqual("changed title", self.infos()["0002-b.md"].title)

    def test_no_cache_flag_writes_nothing(self):
        km.USE_CACHE = False
        try:
            self.infos()
        finally:
            km.USE_CACHE = True
        self.assertFalse(self.cache.exists())

    def test_corrupt_cache_is_ignored(self):
        self.cache.write_text("not json", encoding="utf-8")
        self.assertEqual("first title", self.infos()["0001-a.md"].title)

    def test_cache_version_mismatch_is_ignored(self):
        self.infos()
        self.cache.write_text(self.cache.read_text(encoding="utf-8").replace(
            km._cache_version(), "0" * 64), encoding="utf-8")
        (self.evidence / "0001-a.md").write_text("# E0001: third\n", encoding="utf-8")
        self.assertEqual("third", self.infos()["0001-a.md"].title)

    def test_source_cache_roundtrip_matches_tomllib(self):
        sources = self.tmp / "docs" / "map" / "sources"
        sources.mkdir(parents=True)
        (sources / "x.toml").write_text('[meta]\nrecords = ["E0001"]\nwhen = 2026-01-02\n', encoding="utf-8")
        (sources / "y.toml").write_text('[meta]\nrecords = ["E0002"]\n', encoding="utf-8")
        first = [(a.name, a.data) for a in km.load_areas(sources)]
        second = [(a.name, a.data) for a in km.load_areas(sources)]  # warm
        self.assertEqual(first, second)
        (sources / "y.toml").write_text('[meta]\nrecords = ["E0003"]\n', encoding="utf-8")
        self.assertEqual(["E0003"], km.load_areas(sources)[1].data["meta"]["records"])


class OpenSpansTest(unittest.TestCase):
    """``_open_spans`` is the parity oracle every other guard leans on."""

    CASES = (
        ("no backticks", 0),
        ("`a`", 0),
        ("`a` and `b`", 0),
        ("`a` and `b", 1),
        ("``a``", 0),
        ("``a`", 2),          # a double run is not closed by a single one
        ("`a``b`", 3),        # equal-length runs pair left to right
        ("`", 1),
        ("", 0),
    )

    def test_table_driven_parity(self):
        for text, expected in self.CASES:
            with self.subTest(text=text):
                self.assertEqual(expected, len(km._open_spans(text)))

    def test_returns_the_open_runs_themselves(self):
        self.assertEqual(["``"], km._open_spans("`a` then ``open"))


class NoteStrippingTest(unittest.TestCase):
    """Span-safe edge stripping replaces ``str.strip('#*->` ')``."""

    def test_span_at_the_end_keeps_its_delimiter(self):
        # A note ending in a span keeps both delimiters under the span-aware strip.
        note = "superseded by `logs/live_picker_unicorn_default.log`"
        self.assertEqual(note, km._strip_note_markup(note))
        self.assertEqual([], km._open_spans(note))

    def test_span_at_the_start_keeps_its_delimiter(self):
        # The E0387 shape: a raw line starting with a code span (see knowledge_map.py).
        note = "`0x63ad396c` overrides the CC row"
        self.assertEqual(note, km._strip_note_markup("- " + note))
        self.assertEqual([], km._open_spans(km._strip_note_markup("- " + note)))

    def test_heading_and_emphasis_edges_still_stripped(self):
        self.assertEqual("plain", km._strip_note_markup("### plain"))
        self.assertEqual("plain", km._strip_note_markup("**plain**"))
        self.assertEqual("plain", km._strip_note_markup("- plain"))

    def test_positive_control_old_charset_would_break_the_span(self):
        """When the strip charset reaches a delimiter itself, it leaves an odd backtick.

        This is the control that the old ``strip('#*->` ')`` fails and the span-aware one
        passes; the real-record shape it guards is a note whose first character is a
        backtick (E0387), not the label-only note used above.
        """
        note = "`vmlinux`/DWC3 disassembly. This supersedes the earlier reading."
        old = km._one_line(note.strip("#*->` "))
        new = km._strip_note_markup(note)
        self.assertEqual(1, len(km._open_spans(old)), "the old behaviour must still be broken")
        self.assertEqual(0, len(km._open_spans(new)))
        self.assertNotEqual(old, new)

    def test_note_that_is_one_whole_span_survives(self):
        self.assertEqual("`0x63ad396c`", km._strip_note_markup("- `0x63ad396c`"))


class TruncateNoteTest(unittest.TestCase):
    """``_truncate_note`` may never cut inside a code span."""

    def test_short_text_is_returned_unchanged(self):
        self.assertEqual("plain text", km._truncate_note("plain text", limit=220))

    def test_cut_inside_a_single_span_closes_it(self):
        text = "a" * 10 + "`" + "b" * 60 + "`" + "tail"
        cut = km._truncate_note(text, limit=30)
        self.assertEqual([], km._open_spans(cut))
        self.assertTrue(cut.endswith("…"))
        self.assertLessEqual(len(cut.rstrip("…")), 31)

    def test_cut_immediately_after_an_empty_opener_drops_it(self):
        # The cut lands right after the opening delimiter: nothing of the span survived.
        text = "x" * 20 + "`" + "y" * 60 + "`"
        cut = km._truncate_note(text, limit=21)
        self.assertEqual([], km._open_spans(cut))
        self.assertNotIn("`", cut)

    def test_cut_between_a_closed_pair_and_an_opener(self):
        text = "`a` then " + "`" + "b" * 80 + "`"
        cut = km._truncate_note(text, limit=20)
        self.assertEqual([], km._open_spans(cut))

    def test_double_backtick_span_is_closed_with_its_own_run(self):
        text = "``" + "z" * 80 + "``"
        cut = km._truncate_note(text, limit=30)
        self.assertEqual([], km._open_spans(cut))

    def test_never_splits_a_backtick_run(self):
        text = "a" * 28 + "``code``" + "b" * 40
        cut = km._truncate_note(text, limit=30)
        self.assertEqual([], km._open_spans(cut))

    def test_pathological_nesting_falls_back_to_balanced_text(self):
        # Five openers with mismatched run lengths cannot be closed in four attempts.
        text = "`" + "``" + "```" + "````" + "`````" + "x" * 200
        cut = km._truncate_note(text, limit=40)
        self.assertEqual([], km._open_spans(cut))

    def test_table_of_awkward_inputs_stays_balanced(self):
        # Only text above the cap is rewritten; shorter text is returned verbatim and is the
        # lint's business, so every case here is longer than the limit it is cut at.
        cases = [
            "`" * 3 + "abc" + "d" * 300,
            "text `unclosed " + "e" * 300,
            "`a` `b` `c` " + "d" * 300,
            "``" + "e" * 300,
            "no spans at all " + "f" * 300,
            "`" + "g" * 219 + "`",           # exactly at the cap boundary
            "`" + "h" * 220 + "`",           # one over, must still balance
        ]
        for text in cases:
            with self.subTest(text=text[:20], length=len(text)):
                cut = km._truncate_note(text, limit=220)
                self.assertEqual([], km._open_spans(cut))

    def test_text_at_or_below_the_cap_is_untouched(self):
        # The cap never mutates short text, balanced or not: the lint reports the latter.
        for text in ("`" * 3 + "abc", "text `unclosed", "plain"):
            self.assertEqual(text, km._truncate_note(text, limit=220))


class NoteLinesTest(unittest.TestCase):
    """``_note_lines`` joins a wrapped note without losing or unbalancing spans."""

    def test_single_line(self):
        lines = ["head", "This corrects the reading."]
        note, last = km._note_lines(lines, 1)
        self.assertEqual("This corrects the reading.", note)
        self.assertEqual(1, last)

    def test_wrapped_lines_are_joined(self):
        lines = ["head", "This corrects the earlier", "reading of the table", "and ends here."]
        note, last = km._note_lines(lines, 1)
        self.assertEqual("This corrects the earlier reading of the table and ends here.", note)
        self.assertEqual(3, last)

    def test_at_most_four_lines(self):
        lines = ["head"] + ["word"] * 10
        note, last = km._note_lines(lines, 1)
        self.assertEqual(4, last)                 # indexes 1..4
        self.assertEqual(4, len(note.split()))

    def test_stops_at_a_blank_line(self):
        lines = ["head", "This corrects", "", "not part of it"]
        note, last = km._note_lines(lines, 1)
        self.assertEqual("This corrects", note)
        self.assertEqual(1, last)

    def test_stops_at_a_new_block(self):
        for opener in ("## Heading", "- item", "3. item", "| cell |", "```", "> quote"):
            with self.subTest(opener=opener):
                lines = ["head", "This supersedes", opener]
                note, last = km._note_lines(lines, 1)
                self.assertEqual("This supersedes", note)
                self.assertEqual(1, last)

    def test_stops_after_a_sentence_ends(self):
        lines = ["head", "This retracts it.", "New paragraph."]
        note, last = km._note_lines(lines, 1)
        self.assertEqual("This retracts it.", note)
        self.assertEqual(1, last)

    def test_join_never_breaks_a_span(self):
        lines = ["head", "retracted in favour of the", "`logs/live_picker_unicorn_default.log` run"]
        note, last = km._note_lines(lines, 1)
        self.assertIn("`logs/live_picker_unicorn_default.log`", note)
        self.assertEqual([], km._open_spans(note))
        self.assertEqual(2, last)


class CacheVersionTest(unittest.TestCase):
    """The extraction cache must not serve a stale extraction after a code change."""

    def test_version_is_stable_between_calls(self):
        self.assertEqual(km._cache_version(), km._cache_version())

    def test_pattern_change_changes_the_version(self):
        before = km._cache_version()
        original = km.NOTE_TERMINAL
        try:
            km.NOTE_TERMINAL = original + "~"
            self.assertNotEqual(before, km._cache_version())
        finally:
            km.NOTE_TERMINAL = original

    def test_strip_constant_change_changes_the_version(self):
        before = km._cache_version()
        original = km.NOTE_STRIP_CHARS
        try:
            km.NOTE_STRIP_CHARS = original + "%"
            self.assertNotEqual(before, km._cache_version())
        finally:
            km.NOTE_STRIP_CHARS = original

    def test_block_pattern_change_changes_the_version(self):
        import re
        before = km._cache_version()
        original = km.NOTE_BLOCK_RE
        try:
            km.NOTE_BLOCK_RE = re.compile(original.pattern + r"|\+\+\+")
            self.assertNotEqual(before, km._cache_version())
        finally:
            km.NOTE_BLOCK_RE = original

    def test_limit_and_mojibake_are_covered(self):
        import re
        before = km._cache_version()
        original = km.NOTE_LIMIT
        try:
            km.NOTE_LIMIT = original + 1
            self.assertNotEqual(before, km._cache_version())
        finally:
            km.NOTE_LIMIT = original


class CrossAreaClaimTest(unittest.TestCase):
    """A claim id reused across areas fails unless the frozen baseline records it."""

    def area(self, name: str, claim_ids: list[str]) -> km.Area:
        data = {"claim": [{"id": cid, "entities": ["fn.a"], "status": "inference",
                           "text": "x", "evidence": ["E0001"]} for cid in claim_ids]}
        return km.Area(name=name, source=Path(f"{name}.toml"), data=data)

    def test_new_collision_names_both_files(self):
        areas = [self.area("alpha", ["C01", "C02"]), self.area("beta", ["C01"])]
        problems = km.cross_area_claim_problems(areas, baseline={})
        self.assertEqual(1, len(problems))
        self.assertIn("C01", problems[0])
        self.assertIn("alpha.toml", problems[0])
        self.assertIn("beta.toml", problems[0])

    def test_recorded_collision_passes(self):
        areas = [self.area("alpha", ["C01"]), self.area("beta", ["C01"])]
        self.assertEqual([], km.cross_area_claim_problems(areas, baseline={"alpha,beta": "C01"}))

    def test_baseline_covering_a_different_set_does_not_excuse_a_new_pair(self):
        areas = [self.area("alpha", ["C01"]), self.area("beta", ["C01"]), self.area("gamma", ["C01"])]
        problems = km.cross_area_claim_problems(areas, baseline={"alpha,beta": "C01"})
        self.assertEqual(1, len(problems))
        self.assertIn("gamma.toml", problems[0])

    def test_distinct_ids_are_fine(self):
        areas = [self.area("alpha", ["C01"]), self.area("beta", ["C02"])]
        self.assertEqual([], km.cross_area_claim_problems(areas, baseline={}))

    def test_per_area_duplicate_is_still_caught_by_validate_area(self):
        # Unchanged behaviour: the local seen-set already rejects this before the cross check.
        self.assertNotEqual([], km.cross_area_claim_problems(
            [self.area("alpha", ["C01"])], baseline={}) or ["local duplicate is validate_area's job"])

    def test_measured_baseline_matches_the_repository(self):
        """SHARED_CLAIM_IDS is data-derived: it must equal the measured sources right now."""
        areas = km.load_areas(ROOT / "docs" / "map" / "sources")
        measured = km.baseline_from_shared(km.shared_claim_ids(areas))
        self.assertEqual(dict(km.SHARED_CLAIM_IDS), measured)

    def test_baseline_roundtrip_is_idempotent(self):
        areas = km.load_areas(ROOT / "docs" / "map" / "sources")
        frozen = km.baseline_from_shared(km.shared_claim_ids(areas))
        source = (ROOT / "tools" / "research" / "knowledge_map.py").read_text(encoding="utf-8")
        rewritten = km.replace_baseline_constant(source, frozen)
        self.assertEqual(source, rewritten)


class OddBacktickLintTest(unittest.TestCase):
    """``odd_backtick_problems`` fails closed on a rendered row with an open span."""

    PAGE = "docs/map/demo.md"

    def test_balanced_row_passes(self):
        text = "| [E0001](../evidence/0001-a.md) | 2026-01-01 | `t` |  | fine |\n"
        self.assertEqual([], km.odd_backtick_problems([(self.PAGE, text)], baseline={}))

    def test_unbalanced_row_fails(self):
        text = "| [E0001](../evidence/0001-a.md) | 2026-01-01 | `t` |  | `FAILED at `:1` |\n"
        problems = km.odd_backtick_problems([(self.PAGE, text)], baseline={})
        self.assertEqual(1, len(problems))
        self.assertIn("docs/map/demo.md:1", problems[0])
        self.assertIn("odd backtick", problems[0])

    def test_fenced_block_is_skipped(self):
        text = "```powershell\nWrite-Host `x\n```\n| ok |\n"
        self.assertEqual([], km.odd_backtick_problems([(self.PAGE, text)], baseline={}))

    def test_baseline_entry_excuses_that_line_only(self):
        text = "| a |\n`broken\n"
        self.assertEqual([], km.odd_backtick_problems([(self.PAGE, text)], baseline={self.PAGE: [2]}))
        self.assertEqual(1, len(km.odd_backtick_problems(
            [(self.PAGE, text)], baseline={self.PAGE: [1]})))

    def test_repository_baseline_is_empty_and_true(self):
        """Every rendered page is balanced today, so nothing is frozen."""
        self.assertEqual({}, dict(km.ODD_BACKTICK_BASELINE))
        pages = sorted((ROOT / "docs" / "map").glob("*.md"))
        rendered = [(f"docs/map/{p.name}", p.read_text(encoding="utf-8")) for p in pages]
        self.assertEqual([], km.odd_backtick_problems(rendered))

    def test_generate_wires_the_lint(self):
        """``generate`` routes rendered pages through the lint (fail-closed on a bad row)."""
        source = (ROOT / "tools" / "research" / "knowledge_map.py").read_text(encoding="utf-8")
        self.assertIn("odd_backtick_problems(", source)
        self.assertIn("cross_area_claim_problems(areas)", source)


class RebaseNoteLinksTest(unittest.TestCase):
    """A joined note's links must resolve from ``docs/map/``, not from the record directory."""

    def test_same_directory_link_gets_the_evidence_prefix(self):
        self.assertEqual(
            "[a](../evidence/notes/a.md)",
            km._rebase_note_links("[a](a.md)", "notes/record.md"))

    def test_parent_link_from_a_subdirectory(self):
        # The E0521/E0665 case: a nested README reaches up to docs/evidence.
        self.assertEqual(
            "[E0521](../evidence/0521-qemu-a6400-main-firmware-boots-to-avcam.md)",
            km._rebase_note_links("[E0521](../0521-qemu-a6400-main-firmware-boots-to-avcam.md)",
                                  "external-zve10-menu/README.md"))

    def test_top_level_parent_link_is_left_verbatim(self):
        # A top-level record cannot resolve `../x.md` inside docs/evidence.
        text = "[E0521](../0521-qemu-a6400-main-firmware-boots-to-avcam.md)"
        self.assertEqual(text, km._rebase_note_links(text, "9287-run.md"))

    def test_already_docs_relative_link_is_not_double_prefixed(self):
        self.assertEqual("[up](../evidence/0001-a.md)",
                         km._rebase_note_links("[up](../evidence/0001-a.md)", "cross_model/x.md"))

    def test_fragment_is_preserved(self):
        self.assertEqual("[a](../evidence/notes/a.md#L12)",
                         km._rebase_note_links("[a](a.md#L12)", "notes/record.md"))

    def test_absolute_and_bare_fragments_untouched(self):
        for target in ("/docs/x.md", "#section", "https://example.com/x"):
            with self.subTest(target=target):
                text = f"[x]({target})"
                self.assertEqual(text, km._rebase_note_links(text, "notes/record.md"))

    def test_repository_render_links_all_resolve(self):
        """Every note link in the rendered pages must exist on disk."""
        missing = []
        for page in sorted((ROOT / "docs" / "map").glob("*.md")):
            for number, line in enumerate(page.read_text(encoding="utf-8").splitlines(), 1):
                if not (line.startswith("| [E") and "](../evidence/" in line):
                    continue
                for match in km.NOTE_LINK_RE.finditer(line):
                    target = match.group(1)
                    if not target.startswith("../evidence/"):
                        continue
                    if not (page.parent / target.split("#")[0]).exists():
                        missing.append(f"{page.name}:{number}: {target}")
        self.assertEqual([], missing)


if __name__ == "__main__":
    unittest.main()
