#!/usr/bin/env python3
"""Checks the layout of the settings page (contents/ui/config.qml).

Lays the page out offscreen, the way the Desktop Folder Settings dialog
shows it, for several monitor setups, dialog sizes and settings, with the
advanced settings hidden and shown, and checks each layout:

- nothing sticks out of the page, no two controls overlap, and the
  settings keep a margin from the page's sides;
- no control is narrower than its content, and no label is cut off;
- the labels of each column of forms end in line;
- hidden advanced settings can't be seen or reached with Tab;
- showing the advanced settings moves none of the basic ones, and the
  checkbox that shows them only down, under them;
- texts that follow a control (Similar colors, Desktop menu, the update
  check) don't move anything else;
- settings of different groups are the same distance apart, and further
  than those of one group; in two columns, neither has a hole;
- the folders' and images' headers are the same height, the handle
  between them is a line, and the thumbnails fill their view's width
  (what's left over is split between the two sides);
- the layout settles (a layout that keeps moving is a binding loop);
- no QML warnings.

It saves a picture of the main cases, and contact sheets of them, to look
at: a check can't tell whether a layout looks good.

Needs PySide6 built for the system's Qt (Fedora: python3-pyside6; pip's
brings its own Qt, which can't load Plasma's modules), the Plasma desktop's
QML modules, and ImageMagick.

    tests/settings-layout.py [--out DIR] [--setup NAME ...] [--quick]
"""

import argparse
import itertools
import json
import os
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)

# The dialog around the page: its scroll area is the dialog's width minus
# the category list on the left, and its height minus the title and the
# buttons at the bottom; in it, Plasma's own rows (Layout, Wallpaper type)
# come before the page. Measured in the Desktop Folder Settings dialog of
# Plasma 6.8 with Breeze and a 10 pt font.
DIALOG_FRAME = (127, 94)
PLASMA_ROWS = 68

# Dialog sizes: Plasma's smallest (30 by 21 grid units) and default (45
# by 35), then larger ones, wide and short, narrow and tall, and maximized
# on 1080p and 1440p monitors.
SIZES = [(540, 378), (640, 480), (810, 630), (1011, 775), (1180, 840),
         (1400, 700), (900, 1000), (1920, 1040), (2560, 1400)]
# The sizes the text sweeps run at.
SWEEP_SIZES = [(810, 630), (1011, 775), (1400, 700)]
# Every width in this range, to catch the width where the settings go
# from one column to two.
WIDTH_SWEEP = range(700, 1401, 20)

# Monitor setups, as the offscreen platform's screens. The page reads the
# monitors from Qt; the shell's answer (which of them show the wallpaper)
# is given to it as if the shell had answered.
SETUPS = {
    "two": [  # side by side, the smaller one lower, like the docs' pictures
        {"name": "DP-1", "x": 0, "y": 206, "width": 1920, "height": 1080},
        {"name": "DP-2", "x": 1920, "y": 0, "width": 2560, "height": 1440},
    ],
    "one": [
        {"name": "DP-1", "x": 0, "y": 0, "width": 1920, "height": 1080},
    ],
    "three": [
        {"name": "DP-1", "x": 0, "y": 206, "width": 1920, "height": 1080},
        {"name": "DP-2", "x": 1920, "y": 0, "width": 2560, "height": 1440},
        {"name": "HDMI-A-1", "x": 4480, "y": 0, "width": 1280, "height": 720},
    ],
    "stacked": [  # one above the other: a size goes above the map
        {"name": "DP-1", "x": 320, "y": 0, "width": 1920, "height": 1080},
        {"name": "DP-2", "x": 0, "y": 1080, "width": 2560, "height": 1440},
    ],
    "portrait": [
        {"name": "DP-1", "x": 0, "y": 0, "width": 1080, "height": 1920},
        {"name": "DP-2", "x": 1080, "y": 240, "width": 2560, "height": 1440},
    ],
}

# Texts of the advanced settings. Hidden, none of them may show.
ADVANCED_LABELS = ["Desktop menu:", "Similar colors:", "Spanned images:",
                   "Match physical sizes", "Always center on the bezel"]
