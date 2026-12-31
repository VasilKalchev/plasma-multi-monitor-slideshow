# Changelog

## 1.3.1 (2026-12-31)

### Added

- The settings work with the keyboard throughout: the entries of
  **Desktop menu**, and the images, which the arrow keys choose and Return
  opens, from the one that was clicked or reached with Tab. Screen readers
  get names for the lists and images.
- The settings always show the plugin's version and the button that checks
  for a newer one, not only with **Advanced** ticked.

### Fixed

- With another wallpaper type on the desktop, the lock screen's settings
  page replaced the lock screen's folders and settings with newer ones of
  another activity or of a monitor that is off.
- A monitor that was off while a folder was removed, or its image deleted,
  still showed that image when it came back.
- A background color stayed on its button after the color dialog was
  cancelled, though it wasn't the one in use.
- With **Positioning** on **Centered**, an image was enlarged after the
  monitor's scaling was lowered, until the next change.
- After another order or other folders were applied, the first images got
  only what was left of the interval of the ones before.
- `next.sh color` with **Similar colors** on could be followed by images
  that didn't match.
- Thumbnails of a new folder load faster when there are many already.
- The folder lists and thumbnails no longer jump to the top when a folder
  or an image is added or removed.
- File and folder names with `&` or `<` are shown as they are.
- The **Similar Colors Preview** window fits on a monitor smaller than the
  others, isn't cut off at the right when it scrolls, and shows something
  with fewer images than monitors.
- In a small settings dialog the last spanning folder couldn't be scrolled
  to, and in right-to-left languages the settings' labels didn't line up.

## 1.3.0 (2026-12-29)

### Added

- **Previous** in the desktop menu goes back to what was shown before the
  last change, up to 50 changes. After **Next Individual** only that
  monitor goes back. **Next** then goes on to new images. It's off by
  default: turn it on under **Desktop menu**. For a keyboard shortcut there
  is `contents/next.sh previous`.
