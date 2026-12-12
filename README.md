# Multi-monitor Slideshow

![Two monitors showing one image spanned across both, and the same two monitors showing a different image each](docs/images/preview.png)

**Multi-monitor Slideshow** is a wallpaper plugin for KDE Plasma 6 that
puts spanning wallpapers and ordinary ones in one slideshow. Plasma's
built-in Slideshow shows one image per monitor and can't span. Windows
can do both. With this plugin, Plasma can too.

It uses two kinds of images:

- **Spanned images** stretch across all of your monitors at once, like
  the Span mode on Windows. Use them for panoramas and for "dual monitor"
  or "triple monitor" wallpapers.
- **Individual images** are ordinary wallpapers. Each monitor shows a
  different one, as in Plasma's built-in Slideshow.

The two kinds take turns, and every monitor changes at the same moment.

## Features

- **Any number of monitors, of any size.** Monitors can differ in
  resolution, size and height. A spanned image follows your arrangement in
  Display Configuration. Mirrored monitors count as one.
- **The same physical size on every monitor.** On a 24" 1080p monitor
  next to a 27" 1440p one, the plugin scales a spanned image per monitor,
  so straight lines continue across the bezel. If a monitor reports the
  wrong size, you can correct it.
- **Full-width wallpapers split on the bezel.** The plugin detects an image
  as wide as all of your monitors together (such as 32:9 on two 16:9
  monitors) and gives each monitor its own part. Any other image is shown
  as one panorama.
- **Positioning for individual images:** scaled and cropped, scaled,
  scaled keeping proportions, centered or tiled. Where the image leaves
  part of the monitor free, a blurred copy of it or a color of your choice
  fills the rest.
- **Order:** random, A to Z, Z to A, newest first or oldest first.
- **Similar colors.** In random order, the plugin can pick individual
  images that look alike for the monitors, so a dark forest doesn't end up
  next to a neon city. A slider sets how closely they match.
- **A settings page like the built-in Slideshow's,** with folder lists,
  tickboxes, a thumbnail grid of each folder and a tooltip on every
  setting.
- **Desktop right-click menu:** Open Image, Next, Next Individual and Next
  Spanned. You can hide each entry, and run the Next entries from a
  command or a keyboard shortcut.
- **One set of settings for all monitors.** Change them from any monitor.
- **Accent color from the wallpaper.** If you set System Settings → Colors
  & Themes → Colors → Accent color to **From current wallpaper**, the
  accent color follows the images.
- **Smooth crossfades.** New images in your folders join the slideshow at
  the next change.

## Installing

### From the KDE Store