# The gap between groups of settings, with a 10 pt font.
GROUP_GAP = 12
# The settings that belong together, by their labels.
GROUPS = [["Change every:", "Order:"], ["Positioning:", "Background:"], ["Monitors:"],
          ["Desktop menu:"], ["Similar colors:"], ["Spanned images:"]]
# The version row's texts, shown with the advanced settings, next to their
# checkbox.
VERSION_TEXTS = ["Check for updates", "Try again", "Checking…", "This is the latest version.",
                 "Couldn't reach the KDE Store."]
TOGGLE_TEXT = "Advanced"
ADVANCED_KEY = "cfg_ShowAdvancedSettings"

# Warnings that come from running outside Plasma, not from the page.
BENIGN = [
    "Cannot filter events for objects in a different thread",
    # Said by older Plasma versions; the suite asks for that backend.
    "fallback to QtQuick software backend",
    # Debian has it in plasma-workspace, with the whole desktop. Without it
    # the page can't read its version and leaves it out.
    "Could not find plugin plasma5support/dataengine/plasma_engine_executable",
]


def in_version_row(item):
    t = item["text"]
    return t.startswith("Version ") or t in VERSION_TEXTS or "is out: update" in t


def is_advanced(item):
    t = item["text"]
    return t in ADVANCED_LABELS or in_version_row(item) or t.endswith("″") or t == "unknown"


# -- test folders --

def make_folders(base):
    """Folders of test pictures: a few 16:9 ones, a few 32:9 ones, and
    deeply nested ones with long names."""
    pics = os.path.join(base, "Pictures")
    folders = {
        "wallpapers": os.path.join(pics, "Wallpapers"),
        "ultrawide": os.path.join(pics, "Ultrawide"),
        "long1": os.path.join(pics, "Collected over the years", "Landscapes and seascapes from everywhere"),
        "long2": os.path.join(pics, "Collected over the years", "Cities at night"),
        "long3": os.path.join(pics, "Panoramas", "Mountains, deserts and other wide places"),
    }
    colors = ["#4a6fa5", "#c0563b", "#3f8f5a", "#d9b44a", "#6b4a8f", "#2f2f2f", "#e0e0e0", "#8fb3c9"]
    for key, path in folders.items():
        if os.path.isdir(path):
            continue
        os.makedirs(path)
        wide = key in ("ultrawide", "long3")
        size = "640x180" if wide else "640x360"
        for i, c in enumerate(colors[: (3 if wide else 8)]):
            subprocess.run(["magick", "-size", size, "gradient:" + c + "-black",
                            os.path.join(path, "picture-%d.png" % (i + 1))], check=True)
    return {k: "file://" + v for k, v in folders.items()}


# -- cases --

def profiles(folders, screens):
    """Settings that change the layout, each a dict of cfg_ values and
    other page properties."""
    keys = [s["name"] for s in screens]
    return {
        # The defaults, with a folder of each kind.
        "default": {"settings": {"cfg_SinglePaths": [folders["wallpapers"]],
                                 "cfg_SpanPaths": [folders["ultrawide"]]}},
        # The longest texts and most controls: a background color button,
        # a disabled Similar colors at its widest name, no menu entries,
        # corrected (and so differing) monitor sizes, the longest update
        # text and the error about the other monitors.
        "busy": {"settings": {"cfg_SinglePaths": [folders["wallpapers"]],
                              "cfg_SpanPaths": [folders["ultrawide"]],
                              "cfg_SingleFillMode": 1, "cfg_SingleBlur": False,
                              "cfg_SlideshowOrder": 3, "cfg_SimilarColors": True,
                              "cfg_SimilarColorsStrength": 5,
                              "cfg_ShowOpenImageAction": False, "cfg_ShowNextAction": False,
                              "cfg_MonitorSizes": [k + "=" + str(23.0 + 3.9 * i) for i, k in enumerate(keys)],
                              "cfg_MatchPhysicalSize": False, "cfg_SpanFit": 1,
                              "cfg_SlideInterval": 5430},
                 "props": {"updateState": "newer", "latestVersion": "1.10.0", "showOnState": "failed"}},
        # No spanning folder: the spanned-image settings are grayed out,
        # with the longest note.
        "nospan": {"settings": {"cfg_SinglePaths": [folders["wallpapers"]]}},
        "empty": {"settings": {}},
        "longpaths": {"settings": {"cfg_SinglePaths": [folders["long1"], folders["long2"], folders["wallpapers"]],
                                   "cfg_SpanPaths": [folders["long3"], folders["ultrawide"]],
                                   "cfg_DisabledPaths": [folders["long2"]]}},
    }


