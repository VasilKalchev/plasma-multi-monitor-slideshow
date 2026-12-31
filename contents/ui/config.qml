/*
    Settings UI for the Multi-monitor Slideshow wallpaper plugin.
*/
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtCore
import org.kde.kirigami as Kirigami
import org.kde.kquickcontrols as KQuickControls
import org.kde.plasma.plasma5support as P5Support
import "desk.js" as Desk
import "images.js" as Images

ColumnLayout {
    id: root

    // The translation domain of every i18nd*() call in this file.
    readonly property string td: "plasma_wallpaper_com.github.vasilkalchev.multimonitorslideshow"

    // Set by Plasma when it loads the page. The dialog is only used to
    // tell that there is one; the settings come in as cfg_ values.
    property var configDialog
    property var wallpaperConfiguration

    // The lock screen's page (System Settings, Screen Locking), told by a
    // property only that module has.
    readonly property bool forLockScreen: !!configDialog && configDialog.shellConfigFile !== undefined
    // While the desktop uses the plugin, the lock screen shows the desktop's
    // slideshow (see SpanState), and these settings do nothing.
    readonly property bool followsDesktop: {
        if (!forLockScreen || StandardPaths.GenericStateLocation === undefined) {
            return false;
        }
        const file = stateFile.createObject(root);
        let used = false;
        try {
            used = JSON.parse(file.value("state", "")).used === true;
        } catch (e) {
        }
        file.destroy();
        return used;
    }
    Component {
        id: stateFile
        StateFile {}
    }

    // Turns on Apply for changes that aren't cfg_ values: clicks on the
    // monitors under Monitors.
    signal configurationChanged

    property list<string> cfg_SpanPaths: []
    property list<string> cfg_SpanPathsDefault: []
    property list<string> cfg_SinglePaths: []
    property list<string> cfg_SinglePathsDefault: []
    property list<string> cfg_DisabledPaths: []
    property list<string> cfg_DisabledPathsDefault: []
    property int cfg_SlideInterval: 900
    property int cfg_SlideIntervalDefault: 900

    property int cfg_SlideshowOrder: 0
    property int cfg_SlideshowOrderDefault: 0

    property bool cfg_SimilarColors: false
    property bool cfg_SimilarColorsDefault: false
    property int cfg_SimilarColorsStrength: 3
    property int cfg_SimilarColorsStrengthDefault: 3

    property int cfg_SpanFit: 0
    property int cfg_SpanFitDefault: 0

    property bool cfg_MatchPhysicalSize: true
    property bool cfg_MatchPhysicalSizeDefault: true
    property list<string> cfg_MonitorSizes: []
    property list<string> cfg_MonitorSizesDefault: []

    // Image.fillMode values, like the built-in Slideshow's FillMode.
    property int cfg_SingleFillMode: Image.PreserveAspectCrop
    property int cfg_SingleFillModeDefault: Image.PreserveAspectCrop
    property bool cfg_SingleBlur: true
    property bool cfg_SingleBlurDefault: true
    property color cfg_SingleColor: "black"
    property color cfg_SingleColorDefault: "black"
    readonly property var fillModes: [
        { value: Image.PreserveAspectCrop, text: i18nd(td, "Scaled and Cropped") },
        { value: Image.Stretch, text: i18nd(td, "Scaled") },
        { value: Image.PreserveAspectFit, text: i18nd(td, "Scaled, Keep Proportions") },
        { value: Image.Pad, text: i18nd(td, "Centered") },
        { value: Image.Tile, text: i18nd(td, "Tiled") }
    ]
    // Only these two can leave part of the monitor free.
    readonly property bool fillModeHasBackground: cfg_SingleFillMode === Image.PreserveAspectFit
                                                  || cfg_SingleFillMode === Image.Pad

    onCfg_SingleColorChanged: colorButton.color = cfg_SingleColor

    property bool cfg_ShowWallpaperHeader: false
    property bool cfg_ShowWallpaperHeaderDefault: false
    property bool cfg_ShowOpenImageAction: true
    property bool cfg_ShowOpenImageActionDefault: true
    property bool cfg_ShowPreviousAction: false
    property bool cfg_ShowPreviousActionDefault: false
    property bool cfg_ShowNextAction: true
    property bool cfg_ShowNextActionDefault: true
    property bool cfg_ShowNextIndividualAction: false
    property bool cfg_ShowNextIndividualActionDefault: false
    property bool cfg_ShowNextSpannedAction: false
    property bool cfg_ShowNextSpannedActionDefault: false
    // The page shows the advanced settings (a checkbox under the basic
    // ones). Shared by the screens like every setting, so the dialog of
    // each monitor looks the same.
    property bool cfg_ShowAdvancedSettings: false
    property bool cfg_ShowAdvancedSettingsDefault: false

    // Every edit is stamped, so the running wallpaper can tell these are the
    // newest settings and share them with every other screen (see
    // SpanState.offerConfig()). A new stamp is always newer than the one
    // loaded, even if the clock was ahead when that one was made (and has
    // since been corrected); otherwise the older settings would win.
    property string cfg_ConfigStamp: ""
    property string cfg_ConfigStampDefault: ""
    // Change every: the times the list offers, in seconds (0 = Never).
    readonly property var intervalPresets: [0, 15, 60, 300, 600, 900, 1800, 2700, 3600, 5400, 7200, 21600, 43200, 86400]

    function intervalText(s) {
        if (s <= 0) {
            return i18nd(td, "Never");
        }
        var parts = [];
        var h = Math.floor(s / 3600);
        var m = Math.floor(s % 3600 / 60);
        var sec = s % 60;
        if (h > 0) {
            parts.push(i18ndc(td, "hours, abbreviated", "%1 h", h));
        }
        if (m > 0) {
            parts.push(i18ndc(td, "minutes, abbreviated", "%1 min", m));
        }
        if (sec > 0) {
            parts.push(i18ndc(td, "seconds, abbreviated", "%1 s", sec));
        }
        return parts.join(" ");
    }

    // Seconds from a typed time: a preset's text, "never", "h:mm", or
    // numbers with units (d, h, m, s, spelled out or not; a number
    // without one is minutes), up to a day. -1 if it can't be read.
    function parseInterval(text) {
        var t = text.trim().toLowerCase();
        for (var i = 0; i < intervalPresets.length; i++) {
            if (intervalText(intervalPresets[i]).toLowerCase() === t) {
                return intervalPresets[i];
            }
        }
        if (t === "never") {
            return 0;
        }
        var hm = /^(\d+):(\d{1,2})$/.exec(t);
        if (hm) {
            return Math.min(86400, parseInt(hm[1]) * 3600 + parseInt(hm[2]) * 60);
        }
        var units = [[/^(d|days?)$/, 86400], [/^(h|hrs?|hours?)$/, 3600],
                     [/^(|m|mins?|minutes?)$/, 60], [/^(s|secs?|seconds?)$/, 1]];
        var re = /(\d+(?:[.,]\d+)?)\s*([a-z]*)[\s,]*/g;
        var total = 0;
        var used = 0;
        var match;
        while ((match = re.exec(t)) !== null && match.index === used) {
            var unit = -1;
            for (var u = 0; u < units.length; u++) {
                if (units[u][0].test(match[2])) {
                    unit = units[u][1];
                }
            }
            if (unit < 0) {
                return -1;
            }
            total += parseFloat(match[1].replace(",", ".")) * unit;
            used = re.lastIndex;
        }
        return used > 0 && used === t.length ? Math.min(86400, Math.round(total)) : -1;
    }

    function stamp() {
        // Settings that never had a stamp may belong to a monitor that is
        // only now getting the wallpaper. Until the shell has said what the
        // others use (takeSettings()), an edit of them gets the oldest
        // stamp there is, so it can't replace theirs.
        const now = shellAnswered || baseStamp > 0 || forLockScreen ? Date.now() : 1;
        ownStamp = String(Math.max(now, (Number(cfg_ConfigStamp) || 0) + 1));
        cfg_ConfigStamp = ownStamp;
    }

    // -- the settings in use --
    // Plasma gives the page the settings stored for one monitor. Those are
    // the ones in use only while that monitor has the wallpaper: one that
    // is getting it has none yet, or old ones, and an edit stamped them as
    // the newest, so every other monitor lost its folders. The page asks
    // the shell for the newest settings of the monitors that have the
    // wallpaper (checkShell()) and takes them over, but keeps what was
    // edited here in the meantime. The same goes for a page left open
    // while another monitor's dialog changes the settings.
    //
    // Not the lock screen's page: its settings are its own, and it doesn't ask.

    // What the page started from, or took over last: each setting as text,
    // and the stamp.
    property var baseValues: ({})
    property real baseStamp: 0
    property bool shellAnswered: false
    // The last stamp made here, to tell it from one Plasma puts in: System
    // Settings keeps the page when another monitor is selected.
    property string ownStamp: ""
    // The settings by name: every cfg_ value but the stamp. Not a binding:
    // going through the page's properties reads them all.
    property var settingNames: []
    function listSettings() {
        const names = [];
        for (const key in root) {
            if (key.startsWith("cfg_") && (key + "Default") in root && key !== "cfg_ConfigStamp") {
                names.push(key.slice(4));
            }
        }
        settingNames = names;
    }

    function asText(value) {
        return typeof value === "object" && value.length !== undefined ? JSON.stringify(Array.from(value)) : String(value);
    }

    function rebase() {
        const values = {};
        for (const name of settingNames) {
            values[name] = asText(root["cfg_" + name]);
        }
        baseValues = values;
        baseStamp = Number(cfg_ConfigStamp) || 0;
    }

    // The newest settings the shell has, by name, or null if no monitor has
    // the wallpaper yet.
    function takeSettings(settings) {
        const first = !shellAnswered;
        shellAnswered = true;
        const newest = settings ? Number(settings.ConfigStamp) || 0 : 0;
        let edited = first && baseStamp === 0 && cfg_ConfigStamp !== "";
        if (newest > baseStamp && String(newest) === cfg_ConfigStamp) {
            // This page's own, applied.
            rebase();
            return;
        }
        if (newest > baseStamp) {
            edited = false;
            const base = {};
            for (const name of settingNames) {
                const mine = asText(root["cfg_" + name]);
                if (settings[name] === undefined) {
                    base[name] = mine;
                    continue;
                }
                const value = settingValue(name, settings[name]);
                base[name] = asText(value);
                if (mine === base[name]) {
                    continue;
                }
                if (mine === baseValues[name]) {
                    root["cfg_" + name] = value;
                } else {
                    edited = true;
                }
            }
            baseValues = base;
            baseStamp = newest;
            ownStamp = String(newest);
            cfg_ConfigStamp = ownStamp;
        }
        if (edited) {
            stamp();
        }
    }

    // The shell reads a color as "red,green,blue", with the alpha after it
    // if there is one.
    function settingValue(name, value) {
        if (root["cfg_" + name].r === undefined) {
            return value;
        }
        const parts = String(value).split(",").map(n => Number(n) / 255);
        return parts.length < 3 ? Qt.color(String(value))
                                : Qt.rgba(parts[0], parts[1], parts[2], parts.length > 3 ? parts[3] : 1);
    }

    // -- Similar colors --
    // One slider for both settings: its lowest step is Off (SimilarColors
    // false), the others are the strength, kept while off.
    readonly property var strengthNames: [i18nd(td, "Off"), i18nd(td, "Very weak"), i18nd(td, "Weak"),
                                          i18nd(td, "Medium"), i18nd(td, "Strong"), i18nd(td, "Very strong")]
    // The widest step name: the name shown next to the slider gets this
    // width, so the row (and the centered settings with it) doesn't change
    // width while the slider moves.
    FontMetrics {
        id: labelMetrics
        font: Kirigami.Theme.defaultFont
    }
    readonly property real strengthNameWidth: {
        let w = 0;
        for (let i = 0; i < strengthNames.length; i++) {
            w = Math.max(w, labelMetrics.advanceWidth(strengthNames[i]));
        }
        return Math.ceil(w);
    }
    readonly property int similarColorsStep: cfg_SimilarColors ? cfg_SimilarColorsStrength : 0
    function setSimilarColors(step) {
        cfg_SimilarColors = step > 0;
        if (step > 0) {
            cfg_SimilarColorsStrength = step;
        }
        stamp();
    }
    // A window of its own, opened from the Similar colors row; it closes
    // with the settings.
    ColorPreview {
        id: colorPreview
        transientParent: root.Window.window
        folders: root.cfg_SinglePaths.filter(p => root.cfg_DisabledPaths.indexOf(p) === -1)
        screens: root.shownScreens
        strength: root.similarColorsStep
        strengthNames: root.strengthNames
        strengthNameWidth: root.strengthNameWidth
        onStrengthEdited: (value) => root.setSimilarColors(value)
    }
    // The Defaults button sets every cfg_ to its default, the stamp to ""
    // as well. An empty stamp is older than any other screen's, so the
    // wallpaper would copy the old settings back over the defaults; stamp
    // the reset like any other edit. (Loading never empties the stamp: it
    // starts empty and only ever gets the saved value.) A stamp that isn't
    // from here came with another monitor's settings: once they are all in,
    // they are what the page starts from.
    onCfg_ConfigStampChanged: {
        if (cfg_ConfigStamp === "") {
            stamp();
        } else if (cfg_ConfigStamp !== ownStamp) {
            Qt.callLater(rebase);
        }
    }

    // Unticked folders stay listed but are left out of the slideshow.
    function setFolderEnabled(folder, enabled) {
        const list = cfg_DisabledPaths.filter(p => p !== folder);
        if (!enabled) {
            list.push(folder);
        }
        cfg_DisabledPaths = list;
        stamp();
    }

    // Saves an edited folder list, forgetting removed folders' ticks. A
    // folder is in one list only: in both, its images would play twice and
    // the two entries would share one tick. Adding a folder the other list
    // has just selects it there.
    function setPaths(isSpan, newPaths) {
        const other = isSpan ? cfg_SinglePaths : cfg_SpanPaths;
        newPaths = newPaths.filter(p => other.indexOf(p) === -1);
        if (isSpan) {
            cfg_SpanPaths = newPaths;
        } else {
            cfg_SinglePaths = newPaths;
        }
        cfg_DisabledPaths = cfg_DisabledPaths.filter(p => cfg_SpanPaths.indexOf(p) !== -1 || cfg_SinglePaths.indexOf(p) !== -1);
        stamp();
    }

    // The folder whose images are shown on the right.
    property string selectedFolder: ""
    readonly property bool selectedIsSpan: cfg_SpanPaths.indexOf(selectedFolder) !== -1

    // Keeps a folder selected while there is one to select.
    function ensureSelection() {
        if (selectedFolder !== ""
                && (cfg_SpanPaths.indexOf(selectedFolder) !== -1 || cfg_SinglePaths.indexOf(selectedFolder) !== -1)) {
            return;
        }
        selectedFolder = cfg_SinglePaths.length > 0 ? cfg_SinglePaths[0]
                       : cfg_SpanPaths.length > 0 ? cfg_SpanPaths[0] : "";
    }
    // Deferred, so both lists are loaded before the first pick.
    onCfg_SpanPathsChanged: Qt.callLater(ensureSelection)
    onCfg_SinglePathsChanged: Qt.callLater(ensureSelection)
    Component.onCompleted: {
        listSettings();
        rebase();
        Qt.callLater(ensureSelection);
        shell.connectSource("cat '" + metadataPath.replace(/'/g, "'\\''") + "'");
    }

    // -- monitor sizes --
    // The connected monitors, left to right, with the size each reports and
    // the size in use (the user's correction, if any), in inches.
    readonly property var sizeCorrections: Desk.parseSizes(cfg_MonitorSizes)
    readonly property var monitors: {
        const screens = Qt.application.screens;
        const list = [];
        for (let i = 0; i < screens.length; i++) {
            const s = screens[i];
            const key = Desk.monitorKey(s);
            const corrected = sizeCorrections[key];
            const reported = Desk.reportedInches(s);
            list.push({
                key: key,
                name: monitorName(s),
                model: monitorModel(s),
                connector: s.name,
                x: s.virtualX,
                y: s.virtualY,
                w: s.width,
                h: s.height,
                reported: reported,
                corrected: corrected !== undefined,
                inches: corrected !== undefined ? corrected : reported
            });
        }
        list.sort((a, b) => (a.x - b.x) || (a.y - b.y));
        return list;
    }

    // "AOC 2369 (DP-1)", "DELL G2724D (DP-2)": the model, with the make
    // unless the model already starts with it.
    function monitorModel(s) {
        const make = (s.manufacturer || "").split(" ")[0];
        return Images.plainText(make && !s.model.toLowerCase().startsWith(make.toLowerCase())
            ? make + " " + s.model : s.model || s.name);
    }
    function monitorName(s) {
        const model = monitorModel(s);
        return model !== s.name ? i18nd(td, "%1 (%2)", model, s.name) : s.name;
    }

    function inchesText(inches) {
        return inches > 0 ? i18nd(td, "%1″", inches.toFixed(1))
                          : i18nd(td, "unknown");
    }

    // A size within 0.05″ of the reported one isn't a correction.
    function setMonitorSize(monitor, inches) {
        const list = cfg_MonitorSizes.filter(e => e.slice(0, e.lastIndexOf("=")) !== monitor.key);
        if (inches > 0 && Math.abs(inches - monitor.reported) >= 0.05) {
            list.push(monitor.key + "=" + inches.toFixed(1));
        }
        cfg_MonitorSizes = list;
        stamp();
    }

    // -- which spanned-image settings make a difference --
    readonly property bool spanFoldersInUse: cfg_SpanPaths.some(p => cfg_DisabledPaths.indexOf(p) === -1)
    readonly property bool severalMonitors: Desk.screenCount(root.shownScreens) > 1
    readonly property bool spanSettingsApply: spanFoldersInUse && severalMonitors
    // The desk with every monitor at its real size.
    readonly property var physicalDesk: Desk.layout(root.shownScreens, true, sizeCorrections)
    readonly property bool pixelSizesDiffer: physicalDesk.list.some(d => Math.abs(d.f - 1) > 0.005)
    // Centering a panorama on the join only moves it when the join isn't
    // already the middle of the monitors.
    readonly property bool joinMatters: {
        const desk = Desk.layout(root.shownScreens, cfg_MatchPhysicalSize, sizeCorrections);
        if (desk.list.length < 2) {
            return false;
        }
        const join = Desk.joinBox(desk);
        return Math.abs(join.w - desk.box.w) > 1 || Math.abs(join.h - desk.box.h) > 1;
    }
    // Why some of them are greyed out.
    readonly property string spanNote: {
        if (!spanFoldersInUse) {
            return i18nd(td, "These only affect images from spanning folders, and no spanning folder is in use.");
        }
        if (!severalMonitors) {
            return i18nd(td, "Only one monitor shows this wallpaper, so spanned images are shown like individual ones.");
        }
        const notes = [];
        if (!physicalDesk.usePhys) {
            notes.push(i18nd(td, "A monitor doesn't report its size; click its size under Monitors."));
        } else if (!pixelSizesDiffer) {
            notes.push(i18nd(td, "Your monitors have the same pixel size, so spanned images are the same size on each already."));
        }
        if (!joinMatters) {
            notes.push(i18nd(td, "Your monitors are arranged symmetrically, so centering on the bezel changes nothing."));
        }
        return notes.join(" ");
    }

    // The wallpaper's entries in the desktop's right-click menu: the
    // setting that shows each, its name in the Desktop menu popup and its
    // tooltip.
    readonly property var menuEntries: [
        { key: "ShowWallpaperHeader", text: i18nd(td, "\"Wallpaper\" separator label"),
          tip: i18nd(td, "A grayed-out \"Wallpaper\" heading above these entries") },
        { key: "ShowOpenImageAction", text: i18nd(td, "Open Image"),
          tip: i18nd(td, "Opens the right-clicked monitor's image in your image viewer") },
        { key: "ShowPreviousAction", text: i18nd(td, "Previous"),
          tip: i18nd(td, "Back to what was shown before the last change") },
        { key: "ShowNextAction", text: i18nd(td, "Next"),
          tip: i18nd(td, "Next image in the sequence, spanned or individual") },
        { key: "ShowNextIndividualAction", text: i18nd(td, "Next Individual"),
          tip: i18nd(td, "Next individual image on the right-clicked monitor; after a spanned image, on every monitor") },
        { key: "ShowNextSpannedAction", text: i18nd(td, "Next Spanned"),
          tip: i18nd(td, "Skips to the next spanned image") }
    ]
    // The shown ones, for the Desktop menu button: it shows how many, and
    // its tooltip their names, so it stays narrow.
    readonly property var shownMenuEntries: menuEntries.filter(e => root["cfg_" + e.key]).map(e => e.text)

    // -- the monitors that show the wallpaper --
    // Plasma keeps a wallpaper type for each monitor, and this dialog only
    // sets it for the monitor it was opened on. The page asks the shell,
    // through its scripting interface, which of the current activity's
    // connected monitors use the plugin, draws them so a click puts one in
    // or takes it out, and on Apply sets the plugin on the ones in and
    // Plasma's Image wallpaper on the ones taken out. It can't ask the wallpapers: the dialog runs in a
    // QML engine of its own, with its own SpanState. Only in the shell:
    // System Settings > Wallpaper has no monitor of its own.
    readonly property string pluginId: "com.github.vasilkalchev.multimonitorslideshow"
    readonly property bool inShell: Qt.application.name === "plasmashell"
    // The desktop this dialog edits.
    readonly property int ownDesktop: ownDesktopLoader.item ? ownDesktopLoader.item.desktop : -1
    Loader {
        id: ownDesktopLoader
        visible: false
        active: root.inShell
        source: "OwnDesktop.qml"
    }
    // The shell's answer: { id, shown, key } for each connected monitor,
    // keyed by position ("x,y", as SpanState and Desk do). Empty until it
    // answers.
    property var shellMonitors: []
    property string shellMonitorsAnswer: ""
    // Ticks changed since the last Apply, by position.
    property var pendingShown: ({})
    // "": idle; "busy": applying the monitor choice; "failed".
    property string showOnState: ""

    function posKey(x, y) {
        return Math.round(x) + "," + Math.round(y);
    }

    // The fill of this dialog's monitor under Monitors.
    readonly property color ownMonitorColor: Kirigami.ColorUtils.brightnessForColor(Kirigami.Theme.backgroundColor) === Kirigami.ColorUtils.Dark
        ? Qt.lighter(Kirigami.Theme.highlightColor, 1.5) : Qt.darker(Kirigami.Theme.highlightColor, 1.3)

    function shellEntry(key) {
        return shellMonitors.find(m => m.key === key);
    }

    // This dialog's monitor always shows the wallpaper: Apply sets it here.
    function isOwn(key) {
        const entry = shellEntry(key);
        return entry !== undefined && entry.id === ownDesktop;
    }

    function shownAt(key) {
        if (isOwn(key)) {
            return true;
        }
        if (pendingShown[key] !== undefined) {
            return pendingShown[key];
        }
        const entry = shellEntry(key);
        return entry !== undefined && entry.shown;
    }

    function setShown(key, shown) {
        const pending = Object.assign({}, pendingShown);
        pending[key] = shown;
        pendingShown = pending;
        configurationChanged();
    }

    // The screens a spanned image stretches over, for the notes below and
    // the thumbnails' shape: the ones in the slideshow, or all until the shell answers.
    readonly property var shownScreens: {
        const all = Qt.application.screens;
        const list = [];
        for (let i = 0; i < all.length; i++) {
            if (shownAt(posKey(all[i].virtualX, all[i].virtualY))) {
                list.push(all[i]);
            }
        }
        return shellMonitors.length > 0 && list.length > 0 ? list : all;
    }

    // The connected monitors' desktops: a monitor that is off keeps its
    // desktop, with a screen number past the connected ones.
    readonly property string desktopsScript: "var ds = desktopsForActivity(currentActivity())"
        + ".filter(function (d) { return d.screen >= 0 && d.screen < screenCount; });"
        + " function key(d) { var g = screenGeometry(d.screen); return Math.round(g.x) + \",\" + Math.round(g.y); }"

    // dbus-send, not qdbus: its name differs between distributions. The
    // scripts have no single quotes, so they can be quoted for the shell
    // as they are.
    //
    // In the background, waited for: OK closes the dialog right after
    // saveConfig(), which kills the shell that runs the command, but not
    // what that shell started. dbus-send went with it before its call was
    // sent, and the other monitors stayed as they were.
    function evaluateInShell(script) {
        shell.connectSource("dbus-send --session --print-reply --dest=org.kde.plasmashell"
            + " /PlasmaShell org.kde.PlasmaShell.evaluateScript string:'" + script + "' & wait $!");
    }

    // Prints `monitors [[id,shown,"x,y"],...] settings {...}`: the monitors,
    // and the newest settings of every desktop with the wallpaper (of other
    // activities too, and of monitors that are off), or null. Those are
    // URI-encoded, so no quote or line break can be in them; dbus-send shows
    // the quotes inside the reply string as they are. The shell gives each
    // setting the type of its default.
    function checkShell() {
        const defaults = { ConfigStamp: "" };
        for (const name of settingNames) {
            const value = root["cfg_" + name + "Default"];
            defaults[name] = value.length !== undefined ? Array.from(value) : value.r !== undefined ? String(value) : value;
        }
        evaluateInShell(desktopsScript + " var newest = null; desktops().forEach(function (d) {"
            + " if (d.wallpaperPlugin !== \"" + pluginId + "\") return;"
            + " d.currentConfigGroup = [\"Wallpaper\", \"" + pluginId + "\", \"General\"];"
            + " if (!newest || Number(d.readConfig(\"ConfigStamp\", \"\")) > Number(newest.readConfig(\"ConfigStamp\", \"\"))) newest = d; });"
            + " var settings = newest && " + JSON.stringify(defaults) + ";"
            + " for (var k in settings) settings[k] = newest.readConfig(k, settings[k]);"
            + " print(\"monitors \" + JSON.stringify(ds.map(function (d) {"
            + " return [d.id, d.wallpaperPlugin === \"" + pluginId + "\", key(d)]; }))"
            + " + \" settings \" + encodeURIComponent(JSON.stringify(settings)));");
    }

    function shellReplied(monitors, settings) {
        try {
            takeSettings(JSON.parse(decodeURIComponent(settings)));
        } catch (e) {
            console.warn("Multi-monitor Slideshow: couldn't read the other monitors' settings: " + e);
        }
        // The same answer every 3 s, mostly: reassigning it would lay out
        // the desk and the notes again for nothing.
        if (!inShell || monitors === shellMonitorsAnswer) {
            return;
        }
        shellMonitorsAnswer = monitors;
        try {
            shellMonitors = JSON.parse(monitors).map(m => ({ id: m[0], shown: m[1], key: m[2] }));
        } catch (e) {
            shellMonitors = [];
        }
    }

    // Called by the dialog on Apply, before it saves the cfg_ values (in
    // System Settings after).
    function saveConfig() {
        // What comes next is edited from here: a setting put back to what it
        // was before is an edit too. Unless the shell may still name newer
        // settings than these.
        if (shellAnswered || baseStamp > 0 || forLockScreen) {
            rebase();
        }
        const on = [], off = [];
        for (const key in pendingShown) {
            const entry = shellEntry(key);
            if (entry === undefined || isOwn(key) || pendingShown[key] === entry.shown) {
                continue;
            }
            (pendingShown[key] ? on : off).push(key);
        }
        pendingShown = {};
        if (on.length === 0 && off.length === 0) {
            return;
        }
        showOnState = "busy";
        evaluateInShell(desktopsScript + " var on = " + JSON.stringify(on) + ", off = " + JSON.stringify(off) + ";"
            + " ds.forEach(function (d) { if (d.id === " + ownDesktop + ") return;"
            + " if (on.indexOf(key(d)) !== -1 && d.wallpaperPlugin !== \"" + pluginId + "\")"
            + " d.wallpaperPlugin = \"" + pluginId + "\";"
            + " else if (off.indexOf(key(d)) !== -1 && d.wallpaperPlugin === \"" + pluginId + "\")"
            + " d.wallpaperPlugin = \"org.kde.image\"; });"
            + " print(\"switched\");");
    }

    // -- the version, and a newer one on the KDE Store --
    // The installed metadata.json says which version this is. Qt's
    // XMLHttpRequest doesn't read local files, so the page cats it through
    // the executable engine. The check asks the store's OCS API, which Get
    // New Plugins reads too, and only when its button is clicked.
    readonly property string metadataPath: decodeURIComponent(
        String(Qt.resolvedUrl("../../metadata.json")).replace(/^file:\/\//, ""))
    readonly property string storeUrl: "https://store.kde.org/p/2375225/"
    readonly property string donateUrl: "https://ko-fi.com/vasilkalchev"
    readonly property string storeApi: "https://api.kde-look.org/ocs/v1/content/data/2375225?format=json"
    property string version: ""
    property string latestVersion: ""
    // "": not checked; "busy"; "current"; "newer"; "failed".
    property string updateState: ""
    property var updateRequest: null

    // Whether version a is newer than b, by their dot-separated numbers.
    function isNewer(a, b) {
        const x = a.split("."), y = b.split(".");
        for (let i = 0; i < Math.max(x.length, y.length); i++) {
            const d = (parseInt(x[i]) || 0) - (parseInt(y[i]) || 0);
            if (d !== 0) {
                return d > 0;
            }
        }
        return false;
    }

    function checkForUpdates() {
        updateState = "busy";
        const request = new XMLHttpRequest();
        updateRequest = request;
        request.onreadystatechange = function () {
            if (request.readyState !== XMLHttpRequest.DONE || root.updateRequest !== request) {
                return;
            }
            root.updateRequest = null;
            let latest = "";
            try {
                latest = String(JSON.parse(request.responseText).data[0].version || "");
            } catch (e) {
            }
            if (request.status !== 200 || !/^\d+(\.\d+)*$/.test(latest)) {
                console.warn("Multi-monitor Slideshow: couldn't read the latest version from the KDE Store: HTTP " + request.status);
                root.updateState = "failed";
                return;
            }
            root.latestVersion = latest;
            root.updateState = root.isNewer(latest, root.version) ? "newer" : "current";
        };
        request.open("GET", storeApi);
        request.send();
    }

    // A request that never answers.
    Timer {
        interval: 15000
        running: root.updateState === "busy"
        onTriggered: {
            if (root.updateRequest) {
                root.updateRequest.abort();
                root.updateRequest = null;
            }
            root.updateState = "failed";
        }
    }

    P5Support.DataSource {
        id: shell
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source);
            const out = String(data["stdout"] || "");
            const reply = out.match(/string "monitors (\[.*\]) settings (\S*)"/);
            if (source.indexOf("metadata.json") !== -1) {
                try {
                    root.version = String(JSON.parse(out).KPlugin.Version || "");
                } catch (e) {
                    console.warn("Multi-monitor Slideshow: couldn't read " + root.metadataPath + ": " + data["stderr"]);
                }
            } else if (reply) {
                root.shellReplied(reply[1], reply[2]);
            } else if (source.indexOf("switched") !== -1) {
                if (data["exit code"] === 0 && out.indexOf("switched") !== -1) {
                    root.showOnState = "";
                    root.checkShell();
                } else {
                    console.warn("Multi-monitor Slideshow: couldn't set the wallpaper type on the other monitors: " + data["stderr"]);
                    root.showOnState = "failed";
                }
            }
        }
    }

    // While the page is open, ask again every few seconds, so the drawing
    // and the settings follow changes made elsewhere (in another monitor's
    // dialog). A shell that doesn't answer leaves the monitors unclickable.
    // Not without a dialog: the tests must not get this desktop's settings.
    // Nor for the lock screen, whose settings the desktop's would replace.
    Timer {
        interval: 3000
        running: !!root.configDialog && !root.forLockScreen && root.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: root.checkShell()
    }

    // Without the executable engine nothing would ever answer.
    Timer {
        interval: 5000
        running: root.showOnState === "busy"
        onTriggered: root.showOnState = "failed"
    }

    spacing: 0

    // -- the width the settings are laid out in --
    // The dialog's page scrolls when it's taller than the dialog, and its
    // scroll bar then takes some of the page's width. The settings are laid
    // out in the width the page has with the scroll bar, and centered in
    // it, so they stay put when it comes and goes (showing the advanced
    // settings can make the page scroll), and the layout doesn't change
    // with it.
    readonly property Item scrollPage: {
        for (let p = root.parent; p; p = p.parent) {
            if (p instanceof Kirigami.ScrollablePage) {
                return p;
            }
        }
        return null;
    }
    QQC2.ScrollBar {
        id: scrollBarMetrics
        visible: false
        orientation: Qt.Vertical
    }
    readonly property real layoutWidth: scrollPage
        ? Math.min(root.width, scrollPage.availableWidth - scrollBarMetrics.implicitWidth) : root.width
    // Room between the settings and the dialog's sides, as much as the
    // folder and image headers leave before their titles. The settings
    // are laid out in what's left.
    readonly property real sideMargin: Kirigami.Units.largeSpacing
    readonly property real settingsWidth: layoutWidth - 2 * sideMargin
    readonly property real settingsMargin: sideMargin + Math.max(0, Math.floor((settingsWidth - settingsGrid.implicitWidth) / 2))

    // A faint line between Plasma's own settings above (Layout, Wallpaper
    // type) and the plugin's, as wide as the settings, not the page.
    Kirigami.Separator {
        id: topSeparator
        visible: !root.followsDesktop
        Layout.alignment: Qt.AlignLeft
        Layout.leftMargin: root.settingsMargin
        Layout.preferredWidth: Math.min(settingsGrid.implicitWidth, root.settingsWidth)
        Layout.bottomMargin: Kirigami.Units.largeSpacing
        weight: Kirigami.Separator.Weight.Light
    }

    Kirigami.InlineMessage {
        Layout.leftMargin: root.sideMargin
        Layout.preferredWidth: root.settingsWidth
        Layout.bottomMargin: Kirigami.Units.largeSpacing
        visible: root.showOnState === "failed"
        type: Kirigami.MessageType.Error
        text: i18nd(td, "Couldn't set the wallpaper type on the other monitors. Right-click the desktop on each of them, choose Desktop and Wallpaper…, and set Wallpaper type there.")
    }

    QQC2.Label {
        id: followsLabel
        visible: root.followsDesktop
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.margins: Kirigami.Units.largeSpacing
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignTop
        wrapMode: Text.Wrap
        text: i18nd(td, "The lock screen shows the desktop's slideshow. Change it in the desktop's wallpaper settings.")
    }

    // The settings, laid out like the built-in Slideshow's: the basic
    // ones, then the advanced ones under them, shown by the Advanced
    // checkbox above the folders. When the page is wide enough they are
    // in two columns, to leave the images more room: the slideshow on the
    // left, the monitors and what has to do with several of them on the
    // right. In one column, Change every and Order share a row, and so do
    // Positioning and Background, when that fits; on the narrowest pages
    // each setting has a row of its own.
    //
    // Each form sits in a cell as wide as its column, moved so the labels
    // of a column end in line. The column widths are worked out from the
    // widest label and field of every form, the advanced ones included
    // while they're hidden (a hidden form only loses its height), so
    // showing them moves none of the basic ones, and neither does a
    // setting that changes a field's width. Not with twinFormLayouts: a
    // twin also gets the other's field width, and Kirigami never forgets
    // one, so the right column stayed as wide as the left after going to
    // two columns.
    GridLayout {
        id: settingsGrid
        visible: !root.followsDesktop

        readonly property bool advanced: root.cfg_ShowAdvancedSettings
        // FormLayout puts largeSpacing between its labels and fields.
        readonly property real gap: Kirigami.Units.largeSpacing
        // Settings that belong together are smallSpacing apart (the
        // FormLayout's rows), and groups of them three times that: Change
        // every and Order, Positioning and Background, and so on.
        readonly property real groupSpacing: Kirigami.Units.largeSpacing + Kirigami.Units.smallSpacing
        // The same gap between a form and the one under it, less the empty
        // rows a FormLayout ends with (2 px and its spacing).
        readonly property real formSpacing: groupSpacing - Kirigami.Units.smallSpacing - 2

        // A row of a form that makes the gap between two groups in it: the
        // form's own spacing above and below it is part of the gap.
        component GroupGap: Item {
            implicitHeight: settingsGrid.groupSpacing - 2 * Kirigami.Units.smallSpacing
        }

        // The width of a form's label column: its widest shown label,
        // rounded up as the layout rounds it. Kirigami's own
        // buddiesImplicitWidth is an int, which cuts 89.4 px to 89 while
        // the column takes 90. Falls back to it if a Kirigami version has
        // no buddies list, and to 0 without either.
        function labelWidth(f) {
            const lay = f.children.length > 0 ? f.children[0] : null;
            if (!lay) {
                return 0;
            }
            if (!lay.buddies) {
                return Math.ceil(lay.buddiesImplicitWidth || 0);
            }
            let w = 0;
            for (const buddy of lay.buddies) {
                if (buddy.visible && buddy.item && !buddy.item.Kirigami.FormData.isSection) {
                    w = Math.max(w, buddy.implicitWidth);
                }
            }
            return Math.ceil(w);
        }

        // Where a form goes in its cell, so its labels end `labelsEnd` from
        // the side they're on: the right in right-to-left languages, where
        // Plasma's dialog mirrors the layouts, but not an x.
        readonly property bool mirrored: LayoutMirroring.enabled
        function formX(f, labelsEnd, column) {
            const x = labelsEnd - labelWidth(f);
            return mirrored ? column - x - f.width : x;
        }

        // Layouts give every item whole pixels, so each width counts
        // rounded up.
        function widest(...widths) {
            return Math.max(...widths.map(Math.ceil));
        }

        // Each column with a row per setting. Order and Background count
        // as rows even while they share one, so the choice of layout
        // doesn't feed back on itself. The background color button counts
        // while Blur hides it, and the note under the spanned-image
        // settings while it's empty. Similar colors only counts with
        // several monitors: with one it isn't there.
        readonly property real backgroundWidth: Math.ceil(backgroundCombo.implicitWidth) + Kirigami.Units.smallSpacing
                                                + Math.ceil(colorButton.implicitWidth)
        readonly property real similarWidth: similarRow.visible ? similarRow.implicitWidth : 0
        readonly property real leftLabels: widest(labelWidth(form), orderInlineLabel.implicitWidth,
                                                  backgroundInlineLabel.implicitWidth, labelWidth(advancedLeft))
        readonly property real leftFields: widest(intervalCombo.Layout.preferredWidth, orderCombo.implicitWidth,
                                                  fillCombo.implicitWidth, backgroundWidth, menuButton.implicitWidth)
        readonly property real rightLabels: widest(labelWidth(monitorsForm), labelWidth(advancedRight))
        readonly property real rightFields: widest(monitorsColumn.implicitWidth, similarWidth, spannedRow.implicitWidth,
                                                   centerCheck.implicitWidth, spanNoteLabel.Layout.maximumWidth)
        readonly property real twoColumnWidth: leftLabels + gap + leftFields + 2 * columnSpacing
                                               + Math.ceil(columnSeparator.implicitWidth) + rightLabels + gap + rightFields
        // In one column: the same, with every form's labels, and the rows
        // that Change every and Order, and Positioning and Background,
        // make together.
        readonly property real oneLabels: Math.max(leftLabels, rightLabels)
        readonly property real oneFields: Math.max(leftFields, rightFields)
        readonly property real inlineFields: Math.max(
            widest(intervalCombo.Layout.preferredWidth) + widest(orderInlineLabel.implicitWidth) + widest(orderCombo.implicitWidth),
            widest(fillCombo.implicitWidth) + widest(backgroundInlineLabel.implicitWidth) + backgroundWidth)
            + 2 * Kirigami.Units.smallSpacing + Kirigami.Units.largeSpacing

        // Two columns only with several monitors: with one, the right
        // column has nothing but the advanced spanned-image settings.
        readonly property bool twoColumns: root.monitors.length > 1 && twoColumnWidth <= root.settingsWidth
        readonly property bool inlineRows: !twoColumns
            && oneLabels + gap + Math.max(oneFields, inlineFields) <= root.settingsWidth
        // Order and Background on rows of their own.
        readonly property bool splitRows: !inlineRows

        // Where the labels end in each column, and the columns' widths.
        readonly property real leftLabelsEnd: twoColumns ? leftLabels : oneLabels
        readonly property real rightLabelsEnd: twoColumns ? rightLabels : oneLabels
        readonly property real leftColumn: twoColumns ? Math.ceil(leftLabels + gap + leftFields)
                                         : Math.ceil(oneLabels + gap + (inlineRows ? Math.max(oneFields, inlineFields) : oneFields))
        readonly property real rightColumn: twoColumns ? Math.ceil(rightLabels + gap + rightFields) : leftColumn

        Layout.alignment: Qt.AlignLeft
        Layout.leftMargin: root.settingsMargin
        Layout.bottomMargin: Kirigami.Units.largeSpacing
        // Otherwise it takes the separator's fillHeight and grows.
        Layout.fillHeight: false
        columns: twoColumns ? 3 : 1
        columnSpacing: Kirigami.Units.gridUnit
        // The cells' top margins space the rows: a hidden form's row has
        // no height, and no gap either.
        rowSpacing: 0

        Item {
            Layout.alignment: Qt.AlignTop | Qt.AlignLeft
            implicitWidth: settingsGrid.leftColumn
            implicitHeight: form.implicitHeight

            Kirigami.FormLayout {
                id: form
                x: settingsGrid.formX(form, settingsGrid.leftLabelsEnd, settingsGrid.leftColumn)
                width: implicitWidth

                // Change every and Order share a row in one column, where
                // height is short, and take a row each where width is: the
                // Order combo moves between the rows. Positioning and
                // Background do the same.
                RowLayout {
                    id: intervalRow
                    Kirigami.FormData.label: i18nd(td, "Change every:")
                    spacing: Kirigami.Units.smallSpacing

                    QQC2.ComboBox {
                        id: intervalCombo
                        editable: true
                        // The form's label is the row's, not its controls'.
                        Accessible.name: i18nd(td, "Change every")
                        textRole: "text"
                        valueRole: "value"
                        // The presets, then Custom…, which puts the cursor in the
                        // field: that it can be typed into isn't obvious otherwise.
                        model: root.intervalPresets.map(function (s) {
                            return { value: s, text: root.intervalText(s) };
                        }).concat([{ value: -1, text: i18nd(td, "Custom…") }])
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 9

                        // What was typed. The ComboBox completes it to an entry of
                        // the list, with the added part selected, so "15", which is
                        // minutes, reads "15 s". Once nothing is selected, the
                        // completion was accepted, and it counts.
                        property string typed: ""
                        // `typed` when the field was left, or at Return, which
                        // drops the selection too.
                        property string entered: ""

                        // Shows cfg_SlideInterval: its preset, or its own text.
                        function show() {
                            typed = entered = "";
                            currentIndex = indexOfValue(root.cfg_SlideInterval);
                            editText = root.intervalText(root.cfg_SlideInterval);
                        }
                        function commit() {
                            var s = root.parseInterval(entered);
                            if (s < 0) {
                                s = root.parseInterval(editText);
                            }
                            if (s >= 0 && s !== root.cfg_SlideInterval) {
                                root.cfg_SlideInterval = s;
                                root.stamp();
                            }
                            show();
                        }
                        function finish() {
                            entered = entered || typed;
                            // After the ComboBox's own handling of the text.
                            Qt.callLater(commit);
                        }
                        function acceptCompletion() {
                            if (contentItem.activeFocus && contentItem.selectedText === "" && typed !== "") {
                                typed = contentItem.text;
                            }
                        }
                        // Custom…: the current time, selected, so typing replaces it.
                        function beginCustom() {
                            show();
                            contentItem.forceActiveFocus();
                            contentItem.selectAll();
                        }
                        Component.onCompleted: {
                            contentItem.Accessible.name = Accessible.name;
                            show();
                        }
                        Connections {
                            target: root
                            function onCfg_SlideIntervalChanged() { intervalCombo.show(); }
                        }
                        onActivated: (index) => {
                            // Not picked: the field was left with a typed text,
                            // completed to this entry.
                            if (typed !== "" && !popup.visible && !contentItem.activeFocus) {
                                finish();
                                return;
                            }
                            if (index >= root.intervalPresets.length) {
                                Qt.callLater(beginCustom);
                                return;
                            }
                            root.cfg_SlideInterval = root.intervalPresets[index];
                            root.stamp();
                        }
                        onAccepted: finish()
                        Connections {
                            target: intervalCombo.contentItem
                            ignoreUnknownSignals: true
                            function onEditingFinished() { intervalCombo.finish(); }
                            function onTextEdited() {
                                const field = intervalCombo.contentItem;
                                intervalCombo.typed = field.selectionEnd === field.length
                                    ? field.text.slice(0, field.selectionStart) : field.text;
                            }
                            // Later: typing on replaces the selection by the next one.
                            function onSelectedTextChanged() { Qt.callLater(intervalCombo.acceptCompletion); }
                        }

                        QQC2.ToolTip.visible: hovered && !popup.visible
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        QQC2.ToolTip.text: i18nd(td, "How long each image stays up. Custom… takes values like 45, 1h 30m or 2:15 (a plain number is minutes). Never: images change, and folders are read again, only with Next in the desktop's right-click menu.")
                    }

                    QQC2.Label {
                        id: orderInlineLabel
                        visible: !settingsGrid.splitRows
                        Layout.leftMargin: Kirigami.Units.largeSpacing
                        text: i18nd(td, "Order:")
                    }

                    QQC2.ComboBox {
                        id: orderCombo
                        parent: settingsGrid.splitRows ? orderRow : intervalRow
                        Accessible.name: i18nd(td, "Order")
                        model: [
                            i18nd(td, "Random"),
                            i18nd(td, "A to Z"),
                            i18nd(td, "Z to A"),
                            i18nd(td, "Newest first"),
                            i18nd(td, "Oldest first")
                        ]
                        // One the page can't set counts as Random (SpanState.configure()).
                        currentIndex: root.cfg_SlideshowOrder >= 1 && root.cfg_SlideshowOrder <= 4 ? root.cfg_SlideshowOrder : 0
                        onActivated: (index) => { root.cfg_SlideshowOrder = index; root.stamp(); }

                        QQC2.ToolTip.visible: hovered && !popup.visible
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        QQC2.ToolTip.text: i18nd(td, "Spanned and individual images share one sequence. Random shuffles it; the others sort by file name or date modified. On an individual turn, the monitors take the next images left to right.")
                    }
                }

                RowLayout {
                    id: orderRow
                    Kirigami.FormData.label: i18nd(td, "Order:")
                    visible: settingsGrid.splitRows
                }

                GroupGap {}

                RowLayout {
                    id: positioningRow
                    Kirigami.FormData.label: i18nd(td, "Positioning:")
                    spacing: Kirigami.Units.smallSpacing

                    QQC2.ComboBox {
                        id: fillCombo
                        Accessible.name: i18nd(td, "Positioning")
                        model: root.fillModes
                        textRole: "text"
                        valueRole: "value"
                        currentIndex: Math.max(0, root.fillModes.findIndex(m => m.value === root.cfg_SingleFillMode))
                        onActivated: (index) => { root.cfg_SingleFillMode = root.fillModes[index].value; root.stamp(); }

                        QQC2.ToolTip.visible: hovered && !popup.visible
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        QQC2.ToolTip.text: i18nd(td, "How an individual image fills its monitor.\nScaled and Cropped: covers it, cutting off the rest.\nScaled: stretches to its shape.\nScaled, Keep Proportions: shows the whole image.\nCentered: actual size, shrunk only if too big.\nTiled: repeats it.")
                    }

                    QQC2.Label {
                        id: backgroundInlineLabel
                        visible: !settingsGrid.splitRows
                        enabled: root.fillModeHasBackground
                        Layout.leftMargin: Kirigami.Units.largeSpacing
                        text: i18nd(td, "Background:")
                    }

                    RowLayout {
                        id: backgroundControls
                        parent: settingsGrid.splitRows ? backgroundRow : positioningRow
                        enabled: root.fillModeHasBackground
                        spacing: Kirigami.Units.smallSpacing

                        QQC2.ComboBox {
                            id: backgroundCombo
                            Accessible.name: i18nd(td, "Background")
                            model: [
                                i18nd(td, "Blur"),
                                i18nd(td, "Solid color")
                            ]
                            currentIndex: root.cfg_SingleBlur ? 0 : 1
                            onActivated: (index) => { root.cfg_SingleBlur = index === 0; root.stamp(); }

                            QQC2.ToolTip.visible: hovered && !popup.visible
                            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                            QQC2.ToolTip.text: root.fillModeHasBackground
                                ? i18nd(td, "Fills the space around the image: a blurred copy of it, or a color")
                                : i18nd(td, "Only for Scaled, Keep Proportions and Centered, which can leave space around the image")
                        }

                        // `color` is the dialog's own property, which the dialog
                        // assigns: a binding wouldn't survive, so it is set by hand.
                        KQuickControls.ColorButton {
                            id: colorButton
                            visible: !root.cfg_SingleBlur
                            enabled: root.fillModeHasBackground
                            showAlphaChannel: false
                            dialogTitle: i18nd(td, "Select Background Color")
                            Component.onCompleted: {
                                color = root.cfg_SingleColor;
                                cancelled.target = Array.from(resources).find(o => o.selectedColor !== undefined) || null;
                            }
                            onAccepted: (color) => { root.cfg_SingleColor = color; root.stamp(); }

                            // The dialog changes `color` with every click in it,
                            // and leaves it so when it is cancelled. The button
                            // doesn't say that it was, but its dialog does.
                            Connections {
                                id: cancelled
                                target: null
                                ignoreUnknownSignals: true
                                function onRejected() { colorButton.color = root.cfg_SingleColor; }
                            }
                        }
                    }
                }

                RowLayout {
                    id: backgroundRow
                    Kirigami.FormData.label: i18nd(td, "Background:")
                    visible: settingsGrid.splitRows
                }
            }
        }

        // A very faint line between the columns; layouts skip it while
        // hidden, in one column.
        Kirigami.Separator {
            id: columnSeparator
            visible: settingsGrid.twoColumns && monitorsCell.visible
            Layout.fillHeight: true
            weight: Kirigami.Separator.Weight.Light
            opacity: 0.5
        }

        Item {
            id: monitorsCell
            visible: monitorsColumn.visible
            Layout.alignment: Qt.AlignTop | Qt.AlignLeft
            Layout.topMargin: settingsGrid.twoColumns ? 0 : settingsGrid.formSpacing
            implicitWidth: settingsGrid.rightColumn
            implicitHeight: monitorsForm.implicitHeight

            Kirigami.FormLayout {
                id: monitorsForm
                x: settingsGrid.formX(monitorsForm, settingsGrid.rightLabelsEnd, settingsGrid.rightColumn)
                width: implicitWidth

                // The monitors drawn as they are arranged, like Display
                // Configuration does, each clickable (in the shell) and with
                // its size under it (or over it, see sizePlaces). The sizes
                // are advanced settings: hidden, they keep their room, so
                // showing them moves nothing.
                ColumnLayout {
                    id: monitorsColumn
                    Kirigami.FormData.label: i18nd(td, "Monitors:")
                    visible: root.monitors.length > 1
                    enabled: root.showOnState !== "busy"
                    spacing: 0

                    // The sizes, each centered on its monitor (kept inside the
                    // map's width); click one to correct it. A size can be wider
                    // than a narrow monitor. The lowest monitors' sizes go under
                    // the map; one that would overlap another, such as that of a
                    // monitor over the central one, goes above it, the topmost
                    // monitors' first, and any still left on more rows under it.
                    function sizeMiddle(m) {
                        return (m.x - showOnMap.box.x + m.w / 2) * showOnMap.scale;
                    }
                    function sizeLeft(middle, width) {
                        return Math.round(Math.max(0, Math.min(middle - width / 2, showOnMap.implicitWidth - width)));
                    }
                    // { side, row } for each monitor, in root.monitors' order: side
                    // 1 is under the map, -1 above, and row 0 the one next to it.
                    readonly property var sizePlaces: {
                        const taken = [];
                        const places = [];
                        const spans = root.monitors.map(m => {
                            const w = sizeFont.advanceWidth(root.inchesText(m.inches)) + sizeMetrics.leftPadding + sizeMetrics.rightPadding;
                            const l = sizeLeft(sizeMiddle(m), w);
                            return { l: l, r: l + w + Kirigami.Units.smallSpacing };
                        });
                        const place = (i, side, row) => {
                            if (taken.some(t => t.side === side && t.row === row && t.l < spans[i].r && spans[i].l < t.r)) {
                                return false;
                            }
                            taken.push({ side: side, row: row, l: spans[i].l, r: spans[i].r });
                            places[i] = { side: side, row: row };
                            return true;
                        };
                        const all = root.monitors.map((m, i) => i);
                        const bottom = i => root.monitors[i].y + root.monitors[i].h;
                        const left = all.sort((a, b) => bottom(b) - bottom(a)).filter(i => !place(i, 1, 0))
                            .sort((a, b) => root.monitors[a].y - root.monitors[b].y).filter(i => !place(i, -1, 0));
                        for (const i of left) {
                            let row = 1;
                            while (!place(i, 1, row)) {
                                row++;
                            }
                        }
                        return places;
                    }
                    function sizeRows(side) {
                        return sizePlaces.reduce((n, p) => p.side === side ? Math.max(n, p.row + 1) : n, 0);
                    }

                    QQC2.ToolButton {
                        id: sizeMetrics
                        visible: false
                        padding: Kirigami.Units.smallSpacing / 2
                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                        text: "0"
                    }
                    FontMetrics {
                        id: sizeFont
                        font: sizeMetrics.font
                    }

                    component SizeButton: QQC2.ToolButton {
                        id: sizeButton
                        required property int index
                        // Not the Repeater's model: that would make new buttons at
                        // every correction, and the popup would close with its own.
                        readonly property var modelData: root.monitors[index]
                            || { key: "", name: "", connector: "", x: 0, w: 0, inches: 0, reported: 0, corrected: false }
                        property int side: 1
                        readonly property var place: monitorsColumn.sizePlaces[index] || { side: 1, row: 0 }
                        visible: place.side === side && settingsGrid.advanced
                        x: monitorsColumn.sizeLeft(monitorsColumn.sizeMiddle(modelData), width)
                        y: (side > 0 ? place.row : monitorsColumn.sizeRows(-1) - 1 - place.row) * sizeMetrics.implicitHeight
                        padding: Kirigami.Units.smallSpacing / 2
                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                        font.italic: modelData.corrected
                        text: root.inchesText(modelData.inches)
                        Accessible.name: i18nd(td, "Size of %1: %2", modelData.name, text)
                        onClicked: {
                            sizePopup.connector = modelData.connector;
                            sizePopup.parent = sizeButton;
                            sizePopup.open();
                        }

                        QQC2.ToolTip.visible: hovered && !sizePopup.visible
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        QQC2.ToolTip.text: (modelData.corrected
                            ? i18nd(td, "%1: %2, corrected from the reported %3", modelData.name, root.inchesText(modelData.inches), root.inchesText(modelData.reported))
                            : i18nd(td, "%1: %2, as reported", modelData.name, root.inchesText(modelData.inches)))
                            + "\n" + i18nd(td, "Click to correct it")
                    }

                    Item {
                        visible: implicitHeight > 0
                        implicitWidth: showOnMap.implicitWidth
                        implicitHeight: monitorsColumn.sizeRows(-1) * sizeMetrics.implicitHeight

                        Repeater {
                            model: root.monitors.length
                            SizeButton {
                                side: -1
                            }
                        }
                    }

                    Item {
                        id: showOnMap
                        readonly property var box: {
                            let x1 = Infinity, y1 = Infinity, x2 = -Infinity, y2 = -Infinity;
                            for (const m of root.monitors) {
                                x1 = Math.min(x1, m.x);
                                y1 = Math.min(y1, m.y);
                                x2 = Math.max(x2, m.x + m.w);
                                y2 = Math.max(y2, m.y + m.h);
                            }
                            return root.monitors.length > 0 ? { x: x1, y: y1, w: x2 - x1, h: y2 - y1 } : { x: 0, y: 0, w: 1, h: 1 };
                        }
                        // At most 12 by 3.6 grid units, but grown (up to 18 by 6) so
                        // the narrowest monitor, such as one turned to portrait or
                        // one of a row with a monitor above, is wide enough for
                        // its name. Never wider than the page leaves the fields
                        // in one column.
                        readonly property real narrowest: root.monitors.reduce((n, m) => Math.min(n, m.w), Infinity)
                        readonly property real scale: Math.min(
                            Math.max(Math.min(Kirigami.Units.gridUnit * 12 / box.w, Kirigami.Units.gridUnit * 3.6 / box.h),
                                     Kirigami.Units.gridUnit * 4 / narrowest),
                            Kirigami.Units.gridUnit * 18 / box.w, Kirigami.Units.gridUnit * 6 / box.h,
                            Math.max(Kirigami.Units.gridUnit * 8, root.settingsWidth - Math.ceil(settingsGrid.oneLabels + settingsGrid.gap)) / box.w)
                        implicitWidth: Math.round(box.w * scale)
                        implicitHeight: Math.round(box.h * scale)

                        Repeater {
                            model: root.monitors

                            Rectangle {
                                id: monitor
                                required property var modelData
                                readonly property string key: root.posKey(modelData.x, modelData.y)
                                // Clickable only once the shell has said where
                                // the wallpaper runs.
                                readonly property bool tickable: root.shellEntry(key) !== undefined
                                readonly property bool own: root.isOwn(key)
                                readonly property bool shown: tickable && root.shownAt(key)
                                // A small gap, so neighbours read as separate monitors.
                                readonly property real gap: Kirigami.Units.smallSpacing / 2

                                x: Math.round((modelData.x - showOnMap.box.x) * showOnMap.scale + gap)
                                y: Math.round((modelData.y - showOnMap.box.y) * showOnMap.scale + gap)
                                width: Math.round(modelData.w * showOnMap.scale - 2 * gap)
                                height: Math.round(modelData.h * showOnMap.scale - 2 * gap)
                                radius: Kirigami.Units.cornerRadius
                                // Click a monitor to put it in or take it out. One
                                // in the slideshow is filled with the highlight
                                // color (a tint of it was too close to the
                                // background with muted dark themes), one left out
                                // is plain and faint, and this dialog's monitor,
                                // always in, is highlighted: a stronger shade of
                                // the same color, away from the background. A ring
                                // around it looked like focus, as if to click.
                                color: own ? root.ownMonitorColor
                                     : shown ? Kirigami.Theme.highlightColor
                                     : Kirigami.ColorUtils.tintWithAlpha(Kirigami.Theme.backgroundColor, Kirigami.Theme.textColor, 0.04)
                                // Reached with Tab, it gets a ring in the
                                // text's color: the highlight color is the fill.
                                border.width: activeFocus ? 2 : shown || own ? 0 : 1
                                border.color: activeFocus ? Kirigami.Theme.textColor
                                    : Kirigami.ColorUtils.tintWithAlpha(Kirigami.Theme.backgroundColor, Kirigami.Theme.textColor, 0.25)

                                // A checkbox for the keyboard and screen readers.
                                readonly property bool clickable: tickable && !own
                                function toggle() {
                                    if (clickable) {
                                        root.setShown(key, !shown);
                                    }
                                }
                                activeFocusOnTab: clickable
                                Keys.onSpacePressed: toggle()
                                Accessible.role: tickable ? Accessible.CheckBox : Accessible.StaticText
                                Accessible.name: modelData.name
                                Accessible.description: tickable ? explanation : ""
                                Accessible.checkable: clickable
                                Accessible.checked: shown
                                Accessible.focusable: clickable
                                Accessible.onPressAction: toggle()
                                Accessible.onToggleAction: toggle()
                                readonly property string explanation: own
                                    ? i18nd(td, "This dialog's monitor, always included. For another wallpaper here, change Wallpaper type above.")
                                    : i18nd(td, "Click to add this monitor to the slideshow or remove it. On Apply, added monitors get this wallpaper and removed ones get Plasma's Image wallpaper. Spanned images cover the included monitors.")

                                // Also over this dialog's monitor, which takes no clicks.
                                HoverHandler {
                                    id: monitorHover
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    enabled: monitor.clickable
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: monitor.toggle()
                                }

                                QQC2.Label {
                                    anchors.fill: parent
                                    anchors.margins: Kirigami.Units.smallSpacing / 2
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    elide: Text.ElideRight
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    opacity: monitor.shown || !monitor.tickable ? 1 : 0.5
                                    color: monitor.shown || monitor.own ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    font.bold: monitor.own
                                    text: monitor.modelData.model
                                    Accessible.ignored: true
                                }

                                QQC2.ToolTip.visible: monitorHover.hovered
                                QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                QQC2.ToolTip.text: modelData.name + "\n" + (tickable ? explanation : "")
                            }
                        }
                    }

                    Item {
                        implicitWidth: showOnMap.implicitWidth
                        implicitHeight: monitorsColumn.sizeRows(1) * sizeMetrics.implicitHeight

                        Repeater {
                            model: root.monitors.length
                            SizeButton {}
                        }

                        QQC2.Popup {
                            id: sizePopup
                            property string connector: ""
                            readonly property var monitor: root.monitors.find(m => m.connector === connector)
                            y: parent ? parent.height : 0
                            // Kept inside the dialog, as the style's menus are: a
                            // popup near its right edge is cut off otherwise.
                            margins: 0
                            focus: true
                            onAboutToShow: sizeField.show()
                            onOpened: {
                                sizeField.forceActiveFocus();
                                sizeField.selectAll();
                            }
                            onAboutToHide: sizeField.save()

                            contentItem: ColumnLayout {
                                spacing: Kirigami.Units.smallSpacing

                                QQC2.Label {
                                    Layout.maximumWidth: Kirigami.Units.gridUnit * 20
                                    wrapMode: Text.Wrap
                                    text: i18nd(td, "The size of %1, measured diagonally, as the monitor reports it. If it's wrong, enter the right one.", sizePopup.monitor ? sizePopup.monitor.name : "")
                                }

                                RowLayout {
                                    spacing: Kirigami.Units.smallSpacing

                                    // Not a SpinBox: KDE's takes over what is typed,
                                    // and rewrites it, at every key, but the "2" of
                                    // "27" isn't a size. A monitor that reports none
                                    // and has no correction reads "unknown". Entering
                                    // 0 drops a correction; anything else is 5″ to
                                    // 150″.
                                    QQC2.TextField {
                                        id: sizeField
                                        Layout.preferredWidth: Kirigami.Units.gridUnit * 5
                                        inputMethodHints: Qt.ImhFormattedNumbersOnly
                                        validator: RegularExpressionValidator {
                                            regularExpression: /\d{0,3}([.,]\d?)?\s*[″"]?/
                                        }
                                        function show() {
                                            text = sizePopup.monitor ? root.inchesText(sizePopup.monitor.inches) : "";
                                        }
                                        // On Return, and when the field or the popup is
                                        // left. An empty field changes nothing.
                                        function save() {
                                            const monitor = sizePopup.monitor;
                                            const size = Math.min(150, parseFloat(text.replace(",", ".")) || 0);
                                            if (monitor && text !== "" && size.toFixed(1) !== monitor.inches.toFixed(1)) {
                                                root.setMonitorSize(monitor, size > 0 ? Math.max(5, size) : 0);
                                            }
                                            show();
                                        }
                                        onEditingFinished: save()
                                        Accessible.name: i18nd(td, "Size of %1", sizePopup.monitor ? sizePopup.monitor.name : "")
                                    }

                                    QQC2.ToolButton {
                                        id: sizeReset
                                        icon.name: "edit-undo"
                                        opacity: sizePopup.monitor && sizePopup.monitor.corrected ? 1 : 0
                                        enabled: !!sizePopup.monitor && sizePopup.monitor.corrected
                                        Accessible.name: QQC2.ToolTip.text
                                        onClicked: {
                                            root.setMonitorSize(sizePopup.monitor, 0);
                                            sizeField.show();
                                        }

                                        QQC2.ToolTip.visible: hovered
                                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                        QQC2.ToolTip.text: i18nd(td, "Back to the reported size, %1", sizePopup.monitor ? root.inchesText(sizePopup.monitor.reported) : "")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // The advanced settings: hidden, their forms keep their width and
        // lose their height, and can't be clicked or reached with Tab.
        //
        // In two columns each one follows its own column's basic settings:
        // the grid's rows are as tall as the taller column, which left a
        // hole in the other, so the cell rises into it by `rise`.
        component AdvancedCell: Item {
            property real rise: 0
            Layout.alignment: Qt.AlignTop | Qt.AlignLeft
            Layout.topMargin: settingsGrid.advanced ? settingsGrid.formSpacing - rise : 0
            clip: true
            enabled: settingsGrid.advanced
            opacity: settingsGrid.advanced ? 1 : 0
        }

        AdvancedCell {
            rise: settingsGrid.twoColumns ? Math.max(0, monitorsForm.implicitHeight - form.implicitHeight) : 0
            implicitWidth: settingsGrid.leftColumn
            implicitHeight: settingsGrid.advanced ? advancedLeft.implicitHeight : 0

            Kirigami.FormLayout {
                id: advancedLeft
                x: settingsGrid.formX(advancedLeft, settingsGrid.leftLabelsEnd, settingsGrid.leftColumn)
                width: implicitWidth

                // The wallpaper entries in the desktop's right-click menu.
                // The lock screen has none.
                QQC2.Button {
                    id: menuButton
                    visible: !root.forLockScreen
                    Kirigami.FormData.label: i18nd(td, "Desktop menu:")
                    icon.name: "application-menu"
                    text: {
                        const n = root.shownMenuEntries.length;
                        if (n === 0) {
                            return i18nd(td, "No entries");
                        }
                        if (n === root.menuEntries.length) {
                            return i18nd(td, "All entries");
                        }
                        return i18ndp(td, "%1 entry", "%1 entries", n);
                    }
                    onClicked: menuPopup.opened ? menuPopup.close() : menuPopup.open()

                    QQC2.ToolTip.visible: hovered && !menuPopup.visible
                    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    QQC2.ToolTip.text: (root.shownMenuEntries.length > 0
                        ? i18nd(td, "Shown: %1.", root.shownMenuEntries.join(", ")) + "\n" : "")
                        + i18nd(td, "Entries in the desktop's right-click menu. Click to choose.")

                    QQC2.Popup {
                        id: menuPopup
                        y: menuButton.height
                        margins: 0
                        // For the keyboard: Tab and the arrow keys go through
                        // the entries, and Esc closes the popup, not the
                        // dialog. Controls show that they have the keyboard
                        // only when Tab is the reason they got it, so it is
                        // unless the popup was opened with the mouse.
                        focus: true
                        property bool byKeyboard: false
                        onAboutToShow: byKeyboard = menuButton.visualFocus
                        onOpened: menuChecks.itemAt(0).forceActiveFocus(byKeyboard ? Qt.TabFocusReason : Qt.PopupFocusReason)
                        onClosed: {
                            if (byKeyboard && menuButton.activeFocus) {
                                menuButton.focusReason = Qt.TabFocusReason;
                            }
                        }

                        contentItem: ColumnLayout {
                            spacing: 0

                            Repeater {
                                id: menuChecks
                                model: root.menuEntries

                                function focusIndex() {
                                    for (let i = 0; i < count; i++) {
                                        if (itemAt(i).activeFocus) {
                                            return i;
                                        }
                                    }
                                    return -1;
                                }
                                function step(by) {
                                    const next = itemAt(focusIndex() + by);
                                    if (next) {
                                        next.forceActiveFocus(Qt.TabFocusReason);
                                    }
                                }

                                QQC2.CheckBox {
                                    required property var modelData
                                    text: modelData.text
                                    checked: root["cfg_" + modelData.key]
                                    onToggled: { root["cfg_" + modelData.key] = checked; root.stamp(); }
                                    onVisualFocusChanged: {
                                        if (visualFocus) {
                                            menuPopup.byKeyboard = true;
                                        }
                                    }
                                    Keys.onUpPressed: menuChecks.step(-1)
                                    Keys.onDownPressed: menuChecks.step(1)
                                    QQC2.ToolTip.visible: hovered
                                    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                    QQC2.ToolTip.text: modelData.tip
                                }
                            }
                        }
                    }
                }
            }
        }

        // Goes on from the line above. Hidden with the advanced settings by
        // its opacity: an invisible item leaves the grid's flow, and the
        // cell after it would take its column.
        Kirigami.Separator {
            visible: settingsGrid.twoColumns
            Layout.fillHeight: true
            Layout.maximumHeight: settingsGrid.advanced ? Number.POSITIVE_INFINITY : 0
            weight: Kirigami.Separator.Weight.Light
            opacity: settingsGrid.advanced ? 0.5 : 0
        }

        AdvancedCell {
            rise: settingsGrid.twoColumns ? Math.max(0, form.implicitHeight - monitorsForm.implicitHeight) : 0
            implicitWidth: settingsGrid.rightColumn
            implicitHeight: settingsGrid.advanced ? advancedRight.implicitHeight : 0

            Kirigami.FormLayout {
                id: advancedRight
                x: settingsGrid.formX(advancedRight, settingsGrid.rightLabelsEnd, settingsGrid.rightColumn)
                width: implicitWidth

                RowLayout {
                    id: similarRow
                    Kirigami.FormData.label: i18nd(td, "Similar colors:")
                    visible: root.monitors.length > 1
                    enabled: root.cfg_SlideshowOrder === 0
                    spacing: Kirigami.Units.smallSpacing

                    // Off, then the strength: how many upcoming images the
                    // grouping picks from (turnsPerChunk() in colors.js).
                    QQC2.Slider {
                        id: strengthSlider
                        from: 0
                        to: 5
                        stepSize: 1
                        snapMode: QQC2.Slider.SnapAlways
                        // No wider than the monitors above it, mostly: the
                        // widest field of the column sets its width.
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 5
                        value: root.similarColorsStep
                        onMoved: root.setSimilarColors(value)
                        Accessible.name: i18nd(td, "Similar colors")
                        Accessible.description: root.strengthNames[value] || ""

                        QQC2.ToolTip.visible: hovered || pressed
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        QQC2.ToolTip.text: i18nd(td, "Random order only. Individual images shown together are picked by color from the next few in the shuffle. Each image still shows once per round. Stronger gives closer matches, but look-alike turns come in a row more often.")
                    }
                    // The step's name, with the preview button right after
                    // it; the room the widest name needs is kept after the
                    // button (strengthNameRoom), so the row stays as wide
                    // and nothing else moves with the slider.
                    QQC2.Label {
                        id: strengthName
                        text: root.strengthNames[strengthSlider.value]
                    }
                    // What the slider does, on the user's own images, in a
                    // window of its own (ColorPreview.qml). Drawn here, like
                    // the update check's button: the style's tool button
                    // draws its icon above its middle, so it sat high next
                    // to the step's name.
                    QQC2.AbstractButton {
                        id: previewButton
                        hoverEnabled: true
                        padding: Kirigami.Units.smallSpacing / 2
                        text: i18nd(td, "Preview")
                        Accessible.name: text
                        onClicked: {
                            colorPreview.show();
                            colorPreview.raise();
                            colorPreview.requestActivate();
                        }

                        contentItem: Kirigami.Icon {
                            implicitWidth: Kirigami.Units.iconSizes.small
                            implicitHeight: implicitWidth
                            source: "view-visible-symbolic"
                            color: Kirigami.Theme.textColor
                            opacity: previewButton.enabled ? 1 : 0.5
                        }
                        background: Rectangle {
                            radius: Kirigami.Units.cornerRadius
                            color: previewButton.down ? Qt.alpha(Kirigami.Theme.highlightColor, 0.3)
                                 : previewButton.hovered ? Qt.alpha(Kirigami.Theme.highlightColor, 0.15) : "transparent"
                            border.width: previewButton.visualFocus ? 1 : 0
                            border.color: Kirigami.Theme.highlightColor
                        }

                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        QQC2.ToolTip.text: i18nd(td, "Preview on your own images")
                    }
                    Item {
                        id: strengthNameRoom
                        Layout.preferredWidth: Math.max(0, root.strengthNameWidth - Math.ceil(strengthName.implicitWidth))
                        // The row's spacing before it, only while it takes room.
                        Layout.leftMargin: width > 0 ? 0 : -similarRow.spacing
                    }
                }

                GroupGap {
                    visible: similarRow.visible
                }

                RowLayout {
                    id: spannedRow
                    Kirigami.FormData.label: i18nd(td, "Spanned images:")
                    enabled: root.spanSettingsApply
                    spacing: Kirigami.Units.smallSpacing

                    QQC2.CheckBox {
                        text: i18nd(td, "Match physical sizes")
                        enabled: root.pixelSizesDiffer
                        checked: root.cfg_MatchPhysicalSize
                        onToggled: { root.cfg_MatchPhysicalSize = checked; root.stamp(); }

                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        QQC2.ToolTip.text: i18nd(td, "Scales spanned images per monitor so they are the same real size on monitors with different pixel densities, and lines stay straight across the bezel. Uses each monitor's reported size: click it under Monitors to fix a wrong one.")
                    }
                }

                QQC2.CheckBox {
                    id: centerCheck
                    enabled: root.spanSettingsApply && root.joinMatters
                    text: i18nd(td, "Always center on the bezel")
                    checked: root.cfg_SpanFit === 1
                    onToggled: { root.cfg_SpanFit = checked ? 1 : 0; root.stamp(); }

                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    QQC2.ToolTip.text: i18nd(td, "On: every spanned image is centered on the bezel.\nOff: only images made of one part per monitor, such as two 16:10 halves, split on the bezel; others are centered on all monitors together, which crops the least.")
                }

                // No wider than the rows above: a wider note widened the form,
                // and the centered form moved whenever it appeared.
                QQC2.Label {
                    id: spanNoteLabel
                    visible: text !== ""
                    Layout.maximumWidth: Math.max(Kirigami.Units.gridUnit * 11, monitorsColumn.implicitWidth,
                                                  settingsGrid.similarWidth, spannedRow.implicitWidth, centerCheck.implicitWidth)
                    wrapMode: Text.Wrap
                    font: Kirigami.Theme.smallFont
                    color: Kirigami.Theme.disabledTextColor
                    text: root.spanNote
                }
            }
        }
    }

    // Above the folders and images, at the right: the installed version,
    // small and faint, with a button that asks the KDE Store for a newer
    // one, a link to donate, and the checkbox that shows the advanced
    // settings. The checkbox comes last and what the check found comes
    // before the version, so a text that comes or goes moves nothing
    // else. The row ends where the settings' room
    // ends: the dialog's scroll bar, when it comes, takes its width from
    // the margin, and the checkbox stays under the mouse.
    RowLayout {
        id: advancedRow
        visible: !root.followsDesktop
        readonly property bool showVersion: root.version !== ""
        Layout.alignment: Qt.AlignRight
        // A layout with a filling child fills too, unless told not to.
        Layout.fillWidth: false
        Layout.maximumWidth: root.settingsWidth
        Layout.rightMargin: root.width - root.layoutWidth + root.sideMargin
        Layout.bottomMargin: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing

        // What the check found, full strength while it's news. In the
        // smallest dialog it wraps rather than push the checkbox out.
        QQC2.Label {
            id: updateLabel
            visible: advancedRow.showVersion && text !== ""
            Layout.fillWidth: true
            Layout.maximumWidth: Math.ceil(implicitWidth)
            Layout.rightMargin: Kirigami.Units.largeSpacing
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignRight
            font: Kirigami.Theme.smallFont
            color: root.updateState === "newer" || root.updateState === "failed"
                ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor
            textFormat: Text.StyledText
            text: {
                switch (root.updateState) {
                case "busy":
                    return i18nd(td, "Checking…");
                case "current":
                    return i18nd(td, "This is the latest version.");
                case "newer":
                    return i18nd(td, "<a href=\"%2\">%1</a> is out: update with Get New Plugins…", root.latestVersion, root.storeUrl);
                case "failed":
                    return i18nd(td, "Couldn't reach the KDE Store.");
                }
                return "";
            }
            onLinkActivated: (link) => Qt.openUrlExternally(link)

            HoverHandler {
                cursorShape: updateLabel.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
            }
        }

        QQC2.Label {
            visible: advancedRow.showVersion
            font: Kirigami.Theme.smallFont
            color: Kirigami.Theme.disabledTextColor
            text: i18nd(td, "Version %1", root.version)
        }

        // A small icon, faint like the version until pointed at. Drawn
        // here: the style's tool button is 32 px tall with its icon above
        // the middle, which made the row taller and the icon sit high next
        // to the version's text. The row centers both.
        QQC2.AbstractButton {
            id: updateButton
            visible: advancedRow.showVersion
            enabled: root.updateState !== "busy"
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            padding: Kirigami.Units.smallSpacing / 2
            text: root.updateState === "failed" ? i18nd(td, "Try again") : i18nd(td, "Check for updates")
            Accessible.name: text
            onClicked: root.checkForUpdates()

            contentItem: Kirigami.Icon {
                // About as tall as the version's text, not a full 16 px.
                implicitWidth: Math.round(Kirigami.Units.iconSizes.small * 0.75)
                implicitHeight: implicitWidth
                source: "view-refresh-symbolic"
                color: updateButton.hovered || updateButton.visualFocus ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor
                opacity: updateButton.enabled ? 1 : 0.5
            }
            background: Rectangle {
                radius: Kirigami.Units.cornerRadius
                color: updateButton.down ? Qt.alpha(Kirigami.Theme.highlightColor, 0.3)
                     : updateButton.hovered ? Qt.alpha(Kirigami.Theme.highlightColor, 0.15) : "transparent"
                border.width: updateButton.visualFocus ? 1 : 0
                border.color: Kirigami.Theme.highlightColor
            }

            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            QQC2.ToolTip.text: text
        }

        QQC2.AbstractButton {
            id: donateButton
            Layout.leftMargin: Kirigami.Units.gridUnit
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            padding: Kirigami.Units.smallSpacing / 2
            text: i18nd(td, "Donate")
            Accessible.role: Accessible.Link
            Accessible.name: text
            onClicked: Qt.openUrlExternally(root.donateUrl)

            contentItem: QQC2.Label {
                font.family: Kirigami.Theme.smallFont.family
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                font.underline: donateButton.hovered
                color: Kirigami.Theme.linkColor
                text: donateButton.text
            }
            background: Rectangle {
                radius: Kirigami.Units.cornerRadius
                color: "transparent"
                border.width: donateButton.visualFocus ? 1 : 0
                border.color: Kirigami.Theme.highlightColor
            }

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }

            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            QQC2.ToolTip.text: root.donateUrl
        }

        QQC2.CheckBox {
            id: advancedCheck
            Layout.leftMargin: Kirigami.Units.gridUnit
            // The row would round a height like 20.28 px up, and at 21 the
            // style draws the box a pixel lower than its text, unlike on
            // the page's other checkboxes.
            Layout.preferredHeight: Math.floor(implicitHeight)
            text: i18nd(td, "Advanced")
            checked: root.cfg_ShowAdvancedSettings
            onToggled: { root.cfg_ShowAdvancedSettings = checked; root.stamp(); }

            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            QQC2.ToolTip.text: i18nd(td, "Shows Desktop menu, Similar colors, monitor sizes and spanned-image settings. Hidden settings still apply.")
        }
    }

    // Folders on the left, the selected folder's images on the right,
    // with a handle between them to drag.
    QQC2.SplitView {
        id: splitView
        visible: !root.followsDesktop
        Layout.fillWidth: true
        Layout.fillHeight: true
        // In a small dialog the page scrolls rather than squeeze the
        // folders and images to nothing. SplitView doesn't pass on what its
        // panes need, and a folder list that was cut off couldn't be
        // scrolled to its end.
        Layout.minimumHeight: Math.max(Kirigami.Units.gridUnit * 12,
                                       singleFolders.minimumHeight + spanFolders.minimumHeight + 2 * foldersSeparator.implicitHeight)
        orientation: Qt.Horizontal

        // A line like the separators around it, so the folders and the
        // images read as one panel; the style's handle is a wide bar. It
        // takes the drag 6 px either side of the line, like the style's.
        // SplitView shows the resize cursor only on the handle itself, one
        // pixel here, so the grab area sets its own.
        handle: Kirigami.Separator {
            id: splitHandle
            containmentMask: grabArea

            Item {
                id: grabArea
                x: -6
                width: splitHandle.width + 12
                height: splitHandle.height

                HoverHandler {
                    cursorShape: Qt.SplitHCursor
                }
            }
        }

        // Starts just wide enough to show every folder's path on one line,
        // but at most 40% of the page (longer paths wrap). Dragging the
        // handle replaces this binding; it isn't saved.
        ColumnLayout {
            QQC2.SplitView.preferredWidth: Math.min(Math.max(Kirigami.Units.gridUnit * 12, singleFolders.neededWidth,
                                                        spanFolders.neededWidth), root.width * 0.4)
            QQC2.SplitView.minimumWidth: Kirigami.Units.gridUnit * 10
            spacing: 0

            Kirigami.Separator {
                id: foldersSeparator
                Layout.fillWidth: true
            }

            FolderListSection {
                id: singleFolders
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: i18nd(td, "Individual folders")
                toolTip: i18nd(td, "Ordinary wallpapers, a different one on each monitor")
                paths: root.cfg_SinglePaths
                disabledPaths: root.cfg_DisabledPaths
                selectedFolder: root.selectedFolder
                onPathsEdited: (newPaths) => root.setPaths(false, newPaths)
                onFolderEnabledToggled: (folder, enabled) => root.setFolderEnabled(folder, enabled)
                onFolderSelected: (folder) => { root.selectedFolder = folder; }
            }

            Kirigami.Separator {
                Layout.fillWidth: true
            }

            FolderListSection {
                id: spanFolders
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: i18nd(td, "Spanning folders")
                toolTip: i18nd(td, "Wide images, each shown across all monitors together")
                paths: root.cfg_SpanPaths
                disabledPaths: root.cfg_DisabledPaths
                selectedFolder: root.selectedFolder
                onPathsEdited: (newPaths) => root.setPaths(true, newPaths)
                onFolderEnabledToggled: (folder, enabled) => root.setFolderEnabled(folder, enabled)
                onFolderSelected: (folder) => { root.selectedFolder = folder; }
            }
        }

        ColumnLayout {
            QQC2.SplitView.fillWidth: true
            QQC2.SplitView.minimumWidth: Kirigami.Units.gridUnit * 10
            spacing: 0

            Kirigami.Separator {
                Layout.fillWidth: true
            }

            FolderImages {
                id: folderImages
                Layout.fillWidth: true
                Layout.fillHeight: true
                headerHeight: singleFolders.headerHeight
                folder: root.followsDesktop ? "" : root.selectedFolder
                isSpan: root.selectedIsSpan
                folderEnabled: root.cfg_DisabledPaths.indexOf(root.selectedFolder) === -1
                order: root.cfg_SlideshowOrder
                screens: root.shownScreens
            }
        }
    }
}
