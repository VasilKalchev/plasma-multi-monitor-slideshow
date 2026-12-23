#!/usr/bin/env python3
"""Measures the memory and CPU plasmashell uses with this plugin, next to
the built-in Image and Slideshow wallpapers, for the table under
"Efficiency" in AGENTS.md.

Each wallpaper gets a Plasma of its own in a nested KWin with two virtual
2560x1440 monitors and its settings in a temporary folder, so the running
desktop isn't touched. The pictures are 1226 names of one generated JPEG,
changed every 4 s. Memory is plasmashell's Private_Dirty: PSS also has a
share of what other programs use too, and changes with them. About a
minute; run it two or three times, as single runs differ.

    utils/measure.py                 this working tree
    utils/measure.py --rev v1.2.2    another version

Needs kwin_wayland, plasmashell, dbus-send and ImageMagick.
"""

import argparse
import concurrent.futures
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLUGIN = "com.github.vasilkalchev.multimonitorslideshow"
PICTURES = 1226
INTERVAL = 4
CHANGES = 5

SETTINGS = {
    "org.kde.image": "d.writeConfig('Image', 'file://%(pics)s/0000.jpg');",
    "org.kde.slideshow": "d.writeConfig('SlidePaths', ['%(pics)s']); d.writeConfig('SlideInterval', %(interval)d);",
    PLUGIN: "d.writeConfig('SinglePaths', ['file://%(pics)s']); d.writeConfig('SlideInterval', %(interval)d);"
            " d.writeConfig('SimilarColors', true); d.writeConfig('ConfigStamp', '5');",
}

# Started by KWin. The wallpaper is set in one shell and measured in the
# next, so the first one's Image wallpaper isn't counted.
SESSION = """#!/bin/bash
dbus-update-activation-environment WAYLAND_DISPLAY
js() { dbus-send --session --print-reply --dest=org.kde.plasmashell /PlasmaShell \\
    org.kde.PlasmaShell.evaluateScript "string:$1"; }
up() { plasmashell --no-respawn & p=$!; until js 'print(1)'; do sleep 0.2; done; sleep 4; }
cpu() { awk '{ print ($14 + $15) * 10 }' /proc/$p/stat; }
up
js "desktops().forEach(function (d) { d.wallpaperPlugin = '%(id)s';
    d.currentConfigGroup = ['Wallpaper', '%(id)s', 'General']; %(settings)s });"
sleep 2
kill -TERM $p; wait $p
up
a=$(cpu); sleep %(seconds)d; b=$(cpu)
echo "MEASURED $(awk '/^Private_Dirty:/ { print $2 }' /proc/$p/smaps_rollup) $((b - a))"
kill -KILL $p
"""


def measure(name, plugin, work):
    home = os.path.join(work, name)
    env = dict(os.environ, QT_FORCE_STDERR_LOGGING="1")
    for kind in ("CONFIG", "CACHE", "DATA", "STATE"):
        env["XDG_%s_HOME" % kind] = os.path.join(home, kind.lower())
        os.makedirs(env["XDG_%s_HOME" % kind])
    shutil.copytree(plugin, os.path.join(env["XDG_DATA_HOME"], "plasma/wallpapers", PLUGIN))
    script = os.path.join(home, "session.sh")
    with open(script, "w") as f:
        f.write(SESSION % {"id": name, "seconds": INTERVAL * CHANGES,
                           "settings": SETTINGS[name] % {"pics": os.path.join(work, "pics"), "interval": INTERVAL}})
    os.chmod(script, 0o755)
    log = os.path.join(home, "log")
    with open(log, "w") as out:
        # A session of its own, so everything it starts can be stopped.
        run = subprocess.Popen(["dbus-run-session", "kwin_wayland", "--virtual", "--output-count", "2", "--width", "2560",
                                "--height", "1440", "--no-lockscreen", "--socket", "measure-%d-%s" % (os.getpid(), name),
                                "--exit-with-session", script], env=env, stdout=out, stderr=out, start_new_session=True)
        try:
            run.wait(90)
        except subprocess.TimeoutExpired:
            pass
        finally:
            try:
                os.killpg(run.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
    with open(log, errors="replace") as f:
        text = f.read()
    found = re.search(r"^MEASURED (\d+) (\d+)$", text, re.M)
    if not found:
        sys.exit("%s wasn't measured:\n%s" % (name, text[-3000:]))
    return int(found[1]) / 1024, int(found[2]) / CHANGES


def main():
    args = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    args.add_argument("--rev", help="a tag or commit instead of the working tree")
    rev = args.parse_args().rev
    with tempfile.TemporaryDirectory(prefix="mms-measure-", ignore_cleanup_errors=True) as work:
        plugin = os.path.join(work, "plugin")
        os.makedirs(plugin)
        if rev:
            tar = subprocess.run(["git", "-C", REPO, "archive", rev, "metadata.json", "contents"], check=True,
                                 stdout=subprocess.PIPE).stdout
            subprocess.run(["tar", "-x", "-C", plugin], input=tar, check=True)
        else:
            shutil.copy(os.path.join(REPO, "metadata.json"), plugin)
            shutil.copytree(os.path.join(REPO, "contents"), os.path.join(plugin, "contents"))
        pics = os.path.join(work, "pics")
        os.makedirs(pics)
        subprocess.run(["magick", "-seed", "1", "-size", "2560x1440", "plasma:fractal", "-quality", "90",
                        os.path.join(pics, "0000.jpg")], check=True)
        for i in range(1, PICTURES):
            os.link(os.path.join(pics, "0000.jpg"), os.path.join(pics, "%04d.jpg" % i))
        with concurrent.futures.ThreadPoolExecutor() as pool:
            results = list(pool.map(lambda name: measure(name, plugin, work), SETTINGS))
        for name, (memory, cpu) in zip(SETTINGS, results):
            print("%-50s %4.0f MB  %4.0f ms CPU per change" % (name, memory, cpu))
        print("over the built-in Slideshow: %.0f MB" % (results[2][0] - results[1][0]))


if __name__ == "__main__":
    main()
