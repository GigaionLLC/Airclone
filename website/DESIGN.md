---
version: 3
name: Airclone, a working window
description: "The first screen is the product: a small file manager that works. The visitor drags a picture from one cloud to another before reading a word. The window stands in a drawn landscape whose sky is the blue of the logo; at night the same landscape has stars. Below it, large plain type and full-width landscapes at other hours of the day, each with one large picture of what a person does: places joined to the computer by blue ways, two folders to look into, phones in the mist, a backup at night. The download band is the logo itself, drawn so large that each of its five bars holds one system."

colors:            # light
  page: "#ffffff"
  ink: "#0b1c36"
  ink-2: "#43536b"
  link: "#0f55b8"
  sky-top: "#0f4aa6"
  sky-veil: "rgb(20 88 186 / .78)"
  deep-1: "#1c69c4"
  deep-2: "#0d459f"
  button-blue: "#0f5cc4"
  button-blue-over: "#0b4ca6"
  button-white: "#ffffff"
  on-button-white: "#0b3f8f"
  bar: "#ffffff"
  bar-trail: "#c5dcf2"
  bar-link: "#0b479b"
  foot: "#081e40"
  foot-ink: "#dbe7f7"
  morning-top: "#c8cef0"
  morning-ink: "#1b1a45"
  noon-top: "#1054b0"
  evening-top: "#4e2464"
  land-top: "#cfe6f5"      # sky over "All your places"
  mist-top: "#dcebe4"      # sky over the phones
  mist-ink: "#0d2f26"
  night-top: "#050a22"     # sky over the backup, the same in light and dark
  folder: ["#f7c24d", "#ffdd87", "#d9971f"]       # front low, front high, back
  folder-ink: "#3a2502"
  cloud-folder: ["#6ea6e2", "#a5cbf3", "#4a83c0"]
  cloud-folder-ink: "#07244a"
  logo-from: "#2a95ea"
  logo-to: "#0d459f"
  place-cloud: "#1c69c4"    # the clouds and the ways in "All your places"
  place-cloud-trail: "#86b6e8"
  d-soft: "#f1f6fc"         # inner pages: a download bar, code, quotes
  d-find: "#ffffff"         # the search field
  d-hit: "#ffe9a8"          # a word that was found
  d-yes: "#0b6b3a"          # the signs in the tables
  d-no: "#8a3b3b"
  d-note: "#8a5200"

colors-dark:       # by the visitor's system, never a switch on the page
  page: "#0a1122"
  ink: "#eef4fd"
  ink-2: "#a9b8cf"
  link: "#8cc2ff"
  sky-top: "#05091c"
  sky-veil: "rgb(16 28 78 / .5)"
  deep-1: "#123f86"
  deep-2: "#0a2459"
  bar: "#e9f1fb"
  bar-trail: "#a3bfdf"
  foot: "#050914"
  foot-ink: "#c5d3e8"
  morning-top: "#14143c"
  morning-ink: "#ffffff"
  noon-top: "#0b2450"
  evening-top: "#2a1240"
  land-top: "#0b1230"
  mist-top: "#0a1a1c"
  mist-ink: "#e6f3ee"
  folder: ["#a9782a", "#c59540", "#7d5514"]
  folder-ink: "#1a1000"
  cloud-folder: ["#2f5d92", "#4273ab", "#214a78"]
  cloud-folder-ink: "#ffffff"
  place-cloud: "#dbe5f6"
  place-cloud-trail: "rgb(201 214 238 / .7)"
  d-soft: "#121c33"
  d-find: "#16223d"
  d-hit: "#5a4510"
  d-yes: "#7bdca4"
  d-no: "#f0a3a3"
  d-note: "#f2c172"

