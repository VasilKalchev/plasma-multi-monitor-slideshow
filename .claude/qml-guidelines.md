# Working with QML: guidelines

General lessons from building this plugin's QML (settings page, preview
window, wallpaper). The plugin-specific gotchas (FolderListModel, scan
claims, layers, image colors) are in [AGENTS.md](../AGENTS.md); this file
is about QML and Kirigami in general.

## Layout

- **Text that changes must not change a layout's size.** A label whose
  text follows a slider, combo or counter changes its implicit width, and
  everything sized or centered from implicit widths moves with it (the
  whole settings page jiggled when the Similar colors name went from
  "Weak" to "Very strong"). Give it a fixed width: the widest of its
  possible texts, measured with `FontMetrics.advanceWidth()` in the
  label's font, not a guessed `gridUnit * n` (translations differ).
- **Check what a layout is sized from before adding to it.** If a parent
  binds `Layout.preferredWidth` to a child's `implicitWidth`, or picks
  one or two columns from it, every row inside feeds that number.
- **A wrapping label's implicit width is its unwrapped width.** In a
  layout, give it `Layout.fillWidth: true` and a `Layout.preferredWidth`
  you choose, or it widens the window to one long line.
- **Fixed gaps come from fixed widths.** A control placed after a label
  with a padded width sits far from what it belongs to. Put related
  controls next to each other, and pad only where the padding hides a
  width change.
- **Vertical centering in a `RowLayout` centers the items' boxes, not
  their visuals.** A `Slider` with tick marks has its track above its
  center; an icon button and a label are centered on the whole slider.
  Check the alignment in a zoomed grab, not by reading the code.
- **Size a window from its content**: bind `width`/`height` to computed
  sizes (rows times row height, plus header and footer), cap the height
  at a share of the smaller of `screen.height` and
  `screen.desktopAvailableHeight` (the latter is that of all screens
  together, not of this one), and let a `ScrollView` take the rest. Leave
  room for its scroll bar in the width when the height is capped. Resizing by hand breaks the bindings, which is what you
  want.
- **Arrays of tiles**: compute tile sizes in one function and use it both
  for the tiles and for the window's size, so they can't disagree.
- **An invisible item leaves a `GridLayout`'s flow**: the next item takes
  its cell, and every column after it shifts. To hide one cell of a grid,
  keep it `visible` and use `opacity: 0` plus `Layout.maximumHeight: 0`.
- **A `GridLayout` row is as tall as its tallest cell**, so two columns of
  different heights get a hole. A negative `Layout.topMargin` lets the
  next cell rise into it.
- **A layout with a `fillWidth` child fills its parent too**, unless it
  has `Layout.fillWidth: false` itself.

## Components (Kirigami, Plasma 6)

- Reach for Kirigami before drawing your own: `QQC2.ToolBar` with
  `position: Header` for a window's controls, `Kirigami.Separator`,
  `Kirigami.PlaceholderMessage` for empty states,
  `Kirigami.LoadingPlaceholder` (with `determinate` and `progressBar`)
  for progress, `Kirigami.ShadowedImage` for images with rounded corners
  and a border, `Kirigami.InlineMessage` for notes.
- Content areas use the View color set (`Kirigami.Theme.colorSet:
  Kirigami.Theme.View`, `inherit: false`) on a `Rectangle`; the window
  itself keeps the Window set. That gives the header/content/footer look
  of other KDE dialogs.
- **Icon-only buttons**: `QQC2.ToolButton` with `display:
  QQC2.AbstractButton.IconOnly`, a `text` (screen readers use it) and a
  tooltip showing that text. Next to small text the desktop style's
  ToolButton is too big: 32 px tall whatever `icon.width` says, with the
  icon drawn about 1.5 px above its middle. There, a `QQC2.AbstractButton`
  with a `Kirigami.Icon` as `contentItem` (a `-symbolic` icon, so `color`
  applies) and a small `Rectangle` background lines up exactly.
- **A thin `SplitView` handle**: `handle: Kirigami.Separator` with a
  `containmentMask` a few pixels wider takes the drag there, but
  `SplitView` shows the resize cursor only on the handle itself: put a
  `HoverHandler` with a `cursorShape` in the mask item. The style's
  handle is a wide bar that splits the panes apart visually.
