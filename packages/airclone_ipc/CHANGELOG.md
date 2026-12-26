# Changelog

## 0.1.0 — unreleased

First version of Airclone's local bridge transport.

- `BridgeEndpoint` places the endpoint in the per-user runtime folder
  (`$XDG_RUNTIME_DIR/airclone/` or `$HOME/.cache/airclone/run/` on Linux,
  `$HOME/Library/Caches/com.gigaionllc.airclone/run/` on macOS,
  `%LOCALAPPDATA%\Gigaion\Airclone\run\` on Windows) and checks it is private.
- Unix-socket listener, connection and client on Linux and macOS: folder 0700
  owned by this user and never a link, socket 0600, peer user id checked
  (SO_PEERCRED, LOCAL_PEERCRED), stale socket replaced only when nobody
  answers, a second listener refused clearly.
- Windows named-pipe listener, connection and client by FFI: random pipe name
  written to an owner-only file, current-user-only DACL, remote clients
  rejected, first-instance flag, exclusive listener lock, overlapped I/O so
  the calling isolate never blocks, several clients at once, clean close.
- Strict frame types and parsing: one UTF-8 JSON object per line, 1 MiB
  client→app and 4 MiB app→client, unknown keys and wrong types refused,
  hello first and once, settings only in cli mode.
