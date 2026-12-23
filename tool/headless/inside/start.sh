#!/usr/bin/env bash
# The main process of a run: the display, the sample remotes, then the app.
# run.sh sets LAB_*. Everything here is private to this container: its display,
# its home folder, and a network that is loopback only.
set -euo pipefail

mkdir -p /tmp/fb /tmp/app /out "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

# -fbdir puts the picture in a file, which pictures.py reads straight from memory.
Xvfb "$DISPLAY" -screen 0 "${LAB_SCREEN}x24" -fbdir /tmp/fb -nolisten tcp >/tmp/xvfb.log 2>&1 &

# Copies, not the image's own files: a folder that comes from an image layer
# cannot be renamed in place, which a real disk can always do.
cp -a /work/bundle /tmp/app/
own="" # run.sh --sample: other sample data, which its setup.sh puts in place
if [ -f /sample/setup.sh ]; then own=1; else cp -a /opt/lab/home/. "$HOME/"; fi
mkdir -p "$XDG_CONFIG_HOME/rclone" "$XDG_DATA_HOME/com.gigaionllc.airclone"
cat >"$XDG_CONFIG_HOME/user-dirs.dirs" <<END
XDG_DESKTOP_DIR="\$HOME/Desktop"
XDG_DOCUMENTS_DIR="\$HOME/Documents"
XDG_DOWNLOAD_DIR="\$HOME/Downloads"
XDG_MUSIC_DIR="\$HOME/Music"
XDG_PICTURES_DIR="\$HOME/Pictures"
XDG_VIDEOS_DIR="\$HOME/Videos"
END

rclone=/tmp/app/bundle/rclone
serve() { "$rclone" --config "" serve "$@" >>/tmp/serve.log 2>&1 & }
if [ -n "$own" ]; then
source /sample/setup.sh
else
remotes="$HOME/remotes"
cat >"$XDG_CONFIG_HOME/rclone/rclone.conf" <<END
[Work]
type = alias
remote = $remotes/work

[Backup]
type = alias
remote = $remotes/backup

[Photos]
type = alias
remote = $remotes/photos

[Slow]
type = webdav
url = http://127.0.0.1:8102
vendor = other

[Read only]
type = webdav
url = http://127.0.0.1:8103
vendor = other

[Failing]
type = webdav
url = http://127.0.0.1:8104
vendor = other
user = lab
pass = $("$rclone" obscure not-the-password)
END

serve webdav "$remotes/slow" --addr 127.0.0.1:8101
python3 /opt/lab/slow_link.py 8102 8101 >/tmp/slow.log 2>&1 &
serve webdav "$remotes/readonly" --addr 127.0.0.1:8103 --read-only
# Failing: it wants another password than the remote has, so it answers 401.
serve webdav "$remotes/slow" --addr 127.0.0.1:8104 --user lab --pass the-password
fi

python3 - "$XDG_DATA_HOME/com.gigaionllc.airclone/shared_preferences.json" <<'END'
import json, os, sys
prefs = {
    "layout_desktop": os.environ["LAB_LAYOUT"],
    "show_experimental_layouts": True,  # Explorer still is one in most checkouts
    "themeMode": os.environ["LAB_THEME"],
    "look_intro_seen": 1_000_000,  # never "Choose how Airclone looks"
}
for line in os.environ.get("LAB_PREFS", "").splitlines():
    key, _, value = line.partition("=")
    prefs[key] = json.loads(value)
json.dump({f"flutter.{k}": v for k, v in prefs.items()}, open(sys.argv[1], "w"))
END

for _ in $(seq 100); do xdpyinfo >/dev/null 2>&1 && break; sleep 0.05; done
# Its size is set before it opens: a resize while the app starts can leave a torn
# picture that stays until something is drawn.
sed "s/LAB_WIDTH/${LAB_SIZE%x*}/; s/LAB_HEIGHT/${LAB_SIZE#*x}/" /opt/lab/openbox.xml >/tmp/openbox.xml
openbox --config-file /tmp/openbox.xml >/tmp/openbox.log 2>&1 &

# The text size and dark mode of the desktop, where the engine looks for them.
gsettings set org.gnome.desktop.interface text-scaling-factor "$LAB_TEXT_SCALE"
[ "$LAB_THEME" = dark ] && gsettings set org.gnome.desktop.interface color-scheme prefer-dark

while ! xprop -root _NET_SUPPORTING_WM_CHECK 2>/dev/null | grep -q window; do sleep 0.05; done
[ -n "$LAB_UI_SCALE" ] && export AIRCLONE_SCALE="$LAB_UI_SCALE"
set +e
# No session bus: with one, the engine asks a settings portal nobody runs here and
# never looks at the text size set above.
/tmp/app/bundle/airclone >/out/app.log 2>&1
echo "the app ended with $?" | tee -a /out/app.log >/tmp/app-ended
sleep infinity
