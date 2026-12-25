/*
    The "desk" that spanned images are laid out on, shared by main.qml
    (which places the images) and config.qml (which greys out the settings
    that make no difference for the connected monitors).
*/
.pragma library

// Monitor size corrections (the MonitorSizes setting) are kept per make and
// model, since every monitor of a model has the same size; per connector
// only when the monitor doesn't say what it is.
function monitorKey(s) {
    var model = [s.manufacturer, s.model].filter(function (p) { return p; }).join(" ");
    return model !== "" ? model : s.name;
}

// MonitorSizes entries are "<monitorKey>=<diagonal in inches>".
function parseSizes(entries) {
    var sizes = {};
    for (var i = 0; i < (entries ? entries.length : 0); i++) {
        var e = String(entries[i]);
        var at = e.lastIndexOf("=");
        var inches = parseFloat(e.slice(at + 1));
        if (at > 0 && isFinite(inches) && inches > 0) {
            sizes[e.slice(0, at)] = inches;
        }
    }
    return sizes;
}

// Pixels per millimetre as the monitor reports it (its EDID size, through
// Qt's pixelDensity, which is in the same logical pixels as its width and
// height); 0 if it reports none.
//
// On Wayland Qt gets a panel's size as it was made, also when the monitor
// is turned to portrait, and averages the pixels per mm of the two sides:
// height over width and width over height. That is (a + 1/a) / 2 times too
// many, for a the monitor's shape: 17% for 16:9. X11's size is turned with
// the monitor. A panel made in portrait can't be told from a turned one;
// it is rare, and its size can be corrected. Exactly 100 DPI is
// what Qt says when there is no size.
function reportedDensity(s) {
    var d = s.pixelDensity;
    if (!isFinite(d) || d <= 0) {
        return 0;
    }
    if (s.height > s.width && Qt.platform.pluginName.indexOf("wayland") === 0 && Math.abs(d * 25.4 - 100) > 0.0001) {
        return d / ((s.width / s.height + s.height / s.width) / 2);
    }
    return d;
}

// The diagonal in inches the monitor reports; 0 if it reports none.
function reportedInches(s) {
    var d = reportedDensity(s);
    return d > 0 ? Math.hypot(s.width, s.height) / d / 25.4 : 0;
}

// Pixels per millimetre: from the user's correction if there is one, else
// as reported.
function density(s, sizes) {
    var inches = sizes[monitorKey(s)];
    if (inches !== undefined) {
        return Math.hypot(s.width, s.height) / (inches * 25.4);
    }
    return reportedDensity(s);
}

// Screens at distinct positions; mirrored screens count once.
function screenCount(screens) {
    var seen = {};
    var n = 0;
    for (var i = 0; i < screens.length; i++) {
        var key = screens[i].virtualX + "," + screens[i].virtualY;
        if (seen[key] === undefined) {
            seen[key] = true;
            n++;
        }
    }
    return n;
}