typography:        # sizes at the usual setting of 16px; the style sheet has them in rem
  display:   { fontFamily: Rubik, fontSize: "clamp(40px, 5vw, 72px)", fontWeight: 600, lineHeight: 1.04, letterSpacing: "-0.022em" }
  heading:   { fontFamily: Rubik, fontSize: "clamp(32px, 4.2vw, 52px)", fontWeight: 600, lineHeight: 1.08, letterSpacing: "-0.022em" }
  subheading: { fontFamily: Rubik, fontSize: 30px, fontWeight: 600, lineHeight: 1.15, letterSpacing: "-0.015em" }
  lead:      { fontFamily: Rubik, fontSize: 19px, fontWeight: 400, lineHeight: 1.5 }
  body:      { fontFamily: Rubik, fontSize: 18px, fontWeight: 400, lineHeight: 1.6 }
  small:     { fontFamily: Rubik, fontSize: 16px, fontWeight: 400, lineHeight: 1.4 }
  note:      { fontFamily: Rubik, fontSize: 14px, fontWeight: 400, lineHeight: 1.4 }
  button:    { fontFamily: Rubik, fontSize: 17px, fontWeight: 500, lineHeight: 1.2 }
  window:    { fontFamily: Open Sans, fontSize: 13px, fontWeight: 400, lineHeight: 1.3 }

spacing: { xs: 8px, sm: 14px, md: 22px, lg: 40px, xl: 72px, section: 112px, section-wide: 128px }
rounded: { window-windows: 10px, window-macos: 14px, window-linux: 14px, photo: 8px, dialog: 26px, pill: 99px }
widths: { content: 1200px, window: 1200px, bars: 1290px }

shadows:
  window: "0 1px 2px rgb(4 18 46 / .35), 0 18px 40px -8px rgb(4 18 46 / .45), 0 60px 90px -30px rgb(4 18 46 / .55)"
  lifted: "0 2px 5px rgb(4 18 46 / .3), 0 20px 34px -8px rgb(4 18 46 / .5)"
  photo:  "0 24px 50px -16px rgb(11 28 54 / .4)"

motion:
  ease: "cubic-bezier(.2, .75, .25, 1)"
  press: 150ms
  settle: 450ms
  flight: 520ms
  copy: 1900ms
  draw: 1500ms            # the ways between the places, once
  runs: 900ms             # the five bars between the two folders

components:
  button-white:  { background: "{colors.button-white}", color: "{colors.on-button-white}", height: 48px, padding: "0 24px", rounded: "{rounded.pill}" }
  button-blue:   { background: "{colors.button-blue}", color: "#ffffff", height: 48px, padding: "0 24px", rounded: "{rounded.pill}" }
  button-ghost:  { background: transparent, color: "#ffffff", border: "1.5px rgb(255 255 255 / .7)", height: 44px, rounded: "{rounded.pill}" }
  style-switch:  { background: "rgb(3 14 38 / .62)", color: "#ffffff", selected: "{components.button-white}", height: 48px, rounded: "{rounded.pill}" }
  demo-window:   { width: "{widths.window}", height: 548px, shadow: "{shadows.window}", typography: "{typography.window}" }
  lifted-photo:  { width: 186px, rotate: -4deg, border: "3px #ffffff", shadow: "{shadows.lifted}" }
  style-panel:   { height: "clamp(640px, 48vw, 820px)", padding: 40px, picture: one third of a landscape }
  question:      { width: 440px, rounded: "{rounded.dialog}", padding: 24px }
  download-bar:  { background: "{colors.bar}", height: "64 / 409 of the drawing", rounded: "{rounded.pill}" }
  place-label:   { background: "#ffffff", color: "{colors.on-button-white}", height: 32px, on-cloud: 28px, rounded: "{rounded.pill}" }
  place-way:     { stroke: "{colors.place-cloud}", width: 10px, on-phone: 6px }
  big-folder:    { background: "{colors.folder}", color: "{colors.folder-ink}", rounded: "6px 22px 22px 22px", width: 412px }
  file-bar:      { background: "{colors.bar}", height: 46px, rounded: "{rounded.pill}" }
  phone:         { width: 290px, border: "9px #131a26", border-dark: "9px #46566f", rounded: 40px }
  backup-box:    { width: 430px, rounded: 16px, typography: Open Sans }
  main-file:     { background: "{colors.d-soft}", minHeight: 128px, rounded: 64px, padding: "20px 28px 20px 44px" }
  guide-text:    { width: 660px, chapters: 236px, contents: 208px }
  footer:        { background: "{colors.foot}", color: "{colors.foot-ink}", padding: "64px 0 56px" }