1. Right-click the desktop and choose **Desktop and Wallpaper…**
2. Click **Get New Plugins…** and search for **Multi-monitor Slideshow**.
3. Click **Install**, then follow [Setting up the slideshow](#setting-up-the-slideshow).

The store page is
[store.kde.org/p/2375225](https://store.kde.org/p/2375225/).

### From a release archive

Download `multi-monitor-slideshow-<version>.tar.gz` from the
[releases page](https://github.com/VasilKalchev/plasma-multi-monitor-slideshow/releases),
then install it:

```sh
kpackagetool6 -t Plasma/Wallpaper -i multi-monitor-slideshow-<version>.tar.gz
```

To update from a newer archive, run the same command with `-u` instead of
`-i`.

### From source

```sh
git clone https://github.com/VasilKalchev/plasma-multi-monitor-slideshow.git
cd plasma-multi-monitor-slideshow
utils/deploy.sh
```

`utils/deploy.sh` copies the plugin to
`~/.local/share/plasma/wallpapers/com.github.vasilkalchev.multimonitorslideshow/`
and restarts Plasma. To update, run `git pull`, then `utils/deploy.sh`
again.

## Setting up the slideshow

1. Right-click the desktop and choose **Desktop and Wallpaper…**
2. Set **Wallpaper type** to **Multi-monitor Slideshow**.
3. Under **Monitors**, near the top of the settings, click each of your
   other monitors so that it's highlighted.

   Plasma keeps a wallpaper type per monitor, and the dialog sets it only
   for the monitor you right-clicked. When you click **Apply**, every
   highlighted monitor gets it too. To keep another wallpaper on a
   monitor, leave it plain: spanned images then stretch across the
   highlighted monitors only.
4. Add your folders:
   - **Individual folders** hold ordinary wallpapers, one per monitor.
   - **Spanning folders** hold wide images that go across all monitors.

   The plugin reads each folder one level deep, without subfolders, and
   uses JPEG, PNG, WebP and BMP images.
5. Choose how often the image changes and in which order.
6. Click **Apply**.

The settings are shared by all monitors, so you add folders and pick
options only once.

If a spanned image shows on only one monitor, the other monitors aren't
highlighted under **Monitors**. Repeat step 3.

## Choosing the settings

![The Desktop Folder Settings dialog with Multi-monitor Slideshow as the wallpaper type: Change every, Order and Context Menu, the spanned-image options, the individual and spanning folders on the left, and thumbnails of the selected individual folder on the right](docs/images/settings.png)

Click a folder to see its images. A spanning folder shows wide previews:

![The same dialog with the spanning folder selected: its wide images are shown three to a row](docs/images/settings-spanning.png)

| Setting | What it does |
|---|---|
| **Change every** | How long each image stays up. Pick a time from the list, or pick **Custom…** and type one, such as `45`, `1h 30m` or `2:15`. A number on its own means minutes. **Never** turns off automatic changes: the images then change only when you pick **Next** in the right-click menu. |
| **Order** | **Random** shuffles all images, spanned and individual together. **A to Z**, **Z to A**, **Newest first** and **Oldest first** go by file name or date modified. On an individual turn, the monitors show the next images in line, from left to right. |
| **Positioning** | How an individual image fills its monitor, as in the built-in Slideshow. **Scaled and Cropped** (the default) covers the monitor and cuts off what doesn't fit. **Scaled** stretches the image to the monitor's shape. **Scaled, Keep Proportions** shows the whole image. **Centered** shows it at its own size, shrunk only if it's larger than the monitor. **Tiled** repeats it. |
| **Background** | For **Scaled, Keep Proportions** and **Centered**: what fills the part of the monitor that the image leaves free. Choose a blurred copy of the image or a color. |
| **Monitors** | Shown when you have more than one monitor, arranged as in Display Configuration. Click a monitor to put it in the slideshow (highlighted) or take it out (plain). On **Apply**, the monitors you put in get this wallpaper type, and the ones you take out get Plasma's Image wallpaper. The dialog's own monitor is drawn in bold and is always in; to show another wallpaper there, change **Wallpaper type**. With the advanced settings shown, each monitor's reported size appears under it: click the size to correct it. |
| **Desktop menu** (advanced) | Which entries the desktop's right-click menu shows. The button shows how many are on, and its tooltip names them. |
| **Similar colors** (advanced) | For random order with several monitors: the individual images shown at the same time are picked to look alike. The slider goes from **Off** through **Very weak** to **Very strong**. Stronger settings match more closely, but look-alike images also come one after another more often. The eye button opens a preview: a few turns of your own images, one turn per row, with the two colors read from each image (the most common on the left, the average on the right). |
| **Match physical sizes** (advanced) | Scales spanned images per monitor so that they have the same real size on monitors with different pixel densities, and lines continue straight across the bezel. |
| **Always center on the bezel** (advanced) | Off by default: a wallpaper made of one part per monitor splits on the bezel, and other panoramas are centered on your monitors as a whole. When on, every spanned image is centered on the bezel. See [How spanned images are fitted](#how-spanned-images-are-fitted). |
| **Advanced** | The checkbox above the image previews. It shows the settings marked *advanced*, the monitors' sizes and the version. Hidden settings still apply. |

With the advanced settings shown, the installed version appears next to
the **Advanced** checkbox. The refresh button after it checks the KDE
Store for a newer one, which you install with **Get New Plugins…**.

**Order** and **Desktop menu** open these lists:

![The Order list open over the dialog: Random, A to Z, Z to A, Newest first, Oldest first](docs/images/order.png)

![The Context Menu list open over the dialog: tickboxes for the "Wallpaper" separator label, Open Image, Next, Next Individual and Next Spanned](docs/images/context-menu.png)

When a spanned-image setting makes no difference, for example because
your monitors are identical and lined up, it's grayed out, and the reason
appears below it.

To leave a folder out of the slideshow without removing it, untick it.
Click a folder to see its images on the right, in the chosen order
(shuffled for **Random**). Double-click an image to open it. The folder
button opens the folder in your file manager.

### How spanned images are fitted

The plugin places a spanned image over your monitors as they sit in
Display Configuration, then cuts it to what each monitor covers. With
**Match physical sizes** on, it places the image by the monitors' real
sizes instead of their pixel counts.

**Full-width images** are as wide as all of your monitors together. To
detect one, the plugin cuts the image into one equal slice per monitor.
If every slice has the shape of its monitor (within 3%), each slice goes
to its own monitor. For example, a 5120×1440 image on two 16:9 monitors
becomes two 2560×1440 slices.

**Panoramas** are all other images. The plugin scales a panorama, keeping
its shape, until it covers every monitor, and cuts the overhang evenly.
It centers the panorama on your monitors as a whole, which cuts off the
least.

One exception: a wallpaper made of one part per monitor, for monitors of
another shape. If cutting it into one slice per monitor gives slices of a
common monitor shape (16:9, 16:10, 4:3, 5:4, 3:2 or 21:9), the plugin
puts its middle on the bezel between the two middle monitors (or on the
middle monitor's center, with an odd count), and centers it vertically on
your largest monitor. Its parts then still meet on the bezel, at the cost
of more cut off at the edges. Examples are two 16:10 halves on two 16:9
monitors, or a 32:9 two-part wallpaper on a 16:10 laptop next to a 16:9
monitor.

**Always center on the bezel** does that for every panorama, which also
puts the middle of a continuous photo on the bezel. With identical
monitors side by side, both give the same result.

Some examples:

- **Two identical monitors:** a two-part wallpaper (5120×1440 for two
  1440p monitors, 3840×1080 for two 1080p ones) fits exactly. A wider
  image loses its left and right edges, a narrower one its top and bottom.
- **Monitors of different sizes:** with a full-width image, the largest
  monitor shows its slice in full. A smaller monitor next to it shows the
  part of its slice that it physically covers, losing a little of its
  outer edge and its top or bottom, never the edge at the join. Its
  vertical position in Display Configuration decides which: a monitor
  aligned to the top of the larger one shows the top of its slice.
- **Three or more monitors:** the same rules apply. A full-width image
  has to be as wide as that many monitors. A two-monitor wallpaper is too
  narrow for three, so it's shown as a panorama, with its join in the
  middle of the middle monitor. If the monitors differ in size, only the
  joins next to the largest monitor are sure to land on a bezel. Two
  smaller monitors side by side are narrower than their two slices, so
  the join between those slices lands inside the outer one. On 24" + 24"
  + 27" 1440p monitors, the join between the two left parts lands 240 px
  inside the leftmost monitor.
- **One monitor:** spanned images behave like individual ones.

To try your own monitors and images, open the
[interactive explanation](https://vasilkalchev.github.io/plasma-multi-monitor-slideshow/cropping.html).
[docs/cropping.md](docs/cropping.md) works through the math.

## Using the right-click menu

| Entry | What it does |
|---|---|
| **Open Image** | Opens the image on that monitor in your image viewer. |
| **Next** | Goes to the next image in the sequence, spanned or individual, on every monitor. |
| **Next Individual** | On individual images, changes the image on that monitor only. On a spanned image, goes to the next turn of individual images on every monitor. |
| **Next Spanned** | Goes to the next spanned image. |

**Open Image** and **Next** are shown by default. To show the others,
tick **Advanced** and turn them on under **Desktop menu**, together with
a grayed-out "Wallpaper" label above them.

## Changing images from a command or a shortcut

`contents/next.sh`, in the plugin's folder, does what the Next entries
do, whether the menu shows them or not:

```sh
sh ~/.local/share/plasma/wallpapers/com.github.vasilkalchev.multimonitorslideshow/contents/next.sh              # Next
sh ~/.local/share/plasma/wallpapers/com.github.vasilkalchev.multimonitorslideshow/contents/next.sh individual   # Next Individual, on the monitor with the mouse
sh ~/.local/share/plasma/wallpapers/com.github.vasilkalchev.multimonitorslideshow/contents/next.sh spanned      # Next Spanned
sh ~/.local/share/plasma/wallpapers/com.github.vasilkalchev.multimonitorslideshow/contents/next.sh color teal   # images in a color
```

`color` takes a color name (`teal`, `orange`) or a hex code (`3a6ea5`, or
`'#3a6ea5'` quoted for the shell). The plugin reads the colors of the
next 64 individual images and 32 spanned ones, which takes a few seconds,
and shows the closest match: a spanned image, or one individual image per
monitor. It stays up until the next change.

To put a command on a key:

1. Open System Settings → Keyboard → Shortcuts.
2. Click **Add New** → **Command or Script**.
3. Paste the command and pick a key.

## Limitations

- Spanning expects the monitors side by side in one row. They can differ
  in height and vertical position, but stacked monitors aren't supported.
- With monitors of different shapes (a 16:9 next to a 16:10, or a
  landscape next to a portrait one), no image is full-width, because its
  slices would have to match every monitor. Every spanned image is then
  shown as a panorama.
- A gap between two monitors in Display Configuration is kept for
  panoramas. A full-width image ignores it, so the monitor past the gap
  shows an empty strip as wide as the gap.
- Nothing is hidden behind the bezels: the image continues from one
  monitor's edge to the next one's. Horizontal lines stay straight, but a
  slanted line looks shifted where it crosses a bezel.
- Settings changed while the slideshow runs take effect at the next image
  change. **Next** applies them right away.

## Troubleshooting

**Monitors jump, or desktops swap monitors, when a TV turns on or off.**
KWin saves a monitor layout for every combination of connected monitors,
and a TV (especially behind an AV receiver) can show up as several
combinations while it powers on or off. If those saved layouts disagree,
the monitors move each time. To make them agree:

1. Arrange your monitors.
2. Run [`utils/kwin-layout-keeper.py`](utils/kwin-layout-keeper.py).
3. Turn the TV off and on.
4. Stop the script with Ctrl+C.

The script re-applies the layout you had when you started it, so KWin
saves that layout for every combination.

**A monitor shows the image at the wrong size.** The plugin uses the
physical size that each monitor reports, and some report a wrong one (TVs
especially). In the settings, tick **Advanced**, click the size under the
monitor in **Monitors** and enter its real diagonal. A corrected size is
shown in italics; the arrow next to it restores the reported one.

![The Monitor Sizes popup open over the dialog: each monitor by make, model and connector, with its diagonal in inches](docs/images/monitor-sizes.png)

**You want to check the alignment.** Put
[`utils/span-test-5120x1440.png`](utils/span-test-5120x1440.png) in a
spanning folder of its own. On two 16:9 monitors it splits on the bezel:
its colored lines continue straight across, and the shapes marked 400 px
measure the same with a ruler on both monitors.

**The desktop is black, or the slideshow doesn't change.** The plugin
writes what it finds to the journal: how many images are in how many
folders, folders it can't find, images it can't load, and the monitor
layout it uses. To read it, run:

```sh
journalctl --user -u plasma-plasmashell.service | grep "Multi-monitor Slideshow"
```

While there are no images, the plugin looks for missing folders every 30
seconds, so a drive mounted after login is picked up. Otherwise it looks
at every change.

## Uninstalling

```sh
kpackagetool6 -t Plasma/Wallpaper -r com.github.vasilkalchev.multimonitorslideshow
```

This also removes a copy installed from source with `utils/deploy.sh`.
The plugin's thumbnails stay in
`~/.cache/com.github.vasilkalchev.multimonitorslideshow/`; delete that
folder to remove them.

## More

- [Website](https://vasilkalchev.github.io/plasma-multi-monitor-slideshow/),
  with an interactive explanation of the cropping
- [How it works](docs/how-it-works.md): how the plugin is built
- [How cropping works](docs/cropping.md): the placement math, with a
  worked example
- [Changelog](CHANGELOG.md): what changed in each version
- [AGENTS.md](AGENTS.md): notes for working on the code

## Support

If the plugin is useful to you, you can
[sponsor me on GitHub](https://github.com/sponsors/VasilKalchev).

## License

MIT. See [LICENSE](LICENSE).
