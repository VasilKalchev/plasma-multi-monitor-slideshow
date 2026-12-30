"use strict";
// Which image each monitor shows at each turn: SpanState.qml, with
// images.js and colors.js.
const test = require("node:test");
const assert = require("node:assert/strict");
const { Images, Colors, spanState, monitor } = require("./plugin.js");

const ONE = [monitor("DP-1", 0, 0, 1920, 1080)];
const TWO = [...ONE, monitor("DP-2", 1920, 0, 1920, 1080)];
const THREE = [...TWO, monitor("DP-3", 3840, 0, 1920, 1080)];
const SEEDS = [1, 2, 3, 42, 1234567];

const files = (prefix, n) => Array.from({ length: n }, (_, i) => prefix + String(i).padStart(3, "0"));
const values = (o) => Object.values(o);
const counts = (list) => list.reduce((m, x) => m.set(x, (m.get(x) || 0) + 1), new Map());

function start(screens, spans, singles, options = {}) {
    const s = spanState(screens, options.seed);
    if (options.similar) {
        s.matchColors = true;
        s.matchStrength = options.similar;
    }
    s.load(files("s", spans), files("i", singles), options);
    return s;
}

const onShow = (s) => JSON.stringify(s.isSpanTurn ? s.currentSpanImage : s.shown());

// Answers every request for an image's colors, as the probe would.
function readColors(s, colorOf) {
    for (let url; (url = s.nextColorWanted()) !== "";) {
        s.setColors(url, colorOf(url));
    }
}

test("random: every spanned image once per lap, individual images once per deck", () => {
    for (const seed of SEEDS) {
        for (const [screens, spans, singles] of [[ONE, 3, 10], [TWO, 4, 20], [THREE, 5, 30], [TWO, 0, 12], [TWO, 6, 0]]) {
            const s = start(screens, spans, singles, { seed });
            const spanned = [], dealt = [];
            for (let i = 0; i < (spans + singles) * 6; i++) {
                if (s.isSpanTurn) {
                    spanned.push(s.currentSpanImage);
                } else {
                    dealt.push(...values(s.shown()));
                }
                s.advance();
            }
            assert.equal(counts(spanned).size, spans);
            for (const n of counts(spanned).values()) {
                assert.equal(n, 6);
            }
            if (singles) {
                const first = dealt.slice(0, singles - singles % screens.length);
                assert.equal(new Set(first).size, first.length, "no repeat in the first deck");
                const seen = files("i", singles).map((u) => counts(dealt).get(u) || 0);
                assert.ok(Math.max(...seen) - Math.min(...seen) <= 2, "shown about equally often: " + seen);
            }
        }
    }
});

test("random: never the same image on two monitors or in two turns in a row", () => {
    for (const seed of SEEDS) {
        const s = start(THREE, 3, 14, { seed });
        let last = [];
        for (let i = 0; i < 300; i++) {
            const now = s.isSpanTurn ? [s.currentSpanImage] : values(s.shown());
            assert.equal(new Set(now).size, now.length);
            assert.ok(!now.some((u) => last.includes(u)), "turn " + i + " repeats " + now + " after " + last);
            last = now;
            s.advance();
        }
    }
});

test("random: fewer images than monitors still shows something everywhere", () => {
    const s = start(THREE, 0, 2);
    for (let i = 0; i < 20; i++) {
        assert.ok(values(s.shown()).every((u) => /^i/.test(u)));
        s.advance();
    }
});

test("sorted orders: in line, left to right, spanned images in their place", () => {
    const s = spanState(TWO);
    s.load(["c", "f"], ["a", "b", "d", "e", "g"], { order: 1 });
    const turns = [];
    for (let i = 0; i < 6; i++) {
        turns.push(values(s.shown()).join(""));
        s.advance();
    }
    assert.deepEqual(turns, ["ab", "cc", "de", "ff", "ga", "ab"]);
});

test("sorted orders: by name and date, ties by URL", () => {
    const list = [{ name: "b", time: 1, url: "x/b" }, { name: "a", time: 3, url: "y/a" }, { name: "a", time: 3, url: "x/a" }];
    const sorted = (order) => list.slice().sort((a, b) => Images.compare(order, a, b)).map((i) => i.url);
    assert.deepEqual(sorted(1), ["x/a", "y/a", "x/b"]);
    assert.deepEqual(sorted(2), ["x/b", "x/a", "y/a"]);
    assert.deepEqual(sorted(3), ["x/a", "y/a", "x/b"]);
    assert.deepEqual(sorted(4), ["x/b", "x/a", "y/a"]);
});

test("Next Spanned and Next Individual go to the turn that stepping would reach, but not to the image on show", () => {
    for (const order of [0, 1]) {
        for (const seed of SEEDS) {
            for (const kind of ["spanned", "individual"]) {
                const jump = start(TWO, 2, 15, { seed, order });
                const walk = start(TWO, 2, 15, { seed, order });
                for (let i = 0; i < 25; i++) {
                    const before = jump.currentSpanImage;
                    jump.step(kind);
                    do {
                        walk.advance();
                    } while (walk.isSpanTurn !== (kind === "spanned") || (walk.isSpanTurn && walk.currentSpanImage === before));
                    assert.equal(jump.tickCount, walk.tickCount);
                    assert.equal(jump.currentSpanImage, walk.currentSpanImage);
                }
            }
        }
    }
});