---

## Overview

Airclone is a file manager, and everybody already knows how to use one. So the page does not describe it, it hands one over. The first screen holds one thing: a window with two folders from two clouds, and a picture halfway between them, in the visitor's hand. Drop it and the transfer runs, the file arrives, and the sentence below says so. A switch turns the same window from Windows Style to macOS Style to Linux Style.

Everything around the window is quiet. One landscape, one headline, one button. Colour never comes from decoration: the hero is the sky of a demo photo at the blue of the logo, the other fields are the same kind of hills at other hours, and the download band is the logo's own gradient.

**What makes it Airclone's and nobody else's**
- **The window works.** It is HTML, not a film or a screenshot, and it follows the app: the line icons are the app's drawings, with its three line weights (1.4, 1.8 and 2.2 on a 24 grid), its folder colours, its words and its two-pane layout.
- **The landscapes are the app's own demo photos.** They come from the same picture generator that fills the demo folder. No stock photo, no real person or place.
- **The logo is a layout.** Its five bars and two trailing bars, in their exact proportions, carry the downloads. They are also the clouds in "All your places", the light behind the files in a folder, and the first file of every system on the downloads page. Moving bars mean: something is on its way.
- **Day and night are the same place.** Dark mode is not an inverted page, it is the same hills after sunset.

## Colors

### Where a colour comes from
There are four sources and no others: the logo gradient (`logo-from` to `logo-to`), the landscapes, the app's own folder colours, and ink on paper. If a new section needs a colour, take it from a landscape and give it the full width of the page. Never tint a small box.

### Fields, top to bottom
| Section | Light | Dark | Its picture |
|---|---|---|---|
| 1 First screen | Sky from `sky-top` to a peach horizon, blue hills | Stars, violet sky, an orange line, black hills | The working window |
| 2 All your places | `land-top` to a yellow sun, orange hills | Moon, stars, brown hills | A laptop in the middle; house, phone, bucket, tower and three clouds, each with one way to it |
| 3 Styles | Morning, noon, evening | The same three after dark | Three app pictures |
| 3b Any browser | `page` | `page` | A browser window on a home network, and the same folder on a phone in front of it |
| 4 Same name | `page` | `page` | Two large photos and the app's question |
| 5 Copy, sync or encrypt | `page` | `page` | Two large folders to look into |
| 6 Phone, tablet, TV | `mist-top`, green hills in mist | Dark green | Two phones, a drawn TV and tablet |
| 7 Backup | `night-top`, always night, because that is when it runs | The same | The app's backup box and the house |
| 8 Downloads | `deep-1` to `deep-2` at 160 degrees | Darker pair | The logo |
| 9 Questions | `page`, a strip of blue pines into the foot | The same | Only text |

Paper and landscapes take turns, so that no two neighbours look alike. No layout is used twice: heading in the middle over a stage (2), panels (3), heading and words side by side over one wide picture (3b), text left and picture right (4), a pair (5), picture left and text right (6), text on both sides of a box (7), the heading in the empty corner of the logo (8), a list (9).

### Contrast, measured
Minimum is 4.5 to 1 for text under 24px and 3 to 1 above. Numbers are WCAG 2 ratios.

| Pair of tokens | Light | Dark |
|---|---|---|
| ink on page | 17.0 | 17.0 |
| ink-2 on page | 7.8 | 9.4 |
| link on page | 7.0 | 10.1 |
| white on sky-top | 8.2 | 19.8 |
| white on deep-1 (the lightest place) | 5.4 | 10.1 |
| on-button-white on white | 9.9 | 9.9 |
| white on button-blue | 6.3 | 6.3 |
| bar-link on bar | 8.8 | 7.7 |
| bar-link on bar-trail | 6.2 | 4.6 |
| foot-ink on foot | 13.2 | 13.1 |

