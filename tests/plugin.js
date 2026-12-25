"use strict";
/*
    Loads the plugin's logic into Node, so it can be tested without Plasma:
    the .js files whole, and the functions of a .qml file cut out of it by
    name. Nothing is drawn and no binding runs by itself; a QML property
    that is computed from others is computed again whenever it's read.
*/
const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");

const REPO = path.dirname(__dirname);
const ui = (name) => path.join(REPO, "contents", "ui", name);
const read = (file) => fs.readFileSync(file, "utf8");

// What the .js files see of Qt. A test can set the platform to "wayland".
const platform = { pluginName: "xcb" };

// A `.pragma library` file, as an object of its functions and variables.
function library(name) {
    const source = read(ui(name)).replace(/^\.pragma library$/m, "");
    const names = [...source.matchAll(/^(?:function|var) (\w+)/gm)].map((m) => m[1]);
    return new Function("Qt", source + "\nreturn { " + names.join(", ") + " };")({ platform });
}

const Desk = library("desk.js");
const Images = library("images.js");
const Colors = library("colors.js");

// What the code may use besides the QML file's own names. Any other name
// throws, so a property that was renamed fails the test instead of
// silently reading undefined or making a global.
const GLOBALS = new Set(["Math", "Object", "Array", "String", "Number", "JSON", "RegExp", "Infinity", "NaN",
                         "undefined", "isFinite", "isNaN", "parseInt", "parseFloat"]);

function scope(state) {
    return new Proxy(state, {
        has: (t, key) => typeof key === "symbol" ? key in t : !GLOBALS.has(key),
        get: (t, key) => {
            if (typeof key !== "symbol" && !(key in t)) {
                throw new ReferenceError(key + " is not in the file or the test's setup");
            }
            return t[key];
        },
        set: (t, key, value) => {
            if (!(key in t)) {
                throw new ReferenceError("assignment to " + key + ", which isn't declared");
            }
            t[key] = value;
            return true;
        },
    });
}

function evaluate(state, code) {
    return new Function("__scope", "with (__scope) { return (" + code + "); }")(scope(state));
}

// A member of the file's root object: from its line to the closing brace
// at the same indentation.
function block(source, start, what) {
    const at = source.indexOf(start);
    if (at === -1) {
        throw new Error(what + " not found");
    }
    const end = source.indexOf("\n    }\n", at);
    return source.slice(at, end + 6);
}

function addFunctions(state, source, names) {
    for (const name of names) {
        state[name] = evaluate(state, block(source, "    function " + name + "(", "function " + name).trim());
    }
}

