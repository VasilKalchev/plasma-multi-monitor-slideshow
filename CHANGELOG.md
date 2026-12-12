# Changelog

## Unreleased

### Added

- **Change every** is a list of times (from Never to a day) that you can
  also type into: `45`, `1h 30m` or `2:15`. Custom… at the end of the
  list puts the cursor there. 15 s, 45 min and 1 h 30 min are in the
  list too, and the times are abbreviated: `5 s`, `15 min`, `2 h`. Never
  switches automatic changes off; the images then change only with Next,
  Next Individual or Next Spanned.
- **Monitors** setting: the connected monitors, drawn as they are
  arranged; click one to put it in the slideshow or take it out. Plasma
  sets the wallpaper type per monitor and the dialog only for its own;
  Apply now sets it on the monitors you put in, and Plasma's Image
  wallpaper on the ones you take out.
- `contents/next.sh` runs Next, Next Individual or Next Spanned from a
  command, so they can be put on keyboard shortcuts. `next.sh color teal`
  (or `'#3a6ea5'`) shows the wallpaper in that color: the next 64
  individual images and 32 spanned ones are looked at in a tiny size, and
  the closest spanned image, or the closest individual ones, go on the
  monitors. It works with Similar colors off too.
- **Similar colors on the monitors** (Random order): the individual
  images shown at the same time are chosen to look alike. The next few
  images are looked at in a tiny size and grouped by color; every image is
  still shown once per round. A slider sets how closely they match, from
  Off through Very weak to Very strong. The eye button next to it opens a
  preview window: a few turns of your own images grouped at that
  strength, with the two colors read from each image.
- **Advanced**, a checkbox above the image previews, next to the
  version, shows Desktop menu, Similar colors, the monitors' sizes, the
  spanned-image settings and the version. They're hidden at first, which
  leaves the image previews more room, and still apply while hidden.

### Changed

- A wallpaper made of one part per monitor for monitors of another shape
  splits on the bezel with **Always center on the bezel** off too: two 16:10
  halves on two 16:9 monitors, or an ordinary 32:9 two-part wallpaper on
  a 16:10 laptop next to a 16:9 monitor, where its split used to land
  several centimeters inside a monitor. Other panoramas are still
  centered on the monitors as a whole; ticked, every spanned image is
  centered on the bezel, as before. Its tooltip is shorter.
- **Next Individual** changes only the monitor whose menu it was picked
  from, and `next.sh individual` only the active one (the one with the
  mouse), while the turn is individual images. On a spanned image it goes
  on to the next individual turn on every monitor, as before. With
  Similar colors on, the new image is chosen to look like the ones on the
  other monitors.
- The settings are in two columns when the dialog is wide enough, so the
  image previews get more room: the slideshow on the left, Monitors,
  Similar colors and the spanned-image options on the right, with a faint
  line between them. Settings that belong together, such as Change every
  and Order, are set apart from the others by a little space, and all of
  them keep a small margin from the dialog's sides.
  Each setting has a row of its own there; in one column, Change every
  and Order share a row, and so do Positioning and Background, and in a
  narrow dialog each setting has a row of its own.
- The folder list starts just wide enough for the longest folder path,
  and the thin line between it and the image previews can be dragged.
  The previews' header is as tall as the folders', and the thumbnails
  fill the width, with the scroll bar over them. The button that adds a
  folder is only a plus.
- The spanned-image options are called **Match physical sizes** and
  **Always center on the bezel**.
- The version in the settings is above the image previews, smaller and
  fainter, with the advanced settings. **Check for updates** is a
  refresh button next to it.
- A faint line separates the plugin's settings from Plasma's Layout and
  Wallpaper type.
- A settings change reaches every monitor as soon as you press Apply. The
  other monitors used to take it at the next image change. A new Change
  every, Order or folder takes effect at once too: going from 15 minutes
  to 5 seconds used to take 15 minutes.
- Random order deals the individual images to the monitors like cards
  from one shuffled deck, so each image is shown once per round, on one
  of the monitors. Each monitor used to go through the whole folder on
  its own, so with two monitors every image came up twice per round.
