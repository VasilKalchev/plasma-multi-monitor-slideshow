# How it works

Multi-monitor Slideshow is a Plasma wallpaper plugin: a folder of QML files that
Plasma loads, with no compiled code. This page explains how the pieces fit
together. [cropping.md](cropping.md) covers the placement math in detail.

## The files

| File | Role |
|---|---|
| `metadata.json` | The plugin's name, ID and version. |
| `contents/config/main.xml` | The settings and their defaults. |
| `contents/ui/main.qml` | The wallpaper on one screen: scanning folders, placing and showing images, the right-click menu. |
| `contents/ui/SpanState.qml` | State shared by every screen: the image lists, the timer and the current turn. |
| `contents/ui/qmldir` | Registers `SpanState` as a singleton, which is what makes it one object for every screen. |
| `contents/ui/StateFile.qml` | The file with the slideshow's place, for restarts and the lock screen. |
| `contents/ui/ImageLayer.qml` | One of the two crossfading image layers on a screen. |
| `contents/ui/desk.js` | The desk that spanned images are laid out on (see below), used by `main.qml` and `config.qml`. |
| `contents/ui/images.js` | Which files count as images and how the sorted orders compare them, used by the slideshow and by the settings page's thumbnail grid. |
| `contents/ui/FolderModel.qml` | The images of one folder, used by the scan, the thumbnail grid and the Similar Colors Preview. |
| `contents/ui/config.qml` | The settings page. |
| `contents/ui/FolderListSection.qml` | One folder list on the settings page. |
| `contents/ui/FolderImages.qml` | The thumbnail grid on the settings page. |
| `contents/ui/ColorPreview.qml` | The Similar Colors Preview window. |
| `contents/ui/OwnDesktop.qml` | Which desktop the settings page's dialog belongs to; loaded only in plasmashell. |
| `contents/ui/colors.js` | The color math of Similar colors and `next.sh color`, used by `SpanState.qml` and `ColorPreview.qml`. |
| `contents/next.sh` | Runs Next, Previous, Next Individual or Next Spanned from a command, or shows images in a color. |
| `utils/kwin-layout-keeper.py` | A separate helper for KWin's saved monitor layouts (see the [user guide](guide.md)). |
| `utils/deploy.sh` | Installs the plugin from a clone into Plasma's wallpaper folder and restarts the shell. |
| `utils/span-test-5120x1440.png`, `utils/make-span-test.sh` | A test image for checking spanned images on two 16:9 monitors, and the script that makes it. |
| `utils/package.sh`, `utils/make-preview.py` | Build the release archive and the preview image. |
| `utils/make-logo.py` | Draws the KDE Store logo. |
| `utils/measure.py` | Measures the memory and CPU the wallpaper takes, next to the built-in ones. |
| `utils/make-store-description.py` | Makes the KDE Store description, in BBCode, from the README. |
| `tests/` | The automatic tests (see [AGENTS.md](../AGENTS.md)). |

## One wallpaper per screen, one shared state

Plasma creates a separate wallpaper for every screen, and gives each one
its own settings. All of them run in the same QML engine, though, so a QML
singleton is one object that every screen sees. `SpanState` is that
singleton. It holds:

- the list of spanned images and the list of individual images;
- a timer, and `tickCount`, which goes up by one at every image change
  (an interval of 0 stops the timer, so only **Next** changes it);
- whose turn it is: a spanned image (and which one), or individual images.

When the timer fires, or someone clicks **Next**, `SpanState`
advances `tickCount` and picks the next turn. Every screen reacts at once
through ordinary property bindings. There is no clock math and no
messaging between screens, so they can't drift apart.

## The slideshow order

Spanned and individual images take turns in one sequence.