SWEEPS = {
    "strength": [{"cfg_SimilarColors": s > 0, "cfg_SimilarColorsStrength": max(1, s)} for s in range(6)],
    "menu": [dict({"cfg_ShowWallpaperHeader": n > 0, "cfg_ShowOpenImageAction": n > 1,
                   "cfg_ShowPreviousAction": n > 2, "cfg_ShowNextAction": n > 3,
                   "cfg_ShowNextIndividualAction": n > 4, "cfg_ShowNextSpannedAction": n > 5}) for n in range(7)],
    "update": [{"_props": {"updateState": s, "latestVersion": "1.10.0"}}
               for s in ["", "busy", "current", "newer", "failed"]],
    "fill": [{"cfg_SingleFillMode": m} for m in [2, 0, 1, 6, 3]],
    "interval": [{"cfg_SlideInterval": s} for s in [0, 15, 900, 5430, 86400]],
}


def scroll_area(dialog):
    return [dialog[0] - DIALOG_FRAME[0], dialog[1] - DIALOG_FRAME[1]]


def build_cases(setup, folders, quick):
    screens = SETUPS[setup]
    shell = [{"id": i + 1, "shown": True, "key": "%d,%d" % (s["x"], s["y"])} for i, s in enumerate(screens)]
    profs = profiles(folders, screens)
    cases = []

    def add(cid, dialog, advanced, prof, extra=None, grab=False, group=None):
        settings = dict(prof.get("settings", {}))
        props = dict(prof.get("props", {}))
        props["shellMonitors"] = shell
        for k, v in (extra or {}).items():
            if k == "_props":
                props.update(v)
            else:
                settings[k] = v
        settings[ADVANCED_KEY] = advanced
        cases.append({"id": cid, "window": scroll_area(dialog), "dialog": list(dialog),
                      "advanced": advanced, "settings": settings, "props": props,
                      "grab": grab, "group": group})

    sizes = SIZES[1:4] if quick else SIZES
    names = ["default", "busy"] if quick else list(profs)
    for dialog, name, adv in itertools.product(sizes, names, [False, True]):
        d = "%dx%d" % dialog
        add("%s/%s/%s/%s" % (setup, d, name, "shown" if adv else "hidden"), dialog, adv, profs[name],
            grab=True, group={"pair": "%s/%s/%s" % (setup, d, name)})
    # The texts change the same controls whatever the monitors are, so one
    # setup, with all of the settings, is enough.
    if not quick and setup == "two":
        for dialog, sweep, adv in itertools.product(SWEEP_SIZES, SWEEPS, [False, True]):
            d = "%dx%d" % dialog
            for i, extra in enumerate(SWEEPS[sweep]):
                add("%s/%s/sweep-%s-%d/%s" % (setup, d, sweep, i, "shown" if adv else "hidden"), dialog, adv,
                    profs["default"], extra, group={"sweep": "%s/%s/%s/%s" % (setup, d, sweep, adv)})
    if not quick:
        for w, name, adv in itertools.product(WIDTH_SWEEP, ["default", "busy"], [False, True]):
            dialog = (w, 800)
            add("%s/w%d/%s/%s" % (setup, w, name, "shown" if adv else "hidden"), dialog, adv, profs[name],
                group={"pair": "%s/w%d/%s" % (setup, w, name)})
    return cases


# -- running the page --

