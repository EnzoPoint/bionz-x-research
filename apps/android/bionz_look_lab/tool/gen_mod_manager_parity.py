#!/usr/bin/env python3
"""Write the Mod Manager parity fixtures the phone's Kotlin tests replay.

The phone must do exactly what the Mac Mod Manager does. This script runs the Mac's
own code on the same inputs, with fakes instead of USB, and records what it sends,
what it computes and what it writes:

* ``identity_scsi.json``: PMCA's detect_msc_camera() through a fake mass-storage
  driver: every SCSI command (TEST UNIT READY, INQUIRY, GetModelInfo, updater
  INIT/QUERY_VERSION) with its data, and the identity it returns.
* ``detect_*.json``: CameraService.detect_camera() through the real
  tools.camera_debugger.Debugger and a frame-level fake camera: every 4096-byte
  request and reply, and the dict it returns.
* ``sync_*.json``: CameraService.plan_install() + execute_install() (install, hot
  reload of an updated mod, guard failure): every frame, the plan, the receipt.
* ``plans.json``: plan_install() on a set of camera states and selections.
* ``smod.json`` / ``mlv2_build.json``: parse_smod() and validate_mlv2_build() on
  synthetic files (no release binary is committed).

Nothing here talks to a camera. Run from the repository root with the Mod Manager's
Python (it needs PMCA from .cache/Sony-PMCA-RE and pycryptodome):

    .venv-gui/bin/python apps/android/bionz_look_lab/tool/gen_mod_manager_parity.py
"""
from __future__ import annotations

from contextlib import contextmanager
from datetime import datetime
import hashlib
import json
from pathlib import Path
import struct
import sys
import tempfile
from unittest import mock

ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(ROOT))
OUT = Path(__file__).resolve().parents[1] / "android" / "app" / "src" / "test" / "resources" / "parity"

from tools import camera_debugger as cd  # noqa: E402
from src.a6400.mod_manager.camera_service import CameraService, TARGET_MLV2_LAYOUTS  # noqa: E402
from src.a6400.mod_manager.catalog import _custom_entry  # noqa: E402
from src.a6400.mod_manager.smod import SMOD_MAGIC, SMOD_V2_NO_FIXUP, fnv1a_32, parse_smod, SmodError  # noqa: E402
from src.a6400.mod_manager.tools_bundle import validate_mlv2_build  # noqa: E402
from tools.research.reload_mod import hook_bytes, parse_smod_v2  # noqa: E402

# ---------------------------------------------------------------------------
# Inputs shared by every scenario (the phone tests rebuild them from the JSON).
# ---------------------------------------------------------------------------
IM_PID = 152
VIEW_BIAS, TESTCMD_BIAS = -0x61000, 0x27B8000


def layout_bases(layout: str) -> tuple[int, int]:
    """viewUnified2.so and libtestcmd.so bases on the fake camera, from the Mac's reference layout."""
    ref = TARGET_MLV2_LAYOUTS[layout]
    return ref["ref_view_base"] + VIEW_BIAS, ref["ref_testcmd_base"] + TESTCMD_BIAS


ENTRIES = (0x05662B01, 0x05662B51, 0x05662B61)
STOCK_HOOKS = {
    "set_root": bytes.fromhex("044600af51b100f5c23303f52b731960"),
    "refresh": bytes.fromhex("2de9f04f9bb006af044607f120004ff0"),
    "open_item": bytes.fromhex("00f5c23303f52c732de9f043"),
}
V2_TAILS = {
    "set_root": bytes.fromhex("00bf00bf00bf00bf"),
    "refresh": bytes.fromhex("00bf00bf00bf4ff0"),
    "open_item": bytes.fromhex("2de9f043"),
}
INFO_V1 = ("A6400_USB_DEBUG_V1\npid=1793\nuid=0\neuid=0\ngid=0\ntransport=usb_extcmd\nfeature=0x23\n"
           "ops=info,read,exec,vmem,processes,threads,exit\nexec_timeout_ms=5000\nmax_data=4064\n")
PS_TEXT = f"1 init\n412 syslogd\n{IM_PID} im.elf\n1793 a6400_usb_debugd\n"
LIBOBJ_TARGET = 0x06309DC0  # the touch mod's first hook target (protocol map 3.3)


def maps_text(layout: str = "ilce_6400") -> str:
    view_base, testcmd_base = layout_bases(layout)
    lines = [f"00008000-01e3c000 r-xp 00000000 1f:07 512 /usr/bin/im.elf"]
    # Enough unrelated mappings to need several 4064-byte READ blocks.
    for i in range(80):
        lo = 0x40000000 + i * 0x10000
        lines.append(f"{lo:08x}-{lo + 0x1000:08x} rw-p 00000000 00:00 0 [anon:pad{i:03d}]")
    lines += [
        f"{testcmd_base:08x}-{testcmd_base + 0x3000:08x} r-xp 00000000 1f:07 640 /usr/lib/libtestcmd.so",
        f"{testcmd_base + 0x3000:08x}-{testcmd_base + 0x4000:08x} rw-p 00002000 1f:07 640 /usr/lib/libtestcmd.so",
        f"{view_base:08x}-{view_base + 0x8AC000:08x} r-xp 00000000 1f:07 700 /usr/lib/viewUnified2.so",
        # The library the mods' own hooks patch (hot-reload checks read there).
        "05d18000-07144000 r-xp 00000000 1f:07 812 /usr/lib/libObj.so",
    ]
    return "\n".join(lines) + "\n"


