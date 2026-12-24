"""Takes the Microsoft Store pictures from the real Windows app.

Run by .github/workflows/windows-screenshots.yml on a throw-away machine, never
on somebody's own PC: it starts the app, moves the mouse, presses keys, writes
the app's settings and renames the machine.

    python shots.py --app DIR --kit DIR --out DIR [--only TEXT]

--app is the unpacked release zip, --kit the branch "store-demo-kit". Every
picture starts the app again with settings of its own, so none depends on
another. Raw pictures of the window go to OUT, and what the screen looked like
after each step to OUT/steps. dev/store/frame.py makes the final ones of them.
"""

from __future__ import annotations

import argparse
import ctypes
import json
import os
import shutil
import subprocess
import sys
import time
import winreg
from ctypes import wintypes as w
from datetime import datetime, timedelta

from PIL import Image, ImageChops, ImageGrab

SIZE = (1600, 880)  # what the frame wants, pixel for pixel
EDGE = 1  # the thin line around a window, which is half transparent: not in the picture
OUTER = (SIZE[0] + 2 * EDGE, SIZE[1] + 2 * EDGE)
AT = (120, 60)
USER = "Sam"  # invented, like the whole profile
PC = "HOME-PC"

user32 = ctypes.WinDLL("user32", use_last_error=True)
dwmapi = ctypes.WinDLL("dwmapi")
user32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))


# --- Mouse and keys -----------------------------------------------------------


class MOUSEINPUT(ctypes.Structure):
    _fields_ = [("dx", w.LONG), ("dy", w.LONG), ("mouseData", w.DWORD), ("dwFlags", w.DWORD),
                ("time", w.DWORD), ("dwExtraInfo", ctypes.c_size_t)]


class KEYBDINPUT(ctypes.Structure):
    _fields_ = [("wVk", w.WORD), ("wScan", w.WORD), ("dwFlags", w.DWORD), ("time", w.DWORD),
                ("dwExtraInfo", ctypes.c_size_t)]


class _U(ctypes.Union):
    _fields_ = [("mi", MOUSEINPUT), ("ki", KEYBDINPUT)]


class INPUT(ctypes.Structure):
    _fields_ = [("type", w.DWORD), ("u", _U)]


VK = {"ctrl": 0x11, "shift": 0x10, "alt": 0x12, "enter": 0x0D, "esc": 0x1B, "tab": 0x09, "down": 0x28,
      "up": 0x26, "left": 0x25, "right": 0x27, "space": 0x20, "home": 0x24, "end": 0x23, "f5": 0x74}
EXTENDED = {0x28, 0x26, 0x25, 0x27, 0x24, 0x23}


def _send(event: INPUT) -> None:
    user32.SendInput(1, ctypes.byref(event), ctypes.sizeof(INPUT))


def _key(vk: int, up: bool) -> None:
    flags = (2 if up else 0) | (1 if vk in EXTENDED else 0)
    _send(INPUT(1, _U(ki=KEYBDINPUT(vk, user32.MapVirtualKeyW(vk, 0), flags, 0, 0))))
    time.sleep(0.03)


def _mouse(flags: int, data: int = 0) -> None:
    _send(INPUT(0, _U(mi=MOUSEINPUT(0, 0, data & 0xFFFFFFFF, flags, 0, 0))))


# --- The app ------------------------------------------------------------------


