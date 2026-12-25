# Marks the folder of the trip as the source, and opens the sync in the archive.
move 2500 1500               # outside the window, so that nothing is lit up
wait 1.5 40
key ctrl+k
pause 2
type "Set as sync source"
key Return
pause 2
key ctrl+Tab
wait 2 40
key ctrl+k
pause 2
type "into here"
key Return
pause 3
shot window now
