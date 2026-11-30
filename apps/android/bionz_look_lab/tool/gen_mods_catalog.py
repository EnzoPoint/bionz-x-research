#!/usr/bin/env python3
"""Write the Mods tab catalog (assets/mods/catalog.json) from the Mod Manager catalog.

The phone app shows the same mods and PMCA tweaks as the desktop Mod Manager, in the
Mod Manager's own words. This script runs the Mod Manager's own ``build_catalog()``
for every supported target and keeps only what the phone shows: names, descriptions,
compatibility, status, warnings, persistence (``ram_only`` or ``permanent_flash``) and
``unavailable_reason``, exactly as ``build_catalog()`` sets them. Paths, hashes and
SMOD headers stay out: they describe files on one computer, and the app never carries
mod binaries.

``src/a6400/mod_manager/__init__.py`` imports the USB and ELF tooling, which the
catalog does not need. So the script loads ``catalog.py`` and ``smod.py`` from their
files, and gives ``catalog.py`` a small stand-in for ``tools_bundle`` whose path
helpers point at an empty folder: no ``.mod`` file is found there, so the output
never depends on what happens to be built on this machine, and ``unavailable_reason``
is what the Mod Manager says when it has no file for a mod.

It also copies, under ``mod_manager_ui``, the words the Mod Manager's window shows
(``tools/mod_manager_ui/index.html`` and ``app.js``): status labels, section and
button names, the confirmation texts. The phone quotes them when it tells the owner
what to click on the computer.

French: the Mod Manager is English only. ``tool/mods_catalog_fr.json`` holds the
French for its texts, keyed by the exact English, and every text the phone shows for
the ILCE-6400 (and every tweak and status label) must have one. When the Mod Manager
changes a text, its old key no longer matches: the script stops and says which text
needs French, and ``--check`` fails, so the phone never shows a stale translation.
Other bodies get French per mod only when all its texts have one.

Standard library only. Usage, from anywhere:
    python3 apps/android/bionz_look_lab/tool/gen_mods_catalog.py          # write
    python3 apps/android/bionz_look_lab/tool/gen_mods_catalog.py --check  # fail if stale
"""
from __future__ import annotations

import argparse
from html.parser import HTMLParser
import importlib.util
import json
import re
import sys
import tempfile
import types
from pathlib import Path

APP_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = APP_DIR.parents[2]
MOD_MANAGER_DIR = REPO_ROOT / "src" / "a6400" / "mod_manager"
MOD_MANAGER_UI_DIR = REPO_ROOT / "tools" / "mod_manager_ui"
OUTPUT = APP_DIR / "assets" / "mods" / "catalog.json"
FRENCH = Path(__file__).resolve().parent / "mods_catalog_fr.json"

# Fields the phone shows, in the order they are written.
RUNTIME_FIELDS = (
    "id",
    "title",
    "filename",
    "summary",
    "details",
    "status",
    "target_note",
    "persistence",
    "exclusive_group",
    "requires_ack",
    "warning",
    "unavailable_reason",
)
TWEAK_FIELDS = ("id", "title", "summary", "details", "persistence", "requires_ack")

# Texts translated for the phone. Titles stay in English: they are the names the
# owner looks for on the computer and in the camera's MENU -> Mods.
RUNTIME_TEXTS = ("summary", "details", "target_note", "warning", "unavailable_reason")
TWEAK_TEXTS = ("summary", "details")

# The body whose every text must have French (the owner's camera).
FRENCH_REQUIRED_TARGET = "ilce_6400"

_PACKAGE = "_mods_catalog_source"


def _tools_bundle_stand_in() -> types.ModuleType:
    """Only the names catalog.py imports; every path comes from build_catalog's arguments."""
    stub = types.ModuleType(f"{_PACKAGE}.tools_bundle")
    stub.ARRIVEDERCI_V5_ASSET = {}
    stub.MLV2_RELEASE_TAG = ""

    def bundle_root() -> Path:
        raise RuntimeError("bundle_dir must be passed explicitly")

    def repo_root(override: Path | None = None) -> Path:
        if override is None:
            raise RuntimeError("root must be passed explicitly")
        return Path(override).resolve()

    def user_data_dir(override: Path | None = None, *, root: Path | None = None) -> Path:
        if override is None:
            raise RuntimeError("data_dir must be passed explicitly")
        path = Path(override)
        path.mkdir(parents=True, exist_ok=True)
        return path

    def find_arrivederci_v5(**_kwargs) -> None:
        # The released Arrivederci v5 binary is a file on one computer, not catalog data.
        return None

    stub.bundle_root = bundle_root
    stub.repo_root = repo_root
    stub.user_data_dir = user_data_dir
    stub.find_arrivederci_v5 = find_arrivederci_v5
    return stub