class App:
    def __init__(self, exe: str, env: dict, steps: str) -> None:
        self.steps, self.count = steps, 0
        self.process = subprocess.Popen([exe], cwd=os.path.dirname(exe), env=env)
        self.window = 0
        for _ in range(300):
            self.window = self._find()
            if self.window:
                break
            time.sleep(0.2)
        if not self.window:
            raise SystemExit("the app showed no window within 60 s")
        self.away()
        self.place()

    def _find(self) -> int:
        found = []

        @ctypes.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
        def each(hwnd, _):
            pid = w.DWORD()
            user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
            name = ctypes.create_unicode_buffer(100)
            user32.GetClassNameW(hwnd, name, 100)
            if pid.value == self.process.pid and user32.IsWindowVisible(hwnd) and "FLUTTER" in name.value:
                found.append(hwnd)
            return True

        user32.EnumWindows(each, 0)
        return found[0] if found else 0

    def seen(self) -> tuple[int, int, int, int]:
        """The window as one sees it, without the invisible edge for resizing."""
        r = w.RECT()
        dwmapi.DwmGetWindowAttribute(w.HWND(self.window), 9, ctypes.byref(r), ctypes.sizeof(r))
        return r.left, r.top, r.right, r.bottom

    def place(self) -> None:
        for _ in range(4):
            outer = w.RECT()
            user32.GetWindowRect(w.HWND(self.window), ctypes.byref(outer))
            l, t, r, b = self.seen()
            if (l, t) == AT and (r - l, b - t) == OUTER:
                break
            user32.SetWindowPos(
                w.HWND(self.window), w.HWND(-1), AT[0] + outer.left - l, AT[1] + outer.top - t,
                OUTER[0] + (outer.right - outer.left) - (r - l), OUTER[1] + (outer.bottom - outer.top) - (b - t), 0x40)
            time.sleep(0.5)
        user32.SetForegroundWindow(w.HWND(self.window))
        l, t, r, b = self.seen()
        print(f"  window at {l},{t}, {r - l}x{b - t}, dpi {user32.GetDpiForWindow(w.HWND(self.window))}")

    def corner(self) -> tuple[int, int]:
        l, t = self.seen()[:2]
        return l + EDGE, t + EDGE

    def grab(self) -> Image.Image:
        l, t = self.corner()
        return ImageGrab.grab((l, t, l + SIZE[0], t + SIZE[1])).convert("RGB")

    def still(self, quiet: float = 1.5, most: float = 30) -> None:
        """Until nothing has moved for [quiet] seconds."""
        end, since, last = time.time() + most, time.time(), self.grab()
        while time.time() < end:
            time.sleep(0.2)
            now = self.grab()
            if ImageChops.difference(now, last).getbbox():
                since = time.time()
            elif time.time() - since >= quiet:
                return
            last = now
        print("  (still moving)")

    def step(self, name: str) -> None:
        self.count += 1
        self.grab().save(os.path.join(self.steps, f"{self.count:02d}-{name}.png"))

    def away(self) -> None:
        user32.SetCursorPos(1918, 1078)

    def click(self, x: int, y: int, shift: bool = False) -> None:
        """Points are pixels of the picture."""
        l, t = self.corner()
        user32.SetCursorPos(l + x, t + y)
        time.sleep(0.25)
        if shift:
            _key(VK["shift"], False)
        _mouse(2)
        time.sleep(0.04)
        _mouse(4)
        if shift:
            _key(VK["shift"], True)
        time.sleep(0.5)

    def wheel(self, x: int, y: int, notches: int) -> None:
        """Down, or up when negative."""
        l, t = self.corner()
        user32.SetCursorPos(l + x, t + y)
        time.sleep(0.2)
        for _ in range(abs(notches)):
            _mouse(0x0800, -120 if notches > 0 else 120)
            time.sleep(0.05)
        time.sleep(0.5)

    def drag(self, x: int, y: int, tx: int, ty: int) -> None:
        l, t = self.corner()
        user32.SetCursorPos(l + x, t + y)
        time.sleep(0.2)
        _mouse(2)
        for i in range(1, 11):
            user32.SetCursorPos(l + x + (tx - x) * i // 10, t + y + (ty - y) * i // 10)
            time.sleep(0.02)
        _mouse(4)
        time.sleep(0.5)

    def key(self, *combos: str) -> None:
        for combo in combos:
            parts = combo.split("+")
            codes = [VK.get(p) or ord(p.upper()) for p in parts]
            for c in codes:
                _key(c, False)
            for c in reversed(codes):
                _key(c, True)
            time.sleep(0.25)

    def type(self, text: str) -> None:
        for ch in text:
            code = user32.VkKeyScanW(ctypes.c_wchar(ch))
            shift = code & 0x100
            if shift:
                _key(VK["shift"], False)
            _key(code & 0xFF, False)
            _key(code & 0xFF, True)
            if shift:
                _key(VK["shift"], True)
        time.sleep(0.4)

    def go(self, address: str) -> None:
        self.key("ctrl+l")
        self.key("ctrl+a")
        self.type(address)
        self.key("enter")
        self.away()
        self.still()

    def command(self, words: str) -> None:
        """Something of the command palette."""
        self.key("ctrl+k")
        time.sleep(0.5)
        self.type(words)
        self.step("palette")
        self.key("enter")
        time.sleep(0.8)

    def close(self) -> None:
        subprocess.run(["taskkill", "/F", "/T", "/PID", str(self.process.pid)], capture_output=True)
        subprocess.run(["taskkill", "/F", "/IM", "airclone.exe"], capture_output=True)
        time.sleep(1)


# --- Settings, as the app stores them -----------------------------------------


def server(path: str) -> dict:
    return {"name": "Home server", "type": "sftp", "fs": "Home server:", "isLocal": False, "path": path}


def archive(path: str) -> dict:
    return {"name": "Photo archive", "type": "webdav", "fs": "Photo archive:", "isLocal": False, "path": path}


def tabs(*each: dict, current: int = 0) -> dict:
    return {"current": current, "tabs": list(each)}


TRIP = "Photos/Summer trip"


def settings(layout: str, theme: str, open_tabs: dict, view: str, grid: int, mode: str, scale: float, more: dict) -> dict:
    pane, explorer = {}, {}
    for remote in ("Home server", "Photo archive"):
        for scope in ("", "mac:", "linux:"):
            pane[scope + remote] = {"viewMode": mode, "sortKey": "name", "ascending": True, "gridSize": grid}
        explorer[remote] = {"view": view, "sortKey": "name", "ascending": True}
    prefs = {
        "layout_desktop": layout,
        "themeMode": theme,
        "look_intro_seen": 1_000_000,
        "restore_tabs": True,
        "mac_enter_hint_seen": True,
        "recents_enabled": False,
        "interface_scale": scale,
        "view_memory_v1": json.dumps(pane),
        "explorer_view_v1": json.dumps(explorer),
        "window_tabs_v1": json.dumps(open_tabs),
        **more,
    }
    return {f"flutter.{k}": v for k, v in prefs.items()}


def saved_tasks() -> str:
    now = datetime.now()

    def task(id_, name, src, dst, kind, hour, options, ago):
        return {
            "id": id_, "name": name, "srcFs": src, "srcLabel": src, "dstFs": dst, "dstLabel": dst,
            "options": options, "kind": kind,
            "schedule": {"kind": "daily", "intervalMinutes": 360, "hour": hour, "minute": 0, "weekdays": []},
            "lastRun": now.isoformat(),
            "history": [{"at": (now - timedelta(hours=ago)).isoformat(), "ok": True, "durationMs": 42000}],
        }

    return json.dumps([
        task("a1", "Back up Documents", "Home server:Documents", "Photo archive:Backups/Documents", "backup", 20,
             {"mode": "copy"}, 3),
        task("a2", "Copy new photos to the archive", "Home server:Photos", "Photo archive:Photos", "transfer", 21,
             {"mode": "copy"}, 2),
        task("a3", "Keep the album up to date", "Home server:Photos/Summer trip", "Photo archive:Summer trip",
             "transfer", 22, {"mode": "sync"}, 1),
    ])


# --- The pictures -------------------------------------------------------------


class Lab:
    def __init__(self, args) -> None:
        self.app, self.kit, self.out = args.app, args.kit, args.out
        self.exe = os.path.join(self.app, "airclone.exe")
        self.rclone = os.path.join(self.app, "rclone.exe")
        self.home = rf"C:\Users\{USER}"
        self.data = os.path.join(self.home, "AppData", "Roaming")
        self.env = {k: v for k, v in os.environ.items() if not k.upper().startswith(("GITHUB_", "RUNNER_", "RCLONE"))}
        self.env.update(USERPROFILE=self.home, APPDATA=self.data, HOMEPATH=rf"\Users\{USER}", USERNAME=USER,
                        LOCALAPPDATA=os.path.join(self.home, "AppData", "Local"))
        # Windows makes the path of this folder from the variables of the app.
        self.support = os.path.join(self.data, "Gigaion, LLC", "Airclone")
        self.servers: list[subprocess.Popen] = []
        self.work = r"C:\demo"

    def profile(self) -> None:
        # Few enough that the clouds below them all fit.
        for name in (r"Documents\Letters", r"Documents\Recipes", r"Pictures\Garden", r"Pictures\Summer 2026"):
            os.makedirs(os.path.join(self.home, name), exist_ok=True)
        conf = os.path.join(self.data, "rclone")
        os.makedirs(conf, exist_ok=True)
        with open(os.path.join(self.kit, "rclone.server.conf"), encoding="utf-8") as f:
            text = f.read().replace("@HOST@", "127.0.0.1")
        with open(os.path.join(conf, "rclone.conf"), "w", encoding="utf-8", newline="\n") as f:
            f.write(text)

    def clouds(self, limit: str = "off", prepare=None) -> None:
        """Fresh demo files on two servers."""
        for p in self.servers:
            p.kill()
            p.wait()
        shutil.rmtree(self.work, ignore_errors=True)
        shutil.copytree(self.kit, self.work, ignore=shutil.ignore_patterns(".git"))
        subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                        os.path.join(self.work, "set-times.ps1")], check=True)
        if prepare:
            prepare(self.work)
        empty = os.path.join(self.work, "serve.conf")
        open(empty, "w").close()
        common = ["--config", empty, "--cache-dir", os.path.join(self.work, "cache"), "--bwlimit", limit,
                  "--dir-cache-time", "1s"]
        self.servers = [
            subprocess.Popen([self.rclone, "serve", "sftp", self.work + r"\cloud-a", "--addr", "127.0.0.1:8022",
                              "--user", "sample", "--pass", "sample", *common]),
            subprocess.Popen([self.rclone, "serve", "webdav", self.work + r"\cloud-b", "--addr", "127.0.0.1:8023",
                              *common]),
        ]
        time.sleep(2)

    def start(self, name: str, layout: str = "explorer", theme: str = "light", open_tabs: dict | None = None,
              view: str = "extraLarge", grid: int = 128, mode: str = "grid", scale: float = 1.25,
              more: dict | None = None) -> App:
        print(f"== {name}")
        os.makedirs(self.support, exist_ok=True)
        prefs = settings(layout, theme, open_tabs or tabs({"a": server(TRIP)}), view, grid, mode, scale, more or {})
        with open(os.path.join(self.support, "shared_preferences.json"), "w", encoding="utf-8") as f:
            json.dump(prefs, f)
        dark(theme == "dark")
        steps = os.path.join(self.out, "steps", name)
        os.makedirs(steps, exist_ok=True)
        app = App(self.exe, self.env, steps)
        time.sleep(4)
        app.place()
        app.still(3, 60)
        app.step("open")
        return app

    def keep(self, app: App, name: str) -> None:
        app.away()
        time.sleep(0.3)
        picture = app.grab()
        picture.save(os.path.join(self.out, f"{name}.png"))
        print(f"  saved {name}.png")


