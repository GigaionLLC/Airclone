# Copies the folder of the trip to the photo archive, in the other tab, and opens
# the list of transfers. One folder is one job, so its numbers fit together.
move 2500 1500
wait 1.5 40
type "Summer"                # selects the folder
key ctrl+c
key ctrl+Tab
wait 2 40
key ctrl+v
pause 6
shot copying now
click 1075 787               # "1 transfer", in the status bar
move 2500 1500
pause 1
shot list now