def _load_catalog_module() -> types.ModuleType:
    package = types.ModuleType(_PACKAGE)
    package.__path__ = [str(MOD_MANAGER_DIR)]
    sys.modules[_PACKAGE] = package
    sys.modules[f"{_PACKAGE}.tools_bundle"] = _tools_bundle_stand_in()
    for name in ("smod", "catalog"):
        full = f"{_PACKAGE}.{name}"
        spec = importlib.util.spec_from_file_location(full, MOD_MANAGER_DIR / f"{name}.py")
        module = importlib.util.module_from_spec(spec)
        sys.modules[full] = module
        spec.loader.exec_module(module)
    return sys.modules[f"{_PACKAGE}.catalog"]


class _Node:
    def __init__(self, tag: str, attrs: dict[str, str], parent: _Node | None) -> None:
        self.tag = tag
        self.attrs = attrs
        self.parent = parent
        self.children: list[_Node | str] = []

    def text(self, *, own: bool = False) -> str:
        """The text inside, whitespace collapsed; [own]: without child elements."""
        parts = [c if isinstance(c, str) else ("" if own else c.text()) for c in self.children]
        return " ".join("".join(parts).split())

    def walk(self):
        for c in self.children:
            if isinstance(c, _Node):
                yield c
                yield from c.walk()

    def find_all(self, tag: str | None = None, **attrs: str) -> list[_Node]:
        """Descendants with [tag] and [attrs]: class_="x" has class x, data_tab="y" is data-tab="y"."""

        def matches(n: _Node) -> bool:
            if tag is not None and n.tag != tag:
                return False
            for key, want in attrs.items():
                if key == "class_":
                    if want not in n.attrs.get("class", "").split():
                        return False
                elif n.attrs.get(key.replace("_", "-"), "") != want:
                    return False
            return True

        return [n for n in self.walk() if matches(n)]

    def one(self, tag: str | None = None, **attrs: str) -> _Node:
        found = self.find_all(tag, **attrs)
        if len(found) != 1:
            raise SystemExit(
                f"tools/mod_manager_ui/index.html: expected one <{tag or '*'} {attrs}>, found {len(found)}"
            )
        return found[0]


class _Tree(HTMLParser):
    _VOID = {"meta", "link", "input", "br", "img", "hr"}

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.root = _Node("#root", {}, None)
        self._at = self.root

    def handle_starttag(self, tag, attrs):
        node = _Node(tag, {k: v or "" for k, v in attrs}, self._at)
        self._at.children.append(node)
        if tag not in self._VOID:
            self._at = node

    def handle_endtag(self, tag):
        at = self._at
        while at is not self.root and at.tag != tag:
            at = at.parent
        if at is not self.root:
            self._at = at.parent

    def handle_data(self, data):
        self._at.children.append(data)


def _js_string(raw: str) -> str:
    return json.loads(f'"{raw}"')


_JS_STR = r'"((?:[^"\\]|\\.)*)"'


def _js_block(source: str, start: str) -> str:
    """From [start] to the end of its first { ... } block."""
    at = source.find(start)
    if at < 0:
        raise SystemExit(f"tools/mod_manager_ui/app.js: {start!r} not found")
    open_at = source.index("{", at)
    depth = 0
    for i in range(open_at, len(source)):
        depth += {"{": 1, "}": -1}.get(source[i], 0)
        if depth == 0:
            return source[at : i + 1]
    raise SystemExit(f"tools/mod_manager_ui/app.js: {start!r} never closes")


def _js_find(block: str, pattern: str, what: str) -> re.Match[str]:
    m = re.search(pattern, block, re.S)
    if m is None:
        raise SystemExit(f"tools/mod_manager_ui/app.js: {what} not found")
    return m


