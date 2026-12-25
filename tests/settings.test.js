"use strict";
// The settings page's own logic (config.qml), and that the files that
// have to agree with each other do.
const test = require("node:test");
const assert = require("node:assert/strict");
const { spawn } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { REPO, read, ui, configQml } = require("./plugin.js");

test("Change every: every time shown can be typed back", () => {
    const c = configQml(["intervalText", "parseInterval"], ["intervalPresets"]);
    for (const s of [...c.intervalPresets, 1, 59, 61, 3599, 3661, 86399]) {
        assert.equal(c.parseInterval(c.intervalText(s)), s, c.intervalText(s));
    }
});

test("Change every: typed times", () => {
    const c = configQml(["intervalText", "parseInterval"], ["intervalPresets"]);
    const cases = {
        "45": 2700, "1h 30m": 5400, "2:15": 8100, "1.5 h": 5400, "1,5h": 5400, "90s": 90, "1 day": 86400,
        "2 hours, 5 minutes": 7500, " Never ": 0, "0": 0, "3 days": 86400, "99:00": 86400,
        "": -1, "soon": -1, "5 x": -1, "h": -1, "-5": -1, "5m!": -1,
    };
    for (const [text, seconds] of Object.entries(cases)) {
        assert.equal(c.parseInterval(text), seconds, JSON.stringify(text));
    }
});

test("Check for updates compares versions by number", () => {
    const { isNewer } = configQml(["isNewer"]);
    assert.ok(isNewer("1.10.0", "1.9.0"));
    assert.ok(isNewer("1.2.1", "1.2"));
    assert.ok(!isNewer("1.2.0", "1.2"));
    assert.ok(!isNewer("1.1.9", "1.2.0"));
});

test("every setting is in main.xml and in the settings page, with the same default", () => {
    const entries = [...read(path.join(REPO, "contents/config/main.xml"))
        .matchAll(/<entry name="(\w+)" type="(\w+)">[\s\S]*?<default>(.*?)<\/default>/g)];
    const declared = new Map([...read(ui("config.qml")).matchAll(/^    property [\w<>]+ cfg_(\w+): (.*)$/gm)]
        .map((m) => [m[1], m[2]]));
    const keys = entries.map((m) => m[1]).filter((k) => k !== "Command");
    assert.deepEqual([...declared.keys()].filter((k) => !k.endsWith("Default")).sort(), keys.slice().sort());
    for (const [, key, type, value] of entries) {
        if (key === "Command") {
            continue;
        }
        assert.equal(declared.get(key + "Default"), declared.get(key), key + "Default");
        const simple = /^(Int|Bool)$/i.test(type) && /^(\d+|true|false)$/.test(declared.get(key));
        if (simple) {
            assert.equal(declared.get(key), value, key + " in main.xml");
        }
    }
});

test("every control that changes a setting stamps it", () => {
    const edits = [...read(ui("config.qml")).matchAll(/ root(?:\.cfg_\w+|\["cfg_" \+ modelData\.key\]) = [^;]*;\s*(\S*)/g)];
    assert.ok(edits.length >= 10, edits.length + " found");
    for (const [text, next] of edits) {
        assert.equal(next, "root.stamp();", text);
    }
});

test("files that translate use the plugin's domain", () => {
    const id = JSON.parse(read(path.join(REPO, "metadata.json"))).KPlugin.Id;
    for (const file of fs.readdirSync(ui("")).filter((f) => f.endsWith(".qml"))) {
        const source = read(ui(file));
        if (/i18nd/.test(source)) {
            assert.ok(source.includes('property string td: "plasma_wallpaper_' + id + '"'), file);
            assert.ok(!/i18n[dcp]*\((?!td\b)/.test(source), file + " has a call without td");
        }
    }
});

test("the changelog has the version of metadata.json", () => {
    const version = JSON.parse(read(path.join(REPO, "metadata.json"))).KPlugin.Version;
    assert.match(read(path.join(REPO, "CHANGELOG.md")), new RegExp("^## " + version.replaceAll(".", "\\.") + " \\(", "m"));
});

test("the call to the shell outlives the settings page", async () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), "mms-settings-test-"));
    try {
        // A dbus-send that takes a while.
        fs.writeFileSync(path.join(dir, "dbus-send"), `#!/bin/sh
touch "${dir}/started"; sleep 0.3; touch "${dir}/sent"; exit 3
`, { mode: 0o755 });
        const c = configQml(["evaluateInShell"]);
        let command = "";
        c.shell = { connectSource: (source) => { command = source; } };
        c.evaluateInShell("print(1);");
        const run = () => spawn("sh", ["-c", command], { env: { PATH: dir + ":" + process.env.PATH }, stdio: "ignore" });
        const exit = (p) => new Promise((resolve) => p.on("exit", resolve));
        const until = async (name) => {
            for (let i = 0; i < 300 && !fs.existsSync(path.join(dir, name)); i++) {
                await new Promise((resolve) => setTimeout(resolve, 10));
            }
            assert.ok(fs.existsSync(path.join(dir, name)), name);
        };
        assert.equal(await exit(run()), 3, "its exit code comes back");
        fs.rmSync(path.join(dir, "started"));
        fs.rmSync(path.join(dir, "sent"));
        const page = run();
        await until("started");
        page.kill("SIGKILL");  // as the page's DataSource does when it goes
        await exit(page);
        assert.ok(!fs.existsSync(path.join(dir, "sent")));
        await until("sent");
    } finally {
        fs.rmSync(dir, { recursive: true, force: true });
    }
});