// The desk is the real, physical arrangement of the screens, measured in
// the largest screen's pixels. Screens differ in pixel size (a 23" 1080p
// pixel is ~14% bigger than a 27" 1440p one), so mapping the image
// pixel-for-pixel across screens makes it visibly larger on the coarser
// one even though a screenshot looks perfect. Each screen's `f` is how many
// reference pixels one of its own pixels spans; 1 when matchPhysicalSize
// is off or a screen's size is unknown.
//
// Placement on the desk follows the display configuration: horizontally,
// screens are chained outward from the reference screen so neighbors stay
// touching (any pixel gap is kept); vertically, a screen keeps its
// relative alignment against the reference - top, centered, bottom, or
// anything in between - measured as a fraction of the height difference.
// This assumes one row of screens, like the full-width format itself.
//
// Mirrored screens (at the same position) are one place on the desk and
// show the same part of the image; `names` lists them all. Counted
// separately, they threw off everything that counts screens: the
// full-width test, where the slices go and which join is the middle one.
// The one with the most pixels stands for them, and of equal ones the one
// with the smallest pixels: a TV or projector mirroring a desk monitor
// mustn't give that place on the desk its own size.
function layout(screens, matchPhysicalSize, sizes) {
    var list = [];
    var at = {};
    for (var i = 0; i < screens.length; i++) {
        var s = screens[i];
        var d = { name: s.name, names: [s.name], x: s.virtualX, y: s.virtualY, w: s.width, h: s.height, density: density(s, sizes) };
        var key = d.x + "," + d.y;
        var twin = at[key];
        if (twin === undefined) {
            list.push(d);
            at[key] = d;
        } else if (d.w * d.h > twin.w * twin.h
                   || (d.w * d.h === twin.w * twin.h && d.density > twin.density)) {
            d.names = twin.names.concat(d.names);
            list[list.indexOf(twin)] = d;
            at[key] = d;
        } else {
            twin.names.push(d.name);
        }
    }
    var known = true;
    for (var m = 0; m < list.length; m++) {
        known = known && list[m].density > 0;
    }
    // The reference is the largest screen: by its real size when every
    // screen's size is known, else by pixel count. A full-width image's
    // slices are sized to it (see main.qml's computeGeomFor()), so every
    // other screen has to fit inside one slice; by pixel count alone, a big
    // screen with few pixels (a TV) overflowed its slice.
    var usePhys = matchPhysicalSize && known;
    function size(d) {
        return usePhys ? (d.w / d.density) * (d.h / d.density) : d.w * d.h;
    }
    var ref = null;
    for (var r0 = 0; r0 < list.length; r0++) {
        if (ref === null || size(list[r0]) > size(ref)) {
            ref = list[r0];
        }
    }
    // Ordered left-to-right, then top-to-bottom among screens sharing a
    // virtualX. Ordering on virtualX alone collapsed a stacked pair to one
    // index.
    list.sort(function (a, b) { return (a.x - b.x) || (a.y - b.y); });
    var refIndex = list.indexOf(ref);
    for (var j = 0; j < list.length; j++) {
        var e = list[j];
        e.f = usePhys ? ref.density / e.density : 1;
        e.dw = e.w * e.f;
        e.dh = e.h * e.f;
        // Vertically, the screen keeps its alignment against the reference
        // as a fraction t of the range from top-aligned (0) to
        // bottom-aligned (1). Any offset beyond that range is added as it
        // is, like the gaps between screens below: stretching t past it
        // blew up when the heights differed by a pixel or two.
        var dh = ref.h - e.h;
        var t = Math.abs(dh) < 1 ? 0 : Math.min(1, Math.max(0, (e.y - ref.y) / dh));
        e.dy = ref.y + t * (ref.h - e.dh) + (e.y - ref.y - t * dh);
    }
    if (ref !== null) {
        ref.dx = ref.x;
    }
    for (var l = refIndex - 1; l >= 0; l--) {
        var gapL = list[l + 1].x - (list[l].x + list[l].w);
        list[l].dx = list[l + 1].dx - gapL - list[l].dw;
    }
    for (var r = refIndex + 1; r < list.length; r++) {
        var gapR = list[r].x - (list[r - 1].x + list[r - 1].w);
        list[r].dx = list[r - 1].dx + list[r - 1].dw + gapR;
    }
    var minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
    for (var k = 0; k < list.length; k++) {
        minX = Math.min(minX, list[k].dx);
        minY = Math.min(minY, list[k].dy);
        maxX = Math.max(maxX, list[k].dx + list[k].dw);
        maxY = Math.max(maxY, list[k].dy + list[k].dh);
    }
    return { list: list, ref: ref, refIndex: refIndex, usePhys: usePhys,
             box: { x: minX, y: minY, w: maxX - minX, h: maxY - minY } };
}

