# The pictures of the Mac App Store. Sourced by shots.sh. The Mac has a title
# bar more than the lab (TITLE in shots.sh).
trip="$(place 'Home server' 'Photos/Summer trip')"
photos="$(place 'Home server' 'Photos')"
best="$(place 'Photo archive' 'Best of summer')"
small="$(place 'Photo archive' 'Summer trip')"
backups="$(place 'Photo archive' 'Backups')"
tabs() { local t="" n="$1" p; shift; for p in "$@"; do t+=",{\"a\":$p}"; done; echo "{\"current\":$n,\"tabs\":[${t#,}]}"; }

# The graphics of a virtual Mac spoil single letters now and then, and a photo can stay
# away at the first start. So each scene is taken several times: look, and use a clean one.
TAKES="${TAKES:-4}"
take() { # NAME, after seed
  open_app; away; still "$1"
}
scene_windows() {
  local i
  for i in $(seq "$TAKES"); do
    seed explorer light "$(one "$trip")"; take "10-windows-$i"
    seed explorer light "$(one "$best")"; take "12-windows-best-$i"
  done
}
scene_split() { # 0.95: four photos beside each other in each half
  local i
  for i in $(seq "$TAKES"); do SCALE=0.95 seed explorer light "$(two "$trip" "$best")"; take "20-split-$i"; done
}
scene_linux() {
  local i
  for i in $(seq "$TAKES"); do
    seed linux light "$(one "$trip")"; take "30-linux-$i"
    GRID=160 seed linux light "$(one "$best")"; take "31-linux-best-$i"
  done
}

# Three folders to the backups, one after the other. The photos are in the tab beside
# them; their thumbnails come first, while the server is fast.
copy_folder() { # X SECONDS
  click 200 55; sleep 1; click "$1" 440; cmd c; click 720 55; sleep 1; cmd v; sleep "$2"
  click 1000 1100 # closes the list, which opens by itself
}
scene_transfers() {
  seed explorer light "$(tabs 2 "$photos" "$backups" "$trip")"; open_app; away; still 40-before
  serve 150k; sleep 2
  copy_folder 660 4; copy_folder 900 4; picture 41-two-done; copy_folder 1140 1
  click 1160 55; sleep 0.8; click 1960 250; away
  local i; for i in 1 2 3 4 5 6 7 8; do sleep 1; picture "42-transfers-$i"; done
  quit; fresh_kit; serve
}
scene_sync() {
  local i
  for i in $(seq "$TAKES"); do
    seed explorer light "$(tabs 0 "$photos" "$small")"; take "50-before-$i"
    click 1140 440; click 1370 250; sleep 0.5; picture "51-menu-$i"; click 1450 652
    sleep 0.7; picture "52-source-$i"; drag 1100 1098 1100 1240
    click 720 55; sleep 1.5; click 1370 250; sleep 0.5; picture "53-menu-$i"; click 1650 725
    sleep 1.5; away; picture "54-options-$i"; click 1602 1054; sleep 3
    away; still "55-preview-$i"; click 760 610; away; sleep 1; still "56-preview-list-$i"
  done
}
scene_dark() {
  local i
  for i in $(seq "$TAKES"); do seed explorer dark "$(one "$best")"; take "60-dark-$i"; done
}

for s in windows split linux transfers sync dark; do scene "$s"; done
