/*
    One of main.qml's two crossfading picture layers: the picture, where it
    goes on this screen (`geom`, from main.qml's computeGeomFor()), an
    invisible probe that measures a spanned picture's shape, and, behind an
    individual picture that doesn't cover the screen, a backdrop.
*/
import QtQuick
import QtQuick.Effects

Image {
    id: layer

    // The picture this layer is for. `source` is set to it by main.qml
    // once the picture can be placed (see `placed`), so it is decoded once,
    // at its final size: decoding a spanned picture before its shape was
    // known decoded it a second time whenever the shape turned out to be
    // full-width.
    property string picture: ""
    // Whether the picture is spanned across all screens.
    property bool span: false
    // A spanned picture's natural size; (0, 0) until measured, (-1, -1) if
    // it couldn't be.
    property size probeSize: Qt.size(0, 0)
    // The picture's key in SpanState's probe cache (main.qml's _probeKey()),
    // and whether this layer probes it for every screen: when it doesn't,
    // main.qml fills probeSize in once another screen has measured it.
    property string probeKey: ""
    property bool probeOwned: false
    // Whether `geom` can be final: a spanned picture is placed by its shape.
    readonly property bool placed: !span || probeSize.width !== 0
    property var geom: ({ w: 1, h: 1, x: 0, y: 0, stretch: false })
    // How an individual picture fills the screen, an Image.fillMode value:
    // PreserveAspectCrop, Stretch, PreserveAspectFit, Pad or Tile (the
    // SingleFillMode setting). A spanned picture is placed by `geom` alone.
    property int singleFillMode: Image.PreserveAspectCrop
    // What shows where a fitted or centered individual picture leaves the
    // screen free: a blurred copy of the picture, or the color alone.
    property bool blurBackdrop: true
    property color backdropColor: "black"
    readonly property bool hasBackdrop: !span && (singleFillMode === Image.PreserveAspectFit
                                                  || singleFillMode === Image.Pad)
    // The blurred copy is decoded (or can't be): main.qml fades the layer
    // in only then, so the backdrop doesn't appear after the picture.
    readonly property bool blurred: hasBackdrop && blurBackdrop
    readonly property bool backdropReady: !blurred
        || backdrop.status === Image.Ready || backdrop.status === Image.Error
    property int fadeDuration: 900
    readonly property bool fading: fade.running
    // Fading in, on top of the other layer.
    readonly property bool fadingIn: fade.running && fade.to === 1

    // A fade is over (the opacity is 0 or 1).
    signal faded()

    // probeSize has just been measured (or failed to be).
    signal measured()

    x: geom.x
    y: geom.y
    width: geom.w
    height: geom.h
    // Stretch for the full-width branch of computeGeomFor() (see its
    // "stretch: true" comment) - PreserveAspectCrop there would silently
    // re-crop around this box's own center, which isn't this screen's own
    // display window whenever it's non-zero.
    fillMode: span ? (geom.stretch ? Image.Stretch : Image.PreserveAspectCrop)
                   : shrunk ? Image.PreserveAspectFit : singleFillMode
    asynchronous: true
    cache: false
    // The picture on show is decoded again when its size changes (monitors
    // that come, go or move, their sizes, the display scaling). It stays
    // until then, rather than leave the monitor black. Not while a new
    // picture is loading (`shown`, from main.qml), which may be decoded
    // twice (decodeAgain()) and mustn't be seen before. Qt has this since 6.8.
    property bool shown: false
    onShownChanged: retain(shown)
    function retain(on) {
        [layer, backdrop].forEach(function (image) {
            if (image.retainWhileLoading !== undefined) {
                image.retainWhileLoading = on;
            }
        });
    }
    // Photos taken with the camera on its side say so in their EXIF data.
    autoTransform: true
    // In the monitor's own pixels: with display scaling, one of the item's
    // is several of them. With Pad and Tile this also keeps a picture
    // larger than the screen inside it: it is scaled down to fit, never up.
    // Those two draw the picture at its decoded size, so they go by the
    // item's pixels, or a small picture would change size with the scale.
    readonly property bool byDecodedSize: !span && !shrunk && (singleFillMode === Image.Pad || singleFillMode === Image.Tile)
    // The window's scale, not the screen's: on Wayland the screen says 2 for
    // 150%. Before Qt 6.11 the window doesn't tell.
    readonly property real monitorScale: Window.window && Window.window.devicePixelRatio || Screen.devicePixelRatio
    readonly property real pixelScale: byDecodedSize ? 1 : monitorScale
    readonly property size decodeSize: Qt.size(Math.round(width * pixelScale), Math.round(height * pixelScale))
    sourceSize: turned ? Qt.size(decodeSize.height, decodeSize.width) : decodeSize

    // Pad on a scaled monitor, for a picture that was scaled down: fitting
    // it at the monitor's pixels puts it at the same place, sharp.
    property bool shrunk: false
    // Qt scales a picture to sourceSize first and then turns it by its EXIF
    // data, so one turned a quarter comes out for a screen on its side: too
    // small to cover this one, or too large to fit in it. It is decoded
    // again with the sides of sourceSize swapped.
    property bool turned: false
    // Called when the picture is Ready. True if it has to be decoded again.
    function decodeAgain() {
        var w = implicitWidth - decodeSize.width, h = implicitHeight - decodeSize.height;
        // With PreserveAspectFit Qt decodes to cover sourceSize, as with
        // Crop, or to fit in it, depending on the fill modes the item had
        // before. Larger is fine there: it is only bad if both sides are
        // too small.
        if (!turned && (fillMode === Image.PreserveAspectCrop ? Math.min(w, h) < -1
                        : fillMode === Image.PreserveAspectFit ? Math.max(w, h) < -1 : Math.max(w, h) > 1)) {
            turned = true;
            return true;
        }
        if (!span && !shrunk && singleFillMode === Image.Pad && monitorScale > 1
                && (implicitWidth >= decodeSize.width || implicitHeight >= decodeSize.height)) {
            shrunk = true;
            return true;
        }
        return false;
    }
    // Another picture, or another fill mode.
    onPictureChanged: {
        shrunk = false;
        turned = false;
    }
    onSingleFillModeChanged: shrunk = false
    // Or another size of the monitor, on which it may fit as it is: a fitted
    // picture would be enlarged. decodeAgain() decides anew. Not on
    // decodeSize, which `shrunk` itself changes.
    onWidthChanged: shrunk = false
    onHeightChanged: shrunk = false
    onMonitorScaleChanged: shrunk = false

    // From the opacity it has now.
    function fadeTo(value) {
        fade.to = value;
        fade.restart();
    }
    function finishFade() {
        fade.complete();
    }
    NumberAnimation {
        id: fade
        target: layer
        property: "opacity"
        duration: layer.fadeDuration
        easing.type: Easing.InOutQuad
        onFinished: layer.faded()
    }
    // As one picture: faded each on its own, the backdrop would show
    // through the picture. `layer` in an expression is the root's id; this
    // sets the item's own.
    layer.enabled: hasBackdrop && fadingIn

    // The backdrop. Children with a negative z are drawn under the picture.
    Rectangle {
        z: -2
        anchors.fill: parent
        visible: layer.hasBackdrop
        color: layer.backdropColor
    }
    // The picture again, covering the screen, at a quarter of the size: it
    // is only seen blurred. As a layer, so the effect gets it cropped (an
    // Image's own texture is the whole picture).
    Image {
        id: backdrop
        anchors.fill: parent
        visible: false
        asynchronous: true
        cache: false
        autoTransform: true
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(Math.ceil(layer.width / 4), Math.ceil(layer.height / 4))
        source: layer.blurred ? layer.source : ""
        // The item's own layer again.
        layer.enabled: layer.blurred
        layer.textureSize: Qt.size(Math.ceil(width / 4), Math.ceil(height / 4))
    }
    // Made only while the backdrop is blurred: with the default fill mode
    // it never is, and an idle MultiEffect still costs its shaders.
    Loader {
        z: -1
        anchors.fill: parent
        active: layer.blurred
        visible: backdrop.status === Image.Ready
        sourceComponent: MultiEffect {
            source: backdrop
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1
            blurMax: 64
        }
    }

    // Loads a spanned picture on its own, to learn its true shape (needed
    // to tell a full-width picture apart from a panorama; see
    // computeGeomFor()). Only the width/height ratio is ever used, so a
    // thumbnail is enough: decoding at native resolution cost up to
    // hundreds of MB of RGBA for a large panorama, once per screen, to read
    // two integers. libjpeg does scaled DCT decode, so for JPEG the full
    // bitmap never exists. Height 0 means "preserve aspect ratio".
    // sourceSize reads back as the *requested* size (1024x0), so the
    // natural size is read from implicitWidth/implicitHeight, which reflect
    // the loaded pixmap. Only on the screen that probes the picture for all
    // of them (`probeOwned`); skipped when probeSize is already known.
    Image {
        visible: false
        asynchronous: true
        cache: false
        autoTransform: true
        sourceSize: Qt.size(1024, 0)
        source: layer.span && layer.probeOwned && layer.probeSize.width === 0 ? layer.picture : ""
        onStatusChanged: {
            if (status === Image.Ready) {
                layer.probeSize = Qt.size(implicitWidth, implicitHeight);
                layer.measured();
            } else if (status === Image.Error) {
                layer.probeSize = Qt.size(-1, -1);
                layer.measured();
            }
        }
    }
}
