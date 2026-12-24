DEMO FILES FOR THE STORE PICTURES
=================================
Two invented clouds, for pictures of the real app. Also on GitHub: branch
"store-demo-kit" (an orphan branch, no app code in it).

  cloud-a            "Home server"    Photos, Documents, Projects, Backups, Music
  cloud-b            "Photo archive"  Best of summer, Summer trip, Prints, Backups
  rclone.server.conf the clouds as real servers (sftp and webdav): the best choice
  rclone.local.conf  the clouds as folders (alias), where nothing can be served
  serve.sh           starts the two servers
  set-times.sh/.ps1  gives the files their dates of summer 2026 (from times.tsv)
  make_kit.py        makes cloud-a, cloud-b and times.tsv again
  PROVENANCE.md      the photos are CC0; where they come from

1. GET IT (a CI job)
  git clone --depth 1 --branch store-demo-kit https://github.com/GigaionLLC/Airclone.git kit

2. SET THE DATES. ALWAYS after a checkout or a copy, or all files are "just now".
  mac, linux, Git Bash:  bash kit/set-times.sh
  Windows:               powershell -ExecutionPolicy Bypass -File kit/set-times.ps1
  Copying: cp -a, robocopy /DCOPY:T, adb push -a, or run it again on the copy
  (bash set-times.sh FOLDER, the folder that has times.tsv, cloud-a and cloud-b).

3. MAKE THE CONFIG, never in the place of a real one
  a) Servers. HOST is what the APP calls the machine that runs serve.sh:
       same machine, iOS simulator: 127.0.0.1    Android emulator: 10.0.2.2
     sed "s|@HOST@|127.0.0.1|" kit/rclone.server.conf > MY/rclone.conf
     bash kit/serve.sh [path of rclone] &        ports 8022 and 8023
     "Home server" shows the free space of the disk that the kit is on, "Photo
     archive" shows none.
  b) Folders. Use forward slashes, on Windows too:
     sed "s|@KIT@|/full/path/kit|" kit/rclone.local.conf > MY/rclone.conf
     Then the app says "alias" as the kind of the cloud and shows the free space
     of the real disk: check that this looks right, or use a).

  Only "Home server" and "Photo archive" answer. "Google Drive", "Family
  OneDrive", "Dropbox", "Family photos" and "Choir recordings" are there to be
  seen in the list. Their sign-ins are made up: DO NOT OPEN them in a picture,
  they only show an error.

4. WHAT TO SHOW
  Main picture    Home server > Photos > Summer trip
                  22 items: 2 folders, 15 photos, 5 other files
  Two clouds      left:  Home server > Photos > Summer trip
                  right: Photo archive > Summer trip   (4 of the 15 photos)
  Gallery, grid   Photo archive > Best of summer       (21 photos, nothing else)
  One photo big   "Sunrise over the bay.jpg", "Pink flower.jpg" or
                  "Mountains at dusk.jpg". Not "Harbour at noon.jpg" or "Sailing
                  boats.jpg": the names on the boats are blurred, seen when big.
  A document      Photos > Summer trip > Cabin booking.pdf; Travel diary.docx
  Copy running    BWLIMIT=300k bash kit/serve.sh, then copy the photos of Summer
                  trip to Photo archive > Summer trip (7 MB, about 25 seconds)
  Compare, sync   Summer trip on both sides: 4 photos the same, the rest only on the left
  Backup          Home server > Documents  to  Photo archive > Backups

  Pictures that copy or delete change cloud-a and cloud-b: work on a copy of the
  kit, or get them back with git checkout and set-times.

5. MAKE IT AGAIN
  python make_kit.py FOLDER     FOLDER has the six CC0 photos, IMG_0100.jpg to
                                IMG_0105.jpg, in the order of PROVENANCE.md.
