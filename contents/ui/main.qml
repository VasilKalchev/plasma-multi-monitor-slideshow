/*
    Multi-monitor Slideshow wallpaper plugin.

    Handles two kinds of wallpaper:
      - "Span" images (from SpanPaths, e.g. a dual-monitor panorama): shown
        stretched across every monitor together, like Windows' "Span"
        wallpaper mode, perfectly synced so all screens show the same
        picture at the same time.
      - "Single" images (from SinglePaths, ordinary wallpapers): shown one
        per monitor. In Random order the screens are dealt the next cards
        of one shuffled deck; in the sorted orders the screens, left to
        right, take the next images in line.

    Cross-screen sync (for span images, and for keeping every screen's
    rotation in lockstep about *when* to change) is handled by the
    SpanState singleton (SpanState.qml): Plasma's wallpaper views for a
    single corona all run in one QML engine, so a QML singleton is a
    true shared object, not a per-screen copy. Its one Timer advances
    the shared state, and every screen reacts immediately via ordinary
    property bindings - no clock math, no polling, no IPC.
*/
import QtQuick
import QtQuick.Window
import QtQml.Models
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import "colors.js" as Colors
import "desk.js" as Desk
import "images.js" as Images

WallpaperItem {
    id: root

    // The translation domain of every i18nd*() call in this file.
    readonly property string td: "plasma_wallpaper_com.github.vasilkalchev.multimonitorslideshow"

    readonly property var cfg: root.configuration
    // How the images are drawn: the desktop's settings while the lock screen
    // shows its slideshow (SpanState.following).
    readonly property var look: SpanState.following ? SpanState.look : cfg

    // SpanFit: where a panorama (a spanned image that isn't full-width, see
    // computeGeomFor()) is centered: 0 = on the box around all monitors,
    // unless it looks like one part per monitor (Desk.isMultiPart()), 1 =
    // always on the join between the monitors (and vertically on the
    // largest screen).
    // MatchPhysicalSize: scale each screen by its pixel size so a spanned
    // image has the same physical size on every monitor (see desk.js).
    // MonitorSizes: the user's corrections for monitors that report a
    // wrong size.
    // Recompute both layers right away when any of them changes, in case
    // the config change does reach this instance (otherwise it applies on
    // the next tick, like the folder lists).
    readonly property int spanFit: look.SpanFit === 1 ? 1 : 0
    readonly property bool matchPhysicalSize: look.MatchPhysicalSize !== false
    readonly property var monitorSizes: Desk.parseSizes(look.MonitorSizes)
    onSpanFitChanged: refreshGeometry()
    onMatchPhysicalSizeChanged: refreshGeometry()
    onMonitorSizesChanged: refreshGeometry()

    // SingleFillMode: how an individual image fills its monitor, an
    // Image.fillMode value like the built-in Slideshow's FillMode.
    // SingleBlur, SingleColor: what shows where a fitted or centered image
    // leaves the monitor free. The layers are bound to these, so a change
    // needs no refresh.
    readonly property int singleFillMode: [Image.PreserveAspectCrop, Image.Stretch, Image.PreserveAspectFit,
                                           Image.Pad, Image.Tile].indexOf(look.SingleFillMode) !== -1
                                          ? look.SingleFillMode : Image.PreserveAspectCrop
    readonly property bool singleBlur: look.SingleBlur !== false
    readonly property color singleColor: look.SingleColor !== undefined ? look.SingleColor : "black"

    readonly property bool isSpanTurn: SpanState.isSpanTurn
    property string currentSource: isSpanTurn ? SpanState.currentSpanImage : computeMySingleSource()

    // Qt.callLater() for a function of this screen's. A fresh closure each
    // time, as callLater merges calls to the same function, and not once the
    // wallpaper has gone (`root` is null then): the monitor was unplugged or
    // taken out of the slideshow.
    function later(f) {
        Qt.callLater(function () {
            if (root) {
                f();
            }
        });
    }

    // The natural sizes of spanned images are kept in SpanState, so an
    // image that has been shown once is never probed again, and one screen
    // probes it for all of them. Without the cache, a short rotation
    // interval could keep resetting the probe before it finishes loading,
    // permanently falling back to panorama treatment for images that are
    // actually pre-composed multi-monitor halves. Keyed by the URL and the
    // file's modification time, so a file replaced by one of another shape
    // is measured again.
    function _probeKey(src) {
        return src + "|" + SpanState.modifiedTime(src);
    }

    // A layer that stops probing before its probe finishes hands the probe
    // to a screen waiting for it. Not to itself: without its picture it
    // isn't one of those (onProbeFinished).
    function releaseProbe(layer) {
        if (layer.probeOwned) {
            layer.probeOwned = false;
            layer.picture = "";
            SpanState.probed(layer.probeKey, Qt.size(0, 0));
        }
    }

    Connections {
        target: SpanState
        function onProbeFinished(key, result) {
            [layerA, layerB].forEach(function (layer) {
                if (!layer.span || layer.probeKey !== key || layer.probeOwned
                        || layer.probeSize.width !== 0 || layer.picture === "") {
                    return;
                }
                if (result.width === 0) {
                    layer.probeOwned = SpanState.claimProbe(key);
                } else {
                    layer.probeSize = Qt.size(result.width, result.height);
                    root.layerMeasured(layer);
                }
            });
        }
    }

    // Two picture layers (ImageLayer.qml), crossfaded, so changing
    // wallpapers doesn't flash to black like a plain source swap would (the
    // default Slideshow plugin crossfades too). `front` is the one on top: it
    // fades in over the other one, which stays as it is until then. Fading
    // that one out meanwhile let the black behind them show through. A
    // new picture loads into the other one (`pending`) and only becomes the
    // front once it has actually finished decoding, and a spanned picture
    // once its shape is measured too - otherwise the fade-in would be a
    // fade to blank, or to a picture that then jumps into place. Only the
    // pending layer can take over: a geometry change makes both layers
    // decode again, and the other layer's old picture would otherwise come
    // back to the front.
    property ImageLayer front: layerA
    property ImageLayer pending: null
    readonly property ImageLayer back: front === layerA ? layerB : layerA

    function loadSource(src, isSpan) {
        // First-ever load: straight onto the front layer, no fade -
        // there's nothing on screen yet to fade from. Also in place of a
        // first load that isn't done: on the lock screen a monitor can have
        // another one's name for a moment.
        var layer = front.picture === "" || pending === front ? front : back;
        pending = layer;
        if (layer === back && front.fadingIn) {
            // The picture under it is let go now.
            front.finishFade();
        }
        if (layer === back) {
            layer.opacity = 0;
        }
        // Emptied first: the layer's old picture would otherwise start
        // decoding again at the new picture's size.
        releaseProbe(layer);
        layer.source = "";
        layer.span = isSpan;
        layer.probeKey = _probeKey(src);
        var known = SpanState.probeSize(layer.probeKey);
        layer.probeSize = known !== undefined ? known : Qt.size(0, 0);
        layer.geom = computeGeomFor(isSpan, layer.probeSize);
        layer.picture = src;
        // One screen measures it for all; the others wait (onProbeFinished).
        layer.probeOwned = isSpan && known === undefined && SpanState.claimProbe(layer.probeKey);
        // A spanned picture that hasn't been measured waits for its probe
        // (layerMeasured()); until then the layer is empty.
        layer.source = layer.placed ? src : "";
    }

    // Empties a layer and lets go of its picture.
    function release(layer) {
        releaseProbe(layer);
        layer.picture = "";
        layer.source = "";
        layer.opacity = 0;
        if (pending === layer) {
            pending = null;
        }
    }

    // Called when a layer's status changes, when its picture is measured,
    // and when its backdrop is decoded.
    function layerChanged(layer) {
        if (layer.status === Image.Ready || layer.status === Image.Error) {
            root.loading = false;
        }
        if (layer.status === Image.Ready && layer.decodeAgain()) {
            return;
        }
        if (layer !== pending) {
            return;
        }
        if (layer.status === Image.Error) {
            pending = null;
            console.warn(SpanState.logPrefix + root.myScreenName + " can't load " + layer.picture);
            tellAccentColor();
            SpanState.cantLoad(layer.picture);
        } else if (layer.status === Image.Ready && layer.placed && layer.backdropReady) {
            pending = null;
            if (layer !== front) {
                layer.opacity = 0;
                front = layer;
            }
            accentDue = true;
            if (layer.opacity < 1) {
                layer.fadeTo(1);
            } else {
                tellAccentColor(); // the first picture doesn't fade in
            }
        }
    }

    // The new picture covers the old one, which is let go, or the last one
    // has faded out (showNothing()).
    function layerFaded(layer) {
        if (layer.opacity === 0) {
            if (layer !== pending) {
                release(layer);
            }
        } else if (layer === front) {
            if (pending !== back) {
                release(back);
            }
            tellAccentColor();
        }
    }

    // Tells the shell about a new picture, which then takes the accent
    // color from the wallpaper when the color scheme asks for it ("from
    // current wallpaper"): the shell grabs this item and picks its dominant
    // color itself, as for the built-in Image wallpaper, whose accentColor
    // also stays transparent. Not while the next picture is loading: it
    // recolors every program, so with a few quick Nexts once is enough.
    property bool accentDue: false
    function tellAccentColor() {
        if (accentDue && pending === null && front.opacity === 1) {
            accentDue = false;
            root.accentColorChanged();
        }
    }

    // Called when this screen's probe finishes, or another screen's.
    function layerMeasured(layer) {
        if (layer.probeOwned) {
            layer.probeOwned = false;
            if (layer.probeSize.width < 0) {
                console.warn(SpanState.logPrefix + "can't measure " + layer.picture + ", placing it as a panorama");
            }
            SpanState.probed(layer.probeKey, layer.probeSize);
        }
        // The geometry first, then the picture, so it is decoded once.
        layer.geom = computeGeomFor(layer.span, layer.probeSize);
        if (String(layer.source) !== layer.picture) {
            layer.source = layer.picture;
        }
        layerChanged(layer);
    }

    onCurrentSourceChanged: showCurrent()
    // Also after every scan: the card dealt then can be the image that
    // currentSource already had by position, while awaitingDeal() kept it
    // from loading. That's no change, and the screen stayed black.
    Connections {
        target: SpanState
        function onConfigured() { root.showCurrent(); }
    }

    // Not if the file has been replaced since (see _probeKey()).
    function holds(layer) {
        return layer.picture === currentSource && layer.span === isSpanTurn
            && layer.probeKey === _probeKey(currentSource);
    }

    // Loads currentSource unless it is on screen, loading, or couldn't be
    // loaded. The binding re-fires with an unchanged value whenever
    // something it reads changes, e.g. every step of a display
    // reconfiguration. Don't decode and fade the picture already on screen
    // into itself; just drop another picture that may still be loading,
    // which would otherwise replace it when ready.
    function showCurrent() {
        if (SpanState.picking || !hasSize) {
            return;
        }
        // The lock screen makes every monitor's wallpaper on the same
        // monitor and moves it before its window shows. Loading the wrong
        // monitor's picture first would delay the right one.
        if (SpanState.following && !windowShown
                && SpanState.timesShownOn(myScreenName) > (shownOnName === myScreenName ? 1 : 0)) {
            return;
        }
        if (currentSource === "") {
            showNothing();
            return;
        }
        if (holds(front)) {
            if (pending === back) {
                release(back);
                tellAccentColor();
            }
            if (pending === null && front.opacity < 1 && !front.fadingIn) {
                front.fadeTo(1);
            }
            return;
        }
        if (awaitingDeal() || (holds(back) && (pending === back || back.status === Image.Error))) {
            return;
        }
        loadSource(currentSource, isSpanTurn);
    }

    // The lock screen knows its first images before Plasma has sized the
    // wallpaper: loaded then, they were placed on a monitor of no size, and
    // stayed black until the next refreshGeometry().
    readonly property bool hasSize: root.width > 0 && root.height > 0
    onHasSizeChanged: showCurrent()
    readonly property bool windowShown: Window.window !== null && Window.window.visible
    onWindowShownChanged: showCurrent()

    // Without a folder in the settings the last picture fades out. It stays
    // when the folders are there but have no images: a drive that isn't
    // connected comes back.
    function showNothing() {
        if (pending !== null) {
            release(pending);
        }
        if (!hasFolders() && front.picture !== "") {
            if (front.fadingIn) {
                // The picture under it goes now, or it would come back.
                front.finishFade();
            }
            front.fadeTo(0);
        }
    }
    function hasFolders() {
        var disabled = cfg.DisabledPaths || [];
        return (cfg.SpanPaths || []).concat(cfg.SinglePaths || []).some(function (f) {
            return disabled.indexOf(f) === -1;
        });
    }

    // Random order, while SpanState publishes a new list of individual
    // images and hasn't dealt this turn's cards from it yet: the image by
    // position would be decoded only to be replaced a moment later. A
    // screen that joins after the deal still gets one.
    function awaitingDeal() {
        return !isSpanTurn && SpanState.order === 0 && SpanState.singleImages.length > 0
            && SpanState.turnSingles[root.myScreenName] === undefined
            && SpanState.screenNext[root.myScreenName] === undefined
            && SpanState._dealtTick !== SpanState.tickCount;
    }

    // Reads the list off SpanState rather than a local copy, so a screen
    // that skipped the scan (see claimScan) still renders, and so this
    // binding re-evaluates when the scanning screen publishes its results.
    //
    // SpanState gives every screen its image at the start of a turn
    // (turnSingles, by connector name): a card from one shuffled deck in
    // Random order, the next image in line in a sorted one. A screen it
    // hasn't given one yet shows an image by its position until it has.
    function computeMySingleSource() {
        if (SpanState.following) {
            return SpanState.followedSingle(root.myScreenName);
        }
        var images = SpanState.singleImages;
        if (images.length === 0) {
            return "";
        }
        var picked = SpanState.screenNext[root.myScreenName];
        if (picked !== undefined) {
            return picked;
        }
        var card = SpanState.turnSingles[root.myScreenName];
        return card !== undefined ? card : images[myScreenIndex() % images.length];
    }

    // -- the colors of the next individual images (Similar colors) --
    // SpanState lists the images whose colors it wants (colorsWanted, and
    // searchWanted for next.sh color, which works with Similar colors off); one
    // screen, the first by connector name, loads them one at a time at
    // 16x16, grabs that, draws the grab on a Canvas and hands back the
    // dominant and average colors of its pixels (Colors.imageColors()).
    // The Canvas can't draw the Image item: it loads the item's file again,
    // in full and later, and draws nothing meanwhile. Nothing is kept
    // here: the image is let go as soon as its colors are read. An image
    // whose colors don't come within 3 s (one that can't be loaded) gets
    // none.
    readonly property bool colorReader: (SpanState.matchColors || SpanState.searchWanted.length > 0)
                                        && root.myScreenName !== ""
                                        && root.myScreenName === SpanState.colorReaderName
    property string _colorUrl: ""
    function readNextColor() {
        if (!colorReader) {
            _colorUrl = "";
            colorProbe.source = "";
            return;
        }
        if (_colorUrl !== "" && SpanState.wantsColors(_colorUrl)) {
            return;
        }
        var next = SpanState.nextColorWanted();
        _colorUrl = next;
        colorProbe.source = next;
        if (next !== "") {
            colorTimeout.restart();
        }
    }
    // colors: [dominant, average], or null.
    function colorRead(colors) {
        var url = _colorUrl;
        colorTimeout.stop();
        _colorUrl = "";
        colorProbe.source = "";
        if (url !== "") {
            SpanState.setColors(url, colors);
        }
        later(function () { root.readNextColor(); });
    }
    readonly property bool similarColors: cfg.SimilarColors === true
    onSimilarColorsChanged: SpanState.matchColors = similarColors
    readonly property int similarStrength: cfg.SimilarColorsStrength || 3
    onSimilarStrengthChanged: SpanState.matchStrength = similarStrength
    onColorReaderChanged: readNextColor()
    Connections {
        target: SpanState
        function onColorsWantedChanged() { root.readNextColor(); }
        function onSearchWantedChanged() { root.readNextColor(); }
    }
    // The probe and the Canvas that reads its pixels are drawn, in a box of
    // no size that clips them away: a hidden item grabs as nothing, and a
    // hidden Canvas doesn't paint.
    Item {
        width: 0
        height: 0
        clip: true

        Image {
            id: colorProbe
            width: 16
            height: 16
            sourceSize: Qt.size(16, 16)
            asynchronous: true
            cache: false
            onStatusChanged: {
                if (root._colorUrl === "") {
                    return;
                }
                if (status === Image.Ready) {
                    const url = root._colorUrl;
                    const started = grabToImage(function (result) {
                        if (root._colorUrl === url) {
                            colorCanvas.grabOf = url;
                            colorCanvas.grab = result.url;
                            colorCanvas.requestPaint();
                        }
                    });
                    if (!started) {
                        root.colorRead(null);
                    }
                } else if (status === Image.Error) {
                    root.colorRead(null);
                }
            }
        }
        Canvas {
            id: colorCanvas
            width: 16
            height: 16
            property string grab: ""
            property string grabOf: ""  // the image it was taken from
            onPaint: {
                const grabbed = grab;
                grab = "";
                // Too late (colorTimeout): another image is being read.
                if (grabbed === "" || root._colorUrl !== grabOf) {
                    return;
                }
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                ctx.drawImage(grabbed, 0, 0, width, height);
                const colors = Colors.imageColors(ctx.getImageData(0, 0, width, height).data);
                unloadImage(grabbed);
                root.colorRead(colors);
            }
        }
    }
    Timer {
        id: colorTimeout
        interval: 3000
        onTriggered: root.colorRead(null)
    }

    // -- contextual (right-click) actions, mirroring the built-in Slideshow plugin --
    // A real cascading submenu isn't possible from pure QML here (it'd need
    // an actual QMenu*, which no QML-constructible type in this plugin's
    // available imports subclasses) - confirmed by trying Qt.labs.platform.Menu,
    // which the shell rejected outright. This disabled header is a
    // pseudo-grouping stand-in instead.
    contextualActions: [wallpaperHeaderAction, openWallpaperAction, previousAction, nextAction, nextIndividualAction, nextSpannedAction]

    PlasmaCore.Action {
        id: wallpaperHeaderAction
        text: i18nd(td, "Wallpaper")
        enabled: false
        // Independently removable via its own config toggle, but also
        // auto-hides once every entry under it is hidden, rather than
        // leaving a dangling disabled label with nothing below it.
        visible: cfg.ShowWallpaperHeader === true
                 && (cfg.ShowOpenImageAction !== false || cfg.ShowNextAction !== false
                     || cfg.ShowPreviousAction === true || cfg.ShowNextIndividualAction === true || cfg.ShowNextSpannedAction === true)
    }

    PlasmaCore.Action {
        id: openWallpaperAction
        text: i18nd(td, "Open Image")
        icon.name: "document-open"
        enabled: root.currentSource !== ""
        visible: cfg.ShowOpenImageAction !== false
        onTriggered: Qt.openUrlExternally(root.currentSource)
    }

    PlasmaCore.Action {
        id: previousAction
        text: i18nd(td, "Previous")
        icon.name: "media-skip-backward"
        enabled: SpanState.canGoBack
        visible: cfg.ShowPreviousAction === true
        onTriggered: SpanState.step("previous")
    }

    PlasmaCore.Action {
        id: nextAction
        text: i18nd(td, "Next")
        icon.name: "media-skip-forward"
        visible: cfg.ShowNextAction !== false
        onTriggered: SpanState.step("next")
    }

    PlasmaCore.Action {
        id: nextIndividualAction
        text: i18nd(td, "Next Individual")
        icon.name: "view-restore"
        enabled: SpanState.singleImages.length > 0
        visible: cfg.ShowNextIndividualAction === true
        // On an individual turn, only this monitor (see SpanState.nextOn()).
        onTriggered: SpanState.nextOn(root.myScreenName)
    }

    PlasmaCore.Action {
        id: nextSpannedAction
        text: i18nd(td, "Next Spanned")
        icon.name: "view-fullscreen"
        enabled: SpanState.spanImages.length > 0
        visible: cfg.ShowNextSpannedAction === true
        onTriggered: SpanState.step("spanned")
    }

    // -- the same actions from a command (contents/next.sh) --
    // The script writes "<action> <time>", and for Next Individual the
    // connector name of the active monitor if KWin gives it (for color,
    // the color: SpanState.showColor()), to the Command setting
    // of one desktop running the plugin; Plasma passes the change to that
    // desktop's wallpaper, which advances the slideshow every screen
    // shares. The stored value also arrives as a change when the
    // wallpaper starts, and System Settings' Set for all screens copies it
    // to every monitor, whenever that is. So only a command of the last few
    // seconds counts, and only once. The script takes its time from this
    // very process, so the two agree even after the clock was set back,
    // which happens after login on a PC that runs Windows too. Not in
    // sharedKeys: copying it to the other screens would advance once per
    // screen.
    readonly property int commandLife: 10000
    property bool started: false
    readonly property string command: cfg.Command || ""
    onCommandChanged: {
        var parts = command.split(" ");
        var time = Number(parts[1]);
        if (!started || !(Math.abs(Date.now() - time) < commandLife) || time === SpanState.lastCommandTime
                || ["next", "previous", "individual", "spanned", "color"].indexOf(parts[0]) === -1) {
            return;
        }
        SpanState.lastCommandTime = time;
        if (parts[0] === "color") {
            SpanState.showColor(parts[2] || "");
        } else if (parts[0] === "individual" && parts[2]) {
            SpanState.nextOn(parts[2]);
        } else {
            SpanState.step(parts[0]);
        }
    }

    // -- folder scanning: flat, one level deep --
    // One FolderModel (a FolderListModel) per folder, created by the
    // Instantiator below for that folder, and torn down once every folder
    // has reported. FolderListModel is built to be configured declaratively
    // once: a single shared model driven imperatively (reassigning `folder`
    // in a loop) races its own initial scan of the default folder, which
    // delivers a Ready carrying the previous folder's rows and throws every
    // later Ready off by one. With a model per folder, each reports exactly
    // the folder it owns, and results are kept per job rather than by
    // arrival order.
    // Scanning also runs concurrently, one model (and thread) per folder,
    // only while a scan is in flight.
    property var _scanJobs: []        // [{ kind: "span" | "single", folder: url, gen: int }]
    property var _scanResults: []     // per job index: array of { url, name, time }, or undefined
    property int _scanPending: 0
    property int _scanGeneration: 0
    property string _scanConfig: ""   // _configSignature() of the scan in flight
    property string _scanClaim: ""    // what it was claimed with (see SpanState.claimScan())

    Instantiator {
        model: root._scanJobs
        delegate: FolderModel {
            required property var modelData
            required property int index

            wanted: modelData.folder
            onSettledChanged: {
                SpanState.logFolder(String(wanted), missing);
                var files = [];
                for (var i = 0; !missing && i < count; i++) {
                    var modified = get(i, "fileModified");
                    files.push({
                        url: get(i, "fileUrl").toString(),
                        name: String(get(i, "fileName")).toLowerCase(),
                        time: modified instanceof Date ? modified.getTime() : 0
                    });
                }
                root._scanReport(modelData.gen, index, files);
            }
        }
    }

    function _scanReport(gen, index, files) {
        if (gen !== _scanGeneration || _scanResults[index] !== undefined) {
            return;
        }
        var results = _scanResults.slice();
        results[index] = files;
        _scanResults = results;
        _scanPending = _scanPending - 1;
        if (_scanPending === 0) {
            _scanFinish();
        }
    }

    function _scanFinish() {
        var span = [], single = [], keys = {};
        for (var i = 0; i < _scanJobs.length; i++) {
            var target = _scanJobs[i].kind === "span" ? span : single;
            var files = _scanResults[i] || [];
            for (var j = 0; j < files.length; j++) {
                target.push(files[j].url);
                keys[files[j].url] = files[j];
            }
        }
        SpanState.configure(_scanClaim, span, single, cfg.SlideInterval, cfg.SlideshowOrder || 0, keys);
        SpanState.logCounts(_scanJobs.length);
        // Tear the models down (and their threads with them). Deferred: this
        // runs inside the last model's own status handler.
        var gen = _scanGeneration;
        later(function () {
            if (root._scanGeneration === gen) {
                root._scanJobs = [];
                root._scanResults = [];
            }
        });
    }

    function _configSignature() {
        return [JSON.stringify(cfg.SpanPaths || []), JSON.stringify(cfg.SinglePaths || []),
                JSON.stringify(cfg.DisabledPaths || []), cfg.SlideInterval, cfg.SlideshowOrder || 0].join("|");
    }

    // The folders are scanned again on every tick, so images added to or
    // deleted from them are picked up at the next change. Only one screen
    // walks the folders per tick; the rest read the results off SpanState.
    // claimScan() is the sole gate, and it answers the whole question - has
    // this config been scanned at this tick, by anyone, and did that scan
    // live long enough to finish - which is why this is cheap to call from
    // every screen rather than tracking a locally-scanned signature.
    //
    // A scan this screen is still running for the same settings is left to
    // finish rather than restarted: restarting it at every tick (or every
    // retry, see SpanState._emptyRetry) would never let a slow folder
    // finish.
    function rescan() {
        if (SpanState.following) {
            return;
        }
        var config = _configSignature();
        if (_scanPending > 0 && _scanConfig === config) {
            return;
        }
        var claim = config + "|" + SpanState.scanRound;
        if (!SpanState.claimScan(claim)) {
            return;
        }
        _scanConfig = config;
        _scanClaim = claim;
        _scanGeneration = _scanGeneration + 1;
        var gen = _scanGeneration;
        var jobs = [];
        var disabled = cfg.DisabledPaths || [];
        function add(kind) {
            return function (f) {
                if (disabled.indexOf(f) === -1) {
                    jobs.push({ kind: kind, folder: f, gen: gen });
                }
            };
        }
        (cfg.SpanPaths || []).forEach(add("span"));
        (cfg.SinglePaths || []).forEach(add("single"));
        _scanResults = [];
        _scanPending = jobs.length;
        _scanJobs = jobs;
        if (jobs.length === 0) {
            _scanFinish();
        }
    }

    // Mirrors SpanState.scanRound, which advances both on the normal
    // interval and on an explicit "Next ..." or "Previous" click - so this
    // fires in both cases, and only then.
    //
    // Folder-list changes made through the System Settings dialog don't
    // reliably reach an already-running instance via the config object's
    // change signals (the dialog appears to apply changes to the
    // underlying config file without always notifying the live wallpaper
    // item). So rather than polling on a schedule of our own, re-ask right
    // when the wallpaper is about to change, and when Apply stamps the
    // settings (onOwnStampChanged); any of the "Next ..." context-menu
    // actions doubles as an explicit "apply now".
    //
    // Settings are shared first (see syncConfig()), and the rescan waits
    // until every screen has handled this tick, so a screen whose settings
    // were edited has offered them before any screen scans.
    property int lastTick: SpanState.scanRound
    onLastTickChanged: {
        syncConfig();
        later(function () { root._afterTick(); });
    }
    function _afterTick() {
        rescan();
        refreshGeometry();
    }

    function refreshGeometry() {
        var desk = deskLayout();
        SpanState.logDesk(desk);
        layerA.geom = computeGeomFor(layerA.span, layerA.probeSize, desk);
        layerB.geom = computeGeomFor(layerB.span, layerB.probeSize, desk);
    }

    // The lock screen no longer shows the desktop's slideshow.
    Connections {
        target: SpanState
        function onFollowingChanged() {
            if (!SpanState.following) {
                root.later(function () { root.rescan(); });
            }
        }
    }

    // -- one set of settings for every screen --
    // Every setting in main.xml but ConfigStamp and Command (see above).
    // ConfigStamp is set by the dialog on each edit; whichever screen has
    // the newest stamp wins, and the others copy its values into their own
    // config, so the dialog on any screen shows (and edits) the same
    // settings.
    readonly property var sharedKeys: cfg.keys().filter(function (k) {
        // keys() also lists each setting's default, as <Name>Default.
        return !k.endsWith("Default") && k !== "ConfigStamp" && k !== "Command";
    })

    function _stampOf(value) {
        var n = Number(value);
        return isFinite(n) ? n : 0;
    }

    // A list, and a color, read from the settings can stay a reference to
    // them (see "A QML value type" in AGENTS.md): a color kept that way was
    // lost when its monitor was unplugged. Array.isArray() is false for a
    // list from the settings, whose slice() makes a real one.
    function _copyOf(value) {
        if (value && typeof value === "object" && typeof value.slice === "function") {
            return value.slice();
        }
        return value && value.r !== undefined ? Qt.color(String(value)) : value;
    }

    function syncConfig() {
        var mine = {};
        for (var i = 0; i < sharedKeys.length; i++) {
            mine[sharedKeys[i]] = _copyOf(cfg[sharedKeys[i]]);
        }
        SpanState.offerConfig(_stampOf(cfg.ConfigStamp), mine);
        adoptSharedConfig();
    }

    property list<string> _strings
    function adoptSharedConfig() {
        var shared = SpanState.sharedConfig;
        if (shared === null || SpanState.configStamp <= _stampOf(cfg.ConfigStamp)) {
            return;
        }
        for (var i = 0; i < sharedKeys.length; i++) {
            var value = _copyOf(shared[sharedKeys[i]]);
            if (Array.isArray(value)) {
                // As a list of strings, the settings' own type, not as a
                // JavaScript array.
                _strings = value;
                value = _strings;
            }
            cfg[sharedKeys[i]] = value;
        }
        cfg.ConfigStamp = String(SpanState.configStamp);
        cfg.writeConfig();
        console.info(SpanState.logPrefix + root.myScreenName + " now uses the settings changed on another monitor");
    }

    Connections {
        target: SpanState
        function onConfigStampChanged() {
            root.adoptSharedConfig();
        }
    }

    // Apply in the dialog stamps this screen's settings: offer them right
    // away, so the other screens take them now rather than at the next
    // image change. Not at once: the dialog writes the settings one by one,
    // in the order of main.xml, and the ones after the stamp would be
    // shared with their old values. (Adopting another screen's settings
    // changes the stamp too; offering an equal stamp does nothing.) Then
    // scan again: the interval, the order and the folders reach SpanState
    // only through a scan, which otherwise waits for the next tick, so
    // going from 15 minutes to 5 seconds took 15 minutes. After that, so
    // every screen has adopted the new settings first: a screen still on
    // the old ones would claim a scan of them. One screen scans (the claim
    // is per settings and tick).
    readonly property string ownStamp: cfg.ConfigStamp || ""
    onOwnStampChanged: {
        later(function () { root.syncConfig(); });
        later(function () { root.rescan(); });
    }

    // -- keeping geometry current --
    // Geometry is computed when an image loads, not bound, so it has to be
    // refreshed by hand whenever something it depends on changes: this
    // screen's own size, or any screen's position, size or pixel density,
    // or which screens run the wallpaper.
    // Without this, a display that appears for a moment (a TV being turned
    // on) left a screen drawing its image at a stale size - Plasma briefly
    // resizes or rebuilds the wallpaper views, and the size taken during
    // that moment stuck until the next rotation. Debounced, so a burst of
    // changes (a TV powering on can flip the layout back and forth for a
    // while) settles into one recompute against the final layout.
    readonly property string screenLayout: {
        var screens = SpanState.screens;
        var parts = [];
        for (var i = 0; i < screens.length; i++) {
            var s = screens[i];
            parts.push([s.virtualX, s.virtualY, s.width, s.height, s.pixelDensity].join(","));
        }
        return parts.join(";") + "|" + root.width + "x" + root.height;
    }
    onScreenLayoutChanged: geomRefresh.restart()

    Timer {
        id: geomRefresh
        interval: 1500
        onTriggered: root.refreshGeometry()
    }

    // -- cross-screen spanning geometry --
    readonly property string myScreenName: Screen.name
    // The name this screen is counted under in SpanState.screens; null
    // until it is.
    property var shownOnName: null
    function countScreen() {
        if (shownOnName !== myScreenName) {
            if (shownOnName !== null) {
                SpanState.shownOn(shownOnName, false);
            }
            shownOnName = myScreenName;
            SpanState.shownOn(shownOnName, true);
            showCurrent();
        }
    }
    // Deferred: the name is first read while a binding that depends on
    // SpanState.screens (currentSource) is being worked out, and counting
    // the screen then made that binding a loop.
    onMyScreenNameChanged: later(function () { root.countScreen(); })
    Component.onDestruction: {
        releaseProbe(layerA);
        releaseProbe(layerB);
        if (shownOnName !== null) {
            SpanState.shownOn(shownOnName, false);
        }
    }
    readonly property real myVX: Screen.virtualX
    readonly property real myVY: Screen.virtualY

    // All span geometry is worked out on a shared "desk" (see desk.js),
    // plus which screen on it is this one.
    function deskLayout() {
        var desk = Desk.layout(SpanState.screens, root.matchPhysicalSize, root.monitorSizes);
        // Find this screen by connector name first (a mirrored screen is one
        // of the names of the entry it shares): while the layout is
        // changing, this item's own position can lag behind the screen list,
        // and a position match would then pick the wrong screen.
        desk.me = desk.list[0];
        desk.found = false;
        for (var m = 0; m < desk.list.length; m++) {
            var d = desk.list[m];
            if (root.myScreenName !== "" ? d.names.indexOf(root.myScreenName) !== -1
                                         : (d.x === root.myVX && d.y === root.myVY)) {
                desk.me = d;
                desk.found = true;
                break;
            }
        }
        return desk;
    }

    // This screen's place in the row of screens, left to right, counting
    // mirrors once (the desk's order, like SpanState.screenCount). A screen
    // not in the list yet goes by its own position.
    function myScreenIndex() {
        var desk = deskLayout();
        if (desk.found) {
            return desk.list.indexOf(desk.me);
        }
        var i = 0;
        while (i < desk.list.length
               && (desk.list[i].x < root.myVX || (desk.list[i].x === root.myVX && desk.list[i].y < root.myVY))) {
            i++;
        }
        return i;
    }

    // Geometry for a display layer: where to position/size it so it shows
    // the right content for this screen. Pure function of (isSpan,
    // probeSize) - each of the two crossfade layers calls this with its
    // own state, since they can be showing images of different kinds/
    // aspect ratios mid-transition. Every span branch picks a box on the
    // desk; toLocal() converts it into this screen's own pixels. `desk` is
    // deskLayout(), given when the caller already has it.
    function computeGeomFor(isSpan, probeSize, desk) {
        if (!isSpan) {
            return { w: root.width, h: root.height, x: 0, y: 0, stretch: false };
        }
        desk = desk || deskLayout();
        var me = desk.me;
        function toLocal(b, stretch) {
            return {
                w: b.w / me.f,
                h: b.h / me.f,
                x: (b.x - me.dx) / me.f,
                y: (b.y - me.dy) / me.f,
                stretch: stretch
            };
        }

        // A full-width image (see Desk.isFullWidth()): each slice goes to
        // one screen.
        if (Desk.isFullWidth(desk, probeSize.width, probeSize.height)) {
            // Each slice is one reference-screen-sized unit on the desk,
            // laid out so the reference screen's own slice sits exactly
            // on it. Every other screen shows whatever part of its slice
            // it physically covers: a smaller screen next to the
            // reference loses its slice's outer edge, never the edge at
            // the seam, and its vertical crop follows its real alignment.
            //
            // Stretch, not PreserveAspectCrop: the slice's aspect only
            // matches the screen's within 3%, and PreserveAspectCrop
            // would absorb that gap with its own crop centered on this
            // layer's box - not on this screen's window into it - so the
            // seam would drift off the bezel toward the top and bottom
            // of any non-reference screen. Stretch maps source pixels to
            // exactly this box, so all screens agree on every pixel, at
            // the cost of an imperceptible sub-3% non-uniform stretch.
            return toLocal(Desk.slicesBox(desk), true);
        }
        // A panorama: cover-fit (PreserveAspectCrop) onto a box on the desk,
        // then crop out this screen. Centered on the join, the image's
        // middle stays on the middle bezel, like a full-width image's seam,
        // even when the screens differ in size or shape: always with Center
        // on the bezel, and by default for images made of one part per
        // monitor for other monitors (two 16:10 halves on 16:9 screens),
        // which the full-width test above doesn't take. Any other panorama
        // gets the box around every screen, which cuts off the least.
        var onJoin = root.spanFit === 1 || Desk.isMultiPart(desk, probeSize.width, probeSize.height);
        return toLocal(onJoin ? Desk.joinBox(desk) : desk.box, false);
    }

    // Plasma keeps its splash screen up until `loading` clears. It clears
    // when the first picture is decoded, or here when there is nothing to
    // show (no folders, or only empty ones).
    readonly property bool nothingToShow: SpanState.scanCompleted !== ""
        && SpanState.spanImages.length + SpanState.singleImages.length === 0
    onNothingToShowChanged: {
        if (nothingToShow) {
            root.loading = false;
        }
    }

    Component.onCompleted: {
        SpanState.matchColors = similarColors;
        SpanState.matchStrength = similarStrength;
        countScreen();
        root.loading = !nothingToShow;
        SpanState.logDesk(deskLayout());
        syncConfig();
        SpanState.startFollowing(hasFolders());
        later(function () { root.rescan(); });
        started = true;
    }

    Item {
        anchors.fill: parent
        clip: true

        ImageLayer {
            id: layerA
            z: root.front === layerA ? 1 : 0
            shown: root.front === layerA && root.pending !== layerA
            singleFillMode: root.singleFillMode
            blurBackdrop: root.singleBlur
            backdropColor: root.singleColor
            onBackdropReadyChanged: root.layerChanged(layerA)
            onStatusChanged: root.layerChanged(layerA)
            onFaded: root.layerFaded(layerA)
            onMeasured: root.layerMeasured(layerA)
        }

        ImageLayer {
            id: layerB
            z: root.front === layerB ? 1 : 0
            shown: root.front === layerB && root.pending !== layerB
            opacity: 0
            singleFillMode: root.singleFillMode
            blurBackdrop: root.singleBlur
            backdropColor: root.singleColor
            onBackdropReadyChanged: root.layerChanged(layerB)
            onStatusChanged: root.layerChanged(layerB)
            onFaded: root.layerFaded(layerB)
            onMeasured: root.layerMeasured(layerB)
        }
    }
}