- Spanned images stretch across the monitors that show this wallpaper,
  not across every connected monitor.
- Monitor sizes are shown (with the advanced settings) and corrected on
  each monitor in **Monitors**, which replaces the Monitor Sizes button.
  A monitor in the slideshow is filled with the highlight color, and the
  dialog's own monitor with a stronger shade of it.
  The drawing grows so a monitor turned to portrait has room for its
  name, and the size of a monitor stacked over another goes above it.
- The Context Menu button is now the **Desktop menu** row, with the
  advanced settings. It shows how many entries are shown; its tooltip
  names them.
- **Individual images** is now called **Positioning**, as in the built-in
  Slideshow, and comes before the spanned-image settings.

### Fixed

- After `next.sh`, applying the settings with **Set for all screens** on
  in System Settings no longer runs it again once per monitor.
- A spanned image is measured by one monitor for all of them, and only
  once per shell session, not again after a display comes or goes.
- The blur effect is only made when the background is blurred.
- Next Spanned and Next Individual no longer start loading every image
  they skip over on every monitor, and the individual images they skip
  stay in the round instead of counting as shown.
- Adding an image to a spanning folder no longer changes the individual
  images a moment after they appeared (Random order).
- With Similar colors on, a change to an individual folder takes effect
  at the next change, instead of after the images already grouped, which
  could include a deleted one.
- The checkbox of the selected folder is visible: the selection starts
  after it. A ticked box has the selection's color, so only the tick
  showed.
- The accent color taken from the wallpaper (Colors, "From current
  wallpaper") now follows each new image, not only the first.
- In a small settings dialog, the settings no longer stick out past its
  right edge, and the folders and images no longer shrink to nothing:
  the page scrolls instead.

## 1.1.0 (2026-11-11)

### Added

- **Individual images** setting: how an individual image fills its
  monitor, like Positioning in the built-in Slideshow. Scaled and Cropped
  (as before, the default), Scaled, Scaled Keep Proportions, Centered or
  Tiled.
- **Background** setting for Scaled Keep Proportions and Centered: a
  blurred copy of the image, or a color, fills the part of the monitor the
  image leaves free.
- The journal now says what the plugin found: the image counts, a folder
  that is missing, an image that can't be loaded and the monitor layout
  (`journalctl --user -u plasma-plasmashell.service`, lines starting with
  "Multi-monitor Slideshow:").
- The settings page shows the installed version, with a **Check for
  updates** link that asks the KDE Store for the latest one.

### Changed

- Random order: each monitor goes through all individual images before
  repeating one, two monitors never show the same image at once, and a new
  shuffle doesn't start with the image the last one ended on.
- An image is full-width only when a slice of it has the shape of every
  monitor. Before, some panoramas were cut into slices.
- After Next, Next Individual or Next Spanned, the image stays up for a
  whole interval.
- A folder can be in one list only, individual or spanning.

### Fixed

- A missing folder (an unplugged drive, for example) no longer shows the
  images of the home folder, and the slideshow starts by itself once the
  folder is back.
- Clicking Defaults in the settings no longer brought the old settings
  back at the next image change.
- Next Individual and Next Spanned skipped nothing when the next image of
  that kind was more than one lap away.
- A spanned image whose file was replaced by one of another shape is
  measured again.
- A spanned image could briefly appear at the wrong place, or the previous
  image could flash, when the image changed.
- Monitors that are offset vertically by more than their height
  difference: the spanned image keeps that offset.
- Monitor Sizes showed a monitor that reports no size as 5.0″; it now says
  "unknown".
- Settings that are out of range (edited by hand) fall back to Random and
  15 minutes.
- Mirrored monitors count once in the shape of the spanned thumbnails.
- The settings page no longer logs a "Cannot open" warning for every image
  without a thumbnail, and reuses thumbnails it has just made.
- The thumbnail cache is also cleaned up on file systems that don't keep
  access times.
- Less memory and work when the image changes: a spanned image is decoded
  once, and the outgoing image isn't decoded again.

## 1.0.0 (2026-09-27)

First release.
