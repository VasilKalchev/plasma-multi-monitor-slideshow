/*
    Measures a laid-out settings page for tests/settings-layout.py: every
    control, label, monitor tile and separator that can be seen, with its
    place on the page. Read-only: it never changes the page.
*/
import QtQuick
import QtQuick.Templates as T

QtObject {
    // "QQuickText(0x55d0…)", "ComboBox_QMLTYPE_42(0x…)" -> "QQuickText",
    // "ComboBox".
    function className(item) {
        return String(item).replace(/\(0x.*$/, "").replace(/_QML(TYPE)?_\d+$/, "");
    }

    // Which items are measured; null for the ones only walked through.
    // Controls and the folders and images (a SplitView) are measured as a
    // whole, not looked into.
    function kindOf(item) {
        if (item instanceof T.SplitView) {
            return "split";
        }
        if (item instanceof T.Control) {
            return "control";
        }
        if (item instanceof Text) {
            return "label";
        }
        const cls = className(item);
        if (cls === "Separator") {
            return "separator";
        }
        // Monitor tiles: Rectangles with rounded corners. Plain ones are
        // backgrounds.
        if (item instanceof Rectangle && item.radius > 0) {
            return "rect";
        }
        return null;
    }

    function textOf(item) {
        let t = "";
        if (item.displayText !== undefined && typeof item.displayText === "string") {
            t = item.displayText;
        } else if (item.text !== undefined && typeof item.text === "string") {
            t = item.text;
        }
        return t.replace(/<[^>]*>/g, "").replace(/&amp;/g, "&");
    }

    function intersect(a, b) {
        const x = Math.max(a.x, b.x), y = Math.max(a.y, b.y);
        const r = Math.min(a.x + a.w, b.x + b.w), btm = Math.min(a.y + a.h, b.y + b.h);
        return { x: x, y: y, w: Math.max(0, r - x), h: Math.max(0, btm - y) };
    }

    function round(v) {
        return Math.round(v * 100) / 100;
    }

    // A Kirigami FormLayout's row label: a child of the grid inside it
    // (the rows' own items are children of the FormLayout itself).
    function isBuddy(item) {
        return item.parent && item.parent.parent && className(item.parent) === "QQuickGridLayout"
            && className(item.parent.parent) === "FormLayout";
    }

    // The visible part of an item on the page (clipped by every ancestor
    // that clips), or null if none of it can be seen.
    function visibleRect(item, page) {
        if (!item.visible || item.width <= 0 || item.height <= 0) {
            return null;
        }
        const p = item.mapToItem(page, 0, 0);
        let r = { x: p.x, y: p.y, w: item.width, h: item.height };
        for (let a = item; a && a !== page; a = a.parent) {
            if (a.opacity <= 0.001) {
                return null;
            }
            if (a.clip && a !== item) {
                const q = a.mapToItem(page, 0, 0);
                r = intersect(r, { x: q.x, y: q.y, w: a.width, h: a.height });
            }
        }
        return r.w > 0.5 && r.h > 0.5 ? r : null;
    }

    function pathOf(item, page) {
        const parts = [];
        for (let a = item; a && a !== page; a = a.parent) {
            const p = a.parent;
            if (!p) {
                return null;
            }
            let i = 0;
            for (; i < p.children.length; i++) {
                if (p.children[i] === a) {
                    break;
                }
            }
            parts.unshift(i);
        }
        return "/" + parts.join("/");
    }

    // Inside the folders and images: the headers above them, and the
    // thumbnail grid with the view it scrolls in, and how far the folder
    // lists go past the bottom, where they can't be scrolled to.
    function panesOf(split, page) {
        const headers = [];
        let grid = null;
        let past = 0;
        const bottom = split.mapToItem(page, 0, 0).y + split.height;
        function walk(item) {
            if (!item.visible) {
                return;
            }
            const cls = className(item);
            const p = item.mapToItem(page, 0, 0);
            if (item instanceof ListView) {
                past = Math.max(past, round(p.y + item.height - bottom));
            }
            if (cls === "InlineViewHeader") {
                headers.push({ text: textOf(item), x: round(p.x), y: round(p.y), w: round(item.width), h: round(item.height) });
                return;
            }
            if (item instanceof GridView) {
                let view = item.parent;
                while (view && !(view instanceof T.ScrollView)) {
                    view = view.parent;
                }
                view = view || item;
                const v = view.mapToItem(page, 0, 0);
                grid = { count: item.count, x: round(p.x), w: round(item.width), cellWidth: item.cellWidth,
                         columns: Math.max(1, Math.floor(item.width / item.cellWidth)),
                         viewX: round(v.x), viewW: round(view.width) };
                return;
            }
            for (let i = 0; i < item.children.length; i++) {
                walk(item.children[i]);
            }
        }
        walk(split);
        return { headers: headers, grid: grid, past: past };
    }

    function snapshot(page) {
        const items = [];
        let panes = null;
        const infinite = { x: -1e6, y: -1e6, w: 2e6, h: 2e6 };
        function walk(item, path, clip) {
            if (!item.visible || item.opacity <= 0.001) {
                return;
            }
            const p = item.mapToItem(page, 0, 0);
            const r = { x: p.x, y: p.y, w: item.width, h: item.height };
            const kind = kindOf(item);
            if (kind !== null) {
                const v = intersect(clip, r);
                if (v.w > 0.5 && v.h > 0.5) {
                    items.push({
                        path: path,
                        cls: className(item),
                        kind: kind,
                        text: textOf(item),
                        x: round(v.x), y: round(v.y), w: round(v.w), h: round(v.h),
                        fullW: round(r.w), fullH: round(r.h),
                        iw: round(item.implicitWidth), ih: round(item.implicitHeight),
                        enabled: item.enabled,
                        truncated: kind === "label" ? !!item.truncated : false,
                        wraps: kind === "label" ? item.wrapMode !== Text.NoWrap : false,
                        buddy: kind === "label" && isBuddy(item),
                        inTile: kind === "label" && item.parent instanceof Rectangle && item.parent.radius > 0,
                        checkable: kind === "control" && item.checkable === true,
                        checked: kind === "control" && item.checked === true
                    });
                }
                if (kind === "split") {
                    panes = panesOf(item, page);
                }
                if (kind === "control" || kind === "split") {
                    return;
                }
            }
            const c = item.clip ? intersect(clip, r) : clip;
            for (let i = 0; i < item.children.length; i++) {
                walk(item.children[i], path + "/" + i, c);
            }
        }
        walk(page, "", infinite);

        // Tab order: every control Tab reaches should be on screen. Items in
        // the folders and images, or inside a measured control (the field of
        // an editable combo box), are someone else's business.
        const hiddenFocus = [];
        let it = page;
        for (let n = 0; n < 400; n++) {
            it = it.nextItemInFocusChain(true);
            if (!it || it === page) {
                break;
            }
            const path = pathOf(it, page);
            if (path === null) {
                continue;
            }
            if (visibleRect(it, page) === null) {
                hiddenFocus.push({ path: path, cls: className(it), text: textOf(it) });
            }
        }

        let columns = 0;
        for (let i = 0; i < page.children.length; i++) {
            if (className(page.children[i]) === "QQuickGridLayout") {
                columns = page.children[i].columns;
                break;
            }
        }

        return {
            width: round(page.width),
            height: round(page.height),
            implicitWidth: round(page.implicitWidth),
            implicitHeight: round(page.implicitHeight),
            columns: columns,
            layoutWidth: round(page.layoutWidth),
            sideMargin: round(page.sideMargin),
            panes: panes,
            items: items,
            hiddenFocus: hiddenFocus
        };
    }
}
