#!/usr/bin/env python3
"""Uses the settings page (contents/ui/config.qml) offscreen as a person
does, with the mouse and the keyboard, and checks what it saves and what
the monitors then show.

The page is loaded as Plasma's dialog loads it: in an engine of its own,
with the settings stored for the dialog's monitor. The monitors run the
real wallpaper, as in wallpaper.py. What the page asks the shell goes
through a dbus-send of this test's, which runs its scripts on stand-ins
for Plasma's desktops. Each test runs in a process of its own.

Needs what settings-layout.py needs, with Plasma's "executable" engine.

    tests/settings-page.py [name of a test ...]
"""

import glob
import json
import os
import sys

import wallpaper
from i18n import translations
from wallpaper import BLUE, GREEN, RED, equal, settings, test

wallpaper.TESTS.clear()
PLUGIN = "com.github.vasilkalchev.multimonitorslideshow"

# Hands the script to the test, and prints its answer as dbus-send does.
DBUS_SEND = """#!/bin/sh
for script; do :; done
name=$(mktemp "$MMS_SHELL/XXXXXX")
printf %s "${script#string:}" > "$name.new" && mv "$name.new" "$name.ask"
# The folder goes with the test, which may end before it answers.
while [ ! -e "$name.answer" ]; do [ -d "$MMS_SHELL" ] || exit 1; sleep 0.01; done
cat "$name.answer"
[ ! -s "$name.answer" ] && exit 1 || exit 0
"""

# What the scripts use of Plasma's desktop scripting. A setting that is at
# its default isn't in the file, and then the one asked with is given.
SCRIPTING = """(function (desktops, script) {
    var out = "";
    desktops.forEach(function (d) {
        d.readConfig = function (key, otherwise) {
            if (JSON.stringify(d.currentConfigGroup) !== '["Wallpaper","%s","General"]') return undefined;
            return key in d.config ? d.config[key] : otherwise;
        };
    });
    new Function("desktops", "desktopsForActivity", "currentActivity", "screenGeometry", "screenCount", "print", script)(
        function () { return desktops; }, function () { return desktops; }, function () { return "now"; },
        function (screen) { return desktops[screen].geometry; }, desktops.length, function (text) { out += text; });
    return [out, desktops.map(function (d) { return d.wallpaperPlugin; })];
})""" % PLUGIN


class Desktop(wallpaper.Desktop):
    @staticmethod
    def application():
        os.environ.update(QT_QUICK_CONTROLS_STYLE="org.kde.desktop", QT_QPA_PLATFORMTHEME="kde")
        from PySide6.QtWidgets import QApplication
        return QApplication([sys.argv[0]])

    def __init__(self, app, work):
        super().__init__(app, work)
        # Said outside Plasma, as in settings-layout.py.
        self.deleted += ["Cannot filter events for objects in a different thread", "fallback to QtQuick software backend",
                         "Could not find plugin plasma5support/dataengine/plasma_engine_executable"]
        self.asked = os.path.join(work, "shell")
        os.makedirs(self.asked)
        with open(os.path.join(work, "dbus-send"), "w") as f:
            f.write(DBUS_SEND)
        os.chmod(f.name, 0o755)
        os.environ.update(PATH=work + ":" + os.environ["PATH"], MMS_SHELL=self.asked,
                          XDG_CACHE_HOME=os.path.join(work, "cache"))
        self.answers = True  # the shell does
        self.stored = {}  # settings of monitors without the wallpaper

    def shell(self, script):
        from PySide6.QtGui import QColor
        from PySide6.QtQml import QJSEngine
        desktops = []
        for i, screen in enumerate(self.app.screens()):
            g = screen.geometry()
            config = {}
            if i in self.monitors:
                live = self.monitors[i][2]
                for k in live.keys():
                    v = live.value(k)
                    if not k.endswith("Default") and v != live.value(k + "Default"):
                        config[k] = "%d,%d,%d" % v.getRgb()[:3] if isinstance(v, QColor) else v
            desktops.append({"id": i + 1, "screen": i, "geometry": {"x": g.x(), "y": g.y()}, "config": config,
                             "wallpaperPlugin": PLUGIN if i in self.monitors else "org.kde.image"})
        engine = QJSEngine()
        result = engine.evaluate(SCRIPTING).call([engine.evaluate("(" + json.dumps(desktops) + ")"), script])
        assert not result.isError(), result.toString()
        out, plugins = result.toVariant()
        for i, plugin in enumerate(plugins):
            if plugin == PLUGIN and i not in self.monitors:
                self.plug(i, **self.stored.get(i, {}))
            elif plugin != PLUGIN and i in self.monitors:
                self.unplug(i)
        return out

    def wait(self, seconds):
        for ask in glob.glob(os.path.join(self.asked, "*.ask")) if self.answers is not None else []:
            with open(ask) as f:
                script = f.read()
            os.remove(ask)
            answer = ask[:-len("ask")] + "answer"
            with open(answer + ".new", "w") as f:
                if self.answers:
                    f.write('method return sender=:1.2 -> destination=:1.3\n   string "%s"\n' % self.shell(script))
            os.rename(f.name, answer)
        super().wait(seconds)

    def dialog(self, i, wait=True, module=None):
        """Monitor i's dialog, with the plugin as its wallpaper type."""
        page = Page(self, i, module)
        self.until(lambda: page.window.isActive() and page.js("settingsGrid.width") > 0, "the page")
        if wait:
            self.until(lambda: page.js("shellAnswered"), "the shell's answer")
        self.wait(0.2)
        return page

    def folders(self):
        """The folders each monitor uses, by name."""
        return [[p.split("/")[-1] for p in m[2].value("SinglePaths")] for m in self.monitors.values()]