def make_build() -> dict[str, bytes]:
    core = (b"MLCR" + b"/tmp_bt/mlv2/reload\x00").ljust(1500, b"\xa5")
    req = struct.pack("<4I3I2I", 0x51324C4D, 2, 0x05662800, 1008, *ENTRIES, 0xE5F08B1F, 2).ljust(100, b"\x11")
    guard = bytes((i * 7) & 0xFF for i in range(2000))
    build_json = json.dumps({
        "core": {"sha256": hashlib.sha256(core).hexdigest()},
        "request": {"sha256": hashlib.sha256(req).hexdigest()},
    }).encode()
    return {"core.bin": core, "mlv2.req": req, "mlv2_guard_arm": guard, "build.json": build_json}


def make_smod(name: str, code_len: int, *, hooks=(), flags: int = 0, reloc: bytes | None = None,
              on_off: int = 0, off_off: int = 0) -> bytes:
    code = bytes((i * 13 + len(name)) & 0xFF for i in range(code_len))
    hdr = struct.pack("<III32s6I", SMOD_MAGIC, 2, flags, name.encode()[:31], len(code), fnv1a_32(code),
                      64, on_off, off_off, len(hooks))
    blob = bytearray(hdr)
    for target, orig, tmpl, fixup in hooks:
        blob += struct.pack("<IBB2x16s16s", target, len(orig), fixup, orig.ljust(16, b"\0"), tmpl.ljust(16, b"\0"))
    blob += code
    if reloc is not None:
        blob += reloc
    return bytes(blob)


def reloc_table(nlib: int = 1, relocs=(8, 12)) -> bytes:
    body = struct.pack("<IHH", 0x31434C52, nlib, len(relocs))
    for i in range(nlib):
        body += struct.pack("<II24s", 0x05D18000, 0x07144000, b"libObj.so")
    body += b"".join(struct.pack("<I", r) for r in relocs)
    return body + struct.pack("<I", fnv1a_32(body))


TOUCH_MOD = make_smod(
    "Menu Touch Full",
    800,
    hooks=[(LIBOBJ_TARGET, bytes.fromhex("2de9f04788b04ff014080122"), bytes.fromhex("dff800f0000000000000bf00"), 4)],
    on_off=0x51,
    off_off=0x51,
)
TOUCH_MOD_V2 = TOUCH_MOD[:-1] + b"\x00"  # an updated build: different bytes, same header
TOUCH_MOD_V2 = make_smod(
    "Menu Touch Full",
    804,
    hooks=[(LIBOBJ_TARGET, bytes.fromhex("2de9f04788b04ff014080122"), bytes.fromhex("dff800f0000000000000bf00"), 4)],
    on_off=0x51,
    off_off=0x51,
)
# A second catalog mod for multi-mod sessions (synthetic bytes, own hook).
REAR_MOD = make_smod(
    "Rear LCD 60fps",
    640,
    hooks=[(0x06310000, bytes.fromhex("2de9f0414ff00004"), bytes.fromhex("dff800f000000000"), 4)],
    on_off=0x41,
    off_off=0x41,
)
# Mod Loader logs (mlv2_sys.h ml_log): one mod still on, or every mod switched off again.
LOG_ONE_ON = b"core_init 00000002\ncore_load 1a2b3c4d\nmod_on 07e1d001\n"
LOG_ALL_OFF = LOG_ONE_ON + b"mod_off 07e1d001\n"
PROC_MOUNTS = "rootfs / rootfs rw 0 0\n/dev/nflasha7 / ext2 ro,relatime 0 0\ntmpfs /tmp_bt tmpfs rw,relatime,size=1024k 0 0\n"
# A staged catalog mod the selection leaves OFF (plan_install removes it), and
# a custom one outside the catalog (never removed).
ARRIVEDERCI_STAGED = b"SMOD staged Arrivederci build" + bytes(64)
# A catalog mod the phone can install but the selection leaves OFF: removed on both sides.
SENSOR_MOD = make_smod("Open Gate Sensor", 480, on_off=0x31, off_off=0x31)
CUSTOM_STAGED = b"SMOD custom WiFiSync POC" + bytes(48)
# A custom .mod imported on the Mac ("+ Add Custom .mod"): catalog.py's _custom_entry().
CUSTOM_MOD = make_smod("Custom Probe", 520, on_off=0x21, off_off=0x21)


