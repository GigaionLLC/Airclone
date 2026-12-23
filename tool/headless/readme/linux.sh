# Sourced by the Linux Style scripts, which go to a folder by typing its path.
go() {
  key ctrl+l
  type "$1"
  key Return
  wait 2.5 40
}
move 2500 1500               # outside the window, so that nothing is lit up