class Page:
    def __init__(self, desktop, i, module=None):
        from PySide6.QtCore import QUrl
        from PySide6.QtQml import QQmlComponent, QQmlEngine
        from PySide6.QtQuick import QQuickWindow
        self.desktop = desktop
        self.monitor = i
        self.config = desktop.monitors[i][2] if i in desktop.monitors else settings(desktop.stored.get(i, {}))
        self.engine = QQmlEngine()
        self.i18n = translations()
        self.engine.rootContext().setContextObject(self.i18n)
        self.engine.rootContext().setContextProperty("dialogDesktop", i + 1)
        self.engine.addImportPath(os.path.join(wallpaper.HERE, "stubs"))
        self.component = QQmlComponent(
            self.engine, QUrl.fromLocalFile(os.path.join(wallpaper.REPO, "contents/ui/config.qml")))
        properties = {"cfg_" + k: self.config.value(k) for k in self.config.keys() if not k.startswith("Command")}
        self.item = self.component.createWithInitialProperties(dict(properties, configDialog=module or desktop.app))
        if self.item is None:
            raise RuntimeError(self.component.errorString())
        self.window = QQuickWindow()
        self.window.resize(1100, 900)
        self.item.setParentItem(self.window.contentItem())
        self.item.setSize(self.window.size())
        self.window.setColor(self.js("Kirigami.Theme.backgroundColor"))  # the dialog's
        self.window.show()
        self.window.requestActivate()

    def js(self, code):
        from PySide6.QtQml import QQmlExpression, qmlContext
        expression = QQmlExpression(qmlContext(self.item), self.item, code)
        value = expression.evaluate()
        value = value[0] if isinstance(value, tuple) else value
        if expression.hasError():
            raise RuntimeError(expression.error().toString())
        return value.toVariant() if hasattr(value, "toVariant") else value

    def click(self, item):
        """Clicks the middle of an item, given as code."""
        from PySide6.QtCore import QPoint, Qt
        from PySide6.QtTest import QTest
        x, y = self.js("(function (i) { const p = i.mapToItem(null, i.width / 2, i.height / 2); return [p.x, p.y]; })(%s)" % item)
        QTest.mouseClick(self.window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, QPoint(int(x), int(y)))
        self.desktop.wait(0.05)

    def type(self, text):
        """Types text, a key at a time; \\t and \\n are Tab and Return."""
        from PySide6.QtCore import Qt
        from PySide6.QtTest import QTest
        for c in text:
            QTest.keyClick(self.window, {"\t": Qt.Key.Key_Tab, "\n": Qt.Key.Key_Return}.get(c, c))
            self.desktop.wait(0.02)

    def press(self, key, times=1):
        from PySide6.QtCore import Qt
        from PySide6.QtTest import QTest
        for _ in range(times):
            QTest.keyClick(self.window, getattr(Qt.Key, "Key_" + key))
            self.desktop.wait(0.02)

    def accessible(self, item):
        """What a screen reader gets for an item, given as code: its role,
        its name and whether it is ticked."""
        from PySide6.QtGui import QAccessible
        i = QAccessible.queryAccessibleInterface(self.js(item))
        return i.role().name, i.text(QAccessible.Text.Name), bool(i.state().checked)

    def select_all(self):
        from PySide6.QtCore import Qt
        from PySide6.QtTest import QTest
        QTest.keyClick(self.window, Qt.Key.Key_A, Qt.KeyboardModifier.ControlModifier)

    def apply(self):
        """As the dialog does: the page's own part, then every cfg_ value
        in main.xml's order, on a monitor that gets the wallpaper by then."""
        self.js("saveConfig()")
        values = {k: self.item.property("cfg_" + k) for k in self.config.keys()
                  if not k.endswith("Default") and k != "Command"}
        if self.monitor not in self.desktop.monitors:
            self.desktop.plug(self.monitor, **self.desktop.stored.get(self.monitor, {}))
            self.config = self.desktop.monitors[self.monitor][2]
        for name, value in values.items():
            self.config.insert(name, value)
        self.desktop.settle()


# -- one set of settings --

def two_monitors_one_with_the_wallpaper(d, **values):
    d.picture("one/a.png", RED)
    d.picture("one/b.png", RED)
    d.picture("two/c.png", GREEN)
    d.plug(0, **dict(dict(SinglePaths=[d.folder("one")], SlideInterval=0, ConfigStamp="1700000000000"), **values))
    d.settle()


@test()
def a_monitor_that_gets_the_wallpaper(d):
    from PySide6.QtGui import QColor
    two_monitors_one_with_the_wallpaper(d, MonitorSizes=["DP-1=24.0", "Make, Inc. \"X\"=27.0"], SingleFillMode=1,
                                        SingleBlur=False, SingleColor=QColor(BLUE), DisabledPaths=["file:///gone, too"])
    page = d.dialog(1)
    page.click("advancedCheck")
    equal(page.js("cfg_ShowAdvancedSettings"), True)
    page.apply()
    equal(d.folders(), [["one"], ["one"]])
    equal(d.colors(), [RED, RED])
    for m in d.monitors.values():
        equal([m[2].value(k) for k in ("ShowAdvancedSettings", "MonitorSizes", "SingleFillMode", "SingleBlur", "DisabledPaths")],
              [True, ["DP-1=24.0", "Make, Inc. \"X\"=27.0"], 1, False, ["file:///gone, too"]])
        equal(QColor(m[2].value("SingleColor")).name(), BLUE)


@test()
def a_monitor_that_gets_the_wallpaper_again(d):
    two_monitors_one_with_the_wallpaper(d)
    d.stored[1] = {"SinglePaths": [d.folder("two")], "ConfigStamp": "1600000000000", "ShowNextAction": False}
    page = d.dialog(1)
    equal(page.js("cfg_SinglePaths.length === 1 && cfg_SinglePaths[0].endsWith('/one')"), True)
    page.apply()
    equal([m[2].value("ConfigStamp") for m in d.monitors.values()], ["1700000000000"] * 2, "without an edit")
    page.click("advancedCheck")
    page.apply()
    equal(d.folders(), [["one"], ["one"]])
    equal([m[2].value("ShowNextAction") for m in d.monitors.values()], [True, True])


@test()
def an_edit_before_the_shell_answers(d):
    two_monitors_one_with_the_wallpaper(d)
    d.answers = None
    page = d.dialog(1, wait=False)
    page.click("advancedCheck")
    page.js("setPaths(true, ['%s'])" % d.folder("two"))
    d.answers = True
    d.until(lambda: page.js("shellAnswered"), "the shell's answer")
    page.apply()
    equal(d.folders(), [["one"], ["one"]])
    equal([m[2].value("ShowAdvancedSettings") for m in d.monitors.values()], [True, True])
    equal([[p.split("/")[-1] for p in m[2].value("SpanPaths")] for m in d.monitors.values()], [["two"], ["two"]])


