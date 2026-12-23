"use strict";
// Going on after a restart of Plasma: what SpanState.qml saves, and what
// a new one makes of it.
const test = require("node:test");
const assert = require("node:assert/strict");
const { spanState, monitor } = require("./plugin.js");

const ONE = [monitor("DP-1", 0, 0, 1920, 1080)];
const TWO = [...ONE, monitor("DP-2", 1920, 0, 1920, 1080)];
const THREE = [...TWO, monitor("DP-3", 3840, 0, 1920, 1080)];
const ORDERS = [0, 1, 2, 3, 4];

const files = (prefix, n) => Array.from({ length: n }, (_, i) => prefix + String(i).padStart(3, "0"));
const values = (o) => Object.values(o);
const onShow = (s) => JSON.stringify(s.shown());

// Plasma starts, and the first scan is done.
function start(screens, spans, singles, { file = "", clock = 1e12, seed = 1, similar = 0, app = "plasmashell", ...options } = {}) {
    const s = spanState(screens, seed);
    s.Qt.application.name = app;
    s.file = file;
    s.clock = clock;
    if (similar) {
        s.matchColors = true;
        s.matchStrength = similar;
    }
    const list = (prefix, what) => typeof what === "number" ? files(prefix, what) : what;
    s.scan = () => {
        s.load(list("s", spans), list("i", singles), options);
        s.settle();
    };
    s.scan();
    return s;
}
// One change of images, with the scan that follows it.
function turn(s, kind = "next", ...args) {
    kind === "on" ? s.nextOn(...args) : s.step(kind);
    s.settle();
    s.scan();
}
const restart = (s, screens, spans, singles, options = {}) =>
    start(screens, spans, singles, { file: s.file, clock: s.clock + 5000, seed: 99, ...options });

test("the images come back, and the turns after them are the ones that would have come", () => {
    for (const order of ORDERS) {
        for (const [screens, spans, singles] of [[ONE, 3, 7], [TWO, 4, 11], [THREE, 3, 20], [THREE, 3, 21], [TWO, 0, 10], [TWO, 5, 0], [TWO, 1, 1]]) {
            if (order !== 0 && singles % screens.length !== 0) {
                continue; // see the next test
            }
            const times = Object.fromEntries(files("i", singles).map((u, i) => [u, (i * 7) % 5]));
            const s = start(screens, spans, singles, { order, times });
            for (let i = 0; i < 30; i++) {
                const again = restart(s, screens, spans, singles, { order, times });
                assert.equal(onShow(again), onShow(s), "order " + order + ", turn " + i);
                assert.equal(again.writes, 0, "nothing changed");
                turn(s);
                turn(again);
                assert.equal(onShow(again), onShow(s), "order " + order + ", after turn " + i);
            }
            // And much later.
            const again = restart(s, screens, spans, singles, { order, times });
            for (let i = 0; i < 40; i++) {
                turn(s);
                turn(again);
                assert.equal(onShow(again), onShow(s), "order " + order + ", " + i + " turns later");
            }
        }
    }
});

test("sorted orders, restarted at every turn: in line, and every spanned image", () => {
    // 11 images on 2 monitors: the last turn of a lap has the first image too.
    for (const order of [1, 2]) {
        let s = start(TWO, 3, 11, { order });
        const spanned = [];
        let last = null;
        for (let i = 0; i < 60; i++) {
            if (s.isSpanTurn) {
                spanned.push(s.currentSpanImage);
            } else {
                const [a, b] = values(s.shown()).map((u) => s.singleImages.indexOf(u));
                assert.equal(b, (a + 1) % 11);
                assert.ok(last === null || a === (last + 1) % 11, "order " + order + ": " + a + " after " + last);
                last = b;
            }
            turn(s);
            s = restart(s, TWO, 3, 11, { order });
        }
        const lap = spanned.slice(0, 3);
        assert.equal(new Set(lap).size, 3);
        spanned.forEach((u, i) => assert.equal(u, lap[i % 3]));
        assert.ok(spanned.length >= 18, spanned.length + " spanned turns");
    }
});

