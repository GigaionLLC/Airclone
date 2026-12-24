# The pictures of the Mac App Store. Sourced by shots.sh. The Mac has a title
# bar more than the lab (TITLE in shots.sh).
trip="$(place 'Home server' 'Photos/Summer trip')"
photos="$(place 'Home server' 'Photos')"
best="$(place 'Photo archive' 'Best of summer')"
small="$(place 'Photo archive' 'Summer trip')"
backups="$(place 'Photo archive' 'Backups')"
tabs() { local t="" n="$1" p; shift; for p in "$@"; do t+=",{\"a\":$p}"; done; echo "{\"current\":$n,\"tabs\":[${t#,}]}"; }

scene_windows() {
  seed explorer light "$(one "$trip")"; open_app; away; still 10-windows
  sleep 15; picture 11-windows-later; ls -la "$DATA/tmp" "$DATA/Library/Caches" "$DATA/Library/Caches"/*
  seed explorer light "$(one "$best")"; open_app; away; still 12-windows-best
}
scene_split() {
  SCALE=1.0 seed explorer light "$(two "$trip" "$small")"; open_app; away; still 20-split
  SCALE=1.0 seed explorer light "$(two "$trip" "$best")"; open_app; away; still 21-split-best
}
scene_linux() {
  seed linux light "$(one "$trip")"; open_app; away; still 30-linux
  GRID=160 seed linux light "$(one "$best")"; open_app; away; still 31-linux-best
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
  seed explorer light "$(tabs 0 "$photos" "$small")"; open_app; away; still 50-before
  click 1140 440; click 1370 250; sleep 0.5; picture 51-menu; click 1450 652
  sleep 0.7; picture 52-source; drag 1100 1098 1100 1240
  click 720 55; sleep 1.5; click 1370 250; sleep 0.5; picture 53-menu; click 1650 725
  sleep 1.5; away; picture 54-options; click 1602 1054; sleep 3
  away; still 55-preview; click 760 610; away; sleep 1; still 56-preview-list
}
scene_dark() {
  seed explorer dark "$(one "$best")"; open_app; away; still 60-dark
  seed explorer dark "$(one "$trip")"; open_app; away; still 61-dark-trip
}

for s in windows split linux transfers sync dark; do scene "$s"; done