# ---------------------------------------------------------------------------
# A frame-level camera, answering like a6400_usb_debugd.c (v1) and BusyBox.
# ---------------------------------------------------------------------------
class FakeCamera:
    def __init__(self, *, hooks: str = "stock", files: dict[str, bytes] | None = None,
                 guard_install_output: str | None = None, layout: str = "ilce_6400"):
        self.layout = layout
        self.hooks = hooks
        self.files: dict[str, bytes] = dict(files or {})
        self.guard_install_output = guard_install_output
        self.uptime = 4242.17
        self.mem: dict[int, bytes] = {}
        self.frames: list[dict[str, str]] = []
        self.reload_base = 0x07F00001

    # Each request and reply, trimmed to header + payload (the rest is zero).
    def exchange(self, request: bytes) -> bytes:
        reply = self._handle(request)
        assert len(request) == cd.FRAME_SIZE and len(reply) == cd.FRAME_SIZE
        self.frames.append({"req": trim(request).hex(), "rep": trim(reply).hex()})
        return reply

    def _reply(self, op, rid, data=b"", status=0, flags=0, arg0=0, arg1=0) -> bytes:
        return (cd.HEADER.pack(cd.MAGIC, 1, op, rid, status, len(data), flags, arg0, arg1) + data).ljust(cd.FRAME_SIZE, b"\0")

    def _hook_bytes(self, name: str, size: int) -> bytes:
        if self.hooks == "v2":
            idx = list(STOCK_HOOKS).index(name)
            entry = (ENTRIES[idx] + TESTCMD_BIAS) & 0xFFFFFFFF
            return (b"\xdf\xf8\x00\xf0" + struct.pack("<I", entry) + V2_TAILS[name])[:size]
        return STOCK_HOOKS[name][:size]

    def _handle(self, raw: bytes) -> bytes:
        magic, version, op, rid, status, length, flags, arg0, arg1 = cd.HEADER.unpack_from(raw)
        payload = raw[cd.HEADER.size:cd.HEADER.size + length]
        if op == cd.OP_INFO:
            return self._reply(op, rid, INFO_V1.encode())
        if op == cd.OP_PS:
            return self._reply(op, rid, PS_TEXT.encode())
        if op == cd.OP_READ:
            path = payload.decode()
            if path == f"/proc/{IM_PID}/maps":
                data = maps_text(self.layout).encode()
            elif path in self.files:
                data = self.files[path]
            else:
                return self._reply(op, rid, status=-2)
            return self._reply(op, rid, data[arg0:arg0 + arg1])
        if op == cd.OP_MEM:
            (size,) = struct.unpack("<I", payload)
            for name, (ref, hsize) in TARGET_MLV2_LAYOUTS[self.layout]["hooks"].items():
                if arg1 == (ref + VIEW_BIAS) & 0xFFFFFFFF and size == hsize:
                    return self._reply(op, rid, self._hook_bytes(name, size))
            if arg1 in self.mem:
                return self._reply(op, rid, self.mem[arg1][:size])
            return self._reply(op, rid, bytes(size))
        if op == cd.OP_EXEC:
            out, code = self._shell(payload.decode())
            return self._reply(op, rid, out.encode(), status=code)
        if op == cd.OP_PING:
            return self._reply(op, rid, status=-38)
        return self._reply(op, rid, status=-38)

    def _guard_state(self) -> str:
        return f"STATE hooks={self.hooks} v1_build=-1 shim={'shim' if self.hooks == 'v2' else 'zero'}"

    def _shell(self, cmd: str) -> tuple[str, int]:
        if cmd == "cat /proc/uptime":
            text = f"{self.uptime:.2f} 3999.01\n"
            self.uptime += 30.5
            return text, 0
        if cmd == f"cat /proc/{IM_PID}/comm":
            return "im.elf\n", 0
        if cmd == "test -f /tmp_bt/mlv2/core.bin && echo YES":
            return ("YES\n", 0) if "/tmp_bt/mlv2/core.bin" in self.files else ("", 1)
        if cmd == 'for f in /tmp_bt/mods/*.mod; do [ -f "$f" ] && echo "$f"; done':
            mods = sorted(p for p in self.files if p.startswith("/tmp_bt/mods/") and p.endswith(".mod")
                          and not p.split("/")[-1].startswith("."))
            return "".join(f"{p}\n" for p in mods), 0
        if cmd == "tail -n 20 /tmp_bt/mods/mod_loader.log 2>/dev/null":
            log = self.files.get("/tmp_bt/mods/mod_loader.log", b"").decode()
            return "\n".join(log.splitlines()[-20:]) + ("\n" if log else ""), 0
        if cmd == "mkdir -p /tmp_bt/mlv2 /tmp_bt/mods 2>/dev/null && echo OK":
            return "OK\n", 0
        if cmd.startswith("echo -ne "):
            body, _, rest = cmd[len("echo -ne '"):].partition("'")
            append = rest.startswith(" >> ")
            path = rest[4:] if append else rest[3:]
            data = bytes.fromhex(body.replace("\\x", ""))
            self.files[path] = (self.files.get(path, b"") + data) if append else data
            return "", 0
        if cmd == "chmod 700 /tmp_bt/mlv2_guard":
            return "", 0
        if cmd == "/tmp_bt/mlv2_guard check /tmp_bt/mlv2.req; echo GUARD_EXIT=$?":
            return (f"TARGET pid={IM_PID}\nFREEZE threads=21\n{self._guard_state()}\nRESUME count=21 result=0\n"
                    "MLV2_RESULT=0 changed=0\nGUARD_EXIT=0\n"), 0
        if cmd == "/tmp_bt/mlv2_guard install /tmp_bt/mlv2.req; echo GUARD_EXIT=$?":
            if self.guard_install_output is not None:
                return self.guard_install_output, 0
            state = self._guard_state()
            self.hooks = "v2"
            return (f"TARGET pid={IM_PID}\nFREEZE threads=21\n{state}\nINSTALLED shim=05662800\n"
                    "RESUME count=21 result=0\nMLV2_RESULT=0 changed=1\nGUARD_EXIT=0\n"), 0
        if cmd.startswith("mv -f "):
            src, dst = cmd[len("mv -f "):].split(" ")
            self.files[dst] = self.files.pop(src)
            if dst == "/tmp_bt/mlv2/reload":
                # The core consumes the request at once and loads the new copy.
                name = self.files.pop(dst).decode().strip()
                smod = parse_smod_v2(self.files[f"/tmp_bt/mods/{name}"])
                for h in smod["hooks"]:
                    self.mem[h["target"]] = hook_bytes(h, self.reload_base)
                self.files["/tmp_bt/mlv2/reload.result"] = f"reload_ok {self.reload_base:08x}\n".encode()
            return "", 0
        if cmd.startswith("rm -f "):
            for p in cmd[len("rm -f "):].split(" "):
                self.files.pop(p, None)
            return "", 0
        if cmd == "cat /tmp_bt/mlv2/reload.result 2>/dev/null; test -f /tmp_bt/mlv2/reload && echo PENDING":
            out = self.files.get("/tmp_bt/mlv2/reload.result", b"").decode()
            if "/tmp_bt/mlv2/reload" in self.files:
                out += "PENDING\n"
            return out, 0
        raise AssertionError(f"command outside the Mac flow: {cmd!r}")