The lowest text of each section on the rendered page, at 320, 390, 768, 1000, 1440 and 1920px, with the real picture behind it:

| Section | Light | Dark | Which text |
|---|---|---|---|
| Navigation | 8.2 | 19.8 | links |
| First screen | 5.1 | 9.9 | the sentence |
| Places | 9.9 | 5.6 | labels; the sentence at 320px |
| Styles | 4.8 | 9.4 | "Try macOS Style" at 1920px |
| Same name | 6.3 | 6.5 | buttons of the question |
| Copy, sync or encrypt | 7.0 | 5.0 | link; the name of the blue folder |
| Phone and browser | 10.0 | 15.2 | the last paragraph |
| Backup | 6.3 | 6.2 | the time |
| Downloads | 5.7 | 4.6 | the sentence; the small bars |
| Questions | 7.0 | 9.4 | links |
| Title of an inner page | 5.0 | 9.9 | the sentence of the downloads page |
| Text of an inner page | 6.3 | 6.3 | a blue button |
| Page not found | 5.2 | 9.9 | "All downloads" |

Text on a landscape is checked on the rendered page, not on the token: the worst 3% of the pixels behind each line must pass. That is why a landscape under text always has a veil: `sky-veil` over the hero, the `*-top` colour over a panel. The logo's light blue `#2a95ea` gives white only 3.2 to 1, so it may be in the icon but never behind words.

### Inside the window
The window uses the app's own colours, not the page's. Each style has a light and a dark set (`--content`, `--side`, `--sel`, `--acc` and so on) at the top of its block in `style.css`. Do not harmonise them with the page. Three looks that differ is the point.

## Typography

Two families, both open (OFL), both on our own server, 84 KB together.

- **Rubik** is the voice of the page. Its corners are slightly rounded, as the ends of the logo's bars are, and it is wide enough to stand alone in a large sky.
- **Open Sans** is the voice of the app. It appears only inside the window and in the app's own boxes (the question, the backup). When you see Open Sans, you are looking at Airclone.

Rules:
- One headline of 40 to 72px, one line on a desktop, two on a phone. One weight, one colour. The sentence below it says what Airclone is, "a file manager", before it says what it can do.
- 600 for headings, 500 for names and for buttons, 400 for reading. Nothing lighter, nothing heavier.
- Text to read is 16px or more. 13 to 15px is for notes and for the window, which copies the real size of the app.
- No small capitals or labels above headings, no italics, no text in gradients.
- Lines of text end at about 65 characters (36em at most).
- Sizes and breakpoints are in `rem` and `em`, so the page follows a visitor who has set larger letters: at 200% a 1280px window takes the phone form, nothing is cut and nothing scrolls sideways, from 320 to 1920px. The window of the demo keeps its pixels, because it is a drawing of a program, and so do the names in the stage of places on a phone.

## Layout

- Content is 1200px wide, with at least 24px at the sides (20px on a phone). The window is as wide as the content. The logo, the headline, the text and the foot begin on the same line, on every page.
- First screen at 1440x900: navigation 76px, headline, two sentences with the button at its right, window of 548px, the row of controls. All of it fits; nothing important is below the fold.
- Every section has its own layout, see the table of sections. A section follows its picture, not a pattern.
- About 90 to 130px between subjects on paper, 72px on a phone. Fields of colour touch each other and the edges of the screen; they are never boxes with a margin.
- One subject per screen. If a section needs three equal cards, it needs a better picture instead.

## Elevation & Depth

Depth means "this is a thing you can hold". Four things have it:
1. the window, `shadows.window`: three shadows, near, middle and ground;
2. the picture in the hand, `shadows.lifted`, with a white edge and four degrees of tilt;
3. photos that lie on each other;
4. the app's own menus and question box.

Bars, buttons, panels and fields are flat. In dark, the window also gets a one pixel light edge, because a shadow on black is not seen.

