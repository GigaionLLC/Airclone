# The window of Quick Connect with an address filled in, over the start page. Found by
# name in the list of all commands, so no point has to be known.
move 2500 1500               # outside the window, so that nothing is lit up
wait 1.5 40
key ctrl+k
pause 2
type "Quick Connect"
key Return
pause 2
type "sftp://anna@files.example.com:2222"
key Tab
pause 2
shot window now    # the text cursor blinks, so it is never still
