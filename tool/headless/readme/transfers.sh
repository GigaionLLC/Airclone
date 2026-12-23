# Copies the folder of the trip to the photo archive, which is open in the other
# tab. The list of transfers opens by itself. One folder is one job, so its
# numbers fit together.
move 2500 1500               # outside the window, so that nothing is lit up
wait 1.5 40
type "Summer"                # selects the folder
key ctrl+c
key ctrl+Tab
wait 2 40
key ctrl+v
pause 7
shot list now