def build_mod_manager_ui() -> dict[str, object]:
    """The words of the Mod Manager's window the phone quotes, read from its own files."""
    tree = _Tree()
    tree.feed((MOD_MANAGER_UI_DIR / "index.html").read_text(encoding="utf-8"))
    doc = tree.root

    def last_span(step_id: str) -> str:
        head = doc.one(id=step_id).one(class_="wizard-step-head")
        return head.find_all("span")[-1].text()

    mods_tab = doc.one("section", id="tab-mods")
    runtime_h2, tweaks_h2 = mods_tab.find_all("h2")
    labels = {
        "guided_setup": doc.one("button", data_tab="guided").one(class_="nav-label").text(),
        "connect_step": last_span("wiz-step-connect"),
        "choose_step": last_span("wiz-step-choose"),
        "install_step": last_span("wiz-step-install"),
        "wizard_install": doc.one(id="btn-wiz-install").text(),
        "undo_section": last_span("wiz-step-undo"),
        "undo_last": doc.one(id="btn-wiz-undo-last").text(),
        "restore_stock": doc.one(id="btn-wiz-restore-stock").text(),
        "safe_title": doc.one(class_="safety-title").text(),
        "advanced_toggle": doc.one("label", class_="advanced-toggle").one("span").text(),
        "mods_tab": doc.one("button", data_tab="mods").one(class_="nav-label").text(),
        "runtime_section": runtime_h2.text(own=True),
        "runtime_pill": runtime_h2.one("span").text(),
        "add_custom": doc.one(id="btn-add-mod").text(),
        "tweaks_section": tweaks_h2.text(own=True),
        "tweaks_pill": tweaks_h2.one("span").text(),
        "install_bar": doc.one(id="btn-one-click-install").text(),
        "confirm_title": doc.one(id="confirm-title").text(),
        "confirm_check": doc.one("label", class_="confirm-check").one("span").text(),
        "confirm_button": doc.one(id="btn-confirm-proceed").text(),
    }

    js = (MOD_MANAGER_UI_DIR / "app.js").read_text(encoding="utf-8")
    pills = _js_block(js, "function statusPill(")
    status_labels = {
        key: _js_string(label)
        for key, label in re.findall(r'(\w+): \["pill-[\w-]+", ' + _JS_STR + r"\]", pills)
    }
    if set(status_labels) != {"verified", "usable", "experimental", "custom"}:
        raise SystemExit(f"tools/mod_manager_ui/app.js: statusPill labels changed: {sorted(status_labels)}")
    presets = _js_block(js, "const PRESETS = ")
    ram = _js_block(presets, "ram: {")
    ram_rec = _js_block(presets, "ram_rec: {")
    labels["preset_recommended"] = _js_string(_js_find(ram, r"title: " + _JS_STR, "PRESETS.ram.title").group(1))
    labels["preset_recording"] = _js_string(
        _js_find(ram_rec, r"title: " + _JS_STR, "PRESETS.ram_rec.title").group(1)
    )
    preset_tweaks = re.findall(
        r"(\w+): true", _js_find(ram_rec, r"tweaks: \{([^}]*)\}", "PRESETS.ram_rec.tweaks").group(1)
    )
    confirm = _js_block(js, "function plainConfirmation(")
    flash = _js_block(confirm, 'if (item.kind === "permanent_flash")')
    bootstrap = _js_block(confirm, 'if (item.kind === "debugger_bootstrap")')
    labels["first_time_setup"] = _js_string(
        _js_find(bootstrap, r"title: " + _JS_STR, "debugger_bootstrap title").group(1)
    )
    runtime = _js_block(js, "function renderRuntimeMods(")
    persistence_ram = _js_find(
        runtime, r"<strong>Persistence</strong><span>([^<]+)</span>", "the Persistence line"
    ).group(1)
    return {
        "source": ["tools/mod_manager_ui/index.html", "tools/mod_manager_ui/app.js"],
        "labels": labels,
        "preset_recording_tweaks": preset_tweaks,
        "status_labels": status_labels,
        "persistence_ram": persistence_ram,
        "permanent_message": _js_string(
            _js_find(flash, r"message: " + _JS_STR, "permanent_flash message").group(1)
        ),
    }


class _French:
    """tool/mods_catalog_fr.json: the French of each English text, and which were used."""

    def __init__(self, path: Path) -> None:
        self.path = path
        self.texts: dict[str, str] = json.loads(path.read_text(encoding="utf-8"))["texts"]
        self.used: set[str] = set()
        self.missing: list[str] = []

    def get(self, english: str) -> str | None:
        fr = self.texts.get(english)
        if fr is not None:
            self.used.add(english)
        return fr

    def require(self, english: str) -> str:
        fr = self.get(english)
        if fr is None:
            self.missing.append(english)
            return english
        return fr

    def translations(self, entry: dict[str, object], fields: tuple[str, ...], *, required: bool) -> dict[str, str] | None:
        """French for [entry]'s non-empty [fields]: all of them, or None when one is missing."""
        texts = {f: entry[f] for f in fields if entry.get(f)}
        if required:
            return {f: self.require(str(t)) for f, t in texts.items()}
        found = {f: self.texts.get(str(t)) for f, t in texts.items()}
        if any(v is None for v in found.values()):
            return None
        return {f: self.get(str(t)) for f, t in texts.items()}

    def problems(self) -> list[str]:
        out = [f"no French for: {t!r}" for t in dict.fromkeys(self.missing)]
        out += [f"French no longer used (the English changed?): {t!r}" for t in self.texts if t not in self.used]
        return out


