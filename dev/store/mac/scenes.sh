# The pictures of the Mac App Store. Sourced by shots.sh. The Mac has a title
# bar more than the lab (TITLE in shots.sh).
trip="$(place 'Home server' 'Photos/Summer trip')"
photos="$(place 'Home server' 'Photos')"
best="$(place 'Photo archive' 'Best of summer')"
small="$(place 'Photo archive' 'Summer trip')"
server="$(place 'Home server' '')"
archive="$(place 'Photo archive' '')"
tabs() { local t="" n="$1" p; shift; for p in "$@"; do t+=",{\"a\":$p}"; done; echo "{\"current\":$n,\"tabs\":[${t#,}]}"; }

# The graphics of a virtual Mac spoil single letters now and then, and a photo can stay
# away at the first start. So each scene is taken several times: look, and use a clean one.
TAKES="${TAKES:-4}"
take() { # NAME, after seed
  open_app; away; still "$1"
}
scene_windows() {
  local i
  for i in $(seq "$TAKES"); do SCALE=1.0 seed explorer light "$(one "$best")"; take "10-windows-$i"; done
}
scene_split() { # 0.95: four photos beside each other in each half
  local i
  for i in $(seq "$TAKES"); do SCALE=0.95 seed explorer light "$(two "$trip" "$small")"; take "20-split-$i"; done
}
scene_mac() { # folders beside each other, a photo picked. Another size each time: with one size the same letters are spoilt again
  local s n=0
  spot() { cliclick "c:$(awk -v s="$s" -v x="$1" -v y="$2" -v l="$WIN_X" -v t="$WIN_Y" 'BEGIN { printf "%d,%d", l + x * s, t + 32 + y * s }')"; sleep 4; } # as at size 1.0, under the title bar
  for s in 1.0 1.03 1.06 1.09 1.12 1.02 1.05 1.08; do
    n=$((n + 1))
    SCALE=$s COLUMNS_VIEW=1 seed mac light "$(one "$server")"; pref mac_enter_hint_seen bool true; pref mac_preview bool true
    pref column_view_widths_v1 string '{"Home server:":{"byDepth":{"0":150,"1":170,"2":200}}}'
    open_app; away; sleep 5
    spot 275 128; spot 430 106; picture "30-mac-$n"; spot 620 437; away; still "31-mac-photo-$n"
  done
}
scene_linux() {
  local i
  for i in $(seq "$TAKES"); do GRID=160 seed linux light "$(one "$best")"; take "40-linux-$i"; done
}

# From the top of one cloud to the top of the other, so the line names both. The
# photos are in the tab beside them; their thumbnails come first, while it is fast.
scene_transfers() {
  films
  SCALE=1.0 seed explorer light "$(tabs 0 "$best" "$server" "$archive")"; open_app; away; still 50-before
  next_tab; sleep 2; keys t:music; cmd c; next_tab; sleep 1; cmd v; sleep 5; picture 51-music
  serve 4M; sleep 2
  next_tab; next_tab; sleep 2; keys t:films; picture 52-films; cmd c; next_tab; sleep 1; cmd v; sleep 1; next_tab; away
  local i; for i in 1 2 3 4 5 6 7 8 9; do sleep 4; picture "53-transfers-$i"; done
  quit; fresh_kit; serve
}
scene_sync() {
  local i
  for i in $(seq "$TAKES"); do
    seed explorer light "$(tabs 0 "$trip" "$small")"; take "60-before-$i"
    palette "Set as sync source"; picture "61-source-$i"; drag 1100 1098 1100 1240
    sleep 1; next_tab; sleep 3
    cmd k; sleep 2; cliclick "t:into here"; sleep 3; picture "61-into-$i"
    cliclick "c:$((WIN_X + 599)),$((WIN_Y + 223))"; sleep 3; away; picture "62-options-$i"; click 1602 1054; sleep 6
    away; still "63-preview-$i"; click 760 610; away; sleep 1; still "64-preview-list-$i"
  done
}
scene_dark() {
  local i
  for i in $(seq "$TAKES"); do SCALE=1.0 seed explorer dark "$(one "$best")"; take "70-dark-$i"; done
}

for s in windows split mac linux transfers sync dark; do scene "$s"; done