## Shapes

- **Bars.** The one brand shape: a rectangle with fully round ends, from the logo. Buttons, the switch and the download bars are bars.
- **Windows** keep the corners of their style: 10, 14 and 14px.
- **Photos** have 8px in the page and square corners in the window, as in the app.
- **The logo** may be white on a field or in its icon. Its proportions are fixed: bars of 240, 424, 598, 574 and 328 by 64, every 86, with two of 108 behind it at 75% white. Draw it from the `#logo` symbol and never retype it.

## Components

### The demo window (`#demo`)
- **Two folders with the same name**, so that the app's own rule applies: they are called `Summer trip (Google Drive)` and `Summer trip (Dropbox)`.
- **On a phone** (up to 860px) the window is the app on a phone, and the copy button stands between the two folders, on the first screen at 390 by 844. Each style has its own form: Windows Style has a bar at the top with the folder, large pictures and five buttons below; macOS Style a large title and a list with sizes; Linux Style a rounded path, two columns and few buttons.
- **To copy:** drag with a mouse or pen; or choose a file and press the button under the window; or `Ctrl+C`, a click in the other folder or `Tab`, `Ctrl+V` (`Command` on a Mac), the same keys as in the app; or drop on a cloud in the side bar. Dragging between clouds always copies and never moves, as in the app.
- **While it copies:** the Transfers list opens with a bar and the size. It shows no speed, because an invented speed is a promise.
- **When it lands:** the file is sorted into its place, selected, and one sentence says so, with `Start over`.
- **When the name is taken:** the app's question appears with `Cancel`, `Skip these`, `Replace` and `Keep both`. `Keep both` has the focus and gives `name (2)`.
- **Honest:** "A demo with made-up files" stays under the window. File names are invented and belong to nobody.
- The bars and the side bar are a picture (`aria-hidden`), except where they take part. Whoever presses them reads "In this demo you can only copy. The real one does the rest." A click on one of the two clouds in the side bar goes to its folder, and a drop in the wrong place is answered too. No press stays without an answer.
- What is in the hand belongs to the window (`.win`), or it loses the colours of its style.
- The sentence below the window has room for its longest text, so that nothing moves when it changes.

### The style switch
Three radio buttons. CSS alone does the work (`:has(#st-m:checked)`), so it works without JavaScript. The links under the three pictures set the same switch and go up to the window.

### All your places (`#places`)
A drawn stage of 1440 by 893 (390 by 600 on a phone, with its own ways). Everything on it is an `svg` symbol: `p-` for places. The clouds are the logo's bars in the blue of the logo, because white ones are lost in a bright sky; the middle bar is white and carries the name. The names are places people know: Google Drive, OneDrive, Dropbox, Home server, Your phone, Your computer, Amazon S3, Office server. The laptop has a real app picture on its screen. Each place has one way and all ways lead to the laptop, because files do not pass through a server of ours; never draw a way from cloud to cloud, and never an Airclone cloud. A way is one calm line, about half as thick as a bar of a cloud. It has one bend at most, never crosses another, never runs behind a name, and ends just before the screen. At night the house and the tower have light in the windows. A drawing from a symbol only sees custom properties from outside (`--roof1`, `--wall1`), so night colours are set with these.

### Style panels
Three panels, edge to edge, no gaps. The line of the hills runs through all three, the light changes: the same place in three lights, as it is the same folder in three styles. Text on the sky, a real app picture that runs out of the panel at the right, trees below. The picture follows light and dark. On a tablet the panels lie on each other, with the text at the left and the picture at the right. A picture is never shown wider than half its file, so that it stays sharp.

One statement about the styles, the same here, on the downloads page and in the guide: they came with Airclone 1.2, the downloads have all three, and the versions from Apple's stores leave out macOS Style.

### The question (`#same-name`)
Two large photos and the app's question box. The app asks when a file is pasted or dropped, and the text says exactly that: Copy and Sync from the transfer box don't ask. Each button shows what would happen: both stay, the old one goes, or the new one does not come. Radio buttons and CSS, no JavaScript.