def trim(frame: bytes) -> bytes:
    length = struct.unpack_from("<I", frame, 16)[0]
    return frame[:cd.HEADER.size + length]


class FakeTransport:
    def __init__(self, camera: FakeCamera, identity: dict[str, str]):
        self.camera = camera
        self.identity = identity

    @contextmanager
    def debugger_session(self):
        yield cd.Debugger(self.camera.exchange)

    def detect_msc_identity(self) -> dict[str, str]:
        return dict(self.identity)


# ---------------------------------------------------------------------------
# PMCA identity through a fake mass-storage driver.
# ---------------------------------------------------------------------------
INQUIRY = (b"\x00\x80\x02\x02\x1f\x00\x00\x00" + b"Sony    " + b"DSC".ljust(16) + b"1.00")
SERIAL = b"\x01\x02\x03\x04"


def model_reply(model: bytes = b"ILCE-6400") -> bytes:
    plist = b"<plist/>"
    payload = struct.pack("<I", len(plist)) + plist + b"\0\0\0\0" + bytes([len(model)]) + model + bytes.fromhex("0032858730") + SERIAL
    return (struct.pack("<IHH8x", len(payload), 1, 1) + payload).ljust(0x2000, b"\0")


def updater_reply(command: int, body: bytes) -> bytes:
    hdr = struct.pack("<IHHHH20x", len(body), 0x100, command, 1, 0)
    return (hdr + body).ljust(512, b"\0")


class FakeMscDriver:
    """pmca BaseMscDriver: sendCommand / sendWriteCommand / sendReadCommand / reset."""

    def __init__(self, model: bytes = b"ILCE-6400"):
        self.model = model
        self.commands: list[dict[str, object]] = []
        self.last_updater = None

    def reset(self):
        pass

    def _log(self, cdb, out=None, read=0, reply=None):
        self.commands.append({"cdb": bytes(cdb).hex(), "out": out.hex() if out is not None else None,
                              "read": read, "reply": reply.hex() if reply is not None else None})

    def sendCommand(self, command):
        self._log(command)
        return (0, 0, 0)

    def sendWriteCommand(self, command, data):
        self._log(command, out=bytes(data))
        if command[0] == 0x7A and command[1] == 0:
            self.last_updater = struct.unpack_from("<H", data, 6)[0]
        return (0, 0, 0)

    def sendReadCommand(self, command, size):
        if command[0] == 0x12:
            reply = INQUIRY[:size]
        elif command[0] == 0x7A and command[1] == 1:
            reply = model_reply(self.model)[:size]
        elif command[0] == 0x7A and command[1] == 0:
            body = struct.pack("<5I", 0x10000, 0x10000, 1000, 0, 0) if self.last_updater == 1 else struct.pack("<4H", 0, 2, 0, 2)
            reply = updater_reply(self.last_updater, body)[:size]
        else:
            raise AssertionError(f"unexpected read {bytes(command).hex()}")
        self._log(command, read=size, reply=reply)
        return (0, 0, 0), reply


def pmca_root() -> Path:
    """The Mod Manager's PMCA checkout: this tree's .cache, or the main checkout's for a worktree."""
    import subprocess
    candidates = [ROOT / ".cache" / "Sony-PMCA-RE"]
    common = subprocess.run(["git", "rev-parse", "--git-common-dir"], cwd=ROOT, capture_output=True, text=True)
    if common.returncode == 0:
        candidates.append((ROOT / common.stdout.strip()).resolve().parent / ".cache" / "Sony-PMCA-RE")
    for c in candidates:
        if (c / "pmca" / "usb" / "sony.py").is_file():
            return c
    raise SystemExit("PMCA not found in .cache/Sony-PMCA-RE (run the Mod Manager's Download / Prepare Tools once)")


def identity_fixture(model: bytes = b"ILCE-6400") -> dict[str, object]:
    sys.path.insert(0, str(pmca_root()))
    from pmca.usb.driver import USB_CLASS_MSC, UsbDeviceHandle
    import tools.camera_debugger as camdbg
    from tools.setup_usb_debugger import detect_msc_camera

    driver = FakeMscDriver(model)

    class DriverList:
        def listDevices(self, vendor):
            yield UsbDeviceHandle(None, 0x054C, 0x0CA8), USB_CLASS_MSC, driver

    @contextmanager
    def fallback(find):
        yield find(DriverList())

    with mock.patch.object(camdbg, "pmca_device_with_fallback", fallback), mock.patch("builtins.print"):
        identity = detect_msc_camera()
    list_devices = driver.commands[:4]
    return {"commands": driver.commands, "list_devices": list_devices, "identity": identity}