test("Next restarts the timer; with nothing of that kind it stays put", () => {
    const s = start(TWO, 0, 5);
    s.step("next");
    assert.equal(s._timer.restarts, 1);
    const tick = s.tickCount;
    s.step("spanned");
    assert.equal(s.tickCount, tick);
});

test("Next Individual on one monitor changes only that one, until the turn ends", () => {
    for (const order of [0, 1, 4]) {
        const s = start(THREE, 0, 12, { order });
        let before = s.shown();
        for (let i = 0; i < 30; i++) {
            s.nextOn("DP-2");
            const now = s.shown();
            assert.equal(now["DP-1"], before["DP-1"]);
            assert.equal(now["DP-3"], before["DP-3"]);
            assert.notEqual(now["DP-2"], before["DP-2"]);
            assert.equal(new Set(values(now)).size, 3);
            before = now;
        }
        s.advance();
        assert.deepEqual(s.screenNext, {});
    }
});

test("sorted: the line goes on after the images Next Individual took", () => {
    const s = start(TWO, 0, 10, { order: 1 });
    assert.deepEqual(values(s.shown()), ["i000", "i001"]);
    s.nextOn("DP-2");
    s.nextOn("DP-1");
    assert.deepEqual(values(s.shown()), ["i003", "i002"]);
    for (const next of [["i004", "i005"], ["i006", "i007"], ["i008", "i009"], ["i000", "i001"]]) {
        s.advance();
        assert.deepEqual(values(s.shown()), next);
    }
    // next.sh color looks from there on too.
    s.nextOn("DP-2");
    s.showColor("#cc1a1a");
    assert.equal(s.searchWanted[0], "i003");
});

test("sorted: other folders start from their first image", () => {
    for (const turns of [0, 1, 2, 5]) {
        const s = start(TWO, 0, 9, { order: 1 });
        for (let i = 0; i < turns; i++) {
            s.advance();
        }
        s.load(["a1", "a2"], files("n", 6), { order: 1, settings: "b" });
        assert.equal(s.currentSpanImage, "a1");
        s.advance();
        assert.equal(s.currentSpanImage, "a2");
        s.advance();
        assert.deepEqual(values(s.shown()), ["n000", "n001"]);
    }
});

test("Next Individual on a spanned turn goes on to an individual turn everywhere", () => {
    const s = start(TWO, 3, 10);
    s.step("spanned");
    assert.ok(s.isSpanTurn);
    s.nextOn("DP-1");
    assert.ok(!s.isSpanTurn);
    assert.deepEqual(s.screenNext, {});
});

test("mirrored monitors share an image", () => {
    const s = start([...TWO, monitor("HDMI-A-1", 1920, 0, 1280, 720)], 0, 10);
    for (let i = 0; i < 10; i++) {
        const now = s.shown();
        assert.equal(now["HDMI-A-1"], now["DP-2"]);
        assert.notEqual(now["DP-1"], now["DP-2"]);
        s.advance();
    }
    s.nextOn("HDMI-A-1");
    assert.equal(s.shown()["HDMI-A-1"], s.shown()["DP-2"]);
});

test("a monitor that joins gets its own image, the others keep theirs", () => {
    const s = start(TWO, 0, 10);
    const before = s.shown();
    s.setScreens(THREE);
    const now = s.shown();
    assert.equal(now["DP-1"], before["DP-1"]);
    assert.equal(now["DP-2"], before["DP-2"]);
    assert.equal(new Set(values(now)).size, 3);
    // Moved monitors keep their images: the connector decides.
    s.setScreens([{ ...TWO[0], virtualX: 1920 }, { ...TWO[1], virtualX: 0 }]);
    assert.equal(s.shown()["DP-1"], before["DP-1"]);
    assert.equal(s.shown()["DP-2"], before["DP-2"]);
});

test("a monitor that comes back after its image has left the slideshow gets another one", () => {
    for (const order of [0, 1]) {
        for (const before of ["turn", "nextOn"]) {
            const s = start(TWO, 0, 10, { order });
            if (before === "nextOn") {
                s.nextOn("DP-2");
            }
            const gone = s.shown()["DP-2"];
            s.setScreens(ONE);
            const left = files("i", 10).filter((u) => u !== gone);
            s.load([], left, { order });
            const kept = s.shown()["DP-1"];
            s.setScreens(TWO);
            assert.equal(s.shown()["DP-1"], kept);
            assert.ok(left.includes(s.shown()["DP-2"]), before + ": " + s.shown()["DP-2"] + " was " + gone);
            assert.notEqual(s.shown()["DP-2"], kept);
        }
    }
});

test("other images after Apply get a whole interval, the ones that stay go on with theirs", () => {
    const s = start(TWO, 0, 10, { order: 1 });
    const begun = s._shownAt;
    const restarts = s._timer.restarts;
    s.clock += 890e3;
    s.load([], files("i", 11), { order: 1 });
    assert.deepEqual([s._shownAt, s._timer.restarts], [begun, restarts], "a scan that keeps the turn");
    s.load([], files("i", 11), { order: 2 });
    assert.deepEqual([s._shownAt, s._timer.restarts], [s.clock, restarts + 1], "another order");
    s.clock += 890e3;
    s.load([], files("n", 11), { order: 2 });
    assert.deepEqual([s._shownAt, s._timer.restarts], [s.clock, restarts + 2], "other folders");
});

