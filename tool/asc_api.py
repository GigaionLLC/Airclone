#!/usr/bin/env python3
"""The small part of App Store Connect that asc_listing.py and asc_screenshots.py share:
signing in, a call, and finding the version to write to.
"""

from __future__ import annotations

import base64
import json
import time
import urllib.error
import urllib.request

HOST = "https://api.appstoreconnect.apple.com"

# States in which Apple takes changes to a page. Everything else is in review or
# was shipped. The app info (privacy address, subtitle) uses the same words.
EDITABLE = ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED",
            "METADATA_REJECTED", "INVALID_BINARY")


class AscError(Exception):
    """Apple refused a call, or what it has is not what is needed."""


def option(argv: list[str], name: str, default: str | None = None) -> str | None:
    """The value after `name`. A missing value is an error, not the next option."""
    if name not in argv:
        return default
    i = argv.index(name) + 1
    if i >= len(argv) or argv[i].startswith("--"):
        raise AscError("%s needs a value" % name)
    return argv[i]


class Api:
    """Signed calls. A key is good for 10 minutes and renewed before that."""

    def __init__(self, key: str, key_id: str, issuer: str) -> None:
        self.key, self.key_id, self.issuer = key, key_id, issuer
        self._token, self._until = "", 0.0

    def token(self) -> str:
        if time.time() < self._until:
            return self._token
        from cryptography.hazmat.primitives import hashes, serialization
        from cryptography.hazmat.primitives.asymmetric import ec, utils

        def b64u(b: bytes) -> bytes:
            return base64.urlsafe_b64encode(b).rstrip(b"=")

        with open(self.key, "rb") as f:
            pk = serialization.load_pem_private_key(f.read(), password=None)
        now = int(time.time())
        text = (b64u(json.dumps({"alg": "ES256", "kid": self.key_id, "typ": "JWT"}).encode())
                + b"." + b64u(json.dumps({"iss": self.issuer, "iat": now, "exp": now + 600,
                                          "aud": "appstoreconnect-v1"}).encode()))
        r, s = utils.decode_dss_signature(pk.sign(text, ec.ECDSA(hashes.SHA256())))
        signed = text + b"." + b64u(r.to_bytes(32, "big") + s.to_bytes(32, "big"))
        self._token, self._until = signed.decode(), now + 480
        return self._token

    def call(self, method: str, path: str, body: dict | None = None) -> dict:
        """The answer, or AscError with every reason Apple gave."""
        req = urllib.request.Request(
            HOST + path, data=json.dumps(body).encode() if body else None, method=method,
            headers={"Authorization": "Bearer " + self.token(),
                     "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=90) as r:
                text = r.read()
                return json.loads(text) if text else {}
        except urllib.error.HTTPError as e:
            raw = e.read()
            try:
                why = "\n".join("  %s | %s" % (x.get("title"), x.get("detail"))
                                for x in json.loads(raw).get("errors", []))
            except ValueError:
                why = "  " + raw[:300].decode("utf-8", "replace")
            raise AscError("%s %s: HTTP %s\n%s" % (method, path, e.code, why)) from None
        except OSError as e:
            raise AscError("%s %s: no answer (%s)" % (method, path, e)) from None


def pick_version(api, app: str, platform: str, want: str | None, write: bool) -> dict:
    """The version to work on: the one named, else the one that can be edited.

    With `write`, a version that can't be edited is refused before anything is
    sent. A report may look at any.
    """
    found = [v for v in api.call("GET", "/v1/apps/%s/appStoreVersions?limit=200" % app)["data"]
             if v["attributes"]["platform"] == platform]
    if want:
        ver = next((v for v in found if v["attributes"]["versionString"] == want), None)
        if ver is None:
            raise AscError("no %s version %s (there are: %s)" % (
                platform, want,
                ", ".join(v["attributes"]["versionString"] for v in found) or "none"))
    else:
        ver = next((v for v in found if v["attributes"]["appStoreState"] in EDITABLE),
                   found[0] if found else None)
        if ver is None:
            raise AscError("no %s version found" % platform)
    a = ver["attributes"]
    print("%s %s (%s)" % (platform, a["versionString"], a["appStoreState"]))
    if write and a["appStoreState"] not in EDITABLE:
        raise AscError("refusing: %s %s is %s, so Apple takes no changes to it"
                       % (platform, a["versionString"], a["appStoreState"]))
    return ver


def english(api, path: str) -> dict | None:
    """The en-US entry among the localizations at `path`."""
    return next((x for x in api.call("GET", path + "?limit=200")["data"]
                 if x["attributes"]["locale"] == "en-US"), None)
