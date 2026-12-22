#!/bin/sh
# Builds multi-monitor-slideshow-<version>.tar.gz from the committed HEAD, for the
# KDE Store and GitHub releases. The archive holds the plugin package
# itself (metadata.json at its root); .gitattributes leaves out the docs
# and utils. Usage, with a folder outside the clone to keep it clean:
#
#     utils/package.sh <folder>
#
# Install it with:
#
#     kpackagetool6 -t Plasma/Wallpaper -i multi-monitor-slideshow-<version>.tar.gz
set -eu
[ $# -eq 1 ] && [ -d "$1" ] || { echo "usage: $0 <folder for the archive>" >&2; exit 2; }
to=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."

# The version comes from the metadata.json that is packed, HEAD's, so a bump
# that isn't committed yet can't name an archive of the old code.
version=$(git show HEAD:metadata.json | sed -n 's/^ *"Version": "\(.*\)",\{0,1\}$/\1/p')
[ -n "$version" ] || { echo "no Version in HEAD's metadata.json" >&2; exit 1; }
if [ -n "$(git status --porcelain)" ]; then
    echo "warning: uncommitted changes are not included" >&2
fi

out="$to/multi-monitor-slideshow-$version.tar.gz"
# main keeps the last release's version until the next bump: never replace that
# release's archive with newer code.
[ ! -e "$out" ] || { echo "$out exists already" >&2; exit 1; }
git archive --format=tar.gz --output="$out" HEAD
echo "$out"