@test()
def without_an_answer_the_other_monitor_wins(d):
    two_monitors_one_with_the_wallpaper(d)
    d.answers = False
    page = d.dialog(1, wait=False)
    d.wait(0.3)
    for _ in range(3):
        page.click("advancedCheck")
    page.apply()
    equal(d.folders(), [["one"], ["one"]])
    # On a monitor that has the wallpaper, edits count.
    page = d.dialog(0, wait=False)
    page.js("setPaths(false, ['%s'])" % d.folder("two"))
    page.apply()
    equal(d.folders(), [["two"], ["two"]])


@test()
def the_first_monitor_of_all(d):
    d.picture("two/c.png", GREEN)
    page = d.dialog(0)
    page.js("setPaths(false, ['%s'])" % d.folder("two"))
    page.apply()
    equal([d.folders(), d.colors()], [[["two"]], [GREEN]])
    equal(float(d.monitors[0][2].value("ConfigStamp")) > 1.7e12, True)


@test()
def the_first_monitor_of_all_without_an_answer(d):
    d.answers = False
    d.picture("one/a.png", RED)
    d.picture("two/c.png", GREEN)
    page = d.dialog(0, wait=False)
    for folder, color in (("two", GREEN), ("one", RED)):
        page.js("setPaths(false, ['%s'])" % d.folder(folder))
        page.apply()
        equal([d.folders(), d.colors()], [[[folder]], [color]])


@test()
def two_dialogs_open_at_once(d):
    two_monitors_one_with_the_wallpaper(d)
    d.plug(1, SinglePaths=[d.folder("one")], SlideInterval=0, ConfigStamp="1700000000000")
    d.settle()
    left, right = d.dialog(0), d.dialog(1)
    left.js("setPaths(false, ['%s'])" % d.folder("two"))
    d.wait(0.01)  # stamps are in ms
    right.js("setMonitorSize({ key: 'X', reported: 20 }, 25)")  # not applied yet
    left.apply()
    d.until(lambda: right.js("cfg_SinglePaths[0].endsWith('/two')"), "the other's folders")
    equal(right.js("cfg_MonitorSizes[0]"), "X=25.0", "its own edit stays")
    right.apply()
    equal(d.folders(), [["two"], ["two"]])
    equal([m[2].value("MonitorSizes") for m in d.monitors.values()], [["X=25.0"]] * 2)
    # Put back right after Apply, before the page hears of it.
    left.js("setPaths(false, ['%s'])" % d.folder("one"))
    left.apply()
    left.js("setPaths(false, ['%s'])" % d.folder("two"))
    d.wait(3.5)
    d.wait(0.5)
    left.apply()
    equal(d.folders(), [["two"], ["two"]])


# -- what is typed --

@test()
def times_typed_in_change_every(d):
    two_monitors_one_with_the_wallpaper(d)
    page = d.dialog(0, wait=False)
    # A plain number is minutes, whatever the list completes it to.
    wanted = {"1": 60, "2": 120, "3": 180, "4": 240, "6": 360, "12": 720, "15": 900, "24": 1440, "45": 2700,
              "15 s": 15, "2h": 7200, "1h 30m": 5400, "ne": 0}
    for end in "\t\n":
        for text, seconds in wanted.items():
            page.js("cfg_SlideInterval = 77")
            page.click("intervalCombo.contentItem")
            page.select_all()
            page.type(text + end)
            d.wait(0.02)
            equal(page.js("cfg_SlideInterval"), seconds, "%r and %r" % (text, end))
            equal(page.js("intervalCombo.editText"), page.js("intervalText(%d)" % seconds))
            equal(page.js("intervalCombo.currentIndex"), page.js("intervalPresets.indexOf(%d)" % seconds))
    # Something else than a time changes nothing.
    page.click("intervalCombo.contentItem")
    page.select_all()
    page.type("soon\n")
    equal([page.js("cfg_SlideInterval"), page.js("intervalCombo.editText")], [0, "Never"])


@test()
def a_time_picked_from_the_list(d):
    from PySide6.QtCore import Qt
    from PySide6.QtTest import QTest
    two_monitors_one_with_the_wallpaper(d)
    page = d.dialog(0, wait=False)
    # After typing something, too.
    for typed in ("", "15"):
        page.js("cfg_SlideInterval = 900")
        page.click("intervalCombo.contentItem")
        page.select_all()
        page.type(typed)
        page.js("intervalCombo.popup.open()")
        d.wait(0.3)
        page.js("intervalCombo.incrementCurrentIndex()")
        picked = page.js("intervalCombo.highlightedIndex")
        QTest.keyClick(page.window, Qt.Key.Key_Return)
        d.wait(0.3)
        equal(page.js("cfg_SlideInterval"), page.js("intervalPresets[%d]" % picked), "after typing %r" % typed)


def item(condition):
    """Code for the page's first item i, in reading order, that meets a condition."""
    return """(function find(i) {
        if (i.visible && (%s)) return i;
        for (let k = 0; k < i.children.length; k++) { const f = find(i.children[k]); if (f) return f; }
        return null;
    })(root)""" % condition


SIZE_BUTTON = item('i.toString().startsWith("SizeButton") && i.index === %d')


