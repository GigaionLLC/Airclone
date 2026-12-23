# As copy-windows.sh, in one tab.
source /sample/linux.sh
go "Home server:Photos"
type "Summer"                # typing looks for it
wait 1
click 354 124                # the only result
key ctrl+c
shot selected
go "Photo archive:family-photos"
key ctrl+v
pause 6
click 100 787                # the row of jobs, at the bottom of the side bar
move 2500 1500
pause 1
shot list now
