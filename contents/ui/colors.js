/*
    Similar colors: how alike two images look and how a chunk of upcoming
    images is grouped into turns, shared by the slideshow (SpanState.qml)
    and the settings page's preview (ColorPreview.qml), so the preview
    groups the way the slideshow does.

    An image's colors are [dominant, average], each [r, g, b] from 0 to 1,
    as Kirigami's ImageColors reads them from a 16x16 copy; null when they
    couldn't be read.
*/
.pragma library

// How many turns a chunk has: 2, 4, 6, 9 or 12 by strength (1 to 5),
// fewer for a small folder, so that a chunk's cards all differ. A bigger
// chunk gives the grouping more cards to choose from, so closer matches.
// Under 2 there is nothing to choose from, and the cards are dealt as
// they come. `positions` is how many places show an image at once
// (mirrored monitors are one), `images` how many individual images there
// are.
function turnsPerChunk(strength, positions, images) {
    var turns = [2, 4, 6, 9, 12][Math.max(1, Math.min(5, strength)) - 1];
    return positions > 1 ? Math.min(turns, Math.floor(images / (4 * positions))) : 0;
}

// CIE L*a*b* of an sRGB color, so distances follow what the eye sees.
function lab(rgb) {
    var lin = rgb.map(function (c) {
        return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
    });
    var x = (0.4124 * lin[0] + 0.3576 * lin[1] + 0.1805 * lin[2]) / 0.95047;
    var y = 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2];
    var z = (0.0193 * lin[0] + 0.1192 * lin[1] + 0.9505 * lin[2]) / 1.08883;
    var f = function (t) {
        return t > 0.008856 ? Math.cbrt(t) : 7.787 * t + 16 / 116;
    };
    return [116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z))];
}

function labs(colors) {
    return colors ? [lab(colors[0]), lab(colors[1])] : null;
}

// How far apart two cards' colors look, from their labs().
function labDist(a, b) {
    if (a === null || b === null) {
        return 1000;
    }
    var d = 0;
    for (var k = 0; k < 2; k++) {
        d += Math.hypot(a[k][0] - b[k][0], a[k][1] - b[k][1], a[k][2] - b[k][2]);
    }
    return d;
}

// Splits a chunk into turns of `size` cards that look alike: again and
// again, the card whose size - 1 nearest cards are the nearest takes
// them. The turns are dealt in the order of their first card in the
// shuffle, and each turn's cards in that order too. A card without
// colors is far from everything. `colors` maps a card to its colors.
function groupByColor(cards, size, colors) {
    var all = cards.map(function (url) { return labs(colors[url] || null); });
    var dist = function (i, j) { return labDist(all[i], all[j]); };
    var rest = [];
    for (var r = 0; r < cards.length; r++) {
        rest.push(r);
    }
    var turns = [];
    while (rest.length > 0) {
        var best = null;
        var bestCost = Infinity;
        for (var a = 0; a < rest.length; a++) {
            var near = rest.filter(function (o) { return o !== rest[a]; })
                           .sort(function (p, q) { return dist(rest[a], p) - dist(rest[a], q); })
                           .slice(0, size - 1);
            var cost = 0;
            for (var b = 0; b < near.length; b++) {
                cost += dist(rest[a], near[b]);
            }
            if (cost < bestCost) {
                bestCost = cost;
                best = [rest[a]].concat(near);
            }
        }
        best.sort(function (p, q) { return p - q; });
        turns.push(best);
        rest = rest.filter(function (o) { return best.indexOf(o) === -1; });
    }
    turns.sort(function (p, q) { return p[0] - q[0]; });
    return turns.map(function (t) {
        return t.map(function (i) { return cards[i]; });
    });
}