test("only the monitors that show the wallpaper count", () => {
    const s = spanState(THREE);
    assert.equal(s.screens.length, 3, "all of them until one has reported");
    s.shownOn("DP-1", true);
    s.shownOn("DP-3", true);
    s.shownOn("DP-3", true);
    s.shownOn("DP-3", false);
    assert.deepEqual(s.screens.map((x) => x.name), ["DP-1", "DP-3"]);
    assert.equal(s.screenCount, 2);
    assert.equal(s.colorReaderName, "DP-1");
});

test("a rescan keeps the turn, a changed folder drops deleted images", () => {
    const s = start(TWO, 2, 10);
    s.step("individual");
    const before = s.shown();
    s.load(files("s", 2), files("i", 10));
    assert.deepEqual(s.shown(), before);
    s.load(files("s", 2), files("i", 4));
    for (let i = 0; i < 30; i++) {
        assert.ok(values(s.shown()).every((u) => /^s00[01]$|^i00[0-3]$/.test(u)));
        s.advance();
    }
    s.load([], []);
    assert.deepEqual(values(s.shown()), ["", ""]);
});

// Images added to or deleted from the folders are found by the scan that
// follows a change: what the change has just put up has to stay.
test("added images change nothing on show, in every order, turn and lap", () => {
    for (const order of [0, 1, 2]) {
        for (const screens of [ONE, TWO, THREE]) {
            for (let ticks = 0; ticks < 40; ticks++) {
                // By name, before, between and after the others.
                for (const [spans, singles] of [[["r", "s0005", "t"], []], [[], ["h", "i0005", "i0015", "j"]], [["r"], ["h"]]]) {
                    const s = start(screens, 2, 10, { order });
                    for (let i = 0; i < ticks; i++) {
                        s.advance();
                    }
                    const before = s.shown();
                    s.load(files("s", 2).concat(spans), files("i", 10).concat(singles), { order });
                    assert.deepEqual(s.shown(), before, `order ${order}, ${ticks} changes, new: ${spans} ${singles}`);
                    s.advance();
                    const next = values(s.shown());
                    assert.ok(!values(before).some((u) => next.includes(u)), before + " again right after");
                }
            }
        }
    }
});

test("sorted orders: the spanned image on show is gone, so on to what comes after it", () => {
    const row = (s) => [...new Set(values(s.shown()))].join("");
    const turns = (s, n) => Array.from({ length: n }, () => { s.advance(); return row(s); });
    const all = "acegikmo";
    for (const lap of [0, 1, 2]) {
        const at = (span) => {
            const s = spanState(TWO);
            s.load([..."dhlp"], [...all], { order: 1 });
            assert.deepEqual([row(s), ...turns(s, 7)], ["ac", "d", "eg", "h", "ik", "l", "mo", "p"]);
            turns(s, 8 * lap);
            while (row(s) !== span) {
                s.advance();
            }
            return s;
        };
        // Deleted, or its whole folder unticked.
        let s = at("h");
        s.load([..."dlp"], [...all], { order: 1 });
        assert.deepEqual([row(s), ...turns(s, 6)], ["ik", "l", "mo", "p", "ac", "d", "eg"]);
        s = at("h");
        s.load([], [...all], { order: 1 });
        assert.deepEqual([row(s), ...turns(s, 4)], ["ik", "mo", "ac", "eg", "ik"]);
        s = at("p");
        s.load([..."dhl"], [...all], { order: 1 });
        assert.deepEqual([row(s), ...turns(s, 2)], ["ac", "d", "eg"]);
        // Nothing is left before it.
        s = at("d");
        s.load([..."hlp"], [..."gikmo"], { order: 1 });
        assert.deepEqual([row(s), ...turns(s, 2)], ["gi", "h", "km"]);
        // Previous shows something else when it goes.
        s = at("h");
        s.step("previous");
        s.load([..."dlp"], [...all], { order: 1 });
        assert.equal(row(s), "eg");
        assert.deepEqual(turns(s, 2), ["ik", "l"]);
        // Other folders: from their first image.
        s = at("h");
        s.load([..."FJ"], [..."ABCDEGHI"], { order: 1, settings: "b" });
        assert.deepEqual([row(s), ...turns(s, 3)], ["AB", "CD", "EG", "F"]);
    }
});

test("sorted orders: a new order, or folders that come late, start at the first image", () => {
    for (const changes of [1, 17, 30]) {
        const s = start(TWO, 0, 30);
        for (let i = 0; i < changes; i++) {
            s.advance();
        }
        for (const [order, first] of [[1, "i000,i001"], [2, "i029,i028"], [1, "i000,i001"]]) {
            s.load([], files("i", 30), { order });
            assert.equal(String(values(s.shown())), first, "order " + order);
            s.advance();
            s.advance();
        }
        // By way of Random, whose list is in the same order.
        s.load([], files("i", 30), { order: 0 });
        s.advance();
        s.load([], files("i", 30), { order: 1 });
        assert.equal(String(values(s.shown())), "i000,i001");
        s.advance();
        assert.equal(String(values(s.shown())), "i002,i003");
    }
    const s = start(TWO, 0, 0, { order: 1 });
    for (let i = 0; i < 6; i++) {
        s.advance(); // _emptyRetry
        s.load([], [], { order: 1 });
    }
    s.load([], files("i", 30), { order: 1 });
    assert.deepEqual(values(s.shown()), ["i000", "i001"]);
});

