# User guide

Everything the [README](../README.md) leaves out: every setting, how
spanned images are fitted, the right-click menu, keyboard shortcuts and
what to do when something looks wrong.

## The settings

Open them by right-clicking the desktop and choosing **Desktop and
Wallpaper…**, with **Wallpaper type** set to **Multi-monitor Slideshow**.
They're the same on every monitor: change them from any of them.

The basic settings are at the top. Tick **Advanced**, above the image
previews, to show the rest. Hidden settings still apply.

![The settings with Advanced ticked and a spanning folder selected: Desktop menu, Similar colors, the monitors' sizes and the spanned-image settings are shown, and the folder's wide images fill the thumbnail grid](images/settings-advanced.png)

| Setting | What it does |
|---|---|
| **Change every** | How long each image stays up. Pick a time from the list, or pick **Custom…** and type one, such as `45`, `1h 30m` or `2:15`. A number on its own means minutes. With **Never**, images change, and folders are read again, only when you pick **Next** in the right-click menu. |
| **Order** | **Random** shuffles all images, spanned and individual together. **A to Z**, **Z to A**, **Newest first** and **Oldest first** go by file name or date modified. On an individual turn, the monitors take the next images in line, from left to right. A new order starts with its first image. |
| **Positioning** | How an individual image fills its monitor. **Scaled and Cropped** (the default) covers the monitor and cuts off what doesn't fit. **Scaled** stretches the image to the monitor's shape. **Scaled, Keep Proportions** shows the whole image. **Centered** shows it at its own size, shrunk only if it's larger than the monitor. **Tiled** repeats it. |
| **Background** | For **Scaled, Keep Proportions** and **Centered**, which can leave space around the image: **Blur** fills it with a blurred copy of the image, **Solid color** with a color you pick. |
| **Monitors** | Shown when you have more than one monitor, arranged as in Display Configuration. Click a monitor to put it in the slideshow (highlighted) or take it out (plain). On **Apply**, the monitors you put in get this wallpaper and the ones you take out get Plasma's Image wallpaper. Spanned images cover the monitors that are in. The dialog's own monitor is drawn in bold and is always in; for another wallpaper there, change **Wallpaper type**. |
| Monitor sizes (advanced) | Under each monitor, its diagonal as the monitor reports it. Click it to correct a wrong one. See [A monitor shows the image at the wrong size](#a-monitor-shows-the-image-at-the-wrong-size). |
| **Desktop menu** (advanced) | Which entries the desktop's right-click menu shows. The button says how many are on, and its tooltip names them. |
| **Similar colors** (advanced) | For random order with several monitors: the individual images shown together are picked to look alike. The slider goes from **Off** through **Very weak** to **Very strong**. Stronger matches more closely, but look-alike turns also come one after another more often. Each image is still shown once per round. The eye button opens a preview on your own images (below). |
| **Match physical sizes** (advanced) | Scales spanned images per monitor so they're the same real size on monitors with different pixel densities, and lines stay straight across the bezel. On by default. |
| **Always center on the bezel** (advanced) | Off by default: an image made of one part per monitor splits on the bezel, and other panoramas are centered on all monitors together, which crops the least. On: every spanned image is centered on the bezel. See [How spanned images are fitted](#how-spanned-images-are-fitted). |

A spanned-image setting that makes no difference for your monitors, for
example **Match physical sizes** on identical monitors, is grayed out, and
the reason is shown below it.

The **Similar colors** preview shows a few turns of random images from
your individual folders, one row per turn, grouped by color the way the
slideshow groups them. Under each image are its most common color and its
average color. Its slider is the same setting as the one on the page.

![The Similar Colors Preview window: rows of two images each, every row in similar colors, with two color swatches under each image and a strength slider at the top](images/similar-colors.png)

With **Advanced** ticked, the installed version is shown next to the
checkbox. The refresh button after it asks the KDE Store for the latest
one. Install a newer one with **Get New Plugins…**.

### After a restart

When Plasma starts, the slideshow goes on where it was: each monitor shows
the image it had, for the rest of its time, and the order continues. Time
the computer was off counts, so with **Change every** at a day and a
computer started every morning, there's a new wallpaper every morning.
After a longer break it goes on by one turn, not by all that were missed.
With **Never** the images stay until you pick **Next**.

Images added or deleted meanwhile don't change that. In random order the
shuffle then starts over, after the images on show.

### The lock screen

In System Settings, open **Screen Locking**, configure its appearance and
set **Wallpaper type** to **Multi-monitor Slideshow**. The lock screen then
shows the desktop's slideshow: the same images, drawn the same way, and
they change at the same time. There's nothing to set up, so its page only
says that. A monitor that isn't in the desktop's slideshow shows another
monitor's image, and spanned images go across all of them.

If the desktop uses another wallpaper type, the lock screen runs a
slideshow of its own, with the settings and folders of its page. Until you
give it folders, it keeps the images the desktop had last. The login
screen can't follow the desktop: it runs as another user, who can't read
your files.

### Folders and images

The folder lists are on the left: **Individual folders** for ordinary
wallpapers, **Spanning folders** for wide images. Folders are read one
level deep, without subfolders. JPEG, PNG, WebP and BMP images are used.

- Untick a folder to leave it out of the slideshow without removing it.
- Click a folder to see its images on the right, in the chosen order
  (shuffled for **Random**).
- Double-click an image to open it.
- The folder button opens the folder in your file manager.

New and deleted images are picked up at the next change.

## How spanned images are fitted

A spanned image is placed over your monitors as they sit in Display
Configuration, then cut to what each monitor covers. With **Match physical
sizes** on, it's placed by the monitors' real sizes instead of their pixel
counts.

**Full-width images** are as wide as all of your monitors together. To
find them, the plugin cuts the image into one equal slice per monitor. If
every slice has its monitor's shape (within 3%), and slices the size of the
largest monitor cover them all, each slice goes to its own monitor. A
5120×1440 image on two 16:9 monitors becomes two 2560×1440 slices, for
example. They don't cover a monitor that sticks out above or below the
largest one.

**Panoramas** are all other images. A panorama is scaled, keeping its
shape, until it covers every monitor, and the overhang is cut evenly.
It's centered on your monitors as a whole, which cuts off the least.

The exception is a wallpaper made of one part per monitor, for monitors of
another shape. If cutting it into one slice per monitor gives slices of a
common monitor shape (16:9, 16:10, 4:3, 5:4, 3:2 or 21:9), its middle goes
on the bezel between the two middle monitors (on the middle monitor's
center, with an odd count) and on the middle of your largest monitor
vertically. Its parts then still meet on the bezel, and a little more is
cut off at the edges. Two 16:10 halves on two 16:9 monitors work this way,
and so does a 32:9 two-part wallpaper on a 16:10 laptop next to a 16:9
monitor.

**Always center on the bezel** does that for every panorama, which also
puts the middle of a continuous photo on the bezel. With identical
monitors side by side, both give the same result.

Some examples:

- **Two identical monitors:** a two-part wallpaper (5120×1440 for two
  1440p monitors, 3840×1080 for two 1080p ones) fits exactly. A wider image
  loses its left and right edges, a narrower one its top and bottom.
- **Monitors of different sizes:** with a full-width image, the largest
  monitor shows its slice in full. A smaller monitor next to it shows the
  part of its slice it physically covers. It loses a little of its outer
  edge and its top or bottom, never the edge at the join. Its vertical
  position in Display Configuration decides which: a monitor aligned to
  the top of the larger one shows the top of its slice.
- **Three or more monitors:** the same rules apply. A full-width image has
  to be as wide as that many monitors. A two-monitor wallpaper is too
  narrow for three, so it's shown as a panorama, with its join in the
  middle of the three. If the monitors differ in size, only the
  joins next to the largest monitor are sure to land on a bezel: two
  smaller monitors side by side are narrower than their two slices, so the
  join between those slices lands inside the outer one. On 24" + 24" + 27"
  1440p monitors, the join between the two left parts lands 320 px inside
  the leftmost monitor.
- **One monitor:** spanned images behave like individual ones.

To try your own monitors and images, open the
[interactive explanation](https://vasilkalchev.github.io/plasma-multi-monitor-slideshow/cropping.html).
[cropping.md](cropping.md) works through the math.

### Limitations

- Spanning expects the monitors side by side in one row. They can differ
  in height and vertical position, but stacked monitors aren't supported.
- With monitors of different shapes (a 16:9 next to a 16:10, or a
  landscape next to a portrait one), no image is full-width, because its
  slices would have to match every monitor. Every spanned image is then
  shown as a panorama.
- A gap between two monitors in Display Configuration is kept for
  panoramas. A full-width image ignores it, so the monitor past the gap
  shows an empty strip as wide as the gap.
- Nothing is hidden behind the bezels: the image goes on from one
  monitor's edge to the next one's. Horizontal lines stay straight, but a
  slanted line looks shifted where it crosses a bezel.

## The right-click menu

| Entry | What it does |
|---|---|
| **Open Image** | Opens the image on that monitor in your image viewer. |
| **Previous** | Goes back to what was shown before the last change, up to 50 changes. After **Next Individual**, only that monitor goes back. **Next** then goes on to new images, not forward through the ones you came back from. |
| **Next** | Goes to the next image in the sequence, spanned or individual, on every monitor. |
| **Next Individual** | On individual images, changes the image on that monitor only. On a spanned image, goes to the next turn of individual images on every monitor. |
| **Next Spanned** | Goes to the next spanned image. |

**Open Image** and **Next** are shown by default. To show the others, tick
**Advanced** and turn them on under **Desktop menu**. A grayed-out
"Wallpaper" label above them can be turned on there too.

## Keyboard shortcuts

`contents/next.sh`, in the plugin's folder, does what the Previous and Next entries do,
whether the menu shows them or not:

```sh
sh ~/.local/share/plasma/wallpapers/com.github.vasilkalchev.multimonitorslideshow/contents/next.sh              # Next
sh ~/.local/share/plasma/wallpapers/com.github.vasilkalchev.multimonitorslideshow/contents/next.sh previous     # Previous
sh ~/.local/share/plasma/wallpapers/com.github.vasilkalchev.multimonitorslideshow/contents/next.sh individual   # Next Individual, on the monitor with the mouse
sh ~/.local/share/plasma/wallpapers/com.github.vasilkalchev.multimonitorslideshow/contents/next.sh spanned      # Next Spanned
sh ~/.local/share/plasma/wallpapers/com.github.vasilkalchev.multimonitorslideshow/contents/next.sh color teal   # images in a color
```

`color` takes a color name (`teal`, `orange`) or a hex code (`3a6ea5`, or
`'#3a6ea5'` quoted for the shell). The plugin reads the colors of the next
64 individual images and 32 spanned ones, which takes a few seconds, and
shows what comes closest: a spanned image, or one individual image per
monitor. It stays up until the next change. It works with Similar colors
off too.

To put a command on a key:

1. Open System Settings → Keyboard → Shortcuts.
2. Click **Add New** → **Command or Script**.
3. Paste the command and pick a key.

## Troubleshooting

### A spanned image shows on one monitor only

The other monitors don't run the plugin. Open the settings and click them
under **Monitors** so they're highlighted, then click **Apply**. If that
fails, the page says so: then right-click the desktop on each monitor,
choose **Desktop and Wallpaper…** and set **Wallpaper type** there. The
folders and other settings carry over.

### A monitor shows the image at the wrong size

The plugin uses the physical size each monitor reports, and some report a
wrong one, TVs especially. In the settings, tick **Advanced**, click the
size under the monitor in **Monitors** and enter its real diagonal. A
corrected size is shown in italics, and the arrow next to it goes back to
the reported one.

![The size popup open under a monitor in the settings: a sentence about the monitor's reported diagonal and a field with the size in inches](images/monitor-size.png)

### Checking the alignment

Put [`utils/span-test-5120x1440.png`](../utils/span-test-5120x1440.png) in
a spanning folder of its own. On two 16:9 monitors it splits on the bezel:
its colored lines should run straight across, and the shapes marked
400 px should measure the same with a ruler on both monitors.

### The desktop is black, or the slideshow doesn't change

The plugin writes what it finds to the journal: how many images are in how
many folders, folders it can't find, images it can't load and the monitor
layout it works with. To read it, run:

```sh
journalctl --user -u plasma-plasmashell.service | grep "Multi-monitor Slideshow"
```

While there are no images, missing folders are looked for every 30
seconds, so a drive mounted after login is picked up. Otherwise they're
looked for at every change.

### The desktop stutters when the image changes

This happens when Plasma takes its accent color from the wallpaper: it
recolors the panels and every open app at each new image. The built-in
Slideshow does the same. To stop it, pick a fixed accent color in System
Settings → Colors & Themes → Colors, or change images less often.

### Monitors jump, or desktops swap monitors, when a TV turns on or off

This one isn't the plugin, but it moves the wallpaper too. KWin saves a
monitor layout for every combination of connected monitors, and a TV
(especially behind an AV receiver) can show up as several combinations
while it powers on or off. If those saved layouts disagree, the monitors
move each time. To make them agree:

1. Arrange your monitors.
2. Run [`utils/kwin-layout-keeper.py`](../utils/kwin-layout-keeper.py).
3. Turn the TV off and on.
4. Stop the script with Ctrl+C.

The script puts back the layout you had when you started it, so KWin saves
that layout for every combination.