- **Test drags and cursors offscreen** with PySide6's `QTest`
  (`mouseMove`, `mousePress` on the window, then read the pane's width
  and `window.cursor().shape()`). `QTest` reaches handlers and
  `SplitView`'s own mouse handling.
- **A scroll bar over the content**: the desktop style's `ScrollView`
  keeps a strip for its vertical scroll bar (`rightPadding`), which next
  to a grid of thumbnails looks like a gap. `rightPadding: 0` lets the
  content fill the width and the bar go over it. Offscreen the scroll bar
  is the touch one, which never keeps a strip: check this in the real
  window.
- **Icon names**: check they exist in Breeze before using them
  (`ls /usr/share/icons/breeze/actions/22/`). An eye is `view-visible`,
  refresh is `view-refresh`; `view-preview` is a picture, not an eye.
- **Faint text**: use a theme color (`Kirigami.Theme.disabledTextColor`)
  rather than `opacity` on a label; opacity on small text can show color
  fringes. Use `Kirigami.Theme.smallFont` for footnotes.
- Limit a placeholder's width (`Math.min(parent.width - margins,
  gridUnit * 12)`): full-width progress bars look broken.

## Reading pixels

- **`Canvas.drawImage()` given an `Image` item draws nothing the first
  time**: it loads the item's file again, in full and asynchronously,
  ignoring `sourceSize`. Grab the item (`grabToImage()`) and draw the
  grab's `url` (`itemgrabber:#N`): that draws at once, no `loadImage()`
  needed. Then `getImageData().data` gives r, g, b, a bytes; call
  `unloadImage()` on the URL after.
- **Kirigami's `ImageColors` is for accent colors, not for "what color
  is this picture"**: it ignores pixels with chroma under 20, and with
  none left it returns the theme's colors, silently.
- Test a QtQuick-only snippet outside Plasma with PySide6
  (`QT_QPA_PLATFORM=offscreen`). Install a message handler
  (`qInstallMessageHandler`) or `console.warn` prints nothing.

## The language

- **Don't name a function or property like one of the root type's
  properties.** `function color()` on a `Window` shadows its `color`.
- `property var` arrays and objects don't notify on in-place changes:
  assign a new one (`.slice()`, `Object.assign({}, …)`).
- `Qt.callLater(f)` merges calls with the same function: pass a fresh
  closure when every call must run.
- A value type (size, point, color) read into a JS variable can stay a
  reference to the property: copy it (`Qt.size(w, h)`).
- When one binding reads two properties, set them in the order that never
  produces a wrong value in between.
- `required property` in delegates, and name the outer delegate (`id:
  turnRow`) to reach its `modelData` from a nested `Repeater`.
- `Component.onCompleted` can run twice on a Plasma settings page (it is
  created twice): keep it idempotent.

## Checking your work

- **Look at it, every time.** Code that loads without errors can still
  jiggle, misalign or look wrong. Grab it with `grabToImage()` from inside
  the QML (never screenshot the screen: other windows end up in it) and
  open the PNG. Zoom (`magick … -crop … -scale 400%`) to check
  alignment.
- A `Window`'s `contentItem` grab has no window background: flatten it on
  the theme's color (`magick in.png -background '#202326' -flatten`).
  Popups are separate items: grab them on their own.
- Grab each state: loading, empty, filled, and with the longest and
  shortest texts.
- To check that a layout doesn't move, log its size while stepping the
  control through every value (set the control's `value` from a test
  timer, not the `cfg_` value it edits), and compare the numbers.
- Test code goes in a throwaway copy, never in the repo. Settings-page
  test code must not write `cfg_` values: an Apply in a real dialog would
  save them.
- `console.warn()` reaches the journal (`journalctl _COMM=kcmshell6` for
  the settings page, `--user -u plasma-plasmashell.service` for the
  wallpaper); `console.log()` is filtered out.
- `timeout 12 kcmshell6 kcm_wallpaper` loads the installed settings page
  in its own process, without restarting the shell. The recipe for an
  instrumented copy is in `AGENTS.md` ("Testing on the desktop",
  "Screenshots"): copy the plugin to a scratch folder, add a `Timer` that
  grabs and logs, run the copy's `utils/deploy.sh --no-restart`, then
  `kcmshell6`, and deploy the repo again at the end.