@test()
def a_monitor_size_that_is_typed(d):
    two_monitors_one_with_the_wallpaper(d, ShowAdvancedSettings=True)
    page = d.dialog(0, wait=False)
    ends = [("\n", "27", 27), ("\t", "31,5", 31.5), ("", "24.5\"", 24.5), ("\n", "2", 5), ("\n", "999", 150)]
    for end, text, size in ends:
        page.click(SIZE_BUTTON % 1)
        d.until(lambda: page.js("sizePopup.opened"), "the popup")
        d.wait(0.05)
        # What's there is selected.
        before = page.js("cfg_MonitorSizes.join()")
        page.type(text)
        equal([page.js("sizePopup.opened"), page.js("sizeField.text"), page.js("cfg_MonitorSizes.join()")],
              [True, text, before], "typing")
        page.type(end)
        if end:
            equal([page.js("sizePopup.opened"), page.js("sizeField.text")], [True, "%.1f″" % size])
        page.js("sizePopup.close()")
        d.until(lambda: not page.js("sizePopup.visible"), "the popup to close")
        equal(page.js("cfg_MonitorSizes.join()"), "DP-2=%.1f" % size, "typed %r" % text)
    # The other monitor's own size is there. Leaving it, or an empty field,
    # changes nothing.
    stamp = page.js("cfg_ConfigStamp")
    page.click(SIZE_BUTTON % 0)
    d.until(lambda: page.js("sizePopup.opened"), "the popup")
    equal(page.js("sizeField.text"), page.js("inchesText(monitors[0].reported)"))
    page.js("sizeField.clear()")
    page.js("sizePopup.close()")
    d.until(lambda: not page.js("sizePopup.visible"), "the popup to close")
    equal([page.js("cfg_ConfigStamp"), page.js("cfg_MonitorSizes.join()")], [stamp, "DP-2=150.0"])
    # Back to the reported size.
    page.click(SIZE_BUTTON % 1)
    d.until(lambda: page.js("sizePopup.opened"), "the popup")
    page.click("sizeReset")
    equal([page.js("sizePopup.opened"), page.js("cfg_MonitorSizes.join()")], [True, ""])
    equal(page.js("sizeField.text"), page.js("inchesText(monitors[1].reported)"))
    if os.environ.get("MMS_GRAB"):
        page.window.grabWindow().save(os.environ["MMS_GRAB"])


# -- the other controls --

MONITOR = item("i.tickable !== undefined && i.modelData.connector === 'DP-%d'")
FOLDER_TICK = item("i.onToggled && i.parent.parent.folderEnabled !== undefined && i.parent.parent.index === %d")


@test()
def monitors_put_in_and_taken_out(d):
    d.app.setApplicationName("plasmashell")
    two_monitors_one_with_the_wallpaper(d)
    page = d.dialog(0)
    d.until(lambda: page.js(MONITOR % 2 + ".tickable"), "the monitors")
    page.js("root.configurationChanged.connect(() => { root.updateState += '!'; })")
    equal(page.accessible(MONITOR % 1), ("CheckBox", page.js("monitors[0].name"), True))
    equal(page.accessible(MONITOR % 2), ("CheckBox", page.js("monitors[1].name"), False))
    # This dialog's own stays in.
    page.click(MONITOR % 1)
    equal([page.js(MONITOR % 1 + ".shown"), page.js("updateState")], [True, ""])
    page.click(MONITOR % 2)
    equal([page.js(MONITOR % 2 + ".shown"), page.js("updateState")], [True, "!"], "Apply is on")
    equal(page.accessible(MONITOR % 2)[2], True)
    equal(list(d.monitors), [0], "before Apply")
    page.apply()
    d.until(lambda: len(d.monitors) == 2 and page.js("showOnState") == "", "the other monitor")
    d.settle()
    equal([d.folders(), d.colors()], [[["one"], ["one"]], [RED, RED]])
    # With the keyboard.
    reached = []
    page.window.requestActivate()
    d.until(lambda: page.window.isActive(), "the page")
    page.js("intervalCombo.forceActiveFocus()")
    for _ in range(12):
        page.press("Tab")
        reached += [i for i in (1, 2) if page.js(MONITOR % i + ".activeFocus")]
        if 2 in reached:
            break
    equal(reached, [2], "reached with Tab")
    equal(page.js(MONITOR % 2 + ".border.width"), 2)
    if os.environ.get("MMS_GRAB"):
        page.window.grabWindow().save(os.environ["MMS_GRAB"])
    d.until(lambda: page.js("shellEntry('320,0').shown"), "the shell's new answer")
    page.press("Space")
    equal([page.js(MONITOR % 2 + ".shown"), page.js(MONITOR % 2 + ".activeFocus")], [False, True])
    page.press("Space", 2)
    page.apply()
    d.until(lambda: len(d.monitors) == 1, "the other monitor to go")


@test()
def names_for_screen_readers(d):
    two_monitors_one_with_the_wallpaper(d, ShowAdvancedSettings=True)
    page = d.dialog(0)
    equal(page.accessible(FOLDER_TICK % 0), ("CheckBox", "Use one in the slideshow", True))
    equal(page.accessible("strengthSlider")[:2], ("Slider", "Similar colors"))
    for combo, name in (("intervalCombo", "Change every"), ("intervalCombo.contentItem", "Change every"), ("orderCombo", "Order"),
                        ("fillCombo", "Positioning"), ("backgroundCombo", "Background")):
        equal(page.accessible(combo)[1], name)
    for i in (0, 1):
        name = page.accessible(SIZE_BUTTON % i)[1]
        assert page.js("monitors[%d].name" % i) in name and page.js("inchesText(monitors[%d].inches)" % i) in name, name
    # In System Settings there's nothing to click.
    equal(page.accessible(MONITOR % 1)[0], "StaticText")