test("what Previous, Next Individual and Next Spanned show comes back too", () => {
    for (const order of ORDERS) {
        const s = start(TWO, 3, 20, { order });
        const steps = [["next"], ["on", "DP-2"], ["previous"], ["individual"], ["on", "DP-1"], ["next"], ["spanned"],
                       ["previous"], ["previous"], ["next"], ["spanned"], ["next"], ["on", "DP-2"], ["next"]];
        for (const step of steps) {
            turn(s, ...step);
            const again = restart(s, TWO, 3, 20, { order });
            assert.equal(onShow(again), onShow(s), "order " + order + " after " + step);
            const last = onShow(again);
            turn(again);
            assert.notEqual(onShow(again), last);
        }
    }
});

test("a deck goes on after a restart: no image twice in it", () => {
    let s = start(TWO, 2, 40, { seed: 5 });
    const dealt = [];
    while (dealt.length < 40) {
        if (!s.isSpanTurn) {
            dealt.push(...values(s.shown()));
        }
        turn(s);
        s = restart(s, TWO, 2, 40);
    }
    assert.equal(new Set(dealt).size, 40);
});

test("Similar colors: the cards grouped but not dealt aren't lost", () => {
    let s = start(TWO, 0, 80, { similar: 3 });
    const dealt = [];
    let chunks = 0;
    // Not to the end of the deck: a chunk there has cards of the next one.
    for (let i = 0; i < 30; i++) {
        for (let url; (url = s.nextColorWanted()) !== "";) {
            s.setColors(url, [[url.charCodeAt(3) % 7 / 7, 0, 0], [0, 0, 0]]);
        }
        dealt.push(...values(s.shown()));
        if (i % 4 === 2) {
            chunks += s._chunk.length > 0;
            s = restart(s, TWO, 0, 80, { similar: 3 });
            assert.deepEqual(values(s.shown()), dealt.slice(-2));
        }
        turn(s);
    }
    assert.ok(chunks > 0, "restarted in the middle of a chunk");
    assert.equal(new Set(dealt).size, 60);
});

test("the images get the rest of their time, by the clock", () => {
    const s = start(TWO, 0, 10, { interval: 900 });
    const at = (seconds, options) => start(TWO, 0, 10, { file: s.file, clock: s.clock + seconds * 1000, interval: 900, ...options });
    let again = at(600);
    assert.equal(onShow(again), onShow(s));
    assert.equal(again._timeLeft, 300);
    // Another restart: still from when they came up.
    again = start(TWO, 0, 10, { file: again.file, clock: s.clock + 800000, interval: 900 });
    assert.equal(again._timeLeft, 100);
    // Next gives a whole interval.
    turn(again);
    assert.equal(again._timeLeft, 0);
    assert.equal(JSON.parse(again.file).time, again.clock);
    // Set back: a time to come is now.
    again = at(-5000);
    assert.equal(onShow(again), onShow(s));
    assert.equal(again._timeLeft, 900);
    assert.equal(JSON.parse(again.file).time, again.clock);
    // Another interval meanwhile.
    assert.equal(at(600, { interval: 3600 })._timeLeft, 3000);
});

test("when their time is over it goes on by one turn, however long ago", () => {
    for (const order of ORDERS) {
        const s = start(TWO, 2, 10, { order, interval: 60 });
        for (let i = 0; i < 12; i++) {
            const was = onShow(s);
            const file = s.file, clock = s.clock;
            turn(s);
            for (const seconds of [60, 1e6]) {
                const again = start(TWO, 2, 10, { file, clock: clock + seconds * 1000, order, interval: 60 });
                assert.equal(onShow(again), onShow(s));
                assert.equal(again._timeLeft, 0);
                assert.equal(JSON.parse(again.file).time, again.clock);
                again.step("previous");
                assert.equal(onShow(again), was, "Previous goes back over the restart");
            }
        }
    }
});

test("no automatic changes: the images stay, however long ago", () => {
    const s = start(TWO, 2, 10, { interval: 0 });
    turn(s);
    const again = start(TWO, 2, 10, { file: s.file, clock: s.clock + 1e12, interval: 0 });
    assert.equal(onShow(again), onShow(s));
    assert.equal(again._timeLeft, 0);
    assert.equal(again.writes, 0);
});

