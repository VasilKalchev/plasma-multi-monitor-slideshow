# AGENTS.md

Notes for coding agents (and people) working on this repository.

## What this is

A KDE Plasma 6 wallpaper plugin (KPackage, `KPackageStructure:
Plasma/Wallpaper`, ID `com.github.vasilkalchev.multimonitorslideshow`) written in plain
QML. It runs one slideshow across all monitors: spanned images across
every monitor together, individual images one per monitor. Read
[docs/how-it-works.md](docs/how-it-works.md) for the architecture and
[docs/cropping.md](docs/cropping.md) for the span placement math before
changing either.

## Efficiency

A wallpaper runs all day inside plasmashell, so the plugin should use as
little CPU and memory as it can. These are goals to weigh, not hard rules:
a feature or simpler code can be worth a small cost, as long as the cost is
known and there is no cheaper way that does the job.

- Prefer reacting to a signal or a change over polling and repeating
  timers. Ideally nothing happens between two changes of image.
- Prefer doing work once for all monitors, in `SpanState`, and only when
  its result can have changed.
- Keep little in memory: load images at the size they are shown, and free
  models, images and connections when they are done.
- Avoid disk writes and new processes when nothing changed.
- A feature that isn't in use should cost next to nothing.
- Measure when a change could cost something, and before adding a cache or
  another optimization.

### What it costs

`utils/measure.py` measures plasmashell with the built-in Image and
Slideshow wallpapers and with this plugin, each in a nested Plasma of its
own (1226 JPEGs, two 2560x1440 monitors, Similar colors on). **Add a row
for every release**: run it two or three times (`--rev v1.2.2` measures
another version) and look into it if the plugin's lead over the built-in
Slideshow grows. Compare within one row; another Plasma or Qt moves all of
them.

| Version | Plasma, Qt | Image | Slideshow | This plugin | CPU per change: Slideshow, this plugin |
|---|---|---|---|---|---|
| 1.1.0 | 6.8.4, 6.12.1 | 149 MB | 154 MB | 188 MB | 139 ms, 165 ms |
| 1.2.2 | 6.8.4, 6.12.1 | 148 MB | 153 MB | 187 MB | 186 ms, 223 ms |
| 1.3.0 | 6.8.4, 6.12.1 | 151 MB | 156 MB | 190 MB | 146 ms, 192 ms |
| 1.3.1 | 6.8.4, 6.12.1 | 150 MB | 156 MB | 188 MB | 151 ms, 183 ms |

(Averages of two or three runs. Single runs differ by up to 5 MB, and the
CPU of the built-in Slideshow alone went from 120 to 202 ms. The pictures
have the monitors' shape, so this doesn't show what cropping or fitting
others costs: 1.2.1 and 1.2.2 decoded fitted ones twice.)

- **Memory** is plasmashell's `Private_Dirty`. Its whole size (400 MB on
  a desktop in use) is mostly the shell itself. Don't compare PSS: it
  jumps with what other programs share.
- The plugin takes about 35 MB more than the built-in Slideshow, and did
  in 1.1.0, before Similar colors and the saved state. With 10 images
  instead of 1226 and Similar colors off it was about 10 MB less (one
  run). Where the rest goes isn't known yet.
- **CPU on a desktop in use** (1300 pictures averaging 10 megapixels, two
  monitors, Scaled, Keep Proportions): about 670 ms for a change in 1.3.0,
  in all of plasmashell, from 390 to 1320 ms over 10 changes. It was about
  850 ms over 8 others while fitted pictures were decoded twice. Decoding
  the pictures on show takes about 70 ms each, reading a picture for
  Similar colors 43 ms (about two for each change; asking for 16x16 still
  reads most of the file), the plugin's own code under 3 ms, saving
  the state included (0.65 ms, 2.5 ms with 5000 images). The rest is the
  crossfade and Plasma, which also recolors itself if the accent color
  comes from the wallpaper. Pictures differ a lot, so compare versions with
  `utils/measure.py`, not on the desktop.

## Development setup

Plasma loads wallpaper plugins from
`~/.local/share/plasma/wallpapers/<id>/`. Keep the clone somewhere else
and install from it with `utils/deploy.sh`, which copies the files the
release archive holds (metadata.json, contents/, LICENSE, README.md) there
and restarts plasmashell. The desktop then only runs what was deployed,
not every half-made edit, and the installed plugin matches a release. The
script refuses to replace a folder that is a git checkout.

