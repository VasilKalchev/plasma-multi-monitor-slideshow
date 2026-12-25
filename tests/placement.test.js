"use strict";
// Where spanned images go: desk.js and main.qml's computeGeomFor(). The
// numbers are the worked example of docs/cropping.md.
const test = require("node:test");
const assert = require("node:assert/strict");
const path = require("node:path");
const { REPO, read, platform, Desk, mainQml, monitor } = require("./plugin.js");

const LEFT = monitor("DP-1", 0, 206, 1920, 1080);
const RIGHT = monitor("DP-2", 1920, 0, 2560, 1440);
LEFT.pixelDensity = 1 / 0.26496;
RIGHT.pixelDensity = 1 / 0.23273;
const PAIR = [LEFT, RIGHT];
const SAME = [monitor("A", 0, 0, 2560, 1440, 27), monitor("B", 2560, 0, 2560, 1440, 27)];
// The same monitors, one lower than the other's bottom.
const STEPPED = [SAME[0], monitor("B", 2560, 100, 2560, 1440, 27)];
const LAPTOP = [monitor("L", 0, 240, 1920, 1200, 14), monitor("M", 1920, 0, 2560, 1440, 27)];

const near = (actual, expected, tolerance = 1) =>
    assert.ok(Math.abs(actual - expected) <= tolerance, `${actual} is not ${expected} (±${tolerance})`);

function geometry(screens, me, w, h, options = {}) {
    return mainQml({ screens, me, ...options }).computeGeomFor(true, { width: w, height: h });
}

// The x in the image (0 to 1) at a monitor's left or right edge.
const imageX = (screen, g, edge) => ((edge === "right" ? screen.width : 0) - g.x) / g.w;

test("the desk of the example: physical sizes, touching, aligned", () => {
    const desk = Desk.layout(PAIR, true, {});
    const [l, r] = desk.list;
    assert.equal(desk.ref.name, "DP-2");
    assert.equal(r.f, 1);
    near(l.f, 1.1385, 0.0001);
    near(l.dx, -266);
    near(l.dx + l.dw, r.dx, 1e-9);
    near(l.dy, 120);
    near(desk.box.w, 4746);
    near(desk.box.h, 1440);
});

test("the two-part image of the example, in each monitor's pixels", () => {
    const r = geometry(PAIR, "DP-2", 5120, 1440);
    assert.deepEqual([r.w, r.h, r.x, r.y, r.stretch], [5120, 1440, -2560, 0, true]);
    const l = geometry(PAIR, "DP-1", 5120, 1440);
    near(l.w, 4497); near(l.h, 1265); near(l.x, -329); near(l.y, -106);
});

test("a two-part image splits on the bezel, whatever the sizes", () => {
    for (const screens of [PAIR, SAME, STEPPED, PAIR.map((s) => ({ ...s, virtualY: 0 }))]) {
        for (const matchPhysicalSize of [true, false]) {
            const [a, b] = screens;
            near(imageX(a, geometry(screens, a.name, 3840, 1080, { matchPhysicalSize }), "right"), 0.5, 1e-9);
            near(imageX(b, geometry(screens, b.name, 3840, 1080, { matchPhysicalSize }), "left"), 0.5, 1e-9);
        }
    }
});

test("every spanned image covers every monitor and meets at the bezel", () => {
    for (const screens of [PAIR, SAME, STEPPED, LAPTOP]) {
        for (const spanFit of [0, 1]) {
            for (const [w, h] of [[5120, 1440], [3840, 1200], [3440, 1440], [8000, 2000], [1920, 1080], [1000, 2000]]) {
                const ends = screens.map((s) => {
                    const g = geometry(screens, s.name, w, h, { spanFit });
                    // PreserveAspectCrop: the image covers the box, centered.
                    const k = g.stretch ? 0 : Math.max(g.w / w, g.h / h);
                    const pic = g.stretch ? g : { w: w * k, h: h * k, x: g.x + (g.w - w * k) / 2, y: g.y + (g.h - h * k) / 2 };
                    assert.ok(pic.y <= 1e-6 && pic.y + pic.h >= s.height - 1e-6, "covers the height");
                    if (!g.stretch) {
                        assert.ok(pic.x <= 1e-6 && pic.x + pic.w >= s.width - 1e-6, "covers the width");
                    }
                    return [imageX(s, pic, "left"), imageX(s, pic, "right")];
                });
                near(ends[0][1], ends[1][0], 1e-9);
            }
        }
    }
});