test("one write per change, none in between", () => {
    for (const order of [0, 1]) {
        const s = start(THREE, 2, 30, { order });
        assert.equal(s.writes, 1);
        s.scan();
        s.scan();
        assert.equal(s.writes, 1, "a scan that finds nothing new");
        s.clock += 1000;
        for (const step of [["next"], ["spanned"], ["individual"], ["on", "DP-2"], ["previous"]]) {
            const before = s.writes;
            s.clock += 1000;
            turn(s, ...step);
            assert.equal(s.writes, before + 1, String(step));
        }
    }
});

test("images added or deleted while Plasma was off", () => {
    for (const order of ORDERS) {
        const s = start(TWO, 0, 12, { order });
        turn(s);
        const shown = values(s.shown());
        const more = files("i", 12).concat("i0055", "i900");
        let again = restart(s, TWO, 3, more, { order });
        assert.equal(onShow(again), onShow(s), "order " + order);
        turn(again);
        const next = again.isSpanTurn ? [again.currentSpanImage] : values(again.shown());
        assert.ok(!next.some((u) => shown.includes(u)), "not the same again");

        // One of the two is gone: the other stays.
        again = restart(s, TWO, 0, files("i", 12).filter((u) => u !== shown[0]), { order });
        assert.equal(again.shown()["DP-2"], shown[1]);
        assert.ok(!shown.includes(again.shown()["DP-1"]));
        // Both are.
        again = restart(s, TWO, 0, files("i", 12).filter((u) => !shown.includes(u)), { order });
        assert.ok(values(again.shown()).every((u) => u && !shown.includes(u)));
        assert.equal(JSON.parse(again.file).time, again.clock);
    }
});

test("sorted orders find their place in other lists", () => {
    const s = start(TWO, ["f", "p"], ["a", "c", "e", "g", "i", "k", "m", "o", "q"], { order: 1 });
    const turns = [];
    const row = (t) => values(t.shown()).join("");
    for (let i = 0; i < 4; i++) {
        turns.push(row(s));
        turn(s);
    }
    assert.deepEqual(turns, ["ac", "eg", "ff", "ik"]);
    turn(s, "previous");
    turn(s, "previous");
    turn(s, "previous");
    turn(s); // "mo" was up, so on to what comes after it
    assert.equal(row(s), "pp");
    let again = restart(s, TWO, ["f"], ["a", "c", "e", "g", "i", "k", "m", "o", "q", "r"], { order: 1 });
    assert.equal(row(again), "qr", "the spanned image is gone: what comes after it");
    turn(s);
    assert.equal(row(s), "qa");
    again = restart(s, TWO, ["f"], ["b", "c", "e", "g", "i", "k", "m", "o", "q"], { order: 1 });
    assert.equal(again.shown()["DP-1"], "q");
    turn(again);
    assert.ok(["c", "e", "b"].includes(again.shown()["DP-1"]), row(again));
});

test("another order: the images stay, then the new order", () => {
    for (const [before, after] of [[0, 1], [1, 0], [1, 2], [3, 0]]) {
        const s = start(TWO, 2, 10, { order: before });
        turn(s);
        const again = restart(s, TWO, 2, 10, { order: after });
        assert.equal(onShow(again), onShow(s));
        turn(again);
        assert.notEqual(onShow(again), onShow(s));
    }
});

test("monitors that come up later get their own images", () => {
    for (const order of ORDERS) {
        const s = start(THREE, 0, 20, { order });
        turn(s);
        turn(s, "on", "DP-2");
        const again = restart(s, ONE, 0, 20, { order });
        assert.equal(again.shown()["DP-1"], s.shown()["DP-1"]);
        again.setScreens(TWO);
        again.setScreens(THREE);
        again._save();
        assert.equal(onShow(again), onShow(s), "order " + order);
        assert.equal(again.writes, 0);
    }
});

