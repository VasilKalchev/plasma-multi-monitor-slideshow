"use strict";
// contents/next.sh, with a dbus-send that only writes down what it's
// asked and answers as Plasma and KWin would.
const test = require("node:test");
const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { REPO } = require("./plugin.js");

const bin = fs.mkdtempSync(path.join(os.tmpdir(), "mms-next-"));
test.after(() => fs.rmSync(bin, { recursive: true }));
fs.writeFileSync(path.join(bin, "dbus-send"), `#!/bin/sh
case "$*" in
    *activeOutputName*) [ -n "$OUTPUT_NAME" ] || exit 1; echo "   string \\"$OUTPUT_NAME\\"" ;;
    *) for last; do :; done; printf %s "$last" > "$0.script"; echo "   string \\"$REPLY\\"" ;;
esac
`, { mode: 0o755 });

// Runs next.sh, then the script it sent to the shell, and returns the
// command that script wrote, without the time.
function run(args, { output = "DP-2", reply = "ok" } = {}) {
    const sent = path.join(bin, "dbus-send.script");
    fs.rmSync(sent, { force: true });
    const r = spawnSync("sh", [path.join(REPO, "contents/next.sh"), ...args], {
        encoding: "utf8", env: { PATH: bin + ":" + process.env.PATH, OUTPUT_NAME: output, REPLY: reply },
    });
    if (!fs.existsSync(sent)) {
        return { status: r.status };
    }
    const id = JSON.parse(fs.readFileSync(path.join(REPO, "metadata.json"))).KPlugin.Id;
    const written = [];
    const desktop = (wallpaperPlugin, screen) =>
        ({ wallpaperPlugin, screen, writeConfig: (key, value) => written.push([screen, key, value]) });
    const script = fs.readFileSync(sent, "utf8").replace(/^string:/, "");
    new Function("desktops", "screenCount", "print", script)(
        () => [desktop("org.kde.image", 0), desktop(id, -1), desktop(id, 1), desktop(id, 2)], 3, () => {});
    assert.equal(written.length, 1, "written to one desktop");
    assert.deepEqual(written[0].slice(0, 2), [1, "Command"]);
    return { status: r.status, command: written[0][2].replace(/ \d{13}/, " TIME") };
}

test("each action", () => {
    assert.deepEqual(run([]), { status: 0, command: "next TIME" });
    assert.deepEqual(run(["previous"]), { status: 0, command: "previous TIME" });
    assert.deepEqual(run(["spanned"]), { status: 0, command: "spanned TIME" });
    assert.deepEqual(run(["individual"]), { status: 0, command: "individual TIME DP-2" });
    assert.deepEqual(run(["individual"], { output: "" }), { status: 0, command: "individual TIME" });
});

test("colors: names and hex codes", () => {
    assert.equal(run(["color", "teal"]).command, "color TIME teal");
    assert.equal(run(["color", "3a6ea5"]).command, "color TIME #3a6ea5");
    assert.equal(run(["color", "#fff"]).command, "color TIME #fff");
});

test("anything else is refused and not sent", () => {
    for (const args of [["sideways"], ["color"], ["color", "#12"], ["color", "#12345g"], ["color", "x'); evil('"], ["color", "a b"]]) {
        assert.deepEqual(run(args), { status: 2 }, args.join(" "));
    }
});

test("no monitor runs the plugin", () => {
    assert.equal(run([], { reply: "none" }).status, 1);
});