@test()
def every_control_saves(d):
    two_monitors_one_with_the_wallpaper(d, ShowAdvancedSettings=True, SpanPaths=[d.folder("two")],
                                        MonitorSizes=["DP-2=40.0"])
    d.plug(1, **{k: d.monitors[0][2].value(k) for k in d.monitors[0][2].keys() if not k.endswith("Default")})
    d.settle()
    page = d.dialog(0)

    def key(item, *keys):
        page.js(item + ".forceActiveFocus()")
        for k in keys:
            page.press(k)

    one, two = d.folder("one"), d.folder("two")
    match, center, entry = (item("i.text === '%s'" % t) for t in (
        "Match physical sizes", "Always center on the bezel", "Next Spanned"))
    steps = [
        (lambda: key("fillCombo", "Down"), dict(SingleFillMode=0)),
        (lambda: key("fillCombo", "Down"), dict(SingleFillMode=1)),
        (lambda: key("backgroundCombo", "Down"), dict(SingleBlur=False)),
        (lambda: page.js("colorButton.accepted('#0000ff')"), dict(SingleColor=BLUE)),
        (lambda: key("strengthSlider", "Right"), dict(SimilarColors=True, SimilarColorsStrength=1)),
        (lambda: key("strengthSlider", "Right"), dict(SimilarColors=True, SimilarColorsStrength=2)),
        (lambda: key("strengthSlider", "Left", "Left"), dict(SimilarColors=False, SimilarColorsStrength=1)),
        (lambda: page.click(center), dict(SpanFit=1)),
        (lambda: page.click(center), dict(SpanFit=0)),
        (lambda: page.click(match), dict(MatchPhysicalSize=False)),
        (lambda: key("orderCombo", "Down", "Down"), dict(SlideshowOrder=2)),
        (lambda: page.click(FOLDER_TICK % 0), dict(DisabledPaths=[one])),
        (lambda: page.click(FOLDER_TICK % 0), dict(DisabledPaths=[])),
        (lambda: page.js("singleFolders.pathsEdited(['%s', '%s'])" % (one, two)), dict(SinglePaths=[one], SpanPaths=[two])),
        (lambda: page.js("setFolderEnabled('%s', false); spanFolders.pathsEdited([])" % two), dict(SpanPaths=[], DisabledPaths=[])),
        (lambda: page.click("advancedCheck"), dict(ShowAdvancedSettings=False)),
        (lambda: page.click("advancedCheck"), dict(ShowAdvancedSettings=True)),
    ]
    from PySide6.QtGui import QColor
    for i, (step, changes) in enumerate(steps):
        before = page.js("cfg_ConfigStamp")
        d.wait(0.01)
        step()
        assert int(page.js("cfg_ConfigStamp")) > int(before), "step %d made no stamp" % i
        page.apply()
        for m in d.monitors:
            got = {k: d.monitors[m][2].value(k) for k in changes}
            equal({k: QColor(v).name() if k == "SingleColor" else v for k, v in got.items()}, changes,
                  "step %d on monitor %d" % (i, m))
    # The entries of the desktop's menu.
    before = page.js("cfg_ConfigStamp")
    page.click("menuButton")
    d.until(lambda: page.js("menuPopup.opened"), "the menu's entries")
    page.click(entry.replace("(root)", "(menuPopup.contentItem)"))
    equal([page.js("cfg_ShowNextSpannedAction"), page.js("cfg_ConfigStamp") > before], [True, True])
    page.js("menuPopup.close()")
    # Defaults.
    stamp = page.js("cfg_ConfigStamp")
    page.js("cfg_SinglePaths = []; cfg_ConfigStamp = ''")
    assert int(page.js("cfg_ConfigStamp")) > 1700000000000, page.js("cfg_ConfigStamp")
    page.apply()
    equal(d.folders(), [[], []])


@test()
def a_background_color_that_is_cancelled(d):
    two_monitors_one_with_the_wallpaper(d, SingleFillMode=1, SingleBlur=False)
    page = d.dialog(0)
    dialog = "Array.from(colorButton.resources).find(o => o.selectedColor !== undefined)"
    page.js(dialog + ".selectedColor = '#2a7f7f'")  # a click in the palette
    equal(page.js("String(colorButton.color)"), "#2a7f7f")
    page.js(dialog + ".rejected()")
    equal(page.js("[String(colorButton.color), String(cfg_SingleColor)]"), ["#000000", "#000000"])
    page.js(dialog + ".selectedColor = '#0000ff'")
    page.js(dialog + ".accepted()")
    equal(page.js("[String(colorButton.color), String(cfg_SingleColor)]"), [BLUE, BLUE])


@test()
def the_menus_entries_with_the_keyboard(d):
    two_monitors_one_with_the_wallpaper(d, ShowAdvancedSettings=True)
    page = d.dialog(0)
    page.js("menuButton.forceActiveFocus(Qt.TabFocusReason)")
    page.press("Space")
    d.until(lambda: page.js("menuPopup.opened"), "the menu's entries")
    entries = page.js("menuEntries.map(e => e.key)")
    at = "[menuChecks.focusIndex(), menuChecks.itemAt(menuChecks.focusIndex()).visualFocus]"
    equal(page.js(at), [0, True], "the first entry, and it shows")
    page.press("Up")
    equal(page.js(at), [0, True], "nothing above it")
    page.press("Down", 2)
    equal(page.js(at), [2, True], "two down")
    page.press("Up", 2)
    equal(page.js(at), [0, True], "and up")
    before = page.js("root['cfg_%s']" % entries[1])
    page.press("Tab")
    page.press("Space")
    equal(page.js("menuEntries.map(e => root['cfg_' + e.key])")[1], not before, "the second entry")
    reached = []
    for _ in entries:
        reached.append(page.js("menuEntries.findIndex((e, i) => menuChecks.itemAt(i).activeFocus)"))
        page.press("Tab")
    equal(sorted(reached), list(range(len(entries))), "reached with Tab")
    page.press("Escape")
    d.until(lambda: not page.js("menuPopup.visible"), "the popup to close")
    equal(page.js("[menuButton.activeFocus, menuButton.visualFocus]"), [True, True], "back at the button")
    # Nothing needs to show where the keyboard is when only the mouse is used.
    page.js("singleFolders.forceActiveFocus()")
    page.click("menuButton")
    d.until(lambda: page.js("menuPopup.opened"), "the menu's entries")
    equal(page.js(at), [0, False], "opened with a click")


@test()
def in_a_right_to_left_language(d):
    from PySide6.QtCore import Qt
    d.picture("wide/w.png", BLUE, "640x180")
    two_monitors_one_with_the_wallpaper(d, ShowAdvancedSettings=True, SpanPaths=[d.folder("wide")])
    d.app.setLayoutDirection(Qt.LayoutDirection.RightToLeft)
    page = d.dialog(0)
    page.js("LayoutMirroring.enabled = true; LayoutMirroring.childrenInherit = true")  # as Plasma's dialog
    starts = """[form, advancedLeft, monitorsForm, advancedRight].map(f => {
        const labels = f.children[0].buddies.filter(b => b.visible && b.item && b.text !== '');
        return Math.min(...labels.map(b => b.mapToItem(root, 0, 0).x)); })"""
    for width in (1100, 640):
        page.window.resize(width, 900)
        page.item.setSize(page.window.size())
        d.wait(0.3)
        columns = 2 if page.js("settingsGrid.twoColumns") else 1
        equal(columns, 2 if width == 1100 else 1)
        x = page.js(starts)
        for pair in ([x[:2], x[2:]] if columns == 2 else [x]):
            assert max(pair) - min(pair) <= 1, "the labels begin at %s, %d px wide" % (x, width)
        for f in ("form", "advancedLeft", "monitorsForm", "advancedRight"):
            left, right = page.js("[%s.x, %s.x + %s.width - %s.parent.width]" % (f, f, f, f))
            assert left >= -1 and right <= 1, "%s sticks out: %s" % (f, (left, right))
    row = FOLDER_TICK.replace("return i;", "return i.parent.parent;") % 0
    equal(page.js("(function (r) { return r.rightInset > r.leftInset; })(%s)" % row), True, "the highlight leaves out the tick")
    if os.environ.get("MMS_GRAB"):
        page.window.grabWindow().save(os.environ["MMS_GRAB"])