# ---------------------------------------------------------------------------
# Catalog as the phone builds it: the bundled catalog.json, the touch mod
# available from the APK, every other file missing.
# ---------------------------------------------------------------------------
def phone_catalog(files: dict[str, tuple[Path, bytes]], target_id: str = "ilce_6400") -> dict[str, object]:
    """The app's catalog of [target_id] with the mods in [files] (id -> path, bytes) available."""
    raw = json.loads((Path(__file__).resolve().parents[1] / "assets" / "mods" / "catalog.json").read_text())
    target = next(t for t in raw["targets"] if t["target_id"] == target_id)
    mods = []
    for m in target["runtime_mods"]:
        path, data = files.get(m["id"], (None, None))
        available = path is not None
        mods.append({
            "id": m["id"], "title": m["title"], "filename": m["filename"],
            "exclusive_group": m["exclusive_group"], "warning": m["warning"],
            "available": available,
            "unavailable_reason": None if available else f"Missing {m['filename']}",
            "path": str(path) if available else None,
            "smod": parse_smod(data, filename=m["filename"]).to_dict() if available else None,
        })
    return {"target_id": target_id, "max_active_runtime_mods": target["max_active_runtime_mods"],
            "runtime_mods": mods, "pmca_tweaks": []}


def strip_catalog(catalog):
    return {**catalog, "runtime_mods": [{k: v for k, v in m.items() if k != "path"} for m in catalog["runtime_mods"]]}


def sync_scenario(tmp: Path, name: str, identity, *, camera: FakeCamera, mods: dict[str, bytes],
                  custom: dict[str, bytes] | None = None, off: dict[str, bytes] | None = None,
                  phone_files: dict[str, bytes] | None = None) -> dict[str, object]:
    """detect_camera(), plan_install() with [mods] (id -> bytes) and [custom] (file -> bytes) ON, execute_install()."""
    hooks_before = camera.hooks
    # What the phone's own checks will READ on this camera (the Mac never reads them).
    phone_reads = {
        "/proc/mounts": PROC_MOUNTS.encode().hex(),
        "/tmp_bt/mods/mod_loader.log": camera.files["/tmp_bt/mods/mod_loader.log"].hex()
        if "/tmp_bt/mods/mod_loader.log" in camera.files else None,
        **{path: data.hex() for path, data in (phone_files or {}).items()},
    }
    build_dir = tmp / f"build-{name}"
    build_dir.mkdir()
    for fname, data in make_build().items():
        (build_dir / fname).write_bytes(data)
    mlv2_status = validate_mlv2_build(build_dir)
    files = {}
    for mod_id, data in {**mods, **(off or {})}.items():
        mod_path = tmp / f"mod-{name}" / f"{mod_id}.mod"
        mod_path.parent.mkdir(exist_ok=True)
        mod_path.write_bytes(data)
        files[mod_id] = (mod_path, data)
    catalog = phone_catalog(files)
    for fname, data in (custom or {}).items():
        path = tmp / f"custom-{name}" / fname
        path.parent.mkdir(exist_ok=True)
        path.write_bytes(data)
        catalog["runtime_mods"].append(_custom_entry(path, parse_smod(data, filename=fname)))
    selection = {"runtime_mods": {**{mod_id: True for mod_id in mods},
                                  **{f"custom:{fname}": True for fname in (custom or {})}}, "pmca_tweaks": {}}
    svc = CameraService(root=ROOT, data_dir=tmp / f"data-{name}", transport=FakeTransport(camera, identity))
    detect_frames_start = len(camera.frames)
    cam = svc.detect_camera(mlv2_status=mlv2_status)
    detect_frames = camera.frames[detect_frames_start:]
    plan = svc.plan_install(selection, catalog, cam, mlv2_status)
    sync_start = len(camera.frames)
    error = None
    receipt = None
    events: list[dict[str, object]] = []
    with mock.patch("src.a6400.mod_manager.camera_service.time.sleep"):
        try:
            receipt = svc.execute_install(plan, catalog, mlv2_status, confirmed_permanent=True, progress_cb=events.append)
        except Exception as exc:  # the phone must fail the same way
            error = str(exc)
    receipt_text = None
    if receipt is not None:
        receipt_text = Path(str(receipt["receipt_path"])).read_text()
        receipt = {k: v for k, v in receipt.items() if k != "receipt_path"}
    return {
        "identity": identity,
        "mlv2_status": {k: v for k, v in mlv2_status.items() if k != "path"},
        "camera_before": {"hooks": hooks_before},
        "phone_reads": phone_reads,
        "detect_frames": detect_frames,
        "detect": cam,
        "catalog": catalog,
        "selection": selection,
        "plan": plan,
        "frames": camera.frames[sync_start:],
        "events": events,
        "receipt": receipt,
        "receipt_text": receipt_text,
        "error": error,
        "files_after": {k: hashlib.sha256(v).hexdigest() for k, v in sorted(camera.files.items())},
        "hooks_after": camera.hooks,
    }


# The phone's own read of the camera's Sony build (CameraBuild.kt): the first 4096 bytes of
# libInfraFsys.so on a synthetic 8.2.6.0 camera, and the fingerprint the phone's table
# maps to that build. The Mac never reads it.
LIBFSYS_FILE = "/usr/lib/libInfraFsys.so"
LIBFSYS_8260 = bytes((i * 29 + 5) & 0xFF for i in range(6000))