### Two folders (`#folders`)
A yellow folder "on your computer", a blue one "in your cloud", files as white bars, and the logo's five bars between them. Copy, Sync and Encrypt change what lies in the blue folder. Sync strikes through the file it would delete and says so in words and in red; Encrypt turns the names into other letters, the name of the folder too. The words about the choice stand directly under the switch, above the folders, so that on a phone the switch, the words and the change are on one screen; there the first folder is closed and shows only "4 files". The warning about Sync is part of the picture and may not be moved to a footnote. "was there, stays" is shown at every width. "Or use a cloud like a drive" stands below as text with a small drawing, because it has limits that must be read.

### Phones (`#devices`)
Two real pictures from Android in a plain dark frame without the marks of a maker, always whole: two on a desktop and a tablet in portrait, one between them and on a phone. In dark they are dimmed a little and their frame is lighter. The TV and the tablet are drawings, with folders and grey lines instead of words, so that nobody takes them for pictures of the app. They go when there are real ones. No picture of an iPhone, as long as there is none of the app on one. The limit of iPhone and iPad stands in the same paragraph as what Android can do.

### Backup (`#backup`)
The app's own box "Back up a folder", rebuilt in HTML with its words. Daily or hourly can be chosen; the button sends the bars into the house. At its left what a backup does, at its right the phone, and on which systems it works while Airclone is closed. All text is flush left. Behind the text the stars are blurred away (`backdrop-filter`).

### Questions (`#questions`)
Five questions that decide about a download, open, not folded: price, files, rclone, Google Drive in 2027, who makes it. The answer begins with "Yes", "No" or the fact. If there is a sixth question, take one out or put it in the guide.

### Page not found (`404.html`)
The same sky and an empty folder: "Your page, 0 items".

### Download bars
`left = (x - 75) / 738`, `width = w / 738`, `top = (y - 268) / 409` from the logo's 1024 grid. Widest bar: Windows. The two trailing bars hold what few people need. Each bar has a name, what it needs, other files as links, and one button at most. The button names the file type it gives. A store is never called free. The order in the page is Windows, Mac, iPhone and iPad, Android, Linux, Linux on ARM, home server: the order of the list on a phone, of the keyboard and of a screen reader. Never use `order` for it.

### Navigation, buttons, foot
Four links and a button; on a phone only the button stays, and the foot has all links. White buttons on fields, blue ones on white. The first button gives the file for the visitor's system at once: installer, `.dmg`, AppImage (x86_64 or ARM) or `.apk`. "Other systems" stands beside it. On an iPhone or iPad it says "Get it in the App Store" with "For a small fee". If the system is not known, or without JavaScript, it says "Download Airclone" and goes to the download band. The addresses stand only once, in the bars (`data-os`).

The header, the foot and the strip of pines above it stand once, in `index.html`; the build puts them into all other pages, `404.html` too. The header stands before `main` and has the colour of the top of the sky, so there is no edge between them.

## Inner pages

The guide, the downloads and the privacy page. `docs.css` lies on top of `style.css`, and its classes begin with `d-`. These pages are for reading and finding, so they have one landscape at the top, one at the foot, and paper between.

- **Strip.** The sky of the first screen, 200 to 280px high, with the title (34 to 52px) and, at the right, the one thing you came for: the search in the guide, the button for your system on the downloads page.
- **Text.** 660px wide, 18px, headings of 30 and 22px. Chapters at the left (236px), "On this page" at the right (208px); both stay while the text scrolls, and a short bar of the logo marks where you are. Under 1240px the contents go into a menu at the top, under 900px the chapters too.
- **Start of the guide.** A large search field, four groups of questions in the words of people who have them, then all chapters, in two columns from 1100px.
- **Search.** Works in the page, without a server. Words that were found have `d-hit` behind them. "Cloud" also finds "remote".
- **Tables.** Lines, no boxes. Up to six columns become blocks on a phone; the wide table of the platforms shows one column at a time there. The signs (check, triangle, clock, cross) differ in shape, not only in colour, and say their meaning to a screen reader.
- **What the app says** and quotes stand on `d-soft` in Open Sans. **Commands** stand on `foot` with a "Copy" button; a file name in a sentence has `d-soft` behind it.
- **Pictures** are at most 760px wide and open whole when pressed. Of an old picture only the part is shown that the text is about, and below it stands "This picture is from an older version."
- **Downloads.** The first file of each system stands in a wide bar with round ends: name and what it needs, what the file is, button with price and size. The other files hang below on the same three columns. Files that differ only in the processor share one row. Every file says how to start it if that is not a double click.
- **Printed,** a page is black on white, without menus, strips and pictures of landscapes; links to other sites show their address.

