# Explorer layout, 1400x900: copy between two remotes, answer a name conflict,
# rename and delete, each checked on disk.
#   run.sh 1400x900 --script tool/headless/scripts/files.sh
from="remotes/work/Documents"
to="remotes/backup/Documents"

shot this-pc
double 653 533               # Work
wait
double 316 185               # its Documents folder
shot work-documents
click 316 602                # Report 1.txt
click --shift 316 698        # Report 4.txt
shot four-selected
key ctrl+c

click 91 507                 # Backup, in the navigation pane
wait
double 316 185
shot backup-documents
sh "cp '$to/Report 2.txt' /tmp/older.txt"
key ctrl+v
shot conflict
click 852 520                # Keep both
expect-same "$from/Report 1.txt" "$to/Report 1.txt"
expect-same "$from/Report 2.txt" "$to/Report 2 (2).txt"
expect-same "$from/Report 3.txt" "$to/Report 3.txt"
expect-same "$from/Report 4.txt" "$to/Report 4.txt"
expect-same /tmp/older.txt "$to/Report 2.txt"
wait 2                       # the list follows the disk up to a second later
shot copied

click 316 185                # Report 1.txt
key F2
shot renaming
type "Renamed by the lab"
key Return
expect-file "$to/Renamed by the lab.txt"
expect-gone "$to/Report 1.txt"
shot renamed

key Delete
shot delete-question
click 843 494                # Delete
expect-gone "$to/Renamed by the lab.txt"
expect-same "$from/Report 3.txt" "$to/Report 3.txt"
expect-file "$from/Report 1.txt"
shot deleted