test("sorted orders: at the end of the list too, the line goes on after what Next Individual took", () => {
    const s = start(TWO, 0, 9, { order: 1 });
    for (let i = 0; i < 4; i++) {
        s.advance();
    }
    assert.deepEqual(values(s.shown()), ["i008", "i000"]);
    s.nextOn("DP-1");
    assert.deepEqual(values(s.shown()), ["i001", "i000"]);
    for (const next of [["i002", "i003"], ["i004", "i005"], ["i006", "i007"], ["i008", "i000"]]) {
        s.advance();
        assert.deepEqual(values(s.shown()), next);
    }
});

test("sorted orders: images added at the end of the list don't cost the spanned ones there", () => {
    const s = spanState(TWO);
    const spans = ["a0", "z0", "z1"], singles = files("i", 9);
    s.load(spans, singles, { order: 1 });
    while (values(s.shown())[0] !== "i008") {
        s.advance();
    }
    s.load(spans, [...singles, "i0045"], { order: 1 });
    assert.deepEqual(values(s.shown()), ["i008", "i000"]);
    for (const next of ["z0", "z1", "a0", "i001"]) {
        s.advance();
        assert.equal(values(s.shown())[0], next);
    }
});

test("sorted orders: the monitors keep their images when others come, go or move", () => {
    const left = monitor("HDMI-A-1", -1920, 0, 1920, 1080);
    const s = start(TWO, 0, 20, { order: 1 });
    s.setScreens([...TWO, left]);
    assert.deepEqual(s.shown(), { "DP-1": "i000", "DP-2": "i001", "HDMI-A-1": "i002" });
    s.advance();
    assert.deepEqual(s.shown(), { "HDMI-A-1": "i003", "DP-1": "i004", "DP-2": "i005" }, "left to right again");
    s.setScreens([TWO[1]]);
    assert.deepEqual(s.shown(), { "DP-2": "i005" });
    s.setScreens([{ ...TWO[0], virtualX: 1920 }, { ...TWO[1], virtualX: 0 }]);
    assert.deepEqual(s.shown(), { "DP-1": "i004", "DP-2": "i005" });
    s.advance();
    assert.deepEqual(s.shown(), { "DP-2": "i006", "DP-1": "i007" });
});

test("sorted orders: the image of a monitor that joins isn't the next one again", () => {
    for (const before of ["previous", "nextOn", "scan"]) {
        const s = start(TWO, 0, 20, { order: 1 });
        s.advance();
        s.advance();
        if (before === "previous") {
            s.step("previous");
        } else if (before === "nextOn") {
            s.nextOn("DP-1");
        } else {
            s.load([], files("i", 20).concat("i0095"), { order: 1 });
        }
        const two = s.shown();
        s.setScreens(THREE);
        const three = s.shown();
        assert.deepEqual([three["DP-1"], three["DP-2"]], values(two));
        s.advance();
        assert.ok(!values(s.shown()).some((u) => values(three).includes(u)), before + ": " + values(s.shown()) + " after " + values(three));
        assert.equal(values(s.shown())[0], files("i", 20)[Number(three["DP-3"].slice(1)) + 1]);
    }
});

test("a mirror that joins shows what its monitor does", () => {
    // Its name comes before or after the monitor's.
    for (const name of ["HDMI-A-1", "DP-0"]) {
        const mirror = monitor(name, 1920, 0, 1920, 1080);
        for (const order of [0, 1]) {
            for (const change of [(s) => s.nextOn("DP-2"), (s) => s.step("previous"), () => {}]) {
                const s = start(TWO, 0, 20, { order });
                s.advance();
                change(s);
                const two = s.shown();
                s.setScreens([...TWO, mirror]);
                assert.deepEqual(s.shown(), { ...two, [name]: two["DP-2"] });
            }
        }
    }
});

test("few images: a monitor that joins gets the one of a monitor that is off, not one on show", () => {
    for (const order of [0, 1]) {
        const s = start(TWO, 0, 2, { order });
        const tv = monitor("HDMI-A-1", 3840, 0, 1920, 1080);
        const two = s.shown();
        s.setScreens([TWO[0]]);
        s.setScreens([TWO[0], tv]);
        assert.deepEqual(s.shown(), { "DP-1": two["DP-1"], "HDMI-A-1": two["DP-2"] });
        s.setScreens(TWO);
        assert.deepEqual(s.shown(), two);
    }
});

test("random: a monitor that joins after Previous gets an image of its own", () => {
    // The order was changed since, and a spanned image was first in it.
    let checked = 0;
    for (const seed of SEEDS) {
        const s = start(TWO, 6, 8, { seed, order: 1 });
        s.load(files("s", 6), files("i", 8), { order: 0 });
        if (!s.isSpanTurn) {
            continue;
        }
        s.step("previous");
        assert.ok(!s.isSpanTurn);
        s.setScreens(THREE);
        assert.notEqual(s.turnSingles["DP-3"], undefined, "main.qml's awaitingDeal() is over");
        assert.equal(new Set(values(s.shown())).size, 3);
        checked++;
    }
    assert.ok(checked > 0);
});

test("random: a monitor that joins on a spanned turn takes no card", () => {
    const s = start(TWO, 3, 20);
    s.step("individual");
    s.step("spanned");
    const cards = s._stream.length;
    s.setScreens(THREE);
    assert.equal(s._stream.length, cards);
});