class Child:
    """Runs one monitor setup's cases in this process (its own, since the
    offscreen platform's screens are set when Qt starts)."""

    def __init__(self, setup, cases_file, out_dir, cache_dir, plugin):
        self.setup = setup
        with open(cases_file) as f:
            self.cases = f.read()
        self.out_dir = out_dir
        self.cache_dir = cache_dir
        self.plugin = plugin

    def run(self):
        screens = [dict(s, logicalDpi=96, logicalBaseDpi=96, dpr=1) for s in SETUPS[self.setup]]
        cfg = os.path.join(self.out_dir, "screens-%s.json" % self.setup)
        with open(cfg, "w") as f:
            json.dump({"screens": screens}, f)
        os.environ["QT_QPA_PLATFORM"] = "offscreen:configfile=" + cfg
        os.environ["QT_QUICK_CONTROLS_STYLE"] = "org.kde.desktop"
        os.environ["QT_QPA_PLATFORMTHEME"] = "kde"
        os.environ["QT_QUICK_BACKEND"] = "software"
        os.environ["XDG_CACHE_HOME"] = self.cache_dir

        from PySide6.QtCore import QObject, QUrl, Slot, qInstallMessageHandler
        from PySide6.QtQml import QQmlApplicationEngine
        from PySide6.QtWidgets import QApplication

        def fmt(v):
            if isinstance(v, float) and v.is_integer():
                v = int(v)
            return str(v)

        def subst(text, args):
            for i in range(len(args), 0, -1):
                text = text.replace("%" + str(i), fmt(args[i - 1]))
            return text

        # Plasma gives QML its translation functions; here they only fill
        # in the arguments.
        class I18n(QObject):
            @Slot(str, str, result=str)
            @Slot(str, str, "QVariant", result=str)
            @Slot(str, str, "QVariant", "QVariant", result=str)
            @Slot(str, str, "QVariant", "QVariant", "QVariant", result=str)
            def i18nd(self, domain, text, *args):
                return subst(text, args)

            @Slot(str, str, str, result=str)
            @Slot(str, str, str, "QVariant", result=str)
            @Slot(str, str, str, "QVariant", "QVariant", result=str)
            def i18ndc(self, domain, context, text, *args):
                return subst(text, args)

            # For KDE's own controls: Frameworks 6.13's ColorButton.
            @Slot(str, str, result=str)
            @Slot(str, str, "QVariant", result=str)
            def i18nc(self, context, text, *args):
                return subst(text, args)

            @Slot(str, str, str, "QVariant", result=str)
            @Slot(str, str, str, "QVariant", "QVariant", result=str)
            def i18ndp(self, domain, singular, plural, n, *args):
                return subst(singular if int(n) == 1 else plural, (n,) + args)

        out = sys.stdout

        def handler(mode, context, message):
            for kind in ("RESULT", "BEGIN", "DONE"):
                if message.startswith("MMS-" + kind + " "):
                    out.write(json.dumps({"type": kind, "data": json.loads(message[len(kind) + 5:])}) + "\n")
                    out.flush()
                    return
            if any(b in message for b in BENIGN):
                return
            where = ("%s:%s: " % (context.file, context.line)) if context.file else ""
            out.write(json.dumps({"type": "WARNING", "data": where + message}) + "\n")
            out.flush()

        qInstallMessageHandler(handler)
        app = QApplication([sys.argv[0]])
        app.setApplicationName("mms-settings-layout")
        engine = QQmlApplicationEngine()
        i18n = I18n()
        engine.rootContext().setContextObject(i18n)
        engine.setInitialProperties({
            "pageUrl": QUrl.fromLocalFile(os.path.join(self.plugin, "contents", "ui", "config.qml")),
            "casesJson": self.cases,
            "outDir": self.out_dir,
            "plasmaRows": PLASMA_ROWS,
        })
        engine.load(QUrl.fromLocalFile(os.path.join(HERE, "SettingsHarness.qml")))
        if not engine.rootObjects():
            return 1
        return app.exec()