- **Apply a `.qml` edit**: `utils/deploy.sh`. QML is cached by file path
  for the life of the shell; switching the wallpaper type off and on only
  re-reads settings, not code. `utils/deploy.sh --no-restart` only copies,
  which is enough for `kcmshell6 kcm_wallpaper` (see below). Don't use
  `kquitapp6 plasmashell` plus a manual relaunch: it takes the shell out of
  systemd's control; the script uses
  `systemctl --user restart plasma-plasmashell.service`.
- **Don't install with `kpackagetool6 -i`/`-u` pointed at the clone.** It
  copies the whole folder, .git and docs included, and once wiped the
  folder it was pointed at instead of updating it. To test a release
  archive, build one with `utils/package.sh <dir>` and install it into a
  scratch root with `kpackagetool6 -t Plasma/Wallpaper -p <dir> -i <archive>`.
- **Logs**: `console.info()`/`console.warn()` and QML errors from the
  wallpaper reach `journalctl --user -u plasma-plasmashell.service`. The
  plugin's own lines start with "Multi-monitor Slideshow:" (the image
  counts, a folder that wasn't found, an image that can't be loaded, the
  monitor layout); the ones every screen would repeat go through
  `SpanState.log…()`, which writes them once, when they change.
  `console.log()` is debug level and filtered out; to see it, add a
  drop-in `~/.config/systemd/user/plasma-plasmashell.service.d/*.conf`
  with `[Service]` / `Environment=QT_LOGGING_RULES=qml.debug=true`, then
  `systemctl --user daemon-reload` and restart the shell.
- **Settings page**: it appears in two windows. System Settings →
  Wallpaper (`kcmshell6 kcm_wallpaper`) runs in its own process, loads
  `config.qml` fresh with no shell restart, and logs to the system journal
  (`journalctl _COMM=kcmshell6`); it is narrower. The desktop's
  right-click → Desktop and Wallpaper (Desktop Folder Settings) runs
  inside plasmashell, so it needs a deploy with the restart and logs with
  the shell; open it with `qdbus org.kde.plasmashell /PlasmaShell
  org.kde.PlasmaShell.evaluateScript 'desktops()[0].showConfigurationInterface()'`.
  Check layout changes with `tests/settings-layout.py` (see "Testing on
  the desktop"), then in the dialog. Plasma creates the page twice (a throwaway
  copy to find the `cfg_` properties, then the real one), so
  `Component.onCompleted` runs twice.
- `main.qml` can't run under the `qml` tool (it needs `WallpaperItem` and
  Plasma's imports). `tests/wallpaper.py` runs it offscreen with
  stand-ins for them; to see it in Plasma, deploy and restart the shell.
