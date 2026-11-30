#!/usr/bin/env python3
"""Write the app's table of WiFiSync packages (lib/onboarding/wifisync_packages.g.dart).

The app tells the camera's model, firmware and build from what WiFiSync reports.
WiFiSync's GET /status camera_id is a constant of each package:

    cfg.camera_id = 0xA6400000u | (uint32_t)(LIBFSYS_FNV4096 & 0x00FFFFFFu);

(mods/wifisync/wifisync_mod.c), where LIBFSYS_FNV4096 is the FNV-1a of the
first 4096 bytes of the camera's /usr/lib/libInfraFsys.so that the package
pins, one value per build target (``#ifdef TARGET_...`` blocks, chosen by
``build_wsl.sh --target``). The same FNV, read over USB, names the build of a
camera that does not run WiFiSync yet.

This script reads those constants from the mod's sources, so the table cannot
drift from them. The model, firmware and build of each target are the facts the
mod's README states; the script checks that the README and build_wsl.sh still
name each target and build, and that the camera_id formula is unchanged.

The Mods tab reads the same fingerprint over USB to choose a mod file per build:
``assets/mods/phone_mods.json`` carries its own copy (``build_probe``, written
by ``tool/fetch_mods.py`` from the same ``LIBFSYS_FNV4096`` constants). Both are
derived from ``wifisync_mod.c``; this script fails, when it writes and with
``--check``, if they name a fingerprint's build differently or if one lacks a
fingerprint the other has, so the two tables cannot drift apart.

The sources come from the working tree, or from a git ref (``--ref``): this
app branch may carry an older mods/ folder than the mod's own branch. The ref
is written in the generated file, and ``--check`` reads it from there.

Usage, from anywhere:
    python3 apps/android/bionz_look_lab/tool/gen_wifisync_builds.py --ref upstream/main
    python3 apps/android/bionz_look_lab/tool/gen_wifisync_builds.py --check   # fail if stale
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

APP_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = APP_DIR.parents[2]
MOD_DIR = "mods/wifisync"
OUTPUT = APP_DIR / "lib" / "onboarding" / "wifisync_packages.g.dart"
PHONE_MODS = APP_DIR / "assets" / "mods" / "phone_mods.json"

# target (build_wsl.sh --target), its -D define (None: the default package),
# model, firmware shown in the menu, Sony CE Linux build (mods/wifisync/README.md).
TARGETS = (
    ("ilce_6400", None, "ILCE-6400", "2.00", "8.2.6.0"),
    ("ilce_6400_8257", "TARGET_ILCE6400_8257", "ILCE-6400", "2.00", "8.2.5.7"),
)

CAMERA_ID_FORMULA = re.compile(
    r"camera_id\s*=\s*0xA6400000u\s*\|\s*\(uint32_t\)\(LIBFSYS_FNV4096\s*&\s*0x00FFFFFFu\)"
)
SOURCE_LINE = re.compile(r"^// Source: (\S+)$", re.MULTILINE)


class Stale(Exception):
    pass


def read_source(name: str, ref: str | None) -> str:
    path = f"{MOD_DIR}/{name}"
    if ref is None:
        return (REPO_ROOT / path).read_text(encoding="utf-8")
    return subprocess.run(
        ["git", "-C", str(REPO_ROOT), "show", f"{ref}:{path}"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout


def defines_for(source: str, defined: set[str]) -> dict[str, str]:
    """#define NAME VALUE lines active with [defined], through #ifdef/#ifndef/#else/#endif."""
    out: dict[str, str] = {}
    stack: list[tuple[bool, bool]] = []  # (this branch active, parent active)
    active = True
    for raw in source.splitlines():
        line = raw.strip()
        if m := re.match(r"#\s*if(n?)def\s+(\w+)", line):
            taken = (m.group(2) in defined) != (m.group(1) == "n")
            stack.append((taken, active))
            active = active and taken
        elif re.match(r"#\s*if\b", line):
            raise Stale(f"unsupported conditional in wifisync_mod.c: {line}")
        elif re.match(r"#\s*else\b", line):
            taken, parent = stack[-1]
            stack[-1] = (not taken, parent)
            active = parent and not taken
        elif re.match(r"#\s*endif\b", line):
            _, parent = stack.pop()
            active = parent
        elif active and (m := re.match(r"#\s*define\s+(\w+)\s+(\S+)", line)):
            out[m.group(1)] = m.group(2)
    return out