def run_setup(setup, cases, out_dir, cache_dir, plugin):
    cases_file = os.path.join(out_dir, "cases-%s.json" % setup)
    with open(cases_file, "w") as f:
        json.dump(cases, f)
    proc = subprocess.run([sys.executable, os.path.abspath(__file__), "--child", setup, cases_file,
                           "--out", out_dir, "--cache", cache_dir, "--plugin", plugin],
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=3600)
    results, warnings = {}, {}
    current = None
    loose = []
    for line in proc.stdout.splitlines():
        try:
            msg = json.loads(line)
        except ValueError:
            loose.append(line)
            continue
        if msg["type"] == "BEGIN":
            current = msg["data"]["id"]
        elif msg["type"] == "RESULT":
            results[msg["data"]["id"]] = msg["data"]
        elif msg["type"] == "WARNING":
            warnings.setdefault(current or "(loading)", []).append(msg["data"])
    if proc.returncode != 0 or len(results) != len(cases):
        loose.append("child exited with %d after %d of %d cases" % (proc.returncode, len(results), len(cases)))
        loose.extend(proc.stderr.splitlines()[-20:])
    return results, warnings, loose


# -- checks --

TOL = 0.75  # px: sub-pixel placement isn't a failure
GRID_UNIT = 18  # px, with a 10 pt font


def overlaps(a, b):
    w = min(a["x"] + a["w"], b["x"] + b["w"]) - max(a["x"], b["x"])
    h = min(a["y"] + a["h"], b["y"] + b["h"]) - max(a["y"], b["y"])
    return w > TOL and h > TOL


def name(item):
    return "%s %r" % (item["cls"], item["text"]) if item["text"] else "%s at %s" % (item["cls"], item["path"])


def under(path, parent):
    return path == parent or path.startswith(parent + "/")