- The slideshow goes on after Plasma restarts: the monitors show the images
  they had, for the rest of their time, and the order continues instead of
  starting over. If their time ran out while the computer was off, the next
  images come up. Suggested and first built by petersulyok (#2).
- With this wallpaper type set for the lock screen too (System Settings,
  **Screen Locking**), it shows the desktop's images and changes along with
  them. It needs no folders of its own. If the desktop has another
  wallpaper type, the lock screen runs its own slideshow as before.
  Suggested by Barina (#6) and petersulyok (#2), who first built it.

### Fixed

- With **Positioning** on **Scaled, Keep Proportions**, individual images
  that didn't have the monitor's shape were decoded twice, the second time
  far too large. An image change took about twice the processor time, and
  the plugin more memory. This started in 1.2.1.
- **Next Spanned** always changes the image. With a few spanned images it
  could pick the one already on show.
- The sorted orders: a newly chosen order starts with its first image, not
  somewhere in the middle. They keep their place when the spanned image on
  show is deleted or its folder unticked, and at the end of the list. A
  monitor that is turned on gets the next image, and the others keep
  theirs.
- An image as wide as all monitors together leaves no black strip on a
  monitor that is a little wider than the largest one, or that has a gap
  before it in Display Configuration.
- **Next Individual** on one monitor notices added and deleted images.
- A monitor that is turned on as a mirror shows what its monitor does.
- Spanned images have the right size on a monitor that is turned to
  portrait, on Wayland. They were 17% too large on a 16:9 one, and the
  settings showed too small a size for it.
- The first image after login sets the accent color too, if the color
  scheme takes it from the wallpaper.
- Monitors no longer go black for a moment when their size, scale or
  arrangement changes (Qt 6.8 and later).
- `contents/next.sh` works right away when the clock was set back after
  login, as on computers that also run Windows.
- Removing the last folder during a crossfade no longer brings the image
  before it back.
- In the settings, monitors can be put in the slideshow and taken out with
  the keyboard (Tab and Space). Screen readers get names for them, the
  folders' checkboxes, the monitors' sizes and the **Similar colors** slider.
- The settings notice images that were renamed or replaced, also when the
  file manager has a thumbnail of the old one, and say when a folder
  wasn't found.
- The **Similar colors** preview opens quickly with tens of thousands of
  images. It could stop the desktop for seconds.

## 1.2.2 (2026-12-23)

### Fixed

- Setting the wallpaper type on another monitor and changing something in
  its settings before OK no longer empties the folders and resets the
  settings on every monitor. That monitor gets the others' settings.
- Folders with `#`, `?` or `%` in their name work. A single one could leave
  every monitor black after Plasma starts, whatever the other folders held.
- **Change every**: a typed `15` is 15 minutes, not 15 seconds, and `3`
  isn't 30 minutes.
- A monitor's size can be typed. The first digit was saved as 5 inches and
  closed the popup.

## 1.2.1 (2026-12-22)

### Fixed

- In Random order, a monitor could stay black after Plasma starts, until
  the next image change. With a single individual image it stayed black
  for good.
- Adding or deleting an image no longer changes the wallpaper twice at the
  next change. A deleted image is replaced on its monitor alone.
- A wallpaper made of one part per monitor no longer leaves a black strip
  on a monitor that sits higher or lower than the largest one. It's scaled
  up a little to cover both.
- Images are sharp on monitors with display scaling (125%, 200%, ...).
  They were loaded at the scaled-down size and stretched.
- Photos taken with the camera on its side are shown upright, on the
  desktop and in the settings.
- Changes under **Desktop menu** and **Advanced** reach every monitor, and
  the background color isn't lost when a monitor is unplugged.
- A spanned image that was skipped right away could stay away for a while
  when its turn came again.
- An image file that was replaced by another one with the same name is
  loaded again at the next change.
- In the sorted orders, the next change no longer shows an image again that
  **Next Individual** just showed.
- Monitors that were ticked or unticked right before **OK** are switched.
  Closing the settings could stop that before it was done.
- The desktop no longer gets darker in the middle of a crossfade.
- The last image goes away when no folder is left in the settings.

## 1.2.0 (2026-12-13)

### Added

- **Similar colors**: in Random order, the individual images shown
  together can be picked to look alike. A slider sets how closely, and a
  preview window shows the result on your own images.
- **Monitors**: the settings show your monitors as they're arranged. Click
  one to put it in the slideshow or take it out, instead of setting the
  wallpaper type on each monitor.
- `contents/next.sh` runs Next, Next Individual or Next Spanned from a
  command, for keyboard shortcuts. `next.sh color teal` shows the images
  closest to a color.
- **Change every** can be typed (`45`, `1h 30m`, `2:15`), and **Never**
  switches automatic changes off.
- The settings show the installed version, with a button that checks the
  KDE Store for a newer one.

### Changed

- The settings are in two columns when there's room, with larger image
  previews, and the folder list can be resized. The less used settings are
  hidden until you tick **Advanced**; they still apply while hidden.
- Some settings have new names: **Positioning** (was Individual images),
  **Desktop menu** (was Context Menu), **Match physical sizes** and
  **Always center on the bezel**. Monitor sizes are now corrected under
  **Monitors**.
- Settings take effect on every monitor as soon as you click Apply, not at
  the next image change.
- **Next Individual** changes only the monitor you picked it on.
- Random order shows each individual image once per round across all
  monitors, not once per monitor.
- Spanned images stretch across the monitors that show this wallpaper, not
  every connected one.
- A wallpaper made of one part per monitor, but for monitors of another
  shape, now splits on the bezel without **Always center on the bezel**.

### Fixed

- The accent color taken from the wallpaper follows each new image, not
  only the first.
  If yours is set that way, Plasma recolors every open app at each change
  and the desktop can stutter for a moment, as with the built-in
  Slideshow. A fixed accent color avoids it.
- Adding an image to a spanning folder no longer changes the individual
  images on show.
- Next Spanned and Next Individual no longer load the images they skip, or
  count them as shown.
- In a small settings dialog, the page scrolls instead of cutting off the
  settings and the folders.
- The checkbox of the selected folder is visible.
- Less work at each image change: a spanned image is measured once for all
  monitors, and the blur is only made when it's used.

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
