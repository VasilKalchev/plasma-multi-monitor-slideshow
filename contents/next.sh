#!/bin/sh
# Shows the next wallpaper, like Next, Next Individual and Next Spanned in
# the desktop's menu. Bind it to a shortcut in System Settings, Keyboard,
# Shortcuts, Add New, Command or Script.
#
#     sh next.sh              the next image on the active monitor (the one
#                             with the mouse, unless KWin is set otherwise),
#                             or on all of them on a spanned turn
#     sh next.sh individual   the next individual image on the active
#                             monitor, or on all of them after a spanned one
#     sh next.sh spanned      the next spanned image
set -eu
case "${1:-next}" in
    next | individual | spanned) action=${1:-next} ;;
    *) echo "usage: $0 [individual|spanned]" >&2; exit 2 ;;
esac

# Next and Next Individual change only the active monitor, as in that
# monitor's menu. Without an answer from KWin they change all of them.
monitor=
if [ "$action" != spanned ]; then
    monitor=$(dbus-send --session --print-reply --dest=org.kde.KWin /KWin \
        org.kde.KWin.activeOutputName 2>/dev/null \
        | sed -n "s/^ *string \"\([A-Za-z0-9_.-]*\)\"$/ \1/p") || monitor=
fi

# The action goes to one desktop running the plugin; the slideshow is
# shared, so every monitor follows.
script="
var id = 'com.github.vasilkalchev.multimonitorslideshow';
var done = false;
desktops().forEach(function (d) {
    if (!done && d.wallpaperPlugin === id && d.screen >= 0 && d.screen < screenCount) {
        d.currentConfigGroup = ['Wallpaper', id, 'General'];
        d.writeConfig('Command', '$action ' + Date.now() + '$monitor');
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