test("a deleted image is replaced on its monitor alone", () => {
    for (const order of [0, 1]) {
        const s = start(THREE, 2, 12, { order });
        s.step("individual");
        for (let left = files("i", 12); left.length > 4;) {
            const before = s.shown();
            left = left.filter((u) => u !== before["DP-2"]);
            s.load(files("s", 2), left, { order });
            const now = s.shown();
            assert.equal(now["DP-1"], before["DP-1"]);
            assert.equal(now["DP-3"], before["DP-3"]);
            assert.ok(left.includes(now["DP-2"]));
            assert.equal(new Set(values(now)).size, 3);
        }
    }
});

test("the spanned image on show was deleted: another turn", () => {
    for (const order of [0, 1]) {
        const s = start(TWO, 3, 10, { order });
        s.step("spanned");
        const gone = s.currentSpanImage;
        s.load(files("s", 3).filter((u) => u !== gone), files("i", 10), { order });
        assert.ok(!values(s.shown()).includes(gone));
        assert.ok(values(s.shown()).every((u) => u));
    }
});

test("sorted orders: the line goes on after added images and another monitor", () => {
    const s = spanState(TWO);
    const load = (spans, singles) => s.load([...spans], [...singles], { order: 1 });
    const next = () => { s.advance(); return values(s.shown()).join(""); };
    load("e", "bcdfgh");
    assert.equal(values(s.shown()).join(""), "bc");
    load("e", "abcdfgh");
    assert.equal(next(), "df");
    load("ek", "abcdfghijl");
    assert.equal(next(), "ee");
    assert.equal(next(), "gh");
    s.setScreens(THREE);
    assert.equal(values(s.shown()).join(""), "ghi");
    assert.equal(next(), "jla");
    assert.equal(next(), "kkk");
    // Deleted from the monitor in the middle: the next in line comes up.
    load("", "bcdefghi");
    assert.equal(values(s.shown()).join(""), "bcd");
    load("", "bdefghi");
    assert.equal(values(s.shown()).join(""), "bed");
    assert.equal(next(), "fgh");
});

test("settings out of range fall back; 0 switches the timer off", () => {
    const s = spanState(TWO);
    const interval = (n) => { s.load([], ["a"], { interval: n }); return s.slideInterval; };
    assert.deepEqual([0, 5, 90.7, -3, NaN, 1e9].map(interval), [0, 5, 90, 900, 900, 86400]);
    for (const [given, used] of [[7, 0], [-1, 0], [2, 2]]) {
        s.load([], ["a"], { order: given });
        assert.equal(s.order, used);
    }
});

test("one scan per settings and tick; a stuck one is taken over", () => {
    const s = spanState(TWO);
    assert.ok(s.claimScan("a|0"));
    assert.ok(!s.claimScan("a|0"));
    s.clock += s.scanClaimGrace + 1;
    assert.ok(s.claimScan("a|0"), "taken over");
    s.configure("a|0", [], ["x"], 900, 0, {});
    s.clock += s.scanClaimGrace + 1;
    assert.ok(!s.claimScan("a|0"), "finished");
    assert.ok(s.claimScan("b|0"));
    s.configure("a|0", [], ["old"], 900, 0, {});
    assert.deepEqual(s.singleImages, ["x"], "a scan of older settings is dropped");
});

test("a scan slower than the interval is used all the same", () => {
    const s = spanState(TWO);
    assert.ok(s.claimScan("a|0"));
    s.advance();
    assert.ok(s.claimScan("a|1"), "another monitor's, meanwhile");
    s.configure("a|0", [], ["x"], 900, 0, {});
    assert.deepEqual(s.singleImages, ["x"]);
});

test("the newest settings win", () => {
    const s = spanState(TWO);
    s.offerConfig(5, "five");
    s.offerConfig(3, "three");
    s.offerConfig(5, "five again");
    assert.equal(s.sharedConfig, "five");
    s.offerConfig(6, "six");
    assert.equal(s.sharedConfig, "six");
});

test("a spanned image is measured by one monitor", () => {
    const s = spanState(TWO);
    assert.ok(s.claimProbe("k"));
    assert.ok(!s.claimProbe("k"));
    s.probed("k", { width: 0, height: 0 });
    assert.ok(s.claimProbe("k"), "given up, so another may");
    s.probed("k", { width: 5120, height: 1440 });
    assert.deepEqual(s.probeSize("k"), { width: 5120, height: 1440 });
    assert.equal(s.probeSize("other"), undefined);
    assert.equal(s.probes.length, 2);
});

// -- colors --

const RED = [[0.8, 0.1, 0.1], [0.7, 0.2, 0.2]];
const BLUE = [[0.1, 0.1, 0.8], [0.2, 0.2, 0.7]];
const redOrBlue = (url) => Number(url.slice(1)) % 2 ? RED : BLUE;

test("an image's dominant and average color", () => {
    const pixels = (list) => list.flatMap(([n, ...rgba]) => Array(n).fill(rgba).flat());
    const [dominant, average] = Colors.imageColors(pixels([[3, 255, 0, 0, 255], [1, 0, 0, 255, 255], [9, 0, 255, 0, 0]]));
    assert.deepEqual(dominant, [1, 0, 0], "the transparent green doesn't count");
    assert.deepEqual(average, [0.75, 0, 0.25]);
    assert.deepEqual(Colors.imageColors(pixels([[4, 0, 0, 0, 255]]))[0], [0, 0, 0], "black is a color");
    assert.equal(Colors.imageColors(pixels([[4, 1, 2, 3, 0]])), null);
});