def phone_build(data: bytes, build: str) -> dict[str, object]:
    return {"path": LIBFSYS_FILE, "bytes": 4096, "fingerprint": f"{fnv1a_32(data[:4096]):08x}", "build": build}


def a6400a_scenario(tmp: Path) -> dict[str, object]:
    """An ILCE-6400A with the USB debugger: detect_camera() on its own layout, then plan_install()
    on its catalog. No Mod Loader v2 is published for it, and the Mac does not read its firmware
    (jiritsu_ram_only): the plan is blocked and the phone refuses (controller ruling)."""
    ident = identity_fixture(b"ILCE-6400A")
    camera = FakeCamera(layout="ilce_6400a")
    mod_path = tmp / "a6400a-touch.mod"
    mod_path.write_bytes(TOUCH_MOD)
    catalog = phone_catalog({"menu_touch_full": (mod_path, TOUCH_MOD)}, target_id="ilce_6400a")
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from fetch_mods import TARGETS  # noqa: PLC0415
    mlv2_status = {"available": False, "target_id": "ilce_6400a",
                   "error": next(t for t in TARGETS if t["target_id"] == "ilce_6400a")["loader_reason"]}
    svc = CameraService(root=ROOT, data_dir=tmp / "data-6400a", transport=FakeTransport(camera, ident["identity"]))
    cam = svc.detect_camera(mlv2_status=mlv2_status)
    selection = {"runtime_mods": {"menu_touch_full": True}, "pmca_tweaks": {}}
    plan = svc.plan_install(selection, catalog, cam, mlv2_status)
    return {
        "identity_scsi": ident,
        "identity": ident["identity"],
        "mlv2_status": mlv2_status,
        "detect_frames": camera.frames,
        "detect": cam,
        "catalog": catalog,
        "selection": selection,
        "plan": plan,
    }


def plan_cases(tmp: Path) -> list[dict[str, object]]:
    build_dir = tmp / "build-plans"
    build_dir.mkdir()
    for fname, data in make_build().items():
        (build_dir / fname).write_bytes(data)
    mlv2_ok = validate_mlv2_build(build_dir)
    mod_path = tmp / "plans-mod.mod"
    mod_path.write_bytes(TOUCH_MOD)
    catalog = phone_catalog({"menu_touch_full": (mod_path, TOUCH_MOD)})
    mtf_sha = hashlib.sha256(TOUCH_MOD).hexdigest()
    base = {"connected": True, "state": "debugger_ready", "debugger_active": True, "model_name": "ILCE-6400",
            "firmware_version": "2.00", "mlv2_hook_state": "unknown", "staged_mods": []}
    staged = lambda name, sha: {"filename": name, "remote_path": f"/tmp_bt/mods/{name}", "bytes": 10, "sha256": sha}
    cases = {
        "fresh": (base, {"menu_touch_full": True}, mlv2_ok),
        "already_same": ({**base, "mlv2_hook_state": "v2", "staged_mods": [staged("MenuTouchFull.mod", mtf_sha)]},
                         {"menu_touch_full": True}, mlv2_ok),
        "staged_hooks_unknown": ({**base, "staged_mods": [staged("MenuTouchFull.mod", mtf_sha)]}, {"menu_touch_full": True}, mlv2_ok),
        "update": ({**base, "mlv2_hook_state": "v2", "staged_mods": [staged("MenuTouchFull.mod", "0" * 64)]},
                   {"menu_touch_full": True}, mlv2_ok),
        "remove_managed_keep_custom": ({**base, "staged_mods": [staged("Arrivederci.mod", "1" * 64),
                                                                 staged("WiFiSync-8257-poc-3ce9da5d.mod", "2" * 64)]},
                                       {"menu_touch_full": True}, mlv2_ok),
        "unavailable_mod": (base, {"menu_touch_full": True, "arrivederci": True}, mlv2_ok),
        "unknown_mod": (base, {"menu_touch_full": True, "nope": True}, mlv2_ok),
        "exclusive": (base, {"open_gate_sensor": True, "open_gate_32": True}, mlv2_ok),
        "not_connected": ({**base, "connected": False, "state": "offline"}, {"menu_touch_full": True}, mlv2_ok),
        "blocked": ({**base, "state": "msc_blocked", "detail": "ILCE-6400A uses jiritsu_ram_only and does not allow the Senser FileControl debugger installer. Runtime mod deployment is blocked.", "model_name": "ILCE-6400A"}, {"menu_touch_full": True}, mlv2_ok),
        "unsupported": ({**base, "state": "msc_unsupported", "model_name": "ILCE-9"}, {"menu_touch_full": True}, mlv2_ok),
        "needs_bootstrap": ({**base, "state": "msc_verified", "debugger_active": False, "mlv2_hook_state": "none"}, {"menu_touch_full": True}, mlv2_ok),
        "no_mlv2": (base, {"menu_touch_full": True}, {"available": False, "error": "Missing Mod Loader v2 file(s): core.bin"}),
        "other_target_camera": ({**base, "model_name": "ZV-E10", "firmware_version": "2.00"}, {"menu_touch_full": True}, mlv2_ok),
        "nothing_selected": (base, {}, mlv2_ok),
    }
    svc = CameraService(root=ROOT, data_dir=tmp / "data-plans", transport=FakeTransport(FakeCamera(), {}))
    out = []
    for name, (camera, selection, mlv2) in cases.items():
        plan = svc.plan_install({"runtime_mods": selection, "pmca_tweaks": {}}, catalog, camera, mlv2)
        out.append({"name": name, "camera": camera, "selection": selection, "catalog": catalog,
                    "mlv2_status": {k: v for k, v in mlv2.items() if k != "path"}, "plan": plan})
    return out