## Motion

Something moves only when a file moves, or would move.
- At the start, once: the picture comes out of its folder into the hand, 900ms.
- A copy: the picture flies to the other folder (520ms), the bar runs (1.9s), the file lands (500ms).
- A drop that misses goes back to its place (260ms).
- When the places come into view, the ways are drawn once (1.5s).
- A choice in "Copy, sync or encrypt": the five bars run once (0.9s). "Start backing up": the bars run to the house once (3.9s).
- Nothing loops, nothing follows the scroll, nothing fades in as you scroll.
- With `prefers-reduced-motion` there is no flight, no start, no drawn ways and no running bars; the bar still runs, for 0.7s, because it is information.

## Voice & Wording

- Say what a person does: "Open", "copy", "drag", "pick". One idea in a sentence.
- Words an ordinary person knows. "Cloud", not "remote"; "a file with that name is already there", not "conflict". Exceptions are the app's own buttons, which are quoted exactly.
- Every fact comes from the README, the guide or the privacy page. No number that is not there.
- Name limits where they matter, in the same place as the promise: the versions from Apple's stores leave out macOS Style; Airclone asks about a taken name when you paste or drop, not always; a password for encrypting can't be reset; a cloud as a drive needs a driver; an iPhone gives a copy about 30 seconds in the background.
- The downloads are free, the store versions cost a small fee. Never "free" beside the name of a store, except for the test version on TestFlight.
- "Windows Style", "macOS Style", "Linux Style", always with "Style". Say "like Windows Explorer", never "Explorer in Airclone". The foot says that we are not connected with those makers, nor with the companies whose clouds Airclone opens.
- No slogans, no superlatives, no exclamation marks, no quotes from users we do not have, no rows of other companies' logos.

## Pictures

- App pictures are real captures with the demo folder, in a light and a dark version, shown with `picture`. Never retouched, never tilted. Crop only at the right and at the bottom, so that the corner that tells the style stays.
- Landscapes come from the picture generator, with new colours if needed. Few colours, layers of hills, pines, no people, no text.
- The hours: `sky` (first screen), `places` (late afternoon, moon), `light-morning`, `light-noon`, `light-evening` (one landscape, three lights), `mist` (forest), `stars` (night), `shore` (pines with a clear sky, into the foot). Each has a day and a night version; `stars` is always night.
- WebP. Landscapes 2560px wide with a `-small` version of 900 to 1000px under 860px. App pictures are the left upper part of a capture of 1280px, shown at half its size on a tablet and a little more on a desktop, so they stay crisp on dense screens.
- The sun stands far right in `sky`. Where it would shine through the blue behind the headline (from 1520px, and on the page not found), the sky is drawn wider, so that the sun is outside.
- Measured: a phone needs 203 KB for the first view and 445 KB for the whole page (compressed, fonts included); a desktop 310 KB and 612 KB. An inner page needs 81 to 218 KB. Keep the first view on a phone under 250 KB. All below it is `loading="lazy"` with `width` and `height`.
- `assets/share.png` (1200 by 630) is the first screen without its buttons. Make it anew when the first screen changes.
- A picture that carries meaning has an `alt` that says what is on it. Landscapes are backgrounds.

## Accessibility