- **Screenshots of the settings** (in `docs/images/`: `settings.png`,
  the Desktop Folder Settings dialog with an individual folder selected;
  `settings-advanced.png`, the same with **Advanced** ticked and a
  spanning folder selected; `monitor-size.png`, a crop of it with a
  monitor's size popup open; `similar-colors.png`, the Similar Colors
  Preview window) are `grabToImage()` captures made from inside the
  page, so no other window can end up in them. Show folders of pictures
  that are fine to publish, picked by hand, not your whole wallpaper
  collection: the grids are shuffled, so any picture in the folder can
  end up in the shot. Name the folders `Wallpapers` and `Ultrawide` and
  link them from `~/Pictures` for the run.
  A popup is not part of the dialog's grab: grab it on its own
  (`popup.contentItem.parent`) and paste it on at its position in the
  window, which is that item's `mapToItem(topItem, 0, 0)`
  (`magick dialog.png popup.png -geometry +X+Y -composite out.png`).
  The preview window's content is its largest child of `contentItem`;
  its grab is transparent, so flatten it on the window's `color`.
  Copy the plugin files (with `utils/`) to a scratch folder and add a
  temporary `Timer` to that copy's `config.qml` that steps through the
  shots: it sets `root.Window.window` to 1180×840 and
  `cfg_SinglePaths`/`cfg_SpanPaths` to the folders, waits for the
  thumbnails (about 20 s), grabs the dialog's top item (walk `parent` up
  from `root` to the child of `win.contentItem`; the `contentItem`
  itself can't be grabbed), ticks `cfg_ShowAdvancedSettings` and selects
  the spanning folder (`selectedFolder`), grabs again, clicks the first
  monitor's size button (give the copy's `SizeButton` Repeater an id and
  call `itemAt(0).clicked()`) and grabs dialog and popup, then opens `colorPreview`
  and grabs it once its colors are read. Grabs are asynchronous: leave a
  few seconds between a grab and the next change. The folder list shows
  the real paths, so to keep your user name out of it, have the copy's
  `localPath()` in `FolderListSection.qml` show the home folder as
  `/home/user` (`.replace(/^\/home\/[^/]+/, "/home/user")`). The
  monitors' tiles follow the accent color, which may come from the
  wallpaper, while some widget styles (Kvantum themes) keep their own:
  if they clash, replace `Kirigami.Theme.highlightColor` in the copy's
  `config.qml` with a color that fits, and `Kirigami.Theme.linkColor`,
  which follows the accent color too. Resize the window a few seconds
  after the dialog opened: at once, Plasma undoes it. Before a release, set the coming
  version in the copy's `metadata.json`: the advanced settings show it.
  Resize the dialog back at the end, as Plasma remembers its size. Run the
  copy's `utils/deploy.sh`, open the dialog with the `qdbus …
  evaluateScript` line above, and when the files are written, run
  `utils/deploy.sh` from the repo: the restart closes the dialog without
  applying. Then make the store's copies (see Release) and remove the
  links.
- **Release**: add the version to `CHANGELOG.md` (short: what someone
  coming from the last release notices, not fixes to things that are new
  in this one), add its row to the table under "What it costs", bump
  `Version` in `metadata.json`, commit, tag
  `v<version>`, push the tag, and run
  `utils/package.sh <folder outside the clone>` for the archive.
  Attach it to a GitHub release (`gh release create v<version>
  <archive>`) and upload it on the KDE Store product's Files tab (archive the old
  file), with a changelog entry: the version as its title, Markdown as
  its text. The store's description is the README:
  `utils/make-store-description.py > description.bbcode` turns it into
  the store's BBCode (which joins single line breaks, so every block
  gets an empty line after it, but a list is a single line: Discover
  shows line breaks in it as gaps), leaving out the parts between
  `<!-- github-only -->` and `<!-- /github-only -->`. Keep tables, code
  blocks and links to anchors in those parts; the script stops if it
  finds one elsewhere, or a picture without a store copy. Paste its
  output into the product's description, after the tag is pushed: its
  pictures are linked at that tag, so they stay as they are when `main`
  changes.
  To fix a picture after the release, push the new one and link the
  pictures at its commit: `utils/make-store-description.py --pictures
  <commit>`.
  Get New Plugins… doesn't read the website but the OCS API
  (`https://api.kde-look.org/ocs/v1/content/data/2375225?format=json`),
  whose version, downloads, score and comments are a snapshot from the
  product's last change, so its window can show older numbers than the
  website. The store product (https://store.kde.org/p/2375225/) is in **Plasma 6 Extensions ›
  Plasma 6 Wallpaper Plugins**, the category Get New Plugins… reads. Its
  thumbnail (also the README's and the site's picture) is
  `docs/images/preview.png`, drawn by `utils/make-preview.py` (needs
  Inkscape and ImageMagick); the settings screenshots are its other gallery pictures. Its description doesn't scale pictures down to its 720 px column, and neither does Discover, whose column is about 650 px in a window 940 px wide, so every picture the README shows outside the github-only parts has a copy at most 640 px wide, with the same name, in `docs/images/store/` (`settings.png` scaled down, `settings-advanced.png` cropped to the settings: `magick settings-advanced.png -crop 696x212+300+116 +repage -bordercolor '#3e3e3f' -border 0x12 -resize 640x`, with the background's color; leave the same margin left and right): make them again when the screenshots change. Its
  logo is the preview with a larger name on a transparent background, drawn by `utils/make-logo.py` (needs cairosvg, pillow and numpy; uploaded to the store, not kept in the repo). The website is
  GitHub Pages, served from `docs/` on `main`.

## Gotchas

Before writing or changing QML, read
[.claude/qml-guidelines.md](.claude/qml-guidelines.md) too: layout,
Kirigami and checking lessons that aren't about this plugin.

- **Settings**: every setting the page edits must be in `main.xml`, have a
  `cfg_<Name>` and `cfg_<Name>Default` property in `config.qml`, and call
  `stamp()` when edited. Every key of `main.xml` is shared across screens
  (`sharedKeys` in `main.qml`, see "One set of settings" in
  how-it-works.md) except `ConfigStamp` and `Command`, written by
  `contents/next.sh`: shared, it would run once per screen. A new
  per-screen key has to be left out there too.
- **`org.kde.plasma.plasmoid` in the settings page**: only in
  `OwnDesktop.qml`, which is loaded in plasmashell alone. Older Plasma
  versions don't install it as a QML module; the program registers it, so
  `config.qml` importing it might not load outside the shell.
- **Translations domain**: every `i18nd()` (and `i18ndc()`, `i18ndp()`)
  passes `td`, a property on the root of each file that holds
  `"plasma_wallpaper_com.github.vasilkalchev.multimonitorslideshow"`. A
  new file that translates needs its own.
- **FolderListModel** is only used through `FolderModel.qml` for folders
  of images. It must get its `folder` at construction (an
  `Instantiator` with the folder as its model) and never be reassigned. A
  new model starts scanning its default folder at once; reassigning
  `folder` before that finishes delivers a `Ready` carrying the old
  folder's rows, and every later `Ready` is off by one. Empty and
  unreadable folders reach `Ready` with 0 rows, but a missing one (or a
  URL that isn't a local file) makes the model switch to the process's
  working directory when it is created: plasmashell's is the home
  folder. So every model keeps the folder it was asked for (`wanted`),
  and one whose `folder` differs from it is `missing`. It also decodes the
  path twice (Qt 6.12 still does), so `#`, `?` and `%41` in a folder's name
  gave another folder's images or none, with no `Ready` and a scan that
  never ended. Such a path goes in encoded twice, after the model has
  listed the root folder: `FolderModel.qml` says why. Four slashes
  (`file:////…`) look like a shorter way, but only work since Qt 6.11.
- **Scan claims** (`SpanState.claimScan()`): one screen scans per config
  and tick. A claim that hasn't finished within 30 s is taken over,
  because Plasma destroys and rebuilds wallpaper items when displays
  change, and the claiming item can vanish mid-scan. Taking over needs a
  later call, and calls come with ticks; while the lists are empty the
  slideshow Timer is stopped, so `SpanState._emptyRetry` ticks every 30 s
  instead (this also notices a drive with the folders mounted after
  login). A screen still scanning for the same settings doesn't restart
  its scan on a tick, so a slow folder can finish.
- **Saved state** (`state.conf`, "After a restart" in how-it-works.md):
  whatever changes what is on show has to end in
  `Qt.callLater(_save)`, and whatever restarts the timer goes through
  `_restartTimer()`, which also notes the time. A new property that
  decides which images come next has to be saved and restored
  (`_savedSequence()`, `_resumeSequence()`), and if the old files don't
  fit any more, `stateVersion` goes up. Don't save when a screen leaves:
  they all do when Plasma quits. The lock screen reads the same file, so
  a setting that changes how images are drawn goes into `_savedLook()`,
  and `main.qml` reads it from `look`, not `cfg`.
- **`Image.PreserveAspectFit` with both sides of `sourceSize` set** decodes
  a picture to cover that size, not to fit in it, unless the item's fill
  mode was Crop just before. So a decoded size larger than asked for says
  nothing about a photo turned by its EXIF data (`decodeAgain()`).
- **`StateFile.qml` is a `Settings`**, which saves every property it has:
  give it none.
- **The settings dialog has its own QML engine**, so `config.qml` sees
  a separate `SpanState` (a different `baseSeed`), not the wallpapers'
  one. What the page needs to know about the running wallpapers it asks
  the shell for over D-Bus (`evaluateScript` through `dbus-send` and the
  executable engine), as the **Monitors** ticks and the settings in use do.
- **The `cfg_` values Plasma gives the page aren't always the settings in
  use**: a monitor that is only now getting the wallpaper has none, or old
  ones. `takeSettings()` puts that right; anything that stamps before it
  has run, other than `stamp()`, erases every monitor's folders.
- **KDE's SpinBox** takes over and rewrites the text at every key typed,
  and an editable **ComboBox** completes it ("15" reads "15 s"). For typed
  values use a `TextField`, or keep track of what was typed as
  `intervalCombo` does.
- **`property var` arrays** don't reliably notify on in-place mutation
  (`.push()`, `.shift()`, index assignment). Always assign a new array
  (`.slice()` and modify the copy).
- **`Set` and `Map` are slow in QML**: they look through everything they
  hold at each `has()` and `add()`. For thousands of images use the keys of
  an object.
- **Names of files, folders and monitors** go through `Images.plainText()`
  before a label or tooltip shows them. Without it Kirigami's labels take
  `<b>` in a name for markup, and KDE's tooltips drop the `&` of `R&D`.
  Screen readers (`Accessible.name`) get the name as it is.
- **A list view given an equal array keeps its cells.** After a change
  that only the cells' bindings could see, set the model to `[]` first
  (`relisting` in `FolderImages.qml`).
- **`Qt.callLater`** merges repeated calls with the same function, so code
  that every screen must run passes a fresh closure
  (`function () { root.x(); }`).
- **A layer's `geom` is not a binding** (`ImageLayer.qml`). It is
  computed on image load, on probe results, at every tick, right away
  when `SpanFit`, `MatchPhysicalSize` or `MonitorSizes` change, and
  (debounced 1.5 s) when `screenLayout` changes. A new input to
  `computeGeomFor()` needs a matching refresh. The fill mode and backdrop
  of individual images are ordinary bindings on the layer.
- **`layer` inside `ImageLayer.qml` is the root's id**, which hides
  `Item.layer` in expressions; `layer.enabled: true` written as a
  property of an item still sets that item's own layer.
- **`MultiEffect` draws nothing with the software renderer**, which is
  what `QT_QPA_PLATFORM=offscreen` gives: test the blurred backdrop in a
  real window.
- **Layer handover**: only `pending` (the layer a new picture loads into)
  can become `front`, and only once it is Ready and, for a spanned
  picture, measured. A geometry change makes both layers decode again; if
  any Ready could take over, the faded-out layer's old picture came back.
  A layer that has faded out lets go of its picture.
- **Full-width layers use `Image.Stretch`**, not `PreserveAspectCrop`: the
  latter re-crops around the layer's own center, which drifts the seam off
  the bezel on every screen but the largest.
- **Every monitor holds the whole spanned picture**, at the size it has on
  the desk, and shows its part. `sourceClipRect` looks like the way to
  decode only that part (28 MB less on each of three 2560x1440 monitors),
  but the parts then only match if the picture has exactly the box's
  shape, is at least as large and isn't turned by its EXIF data. Qt keeps
  the picture's proportions and never scales up when it decodes, and the
  clip doesn't follow that, so other pictures moved at the seam. The probe
  doesn't know the picture's size in pixels, so it can't tell which are
  safe.
- **Probes** decode at `sourceSize: Qt.size(1024, 0)`, and the natural
  size is read from `implicitWidth`/`implicitHeight` (`sourceSize` reads
  back the requested size). Only the aspect ratio is used.
- **Screen identity** comes from the connector name (`Screen.name`), not
  the position, which changes during every display reconfiguration.
  Picking pictures by position swapped the wallpapers when a monitor was
  added: don't go back to it.
- **The desk math lives in `desk.js`** (`.pragma library`), shared by
  `main.qml` and `config.qml`: the settings page lays out the same desk to
  gray out the spanned-image settings that make no difference. It goes
  by the connected monitors only, not by the folders' contents: that
  would need the shape of every spanned picture. Change the
  placement there, not in a copy, and then the port of it in
  `docs/cropping.html`, which runs the same math in the browser.
- **Image colors** (Similar colors, `next.sh color`): the probe `Image`
  decodes the picture at 16x16, grabs itself with `grabToImage()`, and a
  `Canvas` draws the grab's `url` and reads the pixels with
  `getImageData()`; `Colors.imageColors()` makes the dominant and
  average colors of them. Both are drawn, clipped away in a box of no
  size: an item that isn't drawn grabs as nothing. Don't hand the
  `Image` item to `drawImage()`: the Canvas loads its file again, in
  full and later, and draws nothing meanwhile. Don't go back to
  Kirigami's `ImageColors`: it skips pixels with little color (chroma
  under 20), so a dark, gray or white picture has none and reads as the
  theme's background (`#202326` in Breeze Dark), and the others read as
  their most colorful parts. One probe at a time: several grabbing at
  once got each other's pictures. The math is in `colors.js`, shared by
  `SpanState.qml` and the settings page's `ColorPreview.qml`.
- **Monitor size corrections** (`MonitorSizes`) are keyed by
  `manufacturer + " " + model` (on KWin Wayland, e.g. `AOC 2369` or
  `Dell Inc. DELL G2724D`; `serialNumber` is empty), so they follow the
  monitor to another connector. A monitor that reports neither is keyed by
  its connector name (`monitorKey()` in `desk.js`). Qt reports an unknown size as 100 DPI,
  not as 0, so a monitor without an EDID size looks plausible, not missing.
- **A monitor turned to portrait** has a wrong `pixelDensity` on Wayland:
  KWin sends the panel's size unturned, and Qt (6.12) divides by it all the
  same. `reportedDensity()` in `desk.js` undoes that. If Qt starts to turn
  the size, the correction has to go: a nested KWin
  (see "Testing on the desktop") reports no sizes, so check it on a real
  monitor, whose size under **Monitors** mustn't change when it's turned.
- **Thumbnails** (`FolderImages.qml`): Qt decodes asynchronous images on
  one thread, newest request first, so the grid starts them itself, two at
  a time, visible cells first. Freedesktop thumbnail files are named by
  the MD5 of the file URI encoded as
  `encodeURI(decodeURIComponent(url))` with `?` → `%3F` and `#` → `%23`.
  QML can't write freedesktop thumbnails (they need PNG metadata) or make
  directories, so the plugin keeps its own cache and runs `mkdir -p` (and
  the 60-day prune) through the plasma5support "executable" engine. An
  `Image` given a file that doesn't exist logs "Cannot open", so both
  caches are listed first and only listed thumbnails are asked for. An
  `Image` showing a `grabToImage()` result must not get a `sourceSize`.
- **The settings' layout** (`settingsGrid` in `config.qml`): each form
  sits in a cell as wide as its column, and the column widths come from
  `leftLabels`, `leftFields`, `rightLabels` and `rightFields`, which count
  every form, the hidden advanced ones included: a hidden form keeps its
  width and only loses its height (`AdvancedCell`), and the monitors'
  sizes keep their room. That's what keeps the basic settings still
  when Advanced is ticked, and the choice
  between two columns, one column with shared rows and a row per setting
  from feeding back on itself. A new field goes into those sums; one
  whose width follows a setting counts at its widest (the background
  color button counts while Blur hides it), and each width counts
  rounded up, as layouts round them. The settings use `layoutWidth`, not
  the page's width, which shrinks when the dialog's scroll bar shows.
- **Physical sizes can't be checked in screenshots**, which count pixels.
  Use `utils/span-test-5120x1440.png` (two 16:9 halves with lines and
  400 px shapes on both sides of the seam, made by `make-span-test.sh`)
  and a ruler: a 400 px square should measure 400 / f px on a monitor
  with factor f, and the lines should continue straight across the bezel.

## Automatic tests

GitHub Actions (`.github/workflows/tests.yml`) runs all of these for
every push to `main` and every pull request. Run them before a commit:

- **Logic**: `node --test tests/*.test.js`, about a second, needs only
  Node. `placement.test.js` covers where spanned images go,
  `slideshow.test.js` which image each monitor shows (orders, the deck,
  Next, Similar colors, `next.sh color`, scans), `resume.test.js` what is
  saved and what comes back after a restart, `settings.test.js` the
  typed times and that `main.xml`, `config.qml` and the changelog agree,
  and `next-sh.test.js` the script. `plugin.js` loads the `.js` files and
  cuts the functions out of the QML files by name, so it relies on their
  layout: members of the root object are indented by four spaces and a
  function ends at the next `    }`. Bindings don't run there. A new
  property or function of `SpanState.qml` is picked up by itself, one of
  `main.qml` or `config.qml` has to be named.
- **Wallpaper**: `tests/wallpaper.py`, a few seconds per test
  (`tests/wallpaper.py <name>` runs one). It loads the real `main.qml`
  once per monitor in one engine, on the offscreen platform's screens,
  with the stand-ins for Plasma's modules in `tests/stubs`. Bindings,
  scans, loading and crossfading all run; the pictures are solid colors,
  so a grab says what a monitor shows. `Restarts` starts Plasma's desktop
  again, with the saved state in the test's folder; with another
  application name the same `main.qml` is the lock screen's. `d.js(code, i)` evaluates code
  inside monitor `i`'s `main.qml`, its ids included. Needs the same
  PySide6 as the settings layout; CI runs it on Fedora.
- **Settings page**: `tests/settings-page.py`, a few seconds per test. It
  loads `config.qml` as the dialog does, next to the real wallpapers of
  `wallpaper.py`, types and clicks in it, applies it, and checks what the
  monitors then use and show. A stand-in for `dbus-send` runs the page's
  scripts on stand-ins for Plasma's desktops. A new way to enter a value,
  and anything about whose settings win, gets a test here.
- **Settings layout**: `tests/settings-layout.py`, described below. It
  runs in full on Fedora (the newest Plasma) and with `--quick` on Debian
  stable (an older one, 6.3 in Debian 13).

What they don't cover, so check it on the desktop: how a crossfade and
the blur look (the software renderer draws no blur), reading colors from
real images, Plasma rebuilding the wallpapers when monitors come and go,
and what goes over D-Bus.

## Testing on the desktop

None of this needs clicking or a screenshot of the screen.

- **Instrumented copy.** Copy `metadata.json`, `LICENSE`, `README.md`,
  `contents/` and `utils/deploy.sh` to a scratch folder, add the test
  code there, and run that copy's `deploy.sh`. The repo stays clean. At
  the end run the repo's `deploy.sh`.
- **Trigger hook** (in the copy's `main.qml`): a `FolderListModel` on a
  scratch control folder, `nameFilters: ["*"]`, that handles each new
  file name once in `onCountChanged`. `touch ctl/101-nextspan` can then
  call `nextSpannedAction.trigger()` (`PlasmaCore.Action` has
  `trigger()`), and a `grab` file `root.grabToImage()`, saving one PNG
  per screen. Gate the actions on one screen (`myScreenName === "DP-2"`),
  or every screen runs them. Create the control folder first: a missing
  one is listed as the home folder. Files left in it run again after a
  shell restart.
- **Trace lines**: `console.info("MMS-TEST …")` in
  `SpanState.configure()`, the timers, `report()`, `loadSource()` and on
  `Image.Loading` in `ImageLayer.qml`; read them with `journalctl --user
  -u plasma-plasmashell.service --since … -o short-precise`.
- **Test settings**: with `qdbus org.kde.plasmashell /PlasmaShell
  org.kde.PlasmaShell.evaluateScript`, on every desktop in `desktops()`
  that uses the plugin, set `currentConfigGroup = ["Wallpaper",
  "<plugin id>", "General"]` and `writeConfig()` `SinglePaths`,
  `SpanPaths` (arrays), `SlideInterval` and a new `ConfigStamp`, then
  restart the shell. Restore the saved values the same way, with the
  original stamp, and restart. Copy
  `~/.config/plasma-org.kde.plasma.desktop-appletsrc` first, and tell the
  user before swapping their settings.
- **Test pictures**: a few solid-color PNGs made with `magick` as
  individual images and `utils/span-test-5120x1440.png` as the only
  spanned one. One spanned image among several individual ones stresses
  Next Spanned.
- **A Plasma of its own**, for what `tests/wallpaper.py` can't show and the
  running desktop shouldn't be used for (the settings dialog, monitors that
  come and go, display scaling, the GPU's rendering): `dbus-run-session
  kwin_wayland --virtual --output-count 2 --width 1800 --height 1014
  --no-lockscreen --exit-with-session <script>`, where the script runs
  `dbus-update-activation-environment WAYLAND_DISPLAY`, starts `plasmashell
  --no-respawn` and drives it with `evaluateScript`, `contents/next.sh` and
  the trigger hook. **Point `XDG_CONFIG_HOME`, `XDG_CACHE_HOME` and
  `XDG_DATA_HOME` at a scratch folder first**: without that KWin writes its
  virtual monitors into your own `kwinoutputconfig.json`. The plugin goes
  into that data folder. `kscreen-doctor` sets the scale and turns a
  monitor off there. Test code in `config.qml` that sets `cfg_` values and
  clicks OK does no harm there. `QT_FORCE_STDERR_LOGGING=1` keeps its log
  out of your journal. Stop what it leaves running (D-Bus starts portals).
- **Keys and clicks in the real settings dialog**: in a Plasma of its own,
  put a copy of `/usr/share/plasma/shells/org.kde.plasma.desktop` into the
  scratch data folder and add a `TestEvent` (`import QtTest`) with a timer
  to its `ConfigurationContainmentAppearance.qml`. `keyClick()` and
  `mouseClick()` go through the window as real ones do. Log
  `Window.window.activeFocusItem` and its `visualFocus`, and look at a
  grab: an item can have the keyboard without showing it. Kirigami's and
  Qt's controls show it only if the focus reason is Tab, Backtab or a
  shortcut. Return on an image opens a real viewer there: stop it after.
- **The lock screen's settings page** shows one line and no settings while
  the desktop uses the plugin, so there is nothing to try by hand then.
- **Seam check**: grab every screen on the seam-test picture before and
  after a change and compare the grabs with `magick compare -metric AE`.
  They should be identical.
- **Settings layout**: `tests/settings-layout.py` lays the settings page
  out offscreen, as the Desktop Folder Settings dialog shows it, for five
  monitor setups, nine dialog sizes, every width from 700 to 1400 px,
  several sets of settings (the longest texts, no spanning folder, no
  folders, long paths) and the advanced settings hidden and shown: about
  1300 layouts in 4 minutes (`--quick`: 60 in 15 seconds). It checks that
  nothing sticks out of the page or overlaps, the settings keep their
  margin from the sides, no control is narrower than its content, the
  labels of a column end in line, hidden advanced settings can't be seen
  or reached with Tab, ticking Advanced moves none of the basic settings
  and the checkbox only down, groups of settings are evenly spaced (a
  new setting goes into `GROUPS`) and no column has a hole, texts that follow a control (Similar
  colors, Desktop menu, the update check) move nothing else, the folders'
  and images' headers are the same height with a line between them, the
  thumbnails fill their width, the layout settles, and QML prints no
  warnings. It needs PySide6 built for the
  system's Qt (`python3-pyside6` on Fedora; pip's has its own Qt, which
  can't load Plasma's modules). The checks can't tell whether a layout
  looks good: look at the pictures it saves, and the contact sheets
  (`sheet-<setup>.png`). The page sits in a Kirigami ScrollablePage, as
  in the dialog, so it scrolls and loses the scroll bar's width as it
  does there; the scroll area's size for a dialog size, and the height of
  Plasma's rows above the page, are `DIALOG_FRAME` and `PLASMA_ROWS`, as
  measured in Plasma 6.8. Settings can be set freely there: nothing is
  saved.
- **Lock screen**: `/usr/libexec/kscreenlocker_greet --testing` (on some
  systems in `/usr/lib`) is the real one, without locking. Run it in a
  Plasma of its own (above), next to a `plasmashell` there, with
  `XDG_STATE_HOME` in the scratch folder too and in
  `kscreenlockerrc` `[Greeter]` / `WallpaperPlugin=<id>`. Its lines go to
  stderr with `QT_FORCE_STDERR_LOGGING=1`. A real lock needs the user.
- **Settings page**: `timeout 10 kcmshell6 kcm_wallpaper 2>err.log` loads
  the installed `config.qml` in its own process; its messages are on
  stderr. A missing folder is listed as that process's working
  directory, not the home folder.
- **A layer on its own**: `ImageLayer.qml` only needs QtQuick, so a
  small `Window` that holds one, sets `geom`, `source` and the fill
  properties and saves `grabToImage()` results can be run with PySide6
  (`QQmlApplicationEngine`; there is no `qml` tool here).
- **Scripts**: `utils/package.sh`, `kwin-layout-keeper.py --dry-run`,
  and `make-logo.py <out.png>` in a venv with cairosvg, pillow and numpy.

Mistakes made while testing, to avoid:

- **Don't put test code in `config.qml` that changes `cfg_` values.** If
  the user opens Desktop Folder Settings while such a copy is installed,
  the dialog shows the changed values, and an Apply saves them over the
  user's settings. Keep page tests read-only.
- **A QML value type stored in a JS object is a reference** to the
  property it was read from (`cache[k] = layer.probeSize` read 0x0 once
  the layer moved on). Store a copy (`Qt.size(w, h)`).
- **`Screen.devicePixelRatio` is rounded up on Wayland** (2 at 150%);
  `Window.window.devicePixelRatio` (Qt 6.11) is the real one.
- **Two properties that one binding reads**: set them in the order that
  doesn't produce a wrong value in between (`currentSpanImage`, then
  `isSpanTurn`).
