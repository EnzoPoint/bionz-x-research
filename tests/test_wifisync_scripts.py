"""Guard tests for the WiFiSync camera-side AP script and configuration.

These are static contract checks: the script must keep the physically verified
module order, AP-mode wpa_supplicant settings and the no-internet DHCP shape,
must only write under /tmp_bt/wifisync, and must stay POSIX-shell clean.
"""
from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
MOD = ROOT / "mods" / "wifisync"
SCRIPT = MOD / "wifisync_ap.sh"
CFG = MOD / "wifisync.cfg"


class WifiSyncScriptTest(unittest.TestCase):
    def test_script_exists_and_is_posix(self) -> None:
        text = SCRIPT.read_text(encoding="utf-8")
        self.assertTrue(text.startswith("#!/bin/sh\n"))
        shell = shutil.which("sh")
        if shell:
            subprocess.run([shell, "-n", str(SCRIPT)], check=True, timeout=30)

    def test_module_order_matches_verified_sequence(self) -> None:
        text = SCRIPT.read_text(encoding="utf-8")
        order = [
            "ins_if wlanIrq /usr/kmod/wlanIrq.ko",
            "ins_if compat /usr/kmod/compat.ko",
            "ins_if cfg80211 /usr/kmod/cfg80211.ko",
            "ins_if mmc_core /usr/kmod/mmc_core.ko",
            "ins_if mmcioWrapper /usr/kmod/mmcioWrapper.ko",
            "ins_if bcmdhd /usr/kmod/bcmdhd.ko",
        ]
        positions = [text.index(item) for item in order]
        self.assertEqual(positions, sorted(positions))
        self.assertIn("firmware_path=/usr/wlan/bcm/bcm4339.bin", text)
        self.assertNotIn("dhd_irq=144", text)

    def test_ap_mode_wpa_settings(self) -> None:
        text = SCRIPT.read_text(encoding="utf-8")
        for needle in (
            "mode=2",
            "max_num_sta=1",
            "key_mgmt=WPA-PSK",
            "proto=RSN",
            "pairwise=CCMP",
            "group=CCMP",
            "beacon_int=100",
            "ctrl_interface=$DIR/ctrl",
        ):
            self.assertIn(needle, text)

    def test_non_dfs_channels_and_width_fallback(self) -> None:
        text = SCRIPT.read_text(encoding="utf-8")
        self.assertIn("36|40|44|48", text)
        self.assertIn("for w in 40 20", text)
        self.assertIn('spec="$chan/$width"', text)

    def test_no_internet_dhcp_shape(self) -> None:
        text = SCRIPT.read_text(encoding="utf-8")
        self.assertIn("192.168.122.1", text)
        self.assertIn("range 192.168.122.10 192.168.122.20;", text)
        self.assertNotIn("option routers", text)
        self.assertNotIn("option domain-name-servers", text)

    def test_standby_and_active_use_wl_pm(self) -> None:
        text = SCRIPT.read_text(encoding="utf-8")
        self.assertIn('standby) wl -i "$IFACE" pm 2', text)
        self.assertIn('active) wl -i "$IFACE" pm 0', text)

    def test_writes_stay_in_tmp_bt(self) -> None:
        import re

        text = SCRIPT.read_text(encoding="utf-8")
        for target in re.findall(r'>>?\s*("[^"]+"|[^\s;&|)]+)', text):
            clean = target.strip('"')
            self.assertTrue(
                clean.startswith("$DIR/") or clean in ("$LOG", "$STATE", "/dev/null")
                or clean == "$PROC/sys/net/$1",                # tune(), below
                f"unexpected redirect target: {target}",
            )
        self.assertNotIn("tee ", text)

    def test_only_the_four_buffer_sizes_are_tuned(self) -> None:
        import re

        text = SCRIPT.read_text(encoding="utf-8")
        self.assertEqual(text.count('> "$PROC/sys/net/$1"'), 1)
        self.assertEqual(re.findall(r"^\s*tune (\S+) (.+)$", text, re.M), [
            ("core/wmem_max", "1048576"),
            ("core/rmem_max", "1048576"),
            ("ipv4/tcp_wmem", "'4096 131072 1048576'"),
            ("ipv4/tcp_rmem", "'4096 131072 1048576'"),
        ])

    def test_config_example_covers_every_key(self) -> None:
        text = CFG.read_text(encoding="utf-8")
        for key in (
            "ssid=", "psk=", "channel=", "width=", "idle_sec=", "standby=",
            "folder=", "nvram=", "country=", "allow_2g=", "min_jpg=", "min_arw=",
        ):
            self.assertIn(key, text)
        values = dict(
            line.split("=", 1) for line in text.splitlines()
            if "=" in line and not line.strip().startswith("#")
        )
        self.assertTrue(8 <= len(values["psk"]) <= 63)
        self.assertIn(values["channel"], ("36", "40", "44", "48"))
        self.assertIn(values["width"], ("20", "40", "80"))
        self.assertEqual(values["standby"], "low")