- Every action of the demo can be done with a mouse, a finger and the keyboard. Lists are `listbox` with one tab stop each; arrows, `Home` and `End` move; the row under the window says which keys work.
- Results are said in a `role="status"` line. The question is an `alertdialog`: focus goes in, stays in, `Esc` cancels, and focus goes back to the file.
- Focus is a 3px line: white on fields, blue on white, light blue in dark.
- Under 860px everything to press is at least 44px high; links inside a sentence are as high as their line. On a desktop the switch has 40px.
- The page has a header, one `main` with the only `h1` in it, and a foot. The first link on every page skips the header, in the guide the menus too.
- Without JavaScript the page is complete: the window is a finished picture, and the style switch, the question, the folders and the backup box still work.
- No page scrolls sideways from 320 to 2560px, and none with letters at 200%.

## Do's and Don'ts

### Do
- Let the window be the largest and brightest thing on the first screen.
- Give a colour the whole width or leave it out.
- Copy the app exactly in the window: words, order, icon weights. If the app changes, change the demo.
- Check text over a landscape on the rendered page, in both schemes, at 390, 768 and 1440.

### Don't
- Don't use a layout a second time on one page.
- Don't add a second picture, a badge or a counter to the first screen.
- Don't build rows of cards with icons.
- Don't put shadows on bars or buttons.
- Don't show speeds, user numbers, ratings or prices that nobody can check.
- Don't load anything from another server: no fonts, scripts, counters or embedded players.
- Don't stretch, outline, recolour or animate the logo.

## Responsive Behavior

| Width | What changes |
|---|---|
| over 1696px | The places show more sky, so that the hills stay below the text |
| over 1240px | As described; downloads as the drawn logo |
| over 1520px | The sky is wider, so that the sun does not stand behind the blue |
| 1081 to 1240px | The window loses its search box; the places start below their text; the downloads become a list of bars, Windows first |
| 861 to 1080px | The style panels are stacked, text left and picture right, 352px high; the photos of "Same name" below the text; one phone; the backup box first, below it the two texts, then the house with its bars running to the edge; the demo sentence below the switch |
| 621 to 860px | The window takes the phone form of its style, with the copy button in the middle; the places have a stage in portrait; the two folders stay side by side; two whole phones below the text; the navigation keeps only the button |
| up to 620px | Headline 41px in two lines, window 520px high, all text left, one folder above the other, one whole phone, bars with a button of full width |
| up to 360px | Smaller labels and tighter buttons |

On touch, a tap chooses a file and the button copies it. There is no dragging by finger, as in the app on a phone, so the page can always be scrolled.

## Iteration Guide

1. Begin with the window. Whatever is new must not take attention from it.
2. Change tokens in `:root` first, then the dark set below it, then measure the contrast on the page.
3. The guide, the downloads page and the privacy page have their own style sheet, `docs.css`, see "Inner pages".
4. For a new subject on the front page, ask "can the visitor do it here?" If yes, build that. If not, one large picture and one paragraph.
5. After any change: 1440 and 390, light and dark, keyboard only, script off, reduced motion, letters at 200%.

## Known Gaps

- The demo imitates the app by hand. It is close, not identical: the side bar is shorter, and the phone forms are drawn after the app, not taken from it.
- The pictures of the phones are light in dark mode too, because there are no dark ones yet. The TV and the tablet are drawings, and there is no picture of an iPhone. The browser pictures (`any-browser-*`) are the real app; the plain browser and phone around it are drawn.
- Three pictures in the guide are from an older version of the app, and say so. The repair is new pictures in `docs/screenshots`.
- The page is about ten screens long on a desktop and sixteen on a phone. The first button, the button in the navigation and "Other systems" lead to the downloads from the top.
- The address of the site is not decided. The canonical address and the address of the sharing picture come from the build (`site.json`), and are left out while it is empty.
- Contrast and layout were measured in Chrome only. Firefox, Safari, a television and a screen reader were not tried.
- Only English. Rubik and Open Sans are loaded for Latin; other scripts need their own files.