def packages(ref: str | None) -> list[dict[str, object]]:
    mod = read_source("wifisync_mod.c", ref)
    build_sh = read_source("build_wsl.sh", ref)
    readme = read_source("README.md", ref)
    if not CAMERA_ID_FORMULA.search(mod):
        raise Stale("wifisync_mod.c no longer sets camera_id from LIBFSYS_FNV4096 as this table assumes")
    out = []
    for target, define, model, firmware, build in TARGETS:
        if define is not None and not re.search(
            rf'"\$TARGET"\s*==\s*"{target}".*?-D{define}=1', build_sh, re.DOTALL
        ):
            raise Stale(f"build_wsl.sh does not build --target {target} with -D{define}")
        if target not in readme or build not in readme:
            raise Stale(f"README.md does not name target {target} and build {build}")
        value = defines_for(mod, {define} if define else set()).get("LIBFSYS_FNV4096")
        if value is None:
            raise Stale(f"no LIBFSYS_FNV4096 for target {target}")
        fnv = int(value.rstrip("uUlL"), 16)
        out.append(
            {
                "target": target,
                "model": model,
                "firmware": firmware,
                "build": build,
                "fnv": fnv,
                "camera_id": 0xA6400000 | (fnv & 0x00FFFFFF),
            }
        )
    return out


def check_build_probe(pkgs: list[dict[str, object]]) -> None:
    """The Mods tab's fingerprint table (phone_mods.json build_probe) must
    name every package's fingerprint with the same build, and nothing more."""
    import json

    manifest = json.loads(PHONE_MODS.read_text(encoding="utf-8"))
    for target in manifest.get("targets", []):
        probe = target.get("build_probe")
        if not isinstance(probe, dict):
            continue
        model = target.get("model")
        table = {k.lower(): v for k, v in probe.get("fnv1a32", {}).items()}
        ours = {f"{p['fnv']:08x}": p["build"] for p in pkgs if p["model"] == model}
        if table != ours:
            raise Stale(
                f"{PHONE_MODS.relative_to(REPO_ROOT)} build_probe for {model} {table} "
                f"differs from the WiFiSync packages {ours}: run tool/fetch_mods.py"
            )


def render(ref: str | None) -> str:
    source = ref or "working-tree"
    rows = []
    pkgs = packages(ref)
    check_build_probe(pkgs)
    for p in pkgs:
        rows.append(
            "  WifiSyncPackage(\n"
            f"    cameraId: '{p['camera_id']:08x}',\n"
            f"    libFsysFnv4096: '{p['fnv']:08x}',\n"
            f"    target: '{p['target']}',\n"
            f"    modelCode: '{p['model']}',\n"
            f"    firmware: '{p['firmware']}',\n"
            f"    build: '{p['build']}',\n"
            "  ),\n"
        )
    return (
        "// GENERATED by tool/gen_wifisync_builds.py from mods/wifisync\n"
        "// (wifisync_mod.c, build_wsl.sh, README.md). Do not edit: run the tool.\n"
        f"// Source: {source}\n"
        "\n"
        "import 'camera_identity.dart' show WifiSyncPackage;\n"
        "\n"
        "/// Every WiFiSync package, one per build target, with the camera_id its\n"
        "/// /status reports and the libInfraFsys.so fingerprint it pins.\n"
        "const wifiSyncPackages = <WifiSyncPackage>[\n" + "".join(rows) + "];\n"
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--ref", help="git ref to read mods/wifisync from (default: the working tree)")
    parser.add_argument("--check", action="store_true", help="fail if the generated file is stale")
    args = parser.parse_args()
    ref = args.ref
    if args.check and ref is None and OUTPUT.is_file():
        m = SOURCE_LINE.search(OUTPUT.read_text(encoding="utf-8"))
        if m and m.group(1) != "working-tree":
            ref = m.group(1)
    try:
        text = render(ref)
    except (Stale, subprocess.CalledProcessError, OSError) as e:
        print(f"gen_wifisync_builds: {e}", file=sys.stderr)
        return 1
    if args.check:
        if not OUTPUT.is_file() or OUTPUT.read_text(encoding="utf-8") != text:
            print(f"{OUTPUT.relative_to(REPO_ROOT)} is stale: run tool/gen_wifisync_builds.py", file=sys.stderr)
            return 1
        print(f"{OUTPUT.relative_to(REPO_ROOT)} is up to date ({ref or 'working tree'}).")
        return 0
    OUTPUT.write_text(text, encoding="utf-8")
    print(f"wrote {OUTPUT.relative_to(REPO_ROOT)} from {ref or 'the working tree'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