test("a monitor without a saved image gets one of its own", () => {
    for (const order of ORDERS) {
        const s = start(TWO, 0, 20, { order });
        const again = restart(s, THREE, 0, 20, { order });
        assert.equal(again.shown()["DP-1"], s.shown()["DP-1"]);
        assert.equal(again.shown()["DP-2"], s.shown()["DP-2"]);
        assert.equal(new Set(values(again.shown())).size, 3);
        // On another connector it takes the image it had.
        const moved = [TWO[0], { ...TWO[1], name: "HDMI-A-1" }];
        assert.equal(restart(s, moved, 0, 20, { order }).shown()["HDMI-A-1"], s.shown()["DP-2"]);
    }
});

test("folders that aren't there yet don't lose the place", () => {
    const s = start(TWO, 2, 10);
    turn(s);
    const again = restart(s, TWO, 0, 0);
    for (let i = 0; i < 5; i++) {
        again.advance(); // _emptyRetry
        again.settle();
        again.scan();
    }
    assert.equal(again.writes, 0);
    again.scan = () => {
        again.load(files("s", 2), files("i", 10));
        again.settle();
    };
    again.scan();
    assert.equal(onShow(again), onShow(s));
    turn(s);
    turn(again);
    assert.equal(onShow(again), onShow(s));
});

test("only Plasma's desktop reads or writes it", () => {
    const s = start(TWO, 2, 10);
    for (const app of ["kscreenlocker_greet", "systemsettings", "kcmshell6"]) {
        const other = start(TWO, 2, 10, { app, file: s.file, seed: 3 });
        turn(other);
        assert.equal(other.writes, 0);
        assert.equal(other._resumed, false);
    }
});

test("nothing is saved once the desktop has another wallpaper", () => {
    const s = start(TWO, 2, 10);
    TWO.forEach((m) => s.shownOn(m.name, true));
    s.settle();
    s.shownOn("DP-1", false);
    s.advance();
    s.settle();
    assert.equal(s.writes, 2, "still on the other monitor");
    assert.equal(JSON.parse(s.file).used, true);
    s.shownOn("DP-2", false);
    s.settle();
    assert.equal(s.writes, 3);
    assert.equal(JSON.parse(s.file).used, false, "the lock screen isn't to follow it");
    s.advance(); // the timer
    s.settle();
    assert.equal(s.writes, 3);
    s.shownOn("DP-2", true);
    s.settle();
    assert.equal(s.writes, 4, "and back");
    assert.equal(JSON.parse(s.file).used, true);
});

test("too many cards: the images come back, with a new deck", () => {
    const s = start(TWO, 0, 25000);
    turn(s);
    assert.ok(s.file.length < 5000, s.file.length + " bytes");
    const again = restart(s, TWO, 0, 25000);
    assert.equal(onShow(again), onShow(s));
    turn(again);
    assert.ok(!values(again.shown()).some((u) => values(s.shown()).includes(u)));
});

test("a broken file never leaves a monitor without an image", () => {
    for (const order of [0, 1]) {
        const s = start(TWO, 3, 12, { order });
        turn(s);
        turn(s, "individual");
        const good = s.file;
        const check = (file) => {
            const again = start(TWO, 3, 12, { file, order, clock: s.clock + 1000 });
            for (let i = 0; i < 4; i++) {
                assert.ok(values(again.shown()).every((u) => /^[is]\d{3}$/.test(u)), onShow(again) + " from " + file);
                turn(again);
            }
        };
        for (const file of ["", "{", "null", "[]", "{}", "7", good.slice(0, 50), good.replace('"version":1', '"version":2')]) {
            check(file);
        }
        // Any one value replaced by something else.
        const spoil = (node, change) => {
            for (const key of Object.keys(node)) {
                const was = node[key];
                for (const bad of [null, -1, 1e300, 1.5, "x", [], {}, [null, -4, "y", 1e9], true, undefined]) {
                    node[key] = bad;
                    change();
                }
                node[key] = was;
                if (was !== null && typeof was === "object") {
                    spoil(was, change);
                }
            }
        };
        const state = JSON.parse(good);
        spoil(state, () => check(JSON.stringify(state)));
    }
});