// Qt's Screen.pixelDensity: the average of both directions.
const inMm = (screen, w, h) => ({ ...screen, pixelDensity: (screen.width / w + screen.height / h) / 2 });

// A generator of its own, so that a failure comes again.
function random(seed) {
    const next = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
    return { next, pick: (list) => list[Math.floor(next() * list.length)] };
}

test("random monitors: every spanned image covers all of them, in one piece, where docs/cropping.html puts it", () => {
    const html = read(path.join(REPO, "docs", "cropping.html"));
    const port = html.slice(html.indexOf("  function deskLayout(sc)"), html.indexOf("  function clipRect("));
    const { next, pick } = random(5);
    // Width and height in pixels and mm.
    const models = [[1920, 1080, 509, 286], [1920, 1080, 531, 299], [2560, 1440, 596, 335], [3840, 2160, 708, 399],
                    [3440, 1440, 797, 334], [2560, 1080, 798, 334], [2560, 1080, 673, 284], [1920, 1200, 518, 324],
                    [1280, 1024, 376, 301], [5120, 1440, 1193, 336], [1920, 1080, 1210, 680], [1080, 1920, 299, 531]];
    const kinds = {};
    for (let i = 0; i < 1500; i++) {
        const count = 1 + Math.floor(next() * 4);
        const one = next() < 0.4 && pick(models);
        const screens = [];
        for (let m = 0, x = 0; m < count; m++) {
            const [w, h, mmW, mmH] = one || pick(models);
            screens.push(inMm(monitor("M" + m, x, Math.round((next() - 0.5) * pick([0, 0, 200, 1500])), w, h), mmW, mmH));
            x += w + pick([0, 0, 0, 0, 100]);
        }
        const matchPhysicalSize = next() < 0.7, spanFit = next() < 0.3 ? 1 : 0;
        const [w, h] = next() < 0.6 ? [count * screens[0].width, screens[0].height] : pick([[3440, 1440], [3840, 1200], [8000, 2000]]);
        const html = new Function("state", port + "return { deskLayout, place };")({ phys: matchPhysicalSize, join: spanFit === 1 });
        const desk = html.deskLayout(screens.map((s) => ({ name: s.name, x: s.virtualX, y: s.virtualY, w: s.width, h: s.height,
                                                           density: s.pixelDensity })));
        let edge = null;
        for (const s of screens) {
            const what = JSON.stringify({ screens: screens.map((o) => [o.virtualX, o.virtualY, o.width, o.height]), w, h, me: s.name });
            const g = geometry(screens, s.name, w, h, { matchPhysicalSize, spanFit });
            const me = desk.list.find((d) => d.name === s.name);
            const { kind, box } = html.place(desk, me, w, h);
            kinds[kind] = (kinds[kind] || 0) + 1;
            assert.equal(kind === "split", g.stretch, what);
            [box.w, box.h, box.x - me.dx, box.y - me.dy].forEach((v, k) => near([g.w, g.h, g.x, g.y][k], v / me.f, 1e-6));

            const k = Math.max(g.w / w, g.h / h);
            const pic = g.stretch ? g : { w: w * k, h: h * k, x: g.x + (g.w - w * k) / 2, y: g.y + (g.h - h * k) / 2 };
            // Less than a pixel, on the largest monitor's scale, may be free.
            const free = Math.max(pic.x, pic.y, s.width - pic.x - pic.w, s.height - pic.y - pic.h) * me.f;
            assert.ok(free <= 0.5 + 1e-6, free + " px free: " + what);
            const [left, right] = [imageX(s, pic, "left"), imageX(s, pic, "right")];
            if (edge !== null && edge.x === s.virtualX) {
                near(left, edge.at, 1e-9);
            }
            edge = { x: s.virtualX + s.width, at: right };
        }
    }
    for (const kind of ["split", "parts", "join", "pano"]) {
        assert.ok(kinds[kind] > 100, kind + ": " + kinds[kind]);
    }
});

test("a monitor past the outermost slice: the image goes on the join and covers it", () => {
    // Of nearly the same size as the largest one, and a little wider; and
    // one with a gap before it.
    for (const screens of [[inMm(monitor("A", 0, 0, 2560, 1080), 798, 334), inMm(monitor("B", 2560, 0, 3440, 1440), 797, 334)],
                           [SAME[0], { ...SAME[1], virtualX: 2660 }]]) {
        const desk = Desk.layout(screens, true, {});
        const [w, h] = [2 * screens[0].width, screens[0].height];
        assert.ok(!Desk.isFullWidth(desk, w, h) && Desk.isMultiPart(desk, w, h));
        const g = geometry(screens, "B", w, h);
        const k = Math.max(g.w / w, g.h / h);
        assert.ok(g.x + (g.w + w * k) / 2 >= screens[1].width - 1e-6);
    }
});

