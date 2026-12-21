"use strict";
// Where spanned images go: desk.js and main.qml's computeGeomFor(). The
// numbers are the worked example of docs/cropping.md.
const test = require("node:test");
const assert = require("node:assert/strict");
const { Desk, mainQml, monitor } = require("./plugin.js");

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
    assert.ok(!Desk.isFullWidth(two, 5400, 1440));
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
});

test("a monitor of unknown size switches physical sizes off", () => {
    const desk = Desk.layout([LEFT, { ...RIGHT, pixelDensity: 0 }], true, {});
    assert.equal(desk.usePhys, false);
    assert.deepEqual(desk.list.map((s) => s.f), [1, 1]);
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
