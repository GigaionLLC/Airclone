"""Screenshot the Airclone Web UI with headless Chrome over CDP.

Native-window capture is not possible from this session, but the Web UI is a web
page, so headless Chrome can capture it properly. There is no websocket library
available, so this speaks the protocol directly -- it is a short, well-specified
frame format and only needs text frames.

Auth is real: it signs in over HTTP with `requests`, takes the session cookie
Chrome would have got, and installs it with Network.setCookie. Nothing about the
server is weakened to take a picture.

Usage:
    capture-screenshots.py USER PASSWORD OUTDIR [--chrome PATH] [--prefs FILE] [--only VIEW] [--settle SECONDS]

`--chrome` (or AIRCLONE_CHROME) picks the browser; it defaults to Chrome on
Windows. `--prefs` is a JSON object of SharedPreferences values (without the
`flutter.` prefix), put into the browser's localStorage before the app loads, so
a fresh profile opens the same folder and look as a returning user. In a
container, AIRCLONE_CHROME_NO_SANDBOX=1 adds Chrome's --no-sandbox flag.

Run against a dedicated loopback demo server with invented credentials. The
server uses a self-signed certificate. Needs `requests` and Pillow. The last step resizes each capture to the sizes the
guide and the website expect.
"""

import argparse
import base64
import io
import json
import os
import socket
import struct
import subprocess
import tempfile
import time
from urllib.parse import urlparse

import requests
from PIL import Image

CHROME = r"C:\Program Files\Google\Chrome\Application\chrome.exe"
ORIGIN = "https://127.0.0.1:5799"
PORT = 9333

# name, URL path, CSS width, CSS height, mobile, final PNG size
SHOTS = [
    ("webui-login.png", "/login", 760, 520, False, (1520, 1040)),
    ("webui-desktop.png", "/", 1280, 760, False, (1920, 1140)),
    ("webui-phone.png", "/", 390, 760, True, (780, 1520)),
]


class Ws:
    """The smallest websocket client that can carry CDP."""

    def __init__(self, url):
        u = urlparse(url)
        self.sock = socket.create_connection((u.hostname, u.port), timeout=30)
        key = base64.b64encode(os.urandom(16)).decode()
        path = u.path + (("?" + u.query) if u.query else "")
        req = (
            f"GET {path} HTTP/1.1\r\nHost: {u.hostname}:{u.port}\r\n"
            f"Upgrade: websocket\r\nConnection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n"
        )
        self.sock.sendall(req.encode())
        buf = b""
        while b"\r\n\r\n" not in buf:
            buf += self.sock.recv(4096)
        assert b"101" in buf.split(b"\r\n")[0], buf[:200]
        self.buf = buf.split(b"\r\n\r\n", 1)[1]
        self.next_id = 0

    def _recv(self, n):
        while len(self.buf) < n:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise EOFError("socket closed")
            self.buf += chunk
        out, self.buf = self.buf[:n], self.buf[n:]
        return out

    def send(self, method, **params):
        self.next_id += 1
        payload = json.dumps(
            {"id": self.next_id, "method": method, "params": params}
        ).encode()
        # Client frames must be masked. FIN + text opcode.
        header = b"\x81"
        n = len(payload)
        if n < 126:
            header += bytes([0x80 | n])
        elif n < 65536:
            header += b"\xfe" + struct.pack(">H", n)
        else:
            header += b"\xff" + struct.pack(">Q", n)
        mask = os.urandom(4)
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        self.sock.sendall(header + mask + masked)
        return self.next_id

    def _frame(self):
        b0, b1 = self._recv(2)
        length = b1 & 0x7F
        if length == 126:
            length = struct.unpack(">H", self._recv(2))[0]
        elif length == 127:
            length = struct.unpack(">Q", self._recv(8))[0]
        if b1 & 0x80:  # server frames are not normally masked
            mask = self._recv(4)
            data = self._recv(length)
            data = bytes(c ^ mask[i % 4] for i, c in enumerate(data))
        else:
            data = self._recv(length)
        return b0 & 0x0F, (b0 & 0x80) != 0, data

    def result(self, want_id, timeout=60):
        deadline = time.time() + timeout
        pending = b""
        while time.time() < deadline:
            opcode, fin, data = self._frame()
            if opcode == 0x8:
                raise EOFError("closed by peer")
            if opcode in (0x1, 0x0):
                pending += data
                if not fin:
                    continue
                msg = json.loads(pending.decode())
                pending = b""
                if msg.get("id") == want_id:
                    if "error" in msg:
                        raise RuntimeError(msg["error"])
                    return msg.get("result", {})
        raise TimeoutError(f"no reply to id {want_id}")

    def call(self, method, **params):
        return self.result(self.send(method, **params))