test("L*a*b* of white, black and red", () => {
    const close = (a, b) => a.forEach((v, i) => assert.ok(Math.abs(v - b[i]) < 0.1, a + " is not " + b));
    close(Colors.lab([1, 1, 1]), [100, 0, 0]);
    close(Colors.lab([0, 0, 0]), [0, 0, 0]);
    close(Colors.lab([1, 0, 0]), [53.2, 80.1, 67.2]);
});

test("grouping puts alike images together and keeps every one", () => {
    const cards = files("i", 12);
    const colors = Object.fromEntries(cards.map((u) => [u, redOrBlue(u)]));
    // Two without colors, so that both kinds still pair up.
    colors.i000 = null;
    colors.i002 = null;
    const turns = Colors.groupByColor(cards, 2, colors);
    assert.deepEqual(turns.flat().sort(), cards);
    for (const [a, b] of turns) {
        assert.equal(colors[a], colors[b], a + " with " + b);
    }
});

test("similar colors: turns match, and every image still comes once per deck", () => {
    for (const seed of SEEDS) {
        for (const similar of [1, 3, 5]) {
            const s = start(TWO, 0, 100, { seed, similar });
            const dealt = [];
            let mixed = 0;
            for (let i = 0; i < 150; i++) {
                readColors(s, redOrBlue);
                const [a, b] = values(s.shown());
                assert.notEqual(a, b);
                mixed += redOrBlue(a) !== redOrBlue(b);
                dealt.push(a, b);
                s.advance();
            }
            // A chunk that begins in one deck and ends in the next is
            // grouped as one, so only the cards before it are all different.
            const deck = dealt.slice(0, 100 - 2 * Colors.turnsPerChunk(similar, 2, 100));
            assert.equal(new Set(deck).size, deck.length);
            const seen = files("i", 100).map((u) => counts(dealt).get(u) || 0);
            assert.ok(Math.max(...seen) - Math.min(...seen) <= 2);
            // A chunk with an odd number of reds has one mixed turn, and
            // the first turn is dealt before any colors are read.
            const chunks = Math.ceil(150 / Colors.turnsPerChunk(similar, 2, 100));
            assert.ok(mixed <= chunks + 1, mixed + " mixed turns in " + chunks + " chunks");
        }
    }
});

test("similar colors: Next Individual on one monitor matches the others", () => {
    const s = start(TWO, 0, 100, { similar: 5 });
    for (let i = 0; i < 3; i++) {
        readColors(s, redOrBlue);
        s.advance();
    }
    for (let i = 0; i < 4; i++) {
        readColors(s, redOrBlue);
        s.nextOn("DP-2");
        const now = s.shown();
        assert.equal(redOrBlue(now["DP-1"]), redOrBlue(now["DP-2"]));
    }
});

test("too few images to choose from: no grouping", () => {
    assert.equal(Colors.turnsPerChunk(5, 1, 1000), 0, "one monitor");
    assert.ok(Colors.turnsPerChunk(5, 2, 10) < 2);
    assert.deepEqual([1, 2, 3, 4, 5].map((n) => Colors.turnsPerChunk(n, 2, 1000)), [2, 4, 6, 9, 12]);
});

test("next.sh color: the closest individual images, in every order", () => {
    for (const order of [0, 1]) {
        const s = start(TWO, 2, 30, { order });
        s.step("individual");
        const only = new Set(files("i", 30).filter((u) => !values(s.shown()).includes(u)).slice(3, 5));
        s.showColor("#cc1a1a");
        readColors(s, (u) => only.has(u) ? RED : BLUE);
        assert.ok(!s.isSpanTurn);
        assert.deepEqual(new Set(values(s.shown())), only);
        assert.deepEqual(s.searchWanted, []);
    }
});

test("next.sh color: a closer spanned image wins", () => {
    const s = start(TWO, 4, 30);
    const target = files("s", 4).find((u) => u !== s.currentSpanImage);
    const before = onShow(s);
    s.showColor("#cc1a1a");
    readColors(s, (u) => u === target ? RED : BLUE);
    assert.ok(s.isSpanTurn);
    assert.equal(s.currentSpanImage, target);
    s.step("previous");
    assert.equal(onShow(s), before);
});

test("next.sh color: a spanned image wins only if some monitor would be further off", () => {
    const near = [[0.8, 0.4, 0.1], [0.8, 0.4, 0.1]];
    for (const [singles, spanWins] of [[1, true], [2, false]]) {
        const s = start(TWO, 1, 30);
        s.step("individual");
        const red = new Set(files("i", 30).filter((u) => !values(s.shown()).includes(u)).slice(0, singles));
        s.showColor("#cc1a1a");
        readColors(s, (u) => red.has(u) ? RED : u.startsWith("s") ? near : BLUE);
        assert.equal(s.isSpanTurn, spanWins, singles + " in just that color");
    }
});

test("next.sh color: not the images on show, and the ones it takes leave the deck", () => {
    for (const seed of SEEDS) {
        const s = start(TWO, 0, 30, { seed });
        const dealt = values(s.shown());
        s.showColor("#cc1a1a");
        assert.ok(!s.searchWanted.some((u) => dealt.includes(u)));
        const picked = s.searchWanted.slice(4, 6);
        readColors(s, (u) => picked.includes(u) ? RED : BLUE);
        assert.deepEqual(new Set(values(s.shown())), new Set(picked));
        for (let turn = 1; turn < 15; turn++) {
            dealt.push(...values(s.shown()));
            s.advance();
        }
        assert.equal(new Set(dealt).size, 30, "no image twice in the deck");
    }
});