test("three monitors: the examples of docs/guide.md and docs/cropping.md", () => {
    const three = (...inches) => inches.map((n, i) => monitor("M" + i, i * 2560, 0, 2560, 1440, n));
    // 24" + 24" + 27", a three-part image: the first join is inside the
    // leftmost monitor, the second on the bezel.
    const screens = three(24, 24, 27);
    let g = geometry(screens, "M0", 7680, 1440);
    assert.ok(g.stretch);
    near(2560 - (g.x + g.w / 3), 320);
    g = geometry(screens, "M2", 7680, 1440);
    near(g.x + g.w * 2 / 3, 0, 1e-9);
    // A two-part one: its join is in the middle of the three, and with
    // Always center on the bezel in the middle of the middle monitor.
    for (const [inches, spanFit] of [[[24, 24, 24], 0], [[24, 24, 27], 1], [[32, 24, 27], 1]]) {
        g = geometry(three(...inches), "M1", 5120, 1440, { spanFit });
        assert.ok(!g.stretch);
        near(g.x + g.w / 2, 1280, 1e-9);
    }
});

test("the largest monitor is the largest one in inches, and the vertical middle of a join", () => {
    // A TV with few pixels.
    const screens = [SAME[0], monitor("TV", 2560, 200, 1920, 1080, 55)];
    const desk = Desk.layout(screens, true, {});
    assert.equal(desk.ref.name, "TV");
    assert.equal(Desk.layout(screens, false, {}).ref.name, "A", "in pixels without physical sizes");
    const box = Desk.joinBox(desk);
    near(box.y + box.h / 2, 200 + 540, 1e-9);
    const offset = Desk.layout(STEPPED, true, {});
    assert.equal(offset.ref.name, "A");
    near(Desk.joinBox(offset).y + Desk.joinBox(offset).h / 2, 720, 1e-9);
});

test("parts made for other monitors meet on the bezel, other panoramas are centered on all", () => {
    // Two 16:10 halves on two 16:9 monitors; two 16:9 halves next to a
    // 16:10 laptop.
    for (const [screens, w, h] of [[PAIR, 3840, 1200], [LAPTOP, 5120, 1440]]) {
        const g = geometry(screens, screens[0].name, w, h);
        assert.equal(g.stretch, false);
        near(g.x + g.w / 2, screens[0].width, 1e-6);
    }
    const desk = Desk.layout(PAIR, true, {});
    const g = geometry(PAIR, "DP-2", 3440, 1440);
    near(g.w, desk.box.w, 1e-6);
    // Always center on the bezel does it for every panorama.
    const join = geometry(PAIR, "DP-2", 3440, 1440, { spanFit: 1 });
    near(join.w, 5120, 1e-6); near(join.x, -2560, 1e-6);
});

test("full-width: as many slices as monitors, the shape of each", () => {
    const two = Desk.layout(SAME, true, {});
    assert.ok(Desk.isFullWidth(two, 5120, 1440));
    assert.ok(Desk.isFullWidth(two, 5200, 1440), "within 3%");
    assert.ok(!Desk.isFullWidth(two, 5300, 1440));
    assert.ok(Desk.isMultiPart(two, 2 * 2560, 1080), "two 21:9 parts");
    assert.ok(!Desk.isMultiPart(two, 2 * 2700, 1000), "no monitor's shape");
    assert.ok(!Desk.isFullWidth(two, 0, 0), "an image that isn't measured");
    assert.ok(!Desk.isFullWidth(Desk.layout(STEPPED, true, {}), 5120, 1440), "a slice can't cover the lower one");
    const portrait = Desk.layout([monitor("A", 0, 0, 1440, 2560, 27), monitor("B", 1440, 50, 1440, 2560, 27)], true, {});
    assert.ok(!Desk.isFullWidth(portrait, 2880, 2560) && Desk.isMultiPart(portrait, 2880, 2560), "on the join instead");
    assert.ok(Desk.isFullWidth(Desk.layout(PAIR, true, {}), 5120, 1440), "within the largest one's height");
    assert.ok(!Desk.isFullWidth(Desk.layout(LAPTOP, true, {}), 5120, 1440));
    const three = [0, 1, 2].map((i) => monitor("M" + i, i * 1920, 0, 1920, 1080, 24));
    assert.ok(Desk.isFullWidth(Desk.layout(three, true, {}), 5760, 1080));
    assert.ok(!Desk.isFullWidth(Desk.layout(three, true, {}), 3840, 1080));
    assert.ok(!Desk.isMultiPart(Desk.layout([SAME[0]], true, {}), 2560, 1440), "one monitor has no join");
});