// Whether an image is full-width: as wide as all the screens together
// (the "dual monitor wallpaper" packs), rather than a panorama of some
// other shape. Cut into one equal slice per screen, a slice has the shape
// of every screen, within 3%. Every screen, not just the asking one:
// tested against its own shape alone, screens of different shapes (a 16:9
// next to a 21:9) disagreed, one cutting the image into slices and the
// other placing it as a panorama, and the two didn't meet at the join.
// The slices have the size of the reference screen, so a screen that
// reaches above or below it, or past the outermost slice (a slightly wider
// one, or a gap between the screens), would be left with a black strip:
// then no image is full-width, and one of this shape goes on the join
// (isMultiPart()), scaled to cover every screen. Less than a pixel doesn't
// count.
function isFullWidth(desk, imageW, imageH) {
    if (desk.list.length === 0 || !(imageW > 0) || !(imageH > 0)) {
        return false;
    }
    var slices = slicesBox(desk), b = desk.box;
    return b.x >= slices.x - 0.5 && b.x + b.w <= slices.x + slices.w + 0.5
        && b.y >= slices.y - 0.5 && b.y + b.h <= slices.y + slices.h + 0.5
        && slicesFit(desk, imageW, imageH);
}

// Where a full-width image goes: one slice of the reference screen's size
// per screen, with the reference screen's own slice exactly on it.
function slicesBox(desk) {
    var ref = desk.ref;
    return { x: ref.dx - desk.refIndex * ref.dw, y: ref.dy, w: ref.dw * desk.list.length, h: ref.dh };
}

// Cut into one equal slice per screen, a slice has the shape of every
// screen, within 3%.
function slicesFit(desk, imageW, imageH) {
    var unitAspect = (imageW / desk.list.length) / imageH;
    return desk.list.every(function (d) {
        var aspect = d.w / d.h;
        return Math.abs(unitAspect - aspect) / aspect < 0.03;
    });
}

// Common monitor shapes, width to height: 16:9, 16:10, 4:3, 5:4, 3:2 and
// 21:9 (64:27, as 2560x1080; 3440x1440 is within 1% of it).
var MONITOR_SHAPES = [16 / 9, 16 / 10, 4 / 3, 5 / 4, 3 / 2, 64 / 27];

// Whether a panorama looks like a wallpaper made of one part per screen
// for monitors of another shape: cut into one equal slice per screen, a
// slice has a common monitor shape, within 3%, like isFullWidth(), or the
// shape of these screens when isFullWidth() refused only their places. Two
// 16:10 halves on two 16:9 monitors, or two 16:9 halves on a 16:10 laptop
// next to a 16:9 monitor, where nothing is full-width. Its middle goes on
// the middle join (joinBox()) even with Always center on the bezel off, so its
// parts still meet on the bezel. One screen has no join.
function isMultiPart(desk, imageW, imageH) {
    var n = desk.list.length;
    if (n < 2 || !(imageW > 0) || !(imageH > 0)) {
        return false;
    }
    var unitAspect = (imageW / n) / imageH;
    return slicesFit(desk, imageW, imageH) || MONITOR_SHAPES.some(function (shape) {
        return Math.abs(unitAspect - shape) / shape < 0.03;
    });
}

// Horizontal middle of the screen row on the desk, counted in screens,
// not pixels: with an even count, the bezel between the two middle
// screens; with an odd count, the center of the middle screen.
function middleJoinX(desk) {
    var n = desk.list.length;
    if (n % 2 === 0) {
        return desk.list[n / 2].dx;
    }
    var mid = desk.list[(n - 1) / 2];
    return mid.dx + mid.dw / 2;
}

// The box a panorama covers when it's centered on the join (SpanFit 1, or
// isMultiPart()):
// the smallest rectangle around every screen whose center is on the middle
// join horizontally and on the largest screen's middle vertically.
function joinBox(desk) {
    var cx = middleJoinX(desk);
    var cy = desk.ref.dy + desk.ref.dh / 2;
    var b = desk.box;
    var halfW = Math.max(cx - b.x, b.x + b.w - cx);
    var halfH = Math.max(cy - b.y, b.y + b.h - cy);
    return { x: cx - halfW, y: cy - halfH, w: 2 * halfW, h: 2 * halfH };
}
