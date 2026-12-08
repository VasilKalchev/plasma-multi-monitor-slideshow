#!/bin/sh
# Shows the next wallpaper, like Next, Next Individual and Next Spanned in
# the desktop's menu. Bind it to a shortcut in System Settings, Keyboard,
# Shortcuts, Add New, Command or Script.
#
#     sh next.sh              the next image
#     sh next.sh individual   the next individual image
#     sh next.sh spanned      the next spanned image
set -eu
case "${1:-next}" in
    next | individual | spanned) action=${1:-next} ;;
    *) echo "usage: $0 [individual|spanned]" >&2; exit 2 ;;
esac

# The action goes to one desktop running the plugin; the slideshow is
# shared, so every monitor follows.
script="
var id = 'com.github.vasilkalchev.multimonitorslideshow';
var done = false;
desktops().forEach(function (d) {
    if (!done && d.wallpaperPlugin === id && d.screen >= 0 && d.screen < screenCount) {
        d.currentConfigGroup = ['Wallpaper', id, 'General'];
        d.writeConfig('Command', '$action ' + Date.now());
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
