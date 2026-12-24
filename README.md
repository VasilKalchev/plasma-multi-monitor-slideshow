# Multi-monitor Slideshow

![Two monitors showing one image spanned across both, and the same two monitors showing a different image each](docs/images/preview.png)

A wallpaper slideshow for KDE Plasma 6 that spreads wide images across all
of your monitors and shows ordinary wallpapers one per monitor, in the same
slideshow.

Plasma's own Slideshow gives each monitor an image of its own, so a dual
monitor wallpaper ends up cropped to fit one screen. Windows has a Span mode
for that. This plugin brings it to Plasma and keeps your normal wallpapers
in the rotation.

## What it does

You give it two kinds of folders:

- **Spanning folders** hold images that go across all monitors at once:
  panoramas and dual or triple monitor wallpapers.
- **Individual folders** hold ordinary wallpapers, a different one on each
  monitor.

The slideshow takes turns between them, and every monitor changes at the
same moment.

## Features

- **Any monitors.** Any number of them, with different resolutions, sizes
  and heights, placed as they are in Display Configuration.
- **The same physical size on every monitor.** On a 24" 1080p monitor next
  to a 27" 1440p one, a spanned image is scaled per monitor, so straight
  lines run straight across the bezel. If a monitor reports the wrong size,
  you can correct it.
- **Full-width wallpapers split on the bezel.** A 32:9 wallpaper on two
  16:9 monitors is cut in half, one half per monitor. Other wide images are
  shown as one panorama. [Try it with your own monitors and images](https://vasilkalchev.github.io/plasma-multi-monitor-slideshow/cropping.html).
- **Positioning** for ordinary wallpapers, as in the built-in Slideshow:
  scaled and cropped, scaled, scaled keeping proportions, centered or
  tiled, with a blurred copy of the image or a color around it.
- **Order:** random, by name or by date modified.
- **Similar colors.** In random order, the monitors can show images that
  look alike, so a dark forest doesn't end up next to a neon city.
- **Desktop right-click menu** with Open Image, Previous, Next, Next
  Individual and Next Spanned. All but Open Image also work from a
  command, so you can put them on a keyboard shortcut.
- **Goes on after a restart.** The monitors show the images they had, for
  the rest of their time, and the order continues.
- **On the lock screen too.** It can show the desktop's slideshow: the same
  images, changing at the same time.
- **Familiar settings:** folder lists, a thumbnail grid of each folder and
  a tooltip on every setting. One set of settings covers all monitors.
- **Accent color from the wallpaper** works, if you set Plasma's accent
  color to follow it. Plasma then recolors every open app at each change,
  so the desktop can stutter for a moment. The built-in Slideshow does the
  same.

![The settings page: Change every, Order, Positioning, Background and Monitors at the top, the individual and spanning folders on the left, and the selected folder's thumbnails on the right](docs/images/settings.png)

## Installing

1. Right-click the desktop and choose **Desktop and Wallpaper…**
2. Click **Get New Plugins…**, search for **Multi-monitor Slideshow** and
   click **Install**.

<!-- github-only -->
It's also on the [KDE Store website](https://store.kde.org/p/2375225/).
To install a release archive by hand, download it from the
[releases page](https://github.com/VasilKalchev/plasma-multi-monitor-slideshow/releases)
and run:

```sh
kpackagetool6 -t Plasma/Wallpaper -i multi-monitor-slideshow-<version>.tar.gz
```

Use `-u` instead of `-i` to update. To install from source, clone the repo
and run `utils/deploy.sh`, which copies the plugin to Plasma's wallpaper
folder and restarts Plasma.
<!-- /github-only -->

## Setting it up

1. Right-click the desktop and choose **Desktop and Wallpaper…**
2. Set **Wallpaper type** to **Multi-monitor Slideshow**.
3. Under **Monitors**, click your other monitors so they're highlighted.
   Plasma keeps a wallpaper type per monitor, and this dialog only sets it
   on the one you right-clicked. Highlighted monitors get it too when you
   click **Apply**.
4. Add a folder or two under **Individual folders** and **Spanning
   folders**.
5. Pick how often the image changes and click **Apply**.

If a spanned image shows up on only one monitor, the others aren't
highlighted under **Monitors**.

Tick **Advanced** to see the rest: Similar colors, the desktop menu, the
monitors' sizes and how spanned images are placed.

![The settings with Advanced ticked and a spanning folder selected: Desktop menu, Similar colors, the monitors' sizes and the spanned-image settings are shown, and the folder's wide images fill the thumbnail grid](docs/images/settings-advanced.png)

For the lock screen, open **Screen Locking** in System Settings, configure
its appearance and set **Wallpaper type** to **Multi-monitor Slideshow**
there too. It then follows the desktop, with nothing else to set.

## Limitations

- Monitors have to be side by side in one row. Different heights are fine,
  stacked monitors aren't.
- With monitors of different shapes, such as a 16:9 next to a 16:10, no
  wallpaper fits them exactly, so every spanned image is shown as a
  panorama.
- Nothing is hidden behind the bezels. Horizontal lines stay straight, but
  a slanted line looks shifted where it crosses one.

## Uninstalling

Open **Get New Plugins…** again, find **Multi-monitor Slideshow** and click
**Uninstall**.

<!-- github-only -->
If you installed it from an archive or from source, run:

```sh
kpackagetool6 -t Plasma/Wallpaper -r com.github.vasilkalchev.multimonitorslideshow
```

Thumbnails the plugin made stay in
`~/.cache/com.github.vasilkalchev.multimonitorslideshow/`; delete that
folder too if you like.
<!-- /github-only -->

## More

- [User guide](docs/guide.md): every setting, how spanned images are
  fitted, the right-click menu, keyboard shortcuts and troubleshooting.
- [How cropping works](https://vasilkalchev.github.io/plasma-multi-monitor-slideshow/cropping.html),
  an interactive page where you enter your monitors and images.
- [Website](https://vasilkalchev.github.io/plasma-multi-monitor-slideshow/)
- [Source code and bug reports](https://github.com/VasilKalchev/plasma-multi-monitor-slideshow)
- [Changelog](CHANGELOG.md)

<!-- github-only -->
For working on the code, see [How it works](docs/how-it-works.md),
[the placement math](docs/cropping.md) and [AGENTS.md](AGENTS.md).

## License

MIT. See [LICENSE](LICENSE).
<!-- /github-only -->
