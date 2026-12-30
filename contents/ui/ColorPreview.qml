/*
    The Similar colors preview, a window of its own opened from config.qml:
    a few turns of the user's own individual images, one per monitor
    position, grouped by color the way the slideshow groups them
    (colors.js) at the chosen strength. Each image carries the two colors
    read from it. The images are a fresh shuffle, not the slideshow's own
    next turns: the settings page has its own QML engine and can't see
    those.

    Nothing is listed or read while the window is closed. Colors are read
    from 16x16 copies, as main.qml reads them.
*/
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "colors.js" as Colors
import "images.js" as Images

Window {
    id: root

    // The translation domain of every i18nd*() call in this file.
    readonly property string td: "plasma_wallpaper_com.github.vasilkalchev.multimonitorslideshow"

    // The ticked individual folders.
    property var folders: []
    // The screens the wallpaper shows on.
    property var screens: Qt.application.screens
    // 0 (Off) to 5, and the name of each step.
    property int strength: 0
    property var strengthNames: []
    // The width of the widest name, so the header doesn't move.
    property real strengthNameWidth: 0
    // The slider here was moved: the settings page stores the value.
    signal strengthEdited(int value)
    // How many turns are shown.
    property int turnsShown: 6

    readonly property bool active: visible

    title: i18nd(td, "Similar Colors Preview")
    // Sized to its content and not resizable: as wide as a turn or the
    // header, whichever is wider, and as tall as all the turns (at most most
    // of the screen, then it scrolls, and is wider by the scroll bar). The
    // available height is that of all screens together, so the screen's own
    // counts too.
    readonly property real wholeWidth: Math.max(contentWidth, header.implicitWidth, Kirigami.Units.gridUnit * 20)
    readonly property real wholeHeight: header.implicitHeight + contentHeight + 1 + footer.implicitHeight
    readonly property real mostHeight: screen ? Math.round(Math.min(screen.height, screen.desktopAvailableHeight) * 0.9) : Infinity
    readonly property real fitWidth: wholeWidth + (wholeHeight > mostHeight ? Math.ceil(scrollBarMetrics.implicitWidth) : 0)
    readonly property real fitHeight: Math.min(wholeHeight, mostHeight)
    QQC2.ScrollBar {
        id: scrollBarMetrics
        visible: false
        orientation: Qt.Vertical
    }
    width: fitWidth
    height: fitHeight
    minimumWidth: fitWidth
    maximumWidth: fitWidth
    minimumHeight: fitHeight
    maximumHeight: fitHeight
    color: Kirigami.Theme.backgroundColor

    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: root.close()
    }

    // The places that show an image at once, left to right: mirrored
    // screens are one. Each { w, h } for the tile's shape.
    readonly property var positions: {
        const byPos = {};
        const list = [];
        for (let i = 0; i < screens.length; i++) {
            const s = screens[i];
            const key = s.virtualX + "," + s.virtualY;
            if (byPos[key] === undefined) {
                byPos[key] = { x: s.virtualX, y: s.virtualY, w: s.width, h: s.height };
                list.push(byPos[key]);
            }
        }
        list.sort((a, b) => (a.x - b.x) || (a.y - b.y));
        return list;
    }

    // -- the images: every file of the folders, shuffled --
    // A fresh model per folder, with `folder` fixed at construction (see
    // "FolderListModel" in AGENTS.md).
    Instantiator {
        id: folderModels
        model: root.active ? root.folders : []
        delegate: FolderModel {
            required property string modelData
            wanted: modelData
            onSettledChanged: collect.restart()
            onStatusChanged: collect.restart()
            onCountChanged: collect.restart()
        }
        onObjectAdded: collect.restart()
        onObjectRemoved: collect.restart()
    }
    Timer {
        id: collect
        interval: 200
        onTriggered: root.shuffle()
    }

    property var sample: []
    // Every folder has been read since the window opened or they changed.
    property bool listed: false
    onActiveChanged: listed = false
    onFoldersChanged: listed = false
    function shuffle() {
        // An object: QML's Set looks through all it holds at every add.
        const seen = {};
        let settled = true;
        for (let m = 0; m < folderModels.count; m++) {
            const model = folderModels.objectAt(m);
            if (!model || !model.settled || model.missing) {
                settled = settled && model !== null && model.settled;
                continue;
            }
            for (let i = 0; i < model.count; i++) {
                seen[model.get(i, "fileUrl")] = true;
            }
        }
        const urls = Object.keys(seen);
        for (let i = urls.length - 1; i > 0; i--) {
            const j = Math.floor(Math.random() * (i + 1));
            const swap = urls[i];
            urls[i] = urls[j];
            urls[j] = swap;
        }
        sample = urls;
        listed = settled;
    }

    // -- the colors: of every card the turns shown can come from, at any
    // strength (whole chunks, so a chunk of 4 turns for 6 shown is 8) --
    readonly property int turnsToRead: {
        const max = Colors.turnsPerChunk(5, positions.length, sample.length);
        let most = turnsShown;
        for (let t = 2; t <= max; t++) {
            most = Math.max(most, Math.ceil(turnsShown / t) * t);
        }
        return most;
    }
    readonly property var toRead: active ? sample.slice(0, turnsToRead * positions.length) : []
    // url -> [dominant, average] as [r, g, b], or null when unreadable.
    // Kept across shuffles, so only new cards are read.
    property var colors: ({})
    function setColors(url, value) {
        if (colors[url] !== undefined) {
            return;
        }
        const map = Object.assign({}, colors);
        map[url] = value;
        colors = map;
    }
    readonly property int readCount: {
        let n = 0;
        for (let i = 0; i < toRead.length; i++) {
            if (colors[toRead[i]] !== undefined) {
                n++;
            }
        }
        return n;
    }
    readonly property bool reading: readCount < toRead.length

    // One image at a time, as main.qml does: the probe decodes it at
    // 16x16 and grabs itself, and a Canvas draws the grab and reads its
    // pixels (Colors.imageColors()). Both are drawn, in a box of no size
    // that clips them away: a hidden item grabs as nothing, and a hidden
    // Canvas doesn't paint.
    property string probing: ""
    onToReadChanged: readNext()
    function readNext() {
        if (probing !== "" && toRead.indexOf(probing) !== -1 && colors[probing] === undefined) {
            return;
        }
        let next = "";
        for (let i = 0; i < toRead.length && next === ""; i++) {
            if (colors[toRead[i]] === undefined) {
                next = toRead[i];
            }
        }
        probing = next;
        probe.source = next;
        if (next !== "") {
            probeTimeout.restart();
        }
    }
    function probed(value) {
        const url = probing;
        probeTimeout.stop();
        probing = "";
        probe.source = "";
        if (url !== "") {
            setColors(url, value);
        }
        Qt.callLater(function () { root.readNext(); });
    }

    Item {
        width: 0
        height: 0
        clip: true

        Image {
            id: probe
            width: 16
            height: 16
            sourceSize: Qt.size(16, 16)
            asynchronous: true
            cache: false
            onStatusChanged: {
                if (root.probing === "") {
                    return;
                }
                if (status === Image.Ready) {
                    const url = root.probing;
                    const started = grabToImage(function (result) {
                        if (root.probing === url) {
                            probeCanvas.grabOf = url;
                            probeCanvas.grab = result.url;
                            probeCanvas.requestPaint();
                        }
                    });
                    if (!started) {
                        root.probed(null);
                    }
                } else if (status === Image.Error) {
                    root.probed(null);
                }
            }
        }
        Canvas {
            id: probeCanvas
            width: 16
            height: 16
            property string grab: ""
            property string grabOf: ""  // the image it was taken from
            onPaint: {
                const grabbed = grab;
                grab = "";
                // Too late (probeTimeout): another image is being read.
                if (grabbed === "" || root.probing !== grabOf) {
                    return;
                }
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                ctx.drawImage(grabbed, 0, 0, width, height);
                const colors = Colors.imageColors(ctx.getImageData(0, 0, width, height).data);
                unloadImage(grabbed);
                root.probed(colors);
            }
        }
    }
    // An image whose colors don't come (one that can't be read) gets none.
    Timer {
        id: probeTimeout
        interval: 3000
        onTriggered: root.probed(null)
    }

    // -- the turns shown: the first ones, chunk after chunk, as the
    // slideshow deals them --
    readonly property var turns: {
        const n = positions.length;
        if (n < 1 || sample.length === 0) {
            return [];
        }
        if (sample.length < n) {
            // Fewer images than monitors: some show the same one.
            return [positions.map((p, i) => sample[i % sample.length])];
        }
        const t = strength > 0 ? Colors.turnsPerChunk(strength, n, sample.length) : 0;
        let list = [];
        if (t >= 2 && !reading) {
            for (let i = 0; i + t * n <= sample.length && list.length < turnsShown; i += t * n) {
                list = list.concat(Colors.groupByColor(sample.slice(i, i + t * n), n, colors));
            }
        } else {
            for (let i = 0; i + n <= sample.length && list.length < turnsShown; i += n) {
                list.push(sample.slice(i, i + n));
            }
        }
        return list.slice(0, turnsShown);
    }

    // -- the view --
    // Turns are rows of tiles, one tile per monitor position, each as
    // high as tileHeight and shaped like its monitor; under each tile, the
    // two colors read from it.
    readonly property real tileHeight: Kirigami.Units.gridUnit * 5
    readonly property real tileSpacing: Kirigami.Units.smallSpacing
    readonly property real swatchHeight: Math.round(Kirigami.Units.gridUnit * 0.6)
    readonly property real swatchGap: Kirigami.Units.smallSpacing
    readonly property real rowSpacing: Kirigami.Units.largeSpacing
    readonly property real pad: Kirigami.Units.largeSpacing
    // The turn numbers' column.
    readonly property real numberWidth: Kirigami.Units.gridUnit

    function tileWidth(pos) {
        return Math.round(tileHeight * pos.w / Math.max(1, pos.h));
    }
    readonly property real turnWidth: {
        let w = 0;
        for (let i = 0; i < positions.length; i++) {
            w += tileWidth(positions[i]);
        }
        return w + Math.max(0, positions.length - 1) * tileSpacing;
    }
    readonly property real rowHeight: tileHeight + swatchGap + swatchHeight
    // What the content area needs to show every turn without scrolling.
    readonly property real contentWidth: 2 * pad + numberWidth + Kirigami.Units.smallSpacing + turnWidth
    readonly property real contentHeight: 2 * pad + Math.max(1, turnsShown) * rowHeight
                                          + Math.max(0, turnsShown - 1) * rowSpacing

    readonly property bool grouping: strength > 0
    // While the colors are read the grouping can't be shown yet.
    readonly property bool waiting: grouping && reading

    function rgbColor(rgb) {
        return Qt.rgba(rgb[0], rgb[1], rgb[2], 1);
    }
    function hex(rgb) {
        return "#" + rgb.map(c => ("0" + Math.round(c * 255).toString(16)).slice(-2)).join("").toUpperCase();
    }
    readonly property color frameColor: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                                                Kirigami.Theme.textColor.b, 0.15)

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // -- header: the strength, and other images --
        // The same margin on every side as the settings dialog's button
        // row and the turns and footer here.
        QQC2.ToolBar {
            id: header
            Layout.fillWidth: true
            position: QQC2.ToolBar.Header
            padding: root.pad

            contentItem: RowLayout {
                spacing: Kirigami.Units.smallSpacing

                QQC2.Label {
                    text: i18nd(td, "Similar colors:")
                }
                QQC2.Slider {
                    from: 0
                    to: 5
                    stepSize: 1
                    snapMode: QQC2.Slider.SnapAlways
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 7
                    value: root.strength
                    onMoved: root.strengthEdited(value)
                    Accessible.name: i18nd(td, "Similar colors")
                    Accessible.description: root.strengthNames[value] || ""
                }
                QQC2.Label {
                    Layout.preferredWidth: root.strengthNameWidth
                    text: root.strengthNames[root.strength] || ""
                }
                Item {
                    Layout.fillWidth: true
                    Layout.minimumWidth: Kirigami.Units.largeSpacing
                }
                QQC2.ToolButton {
                    icon.name: "view-refresh"
                    display: QQC2.AbstractButton.IconOnly
                    text: i18nd(td, "Other images")
                    enabled: root.sample.length > 0
                    onClicked: root.shuffle()

                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    QQC2.ToolTip.text: text
                }
            }
        }

        // -- the turns --
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Kirigami.Theme.colorSet: Kirigami.Theme.View
            Kirigami.Theme.inherit: false
            color: Kirigami.Theme.backgroundColor

            QQC2.ScrollView {
                id: scroll
                anchors.fill: parent
                visible: root.turns.length > 0 && !root.waiting

                Column {
                    width: scroll.availableWidth
                    topPadding: root.pad
                    bottomPadding: root.pad
                    spacing: root.rowSpacing

                    Repeater {
                        model: root.turns
                        delegate: Row {
                            id: turnRow
                            required property var modelData
                            required property int index
                            x: Math.max(root.pad, Math.round((parent.width - width) / 2))
                            spacing: Kirigami.Units.smallSpacing

                            // The turn's number, level with the images.
                            QQC2.Label {
                                width: root.numberWidth
                                height: root.tileHeight
                                horizontalAlignment: Text.AlignRight
                                verticalAlignment: Text.AlignVCenter
                                font: Kirigami.Theme.smallFont
                                color: Kirigami.Theme.disabledTextColor
                                text: turnRow.index + 1
                            }

                            Row {
                                spacing: root.tileSpacing

                                Repeater {
                                    model: root.positions
                                    delegate: Column {
                                        id: tile
                                        required property var modelData
                                        required property int index
                                        readonly property string url: turnRow.modelData[index] || ""
                                        readonly property string name: decodeURIComponent(url.split("/").pop())
                                        readonly property var colors: root.colors[url] || null
                                        width: root.tileWidth(modelData)
                                        spacing: root.swatchGap

                                        // As Kirigami.ShadowedImage, which
                                        // can't turn a photo by its EXIF data.
                                        Kirigami.ShadowedTexture {
                                            width: parent.width
                                            height: root.tileHeight
                                            radius: Kirigami.Units.cornerRadius
                                            color: Kirigami.Theme.alternateBackgroundColor
                                            border.width: 1
                                            border.color: root.frameColor
                                            source: picture.status === Image.Ready ? pictureTexture : null

                                            Image {
                                                id: picture
                                                anchors.fill: parent
                                                source: tile.url
                                                autoTransform: true
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                readonly property real px: Math.max(width, height) * Screen.devicePixelRatio
                                                sourceSize: Qt.size(px, px)
                                            }
                                            ShaderEffectSource {
                                                id: pictureTexture
                                                sourceItem: picture
                                                hideSource: true
                                            }

                                            HoverHandler {
                                                id: imageHover
                                            }
                                            QQC2.ToolTip.visible: imageHover.hovered && tile.url !== ""
                                            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                            QQC2.ToolTip.text: Images.plainText(tile.name)
                                            Accessible.role: Accessible.Graphic
                                            Accessible.name: tile.name
                                        }

                                        // The most common color, then the
                                        // average: one bar, split in two.
                                        Item {
                                            width: tile.width
                                            height: root.swatchHeight
                                            opacity: tile.colors !== null ? 1 : 0

                                            Row {
                                                anchors.fill: parent

                                                Repeater {
                                                    model: [i18nd(td, "Most common color"), i18nd(td, "Average color")]
                                                    delegate: Kirigami.ShadowedRectangle {
                                                        required property string modelData
                                                        required property int index
                                                        readonly property real r: height / 2
                                                        width: tile.width / 2
                                                        height: root.swatchHeight
                                                        radius: 0
                                                        corners.topLeftRadius: index === 0 ? r : 0
                                                        corners.bottomLeftRadius: index === 0 ? r : 0
                                                        corners.topRightRadius: index === 1 ? r : 0
                                                        corners.bottomRightRadius: index === 1 ? r : 0
                                                        color: tile.colors ? root.rgbColor(tile.colors[index]) : "transparent"

                                                        HoverHandler {
                                                            id: swatchHover
                                                        }
                                                        QQC2.ToolTip.visible: swatchHover.hovered && tile.colors !== null
                                                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                                        QQC2.ToolTip.text: tile.colors ? modelData + " " + root.hex(tile.colors[index]) : ""
                                                        Accessible.role: Accessible.StaticText
                                                        Accessible.name: QQC2.ToolTip.text
                                                    }
                                                }
                                            }
                                            // One frame around both.
                                            Rectangle {
                                                anchors.fill: parent
                                                radius: height / 2
                                                color: "transparent"
                                                border.width: 1
                                                border.color: root.frameColor
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Kirigami.LoadingPlaceholder {
                anchors.centerIn: parent
                width: Math.min(parent.width - 2 * root.pad, Kirigami.Units.gridUnit * 12)
                visible: root.waiting && root.toRead.length > 0
                text: i18nd(td, "Reading colors…")
                determinate: true
                progressBar.from: 0
                progressBar.to: Math.max(1, root.toRead.length)
                progressBar.value: root.readCount
            }

            Kirigami.PlaceholderMessage {
                anchors.centerIn: parent
                width: parent.width - 2 * root.pad
                visible: root.turns.length === 0 && !root.waiting
                icon.name: "folder-pictures"
                text: root.folders.length === 0 ? i18nd(td, "No individual folders")
                    : !root.listed ? i18nd(td, "Reading the folders…") : i18nd(td, "No individual images")
                explanation: i18nd(td, "The preview uses the images of the ticked individual folders.")
            }
        }

        // -- footer: what is shown --
        Kirigami.Separator {
            Layout.fillWidth: true
        }
        QQC2.Label {
            id: footer
            Layout.fillWidth: true
            // Its height decides whether there is a scroll bar, so its width
            // mustn't follow from it.
            Layout.maximumWidth: root.wholeWidth
            Layout.preferredWidth: root.contentWidth
            padding: root.pad
            wrapMode: Text.WordWrap
            font: Kirigami.Theme.smallFont
            opacity: 0.7
            text: root.grouping
                  ? i18nd(td, "Random images from your individual folders, one row per turn, grouped by color as the slideshow groups them. Under each image: its most common color and its average color.")
                  : i18nd(td, "Similar colors is off: the images come in shuffle order, one row per turn.")
        }
    }
}
