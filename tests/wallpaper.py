#!/usr/bin/env python3
"""Runs the wallpaper itself (contents/ui/main.qml) offscreen, one per
monitor in one QML engine as Plasma does, and checks what the logic tests
can't: bindings, loading, crossfading, folder scans, and settings that
spread from one monitor to the others.

Plasma's modules are replaced by the ones in tests/stubs, and the
settings by an object with the entries of main.xml. The pictures are
solid colors, so what a monitor shows can be read from a grab. Each test
runs in a process of its own.

Needs PySide6 built for the system's Qt, and ImageMagick, like
settings-layout.py. The software renderer draws no blur.

    tests/wallpaper.py [name of a test ...]
"""

import json
import os
import subprocess
import sys
import tempfile
import time
import traceback
import warnings
import xml.etree.ElementTree as ElementTree

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)

# x, y, width and height; small, so the pictures load quickly.
TWO = [(0, 0, 320, 180), (320, 0, 320, 180)]
ONE = TWO[:1]

TESTS = {}


def test(screens=TWO, dpr=1):
    def add(f):
        TESTS[f.__name__] = (f, screens, dpr)
        return f
    return add


def settings(values):
    """Settings like the ones Plasma gives a wallpaper: the entries of
    main.xml in its order, each with its default, and the given values."""
    from PySide6.QtGui import QColor
    from PySide6.QtQml import QQmlPropertyMap
    read = {"stringlist": lambda t: [], "int": int, "bool": lambda t: t == "true", "color": QColor, "string": str}
    config = QQmlPropertyMap(None)
    ns = "{http://www.kde.org/standards/kcfg/1.0}"
    for e in ElementTree.parse(os.path.join(REPO, "contents/config/main.xml")).iter(ns + "entry"):
        name = e.get("name")
        default = read[e.get("type").lower()](e.find(ns + "default").text or "")
        config.insert(name, values.get(name, default))
        config.insert(name + "Default", default)
    return config