// SpanState.qml as a plain object, with every property and function.
// `screens` are { name, virtualX, virtualY, width, height }.
function spanState(screens, seed = 1) {
    const source = read(ui("SpanState.qml"));
    const timer = () => ({ running: true, restarts: 0, restart() { this.restarts++; } });
    const state = {
        Colors, Desk, Images,
        Date: { now: () => state.clock },
        clock: 1e12,
        console: { info: (t) => state.logged.push(t), warn: (t) => state.logged.push(t) },
        logged: [],
        Qt: {
            application: { screens },
            size: (width, height) => ({ width, height }),
            md5: (text) => crypto.createHash("md5").update(text).digest("hex"),
            // Run by settle(), once each.
            callLater: (f) => state.later.add(f),
            color: (text) => {
                const hex = /^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(text);
                if (!hex) {
                    throw new Error("not a color");
                }
                const [r, g, b] = hex.slice(1).map((h) => parseInt(h, 16) / 255);
                return { valid: true, r, g, b };
            },
        },
        StandardPaths: { GenericStateLocation: 1 },
        later: new Set(),
        probes: [],
        probeFinished: (key, size) => state.probes.push([key, size]),
        configured: () => {},
    };
    state.root = state;
    const lines = source.split("\n");
    const empty = { int: 0, real: 0, string: "", bool: false };
    for (let i = 0; i < lines.length; i++) {
        const m = /^    (readonly )?property (\w+) (\w+)(?:: (.*?))?(?:\s+\/\/ .*)?$/.exec(lines[i]);
        if (!m) {
            continue;
        }
        const [, readonly, type, name, value] = m;
        if (type === "Timer") {
            state[name] = timer();
        } else if (type === "Component") {
            state[name] = null;
        } else if (name === "baseSeed") {
            state[name] = seed;
        } else if (readonly) {
            let code = value;
            if (value === "{") {
                code = "(function () " + block(lines.slice(i).join("\n"), "{", name) + ")()";
            }
            Object.defineProperty(state, name, { get: () => evaluate(state, code), enumerable: true });
        } else {
            state[name] = value === undefined ? empty[type] : evaluate(state, value);
        }
    }
    addFunctions(state, source, [...source.matchAll(/^    function (\w+)\(/gm)].map((m) => m[1]));

    // The saved state's file.
    state.file = "";
    state.writes = 0;
    state._stateText = () => state.file;
    state._writeState = (text) => {
        state.file = text;
        state.writes++;
    };
    state._syncState = () => {};
    state.settle = () => {
        const later = [...state.later];
        state.later.clear();
        later.forEach((f) => f());
    };

    const screensChanged = evaluate(state, "function () "
        + block(source, "    onScreensChanged: {", "onScreensChanged").replace("    onScreensChanged: ", ""));
    // Monitors come, go or move.
    state.setScreens = (list) => {
        state.Qt.application.screens = list;
        screensChanged();
    };
    // Folder contents, as a finished scan hands them over. `times` maps a
    // URL to its modification time.
    state.load = (spans, singles, { order = 0, interval = 900, times = {}, settings = "a" } = {}) => {
        const keys = {};
        for (const url of spans.concat(singles)) {
            keys[url] = { name: url.split("/").pop().toLowerCase(), time: times[url] || 0, url };
        }
        const claim = settings + "|" + state.scanRound;
        state.claimScan(claim);
        state.configure(claim, spans.slice(), singles.slice(), interval, order, keys);
    };
    // What each monitor shows, by connector name (main.qml's currentSource).
    state.shown = () => {
        const out = {};
        for (const s of state.screens) {
            const main = mainQml({ SpanState: state, screens: state.screens, me: s.name });
            out[s.name] = state.isSpanTurn ? state.currentSpanImage : main.computeMySingleSource();
        }
        return out;
    };
    return state;
}

// The functions of main.qml that decide what one monitor shows and where.
function mainQml({ SpanState, screens, me, matchPhysicalSize = true, spanFit = 0, sizes = {} }) {
    const source = read(ui("main.qml"));
    const own = screens.find((s) => s.name === me);
    const state = {
        Desk,
        SpanState: SpanState || { screens },
        myScreenName: me, myVX: own.virtualX, myVY: own.virtualY,
        width: own.width, height: own.height,
        matchPhysicalSize, spanFit, monitorSizes: sizes,
    };
    state.root = state;
    addFunctions(state, source, ["deskLayout", "myScreenIndex", "computeGeomFor", "computeMySingleSource"]);
    return state;
}

// Functions and one-line properties of config.qml, by name.
function configQml(functions, properties = []) {
    const source = read(ui("config.qml"));
    const fill = (text, args) => text.replace(/%(\d)/g, (_, n) => String(args[n - 1]));
    const state = {
        td: "",
        i18nd: (d, text, ...args) => fill(text, args),
        i18ndc: (d, context, text, ...args) => fill(text, args),
    };
    state.root = state;
    for (const name of properties) {
        const m = new RegExp("^    (?:readonly )?property \\w+ " + name + ": (\\[[^\\]]*\\]|.*)$", "m").exec(source);
        if (!m) {
            throw new Error("property " + name + " not found");
        }
        state[name] = evaluate(state, m[1]);
    }
    addFunctions(state, source, functions);
    return state;
}

// A monitor, sized in pixels, with its diagonal in inches (0: unknown).
function monitor(name, x, y, width, height, inches = 0) {
    return {
        name, virtualX: x, virtualY: y, width, height,
        pixelDensity: inches ? Math.hypot(width, height) / (inches * 25.4) : 0,
        manufacturer: "", model: "",
    };
}

module.exports = { REPO, read, ui, platform, Desk, Images, Colors, spanState, mainQml, configQml, monitor };