@test()
def settings_out_of_range(d):
    # From a file edited by hand: what the slideshow makes of them.
    two_monitors_one_with_the_wallpaper(d, SlideshowOrder=7)
    page = d.dialog(0)
    equal([page.js("orderCombo.currentIndex"), d.js("SpanState.order")], [0, 0])


# -- the lock screen's page --

@test()
def the_lock_screens_page(d):
    from PySide6.QtCore import Property, QObject, QSettings

    class ScreenLocking(QObject):
        shellConfigFile = Property(str, lambda self: "", constant=True)

    module = ScreenLocking()
    path = os.path.join(d.work, "state", PLUGIN, "state.conf")

    def shown(module):
        page = d.dialog(0, wait=False, module=module) if module is None else Page(d, 0, module)
        d.wait(0.4)
        return page, page.js("[followsLabel.visible, settingsGrid.visible, advancedRow.visible, splitView.visible]")

    d.picture("one/a.png", RED)
    d.stored[0] = {"SinglePaths": [d.folder("one")]}
    for text, follows in ((None, False), ("{", False), ('{"used":false}', False), ('{"used":true}', True)):
        if text is not None:
            state = QSettings(path, QSettings.Format.IniFormat)
            state.setValue("state", text)
            state.sync()
        page, parts = shown(module)
        equal(parts, [follows] + [not follows] * 3, "with %s" % text)
        equal(page.js("menuButton.visible"), False, "the desktop's menu")
        if follows:
            equal(page.js("folderImages.folder"), "", "no thumbnails")
            stamp = page.js("cfg_ConfigStamp")
            page.apply()
            equal(page.js("cfg_ConfigStamp"), stamp)
            if os.environ.get("MMS_GRAB"):
                page.window.grabWindow().save(os.environ["MMS_GRAB"])
        page.window.close()
    # The desktop's own page is as always.
    page, parts = shown(None)
    equal(parts, [False, True, True, True])
    equal(page.js("menuButton.visible"), True)


@test()
def the_lock_screens_settings_stay_its_own(d):
    from PySide6.QtCore import Property, QObject

    class ScreenLocking(QObject):
        shellConfigFile = Property(str, lambda self: "", constant=True)

    module = ScreenLocking()
    # The desktop's are newer.
    two_monitors_one_with_the_wallpaper(d)
    d.stored[1] = {"SinglePaths": [d.folder("two")], "ConfigStamp": "1600000000000"}
    page = Page(d, 1, module)
    for _ in range(50):
        d.wait(0.02)  # each one answers what the page asked
    equal([page.js("cfg_SinglePaths.join()"), page.js("cfg_ConfigStamp")], [d.folder("two"), "1600000000000"])
    # An edit counts from now.
    page.click("advancedCheck")
    assert int(page.js("cfg_ConfigStamp")) > 1700000000000, page.js("cfg_ConfigStamp")


# -- the images --

@test()
def images_of_folders_named_with_characters_of_a_url(d):
    d.picture("pics/around.png", GREEN)
    for name in ("#best", "C# art", "what?"):
        d.picture("pics/%s/50%%25.png" % name, RED)
    d.plug(0, SinglePaths=[d.folder("pics/" + n) for n in ("#best", "C# art", "what?")] + [d.url("gone#")], SlideInterval=0)
    d.deleted.append("gone")
    page = d.dialog(0)
    page.js("colorPreview.show()")
    d.until(lambda: page.js("colorPreview.sample.length") > 0, "the preview")
    equal(page.js("colorPreview.sample.length"), 3)
    for i, count in enumerate((1, 1, 1, 0)):
        page.js("selectedFolder = cfg_SinglePaths[%d]" % i)
        d.wait(0.3)
        equal(page.js("folderImages.rows.length"), count)


CELLS = """(function (found) {
    (function look(i) {
        if (i.thumbState !== undefined && i.parent) found.push(i);
        for (let k = 0; k < i.children.length; k++) look(i.children[k]);
    })(folderImages);
    return found.sort((a, b) => a.index - b.index).map(%s);
})([])"""
SHOWN = CELLS % "i => i.fileName"
THUMBNAILS = CELLS % "i => String(i.savePath === '' ? '' : (function find(p) {\
    if (p.sourceSize !== undefined && p.source != '') return p.source;\
    for (let k = 0; k < p.children.length; k++) { const f = find(p.children[k]); if (f) return f; }\
    return '';\
})(i))"


def thumbnails(d, page):
    d.until(lambda: page.js("folderImages.thumbsReady") and all(page.js(CELLS % "i => i.thumbState === 2")), "the thumbnails")


@test()
def images_that_are_renamed_or_replaced(d):
    two_monitors_one_with_the_wallpaper(d, SlideshowOrder=1)
    page = d.dialog(0)
    d.until(lambda: page.js(SHOWN) == ["a.png", "b.png"], "the images")
    folder = os.path.join(d.work, "one")
    os.rename(os.path.join(folder, "a.png"), os.path.join(folder, "z.png"))
    d.until(lambda: page.js(SHOWN) == ["b.png", "z.png"], "the new name")
    # Replaced: another thumbnail.
    thumbnails(d, page)
    old = page.js(CELLS % "i => i.savePath")
    d.picture("one/b.png", BLUE)
    os.utime(os.path.join(folder, "b.png"), (1.6e9, 1.6e9))
    d.until(lambda: page.js(CELLS % "i => i.fileModified.getTime()")[0] == 1.6e12, "the new image")
    thumbnails(d, page)
    new = page.js(CELLS % "i => i.savePath")
    equal([a == b for a, b in zip(old, new)], [False, True])