**Random:** both lists together form one lap, shuffled with a seeded random
generator. Each lap is reshuffled, and a new slideshow gets a new seed (one
that [goes on after a restart](#after-a-restart) keeps its own). When the lap lands on an individual image, every screen shows an
individual image, dealt like cards from one shuffled deck of the individual
list: one card per screen, in the order of the screens' connector names
(`DP-1`, `HDMI-A-1`, ...), and mirrored screens share theirs. Each image is
shown once per deck, on one of the screens, so two screens never show the
same image. When the deck runs out it is reshuffled, and the new deck's
first cards are never ones just shown (while there are enough images). A
screen that is added in the middle of a turn is dealt a card of its own.
The deck lives in `SpanState`, so every screen reads the same turn.

**Similar colors** (Random only, with more than one screen): the deck is
dealt in chunks of 2, 4, 6, 9 or 12 turns, by the slider's steps above Off (fewer
for a small folder). A bigger chunk gives closer matches, but also more
look-alike turns in a row. Before a chunk is dealt, its cards are grouped
by color: again and again, the card whose nearest cards are the nearest takes them as one turn, comparing the
dominant and average colors in CIE L\*a\*b\*. The turns keep the order
of their first card in the shuffle. The colors of the next chunk are read
while this one is dealt: one screen (the first by connector name) loads
each of its images at 16x16 into an `Image`, grabs it with
`grabToImage()`, draws the grab on a `Canvas` and reads its pixels, one
at a time, and the colors are forgotten once the chunk is grouped. An
image's colors are its average and its dominant color, the mean of the
largest group of pixels that look alike (`imageColors()` in `colors.js`). The math is
in `colors.js`, which the settings page's preview (`ColorPreview.qml`)
uses too. So the cost is a few tiny decodes per change and no
memory between them. Every card is still dealt once per deck. The first
turn after a start, or after the screens change, is dealt plainly while
the colors are read.

**Sorted** (A to Z, Z to A, newest first, oldest first): both lists are
sorted and merged into one lap of turns. A spanned image is one turn. An
individual turn takes the next images in line, one per screen, left to
right, so no screen repeats what its neighbour just showed. A new order,
other folders, or folders that come late start at the first image.

In every order the images of an individual turn are given out by connector
name when the turn begins (`turnSingles`). A screen that is added in the
middle of a turn gets the next one, and the others keep theirs, wherever
the new one stands. The next turn is left to right again.

## Finding the images

The folders are scanned when Plasma starts and again at every image
change, so added and deleted images are picked up at the next change
(with automatic changes off, at the next **Next**).
The scan ends just after the change, so the images that came up stay
while they exist, and the new lists count from the next change on
(`configure()` in `SpanState`). The turn on show keeps its place: in
Random order it takes the current slot of the new shuffle, in the sorted
orders the lap goes on after the last image shown. An individual image
that was deleted is replaced on its monitor alone. If the spanned image on
show was deleted, a sorted order goes on to the turn after its place.
Only one screen scans; the others read the result from `SpanState`. Each
folder gets its own `FolderModel` (Qt's folder listing, with ways around
two of its bugs), created for that one folder; they are all removed once
every folder has reported.
Folders are read one level deep, and unticked folders are skipped.

## Showing an image

Each screen has two image layers. A new image loads into the hidden
layer, and only when it has finished loading (and, for a spanned image,
its shape has been measured) does that layer fade in over the other one.
So a slow image never fades in a blank frame, a spanned image never
jumps into place after it appears, and changing images never flashes
black. The old image stays as it is underneath until the new one covers it,
and then its layer lets go of it. With no folders left in the settings the
last image fades out; it stays when the folders are only empty or missing,
as a drive can come back.

Individual images fill their screen the way the **Positioning**
setting says. By default they are scaled to cover it, with the overflow
cut evenly from both sides. A mode that can leave part of the screen free
(**Scaled, Keep Proportions** and **Centered**) gets a backdrop inside the
same layer, under the image: the background color, and for **Blur** a
quarter-size copy of the image, scaled to cover the screen and blurred.
An image is decoded at the size it covers in the monitor's own pixels
(the layer's size times the display scaling), never in full. **Centered**
and **Tiled** draw an image at its decoded size, so there it is decoded
for the scaled size, and a large one that is centered is decoded once more
to be sharp (`decodeAgain()` in `ImageLayer.qml`).
The layer fades in once the backdrop is decoded too. The blur effect is
only made while it is in use.

**Next** goes on to the next turn, spanned or individual, on every
monitor. **Next Individual** in a monitor's menu, on an individual turn,
changes only that monitor (and the ones mirroring it): `SpanState.nextOn()` gives it the
next card of the deck (Random) or the next image after the ones in line
for this turn (the other orders), in `screenNext`, which every screen
reads before its own picture and which is cleared when the turn changes.
The turns after it go on behind the image it took. A spanned turn is on
every monitor, so there, and with one monitor, it goes on to the next
individual turn. With **Similar colors**, the card is the one of the next
chunk whose colors (already read for that chunk) are nearest to the other
monitors' images, whose colors are kept while their chunk is dealt; the
card that moves up into the next chunk in its place has its colors read
too. The folders are scanned after it, as after every change.

**Next Spanned** goes on to the next spanned turn, past one that has the
image on show, which a new lap can begin with.

**Previous** can't walk the turns backwards: cards are dealt once, and
turns can be skipped. So before each change `SpanState` notes what is on
show (`_history`, the last 50): the spanned image, or each monitor's image
by connector name. Previous takes the last note off and shows it
(`_goBack()`), and `tickCount` stays where it is, so the next change is a
turn that hasn't been shown. If that turn has the very images Previous put
up, as it can in a small folder, it is skipped. A Next Individual is noted like any other
change, and going back over it changes one monitor. Images that were
deleted are left out: a monitor whose image is gone, or that wasn't there
then, takes the image of a monitor that has left, or keeps the one it has,
or gets another. The folders are scanned after Previous too, and if all
its images turn out to be gone it goes further back.

A spanned image has to line up across screens, so every screen works out
the same layout and then draws only its own part:

1. **The desk.** The screens that show the wallpaper (see
   [Which monitors show it](#which-monitors-show-it)) are laid out as
   they physically sit next to each other, measured in pixels of the
   largest screen. Mirrored screens
   (at the same position) are one place on the desk. A screen with
   bigger pixels takes more room on the desk than its pixel count suggests.
   The pixel sizes come from the sizes the monitors report, or from the
   user's corrections under **Monitors** (kept per make and model, or
   per connector for a monitor that reports neither, in `MonitorSizes`).
   Vertical alignment follows Display Configuration: a screen aligned to
   the top of the largest one stays aligned to its top.
2. **The image's box.** The image gets a box on the desk. The plugin first
   checks the image's shape (read from a small, fast decode of the image
   by one screen, which hands it to the others through `SpanState`, where
   it is kept for the next time). If cutting it into one slice per screen
   gives screen-shaped slices, and slices the size of the largest screen
   cover every screen, each slice becomes one unit the size of the
   largest screen, laid side by side so the largest screen's slice sits
   exactly on it. Otherwise the image is a panorama, scaled to cover a
   box: the rectangle around all screens, or a box centered on the middle
   join and on the middle of the largest screen, just large enough to
   reach every screen. The second is for an image whose slices have a
   common monitor shape, though not the screens' (made of one part per
   monitor for other monitors, `isMultiPart()` in `desk.js`), so its parts
   still meet on the bezel, and for every panorama with **Always center
   on the bezel**.
3. **Back to the screen.** Each screen converts the box from desk units to
   its own pixels and draws the image layer there. The parts outside the
   screen are clipped.

Each screen recomputes its layout shortly after any monitor is added,
removed, moved or resized.

## After a restart

`SpanState` saves its place each time what is on show changes, and at no
other time, in
`~/.local/state/com.github.vasilkalchev.multimonitorslideshow/state.conf`.
It's written and read with QtCore's `Settings`, which runs no process,
reads at once (so the old images are known before the first ones are
picked) and replaces the file in one step. It holds one line of JSON:

- what is on show, as Previous notes it: the spanned image, or each
  monitor's image by connector name;
- when its time began, by the clock. **Next** starts a new interval, so it
  sets this too;
- where the sequence is. In Random order that's the seed, the tick, the
  slots of the lap that are spanned images' and the cards left in the deck
  (as places in the list of individual images), with a hash of the image
  lists, as all of it only fits the same lists. In a sorted order it's
  the turn's first image and the last one shown in line, found again by
  name or date, so they fit other lists too.

The first scan that finds images uses it (`_resume()`, called by
`configure()`). The images come back for what is left of their time
(`_timeLeft`), a monitor that comes up later finds its own, and if the time
is over, or the images are gone, the slideshow goes on by one turn. The
screens load nothing until that is decided (`picking`). If the lists don't
fit, the images still come back, but Random starts a new shuffle after
them. Until then, and while there are no images, nothing is saved: a drive
that is mounted late doesn't lose the place. A file that can't be read
gives a new slideshow.

Only plasmashell writes the file (`Qt.application.name`).

## The lock screen

The lock screen (`kscreenlocker_greet`) is a process of its own, with its
own `SpanState`. While the desktop uses the plugin, it shows what the
state file says (`following`): the images, and the desktop's settings for
drawing them (`look` in the file and in `main.qml`). It has no lists,
scans nothing and runs no timer.

It hears of a change from a `FolderListModel` on the file's folder, which
reports it within a few ms of the desktop's write, without polling.
`_follow()` reads the file then, and does nothing if its text is the same.

The lock screen creates every monitor's wallpaper on the same monitor and
then moves it. Until its window shows, a wallpaper whose monitor name
another one has too loads nothing: decoding the wrong picture first left
the monitor black for longer.

The file also says whether the desktop still uses the plugin (`used`).
When the last wallpaper goes, `SpanState` lives on and marks the file from
`Qt.callLater()`. When Plasma quits the wallpapers go too, but the event
loop has ended by then, so the mark stays and the lock screen goes on
following a desktop that is only restarting. A wallpaper type changed
while Plasma isn't running goes unnoticed.

Without a file, with one that isn't in use, or if none of its images can be
loaded, the lock screen runs its own slideshow from its own settings. If
the file isn't in use but the lock screen has no folders, it keeps showing
what the file says, rather than nothing. The
settings page in Screen Locking reads the same mark, and shows one line
instead of the settings while they'd do nothing. It tells that it's that
page by a property only that dialog has (`shellConfigFile`).

## One set of settings

Plasma stores wallpaper settings per screen, and the settings dialog only
edits the screen it was opened on. To keep one set of settings, the
settings page stamps every edit with the time. Each screen offers its
settings to `SpanState` at startup, at every image change, and when
its stamp changes (Apply in its dialog); `SpanState` keeps the newest,
and screens with older settings copy them into their own at once.

The dialog gives the page the settings stored for its screen. On a screen
that is only now getting the wallpaper those are empty, or old, and
stamping an edit of them would replace everyone's. So the page asks the
shell for the newest settings of the screens that run the plugin, when it
opens and every 3 seconds, and takes them over (`takeSettings()` in
`config.qml`). A setting that was edited in the page since it opened, or
since the last Apply, stays as it is there. If the shell doesn't answer,
edits of settings without a stamp get a stamp older than any real one: the
other screens' settings win.

Applying other folders, another interval or another order also scans the
folders again. Images added to or deleted from them otherwise are noticed
at the next image change.

## Which monitors show it

The wallpaper type is per screen too, and only a screen that runs the
plugin takes part. Each screen's wallpaper adds its connector name to
`SpanState`, and `SpanState.screens` is the screens that did (all of
them until one has). The desk, the screen count for individual turns and
each screen's place in the row come from it, so a spanned image
stretches across the screens that show it, and a screen switched to
another wallpaper drops out within the geometry refresh's 1.5 seconds.

The settings page draws the connected monitors under **Monitors**, as
they are arranged; a click puts a monitor in or takes it out (in is
filled with the highlight color), and the dialog's own is drawn
strongest. In the desktop's dialog, the shell's answer every 3 seconds
also says which of the current activity's connected monitors
use the plugin, as `[desktop id, uses it, "x,y"]` for each. The page asks
through Plasma's scripting interface (`evaluateScript` over D-Bus, run
with `dbus-send`). Monitors are
matched to screens by position. The dialog's own desktop
(`Plasmoid.id`) is always in and can't be taken out: the dialog sets
the plugin there on Apply anyway. Clicks wait for Apply: Plasma calls the
page's `saveConfig()`, which sets the plugin on the monitors put in and
`org.kde.image` on the ones taken out that ran it, with
the same interface. A monitor switched over picks up the settings as
above. The page can't ask `SpanState` instead: the dialog runs in a QML
engine of its own, with its own copy of the singleton. Its notes and
the thumbnails' shape follow the clicks.