def dark(on: bool) -> None:
    path = r"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
    with winreg.CreateKey(winreg.HKEY_CURRENT_USER, path) as k:
        for name in ("AppsUseLightTheme", "SystemUsesLightTheme"):
            winreg.SetValueEx(k, name, 0, winreg.REG_DWORD, 0 if on else 1)


def rename_pc() -> None:
    """The name of the PC is a folder in the path of a backup."""
    base = r"SYSTEM\CurrentControlSet"
    for path, name in ((base + r"\Control\ComputerName\ActiveComputerName", "ComputerName"),
                       (base + r"\Control\ComputerName\ComputerName", "ComputerName"),
                       (base + r"\Services\Tcpip\Parameters", "Hostname"),
                       (base + r"\Services\Tcpip\Parameters", "NV Hostname")):
        try:
            with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, path, 0, winreg.KEY_SET_VALUE) as k:
                winreg.SetValueEx(k, name, 0, winreg.REG_SZ, PC)
        except OSError as e:
            print(f"  (the name of the PC stays: {e})")
    said = subprocess.run([sys.executable, "-c", "import socket; print(socket.gethostname())"],
                          capture_output=True, text=True).stdout.strip()
    print(f"this PC is called {said}")


# One function for each; the raw pictures begin with its name.


def main_picture(lab: Lab) -> None:
    app = lab.start("main_picture", view="large")
    app.command("Details pane")
    app.away()
    app.still()
    app.click(375, 413)  # Dark cliffs
    app.away()
    app.still(3)
    lab.keep(app, "main_picture")
    app.close()


