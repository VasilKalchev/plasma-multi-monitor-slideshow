/*
    Loads the settings page (contents/ui/config.qml) the way the Desktop
    Folder Settings dialog does: in a Kirigami ScrollablePage as large as
    the dialog's scroll area, under a strip as tall as Plasma's own rows
    (Layout, Wallpaper type), so the page scrolls, and loses the scroll
    bar's width, when the dialog's does. Steps it through the cases
    tests/settings-layout.py gives it: for each, sets the size and the
    settings, waits until the layout stops moving, measures it with
    LayoutProbe and saves a picture of the whole page if asked. Each
    result is one "MMS-RESULT <json>" line on the console.

    The page is never saved: nothing here reaches Plasma's settings.
*/
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

Window {
    id: win

    required property url pageUrl
    required property string casesJson
    required property string outDir
    // The height of Plasma's rows above the page, in the scroll area.
    required property int plasmaRows

    readonly property var cases: JSON.parse(casesJson)
    property int index: -1
    property string lastShot: ""
    property int stableFor: 0
    property int waited: 0
    // The page's starting values, so each case starts from the same page.
    property var initial: ({})

    visible: true
    width: 800
    height: 600
    color: Kirigami.Theme.backgroundColor

    LayoutProbe {
        id: probe
    }

    // Like ConfigurationContainmentAppearance.qml: the column is at least
    // as tall as the scroll area and grows past it, scrolling, when the
    // page needs more.
    Kirigami.ScrollablePage {
        id: scroller
        anchors.fill: parent
        padding: 0

        ColumnLayout {
            width: scroller.availableWidth
            height: Math.max(implicitHeight, scroller.availableHeight)
            spacing: 0

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: win.plasmaRows
            }

            Rectangle {
                id: canvas
                Layout.fillWidth: true
                Layout.fillHeight: true
                implicitHeight: loader.item ? loader.item.implicitHeight : 0
                color: Kirigami.Theme.backgroundColor

                Loader {
                    id: loader
                    anchors.fill: parent
                    source: win.pageUrl
                }
            }
        }
    }

    function log(kind, data) {
        console.info("MMS-" + kind + " " + JSON.stringify(data));
    }

    // Waits for the page's version (read from metadata.json by a process),
    // so the version row is there from the first case.
    Timer {
        id: startTimer
        interval: 100
        repeat: true
        running: true
        property int tries: 0
        onTriggered: {
            tries++;
            const page = loader.item;
            if (loader.status === Loader.Error) {
                // Its errors are already on the console.
                stop();
                Qt.exit(1);
                return;
            }
            if (!page || (page.version === "" && tries < 50)) {
                return;
            }
            stop();
            const keep = {};
            for (const key in page) {
                if (key.startsWith("cfg_") && !key.endsWith("Default") && key !== "cfg_ConfigStamp"
                        && typeof page[key] !== "function") {
                    keep[key] = page[key + "Default"];
                }
            }
            win.initial = keep;
            win.next();
        }
    }

    function next() {
        index++;
        if (index >= cases.length) {
            log("DONE", { count: cases.length });
            Qt.quit();
            return;
        }
        const c = cases[index];
        const page = loader.item;
        log("BEGIN", { id: c.id });
        const missing = [];
        win.width = c.window[0];
        win.height = c.window[1];
        // Defaults first, so a case only names what it changes.
        const values = Object.assign({}, initial, c.settings || {});
        for (const key in values) {
            if (!(key in page)) {
                missing.push(key);
                continue;
            }
            const v = values[key];
            page[key] = Array.isArray(v) ? v.slice() : v;
        }
        const props = Object.assign({ updateState: "", latestVersion: "", showOnState: "", pendingShown: {} },
                                    c.props || {});
        for (const key in props) {
            if (!(key in page)) {
                missing.push(key);
                continue;
            }
            page[key] = props[key];
        }
        win.missing = missing;
        lastShot = "";
        stableFor = 0;
        waited = 0;
        settle.start();
    }
    property var missing: []

    // Measures every 40 ms until three measurements in a row agree. A
    // layout that never settles is a binding loop or a layout that feeds
    // back on itself: the case fails.
    Timer {
        id: settle
        interval: 40
        repeat: true
        onTriggered: {
            const page = loader.item;
            const shot = probe.snapshot(page);
            const text = JSON.stringify(shot);
            waited++;
            stableFor = text === lastShot ? stableFor + 1 : 0;
            lastShot = text;
            if (stableFor < 2 && waited < 60) {
                return;
            }
            stop();
            const c = cases[index];
            shot.id = c.id;
            shot.settled = stableFor >= 2;
            shot.missing = win.missing;
            shot.viewport = [c.window[0], c.window[1] - win.plasmaRows];
            if (c.grab) {
                canvas.grabToImage(result => {
                    result.saveToFile(win.outDir + "/" + c.id.replace(/\//g, "_") + ".png");
                    win.log("RESULT", shot);
                    win.next();
                });
            } else {
                log("RESULT", shot);
                Qt.callLater(win.next);
            }
        }
    }
}