def session_cookie(user, password):
    """Sign in the way a browser does, and return the session token."""
    r = requests.post(
        f"{ORIGIN}/api/login",
        json={"username": user, "password": password},
        headers={"X-Airclone-WebUI": "1"},
        timeout=20,
        verify=False,
    )
    r.raise_for_status()
    for name, value in r.cookies.items():
        if name == "airclone_webui_session":
            return value
    raise SystemExit("no session cookie returned")


def put_prefs(ws, prefs):
    """Put preferences into the browser's localStorage before the app loads."""
    payload = json.dumps(prefs)
    source = (
        "(() => { try { const p = %s; for (const k of Object.keys(p)) "
        "localStorage.setItem('flutter.' + k, JSON.stringify(p[k])); } "
        "catch (e) {} })();" % payload
    )
    ws.call("Page.addScriptToEvaluateOnNewDocument", source=source)


def save_shot(data, path, target):
    with Image.open(io.BytesIO(base64.b64decode(data))) as image:
        rgb = image.convert("RGB")
        if rgb.size != target:
            rgb = rgb.resize(target, Image.LANCZOS)
        rgb.save(path, "PNG", optimize=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("user")
    ap.add_argument("password")
    ap.add_argument("outdir")
    ap.add_argument(
        "--chrome",
        default=os.environ.get("AIRCLONE_CHROME", CHROME),
        help="path to a Chromium/Chrome executable (default: %(default)s)",
    )
    ap.add_argument(
        "--prefs",
        default=None,
        help="JSON object of SharedPreferences values to seed in localStorage",
    )
    ap.add_argument(
        "--only",
        choices=[name.removeprefix("webui-").removesuffix(".png") for name, *_ in SHOTS],
        help="capture just the named view",
    )
    ap.add_argument(
        "--settle", type=float, default=9,
        help="seconds to let CanvasKit and remote thumbnails finish drawing",
    )
    args = ap.parse_args()
    if args.settle < 0:
        ap.error("--settle must be non-negative")
    os.makedirs(args.outdir, exist_ok=True)
    prefs = {}
    if args.prefs:
        with open(args.prefs, encoding="utf-8") as f:
            prefs = json.load(f)
        if not isinstance(prefs, dict):
            ap.error("--prefs must contain a JSON object")
    token = session_cookie(args.user, args.password)
    print("signed in")

    with tempfile.TemporaryDirectory(prefix="airclone-chrome-") as profile:
        capture(args, token, prefs, profile)


def capture(args, token, prefs, profile):
    command = [
        args.chrome,
        "--headless=new",
        f"--remote-debugging-port={PORT}",
        f"--user-data-dir={profile}",
        "--no-first-run",
        "--no-default-browser-check",
        "--hide-scrollbars",
        "--ignore-certificate-errors",
        "--disable-dev-shm-usage",
        "--force-device-scale-factor=2",
    ]
    if os.environ.get("AIRCLONE_CHROME_NO_SANDBOX") == "1":
        command.append("--no-sandbox")
    command.append("about:blank")
    proc = subprocess.Popen(
        command,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    try:
        ws_url = None
        for _ in range(60):
            try:
                tabs = requests.get(
                    f"http://127.0.0.1:{PORT}/json/list", timeout=2
                ).json()
                page = [t for t in tabs if t.get("type") == "page"]
                if page:
                    ws_url = page[0]["webSocketDebuggerUrl"]
                    break
            except Exception:
                pass
            time.sleep(0.5)
        if not ws_url:
            raise SystemExit("Chrome never exposed a debugging target")

        ws = Ws(ws_url)
        ws.call("Page.enable")
        ws.call("Network.enable")
        ws.call(
            "Network.setCookie",
            name="airclone_webui_session",
            value=token,
            url=ORIGIN,
            httpOnly=True,
            secure=True,
        )
        if prefs:
            put_prefs(ws, prefs)

        for name, path, w, h, mobile, final in SHOTS:
            if args.only and name != f"webui-{args.only}.png":
                continue
            ws.call(
                "Emulation.setDeviceMetricsOverride",
                width=w,
                height=h,
                deviceScaleFactor=2,
                mobile=mobile,
            )
            ws.call("Page.navigate", url=f"{ORIGIN}{path}")
            # CanvasKit needs a moment after load to paint the first frame.
            time.sleep(args.settle)
            res = ws.call("Page.captureScreenshot", format="png")
            out = os.path.join(args.outdir, name)
            save_shot(res["data"], out, final)
            print(f"{name}: {os.path.getsize(out)} bytes {final[0]}x{final[1]}")
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


if __name__ == "__main__":
    main()