def smod_cases() -> list[dict[str, object]]:
    plain = TOUCH_MOD
    with_reloc = make_smod("Reloc Mod", 64, flags=4, reloc=reloc_table(),
                           hooks=[(0x06309ECC, b"\x2d\xe9\xf0\x47", b"\xdf\xf8\x00\xf0", SMOD_V2_NO_FIXUP)])
    corrupt_code = bytearray(plain)
    corrupt_code[-1] ^= 0xFF
    bad_reloc = bytearray(with_reloc)
    bad_reloc[-1] ^= 0xFF
    bad_magic = b"XMOD" + plain[4:]
    bad_hook = bytearray(plain)
    bad_hook[68 + 4] = 17
    even_entry = make_smod("Even", 64, on_off=0x10)
    cases = [
        ("plain", plain, "MenuTouchFull.mod"),
        ("reloc", with_reloc, "Reloc.mod"),
        ("corrupt_code", bytes(corrupt_code), "MenuTouchFull.mod"),
        ("corrupt_reloc", bytes(bad_reloc), "Reloc.mod"),
        ("bad_magic", bad_magic, "MenuTouchFull.mod"),
        ("bad_hook_size", bytes(bad_hook), "MenuTouchFull.mod"),
        ("even_entry", even_entry, "Even.mod"),
        ("short", plain[:60], "MenuTouchFull.mod"),
        ("bad_name", plain, "../x.mod"),
        ("long_name", plain, "A" * 44 + ".mod"),
    ]
    out = []
    for name, data, fname in cases:
        try:
            result, error = parse_smod(data, filename=fname).to_dict(), None
        except SmodError as exc:
            result, error = None, str(exc)
        out.append({"name": name, "hex": data.hex(), "filename": fname, "result": result, "error": error})
    return out


def mlv2_build_cases(tmp: Path) -> list[dict[str, object]]:
    good = make_build()
    a6400a_req = struct.pack("<4I3I2I", 0x51324C4D, 2, 0x05D76800, 1008, *ENTRIES, 0, 2).ljust(100, b"\x11")
    a6400a = {**good, "mlv2.req": a6400a_req,
              "build.json": json.dumps({"core": {"sha256": hashlib.sha256(good["core.bin"]).hexdigest()},
                                        "request": {"sha256": hashlib.sha256(a6400a_req).hexdigest()}}).encode()}
    short_req = good["mlv2.req"][:20]
    short = {**good, "mlv2.req": short_req,
             "build.json": json.dumps({"core": {"sha256": hashlib.sha256(good["core.bin"]).hexdigest()},
                                       "request": {"sha256": hashlib.sha256(short_req).hexdigest()}}).encode()}
    cases = {
        "good": good,
        "core_mismatch": {**good, "core.bin": good["core.bin"][:-1] + b"\x00"},
        "request_mismatch": {**good, "mlv2.req": good["mlv2.req"][:-1] + b"\x00"},
        "missing_guard": {k: v for k, v in good.items() if k != "mlv2_guard_arm"},
        "short_request": short,
        "a6400a_shim": a6400a,
    }
    out = []
    for name, files in cases.items():
        d = tmp / f"mlv2-{name}"
        d.mkdir()
        for fname, data in files.items():
            (d / fname).write_bytes(data)
        try:
            result, error = {k: v for k, v in validate_mlv2_build(d).items() if k != "path"}, None
        except ValueError as exc:
            result, error = None, str(exc)
        out.append({"name": name, "files": {k: v.hex() for k, v in files.items()}, "result": result, "error": error})
    return out


# The fixtures are the same on every run: a fixed clock for the Mac's
# receipts, and the scratch folder's path replaced by a fixed one.
FIXED_NOW = datetime(2026, 11, 30, 4, 51, 1)
SCRATCH = "/tmp/mod-manager-parity"


class _FixedDatetime(datetime):
    @classmethod
    def now(cls, tz=None):  # noqa: ARG003 - same signature as datetime.now
        return FIXED_NOW