class Desktop:
    """The monitors, each a window with the wallpaper in it."""

    @staticmethod
    def application():
        from PySide6.QtGui import QGuiApplication
        return QGuiApplication([sys.argv[0]])

    def __init__(self, app, work):
        from PySide6.QtCore import QObject, Slot
        from PySide6.QtQml import QQmlEngine

        class I18n(QObject):
            @Slot(str, str, result=str)
            def i18nd(self, domain, text):
                return text

        class Files(QObject):
            @Slot(int)
            def write(_, i):
                config = self.configs[i]
                self.written.setdefault(i, []).append({k: config.value(k) for k in config.keys()})

        self.app = app
        self.work = work
        self.engine = QQmlEngine()
        self.engine.addImportPath(os.path.join(HERE, "stubs"))
        self.i18n = I18n()
        self.engine.rootContext().setContextObject(self.i18n)
        self.files = Files()
        self.configs = {}
        self.written = {}  # monitor -> its settings at each writeConfig()
        self.monitors = {}
        self.components = []
        self.stamp = 1000
        self.deleted = []  # pictures and folders that warnings may be about

    def plug(self, i, **values):
        """Puts the wallpaper on monitor i."""
        from PySide6.QtCore import QUrl
        from PySide6.QtQml import QQmlComponent, QQmlEngine
        from PySide6.QtQuick import QQuickWindow
        config = settings(values)
        QQmlEngine.setObjectOwnership(config, QQmlEngine.ObjectOwnership.CppOwnership)
        self.configs[i] = config
        main = QQmlComponent(self.engine, QUrl.fromLocalFile(os.path.join(REPO, "contents/ui/main.qml")))
        self.components.append(main)  # PySide deletes what it made along with it
        # Plasma's has one more method, writeConfig().
        with_write = self.engine.evaluate("""(function (map, files, i) {
            return new Proxy(map, { get: function (t, key) {
                return key === "writeConfig" ? function () { files.write(i); }
                     : key === "keys" ? function () { return t.keys(); } : t[key];
            } });
        })""").call([self.engine.newQObject(config), self.engine.newQObject(self.files), i])
        screen = self.app.screens()[i]
        window = QQuickWindow()
        window.setScreen(screen)
        window.setGeometry(screen.geometry())
        window.setColor("black")
        # Plasma too gives it its place and size before its bindings run.
        wall = main.createWithInitialProperties({"configuration": with_write, "parent": window.contentItem(),
                                                 "width": window.width(), "height": window.height()})
        if wall is None:
            raise RuntimeError(main.errorString())
        window.show()
        config.setParent(wall)  # gone with it, as in Plasma
        self.monitors[i] = (window, wall, config)

    def unplug(self, i):
        from shiboken6 import delete
        for obj in reversed(self.monitors.pop(i)[:2]):
            delete(obj)
        self.wait(0.05)

    def start(self, **values):
        """The wallpaper on every monitor, showing its first pictures. The
        slideshow only moves when a test says so."""
        values.setdefault("SlideInterval", 0)
        for i in range(len(self.app.screens())):
            self.plug(i, **values)
        self.until(lambda: self.js("SpanState.scanCompleted !== ''"), "the first scan")
        self.settle()

    def js(self, code, i=None):
        """Evaluates code as if it were in main.qml, on monitor i."""
        from PySide6.QtQml import QQmlExpression, qmlContext
        wall = self.monitors[min(self.monitors) if i is None else i][1]
        expression = QQmlExpression(qmlContext(wall), wall, code)
        value = expression.evaluate()
        if isinstance(value, tuple):
            value = value[0]
        if expression.hasError():
            raise RuntimeError(expression.error().toString())
        return value.toVariant() if hasattr(value, "toVariant") else value

    def wait(self, seconds):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            self.app.processEvents()
            time.sleep(0.002)

    def until(self, condition, what, timeout=10):
        end = time.monotonic() + timeout
        while not condition():
            assert time.monotonic() < end, "timed out waiting for " + what
            self.wait(0.01)

    def busy(self, i):
        return self.js("_scanPending > 0 || pending !== null || layerA.fading || layerB.fading", i)

    def settle(self):
        """Until no scan, loading or crossfade is under way."""
        self.wait(0.05)
        self.until(lambda: not any(self.busy(i) for i in self.monitors), "the pictures")
        self.wait(0.05)

    def change(self, i, wait=True, **values):
        """Settings changed in monitor i's dialog: Plasma writes every key
        in its order, whether it changed or not."""
        self.stamp += 1
        values["ConfigStamp"] = str(self.stamp)
        config = self.monitors[i][2]
        for name in config.keys():
            if not name.endswith("Default") and name != "Command":
                config.insert(name, values.get(name, config.value(name)))
        if wait:
            self.settle()

    def next(self):
        self.js("SpanState.step('next')")
        self.settle()

    def color(self, i, x=0.5, y=0.5):
        """The color a monitor shows at a place, 0 to 1 across and down,
        to the nearest 5 of 255: scaling a picture changes it a little."""
        image = self.monitors[i][0].grabWindow()
        c = image.pixelColor(int(x * (image.width() - 1)), int(y * (image.height() - 1)))
        return "#%02x%02x%02x" % tuple(5 * round(v / 5) for v in (c.red(), c.green(), c.blue()))

    def colors(self):
        return [self.color(i) for i in self.monitors]

    def url(self, name):
        """The URL of work/<name>, as the folder dialog gives it."""
        from PySide6.QtCore import QUrl
        return QUrl.fromLocalFile(os.path.join(self.work, name)).toString(QUrl.ComponentFormattingOption.FullyEncoded)

    def folder(self, name):
        os.makedirs(os.path.join(self.work, name), exist_ok=True)
        return self.url(name)

    def picture(self, name, color, size="320x180", *args):
        """Makes work/<name>, and returns its URL."""
        path = os.path.join(self.work, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        # magick reads more into a name like "100%d?.png".
        made = os.path.join(self.work, "made" + os.path.splitext(name)[1])
        subprocess.run(["magick", "-size", size, "xc:" + color, *args, made], check=True)
        os.replace(made, path)
        return self.url(name)

    def images(self):
        """The individual images the slideshow has found, as names in work/."""
        from PySide6.QtCore import QUrl
        return sorted(os.path.relpath(QUrl(u).toLocalFile(), self.work) for u in self.js("SpanState.singleImages"))


def on_its_side(path):
    """Marks a JPEG as taken with the camera on its side: EXIF orientation
    6, the stored picture's left side is its top."""
    exif = b"Exif\0\0MM\0*\0\0\0\x08\0\x01\x01\x12\0\x03\0\0\0\x01\0\x06\0\0\0\0\0\0"
    with open(path, "rb") as f:
        data = f.read()
    with open(path, "wb") as f:
        f.write(data[:2] + b"\xff\xe1" + (len(exif) + 2).to_bytes(2, "big") + exif + data[2:])


def equal(actual, expected, what=""):
    assert actual == expected, "%s%s, not %s" % (what + ": " if what else "", actual, expected)


RED, GREEN, BLUE = "#ff0000", "#00ff00", "#0000ff"


@test()
def a_picture_on_each_monitor_then_one_across_both(d):
    d.picture("one/a.png", RED)
    d.picture("one/b.png", GREEN)
    d.picture("wide/c.png", BLUE, "320x180", "xc:white", "+append")
    d.start(SinglePaths=[d.folder("one")], SpanPaths=[d.folder("wide")], SlideshowOrder=1)
    equal(d.colors(), [RED, GREEN])
    equal([d.js("loading", i) for i in d.monitors], [False, False])
    d.next()
    equal(d.colors(), [BLUE, "#ffffff"])


@test()
def folders_named_with_characters_of_a_url(d):
    # What FolderListModel lists instead of them: what's before the #, and
    # the folder around "#best".
    d.picture("pics/C/other.png", GREEN)
    d.picture("pics/around.png", GREEN)
    names = ["#best", "100%41", "C# art", "plain", "what?"]
    for name in names:
        d.picture("pics/%s/50%%25 #1?.png" % name, RED)
    d.start(SinglePaths=[d.folder("pics/" + name) for name in names])
    equal(d.images(), ["pics/%s/50%%25 #1?.png" % name for name in names])
    equal(d.colors(), [RED, RED])


@test()
def folders_that_are_missing(d):
    # FolderListModel lists the working directory instead of them, which is
    # the home folder in Plasma.
    d.picture("home/private.png", GREEN)
    os.chdir(os.path.join(d.work, "home"))
    d.picture("one/a.png", RED)
    d.deleted += ["gone"]
    started = time.monotonic()
    d.start(SinglePaths=[d.url("gone"), d.folder("one"), d.url("gone #2")])
    assert time.monotonic() - started < 4, "they held up the others"
    equal(d.images(), ["one/a.png"])
    equal(d.colors(), [RED, RED])
    d.picture("gone #2/b.png", RED)
    d.next()
    equal(d.images(), ["gone #2/b.png", "one/a.png"])


@test(ONE)
def a_folder_that_never_answers(d):
    # One whose name FolderModel doesn't see through.
    d.picture("one/a.png", RED)
    d.folder("C#")
    os.chdir(d.work)
    d.deleted += ["C%23"]
    d.start(SinglePaths=[d.folder("one"), "file:C%23"])
    equal(d.colors(), [RED])


@test()
def settings_reach_the_other_monitor(d):
    d.picture("one/a.png", RED)
    d.picture("two/b.png", GREEN)
    d.start(SinglePaths=[d.folder("one")])
    d.change(1, SinglePaths=[d.folder("two")])
    equal(d.colors(), [GREEN, GREEN])
    # Stored there too, once and whole.
    equal([(w["SinglePaths"], w["ConfigStamp"]) for w in d.written[0]], [([d.folder("two")], str(d.stamp))])
    equal(1 in d.written, False, "Plasma writes the ones of the dialog's monitor")
    # And kept when the monitor they were changed on is gone.
    d.unplug(1)
    d.wait(0.1)
    equal(d.js("SpanState.sharedConfig.SinglePaths.join()"), d.folder("two"))


@test(ONE)
def random_order_starts_with_the_only_image(d):
    # The card dealt is the image the monitor has by its position.
    d.picture("one/a.png", RED)
    d.start(SinglePaths=[d.folder("one")])
    equal(d.colors(), [RED])
    equal(d.js("loading"), False)


@test()
def added_pictures_wait_for_the_next_change(d):
    for i in range(8):
        d.picture("one/i%d.png" % i, "#%02x0000" % (15 * i + 60))
    d.picture("wide/s.png", BLUE, "640x180")
    d.start(SinglePaths=[d.folder("one")], SpanPaths=[d.folder("wide")])
    for i in range(12):
        d.picture("wide/new%d.png" % i, GREEN, "640x180")
        d.picture("one/new%d.png" % i, "#0000%02x" % (15 * i + 60))
        d.js("SpanState.step('next')")
        chosen = [d.js("currentSource", m) for m in d.monitors]
        d.settle()
        equal([d.js("currentSource", m) for m in d.monitors], chosen, "after change %d's scan" % i)
        equal([d.js("front.picture", m) for m in d.monitors], chosen, "on show")
    equal(d.js("SpanState.spanImages.length + SpanState.singleImages.length"), 9 + 24)


@test([(0, 0, 320, 180), (320, 20, 320, 180)])
def a_two_part_picture_covers_a_lower_monitor(d):
    d.picture("wide/a.png", RED, "320x180", "xc:" + GREEN, "+append")
    d.start(SpanPaths=[d.folder("wide")])
    for y in (0, 0.5, 1):
        # At the bezel, and at the top and bottom of both.
        equal([d.color(0, 0.98, y), d.color(1, 0.02, y)], [RED, GREEN], "at height %s" % y)


@test(ONE, dpr=2)
def sharp_on_a_scaled_monitor(d):
    # A checkerboard of the monitor's own pixels, 640x360 of them.
    path = os.path.join(d.work, "one/a.png")
    d.picture("one/a.png", "white")
    subprocess.run(["magick", "-size", "640x360", "pattern:gray50", path], check=True)
    d.start(SinglePaths=[d.folder("one")])

    def neighbors():
        image = d.monitors[0][0].grabWindow()
        equal((image.width(), image.height()), (640, 360))
        return sorted(image.pixelColor(320 + i, 180).red() for i in range(2))

    equal(neighbors(), [0, 255], "scaled and cropped")
    for mode, what in ((0, "scaled"), (1, "keep proportions"), (6, "centered")):
        d.change(0, SlideshowOrder=0, SingleFillMode=mode, SingleBlur=False)
        equal(neighbors(), [0, 255], what)
    # A small picture keeps its size on the monitor.
    d.picture("small/b.png", RED, "160x90")
    d.change(0, SinglePaths=[d.folder("small")], SingleFillMode=6, SingleBlur=False)
    equal([d.color(0, x) for x in (0.2, 0.3, 0.7, 0.8)], ["#000000", RED, RED, "#000000"])


@test(ONE, dpr=2)
def a_centered_picture_on_a_monitor_that_grows(d):
    # Its scaling is lowered, or it gets a higher resolution.
    d.picture("one/a.png", RED, "400x200")
    d.start(SinglePaths=[d.folder("one")], SingleFillMode=6, SingleBlur=False)
    size = "[front.shrunk, front.paintedWidth, front.paintedHeight]"
    equal(d.js(size), [True, 320, 160], "larger than the monitor")
    d.js("root.width = 640; root.height = 360")
    d.until(lambda: d.js("front.width") == 640, "the new size")
    d.settle()
    d.until(lambda: d.js("front.status === Image.Ready"), "the picture")
    equal(d.js(size), [False, 400, 200], "its own size")
    d.js("root.width = 320; root.height = 180")
    d.until(lambda: d.js("front.width") == 320, "the old size")
    d.until(lambda: d.js("front.shrunk && front.status === Image.Ready"), "the picture")
    equal(d.js(size), [True, 320, 160], "and back")


@test()
def photos_taken_on_their_side(d):
    d.picture("one/a.jpg", RED, "300x400", "xc:" + BLUE, "+append")
    on_its_side(os.path.join(d.work, "one/a.jpg"))
    d.start(SinglePaths=[d.folder("one")])
    for mode, what in ((2, "scaled and cropped"), (0, "scaled"), (1, "keep proportions"), (6, "centered")):
        d.change(0, SingleFillMode=mode, SingleBlur=False)
        equal([d.color(0, 0.5, y) for y in (0.05, 0.45, 0.55, 0.95)], [RED, RED, BLUE, BLUE], what)
        if mode in (1, 6):
            equal(d.color(0, 0.2), "#000000", what + ": beside it")
    # As sharp as any other: one pixel or more for each of the monitor's.
    d.change(0, SingleFillMode=2)
    size = d.js("[front.implicitWidth, front.implicitHeight]")
    assert size[0] >= 320 and size[1] >= 180, size
    # A two-part one, stored on its side.
    d.picture("wide/b.jpg", RED, "180x320", "xc:" + BLUE, "-append")
    on_its_side(os.path.join(d.work, "wide/b.jpg"))
    d.change(0, SinglePaths=[], SpanPaths=[d.folder("wide")])
    equal([d.color(0, 0.95), d.color(1, 0.05)], [BLUE, RED])
    equal(d.js("front.geom.stretch"), True)


@test()
def a_picture_left_before_it_is_measured(d):
    d.picture("one/a.png", RED)
    d.picture("wide/b.png", BLUE, "640x180")
    d.start(SinglePaths=[d.folder("one")])
    wide = "file://" + os.path.join(d.work, "wide/b.png")
    # Monitor 0 measures it, and goes back before that is done.
    d.js("loadSource('%s', true); loadSource(currentSource, false)" % wide)
    equal(d.js("Object.keys(SpanState._probing).length"), 0, "claims nobody measures for")
    d.change(0, SinglePaths=[], SpanPaths=[d.folder("wide")])
    equal(d.colors(), [BLUE, BLUE])


@test()
def every_setting_reaches_the_other_monitor(d):
    d.picture("one/a.png", RED, "160x90")
    d.start(SinglePaths=[d.folder("one")], ConfigStamp="1")
    # In main.xml's order the stamp comes before these.
    d.change(1, ShowNextSpannedAction=True, ShowOpenImageAction=False, ShowAdvancedSettings=True)
    equal(d.js("[cfg.ShowNextSpannedAction, cfg.ShowOpenImageAction, cfg.ShowAdvancedSettings]", 0), [True, False, True])


@test()
def a_background_color_outlives_the_monitor_it_was_picked_on(d):
    from PySide6.QtGui import QColor
    d.picture("one/a.png", RED, "160x90")
    values = dict(SinglePaths=[d.folder("one")], SingleFillMode=6, SingleBlur=False, SlideInterval=0)
    d.start(**values)
    d.change(1, SingleColor=QColor("#00ff00"))
    d.unplug(1)
    d.wait(0.1)
    d.plug(1, **values)
    d.settle()
    equal([d.color(i, 0.05, 0.05) for i in d.monitors], [GREEN, GREEN])


@test(ONE)
def a_file_replaced_by_another(d):
    path = os.path.join(d.work, "one/today.png")
    d.picture("one/today.png", RED)
    os.utime(path, (1000, 1000))
    d.start(SinglePaths=[d.folder("one")])
    d.picture("one/today.png", GREEN)
    d.next()
    equal(d.colors(), [GREEN])


@test()
def a_crossfade_does_not_dim(d):
    for i in range(8):
        d.picture("one/%d.png" % i, "white", "160x90")
    d.start(SinglePaths=[d.folder("one")])

    def halfway():
        d.js("SpanState.step('next')")
        d.until(lambda: 0.3 < d.js("front.opacity") < 0.7, "the middle of the fade")
        seen = [d.color(0), d.color(0, 0.1)]
        d.settle()
        return seen

    equal(halfway(), ["#ffffff", "#ffffff"], "scaled and cropped")
    # With a backdrop, the two fade as one picture.
    from PySide6.QtGui import QColor
    for mode in (1, 6):
        d.change(0, SingleFillMode=mode, SingleBlur=False, SingleColor=QColor(RED))
        equal(halfway(), ["#ffffff", RED if mode == 6 else "#ffffff"], "mode %d" % mode)


@test(ONE)
def quick_nexts_recolor_the_desktop_once(d):
    for i in range(6):
        d.picture("one/%d.png" % i, RED)
    d.start(SinglePaths=[d.folder("one")])
    d.js("root.accentColorChanged.connect(function () { SpanState._loggedCounts += '!'; })")
    for i in range(4):
        d.js("SpanState.step('next')")
        d.wait(0.2)
    d.settle()
    equal(d.js("SpanState._loggedCounts").count("!"), 1)
    equal(d.js("front.opacity"), 1)
    equal(d.js("back.picture"), "")


@test(ONE)
def the_first_picture_recolors_the_desktop_too(d):
    d.picture("one/a.png", RED)
    d.plug(0, SinglePaths=[d.folder("one")], SlideInterval=0)
    d.js("root.accentColorChanged.connect(function () { SpanState._loggedCounts += '!'; })")
    d.until(lambda: d.js("front.status") == 1, "the picture")
    d.settle()
    equal(d.js("SpanState._loggedCounts").count("!"), 1)


@test()
def a_monitor_plugged_in_shows_its_picture_at_once(d):
    d.picture("one/a.png", RED)
    values = dict(SinglePaths=[d.folder("one")], SlideInterval=0)
    d.start(**values)
    d.unplug(1)
    d.wait(0.1)
    d.plug(1, **values)
    # Before the geometry is worked out again, 1.5 s later.
    d.until(lambda: d.color(1) == RED, "the picture", 1)


@test()
def a_monitor_that_goes_in_the_middle_of_a_change(d):
    for i in range(4):
        d.picture("one/%d.png" % i, "#%02x0000" % (15 * i + 60))
    d.start(SinglePaths=[d.folder("one")])
    # Before what it left for later runs. A warning fails the test.
    d.js("SpanState.step('next')", 0)
    d.unplug(1)
    d.settle()
    d.js("SpanState.step('next')", 0)
    d.settle()
    assert d.color(0) != "#000000"


@test()
def the_picture_stays_while_it_is_decoded_again(d):
    d.picture("wide/a.jpg", RED, "6000x3375")
    d.picture("one/b.jpg", RED, "6000x3375")
    d.start(SpanPaths=[d.folder("wide")])
    for i, what in enumerate(("a spanned picture", "an individual one")):
        if i == 1:
            d.change(0, SpanPaths=[], SinglePaths=[d.folder("one")])
        loading = 0
        d.js("(function () { front.geom = Object.assign({}, front.geom, { w: front.geom.w * 1.5, h: front.geom.h * 1.5 }); })()")
        while d.js("front.status") != 1:
            loading += 1
            equal(d.color(0), RED, what)
            d.wait(0.002)
        assert loading > 0, "it wasn't decoded again"
        equal(d.color(0), RED, what)


@test()
def without_folders_the_picture_goes(d):
    d.picture("one/a.png", RED)
    d.start(SinglePaths=[d.folder("one")])
    # A folder without images may get some.
    d.change(0, SinglePaths=[d.folder("empty")])
    equal(d.colors(), [RED, RED])
    d.change(0, SinglePaths=[])
    equal(d.colors(), ["#000000", "#000000"])
    d.change(0, SinglePaths=[d.folder("one")])
    equal(d.colors(), [RED, RED])
    # Switched off is the same.
    d.change(0, DisabledPaths=[d.folder("one")])
    equal(d.colors(), ["#000000", "#000000"])
    # And back again before it has faded out.
    d.change(0, DisabledPaths=[])
    d.change(0, wait=False, DisabledPaths=[d.folder("one")])
    d.until(lambda: d.js("front.opacity") < 0.7, "the fade")
    d.change(0, DisabledPaths=[])
    equal(d.colors(), [RED, RED])
    # During the crossfade from another picture.
    d.picture("two/b.png", GREEN)
    d.change(0, wait=False, SinglePaths=[d.folder("two")])
    d.until(lambda: 0.2 < d.js("front.opacity") < 0.8 and d.js("front.fadingIn"), "the crossfade")
    d.change(0, SinglePaths=[])
    equal(d.colors(), ["#000000", "#000000"])
    equal(d.js("[layerA.picture, layerB.picture]"), ["", ""])


@test(ONE)
def colors_go_to_their_own_picture(d):
    red, blue = d.picture("one/a.png", RED), d.picture("one/b.png", BLUE)
    d.start(SinglePaths=[d.folder("one")])
    # The 3 s for the first one are over when its pixels are about to be read.
    d.js("""(function () {
        var late = true;
        colorCanvas.grabChanged.connect(function () {
            if (late) {
                late = false;
                colorRead(null);
                readNextColor();
            }
        });
        SpanState.matchColors = true;
        SpanState.colorsWanted = ['%s', '%s'];
    })()""" % (red, blue))
    d.until(lambda: d.js("Object.keys(SpanState._colors).length") == 2, "the colors")
    equal(d.js("SpanState._colors['%s']" % red), None)
    equal(d.js("SpanState._colors['%s'][0]" % blue), [0, 0, 1])


@test()
def previous(d):
    for i in range(6):
        d.picture("one/%d.png" % i, "#%02x0000" % (15 * i + 60))
    d.picture("wide/s.png", BLUE, "640x180")
    d.start(SinglePaths=[d.folder("one")], SpanPaths=[d.folder("wide")], SlideshowOrder=1)
    equal([d.js("previousAction.visible"), d.js("previousAction.enabled")], [False, False])
    d.change(0, ShowPreviousAction=True, SlideshowOrder=1)
    equal(d.js("previousAction.visible", 1), True)
    seen = [d.colors()]

    def then(code, i=0):
        d.js(code, i)
        d.settle()
        seen.append(d.colors())

    then("nextAction.triggered()")
    then("nextIndividualAction.triggered()", 1)
    equal([seen[2][0] == seen[1][0], seen[2][1] == seen[1][1]], [True, False])
    then("nextSpannedAction.triggered()")
    equal(seen[3], [BLUE, BLUE])
    equal(d.js("previousAction.enabled"), True)
    # From the menu, and as next.sh does it.
    d.js("previousAction.triggered()")
    d.settle()
    equal(d.colors(), seen[2])
    d.monitors[1][2].insert("Command", "previous %d" % (time.time() * 1000 + 1))
    d.settle()
    equal(d.colors(), seen[1])
    # The first turn's pictures are gone since the last scan, and one of
    # them is noticed only once it's to be shown again.
    os.remove(os.path.join(d.work, "one/0.png"))
    d.deleted.append("one/0.png")
    d.js("previousAction.triggered()")
    d.settle()
    equal(d.colors()[1], seen[0][1])
    assert d.colors()[0] not in (seen[0][0], seen[0][1], "#000000"), d.colors()


@test()
def changes_by_itself(d):
    for i in range(6):
        d.picture("one/%d.png" % i, "#%02x0000" % (15 * i + 60))
    d.start(SinglePaths=[d.folder("one")], SlideInterval=1, SlideshowOrder=1)
    tick = d.js("SpanState.tickCount")
    started = time.monotonic()
    d.until(lambda: d.js("SpanState.tickCount") == tick + 3, "three changes")
    took = time.monotonic() - started
    assert 2 < took < 3.5, "three changes in %.1f s" % took
    # Never.
    d.change(0, SlideInterval=0)
    tick, shown = d.js("SpanState.tickCount"), d.colors()
    d.wait(1.5)
    equal([d.js("SpanState.tickCount"), d.colors()], [tick, shown])
    d.next()
    assert d.colors() != shown


@test()
def a_folder_that_gets_its_first_picture_later(d):
    d.start(SinglePaths=[d.folder("one")], SlideInterval=0)
    equal([d.js("loading", i) for i in d.monitors], [False, False])
    equal(d.colors(), ["#000000", "#000000"])
    equal(d.js("[SpanState._emptyRetry.running, SpanState._emptyRetry.interval]"), [True, 30000])
    d.picture("one/a.png", RED)
    d.js("SpanState._emptyRetry.interval = 200")
    d.until(lambda: d.js("SpanState.singleImages.length") == 1, "another scan", 2)
    d.settle()
    equal(d.colors(), [RED, RED])
    equal(d.js("SpanState._emptyRetry.running"), False)


@test()
def without_any_folder_the_splash_screen_goes(d):
    d.start()
    equal([d.js("loading", i) for i in d.monitors], [False, False])
    equal(d.colors(), ["#000000", "#000000"])


@test(ONE)
def pictures_that_can_not_be_loaded(d):
    for name in ("one/a.png", "one/c.png", "wide/e.png"):
        path = os.path.join(d.work, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write("not a picture")
    d.picture("one/b.png", GREEN)
    d.picture("one/d.png", RED)
    d.deleted += ["one/a.png", "one/c.png", "wide/e.png"]
    d.start(SinglePaths=[d.folder("one")], SpanPaths=[d.folder("wide")], SlideshowOrder=1)
    # The first one: nothing to show, and nothing to wait for.
    equal([d.color(0), d.js("loading")], ["#000000", False])
    tries = "(function () { [layerA, layerB].forEach(function (l) { l.sourceChanged.connect(function () {" \
            " if (l.source != '') { SpanState._probing._loads = (SpanState._probing._loads || 0) + 1; } }); }); })()"
    d.js(tries)
    d.next()
    equal(d.color(0), GREEN)
    # Between others: the one before it stays, and isn't tried again at
    # every scan.
    d.next()
    equal([d.color(0), d.js("SpanState._probing._loads"), d.js("pending === null")], [GREEN, 2, True])
    d.js("rescan()")
    d.js("showCurrent()")
    d.settle()
    equal(d.js("SpanState._probing._loads"), 2)
    d.next()
    equal(d.color(0), RED)
    # A spanned one, which can't be measured either.
    d.next()
    equal([d.js("currentSource").split("/")[-1], d.color(0), d.js("pending === null")], ["e.png", RED, True])
    d.next()
    d.next()
    equal(d.color(0), GREEN)


@test()
def commands_from_next_sh(d):
    for i in range(12):
        d.picture("one/%02d.png" % i, "#%02x0000" % (15 * i + 60))
    d.picture("one/12.png", GREEN)
    d.picture("one/13.png", GREEN)
    d.start(SinglePaths=[d.folder("one")], SlideshowOrder=1, Command="next %d" % (time.time() * 1000))
    equal([d.js("SpanState.tickCount"), d.js("cfg.Command.length > 0")], [0, True], "one stored before Plasma started")

    def send(command, i=0):
        """Which monitors changed."""
        before = d.colors()
        d.monitors[i][2].insert("Command", command)
        d.settle()
        return [a != b for a, b in zip(before, d.colors())]

    def now(seconds=0):
        return (time.time() + seconds) * 1000

    first = "next %d" % now()
    equal(send(first), [True, True])
    equal(send(first, 1), [False, False], "copied by Set for all screens")
    equal(send("next %d" % now(-3600)), [False, False], "an old one, copied")
    equal(send("individual %d DP-2" % now()), [False, True])
    equal(send("individual %d DP-1" % now(), 1), [True, False])
    equal(send("previous %d" % now()), [True, False])
    for bad in ("bogus %d" % now(), "next", "next soon", ""):
        equal(send(bad), [False, False], bad)
    d.monitors[0][2].insert("Command", "color %d #00ff00" % now())
    d.until(lambda: d.js("SpanState.searchWanted.length") == 0, "the colors", 20)
    d.settle()
    equal(d.colors(), [GREEN, GREEN])
    # The clock is set back an hour, after the last command and the start.
    d.js("SpanState.lastCommandTime = %d" % now(3600))
    equal(send("next %d" % now()), [True, True])


@test()
def next_on_one_monitor_scans_the_folders(d):
    for i in range(6):
        d.picture("one/%d.png" % i, "#%02x0000" % (15 * i + 60))
    d.start(SinglePaths=[d.folder("one")], SlideshowOrder=1)
    # The next in line goes, and another one comes.
    d.deleted.append("one/2.png")
    os.remove(os.path.join(d.work, "one/2.png"))
    d.picture("one/25.png", GREEN)
    d.js("nextIndividualAction.triggered()", 0)
    d.settle()
    equal(d.images(), ["one/%s.png" % i for i in (0, 1, 25, 3, 4, 5)])
    equal(d.colors(), [GREEN, "#4b0000"])


class Restarts:
    """Plasma's desktop, started and stopped: each time a new engine, and
    with it a new SpanState."""

    def __init__(self, d):
        self.last = d
        self.app = d.app
        self.app.setApplicationName("plasmashell")

    def start(self, wait=True, **values):
        d = self.last
        if d.monitors:
            self.quit()
            new = Desktop(self.app, d.work)
            new.deleted = d.deleted
            self.last = d = new
        # What each monitor starts to load, in order.
        self.loads = []
        values.setdefault("SlideInterval", 0)
        for i in range(len(self.app.screens())):
            d.plug(i, **values)
            d.js("""(function () {
                SpanState._probing._loads = SpanState._probing._loads || [];
                [layerA, layerB].forEach(function (layer) {
                    layer.pictureChanged.connect(function () {
                        if (layer.picture !== "") { SpanState._probing._loads.push(layer.picture); }
                    });
                });
            })()""", i)
        d.until(lambda: d.js("SpanState.scanCompleted !== ''"), "the first scan")
        if wait:
            d.settle()
        return d

    def quit(self):
        """The wallpapers go, and nothing they left for later is run."""
        from shiboken6 import delete
        d = self.last
        for window, wall, _ in d.monitors.values():
            delete(wall)
            delete(window)
        d.monitors = {}
        delete(d.engine)

    def loaded(self):
        return self.last.js("SpanState._probing._loads")

    def file(self):
        return os.path.join(self.last.work, "state/com.github.vasilkalchev.multimonitorslideshow/state.conf")

    def age(self, seconds):
        """As if the file had been written earlier."""
        with open(self.file()) as f:
            text = f.read()
        import re
        with open(self.file(), "w") as f:
            f.write(re.sub(r'(time\\":)(\d+)', lambda m: m[1] + str(int(m[2]) - seconds * 1000), text))


@test()
def the_same_pictures_after_a_restart(d):
    for i in range(8):
        d.picture("one/%d é.png" % i, "#%02x0000" % (15 * i + 60))
    for i in range(3):
        d.picture("wide/%d.png" % i, "#0000%02x" % (30 * i + 120), "640x180")
    plasma = Restarts(d)
    for order in (0, 1):
        folders = dict(SinglePaths=[d.folder("one")], SpanPaths=[d.folder("wide")], SlideshowOrder=order)
        d = plasma.start(**folders)
        kinds = set()
        for step in ("next", "individual", "spanned", "previous", "next"):
            d.js("SpanState.step('%s')" % step)
            d.settle()
            was = d.colors()
            sources = [d.js("currentSource", i) for i in d.monitors]
            kinds.add(d.js("isSpanTurn"))
            written = os.stat(plasma.file()).st_ino
            d = plasma.start(**folders)
            equal(d.colors(), was, "after %s, order %d" % (step, order))
            # Nothing else was loaded on the way, and nothing written.
            equal(sorted(plasma.loaded()), sorted(sources))
            equal(os.stat(plasma.file()).st_ino, written, "the file")
            equal(d.js("SpanState.scanCompleted === SpanState.scanClaim"), True)
        equal(kinds, {True, False})


@test()
def the_rest_of_their_time_after_a_restart(d):
    for i in range(8):
        d.picture("one/%d.png" % i, "#%02x0000" % (15 * i + 60))
    plasma = Restarts(d)
    values = dict(SinglePaths=[d.folder("one")], SlideInterval=60)
    d = plasma.start(**values)
    was = d.colors()
    plasma.age(56)
    d = plasma.start(**values)
    equal(d.colors(), was)
    left = d.js("SpanState._timer.interval")
    assert 1000 <= left <= 4000, left
    tick = d.js("SpanState.tickCount")
    d.until(lambda: d.js("SpanState.tickCount") == tick + 1, "the change")
    equal(d.js("SpanState._timer.interval"), 60000, "a whole interval after that")
    equal(d.js("SpanState._timer.running"), True)
    d.settle()
    was = d.colors()
    # Over: straight to the next ones.
    plasma.age(61)
    d = plasma.start(**values)
    assert not set(d.colors()) & set(was), d.colors()
    equal(len(plasma.loaded()), 2, "pictures loaded")
    equal(d.js("SpanState._timer.interval"), 60000)


@test()
def folders_that_come_back_after_a_restart(d):
    for i in range(6):
        d.picture("drive/one/%d.png" % i, "#%02x0000" % (15 * i + 60))
    plasma = Restarts(d)
    values = dict(SinglePaths=[d.url("drive/one")])
    d = plasma.start(**values)
    was = d.colors()
    drive = os.path.join(d.work, "drive")
    d.deleted.append("drive")
    os.rename(drive, drive + "-away")
    d = plasma.start(**values)
    equal(d.colors(), ["#000000", "#000000"])
    os.rename(drive + "-away", drive)
    d.js("SpanState._emptyRetry.triggered()")
    d.settle()
    equal(d.colors(), was)


@test()
def a_broken_saved_state(d):
    for i in range(6):
        d.picture("one/%d.png" % i, "#%02x0000" % (15 * i + 60))
    d.deleted.append("the saved state can't be used")
    plasma = Restarts(d)
    values = dict(SinglePaths=[d.folder("one")])
    d = plasma.start(**values)
    for text in (b"", b"\0\xff\x80" * 50, b"[General]\nstate=\"{", b"[General]\nstate=@Invalid()\n"):
        with open(plasma.file(), "wb") as f:
            f.write(text)
        d = plasma.start(**values)
        assert "#000000" not in d.colors(), d.colors()
        with open(plasma.file()) as f:
            assert "singles" in f.read(), "saved again"
    # One that can't be opened, in a folder that can't be written to.
    os.chmod(plasma.file(), 0)
    os.chmod(os.path.dirname(plasma.file()), 0o500)
    d = plasma.start(**values)
    assert "#000000" not in d.colors(), d.colors()
    os.chmod(os.path.dirname(plasma.file()), 0o700)


@test()
def the_lock_screen_follows_the_desktop(d):
    from PySide6.QtGui import QColor
    for i in range(6):
        d.picture("one/%d.png" % i, "#%02x0000" % (15 * i + 60), "160x90")
    d.picture("wide/s.png", BLUE, "320x180", "xc:white", "+append")
    d.picture("own/o.png", GREEN)
    plasma = Restarts(d)
    d = plasma.start(SinglePaths=[d.folder("one")], SpanPaths=[d.folder("wide")])
    saved = []

    def note():
        d.settle()
        with open(plasma.file(), "rb") as f:
            saved.append((f.read(), d.colors(), d.color(0, 0.05, 0.05), [d.js("currentSource", i) for i in d.monitors]))

    note()
    for step in ("individual", "spanned", "individual", "previous", "next"):
        d.js("SpanState.step('%s')" % step)
        note()
    d.js("SpanState.nextOn('DP-2')")
    if d.js("isSpanTurn"):
        d.js("SpanState.step('individual')")
    d.change(0, SinglePaths=[d.folder("one")], SpanPaths=[d.folder("wide")], SingleFillMode=6, SingleBlur=False,
             SingleColor=QColor(GREEN))
    note()
    equal(saved[-1][2], GREEN, "the background color")

    def put(data):
        with open(plasma.file() + ".new", "wb") as f:
            f.write(data)
        os.replace(f.name, plasma.file())

    put(saved[0][0])
    d.app.setApplicationName("kscreenlocker_greet")
    plasma.quit()
    lock = Desktop(d.app, d.work)
    lock.deleted = d.deleted
    lock.start = None
    for i in (0, 1):
        lock.plug(i, SinglePaths=[lock.folder("own")], SlideInterval=1)
    lock.settle()
    for data, colors, corner, sources in saved + saved[:1]:
        put(data)
        lock.until(lambda: [lock.js("currentSource", i) for i in lock.monitors] == sources, "the desktop's images", 2)
        lock.settle()
        equal((lock.colors(), lock.color(0, 0.05, 0.05)), (colors, corner))
        # Nothing of its own is running.
        equal(lock.js("[SpanState.singleImages.length, SpanState.spanImages.length, SpanState._history.length, _scanJobs.length]"),
              [0, 0, 0, 0])
        equal(lock.js("[SpanState._timer.running, SpanState._emptyRetry.running, SpanState._saves, loading]"), [False] * 4)
    with open(plasma.file(), "rb") as f:
        equal(f.read(), saved[0][0], "the file")

    # The desktop gets another wallpaper, and then this one again.
    data, colors, _, sources = next(s for s in saved if s[1][0] != s[1][1] and BLUE not in s[1])
    put(data.replace(b'\\"used\\":true', b'\\"used\\":false'))
    lock.until(lambda: lock.js("SpanState.singleImages.length") == 1, "its own slideshow", 2)
    lock.settle()
    equal(lock.colors(), [GREEN, GREEN])
    equal(lock.js("SpanState._timer.running"), True)
    put(data)
    lock.until(lambda: lock.js("SpanState.following"), "the desktop's", 2)
    lock.settle()
    equal(lock.colors(), colors)
    equal(lock.js("SpanState._timer.running"), False)

    # A picture that is gone: another monitor's; all of them: its own.
    lock.deleted.append("/one/")
    put(b"")
    lock.settle()
    os.remove(os.path.join(d.work, "one", sources[0].split("/")[-1]))
    put(data)
    lock.until(lambda: lock.js("currentSource") == sources[1], "the other picture", 2)
    lock.settle()
    equal(lock.colors(), [colors[1]] * 2)
    os.remove(os.path.join(d.work, "one", sources[1].split("/")[-1]))
    put(b"")
    lock.settle()
    put(data)
    lock.settle()
    lock.until(lambda: lock.colors() == [GREEN, GREEN], "its own", 4)


@test()
def the_lock_screen_without_folders_keeps_the_last_images(d):
    for i in range(4):
        d.picture("one/%d.png" % i, "#%02x0000" % (15 * i + 60))
    d.picture("own/o.png", GREEN)
    plasma = Restarts(d)
    d = plasma.start(SinglePaths=[d.folder("one")])
    colors = d.colors()
    plasma.quit()
    with open(plasma.file(), "rb") as f:
        data = f.read().replace(b'\\"used\\":true', b'\\"used\\":false')
    with open(plasma.file(), "wb") as f:
        f.write(data)
    d.app.setApplicationName("kscreenlocker_greet")
    own = d.folder("own")
    for folders, expected in (({}, colors), (dict(SinglePaths=[own], DisabledPaths=[own]), colors),
                              (dict(SinglePaths=[own]), [GREEN, GREEN])):
        lock = plasma.last = Desktop(d.app, d.work)
        for i in (0, 1):
            lock.plug(i, SlideInterval=0, **folders)
        lock.settle()
        lock.wait(0.2)
        equal(lock.colors(), expected, "with %s" % folders)
        plasma.quit()


@test()
def keeping_proportions_decodes_once(d):
    for name, color in (("a", RED), ("b", GREEN), ("c", BLUE)):
        d.picture("one/%s.jpg" % name, color, "1600x1000")
    d.picture("wide/s.jpg", BLUE, "2560x720")
    d.start(SinglePaths=[d.folder("one")], SpanPaths=[d.folder("wide")], SingleFillMode=1, SlideInterval=0)
    # Both layers, before and after a spanned picture.
    for step in ("individual", "individual", "spanned", "individual", "individual"):
        d.js("SpanState.step('%s')" % step)
        d.settle()
        if step == "individual":
            for i in d.monitors:
                equal(d.js("[front.turned, front.implicitWidth <= 320, front.implicitHeight <= 200]", i), [False, True, True])


@test()
def a_first_picture_replaced_before_it_is_loaded(d):
    d.picture("one/a.png", RED)
    d.picture("b.png", GREEN)
    for i in d.monitors or (0, 1):
        d.plug(i, SinglePaths=[d.folder("one")], SlideInterval=0)
    # The load can be over between two looks at it, so the other picture comes
    # by itself: called later as the load starts, it runs before the loaded
    # picture is handled.
    d.js("""(function () {
        function replace() {
            if (pending !== front || front.status !== Image.Loading) {
                console.warn('the first load was over');
            }
            currentSource = '%s';
        }
        function started() {
            pendingChanged.disconnect(started);
            Qt.callLater(replace);
        }
        pendingChanged.connect(started);
    })()""" % d.url("b.png"))
    d.until(lambda: d.js("currentSource") == d.url("b.png") and d.js("pending === null"), "the picture")
    equal([d.color(0), d.js("front.opacity"), d.js("back.picture")], [GREEN, 1, ""], "without a fade")


@test()
def the_lock_screen_without_a_desktop_to_follow(d):
    d.picture("own/o.png", GREEN)
    # What FolderListModel lists when the state's folder isn't there.
    os.chdir(d.work)
    d.app.setApplicationName("kscreenlocker_greet")
    d.start(SinglePaths=[d.folder("own")])
    equal(d.colors(), [GREEN, GREEN])
    equal(d.js("[SpanState.following, SpanState._watching === null]"), [False, True])
    assert not os.path.exists(os.path.join(d.work, "state")), "it wrote something"


# -- running --

def child(name, work, desktop):
    f, screens, dpr = TESTS[name]
    config = os.path.join(work, "screens.json")
    with open(config, "w") as out:
        json.dump({"screens": [{"name": "DP-%d" % (i + 1), "x": x, "y": y, "width": w * dpr, "height": h * dpr,
                                "logicalDpi": 96, "logicalBaseDpi": 96, "dpr": 1}
                               for i, (x, y, w, h) in enumerate(screens)]}, out)
    os.environ["QT_QPA_PLATFORM"] = "offscreen:configfile=" + config
    os.environ["QT_QUICK_BACKEND"] = "software"
    os.environ["QT_SCALE_FACTOR"] = str(dpr)
    os.environ["XDG_STATE_HOME"] = os.path.join(work, "state")
    from PySide6.QtCore import QtMsgType, qInstallMessageHandler
    # QQmlPropertyMap's constructors.
    warnings.simplefilter("ignore", DeprecationWarning)
    problems = []

    def handler(mode, context, message):
        if mode not in (QtMsgType.QtDebugMsg, QtMsgType.QtInfoMsg):
            problems.append(message)
        print("    " + message, file=sys.stderr)

    qInstallMessageHandler(handler)
    d = desktop(desktop.application(), work)
    code = 0
    try:
        f(d)
        problems = [p for p in problems if not any(name in p for name in d.deleted)]
        assert not problems, "warnings: " + "; ".join(problems)
    except Exception:
        traceback.print_exc()
        code = 1
    sys.stdout.flush()
    sys.stderr.flush()
    os._exit(code)  # without taking the engine down in some random order


def main(desktop=Desktop):
    if len(sys.argv) == 4 and sys.argv[1] == "--child":
        child(sys.argv[2], sys.argv[3], desktop)
    failed = 0
    for name in sys.argv[1:] or TESTS:
        with tempfile.TemporaryDirectory(prefix="mms-wallpaper-") as work:
            r = subprocess.run([sys.executable, os.path.abspath(sys.argv[0]), "--child", name, work],
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120)
        failed += r.returncode != 0
        print(("ok    " if r.returncode == 0 else "FAIL  ") + name.replace("_", " "), flush=True)
        if r.returncode != 0:
            print(r.stdout)
    print("\n%d of %d failed" % (failed, len(sys.argv[1:] or TESTS)) if failed else "\nall tests passed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