def split(lab: Lab) -> None:
    both = tabs({"a": server(TRIP), "b": archive("Best of summer"), "side": 0})
    app = lab.start("split", open_tabs=both, view="large")
    lab.keep(app, "split")
    app.close()


def mac(lab: Lab) -> None:
    app = lab.start("mac", layout="mac", mode="columns", open_tabs=tabs({"a": server("")}))
    app.click(330, 161)  # Photos
    app.away()
    app.still()
    app.step("photos")
    app.click(600, 134)  # Summer trip
    app.away()
    app.still()
    app.step("trip")
    app.command("Preview pane")
    app.click(870, 545)  # Sunrise over the bay
    app.away()
    app.still(3)
    lab.keep(app, "mac-columns")
    app.close()
    app = lab.start("mac-gallery", layout="mac", mode="gallery")
    app.type("sunr")
    app.still(3)
    lab.keep(app, "mac-gallery")
    app.close()


def linux(lab: Lab) -> None:
    for grid in (112, 140):
        app = lab.start(f"linux-{grid}", layout="linux", grid=grid, open_tabs=tabs({"a": archive("Best of summer")}))
        lab.keep(app, f"linux-{grid}")
        app.close()


def night(lab: Lab) -> None:
    app = lab.start("night", theme="dark", open_tabs=tabs({"a": archive("Best of summer")}))
    lab.keep(app, "night")
    app.close()