class WifiSyncAdapterLifecycleTest(unittest.TestCase):
    """No suite executes wifisync_mod.c (raw ARM syscalls), so the ON gate is
    guarded on the source: ws_on() must refuse while the previous worker
    thread is still alive, before it touches the shared state."""

    def _on_path(self) -> str:
        text = (MOD / "wifisync_mod.c").read_text(encoding="utf-8")
        body = text[text.index("void ws_on(int on)"):]
        body = body[:body.index("void ws_cfg(int reason)")]
        return body[body.index('platform_log("mod_on", 0);'):]

    def test_on_refuses_while_the_old_worker_is_alive(self) -> None:
        on = self._on_path()
        self.assertIn("ws_on_gate(WS_STATE->ready, WS_STATE->worker_running)", on)
        self.assertIn('platform_log("on_refused_worker"', on)
        gate = on.index("ws_on_gate(")
        # ws_init() zeroes ws_server (fs and platform callbacks included) and
        # bind_listener()/ml_clone() replace the listener and reuse the stack:
        # none of them may run before the gate.
        for later in ("fsys_resolve()", "ws_init(&WS_STATE->srv", "bind_listener(8765)",
                      "WS_STATE->stop_flag = 0", "ml_clone(ws_worker"):
            self.assertLess(gate, on.index(later), later)
        # The flag is raised before the clone, so an OFF/ON pressed before the
        # new thread has run still sees it.
        self.assertLess(on.index("WS_STATE->worker_running = 1;"), on.index("ml_clone(ws_worker"))

    def test_worker_closes_the_listener_it_was_started_with(self) -> None:
        text = (MOD / "wifisync_mod.c").read_text(encoding="utf-8")
        worker = text[text.index("static void ws_worker(void)"):]
        worker = worker[:worker.index("/* -------------------------------------------------------------- config */")]
        self.assertIn("int lfd = WS_STATE->listen_fd;", worker)
        self.assertIn("ml_close(lfd);", worker)
        self.assertNotIn("ml_close(WS_STATE->listen_fd)", worker)

    def test_state_region_is_word_aligned(self) -> None:
        # Declared as bytes, every WS_STATE field was read and written byte
        # by byte (ldrb/strb), so a word another thread writes could be seen
        # half written.
        text = (MOD / "wifisync_mod.c").read_text(encoding="utf-8")
        self.assertIn('extern uint32_t __smod_bss[] __attribute__((visibility("hidden")));', text)
        self.assertNotIn("extern uint8_t __smod_bss[]", text)