test("next.sh color: with Similar colors, the next chunk's colors are all read", () => {
    for (const seed of SEEDS.concat(Array.from({ length: 60 }, (_, i) => 100 + i))) {
        const s = start(THREE, 0, 60, { seed, similar: 2 });
        for (let i = 0; i < 2; i++) {
            readColors(s, redOrBlue);
            s.advance();
        }
        readColors(s, redOrBlue);
        s.showColor("#cc1a1a");
        readColors(s, redOrBlue);
        const next = s._stream.slice(0, 3 * Colors.turnsPerChunk(2, 3, 60));
        assert.deepEqual(next.filter((u) => !(u in s._colors)), [], "seed " + seed);
    }
});

test("next.sh color: not a color, or images that can't be read", () => {
    const s = start(TWO, 1, 10);
    const tick = s.tickCount;
    s.showColor("nonsense");
    assert.equal(s.tickCount, tick);
    assert.match(s.logged.at(-1), /not a color: nonsense/);
    s.showColor("#cc1a1a");
    readColors(s, () => null);
    assert.deepEqual(s.searchWanted, []);
    assert.ok(values(s.shown()).every((u) => u));
});

// -- Previous --

test("Previous: back through every change, in every order", () => {
    for (const order of [0, 1, 3]) {
        for (const seed of SEEDS) {
            const s = start(TWO, 5, 20, { order, seed });
            assert.ok(!s.canGoBack);
            const seen = [onShow(s)];
            for (const kind of ["next", "next", "spanned", "individual", "next", "DP-2", "DP-1", "next"]) {
                kind.startsWith("DP") && !s.isSpanTurn ? s.nextOn(kind) : s.step(kind.startsWith("DP") ? "next" : kind);
                seen.push(onShow(s));
            }
            const tick = s.tickCount;
            for (const was of seen.slice(0, -1).reverse()) {
                assert.ok(s.canGoBack);
                s.step("previous");
                assert.equal(onShow(s), was);
            }
            assert.equal(s.tickCount, tick);
            assert.ok(!s.canGoBack);
            s.step("previous");
            assert.equal(onShow(s), seen[0], "nothing before the first");
        }
    }
});

test("Previous: Next after it goes on to a new turn", () => {
    for (const order of [0, 1]) {
        // The same slideshow with and without going back.
        const [s, plain] = [start(TWO, 4, 20, { order }), start(TWO, 4, 20, { order })];
        for (let i = 0; i < 5; i++) {
            s.advance();
            plain.advance();
        }
        s.step("previous");
        s.step("previous");
        const back = onShow(s);
        s.step("next");
        plain.step("next");
        assert.equal(onShow(s), onShow(plain));
        s.step("previous");
        assert.equal(onShow(s), back, "and back again");
    }
});

test("Previous: Next after it never shows the same again", () => {
    for (const order of [0, 1, 3]) {
        for (const seed of SEEDS) {
            for (const [screens, spans, singles] of [[TWO, 2, 0], [TWO, 3, 0], [ONE, 0, 2], [TWO, 0, 4], [TWO, 1, 2], [ONE, 3, 2]]) {
                for (const kind of ["next", "spanned", "individual"]) {
                    if ((kind === "spanned" && spans < 2) || (kind === "individual" && singles <= screens.length)) {
                        continue;
                    }
                    for (let turns = 1; turns < 7; turns++) {
                        const s = start(screens, spans, singles, { order, seed });
                        for (let i = 0; i < turns; i++) {
                            s.advance();
                        }
                        s.step("previous");
                        const back = onShow(s);
                        s.step(kind);
                        assert.notEqual(onShow(s), back, `order ${order}, seed ${seed}, ${spans}+${singles}, ${turns} turns, ${kind}`);
                    }
                }
            }
        }
    }
    // With only one there is nothing else.
    const one = start(ONE, 1, 0);
    one.step("next");
    one.step("spanned");
    assert.equal(one.currentSpanImage, "s000");
    assert.equal(one.tickCount, 2);
});

test("Previous: a Next on one monitor is undone on that one", () => {
    for (const order of [0, 1]) {
        const s = start(THREE, 0, 20, { order });
        s.advance();
        const before = s.shown();
        s.nextOn("DP-2");
        const taken = s.shown()["DP-2"];
        s.step("previous");
        assert.deepEqual(s.shown(), before);
        s.nextOn("DP-2");
        assert.notEqual(s.shown()["DP-2"], taken, "Next Individual gives a new one");
        assert.equal(s.shown()["DP-1"], before["DP-1"]);
    }
});

test("Previous: restarts the interval and asks for a scan, unless there's nothing to go back to", () => {
    const s = start(TWO, 2, 10);
    const round = s.scanRound;
    s.step("previous");
    assert.equal(s._timer.restarts, 0);
    assert.equal(s.scanRound, round);
    s.advance();
    s.step("previous");
    assert.equal(s._timer.restarts, 1);
    assert.equal(s.scanRound, round + 2);
});

test("Next Individual on one monitor asks for a scan and restarts the interval", () => {
    const s = start(TWO, 0, 10);
    const round = s.scanRound, tick = s.tickCount;
    s.nextOn("DP-1");
    assert.equal(s.tickCount, tick);
    assert.equal(s.scanRound, round + 1);
    assert.equal(s._timer.restarts, 1);
});

test("Previous: the history is bounded, and one image is no history", () => {
    const s = start(TWO, 10, 200);
    for (let i = 0; i < 300; i++) {
        s.advance();
    }
    assert.equal(s._history.length, 50);
    const one = start(ONE, 0, 1);
    one.advance();
    one.advance();
    assert.ok(!one.canGoBack);
});