def build_app_catalog(french_path: Path = FRENCH) -> dict[str, object]:
    catalog = _load_catalog_module()
    french = _French(french_path)
    targets = []
    with tempfile.TemporaryDirectory() as tmp:
        empty = Path(tmp)
        for target_id in catalog.SUPPORTED_CATALOG_TARGETS:
            built = catalog.build_catalog(
                root=empty / "root",
                data_dir=empty / "data",
                bundle_dir=empty / "bundle",
                target_id=target_id,
            )
            if any(not m["builtin"] for m in built["runtime_mods"]):
                raise RuntimeError("custom mods leaked into the built-in catalog")
            targets.append(
                {
                    "target_id": built["target_id"],
                    "target_model": built["target_model"],
                    "firmware_version": built["firmware_version"],
                    "max_active_runtime_mods": built["max_active_runtime_mods"],
                    "runtime_mods": [
                        {k: m[k] for k in RUNTIME_FIELDS} for m in built["runtime_mods"]
                    ],
                    "pmca_tweaks": [
                        {k: t[k] for k in TWEAK_FIELDS} for t in built["pmca_tweaks"]
                    ],
                }
            )
    # build_catalog clears default_enabled when the .mod file is missing; the
    # phone needs the catalog's own choice (the Mod Manager's "Recommended").
    specs = {
        (target_id, spec.id): spec
        for target_id, group in (
            ("ilce_6400", catalog.BUILTIN_RUNTIME_MODS),
            ("ilce_6400a", catalog.BUILTIN_RUNTIME_MODS_ILCE6400A),
        )
        for spec in group
    }
    for target in targets:
        required = target["target_id"] == FRENCH_REQUIRED_TARGET
        for mod in target["runtime_mods"]:
            mod["default_enabled"] = specs[(target["target_id"], mod["id"])].default_enabled
            fr = french.translations(mod, RUNTIME_TEXTS, required=required)
            mod["translations"] = {"fr": fr} if fr else {}
        for tweak in target["pmca_tweaks"]:
            fr = french.translations(tweak, TWEAK_TEXTS, required=True)
            tweak["translations"] = {"fr": fr}

    ui = build_mod_manager_ui()
    ui["translations"] = {
        "fr": {
            "status_labels": {k: french.require(v) for k, v in ui["status_labels"].items()},
            "persistence_ram": french.require(ui["persistence_ram"]),
            "permanent_message": french.require(ui["permanent_message"]),
        }
    }
    problems = french.problems()
    if problems:
        raise SystemExit(
            f"{french_path.name} is out of step with the Mod Manager:\n  " + "\n  ".join(problems)
        )
    return {
        "source": "src/a6400/mod_manager/catalog.py",
        "generator": "apps/android/bionz_look_lab/tool/gen_mods_catalog.py",
        "translations_source": "apps/android/bionz_look_lab/tool/mods_catalog_fr.json",
        "mod_manager_ui": ui,
        "targets": targets,
    }


def render(french_path: Path = FRENCH) -> str:
    return json.dumps(build_app_catalog(french_path), indent=2, ensure_ascii=False) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--check",
        action="store_true",
        help="exit 1 when the committed JSON differs from catalog.py, the Mod Manager window or the French",
    )
    parser.add_argument("--output", type=Path, default=OUTPUT, help="the catalog to write or check")
    parser.add_argument("--french", type=Path, default=FRENCH, help="the French texts (tests only)")
    args = parser.parse_args()
    output = args.output.resolve()
    shown = output.relative_to(REPO_ROOT) if output.is_relative_to(REPO_ROOT) else output
    text = render(args.french)
    if args.check:
        current = output.read_text(encoding="utf-8") if output.is_file() else ""
        if current != text:
            print(f"{shown} is out of date; run {Path(__file__).name}.")
            return 1
        print(f"{shown} is up to date.")
        return 0
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(text, encoding="utf-8")
    print(f"Wrote {shown}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
