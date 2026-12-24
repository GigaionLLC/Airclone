# The pictures of the Mac App Store. Sourced by shots.sh.
trip="$(place 'Home server' 'Photos/Summer trip')"
best="$(place 'Photo archive' 'Best of summer')"
small="$(place 'Photo archive' 'Summer trip')"

scene_windows() { seed explorer light "$(one "$trip")"; open_app; away; still 10-windows; }
scene_split() { seed explorer light "$(two "$trip" "$small")"; open_app; away; still 20-split; }
scene_linux() { seed linux light "$(one "$trip")"; open_app; away; still 30-linux; }
scene_dark() { seed explorer dark "$(one "$best")"; open_app; away; still 60-dark; }

for s in windows split linux dark; do scene "$s"; done