## The settings page

The page lists the individual and spanning folders on the left, and a
thumbnail grid of the selected folder on the right, in the chosen order.
For Random the grid is shuffled whenever the folder or its contents
change; it's not the slideshow's own sequence. Thumbnails come from
the plugin's own cache, or from the thumbnails your file manager already
made (the freedesktop cache in `~/.cache/thumbnails`). An image with
neither is decoded once at thumbnail size and saved as a small JPEG in
`~/.cache/com.github.vasilkalchev.multimonitorslideshow/thumbnails`. Thumbnails load two at
a time, visible ones first, top to bottom. Each time the page opens,
thumbnails that haven't been read for 60 days are deleted.

The handle between them is a line like the separators around it (the
style's is a wide bar, which made the two look apart); it takes the drag
6 px either side, and shows the resize cursor there. The
images' header is as tall as the folders', which have an add button.
The thumbnails fill the grid's width: its scroll bar goes over the last
column, and the pixels the cells' whole widths leave over are split
between the two sides.

Above them are the settings, the basic ones first: Change every, Order,
Positioning, Background and Monitors. The **Advanced** checkbox, above
the folders and images at the right, shows the advanced ones under them
(`ShowAdvancedSettings`, shared by the screens like every setting):
Desktop menu, Similar colors, the monitors' sizes and the spanned-image
settings. Hidden, they still apply. The
page picks a layout by its width: two columns (the slideshow on the
left, the monitors, Similar colors and the spanned images on the right,
the basic settings above the advanced ones), one column in which Change every and Order
share a row, and so do Positioning and Background, or a row per
setting. Each form sits in a cell as wide as its column, moved so the
labels of a column end in line. The column widths come from the widest
label and field of every form, the advanced ones included while they're
hidden: a hidden form keeps its width and only loses its height (and is
disabled, so Tab skips it), and the monitors' sizes keep their room. So
showing the advanced settings moves none of the basic ones, and the
layout doesn't depend on what is shown. In two columns each column's
advanced settings follow its own basic ones: the grid's rows are as tall
as the taller column, so the other column's cell rises into the hole
(`rise`). Settings that belong together (Change every and Order,
Positioning and Background) are 4 px apart, and the groups 12 px
(`groupSpacing`): `GroupGap` rows inside a form, `formSpacing` between
forms. The dialog's page scrolls when
it's taller than the dialog, and its scroll bar then takes some of the
page's width (showing the advanced settings can do that), so the
settings are laid out, and centered, in the width the page has with the
scroll bar (`layoutWidth`), whether it shows or not, less a margin on
each side (`sideMargin`). The checkbox's row ends at the same place, so
the checkbox doesn't move sideways when ticking it brings the scroll
bar.
`tests/settings-layout.py` checks the layouts (see AGENTS.md).

The page also lays out the desk (with `desk.js`, like the wallpaper) to
find the spanned-image settings that make no difference for the connected
monitors: **Match physical sizes** when all monitors have the same pixel
size, **Always center on the bezel** when the middle join is already the middle
of the monitors. Those are grayed out, with the reason below them.
**Monitors** shows each monitor's size on it, and clicking that saves a
correction as `<make> <model>=<inches>` in `MonitorSizes`
(`<connector>=<inches>` for a monitor that doesn't report its make and
model).

Above the image previews, small and faint, the page shows the `Version` of the installed
`metadata.json`, which the page reads with `cat` through the
executable engine (Qt's `XMLHttpRequest` doesn't read local files).
The refresh button next to it fetches the store's OCS API
(`api.kde-look.org/ocs/v1/content/data/2375225`), which Get New Plugins
reads too, and compares its `version`; nothing is fetched until it's
clicked. What it found goes before the version, so nothing else in the
row moves. A link to donate comes between the button and the checkbox. The button is drawn by the page, a 12 px icon:
the style's tool button is 32 px tall, with its icon above the middle,
and sat high next to the version's text.

## The accent color

Plasma can take the accent color from the wallpaper. The shell works
the color out itself: it grabs the wallpaper item and picks its dominant
color, but only when the wallpaper emits `accentColorChanged()`. The
built-in Image wallpaper emits it when a new image is in place, and so
does this one, when a layer has finished fading in (`layerFaded()`).
`accentColor` itself stays transparent, which tells the shell to grab.

## The right-click menu

The wallpaper adds its entries to the desktop's right-click menu: Open
Image, Previous, Next, Next Individual and Next Spanned, plus an optional
grayed-out "Wallpaper" label. A real submenu isn't available to QML
wallpaper plugins, so the label stands in as a heading. Each entry can be
hidden in the settings.

`contents/next.sh` runs Previous and the Next entries from outside. Plasma's
scripting can't trigger a wallpaper's menu entries, but it can change
its settings, and a running wallpaper hears about the change at once.
So the script asks the shell (`evaluateScript` over D-Bus) to write
`next`, `previous`, `individual` or `spanned` and the time to the `Command`
setting, for `individual` followed by the connector name KWin gives as
the active monitor (`activeOutputName` on `org.kde.KWin`), so that only
that monitor changes, as with its menu's Next Individual. It goes to one desktop that
runs the plugin, and that desktop's wallpaper runs the action. The slideshow is shared, so every monitor
follows. Nothing polls: the wallpaper only reacts to the change. The
stored value also arrives as a change when the wallpaper starts, and
System Settings' **Set for all screens** switch copies it to every
monitor, with the plugin's other settings. So a command counts only within
10 seconds of the time in it, and `SpanState` remembers the last one
carried out and ignores it when it comes again. `Command` is left out of
the shared settings, which would copy it to every screen and advance
once per screen.

`next.sh color <color>` writes `color`, the time and the color (a name
or a hex code; the script lets nothing else into the script it sends).
`SpanState.showColor()` lists the next 64 individual images (the deck's
next cards in Random order, the next ones in line in the sorted orders)
and the images of the next 32 spanned turns. The color reader reads them
the way it reads a chunk's colors for Similar colors, ahead of the
chunk's, and reuses the ones it already has. When all are in, they are
measured against the color (the same distance as Similar colors, with
the color standing in for both of an image's colors). The nearest
spanned image wins if it is at least as near as the farthest of the
individual images that would go on the monitors, the nearest one per
position: every monitor should be in that color. A spanned image is
shown by going to its turn, skipping the ones before it, as Next Spanned
does. Individual images are the next individual turn: in Random order
they leave the deck, so the deck doesn't show them again; in the sorted
orders they go into `screenNext` for that turn, before the turn
changes, so no monitor starts on the turn's own images, and the line
goes on as before.
