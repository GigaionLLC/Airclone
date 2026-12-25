#!/usr/bin/env python3
"""Walk through the app on iOS simulators and take the App Store pictures.

    python3 tool/ios_store_tour.py --app Runner.app --kit KIT --rclone RCLONE \\
        --out DIR iphone=UDID [--only TEXT,TEXT] [--minutes 20] [--record FILE.mp4]

Run by .github/workflows/ios-screenshots.yml. The app is the store build with
app/integration_test/store_tour.dart as its start file: that puts in place what
this writes to /tmp/airclone-tour, and taps what this asks for. KIT is the branch
store-demo-kit: two made-up clouds, served here from a copy, so that nothing on
the network is used.

Every scene starts the app afresh and stands alone. One that fails is reported
and the next one goes on; the time limit is for each device. Beside every picture
there is a .txt with all words on the screen, to write the next step from.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import signal
import subprocess
import sys
import time
import traceback
import urllib.parse
import urllib.request
from pathlib import Path

BUNDLE = "com.gigaionllc.airclone"
SEED = Path("/tmp/airclone-tour")  # as in store_tour.dart
ASK = "http://127.0.0.1:8765"

TRIP = "Photos/Summer trip"


def place(name: str, path: str = "") -> dict:
    kinds = {"Home server": "sftp", "Photo archive": "webdav"}
    return {"name": name, "type": kinds[name], "fs": f"{name}:", "isLocal": False, "path": path}


HOME_TRIP = place("Home server", TRIP)
ARCHIVE_TRIP = place("Photo archive", "Summer trip")
BEST = place("Photo archive", "Best of summer")
SERVER, ARCHIVE = place("Home server"), place("Photo archive")


def one(*places: dict | None, front: int = 0) -> dict:
    return {"current": front, "tabs": [{"a": p} for p in places]}


def split(a: dict, b: dict) -> dict:
    return {"current": 0, "tabs": [{"a": a, "b": b, "side": 0}]}


class Missing(Exception):
    pass


class Tour:
    def __init__(self, name: str, udid: str, args: argparse.Namespace):
        self.name, self.udid, self.args = name, udid, args
        self.form = "tablet" if name == "ipad" else "phone"
        self.out = Path(args.out)
        self.servers: list[subprocess.Popen] = []
        self.scene = ""
        self.count = 0

    # -- the simulator --------------------------------------------------------

    def simctl(self, *command: str, timeout: int = 60, env: dict | None = None) -> str:
        done = subprocess.run(["xcrun", "simctl", *command], capture_output=True, text=True,
                              timeout=timeout, env=env)
        if done.returncode:
            raise RuntimeError(f"simctl {' '.join(command)}: {done.stderr.strip()[-400:]}")
        return done.stdout

    def try_simctl(self, *command: str) -> bool:
        try:
            self.simctl(*command)
            return True
        except Exception as e:  # noqa: BLE001
            print(f"  (not possible: {e})")
            return False

    def prepare(self) -> None:
        if self.form == "tablet":
            # An app fills the whole screen, without the corner to resize it.
            for key in ("SBChamoisWindowingEnabled", "SBMedusaMultitaskingEnabled",
                        "SBFlexibleWindowingEnabled"):
                self.try_simctl("spawn", self.udid, "defaults", "write", "com.apple.springboard",
                                key, "-bool", "false")
            print(self.simctl("spawn", self.udid, "defaults", "read", "com.apple.springboard")[:3000])
            self.simctl("shutdown", self.udid, timeout=120)
            self.simctl("boot", self.udid, timeout=300)
            self.simctl("bootstatus", self.udid, "-b", timeout=300)
        self.simctl("install", self.udid, self.args.app, timeout=300)
        bar = ["--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3",
               "--cellularMode", "active", "--cellularBars", "4", "--operatorName", "",
               "--batteryState", "discharging", "--batteryLevel", "100"]
        # An iPad shows the date too: a day of the summer the sample files are from.
        whole = "2026-09-01T09:41:00.000Z"
        zone = time.strftime("%z")
        whole = whole.replace("Z", f"{zone[:3]}:{zone[3:]}")
        if not self.try_simctl("status_bar", self.udid, "override", "--time", whole, *bar):
            self.simctl("status_bar", self.udid, "override", "--time", "9:41", *bar)

    # -- the clouds -----------------------------------------------------------

    def serve(self) -> None:
        """Both clouds from a new copy of the kit."""
        self.stop_serving()
        kit = SEED / "kit"
        shutil.rmtree(kit, ignore_errors=True)
        subprocess.run(["cp", "-a", self.args.kit, str(kit)], check=True)
        subprocess.run(["bash", str(kit / "set-times.sh")], check=True, stdout=subprocess.DEVNULL)
        films = kit / "cloud-a" / "Films"  # large enough to be seen half way
        films.mkdir()
        when = time.mktime((2026, 8, 2, 19, 30, 0, 0, 0, -1))
        for name, size in (("Harbour tour", 60), ("Day at the lake", 75), ("Mountain hike", 90)):
            (films / f"{name}.mp4").write_bytes(os.urandom(size << 20))
            os.utime(films / f"{name}.mp4", (when, when))
        os.utime(films, (when, when))
        own = SEED / "served.conf"
        own.write_text("")
        base = [self.args.rclone, "--config", str(own), "--cache-dir", str(SEED / "cache"),
                "--dir-cache-time", "1s", "serve"]
        log = open(self.out / "serve.log", "a")
        for command in (
            ["sftp", str(kit / "cloud-a"), "--addr", "127.0.0.1:8022", "--user", "sample",
             "--pass", "sample", "--authorized-keys", "",
             "--rc", "--rc-no-auth", "--rc-addr", "127.0.0.1:8024"],
            ["webdav", str(kit / "cloud-b"), "--addr", "127.0.0.1:8023"],
        ):
            self.servers.append(subprocess.Popen(base + command, stdout=log, stderr=log))
        time.sleep(2)
        for server in self.servers:
            if server.poll() is not None:
                raise RuntimeError("a cloud could not be served, see serve.log")

    def stop_serving(self) -> None:
        for server in self.servers:
            server.terminate()
            try:
                server.wait(10)
            except subprocess.TimeoutExpired:
                server.kill()
        self.servers = []

    def slow(self, rate: str) -> None:
        """From now on Home server gives its files at this speed, so that a copy
        is still running in its picture. A slow place to copy TO does not do it:
        photos this small are "100%" as soon as they are on their way."""
        ask = urllib.request.Request("http://127.0.0.1:8024/core/bwlimit",
                                     json.dumps({"rate": rate}).encode(),
                                     {"Content-Type": "application/json"})
        urllib.request.urlopen(ask, timeout=20).close()

    # -- the app --------------------------------------------------------------

    def start(self, look: str = "explorer", tabs: dict | None = None, dark: bool = False,
              view: str = "large", **more) -> None:
        """The app with these settings, as it stores them itself."""
        subprocess.run(["xcrun", "simctl", "terminate", self.udid, BUNDLE], capture_output=True,
                       timeout=60)
        self.serve()
        grids = {"extraLarge": 168, "large": 128, "medium": 96, "small": 80}
        mode = {"gallery": "media"}.get(view, "grid" if view in grids else "list")
        explorer, pane = {}, {}
        for remote in ("Home server", "Photo archive"):
            explorer[remote] = {"view": view, "sortKey": "name", "ascending": True}
            for scope in ("", "linux:"):
                pane[scope + remote] = {"viewMode": mode, "sortKey": "name", "ascending": True,
                                        "gridSize": more.get("grid", grids.get(view, 112))}
        prefs = {
            f"layout_{self.form}": look,
            "look_intro_seen": 1 << 20,  # never "Choose how Airclone looks"
            "themeMode": "dark" if dark else "light",
            "restore_tabs": True,
            "window_tabs_v1": json.dumps(tabs or one(None)),
            "explorer_view_v1": json.dumps(explorer),
            "view_memory_v1": json.dumps(pane),
            "bookmarks": json.dumps(more.get("pins", [HOME_TRIP, BEST])),
            **more.get("prefs", {}),
        }
        (SEED / "prefs.json").write_text(json.dumps(prefs))
        conf = (Path(self.args.kit) / "rclone.server.conf").read_text()
        # Nobody else can be behind this address. Without it rclone logs a notice.
        (SEED / "rclone.conf").write_text(conf.replace("@HOST@", "127.0.0.1"))
        device = SEED / "device" / "On the go"
        if not device.exists():
            device.mkdir(parents=True)
            for photo in sorted((SEED / "kit/cloud-b/Best of summer").glob("*.jpg"))[:4]:
                shutil.copy2(photo, device)
        self.try_simctl("ui", self.udid, "appearance", "dark" if dark else "light")
        for last in (False, True):
            self.simctl("launch", self.udid, BUNDLE, timeout=90)
            try:
                self.wait(lambda s: s["seen"], 60, "the app does not answer")
                break
            except Missing:
                if last:
                    raise
                print("  (it is started once more)")
                subprocess.run(["xcrun", "simctl", "terminate", self.udid, BUNDLE],
                               capture_output=True, timeout=60)
        time.sleep(4)
        self.quiet()

    def ask(self, what: str, **query) -> dict:
        url = f"{ASK}/{what}?{urllib.parse.urlencode(query)}"
        with urllib.request.urlopen(url, timeout=20) as answer:
            return json.load(answer)

    def state(self, **what) -> dict | None:
        """[open]=1 also tells what is covered by something else, which is slow."""
        try:
            answer = self.ask("state", **what)
            return answer if "seen" in answer else None
        except OSError:
            return None

    def wait(self, ready, seconds: float, trouble: str) -> dict:
        until = time.time() + seconds
        while time.time() < until:
            now = self.state()
            if now and ready(now):
                return now
            time.sleep(0.7)
        raise Missing(trouble)

    def quiet(self, pictures: int = 0, seconds: float = 40) -> None:
        """Until nothing turns any more and the words stay as they are."""
        until = time.time() + seconds
        last, same = None, 0
        while time.time() < until:
            now = self.state()
            words = now and [now["pictures"], [s[:4] for s in now["seen"]]]
            still = now and not now["busy"] and now["pictures"] >= pictures and words == last
            same = same + 1 if still else 0
            if same >= 3:
                return
            last = words
            time.sleep(0.6)
        print("  (it did not come to rest)")

    def tap(self, *ways: dict | str, hold: bool = False, twice: bool = False,
            rest: float = 1.2, within: float = 10, still: bool = True) -> None:
        """The first of [ways] that is there; a string is a text."""
        asks = [{"text": w} if isinstance(w, str) else w for w in ways]
        until = time.time() + within
        while time.time() < until:
            for query in asks:
                if self.ask("hold" if hold else "tap", twice=int(twice), **query).get("found"):
                    print(f"  {'held' if hold else 'tapped'} {query}")
                    time.sleep(rest)
                    if still:
                        self.quiet(seconds=12)
                    return
            time.sleep(0.7)
        self.shot("missing")
        raise Missing(f"nothing to tap: {asks}")

    def menu(self, button: dict, item: str) -> None:
        """An item of the menu under a button. On an iPad 1.2.0 closes a menu as
        soon as it is open, see _menu in store_tour.dart: so it is chosen at once,
        and if that is too late, with a window that keeps still."""
        for tries in range(6):
            if tries == 4:
                print("  (no menu stays open: now with a steady window)")
                self.ask("steady")
            answer = self.ask("menu", item=item, **button)
            time.sleep(1)
            self.quiet(seconds=12)
            print(f"  {item!r} in the menu: {answer}")
            now = self.state()
            if answer.get("found") and now and not any(
                    s[0] == "text" and s[1].startswith(item) for s in now["seen"]):
                return
        self.shot("missing")
        raise Missing(f"not in the menu: {item}")

    def drag(self, x: float, y: float, dx: float, dy: float) -> None:
        self.ask("drag", x=x, y=y, dx=dx, dy=dy)
        time.sleep(1.5)
        self.quiet(seconds=15)

    def push_away(self, note: str) -> None:
        """A note at the bottom that stays until somebody does this."""
        for _ in range(3):
            now = self.state()
            at = next((s for s in (now or {"seen": []})["seen"] if s[1].startswith(note)), None)
            if not at:
                return
            self.drag(at[2] + 20, at[3] + at[5] / 2, 0, 90)
        print(f"  (still there: {note!r})")

    def shot(self, name: str) -> None:
        self.count += 1
        file = self.out / f"{self.name}-{self.scene}-{self.count:02}-{name}.png"
        self.simctl("io", self.udid, "screenshot", str(file))
        now = self.state(open=1)
        if not now:
            print(f"  ::warning::{file.name}: the app does not answer")
            return
        lines = [f"{now['width']}x{now['height']} busy {now['busy']} pictures {now['pictures']}"]
        lines += [("  " if s[6] else "x ") + f"{s[0]:5} {s[2]},{s[3]} {s[4]}x{s[5]}  {s[1]!r}"
                  for s in now["seen"] if s[1].strip()]
        lines += [f"  event {e}" for e in now.get("events", [])]
        file.with_suffix(".txt").write_text("\n".join(lines))
        print(f"  picture {file.name}")

    def frames(self, name: str, n: int, every: float) -> None:
        for _ in range(n):
            began = time.time()
            self.shot(name)
            time.sleep(max(0, every - (time.time() - began)))

    # -- scenes for both ------------------------------------------------------

    def go_home(self) -> None:
        self.tap({"key": "title"})
        here = "This iPhone" if self.form == "phone" else "This iPad"
        self.tap(here, {"text": here, "n": 1})

    def scenes(self) -> list:
        return self.PHONE if self.form == "phone" else self.TABLET

    def run(self) -> bool:
        failed = []
        until = time.time() + self.args.minutes * 60
        try:
            self.prepare()
            for scene in self.scenes():
                self.scene, self.count = scene.__name__, 0
                if not any(o in self.scene for o in self.args.only.split(",")):
                    continue
                if time.time() > until:
                    failed.append(f"{self.scene}: no time left")
                    continue
                print(f"== {self.name} {self.scene} at {time.strftime('%X')}", flush=True)
                try:
                    scene(self)
                except Exception as e:  # noqa: BLE001
                    failed.append(f"{self.scene}: {e}")
                    print(f"  ::warning::{self.name} {self.scene}: {e}")
                    if not isinstance(e, Missing):
                        traceback.print_exc()
        finally:
            self.stop_serving()
            subprocess.run(["xcrun", "simctl", "terminate", self.udid, BUNDLE],
                           capture_output=True, timeout=60)
        for f in failed:
            print(f"NOT DONE {self.name} {f}")
        return not failed

    # -- iPhone ---------------------------------------------------------------

    def p_home(self) -> None:
        self.start()
        self.shot("home")
        self.drag(200, 700, 0, -500)
        self.shot("home-end")
        self.start(pins=[])
        self.shot("clouds")
        self.start(pins=[HOME_TRIP])
        self.shot("one-pin")

    def p_photos(self) -> None:
        for photo in ("Sun on the water", "Path in the woods"):
            self.start(tabs=one(HOME_TRIP))
            self.quiet(pictures=8)
            self.shot("large")
            self.drag(200, 700, 0, -160)
            self.tap(photo, rest=4)
            self.shot("photo")
            self.ask("at", x=220, y=480)
            time.sleep(4)
            self.shot("photo-tapped")

    def p_list(self) -> None:
        self.start(tabs=one(HOME_TRIP), view="details")
        self.quiet(pictures=6)
        self.shot("details")
        self.tap({"key": "compact view"}, "View")
        self.shot("view-sheet")

    def p_best(self) -> None:
        self.start(tabs=one(BEST), view="extraLarge")
        self.quiet(pictures=6)
        self.shot("extra-large")
        self.start(tabs=one(BEST), view="gallery")
        self.quiet(pictures=6)
        self.shot("gallery")

    def p_linux(self) -> None:
        for dark in (False, True):
            word = "dark" if dark else "light"
            self.start("linux", dark=dark)
            self.shot(f"home-{word}")
            self.start("linux", tabs=one(HOME_TRIP), dark=dark)
            self.quiet(pictures=6)
            self.shot(f"photos-{word}")
        self.start("linux", tabs=one(BEST), grid=168)
        self.quiet(pictures=6)
        self.shot("best")

    def p_transfer(self) -> None:
        self.start(tabs=one(HOME_TRIP), view="details", pins=[ARCHIVE_TRIP, HOME_TRIP])
        self.quiet(pictures=6)
        self.tap("Forest trail", hold=True)
        for photo in ("Golden grass", "Harbour at noon", "Low tide"):
            self.tap(photo, rest=0.3)
        self.shot("picked")
        self.tap({"key": "compact copyTo"})
        self.shot("where")
        self.slow("100k")
        self.tap("Photo archive/Summer trip", rest=0.5, still=False)
        self.frames("copying", 5, 2)
        self.tap({"key": "compact transfers"}, rest=1, still=False)
        self.tap({"tip": "Show each item"}, rest=0.5, still=False)
        self.frames("transfers", 9, 2)

    def p_sync(self) -> None:
        self.start(tabs=one(HOME_TRIP), view="details", pins=[ARCHIVE_TRIP, HOME_TRIP],
                   prefs={"advanced_mode": True})
        self.tap({"key": "compact more"})
        self.shot("more")
        self.tap("Set as sync source")
        self.shot("marked")
        self.push_away("Sync source: ")
        self.shot("no-note")
        self.go_home()
        self.shot("home")
        self.tap("Summer trip")
        self.quiet()
        self.shot("archive")
        self.tap({"key": "compact more"})
        self.tap("Sync ")
        self.shot("options")
        self.tap("Dry run", {"text": "Dry run", "n": 1})
        self.wait(lambda s: any(x[1].startswith("What this") for x in s["seen"]), 40, "no preview")
        self.quiet()
        self.shot("preview")
        self.tap("Copy ")
        self.shot("preview-open")

    def p_add(self) -> None:
        self.start()
        self.drag(200, 700, 0, -500)
        self.tap("Add a remote")
        self.shot("sheet")
        self.tap("Add a remote…")
        self.quiet()
        self.shot("services")
        self.tap("Google Drive")
        self.shot("google-drive")

    def p_split(self) -> None:
        self.start(tabs=split(HOME_TRIP, ARCHIVE_TRIP), view="details")
        self.quiet(pictures=4)
        self.shot("two")

    def p_storage(self) -> None:
        self.start(tabs=one(place("Home server")), view="details")
        self.tap({"key": "compact more"})
        self.shot("more")
        self.drag(200, 800, 0, -400)
        self.tap("Storage breakdown")
        self.quiet()
        self.shot("breakdown")

    # The set of the App Store, in its order.
    def p_store_home(self) -> None:
        self.start(pins=[])
        self.shot("clouds")
        self.drag(200, 700, 0, -80)
        self.shot("clouds-lower")

    def p_store_best(self) -> None:
        self.start(tabs=one(BEST))
        self.quiet(pictures=12)
        self.shot("gallery")
        self.drag(200, 700, 0, -500)
        self.tap("Sunrise over the bay", rest=5)
        self.shot("photo")
        self.start("linux", tabs=one(BEST))
        self.quiet(pictures=8)
        self.shot("linux")

    def p_store_split(self) -> None:
        self.start(tabs=split(HOME_TRIP, ARCHIVE_TRIP))
        self.quiet(pictures=8)
        self.shot("split")

    def copy_out(self, folder: str) -> None:
        """A folder at the top of one cloud, to the top of the other."""
        self.tap(folder, hold=True)
        self.shot(f"picked-{folder}")
        self.tap({"key": "compact copyTo"}, {"key": "copyTo"})
        self.shot(f"where-{folder}")
        self.tap("Photo archive", rest=0.7, still=False)

    def p_store_copy(self) -> None:
        self.start(tabs=one(SERVER), view="details", pins=[])
        self.copy_out("Music")
        time.sleep(4)
        self.shot("music")
        self.slow("4M")
        self.copy_out("Films")
        self.frames("copying", 3, 3)
        self.tap({"key": "compact transfers"}, rest=1, still=False)
        self.frames("transfers", 9, 4)

    PHONE = [p_store_home, p_store_best, p_store_split, p_store_copy, p_home, p_photos, p_linux, p_transfer, p_sync, p_add, p_best, p_list, p_storage,
             p_split]

    # -- iPad -----------------------------------------------------------------

    def t_photos(self) -> None:
        pane = {"explorer_preview": True, "explorer_nav_width": 200.0}
        tabs = one(BEST, HOME_TRIP)
        for name, photo, more in (
            ("wide", "Mountains at dusk", {**pane, "explorer_details_width": 480.0}),
            ("middle", "Sun on the water", {**pane, "explorer_details_width": 380.0}),
            ("no-nav", "Mountains at dusk", {**pane, "explorer_details_width": 480.0,
                                             "explorer_nav": False}),
        ):
            self.start(tabs=tabs, prefs=more)
            self.quiet(pictures=8, seconds=20)
            self.tap(photo, rest=4)
            self.shot(name)
        self.start(tabs=tabs, view="extraLarge")
        self.quiet(pictures=8, seconds=20)
        self.shot("extra")
        self.start(tabs=tabs, view="extraLarge", prefs={"explorer_nav": False})
        self.quiet(pictures=8, seconds=20)
        self.shot("extra-alone")
        self.start(tabs=one(HOME_TRIP, BEST), prefs={"explorer_details": True})
        self.quiet(pictures=8)
        self.tap("Sunrise over the bay")
        self.shot("details")

    def t_dark(self) -> None:
        self.start(tabs=one(BEST, HOME_TRIP), dark=True)
        self.quiet(pictures=8)
        self.shot("best")
        self.tap("Mountains at dusk", twice=True, rest=4)
        self.shot("photo")
        self.start(tabs=one(BEST, HOME_TRIP), dark=True, view="extraLarge")
        self.quiet(pictures=8)
        self.shot("extra")
        self.start(tabs=one(BEST, HOME_TRIP), dark=True, view="extraLarge",
                   prefs={"explorer_nav": False})
        self.quiet(pictures=8)
        self.shot("extra-alone")
        self.start(tabs=one(BEST, HOME_TRIP), dark=True,
                   prefs={"explorer_preview": True, "explorer_nav_width": 200.0,
                          "explorer_details_width": 480.0})
        self.quiet(pictures=8)
        self.tap("Mountains at dusk", rest=4)
        self.shot("preview")
        self.start(tabs=split(HOME_TRIP, ARCHIVE_TRIP), dark=True)
        self.quiet(pictures=8)
        self.shot("two")

    def t_two(self) -> None:
        for view in ("large", "details"):
            self.start(tabs=split(HOME_TRIP, ARCHIVE_TRIP), view=view)
            self.quiet(pictures=8 if view == "large" else 0)
            self.shot(view)
        self.start(tabs=split(HOME_TRIP, ARCHIVE_TRIP), prefs={"explorer_nav": False})
        self.quiet(pictures=8)
        self.shot("no-nav")
        self.start(tabs=split(HOME_TRIP, BEST), prefs={"explorer_nav": False})
        self.quiet(pictures=20)
        self.shot("best")

    def t_menus(self) -> None:
        """Whether a menu stays open: as the app is, and with a steady window."""
        for steady in (False, True):
            self.start(tabs=one(HOME_TRIP))
            self.quiet(pictures=8)
            if steady:
                self.ask("steady")
            for button in ({"key": "sort"}, {"key": "transfer"},
                           {"label": "Menu of Dark cliffs.jpg"}):
                words = self.ask("menu", **button).get("words", [])
                print(f"  steady {steady} {button}: words over time {words}")
                self.shot("after")
                self.ask("at", x=700, y=1200)
                time.sleep(1)

    def t_linux(self) -> None:
        self.start("linux", tabs=one(HOME_TRIP, BEST))
        self.quiet(pictures=8)
        self.shot("photos")
        self.start("linux", tabs=split(HOME_TRIP, ARCHIVE_TRIP))
        self.quiet(pictures=8)
        self.shot("two")
        self.start("linux", tabs=one(BEST), grid=168, dark=True)
        self.quiet(pictures=8)
        self.shot("best-dark")
        self.start("linux", tabs=one(BEST), grid=168)
        self.quiet(pictures=8)
        self.shot("best")
        self.start("linux")
        self.shot("home")

    def t_transfer(self) -> None:
        self.start(tabs=split(HOME_TRIP, ARCHIVE_TRIP), prefs={"explorer_nav": False})
        self.quiet(pictures=8)
        self.tap("Forest trail", hold=True)
        for photo in ("Golden grass", "Harbour at noon", "Low tide"):
            self.tap(photo, rest=0.3)
        self.shot("picked")
        self.slow("100k")
        self.tap({"key": "copyToOther"}, rest=0.5, still=False)
        self.frames("copying", 10, 2)
        self.tap({"tip": "Show each item"}, rest=0.5, still=False)
        self.frames("each", 4, 2)

    def t_sync(self) -> None:
        self.start(tabs=one(HOME_TRIP, ARCHIVE_TRIP), prefs={"advanced_mode": True})
        self.quiet(pictures=8)
        self.tap({"key": "transfer"}, rest=2)
        self.shot("menu")
        self.tap("Set as sync source")
        self.shot("marked")
        self.push_away("Sync source: ")
        self.shot("no-note")
        self.tap({"tip": "Photo archive:Summer trip"}, {"text": "Summer trip", "n": 1})
        self.shot("other")
        self.tap({"key": "transfer"}, rest=2)
        self.shot("menu-there")
        self.tap("Sync ")
        self.shot("options")
        self.tap("Dry run", {"text": "Dry run", "n": 1})
        self.wait(lambda s: any(x[1].startswith("What this") for x in s["seen"]), 40, "no preview")
        self.quiet()
        self.shot("preview")
        self.tap("Copy ")
        self.shot("preview-open")

    def t_home(self) -> None:
        self.start()
        self.shot("home")
        self.tap("Add a remote", {"tip": "Add a remote"}, {"label": "Add a remote"})
        self.shot("add")

    def t_photo(self) -> None:
        self.start(tabs=one(HOME_TRIP))
        self.quiet(pictures=8)
        self.tap("Sunrise over the bay", twice=True, rest=4)
        self.shot("photo")

    # The set of the App Store.
    def t_store_best(self) -> None:
        self.start(tabs=one(BEST))
        self.quiet(pictures=18)
        self.shot("main")
        self.tap("Sunrise over the bay", twice=True, rest=5)
        self.shot("photo")
        self.start("linux", tabs=one(BEST), grid=168)
        self.quiet(pictures=12)
        self.shot("linux")
        self.start(tabs=one(BEST), dark=True)
        self.quiet(pictures=18)
        self.shot("dark")

    def t_store_split(self) -> None:
        self.start(tabs=split(HOME_TRIP, ARCHIVE_TRIP))
        self.quiet(pictures=8)
        self.drag(500, 900, 0, -300)  # to the end: else the last name is cut in half
        time.sleep(3)  # the scroll bar goes away
        self.shot("split")

    def t_store_copy(self) -> None:
        """The two folders are copied and pasted; the photos are in a tab beside them."""
        self.start(tabs=one(BEST, SERVER, ARCHIVE, front=1))
        self.quiet()
        for folder in ("Music", "Films"):
            self.tap({"tip": "Home server:"}, {"text": "Home server", "n": 0}, rest=2)
            self.tap(folder, hold=True)
            self.shot(f"picked-{folder}")
            self.tap({"key": "copy"}, rest=1)
            self.tap({"tip": "Photo archive:"}, {"text": "Photo archive", "n": 0}, rest=2)
            if folder == "Films":
                self.slow("4M")
            self.tap({"key": "paste"}, rest=1, still=False)
            time.sleep(3)
            self.shot(f"pasted-{folder}")
        self.tap({"tip": "Photo archive:Best of summer"}, "Best of summer", rest=2, still=False)
        self.tap({"key": "transfers-button"}, rest=1, still=False)
        self.frames("copying", 9, 4)

    # Not the transfers first: some minutes after the start the iPad says something
    # about Apple Intelligence over them.
    TABLET = [t_store_best, t_store_split, t_store_copy, t_sync, t_two, t_dark, t_menus, t_photos, t_transfer, t_photo, t_linux, t_home]

    # -- a film for App Review ------------------------------------------------

    def record(self, file: str) -> None:
        """A short walk on the iPhone, filmed from when the app is up. simctl
        writes the end of the film, without which it does not play, on SIGINT."""
        self.scene = "film"
        self.prepare()
        try:
            self.start()
            film = subprocess.Popen(["xcrun", "simctl", "io", self.udid, "recordVideo",
                                     "--codec", "h264", "--force", file])
            try:
                time.sleep(4)
                self.tap("Home server", rest=3)
                self.tap("Photos", rest=3)
                self.tap("Summer trip", rest=5)
                self.tap("Sunrise over the bay", rest=5)
            finally:
                film.send_signal(signal.SIGINT)
                film.wait(60)
        finally:
            self.stop_serving()


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--app", required=True)
    p.add_argument("--kit", required=True)
    p.add_argument("--rclone", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--only", default="")
    p.add_argument("--minutes", type=float, default=20)
    p.add_argument("--record")
    p.add_argument("devices", nargs="+", metavar="NAME=UDID")
    args = p.parse_args()
    args.app, args.kit = os.path.abspath(args.app), os.path.abspath(args.kit)
    Path(args.out).mkdir(parents=True, exist_ok=True)
    shutil.rmtree(SEED, ignore_errors=True)
    SEED.mkdir(parents=True)
    good = True
    for device in args.devices:
        name, udid = device.split("=")
        tour = Tour(name, udid, args)
        if args.record:
            tour.record(args.record)
        else:
            good = tour.run() and good
    return 0 if good else 1


if __name__ == "__main__":
    sys.stdout.reconfigure(line_buffering=True)
    sys.exit(main())