def check_case(case, res, setup):
    """Problems with one layout, as strings."""
    problems = []
    if res.get("missing"):
        problems.append("the page has no %s" % ", ".join(res["missing"]))
    if not res["settled"]:
        problems.append("the layout never settled")
    items = res["items"]
    width = res["width"]
    split = next((i for i in items if i["kind"] == "split"), None)
    settings = [i for i in items if i["kind"] != "split"]

    for i in items:
        if i["x"] < -TOL or i["x"] + i["w"] > width + TOL:
            problems.append("%s sticks out of the page: x %.0f to %.0f, page width %.0f"
                            % (name(i), i["x"], i["x"] + i["w"], width))
    margin = res["sideMargin"]
    for i in settings:
        if i["x"] < margin - TOL or i["x"] + i["w"] > res["layoutWidth"] - margin + TOL:
            problems.append("%s is in the margin: x %.0f to %.0f, the settings' room %.0f to %.0f"
                            % (name(i), i["x"], i["x"] + i["w"], margin, res["layoutWidth"] - margin))
    panes = res.get("panes")
    if split is not None and panes:
        heads = panes["headers"]
        if len(set(round(h["h"]) for h in heads)) > 1:
            problems.append("the headers above the folders and images differ in height: %s"
                            % ", ".join("%r %.0f" % (h["text"], h["h"]) for h in heads))
        top = [h for h in heads if abs(h["y"] - min(x["y"] for x in heads)) <= TOL]
        top.sort(key=lambda h: h["x"])
        if len(top) != 2:
            problems.append("%d headers at the top of the folders and images, not 2" % len(top))
        elif top[1]["x"] - (top[0]["x"] + top[0]["w"]) > 1 + TOL:
            problems.append("the handle between the folders and the images is %.0f px wide, not a line"
                            % (top[1]["x"] - (top[0]["x"] + top[0]["w"])))
        g = panes.get("grid")
        given = case["settings"]
        if (given.get("cfg_SinglePaths") or given.get("cfg_SpanPaths")) and not (g and g["count"]):
            problems.append("no thumbnails, though the folder has images")
        if g:
            left = g["x"] - g["viewX"]
            right = g["viewX"] + g["viewW"] - (g["x"] + g["columns"] * g["cellWidth"])
            if right < -TOL or abs(right - left) > 1 + TOL:
                problems.append("the thumbnails leave %.0f px on the left and %.0f px on the right" % (left, right))
    boxes = [i for i in items if i["kind"] in ("control", "label", "split", "separator", "rect")]
    for a, b in itertools.combinations(boxes, 2):
        if under(a["path"], b["path"]) or under(b["path"], a["path"]):
            continue
        if overlaps(a, b):
            problems.append("%s overlaps %s" % (name(a), name(b)))
    for i in settings:
        if i["kind"] == "control" and i["cls"] not in ("Slider", "InlineMessage") and i["fullW"] + TOL < i["iw"]:
            problems.append("%s is %.0f px wide, narrower than its %.0f px" % (name(i), i["fullW"], i["iw"]))
        if i["kind"] == "label" and i["truncated"] and not i["inTile"]:
            problems.append("%s is cut off" % name(i))
        if i["kind"] == "label" and not i["wraps"] and i["fullW"] + TOL < i["iw"]:
            problems.append("%s is %.0f px wide, narrower than its text (%.0f px)" % (name(i), i["fullW"], i["iw"]))

    # The labels of each column of forms end in line.
    buddies = sorted((i for i in settings if i["buddy"] and i["text"]), key=lambda i: i["x"] + i["w"])
    if buddies:
        ends = []
        for b in buddies:
            e = b["x"] + b["w"]
            if not ends or e - ends[-1][-1] > 2 * GRID_UNIT:
                ends.append([e])
            else:
                ends[-1].append(e)
        for group in ends:
            if max(group) - min(group) > TOL:
                labels = [b["text"] for b in buddies if min(group) - TOL <= b["x"] + b["w"] <= max(group) + TOL]
                problems.append("the labels %s end at %s, not in line"
                                % (", ".join(labels), ", ".join("%.1f" % e for e in group)))

    # In two columns, each is stacked on its own: no hole where the other
    # one's basic settings are taller.
    line = next((i for i in settings if i["kind"] == "separator" and i["w"] < 2 and i["h"] > GRID_UNIT), None)
    row = next((i for i in settings if i["text"] == TOGGLE_TEXT), None)
    if res["columns"] == 3 and line and row:
        for side, inside in (("left", lambda i: i["x"] < line["x"]), ("right", lambda i: i["x"] > line["x"])):
            cells = sorted((i for i in settings if i["kind"] in ("control", "label", "rect") and inside(i)
                            and i["cls"] != "InlineMessage" and i["y"] + i["h"] <= row["y"]), key=lambda i: i["y"])
            bottom = cells[0]["y"] + cells[0]["h"] if cells else 0
            for i in cells[1:]:
                if i["y"] - bottom > GRID_UNIT:
                    problems.append("a %.0f px hole above %s in the %s column" % (i["y"] - bottom, name(i), side))
                bottom = max(bottom, i["y"] + i["h"])

    # Groups of settings are GROUP_GAP apart, the settings of one group
    # less than half of that.
    group = {t: n for n, g in enumerate(GROUPS) for t in g}
    columns = [[], []]
    for i in settings:
        if i["buddy"] and i["text"] in group:
            columns[1 if res["columns"] == 3 and line and i["x"] > line["x"] else 0].append(i)
    for labels in columns:
        labels.sort(key=lambda i: i["y"])
        for a, b in zip(labels, labels[1:]):
            space = b["y"] - (a["y"] + a["h"])
            if group[a["text"]] == group[b["text"]]:
                if space > GROUP_GAP / 2:
                    problems.append("%s and %s belong together, but are %.0f px apart" % (a["text"], b["text"], space))
            elif abs(space - GROUP_GAP) > 1 + TOL:
                problems.append("%s and %s are different groups, %.0f px apart, not %d"
                                % (a["text"], b["text"], space, GROUP_GAP))

    # Hidden advanced settings can't be seen; shown, they can.
    toggle = [i for i in settings if i["text"] == TOGGLE_TEXT]
    if not toggle:
        problems.append("no %r checkbox" % TOGGLE_TEXT)
    elif toggle[0]["checked"] != case["advanced"]:
        problems.append("the %r checkbox is %s" % (TOGGLE_TEXT, "ticked" if toggle[0]["checked"] else "not ticked"))
    shown_adv = [i for i in settings if is_advanced(i)]
    if not case["advanced"] and shown_adv:
        problems.append("hidden, these advanced settings show: %s" % ", ".join(name(i) for i in shown_adv))
    if case["advanced"]:
        want = ["Desktop menu:", "Spanned images:"] + (["Similar colors:"] if len(SETUPS[setup]) > 1 else [])
        for t in want:
            if not any(i["text"] == t for i in settings):
                problems.append("shown, the advanced settings have no %r" % t)
    texts = [i["text"] for i in settings]
    for t in ["Change every:", "Positioning:"] + (["Monitors:"] if len(SETUPS[setup]) > 1 else []):
        if t not in texts:
            problems.append("no %r" % t)

    # Tab reaches only what can be seen.
    controls = [i["path"] for i in items if i["kind"] in ("control", "split")]
    for f in (res["hiddenFocus"] if split else []):
        if not any(under(f["path"], c) for c in controls):
            problems.append("Tab reaches %s %r, which can't be seen" % (f["cls"], f["text"]))

    if split is None:
        problems.append("no folders and images")
    return problems