@test()
def a_thumbnail_older_than_its_image(d):
    import hashlib
    two_monitors_one_with_the_wallpaper(d, SlideshowOrder=1)
    # The file manager's, of the picture before and of the one there is.
    for size in ("normal", "large", "x-large", "xx-large"):
        for name, made in (("a", 1.5e9), ("b", 2e9)):
            thumb = "cache/thumbnails/%s/%s" % (size, hashlib.md5(d.url("one/%s.png" % name).encode()).hexdigest() + ".png")
            d.picture(thumb, GREEN)
            os.utime(os.path.join(d.work, thumb), (made, made))
    page = d.dialog(0)
    thumbnails(d, page)
    equal(["/thumbnails/" in t and t.endswith(".png") for t in page.js(THUMBNAILS)], [False, True], str(page.js(THUMBNAILS)))


@test()
def folders_with_nothing_to_show(d):
    d.folder("empty")
    d.plug(0, SinglePaths=[d.url("empty"), d.url("gone"), "smb://nas/pictures"], SlideInterval=0)
    d.deleted += ["gone", "smb"]
    page = d.dialog(0)
    placeholder = item("i.explanation !== undefined && i.text !== undefined").replace("(root)", "(folderImages)")
    header = item("i.toString().startsWith('InlineViewHeader')").replace("(root)", "(folderImages)")
    for i, (text, title, explained) in enumerate((("There are no images in this folder", "empty: 0 images", False),
                                                  ("This folder wasn't found", "gone", False),
                                                  ("This folder wasn't found", "pictures", True))):
        page.js("selectedFolder = cfg_SinglePaths[%d]" % i)
        if i == 0:
            page.js("selectedFolder = ''; selectedFolder = cfg_SinglePaths[0]")
            equal(page.js(placeholder + ".text"), "Reading the folder…")
        d.wait(0.3)
        equal([page.js(placeholder + ".text"), page.js(header + ".text"), page.js(placeholder + ".explanation") != ""],
              [text, title, explained])


@test()
def names_that_look_like_markup(d):
    from PySide6.QtGui import Qt
    d.picture("cats & dogs <b>x/R&D <i>1.png", RED)
    d.plug(0, SinglePaths=[d.url("cats & dogs <b>x")], SlideInterval=0)
    page = d.dialog(0)
    d.until(lambda: page.js(SHOWN) == ["R&D <i>1.png"], "the image")
    cell = CELLS % "i => i" + "[0]"
    page.js("(function (c) { c.QQC2.ToolTip.show(c.QQC2.ToolTip.text); })(%s)" % cell)
    texts = {
        "the row": page.js(item("i.title !== undefined && i.subtitle !== undefined && i.parent.parent.folderEnabled !== undefined") + ".title"),
        "the header": page.js(item("i.toString().startsWith('InlineViewHeader')").replace("(root)", "(folderImages)") + ".text"),
        "the tooltip": page.js("(function (c) { return c.QQC2.ToolTip.toolTip.contentItem.children[0].text; })(%s)" % cell),
    }
    for (what, text), name in zip(texts.items(), ("cats & dogs <b>x", "cats & dogs <b>x: 1 image", "R&D <i>1.png")):
        equal(text.replace("\u200b", ""), name, what)
        equal(Qt.mightBeRichText(text), False, what)


@test()
def lists_stay_where_they_were_scrolled_to(d):
    names = ["f%02d" % i for i in range(16)]
    for name in names + ["new"]:
        d.folder(name)
    for i in range(80):
        os.link(d_picture(d), os.path.join(d.work, "f15", "p%02d.png" % i))
    d.plug(0, SinglePaths=[d.folder(n) for n in names], SlideInterval=0, SlideshowOrder=1)
    page = d.dialog(0)
    view = item("i.positionViewAtIndex !== undefined").replace("(root)", "(singleFolders)")
    y = page.js("(function (v) { v.positionViewAtEnd(); return v.contentY; })(%s)" % view)
    assert y > 100, y
    page.js("singleFolders.removePath(13, false)")
    d.wait(0.1)
    now = page.js(view + ".contentY")
    assert y - 60 < now <= y, "removed one: from %s to %s" % (y, now)
    # An added folder is in view.
    page.js("(function (v) { v.positionViewAtBeginning(); })(%s)" % view)
    page.js("singleFolders.addPath('%s')" % d.folder("new"))
    d.wait(0.1)
    equal(page.js("(function (v) { const i = v.itemAtIndex(v.count - 1);"
                  " return !!i && i.y >= v.contentY - 1 && i.y + i.height <= v.contentY + v.height + 1; })(%s)" % view), True, "in view")
    equal(page.js("selectedFolder"), d.folder("new"))
    # With the keyboard, on to the next folder's button.
    page.js("(function (v) { v.positionViewAtIndex(5, 0); v.itemAtIndex(5).removeButton.forceActiveFocus(Qt.TabFocusReason); })(%s)" % view)
    page.press("Space")
    d.wait(0.1)
    equal(page.js("cfg_SinglePaths.length"), 15)
    equal(page.js(view + ".itemAtIndex(5).removeButton.activeFocus"), True)
    # The images, when one is added to the folder.
    page.js("selectedFolder = '%s'" % d.folder("f15"))
    grid = item("i.maxLoading !== undefined").replace("(root)", "(folderImages)")
    d.until(lambda: page.js("folderImages.rows.length") == 80, "the images")
    page.js("(function (g) { g.contentY = 300; })(%s)" % grid)
    os.link(d_picture(d), os.path.join(d.work, "f15", "z.png"))
    d.until(lambda: page.js("folderImages.rows.length") == 81, "the new image")
    d.wait(0.2)
    equal(page.js(grid + ".contentY"), 300)


def d_picture(d):
    path = os.path.join(d.work, "p.png")
    if not os.path.exists(path):
        d.picture("p.png", RED)
    return path


@test()
def the_link_to_donate(d):
    from PySide6.QtCore import QObject, QUrl, Slot
    from PySide6.QtGui import QDesktopServices

    class Opener(QObject):
        opened = []

        @Slot(QUrl)
        def open(self, url):
            self.opened.append(url.toString())

    opener = Opener()
    QDesktopServices.setUrlHandler("https", opener, "open")
    d.picture("one/a.png", RED)
    d.plug(0, SinglePaths=[d.folder("one")], SlideInterval=0)
    page = d.dialog(0)
    url = page.js("donateUrl")
    page.click("donateButton")
    equal(opener.opened, [url])
    page.js("advancedCheck.forceActiveFocus(Qt.TabFocusReason)")
    page.press("Backtab")
    equal(page.js("donateButton.visualFocus"), True, "reached with Shift+Tab")
    page.press("Space")
    equal(opener.opened, [url, url])
    equal(page.accessible("donateButton")[:2], ("Link", "Donate"))