def main() -> int:
    check = "--check" in sys.argv[1:]
    OUT.mkdir(parents=True, exist_ok=True)
    ident = identity_fixture()
    identity = ident["identity"]
    with tempfile.TemporaryDirectory() as t, mock.patch(
        "src.a6400.mod_manager.camera_service.datetime", _FixedDatetime
    ):
        tmp = Path(t)
        # Longest first: /private/var/... ends with /var/... on macOS.
        prefixes = sorted({t, str(tmp.resolve())}, key=len, reverse=True)
        fixtures = {
            "identity_scsi.json": ident,
            "sync_install.json": sync_scenario(tmp, "install", identity, camera=FakeCamera(),
                                               mods={"menu_touch_full": TOUCH_MOD}),
            "sync_reload.json": sync_scenario(
                tmp, "reload", identity,
                camera=FakeCamera(hooks="v2", files={
                    "/tmp_bt/mlv2/core.bin": make_build()["core.bin"],
                    "/tmp_bt/mods/MenuTouchFull.mod": TOUCH_MOD,
                    "/tmp_bt/mods/mod_loader.log": b"core_init 00000002\ncore_load 1a2b3c4d\nmod_on 07e1d001\n",
                }),
                mods={"menu_touch_full": TOUCH_MOD_V2},
            ),
            "sync_guard_fail.json": sync_scenario(
                tmp, "guardfail", identity,
                camera=FakeCamera(guard_install_output="ROLLBACK step=4 failed=-15\nMLV2_RESULT=-15 changed=0\nGUARD_EXIT=1\n"),
                mods={"menu_touch_full": TOUCH_MOD},
            ),
            # Several mods in one session: two added, a catalog mod left OFF
            # removed, a custom file kept; Mod Loader installed first.
            "sync_multi.json": sync_scenario(
                tmp, "multi", identity,
                camera=FakeCamera(files={
                    "/tmp_bt/mods/OpenGateSensor.mod": SENSOR_MOD,
                    "/tmp_bt/mods/WiFiSync-8257-poc-3ce9da5d.mod": CUSTOM_STAGED,
                }),
                mods={"menu_touch_full": TOUCH_MOD, "rear_lcd_60fps": REAR_MOD},
                off={"open_gate_sensor": SENSOR_MOD},
            ),
            # Mod Loader running: one mod hot-reloaded, one kept, one removed
            # (the removed one was switched off first, as its log says).
            "sync_multi_reload.json": sync_scenario(
                tmp, "multireload", identity,
                camera=FakeCamera(hooks="v2", files={
                    "/tmp_bt/mlv2/core.bin": make_build()["core.bin"],
                    "/tmp_bt/mods/MenuTouchFull.mod": TOUCH_MOD,
                    "/tmp_bt/mods/RearLcd60fps.mod": REAR_MOD,
                    "/tmp_bt/mods/OpenGateSensor.mod": SENSOR_MOD,
                    "/tmp_bt/mods/mod_loader.log": LOG_ALL_OFF,
                }),
                mods={"menu_touch_full": TOUCH_MOD_V2, "rear_lcd_60fps": REAR_MOD},
                off={"open_gate_sensor": SENSOR_MOD},
            ),
            # The plan removes a staged mod while Mod Loader reports one switched on:
            # the Mac goes ahead; the phone stops before any write (controller ruling).
            "sync_remove_on.json": sync_scenario(
                tmp, "removeon", identity,
                camera=FakeCamera(hooks="v2", files={
                    "/tmp_bt/mlv2/core.bin": make_build()["core.bin"],
                    "/tmp_bt/mods/MenuTouchFull.mod": TOUCH_MOD,
                    "/tmp_bt/mods/OpenGateSensor.mod": SENSOR_MOD,
                    "/tmp_bt/mods/mod_loader.log": LOG_ONE_ON,
                }),
                mods={"menu_touch_full": TOUCH_MOD},
                off={"open_gate_sensor": SENSOR_MOD},
            ),
            # Build 8.2.6.0, read by the phone from libInfraFsys.so: its own files, here the
            # touch mod and RearLcd60fps (synthetic bytes). The Mac's frames are its usual ones.
            "sync_8260.json": {
                **sync_scenario(
                    tmp, "b8260", identity, camera=FakeCamera(),
                    mods={"menu_touch_full": TOUCH_MOD, "rear_lcd_60fps": REAR_MOD},
                    phone_files={LIBFSYS_FILE: LIBFSYS_8260},
                ),
                "phone_build": phone_build(LIBFSYS_8260, "8.2.6.0"),
            },
            "a6400a.json": a6400a_scenario(tmp),
            # A custom .mod as the Mac lists it (catalog.py's _custom_entry), with the touch mod.
            "sync_custom.json": sync_scenario(
                tmp, "custom", identity,
                camera=FakeCamera(),
                mods={"menu_touch_full": TOUCH_MOD},
                custom={"CustomProbe.mod": CUSTOM_MOD},
            ),
            "plans.json": plan_cases(tmp),
            "smod.json": smod_cases(),
            "mlv2_build.json": mlv2_build_cases(tmp),
        }
        build = make_build()
        fixtures["inputs.json"] = {
            "build": {k: v.hex() for k, v in build.items()},
            "touch_mod": TOUCH_MOD.hex(),
            "touch_mod_v2": TOUCH_MOD_V2.hex(),
            "rear_mod": REAR_MOD.hex(),
            "custom_mod": CUSTOM_MOD.hex(),
            "sensor_mod": SENSOR_MOD.hex(),
            # What the phone's own checks read (never read by the Mac): tmpfs /tmp_bt.
            "proc_mounts": PROC_MOUNTS,
            "im_pid": IM_PID,
            "view_bias": VIEW_BIAS,
            "testcmd_bias": TESTCMD_BIAS,
        }
    stale = []
    for name, data in fixtures.items():
        text = json.dumps(data, indent=1, sort_keys=False)
        for prefix in prefixes:
            text = text.replace(prefix, SCRATCH)
        if check:
            current = (OUT / name).read_text(encoding="utf-8") if (OUT / name).is_file() else ""
            if current != text + "\n":
                stale.append(name)
            continue
        (OUT / name).write_text(text + "\n", encoding="utf-8")
        print(f"{name}: {(OUT / name).stat().st_size} bytes")
    if check:
        if stale:
            print(f"Stale parity fixtures (run without --check): {', '.join(stale)}")
            return 1
        print(f"All {len(fixtures)} parity fixtures are up to date.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
