#!/bin/sh
# Shows the next wallpaper or the previous one, like Next, Previous, Next
# Individual and Next Spanned in the desktop's menu. Bind it to a shortcut in System Settings, Keyboard,
# Shortcuts, Add New, Command or Script.
#
#     sh next.sh              the next image, spanned or individual
#     sh next.sh previous     what was shown before the last change
#     sh next.sh individual   the next individual image on the active
#                             monitor (the one with the mouse, unless KWin
#                             is set otherwise), or on all of them after a
#                             spanned one
#     sh next.sh spanned      the next spanned image
#     sh next.sh color teal   the wallpaper closest to a color, spanned
#                             or individual: a color name or a hex code
#                             (#3a6ea5). The wallpaper reads the colors
#                             of the next few images first, which takes
#                             a few seconds.
set -eu
usage="usage: $0 [previous | individual | spanned | color <name or #rrggbb>]"
case "${1:-next}" in
    next | previous | individual | spanned | color) action=${1:-next} ;;
    *) echo "$usage" >&2; exit 2 ;;
esac

# What follows the time in the command: the monitor for individual, the
# color for color.
extra=

# The color goes into the script below, so only a name of letters or a
# hex code (with or without the #) gets through.
if [ "$action" = color ]; then
    color=${2:-}
    case "$color" in
        '' | *[!0-9a-fA-F]*) ;;
        ??? | ??????) color="#$color" ;;
    esac
    case "$color" in
        '#'??? | '#'??????) case "${color#?}" in *[!0-9a-fA-F]*) color= ;; esac ;;
        *[!A-Za-z]*) color= ;;
    esac
    if [ -z "$color" ]; then
        echo "$usage" >&2
        exit 2
    fi
    extra=" $color"
fi

# Next Individual changes only the active monitor, as in that monitor's
# menu. Without an answer from KWin it changes all of them.
if [ "$action" = individual ]; then
    extra=$(dbus-send --session --print-reply --dest=org.kde.KWin /KWin \
        org.kde.KWin.activeOutputName 2>/dev/null \
        | sed -n "s/^ *string \"\([A-Za-z0-9_.-]*\)\"$/ \1/p") || extra=
fi

# The action goes to one desktop running the plugin; the slideshow is
# shared, so every monitor follows.
script="
var id = 'com.github.vasilkalchev.multimonitorslideshow';
var done = false;
desktops().forEach(function (d) {
    if (!done && d.wallpaperPlugin === id && d.screen >= 0 && d.screen < screenCount) {
        d.currentConfigGroup = ['Wallpaper', id, 'General'];
        d.writeConfig('Command', '$action ' + Date.now() + '$extra');
        done = true;
    }
});
print(done ? 'ok' : 'none');
"
reply=$(dbus-send --session --print-reply --dest=org.kde.plasmashell /PlasmaShell \
    org.kde.PlasmaShell.evaluateScript "string:$script")
case "$reply" in
    *'"ok"'*) ;;
    *) echo "no monitor runs Multi-monitor Slideshow" >&2; exit 1 ;;
esac