@test()
def images_with_the_keyboard(d):
    from PySide6.QtCore import QObject, QUrl, Slot
    from PySide6.QtGui import QDesktopServices

    class Opener(QObject):
        opened = []

        @Slot(QUrl)
        def open(self, url):
            self.opened.append(url.fileName())

    opener = Opener()
    QDesktopServices.setUrlHandler("file", opener, "open")
    for name in "abc":
        d.picture("one/%s.png" % name, RED)
    d.plug(0, SinglePaths=[d.folder("one")], SlideInterval=0, SlideshowOrder=1)
    page = d.dialog(0)
    d.until(lambda: page.js(SHOWN) == ["a.png", "b.png", "c.png"], "the images")
    grid = item("i.maxLoading !== undefined").replace("(root)", "(folderImages)")
    page.js("singleFolders.forceActiveFocus()")
    for _ in range(40):
        page.press("Tab")
        if page.js(grid + ".activeFocus"):
            break
    equal(page.js(grid + ".activeFocus"), True, "reached with Tab")
    page.press("Right")
    page.press("Return")
    equal(opener.opened, ["b.png"])
    equal(page.accessible(CELLS % "i => i" + "[1]")[:2], ("ListItem", "b.png"))
    # A click on an image is a start too.
    page.js("singleFolders.forceActiveFocus()")
    page.click(CELLS % "i => i" + "[2]")
    page.press("Left", 2)
    page.press("Return")
    equal(opener.opened, ["b.png", "a.png"], "from the clicked one")
    if os.environ.get("MMS_GRAB"):
        page.window.grabWindow().save(os.environ["MMS_GRAB"])


@test()
def new_thumbnails_dont_list_the_cache_again(d):
    for i in range(12):
        d.picture("one/%02d.png" % i, RED)
        d.picture("two/%02d.png" % i, RED, "1600x900")
    d.plug(0, SinglePaths=[d.folder("one"), d.folder("two")], SlideInterval=0, SlideshowOrder=1)
    page = d.dialog(0)
    thumbnails(d, page)
    d.wait(0.3)
    page.js("folderImages.ownIndexChanged.connect(() => { root.updateState += '!'; })")
    page.js("selectedFolder = cfg_SinglePaths[1]")
    d.until(lambda: page.js("folderImages.rows.length") == 12, "the images")
    thumbnails(d, page)
    d.wait(0.5)
    equal(page.js("updateState"), "", "listings")
    equal(len(glob.glob(os.path.join(d.work, "cache", PLUGIN, "thumbnails", "*", "*.jpg"))), 24)
    # They count, all the same.
    page.js("cfg_SlideshowOrder = 2")
    d.wait(0.1)
    thumbnails(d, page)
    equal([t.endswith(".jpg") for t in page.js(THUMBNAILS)], [True] * 12)


@test([(0, 0, 1366, 768), (1366, 0, 2560, 1440)])
def the_preview_on_a_small_monitor(d):
    for i in range(40):
        d.picture("one/%02d.png" % i, RED)
    d.plug(0, SinglePaths=[d.folder("one")], SlideInterval=0)
    page = d.dialog(0)
    page.js("colorPreview.turnsShown = 12; colorPreview.show()")
    d.until(lambda: page.js("colorPreview.turns.length") == 12, "the preview")
    d.wait(0.2)
    equal(page.js("colorPreview.screen.height"), 768)
    assert page.js("colorPreview.height") <= 768 * 0.9 + 1, page.js("colorPreview.height")
    # Nothing is cut off at the side by the scroll bar.
    scroll = item("i.contentItem && i.availableWidth !== undefined && i.contentItem.contentY !== undefined").replace(
        "(root)", "(colorPreview.contentItem)")
    page.js("(function (s) { s.QQC2.ScrollBar.vertical.policy = QQC2.ScrollBar.AlwaysOn; })(%s)" % scroll)
    needed, room = page.js("[colorPreview.contentWidth, %s.availableWidth]" % scroll)
    assert room >= needed, "%s px of %s" % (room, needed)


@test()
def the_preview_of_very_few_images(d):
    d.picture("one/a.png", RED)
    d.folder("empty")
    d.plug(0, SinglePaths=[d.folder("one")], SlideInterval=0)
    page = d.dialog(0)
    text = item("i.explanation !== undefined && i.text !== undefined").replace("(root)", "(colorPreview.contentItem)") + ".text"
    page.js("colorPreview.show()")
    equal(page.js(text), "Reading the folders…")
    d.until(lambda: page.js("colorPreview.listed"), "the preview")
    equal(page.js("colorPreview.turns"), [[d.url("one/a.png")] * 2], "on both monitors, as in the slideshow")
    page.js("setPaths(false, ['%s'])" % d.folder("empty"))
    d.until(lambda: page.js("colorPreview.listed && colorPreview.sample.length === 0"), "the empty folder")
    equal(page.js(text), "No individual images")
    page.js("setPaths(false, [])")
    d.wait(0.1)
    equal(page.js(text), "No individual folders")


@test()
def the_preview_of_very_many_images(d):
    os.makedirs(os.path.join(d.work, "many"))
    for i in range(40000):
        open(os.path.join(d.work, "many", "%05d.jpg" % i), "w").close()
    d.stored[0] = {"SinglePaths": [d.url("many")]}
    page = d.dialog(0)
    d.deleted.append("many")
    page.js("colorPreview.turnsShown = 0")
    page.js("colorPreview.show()")
    d.until(lambda: page.js("colorPreview.sample.length") == 40000, "the preview", 30)
    took = page.js("(function () { const t = Date.now(); colorPreview.shuffle(); return Date.now() - t; })()")
    equal(len(set(page.js("colorPreview.sample"))), 40000)
    assert took < 1000, "it took %d ms" % took


if __name__ == "__main__":
    wallpaper.main(Desktop)
