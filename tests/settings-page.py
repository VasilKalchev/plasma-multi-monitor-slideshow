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
while [ ! -e "$name.answer" ]; do sleep 0.01; done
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
    return out;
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
        return result.toString()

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


SIZE_BUTTON = """(function find(i) {
    if (i.toString().startsWith("SizeButton") && i.visible && i.index === %d) return i;
    for (let k = 0; k < i.children.length; k++) { const f = find(i.children[k]); if (f) return f; }
    return null;
})(root)"""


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


if __name__ == "__main__":
    wallpaper.main(Desktop)