def check_pair(hidden, shown):
    """Showing the advanced settings moves none of the basic ones (all
    that's above their checkbox while they're hidden), and the checkbox
    only down, under them."""
    problems = []
    th = next((i for i in hidden["items"] if i["text"] == TOGGLE_TEXT), None)
    ts = next((i for i in shown["items"] if i["text"] == TOGGLE_TEXT), None)
    if th is None or ts is None:
        return problems
    if abs(th["x"] - ts["x"]) > TOL or abs(th["w"] - ts["w"]) > TOL:
        problems.append("the %r checkbox moves sideways, from x %.0f to %.0f" % (TOGGLE_TEXT, th["x"], ts["x"]))
    below = [i for i in shown["items"] if is_advanced(i) and not in_version_row(i)
             and i["y"] + i["h"] > ts["y"] + TOL]
    if below:
        problems.append("shown, these advanced settings reach below the %r checkbox: %s"
                        % (TOGGLE_TEXT, ", ".join(name(i) for i in below)))
    by_path = {i["path"]: i for i in shown["items"]}
    for i in hidden["items"]:
        if i["y"] + i["h"] > th["y"] + TOL or i["kind"] == "split":
            continue
        j = by_path.get(i["path"])
        if j is None:
            problems.append("%s, a basic setting, goes when the advanced settings show" % name(i))
        elif any(abs(i[k] - j[k]) > TOL for k in ("x", "y", "w", "h")):
            problems.append("%s, a basic setting, moves from %.0f,%.0f %.0fx%.0f to %.0f,%.0f %.0fx%.0f"
                            % (name(i), i["x"], i["y"], i["w"], i["h"], j["x"], j["y"], j["w"], j["h"]))
    return problems


def check_sweep(results):
    """A text that follows a control changes that control alone."""
    problems = []
    base = results[0]
    base_items = {i["path"]: i for i in base["items"]}
    for res in results[1:]:
        for i in res["items"]:
            b = base_items.get(i["path"])
            if b is None:
                continue
            same_text = b["text"] == i["text"]
            keys = ("x", "y", "w", "h") if same_text else ("y", "h")
            if not same_text and i["kind"] == "label" and i["wraps"]:
                continue
            # The preview button follows the Similar colors name.
            if i["text"] == "Preview":
                keys = ("y", "h", "w")
            moved = [k for k in keys if abs(i[k] - b[k]) > TOL]
            if moved:
                problems.append("%s: %s moves (%s) between %s and %s"
                                % (res["id"].split("/")[2], name(i), ", ".join(moved), base["id"], res["id"]))
    return problems