def tasks(lab: Lab) -> None:
    app = lab.start("tasks", view="large", scale=1.5, more={"transfer_tasks": saved_tasks()})
    app.command("Saved tasks")
    app.away()
    app.still()
    lab.keep(app, "tasks")
    app.close()


def backup(lab: Lab) -> None:
    app = lab.start("backup", view="large", scale=1.5)
    app.command("Back up a folder")
    app.away()
    app.still()
    app.step("form")
    app.click(484, 611)  # Also run while Airclone is closed: nobody has tested that in the Store's package
    app.click(1080, 262)  # What to back up: Choose
    app.click(760, 530)  # Pictures
    app.still()
    app.step("pictures")
    app.click(760, 417)  # Summer 2026
    app.still()
    app.step("summer")
    app.click(1055, 763)  # Select this folder
    app.step("chosen")
    app.click(1080, 368)  # Where to keep it: Choose
    app.wheel(760, 500, 20)
    app.still()
    app.step("clouds")
    app.click(760, 670)  # Photo archive
    app.still()
    app.step("archive")
    app.click(760, 351)  # Backups
    app.still()
    app.click(1055, 763)  # Select this folder
    app.away()
    app.still()
    lab.keep(app, "backup")
    app.close()


def sync(lab: Lab) -> None:
    app = lab.start("sync", view="large", scale=1.5)
    app.command("Set as sync source")
    app.away()
    app.step("marked")
    app.go("Photo archive:Summer trip")
    time.sleep(12)
    app.step("there")
    app.drag(700, 780, 700, 878)  # the message about the sync source
    app.away()
    app.step("no-message")
    app.command("into here")
    app.away()
    app.still()
    app.step("options")
    app.click(1108, 781)  # Dry run
    app.away()
    app.still(3)
    lab.keep(app, "sync")
    app.close()


def older_copy(work: str) -> None:
    """The other side of the sync has two photos too many and an older list."""
    there = os.path.join(work, "cloud-b", "Summer trip")
    for n, name in enumerate(("Dark cliffs.jpg", "Low tide.jpg"), 1):
        shutil.copy2(os.path.join(work, "cloud-a", "Photos", "Summer trip", name), os.path.join(there, f"Blurry photo {n}.jpg"))
    packing = os.path.join(there, "Packing list.txt")
    with open(packing, "w", encoding="utf-8") as f:
        f.write("Tent\nSun hats\n")
    old = datetime(2026, 7, 1, 19, 30).timestamp()
    os.utime(packing, (old, old))


def copying(lab: Lab) -> None:
    app = lab.start("copying", open_tabs=tabs({"a": archive("Best of summer")}, {"a": server("Photos")}), view="large")
    app.click(375, 248)
    app.click(1329, 248, shift=True)  # eight photos, as many as the list has room for
    app.key("ctrl+c", "ctrl+tab")
    app.away()
    app.still()
    app.key("ctrl+v")
    time.sleep(0.7)
    app.key("ctrl+tab")
    app.click(1402, 278)  # which files
    app.away()
    for i in range(16):
        time.sleep(1)
        lab.keep(app, f"copying-{i:02d}")
    app.close()


PICTURES = {f.__name__: f for f in (main_picture, split, mac, linux, night, tasks, backup, sync, copying)}
SLOW = {"copying"}
PREPARE = {"sync": older_copy}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--app", required=True)
    ap.add_argument("--kit", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--only", default="", help="names of pictures, with a comma between them")
    args = ap.parse_args()
    if os.environ.get("GITHUB_ACTIONS") != "true":
        raise SystemExit("only for a throw-away machine of GitHub Actions")
    for name in ("app", "kit", "out"):
        setattr(args, name, os.path.abspath(getattr(args, name)))
    os.makedirs(args.out, exist_ok=True)
    lab = Lab(args)
    rename_pc()
    lab.profile()
    failed = []
    wanted = [n for n in args.only.replace(" ", "").split(",") if n] or list(PICTURES)
    for name in wanted:
        lab.clouds("100k" if name in SLOW else "off", PREPARE.get(name))
        try:
            PICTURES[name](lab)
        except (Exception, SystemExit) as e:  # the other pictures are still wanted
            print(f"  FAILED {name}: {e!r}")
            ImageGrab.grab().save(os.path.join(args.out, f"failed-{name}.png"))
            failed.append(name)
            subprocess.run(["taskkill", "/F", "/IM", "airclone.exe"], capture_output=True)
    for p in lab.servers:
        p.kill()
    return 1 if failed else 0


if __name__ == "__main__":
    sys.stdout.reconfigure(line_buffering=True)
    sys.exit(main())