test("mirrored monitors are one place on the desk", () => {
    const tv = monitor("HDMI-A-1", 2560, 0, 1920, 1080, 55);
    const desk = Desk.layout([...SAME, tv], true, {});
    assert.equal(desk.list.length, 2);
    assert.deepEqual(desk.list[1].names.slice().sort(), ["B", "HDMI-A-1"]);
    assert.equal(desk.list[1].name, "B", "the one with the most pixels stands for them");
    assert.equal(Desk.screenCount([...SAME, tv]), 2);
    // Of two with as many pixels the smaller one, listed first or last.
    const projector = monitor("HDMI-A-1", 2560, 0, 2560, 1440, 80);
    for (const screens of [[...SAME, projector], [SAME[0], projector, SAME[1]]]) {
        assert.equal(Desk.layout(screens, true, {}).list[1].name, "B");
    }
});

test("a monitor of unknown size switches physical sizes off", () => {
    const desk = Desk.layout([LEFT, { ...RIGHT, pixelDensity: 0 }], true, {});
    assert.equal(desk.usePhys, false);
    assert.deepEqual(desk.list.map((s) => s.f), [1, 1]);
});

test("a monitor turned to portrait has the size it had", (t) => {
    // 27 inches, 597x336 mm. X11 turns the size too, Wayland doesn't.
    const flat = inMm(monitor("A", 0, 0, 2560, 1440), 597, 336);
    const turned = (w, h) => inMm(monitor("B", 2560, 0, 1440, 2560), w, h);
    // How many of A's pixels one of the other's is as large as.
    const pixel = (other) => {
        const [a, b] = Desk.layout([flat, other], true, {}).list;
        return b.f / a.f;
    };
    near(pixel(turned(336, 597)), 1, 0.001);
    platform.pluginName = "wayland";
    t.after(() => { platform.pluginName = "xcb"; });
    near(pixel(turned(597, 336)), 1, 0.001);
    near(Desk.reportedInches(turned(597, 336)), Desk.reportedInches(flat), 0.01);
    // At 150%, in logical pixels.
    near(pixel(inMm(monitor("B", 2560, 0, 960, 1707), 597, 336)), 1.5, 0.001);
    // One that reports no size: Qt says 100 DPI.
    const unknown = { ...monitor("C", 2560, 0, 1080, 1920), pixelDensity: 100 / 25.4 };
    near(Desk.reportedInches(unknown), Math.hypot(1080, 1920) / 100, 1e-6);
});

test("offsets past the monitors' height difference and gaps are kept", () => {
    const desk = Desk.layout([SAME[0], monitor("B", 2660, 100, 2560, 1440, 27)], true, {});
    assert.equal(desk.list[1].dy - desk.list[0].dy, 100);
    assert.equal(desk.list[1].dx - desk.list[0].dx, 2660);
    // Left of the largest monitor too.
    const left = Desk.layout([monitor("A", 0, 0, 1920, 1080, 24), monitor("B", 2000, 0, 2560, 1440, 27)], true, {});
    near(left.list[0].dx + left.list[0].dw, 2000 - 80, 1e-9);
});

test("size corrections: by make and model, bad entries ignored", () => {
    const aoc = { ...LEFT, manufacturer: "AOC", model: "2369" };
    assert.equal(Desk.monitorKey(aoc), "AOC 2369");
    assert.equal(Desk.monitorKey(LEFT), "DP-1");
    const sizes = Desk.parseSizes(["AOC 2369=24", "a=b=27.5", "x=", "y=-3", "=20", "nothing"]);
    assert.deepEqual(sizes, { "AOC 2369": 24, "a=b": 27.5 });
    assert.deepEqual(Desk.parseSizes(undefined), {});
    near(Desk.reportedInches({ ...aoc, pixelDensity: Desk.density(aoc, sizes) }), 24, 1e-9);
    assert.equal(Desk.reportedInches({ ...aoc, pixelDensity: Infinity }), 0);
});