def contact_sheet(out_dir, setup, cases):
    pics = []
    for c in cases:
        if c["grab"] and ("/default/" in c["id"] or "/busy/" in c["id"]):
            p = os.path.join(out_dir, c["id"].replace("/", "_") + ".png")
            if os.path.exists(p):
                pics.append(p)
    if not pics:
        return None
    sheet = os.path.join(out_dir, "sheet-%s.png" % setup)
    subprocess.run(["magick", "montage", "-label", "%t", "-pointsize", "11", "-tile", "4x",
                    "-geometry", "+6+6", "-background", "#888888"] + pics + [sheet], check=False)
    return sheet


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    p.add_argument("--out", help="where the pictures and results go (default: a new temporary folder)")
    p.add_argument("--setup", nargs="*", choices=list(SETUPS), help="monitor setups to run (default: all)")
    p.add_argument("--quick", action="store_true", help="three sizes and two profiles, no sweeps")
    p.add_argument("--plugin", default=REPO, help="the plugin folder to test (default: this repo)")
    p.add_argument("--child", nargs=2, help=argparse.SUPPRESS)
    p.add_argument("--cache", help=argparse.SUPPRESS)
    args = p.parse_args()

    if args.child:
        sys.exit(Child(args.child[0], args.child[1], args.out, args.cache, args.plugin).run())

    # A relative path would end up as the host in the folders' file:// URLs.
    out_dir = os.path.abspath(args.out or tempfile.mkdtemp(prefix="mms-settings-layout-"))
    os.makedirs(out_dir, exist_ok=True)
    work = os.path.join(out_dir, "work")
    folders = make_folders(os.path.join(work, "home"))
    cache = os.path.join(work, "cache")
    os.makedirs(cache, exist_ok=True)

    failed = 0
    report = []
    for setup in args.setup or list(SETUPS):
        cases = build_cases(setup, folders, args.quick)
        t0 = time.time()
        results, warnings, loose = run_setup(setup, cases, out_dir, cache, args.plugin)
        with open(os.path.join(out_dir, "results-%s.json" % setup), "w") as f:
            json.dump(results, f)
        problems = []
        for line in loose:
            problems.append("runner: " + line)
        for cid, ws in warnings.items():
            for w in sorted(set(ws)):
                problems.append("%s: warning: %s" % (cid, w))
        for c in cases:
            r = results.get(c["id"])
            if r is None:
                continue
            for pr in check_case(c, r, setup):
                problems.append("%s: %s" % (c["id"], pr))
        pairs, sweeps = {}, {}
        for c in cases:
            g = c.get("group") or {}
            if "pair" in g and c["id"] in results:
                pairs.setdefault(g["pair"], {})[c["advanced"]] = results[c["id"]]
            if "sweep" in g and c["id"] in results:
                sweeps.setdefault(g["sweep"], []).append(results[c["id"]])
        for key, pr in pairs.items():
            if False in pr and True in pr:
                for x in check_pair(pr[False], pr[True]):
                    problems.append("%s: %s" % (key, x))
        for key, rs in sweeps.items():
            for x in check_sweep(rs):
                problems.append("%s: %s" % (key, x))

        # How much room the images get, hidden and shown.
        rows = []
        for c in cases:
            if "/default/" in c["id"] and c["id"].endswith("/hidden") and c["grab"]:
                h = results.get(c["id"])
                s = results.get(c["id"][: -len("hidden")] + "shown")
                if h and s:
                    def images(r):
                        sp = next((i for i in r["items"] if i["kind"] == "split"), None)
                        return "%4.0f" % sp["h"] if sp else "   -"

                    def scroll(r):
                        return "+%.0f" % (r["implicitHeight"] - r["viewport"][1]) \
                            if r["implicitHeight"] > r["viewport"][1] + TOL else ""

                    rows.append("  %-10s columns %d/%d  images %s / %s px high  %s%s"
                                % ("%dx%d" % tuple(c["dialog"]), h["columns"], s["columns"],
                                   images(h), images(s),
                                   ("scrolls " + scroll(h) + " " if scroll(h) else ""),
                                   ("shown scrolls " + scroll(s) if scroll(s) else "")))
        sheet = contact_sheet(out_dir, setup, cases)
        report.append("== %s: %d cases, %.0f s, %d problems" % (setup, len(cases), time.time() - t0, len(problems)))
        report.append("  dialog       columns     room for the images (hidden / shown)")
        report.extend(rows)
        if sheet:
            report.append("  pictures: %s" % sheet)
        report.extend("  " + x for x in problems)
        failed += len(problems)
        print("\n".join(report[-(len(problems) + len(rows) + 3 + (1 if sheet else 0)):]), flush=True)

    with open(os.path.join(out_dir, "report.txt"), "w") as f:
        f.write("\n".join(report) + "\n")
    print("\n%s; pictures and report in %s" % ("%d problems" % failed if failed else "all checks passed", out_dir))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