class WifiSyncApBehaviourTest(unittest.TestCase):
    """Runs ap.sh's own functions in a sandbox: /proc, /sys, the module list
    and every command that would touch the system (kill, ifconfig, rmmod,
    sleep, usleep) are replaced, and each call is recorded."""

    def setUp(self) -> None:
        self.shell = shutil.which("sh")
        if not self.shell:
            self.skipTest("no POSIX sh")
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        (self.root / "dir").mkdir()
        (self.root / "proc").mkdir()
        text = self.script_text()
        cut = text.index('case "${1:-status}" in')
        (self.root / "lib.sh").write_text(text[:cut], encoding="utf-8")

    def script_text(self) -> str:
        return SCRIPT.read_text(encoding="utf-8")

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def proc(self, pid: int, comm: str) -> None:
        d = self.root / "proc" / str(pid)
        d.mkdir()
        (d / "comm").write_text(comm + "\n", encoding="utf-8")

    def run_ap(self, body: str, modules: str = "", usleep: bool = True) -> list[str]:
        (self.root / "modules").write_text(modules, encoding="utf-8")
        nap = 'usleep() { echo "usleep $*" >> "$T/calls"; }' if usleep else "usleep() { return 127; }"
        script = f"""
. "$T/lib.sh"
DIR="$T/dir"; LOG="$DIR/ap.log"; STATE="$DIR/ap.state"; PROC="$T/proc"; SYS="$T/sys"
loaded() {{ grep -q "^$1 " "$T/modules" 2>/dev/null; }}
kill() {{ echo "kill $*" >> "$T/calls"; }}
sleep() {{ echo "sleep $*" >> "$T/calls"; }}
{nap}
ifconfig() {{ echo "ifconfig $*" >> "$T/calls"; }}
rmmod() {{ echo "rmmod $*" >> "$T/calls"; }}
: > "$T/calls"
{body}
"""
        env = dict(os.environ, T=str(self.root))
        subprocess.run([self.shell, "-c", script], check=True, timeout=30, env=env)
        return (self.root / "calls").read_text(encoding="utf-8").splitlines()

    def test_down_leaves_sony_wifi_alone(self) -> None:
        # Sony's Wi-Fi is on: bcmdhd loaded, no `owned`, its daemons running.
        self.proc(100, "wpa_supplicant")
        self.proc(101, "dhcpd")
        calls = self.run_ap("down", modules="bcmdhd 1 0 - Live 0x0\n")
        self.assertEqual([c for c in calls if c.split()[0] in ("kill", "ifconfig", "rmmod")], [])

    def test_stop_user_kills_only_our_pidfiles(self) -> None:
        self.proc(100, "wpa_supplicant")          # Sony's: no pidfile of ours
        self.proc(200, "wpa_supplicant")
        self.proc(300, "im.elf")                  # a stale dhcpd.pid, pid reused
        d = self.root / "dir"
        (d / "owned").write_text("", encoding="utf-8")
        (d / "wpa.pid").write_text("200\n", encoding="utf-8")
        (d / "dhcpd.pid").write_text("300\n", encoding="utf-8")
        calls = self.run_ap("down", modules="bcmdhd 1 0 - Live 0x0\n")
        kills = [c for c in calls if c.startswith("kill")]
        self.assertEqual(kills, ["kill 200", "kill -9 200"])
        self.assertIn("ifconfig wlan0 down", calls)
        self.assertIn("rmmod bcmdhd", calls)
        self.assertFalse((d / "wpa.pid").exists())
        self.assertFalse((d / "dhcpd.pid").exists())

    def test_stop_user_pauses_once_for_both(self) -> None:
        # At OFF this runs on the camera's menu thread: one pause, not one
        # per daemon.
        self.proc(200, "wpa_supplicant")
        self.proc(201, "dhcpd")
        d = self.root / "dir"
        (d / "owned").write_text("", encoding="utf-8")
        (d / "wpa.pid").write_text("200\n", encoding="utf-8")
        (d / "dhcpd.pid").write_text("201\n", encoding="utf-8")
        calls = self.run_ap("down", modules="")
        self.assertEqual([c for c in calls if c.startswith("sleep")], ["sleep 1"])
        self.assertEqual(sorted(c for c in calls if c.startswith("kill")),
                         ["kill -9 200", "kill -9 201", "kill 200", "kill 201"])

    def test_owned_kept_when_rmmod_fails(self) -> None:
        # rmmod failed: the driver still loaded is ours. Dropping `owned` would
        # make it look like Sony's Wi-Fi, and `up` would refuse until a restart.
        d = self.root / "dir"
        (d / "owned").write_text("", encoding="utf-8")
        self.run_ap("down", modules="bcmdhd 1 0 - Live 0x0\n")
        self.assertTrue((d / "owned").exists())
        self.assertIn("rmmod_failed", (d / "ap.log").read_text(encoding="utf-8"))

    def test_owned_removed_when_modules_go(self) -> None:
        d = self.root / "dir"
        (d / "owned").write_text("", encoding="utf-8")
        self.run_ap("""
rmmod() { echo "rmmod $*" >> "$T/calls"; grep -v "^$1 " "$T/modules" > "$T/m2"; mv "$T/m2" "$T/modules"; }
down""", modules="bcmdhd 1 0 - Live 0x0\nmmcioWrapper 1 0 - Live 0x0\n")
        self.assertFalse((d / "owned").exists())

    def test_waits_stay_bounded_without_usleep(self) -> None:
        # `up` waits 3 s for wlan0 and 5 s for the AP: 30 + 25 pauses with
        # usleep, and whole seconds (3 + 5) without it, never 30 + 25 s.
        calls = self.run_ap("retry_ms 3000 100 false; retry_ms 5000 200 false; true", usleep=False)
        self.assertEqual(calls, ["sleep 1"] * 8)
        calls = self.run_ap("retry_ms 3000 100 false; retry_ms 5000 200 false; true")
        self.assertEqual(calls, ["usleep 100000"] * 30 + ["usleep 200000"] * 25)
        calls = self.run_ap("retry_ms 3000 100 true")
        self.assertEqual(calls, [])

    def test_up_uses_the_bounded_waits(self) -> None:
        text = SCRIPT.read_text(encoding="utf-8")
        self.assertIn("retry_ms 3000 100 wlan_present", text)
        self.assertIn("retry_ms 5000 200 ap_completed", text)
        self.assertIn("retry_ms 5000 200 ap_seen", text)
        self.assertNotIn("|| sleep 1; i=$((i+1))", text)

    TUNED = {
        "core/wmem_max": "1048576",
        "core/rmem_max": "1048576",
        "ipv4/tcp_wmem": "4096 131072 1048576",
        "ipv4/tcp_rmem": "4096 131072 1048576",
    }

    def run_up(self, wpa_starts: bool, wpa_cli: str | None = None, wpa_log: str = "",
               operstate: str | None = None, wpa_pid: int = 400,
               net_dirs: tuple[str, ...] = ("core", "ipv4")) -> tuple[int, list[str]]:
        """`up`, its PATH holding only the host tools it needs: no `tee` (as
        on both cameras) and no `wpa_cli` unless `wpa_cli` names the state a
        fake one reports. The fake wpa_supplicant writes `wpa_log` to wpa.log;
        `operstate` is wlan0's; `net_dirs` are the /proc/sys/net folders."""
        cfg = self.root / "dir" / "wifisync.cfg"
        cfg.write_text("ssid=T\npsk=testtest1\nchannel=36\nwidth=80\n", encoding="utf-8")
        self.proc(400, "wpa_supplicant")
        bindir = self.root / "bin"
        bindir.mkdir()
        for tool in ("cat", "chmod", "grep", "mv", "rm"):
            os.symlink(shutil.which(tool), bindir / tool)
        if wpa_cli is not None:
            fake = bindir / "wpa_cli"
            fake.write_text(f'#!/bin/sh\necho "wpa_cli $*" >> "$T/calls"\necho "wpa_state={wpa_cli}"\n',
                            encoding="utf-8")
            fake.chmod(0o755)
        net = self.root / "sys" / "class" / "net" / "wlan0"
        net.mkdir(parents=True)
        if operstate is not None:
            (net / "operstate").write_text(operstate + "\n", encoding="utf-8")
        for d in net_dirs:
            (self.root / "proc" / "sys" / "net" / d).mkdir(parents=True)
        for key in self.TUNED:
            if key.split("/")[0] in net_dirs:
                (self.root / "proc" / "sys" / "net" / key).write_text("0\n", encoding="utf-8")
        (self.root / "wpa.log.in").write_text(wpa_log, encoding="utf-8")
        start = (f'echo {wpa_pid} > "$DIR/wpa.pid"; cat "$T/wpa.log.in" > "$DIR/wpa.log"'
                 if wpa_starts else "return 1")
        calls = self.run_ap(f"""
PATH="$T/bin"
CFG="$DIR/wifisync.cfg"
insmod() {{ echo "insmod $1" >> "$T/calls"; }}
wlan_present() {{ true; }}
wl() {{ case "$*" in *bands*) echo "b a" ;; *chanspec) echo "36/80" ;; esac; }}
wpa_supplicant() {{ {start}; }}
up; echo "rc=$?" >> "$T/calls"
""")
        return int([c for c in calls if c.startswith("rc=")][-1][3:]), calls

    def ap_log(self) -> str:
        return (self.root / "dir" / "ap.log").read_text(encoding="utf-8")

    def tuned(self) -> dict[str, str]:
        out = {}
        for key in self.TUNED:
            f = self.root / "proc" / "sys" / "net" / key
            if f.exists():
                out[key] = f.read_text(encoding="utf-8").strip()
        return out

    CONNECTED = ("wlan0: CTRL-EVENT-CONNECTED - Connection to 02:00:00:00:00:01 "
                 "completed (auth) [id=0 id_str=]\n")

    def test_up_with_wpa_cli_asks_it_as_before(self) -> None:
        rc, calls = self.run_up(wpa_starts=True, wpa_cli="COMPLETED", operstate="dormant")
        self.assertEqual(rc, 0)
        d = self.root / "dir"
        self.assertEqual([c for c in calls if c.startswith("wpa_cli")],
                         [f"wpa_cli -p {d}/ctrl -i wlan0 status"])
        self.assertNotIn("usleep 200000", calls)
        log = self.ap_log()
        self.assertNotIn("ap_not_completed", log)
        self.assertNotIn("no_wpa_cli", log)
        # The buffer sizes are written without `tee`, which neither camera has.
        self.assertEqual(self.tuned(), self.TUNED)

    def test_up_with_wpa_cli_still_logs_a_wait_that_ran_out(self) -> None:
        # Unchanged behaviour (a guard: it passes on the old script too).
        rc, calls = self.run_up(wpa_starts=True, wpa_cli="SCANNING", operstate="up",
                                wpa_log=self.CONNECTED)
        self.assertEqual(rc, 0)
        self.assertEqual(calls.count("usleep 200000"), 25)
        self.assertEqual(len([c for c in calls if c.startswith("wpa_cli")]), 26)
        log = self.ap_log()
        self.assertIn("ap_not_completed", log)
        self.assertNotIn("no_wpa_cli", log)

    def test_up_without_wpa_cli_reads_the_supplicant_log(self) -> None:
        # ILCE-6400A: no wpa_cli. The AP's COMPLETED shows in wpa.log at once,
        # with no 5 s wait and no false ap_not_completed.
        rc, calls = self.run_up(wpa_starts=True, operstate="dormant", wpa_log=self.CONNECTED)
        self.assertEqual(rc, 0)
        self.assertNotIn("usleep 200000", calls)
        log = self.ap_log()
        self.assertNotIn("ap_not_completed", log)
        self.assertIn("no_wpa_cli: ap_completed (wpa_log)", log)

    def test_up_without_wpa_cli_reads_operstate(self) -> None:
        rc, calls = self.run_up(wpa_starts=True, operstate="up")
        self.assertEqual(rc, 0)
        self.assertNotIn("usleep 200000", calls)
        log = self.ap_log()
        self.assertNotIn("ap_not_completed", log)
        self.assertIn("no_wpa_cli: ap_completed (operstate)", log)

    def test_up_without_wpa_cli_unconfirmed_is_not_a_failure(self) -> None:
        # Neither sign within the same 5 s as today: said as unconfirmed, the
        # AP still counts as up while our wpa_supplicant runs.
        rc, calls = self.run_up(wpa_starts=True, operstate="dormant")
        self.assertEqual(rc, 0)
        self.assertEqual(calls.count("usleep 200000"), 25)
        log = self.ap_log()
        self.assertNotIn("ap_not_completed", log)
        self.assertIn("no_wpa_cli: ap_unconfirmed (operstate dormant)", log)
        self.assertIn("up ok 36/80", log)

    def test_up_without_wpa_cli_needs_the_daemon_alive(self) -> None:
        # The log line alone is not enough: the wpa_supplicant that wrote it
        # died (its pid is gone), so nothing is confirmed and `up` fails.
        rc, calls = self.run_up(wpa_starts=True, operstate="up", wpa_log=self.CONNECTED,
                                wpa_pid=401)
        self.assertEqual(rc, 5)
        self.assertEqual(calls.count("usleep 200000"), 25)
        log = self.ap_log()
        self.assertNotIn("ap_not_completed", log)
        self.assertIn("no_wpa_cli: ap_unconfirmed (operstate up)", log)
        self.assertIn("wpa_not_running", log)

    def test_up_tunes_buffers_and_says_so(self) -> None:
        self.run_up(wpa_starts=True, operstate="up")
        self.assertEqual(self.tuned(), self.TUNED)
        self.assertIn("net_buffers core/wmem_max=applied core/rmem_max=applied "
                      "ipv4/tcp_wmem=applied ipv4/tcp_rmem=applied", self.ap_log())

    def test_up_says_which_tuning_was_not_applied(self) -> None:
        rc, _ = self.run_up(wpa_starts=True, operstate="up", net_dirs=("core",))
        self.assertEqual(rc, 0)
        self.assertEqual(self.tuned(), {k: v for k, v in self.TUNED.items() if k.startswith("core/")})
        self.assertIn("net_buffers core/wmem_max=applied core/rmem_max=applied "
                      "ipv4/tcp_wmem=not_applied ipv4/tcp_rmem=not_applied", self.ap_log())

    def test_up_starts_new_logs(self) -> None:
        # /tmp_bt is a 1 MiB tmpfs: each `up` keeps one previous ap.log and
        # wpa.log, never more.
        d = self.root / "dir"
        (d / "ap.log").write_text("old ap\n", encoding="utf-8")
        (d / "ap.log.1").write_text("older ap\n", encoding="utf-8")
        (d / "wpa.log").write_text("old wpa\n", encoding="utf-8")
        self.run_up(wpa_starts=True)
        self.assertEqual((d / "ap.log.1").read_text(encoding="utf-8"), "old ap\n")
        self.assertEqual((d / "wpa.log.1").read_text(encoding="utf-8"), "old wpa\n")
        self.assertNotIn("old ap", (d / "ap.log").read_text(encoding="utf-8"))

    def test_up_fails_without_wpa_supplicant(self) -> None:
        rc, _ = self.run_up(wpa_starts=False)
        self.assertEqual(rc, 5)
        self.assertIn("wpa_not_running", (self.root / "dir" / "ap.log").read_text(encoding="utf-8"))

    def test_up_succeeds_with_wpa_supplicant(self) -> None:
        rc, _ = self.run_up(wpa_starts=True)
        self.assertEqual(rc, 0)

    def test_standby_and_active_report_wl_failure(self) -> None:
        text = SCRIPT.read_text(encoding="utf-8")
        self.assertIn('standby) wl -i "$IFACE" pm 2 2>>"$LOG" && echo', text)
        self.assertIn('active) wl -i "$IFACE" pm 0 2>>"$LOG" && echo', text)