test("Previous: images deleted meanwhile", () => {
    for (const order of [0, 1]) {
        const s = start(TWO, 0, 12, { order });
        const turns = [s.shown()];
        for (let i = 0; i < 3; i++) {
            s.advance();
            turns.push(s.shown());
        }
        // One of the last turn's, and both of the one before.
        const gone = [turns[2]["DP-1"], ...values(turns[1])];
        s.load([], files("i", 12).filter((u) => !gone.includes(u)), { order });
        s.step("previous");
        const now = s.shown();
        assert.equal(now["DP-2"], turns[2]["DP-2"]);
        assert.equal(now["DP-1"], turns[3]["DP-1"], "it keeps its own");
        s.step("previous");
        assert.deepEqual(s.shown(), turns[0], "a turn without images is skipped");
    }
});

test("Previous: the scan after it finds its image deleted", () => {
    for (const order of [0, 1]) {
        const s = start(ONE, 6, 0, { order });
        const seen = [s.currentSpanImage];
        for (let i = 0; i < 3; i++) {
            s.advance();
            seen.push(s.currentSpanImage);
        }
        s.step("previous");
        assert.equal(s.currentSpanImage, seen[2]);
        s.load(files("s", 6).filter((u) => u !== seen[2]), [], { order });
        assert.equal(s.currentSpanImage, seen[1], "further back");
        // With none left it goes to the turn of now.
        s.load(files("s", 6).filter((u) => !seen.slice(0, 3).includes(u)), [], { order });
        assert.ok(!seen.slice(0, 3).includes(s.currentSpanImage));
        assert.ok(!s.canGoBack);
    }
});

test("Previous: the scan after it finds its individual images deleted", () => {
    for (const order of [0, 1]) {
        for (const screens of [ONE, TWO]) {
            const s = start(screens, 0, 20, { order });
            const seen = [s.shown()];
            for (let i = 0; i < 3; i++) {
                s.advance();
                seen.push(s.shown());
            }
            s.step("previous");
            const gone = values(seen[2]);
            let left = files("i", 20).filter((u) => !gone.includes(u));
            s.load([], left, { order });
            assert.deepEqual(s.shown(), seen[1], "further back");
            s.advance();
            const shown = [...seen.slice(0, 2), seen[3]].flatMap(values);
            assert.ok(!values(s.shown()).some((u) => shown.includes(u) && order === 1), "on to the next turn");
            // With none left before it: the turn of now.
            s.step("previous");
            left = left.filter((u) => !shown.includes(u));
            s.load([], left, { order });
            assert.ok(values(s.shown()).every((u) => left.includes(u)));
            assert.ok(!s.canGoBack);
        }
    }
    // One of two: the other monitor keeps its own.
    const s = start(TWO, 0, 20);
    const first = s.shown();
    s.advance();
    s.step("previous");
    s.load([], files("i", 20).filter((u) => u !== first["DP-1"]));
    assert.equal(s.shown()["DP-2"], first["DP-2"]);
    assert.ok(!values(first).includes(s.shown()["DP-1"]));
});

test("Previous: images added after it don't bring back what it went back from", () => {
    for (const order of [0, 1]) {
        const s = start(ONE, 8, 0, { order });
        s.advance();
        s.advance();
        const left = s.currentSpanImage;
        s.step("previous");
        const now = s.currentSpanImage;
        s.load(files("s", 8).concat("s900"), [], { order });
        assert.equal(s.currentSpanImage, now);
        s.advance();
        assert.notEqual(s.currentSpanImage, left);
        assert.notEqual(s.currentSpanImage, now);
    }
});

test("Previous: monitors added or removed meanwhile", () => {
    for (const order of [0, 1]) {
        const s = start(THREE, 0, 30, { order });
        const first = s.shown();
        s.advance();
        s.setScreens(TWO);
        s.step("previous");
        assert.deepEqual(s.shown(), { "DP-1": first["DP-1"], "DP-2": first["DP-2"] });
        // One joins while an earlier turn is on show.
        s.setScreens(THREE);
        const joined = s.shown();
        assert.equal(joined["DP-1"], first["DP-1"]);
        assert.equal(joined["DP-2"], first["DP-2"]);
        assert.equal(new Set(values(joined)).size, 3);

        // Another connector: it takes the image of the monitor that left.
        const t = start(TWO, 0, 30, { order });
        const was = t.shown();
        t.advance();
        t.setScreens([TWO[0], { ...TWO[1], name: "HDMI-A-1" }]);
        t.step("previous");
        assert.deepEqual(t.shown(), { "DP-1": was["DP-1"], "HDMI-A-1": was["DP-2"] });

        // More monitors than then.
        const u = start(TWO, 0, 30, { order });
        const two = u.shown();
        u.advance();
        u.setScreens(THREE);
        u.advance();
        u.step("previous");
        u.step("previous");
        const three = u.shown();
        assert.deepEqual([three["DP-1"], three["DP-2"]], [two["DP-1"], two["DP-2"]]);
        assert.equal(new Set(values(three)).size, 3);
    }
});

test("Previous: another order keeps the way back", () => {
    const s = start(TWO, 3, 12);
    s.advance();
    const was = onShow(s);
    s.load(files("s", 3), files("i", 12), { order: 1 });
    s.step("previous");
    assert.equal(onShow(s), was);
});