class WifiSyncApEmbeddedBehaviourTest(WifiSyncApBehaviourTest):
    """The same behaviour, run on the copy the build embeds in the mod
    (tools/research/wifisync_embed.py leaves out comments and indentation)."""

    def script_text(self) -> str:
        from tools.research.wifisync_embed import strip_script
        return strip_script(SCRIPT.read_text(encoding="utf-8"))


class WifiSyncEmbedTest(unittest.TestCase):
    def test_embedded_copy_keeps_every_command_line(self) -> None:
        from tools.research.wifisync_embed import strip_script
        text = SCRIPT.read_text(encoding="utf-8")
        stripped = strip_script(text)
        kept = [l.strip() for l in text.splitlines()[1:] if l.strip() and not l.strip().startswith("#")]
        self.assertEqual(stripped.splitlines(), ["#!/bin/sh"] + kept)
        self.assertLess(len(stripped), len(text))
        shell = shutil.which("sh")
        if shell:
            subprocess.run([shell, "-n"], input=stripped.encode(), check=True, timeout=30)

    def test_strip_refuses_a_multiline_string(self) -> None:
        from tools.research.wifisync_embed import strip_script
        with self.assertRaises(ValueError):
            strip_script("#!/bin/sh\necho 'a\n  b'\n")
        self.assertEqual(strip_script("#!/bin/sh\n  # c\n\n  echo '#x' # y\n"), "#!/bin/sh\necho '#x' # y\n")


if __name__ == "__main__":
    unittest.main()
