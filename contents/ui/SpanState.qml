/*
    Shared state for every screen's Multi-monitor Slideshow wallpaper instance.

    Plasma's wallpaper views for a single corona all run in one QML
    engine, so a QML singleton is visible to every screen at once. That
    means we don't need clock-derived math or polling to keep screens in
    sync: the one Timer here advances tickCount, and every screen
    instance reacts to that change immediately via ordinary property
    bindings, with zero IPC.
*/
pragma Singleton
import QtQuick
import QtCore
import Qt.labs.folderlistmodel
import "colors.js" as Colors
import "desk.js" as Desk
import "images.js" as Images

QtObject {
    id: root

    // The seed of every shuffle. A new one for each slideshow, not a fixed
    // constant, which made every start replay the same order from the same
    // first image. A slideshow that goes on after a restart keeps its own
    // (see _resume()).
    property int baseSeed: Date.now() % 2147483647

    property var spanImages: []
    property var singleImages: []
    // 0: no automatic changes, only Next.
    property int slideInterval: 900

    // Advances by one every "slideInterval" seconds (see the Timer
    // below), and on Next. Every screen picks its picture from it, so
    // they all change at the same moment.
    property int tickCount: 0

    property bool isSpanTurn: false
    property string currentSpanImage: ""

    // SlideshowOrder: 0 = random, 1 = A to Z, 2 = Z to A, 3 = date
    // modified (newest first), 4 = date modified (oldest first).
    property int order: 0

    // The individual images of this turn, by connector name: worked out
    // when the turn begins, so they stay when monitors come, go or move.
    //
    // Random order: every individual turn deals the screens the next
    // cards of one shuffled deck of the individual images, one card per
    // position (mirrored screens share theirs), in the order of the
    // screens' connector names. So each image is shown once per deck, on
    // one of the screens, and no two screens can land on the same image.
    // The deck is reshuffled when it runs out; see _deal().
    //
    // Sorted orders: every screen, left to right, takes the next image in
    // line, so one turn uses up one image per screen; see _lineUp().
    property var turnSingles: ({})
    // Next Individual on one monitor (see nextOn()): the image a monitor shows instead
    // of its own for the rest of this turn, by connector name, in every
    // order. Cleared when the turn changes.
    property var screenNext: ({})
    property int _screenNextTick: -1
    // The tick whose turn is on show; -1 while nothing is.
    property int _pickedTick: -1
    // The spanned image of that turn, "" for an individual one: Previous
    // shows something else, and the sequence still goes on from here.
    property string _turnSpan: ""
    property var _stream: []         // the cards not dealt yet, in order
    property var _recent: []         // the last cards dealt, newest last
    // The tick whose cards were dealt: pickCurrent() runs again for the
    // same tick after its rescan, and mustn't deal again.
    property int _dealtTick: -1
    property int _deckLap: 0
    property string _deckImages: ""  // singleImages the deck is made of, in name order

    // Similar colors (Random order, more than one screen): the cards are
    // dealt in chunks of a few turns, and each chunk is grouped by color
    // before it is dealt, so the images of a turn look alike. The colors
    // of the next chunk are read while this one is dealt (see main.qml,
    // colorReader), and forgotten when it has been grouped.
    property bool matchColors: false
    property int matchStrength: 3    // 1 to 5, see _turnsPerChunk()
    property var colorsWanted: []
    property var _colors: ({})       // url -> [dominant, average] as [r, g, b], or null
    // The colors of the cards of the chunk being dealt, kept for Next
    // Individual on one monitor (nextOn()), which matches the new card to the others.
    property var _dealtColors: ({})
    property var _chunk: []          // the turns of this chunk still to deal
    property int _chunkScreens: 0    // the screens _chunk was grouped for
    // The screen that reads the colors: the first by connector name.
    readonly property string colorReaderName: {
        var names = Object.keys(_shownOn);
        if (names.length === 0) {
            for (var i = 0; i < screens.length; i++) {
                names.push(screens[i].name);
            }
        }
        names.sort();
        return names.length > 0 ? names[0] : "";
    }

    property var _shuffledIndices: []
    property int _shuffledLap: -1

    // Sorted orders only: one lap of turns, each { span: url } or
    // { single: index into singleImages }, built for _turnsScreens screens.
    property var _turns: []
    property int _turnsScreens: -1
    // Where in the lap the slideshow is: the turn of a tick is
    // _turns[tick + _turnOffset], and an individual one starts _lineShift
    // images past its `single`. Both are 0 until the images or the
    // monitors change; see _anchorTurns().
    property int _turnOffset: 0
    property int _lineShift: 0
    // The `single` of the individual turn that was picked last.
    property int _turnFirst: 0
    property int _lineEnd: -1        // index in singleImages of the last one shown in line
    property var _sortKeys: ({})     // url -> { name: lowercase file name, time: ms, url }

    // The screens that run the wallpaper: Plasma keeps a wallpaper type
    // for each monitor, and a spanned image stretches over the monitors
    // that show it, not over all of them. Every screen's wallpaper adds
    // its connector name here (see main.qml); _shownOn counts them, as a
    // screen's old wallpaper can outlive the new one for a moment. All
    // screens until one has.
    property var _shownOn: ({})
    property bool _unused: false     // the last wallpaper has gone, this object hasn't
    function shownOn(name, shown) {
        if (!name) {
            return;
        }
        var counts = Object.assign({}, _shownOn);
        counts[name] = (counts[name] || 0) + (shown ? 1 : -1);
        if (counts[name] <= 0) {
            delete counts[name];
        }
        _shownOn = counts;
        _unused = Object.keys(counts).length === 0;
        // Not when one leaves and others stay. When the last one does, the
        // desktop got another wallpaper type, or Plasma quits: then this
        // never runs.
        if (shown || _unused) {
            Qt.callLater(_save);
        }
    }
    function timesShownOn(name) {
        return _shownOn[name] || 0;
    }
    readonly property var screens: {
        var all = Qt.application.screens;
        var list = [];
        for (var i = 0; i < all.length; i++) {
            if (_shownOn[all[i].name]) {
                list.push(all[i]);
            }
        }
        return list.length > 0 ? list : all;
    }

    // Screens at distinct positions; mirrored screens show the same image.
    readonly property int screenCount: Math.max(1, Desk.screenCount(screens))

    // -- deterministic seeded PRNG (mulberry32) --
    function mulberry32(seed) {
        return function () {
            seed |= 0;
            seed = (seed + 0x6D2B79F5) | 0;
            var t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
            t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
            return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
        };
    }

    function shuffledOrder(list, seed) {
        var arr = list.slice();
        var rand = mulberry32(seed);
        for (var i = arr.length - 1; i > 0; i--) {
            var j = Math.floor(rand() * (i + 1));
            var tmp = arr[i];
            arr[i] = arr[j];
            arr[j] = tmp;
        }
        return arr;
    }

    function rangeArray(n) {
        var a = [];
        for (var i = 0; i < n; i++) {
            a.push(i);
        }
        return a;
    }

    // Sort comparator for the sorted orders (see images.js).
    function compareImages(a, b) {
        return Images.compare(order, _sortKeys[a] || { name: a, time: 0, url: a },
                              _sortKeys[b] || { name: b, time: 0, url: b });
    }

    // When the file was last modified, in ms; 0 if it isn't in the lists.
    function modifiedTime(url) {
        var key = _sortKeys[url];
        return key !== undefined ? key.time : 0;
    }

    // Merges both sorted lists into one lap. A span image is one turn; a
    // single-image turn takes the next screenCount single images, one per
    // screen, so no screen repeats the picture its neighbour just had.
    function buildTurns() {
        var n = screenCount;
        var turns = [];
        var i = 0, j = 0;
        while (i < spanImages.length || j < singleImages.length) {
            if (j >= singleImages.length
                    || (i < spanImages.length && compareImages(spanImages[i], singleImages[j]) <= 0)) {
                turns.push({ span: spanImages[i] });
                i++;
            } else {
                turns.push({ single: j });
                j += n;
            }
        }
        return turns;
    }

    // The lap of turns for the screens there are now.
    function _sortedTurns() {
        if (_turnsScreens !== screenCount) {
            _turns = buildTurns();
            _turnsScreens = screenCount;
            _anchorTurns();
        }
        return _turns;
    }
    function _turnAt(tick) {
        var turns = _sortedTurns();
        return turns[(tick + _turnOffset) % turns.length];
    }

    // Fits a new lap of turns to what is on show, so the slideshow goes on
    // from there: other images or screens move every turn after them. The
    // turn on show keeps its place, and the individual images go on after
    // the last one shown (_lineEnd). If its spanned image is gone, this
    // tick gets the turn before that place, or -1 before the first one:
    // the next turn is then the one that follows it.
    function _anchorTurns() {
        // Another order, other folders, or no images until now: from the start.
        var at = 0;
        var anew = _pickedTick === -1 || (_turnSpan === "" && _lineEnd === -1);
        if (!anew) {
            at = -1;
            for (var i = 0; i < _turns.length; i++) {
                var turn = _turns[i];
                // An individual turn's place is that of its first image:
                // spanned images before it have had their turn.
                if (_turnSpan !== "" ? turn.span !== undefined ? compareImages(turn.span, _turnSpan) <= 0
                                                               : compareImages(singleImages[turn.single], _turnSpan) < 0
                                     : turn.span !== undefined ? compareImages(turn.span, singleImages[_turnFirst]) <= 0
                                                               : turn.single <= _turnFirst) {
                    at = i;
                }
            }
        }
        var tick = _pickedTick === -1 ? tickCount : _pickedTick;
        _turnOffset = ((at - tick) % _turns.length + _turns.length) % _turns.length;
        _alignLine();
    }

    // The next individual turn starts after the last image shown in line.
    function _alignLine() {
        var n = singleImages.length;
        _lineShift = 0;
        if (_lineEnd === -1 || n === 0) {
            return;
        }
        var at = _pickedTick + _turnOffset;
        do {
            at++;
        } while (_turns[at % _turns.length].single === undefined);
        _lineShift = ((_lineEnd + 1 - _turns[at % _turns.length].single) % n + n) % n;
    }

    // The images of an individual turn that starts with singleImages[first]:
    // the next ones in line, left to right on the desk, one per position in
    // `groups` (_dealGroups()).
    function _lineUp(groups, first) {
        var at = {};
        for (var i = 0; i < screens.length; i++) {
            at[screens[i].name] = screens[i];
        }
        var byDesk = groups.slice().sort(function (a, b) {
            return at[a[0]].virtualX - at[b[0]].virtualX || at[a[0]].virtualY - at[b[0]].virtualY;
        });
        return groups.map(function (g) { return singleImages[(first + byDesk.indexOf(g)) % singleImages.length]; });
    }

    // Random order: the spanned image of the current turn, "" for an
    // individual one. If that image was deleted, what Previous shows takes
    // its place.
    function _ownSpan() {
        return _turnSpan === "" || spanImages.indexOf(_turnSpan) !== -1 ? _turnSpan : currentSpanImage;
    }

    // Random order: the same for a lap of other images. The turn on show
    // takes the slot of this tick, so its image doesn't come again in the
    // lap, nor right after itself.
    function _anchorLap() {
        var total = spanImages.length + singleImages.length;
        var lap = Math.floor(tickCount / total);
        var slots = (lap === _shuffledLap ? _shuffledIndices : _lapOrder(lap)).slice();
        var slot = tickCount % total;
        var span = spanImages.indexOf(_ownSpan());
        for (var i = 0; i < total; i++) {
            var other = (slot + i) % total;
            var idx = slots[other];
            if (span !== -1 ? idx === span : idx >= spanImages.length) {
                slots[other] = slots[slot];
                slots[slot] = idx;
                break;
            }
        }
        // Nor does what Previous shows instead come right after.
        var next = slot + 1;
        if (total > 2 && next < total && slots[next] === spanImages.indexOf(currentSpanImage)) {
            var swap = next + 1 < total ? next + 1 : slot - 1;
            slots[next] = slots[swap];
            slots[swap] = spanImages.indexOf(currentSpanImage);
        }
        _shuffledIndices = slots;
        _shuffledLap = lap;
    }

    // Random order: the shuffle of a lap, as pickCurrent() makes it when
    // the slideshow gets there from the lap it is in now.
    function _lapOrder(lap) {
        var shuffled = shuffledOrder(rangeArray(spanImages.length + singleImages.length), baseSeed + lap);
        // Avoid the first slot of a new lap repeating the last slot
        // of the previous lap.
        if (lap > 0 && _shuffledIndices.length > 0) {
            var prevLast = _shuffledIndices[_shuffledIndices.length - 1];
            if (shuffled[0] === prevLast && shuffled.length > 1) {
                var t = shuffled[0];
                shuffled[0] = shuffled[1];
                shuffled[1] = t;
            }
        }
        return shuffled;
    }

    // The spanned image of the turn at `tick`, or "" for an individual
    // turn, without picking or dealing it. `laps` keeps the shuffles
    // worked out for one search.
    function _spanAt(tick, laps) {
        var total = spanImages.length + singleImages.length;
        if (order !== 0) {
            var turn = _turnAt(tick);
            return turn.span !== undefined ? turn.span : "";
        }
        var lap = Math.floor(tick / total);
        if (laps[lap] === undefined) {
            laps[lap] = lap === _shuffledLap ? _shuffledIndices : _lapOrder(lap);
        }
        var idx = laps[lap][tick % total];
        return idx < spanImages.length ? spanImages[idx] : "";
    }
    function _isSpanAt(tick, laps) {
        return _spanAt(tick, laps) !== "";
    }

    // The image is set before isSpanTurn: a screen's picture follows both,
    // and the other way round it would first load an empty spanned one.
    //
    // Next Individual's picks on one monitor (screenNext) are dropped last: dropped
    // first, those monitors would start loading the old turn's cards
    // before the new ones are dealt, and the deal couldn't keep them out.
    //
    // next.sh color's picks (_forced) in the sorted orders go into
    // screenNext first, so no monitor starts on the turn's own images.
    function pickCurrent() {
        if (_forced.length > 0 && order !== 0) {
            _screenNextTick = tickCount;
            screenNext = _byName(_dealGroups(), _forced);
        }
        _pickTurn();
        _turnSpan = currentSpanImage;
        _pickedTick = spanImages.length + singleImages.length > 0 ? tickCount : -1;
        if (tickCount !== _screenNextTick && Object.keys(screenNext).length > 0) {
            screenNext = {};
        }
        Qt.callLater(_save);
    }
    function _pickTurn() {
        var total = spanImages.length + singleImages.length;
        if (total === 0) {
            isSpanTurn = false;
            currentSpanImage = "";
            return;
        }
        if (order !== 0) {
            var turn = _turnAt(tickCount);
            if (turn.span !== undefined) {
                currentSpanImage = turn.span;
                isSpanTurn = true;
            } else {
                var groups = _dealGroups();
                turnSingles = _byName(groups, _lineUp(groups, turn.single + _lineShift));
                _turnFirst = turn.single;
                _lineEnd = (turn.single + _lineShift + screenCount - 1) % singleImages.length;
                isSpanTurn = false;
                currentSpanImage = "";
            }
            return;
        }
        var lap = Math.floor(tickCount / total);
        if (lap !== _shuffledLap) {
            _shuffledIndices = _lapOrder(lap);
            _shuffledLap = lap;
        }
        var idx = _shuffledIndices[tickCount % total];
        if (idx < spanImages.length) {
            currentSpanImage = spanImages[idx];
            isSpanTurn = true;
        } else {
            if (tickCount !== _dealtTick) {
                _dealtTick = tickCount;
                _deal();
            }
            isSpanTurn = false;
            currentSpanImage = "";
        }
    }

    // -- the deck of individual images (Random order) --

    // The screens a turn deals to: one entry per position, each the
    // sorted connector names at it, ordered by their first name. Names,
    // not positions, decide the order (see "Screen identity" in
    // AGENTS.md): positions change during every display reconfiguration.
    function _dealGroups() {
        var byPos = {};
        var groups = [];
        for (var i = 0; i < screens.length; i++) {
            var s = screens[i];
            if (!s.name) {
                continue;
            }
            var key = s.virtualX + "," + s.virtualY;
            if (byPos[key] === undefined) {
                byPos[key] = [];
                groups.push(byPos[key]);
            }
            if (byPos[key].indexOf(s.name) === -1) {
                byPos[key].push(s.name);
            }
        }
        for (var g = 0; g < groups.length; g++) {
            groups[g].sort();
        }
        groups.sort(function (a, b) { return a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0; });
        return groups;
    }

    // One image per entry of `groups`, by connector name.
    function _byName(groups, urls) {
        var map = {};
        for (var g = 0; g < groups.length; g++) {
            for (var n = 0; n < groups[g].length; n++) {
                map[groups[g][n]] = urls[g];
            }
        }
        return map;
    }

    // How many cards around the end of a deck must differ from the start
    // of the next one: an image isn't shown twice in one turn or in two
    // turns in a row (while there are enough images).
    function _deckWindow() {
        var n = Math.max(1, _dealGroups().length);
        var turns = _turnsPerChunk() >= 2 ? 2 * _turnsPerChunk() : 2;
        return Math.min(turns * n, Math.floor(singleImages.length / 2));
    }

    // How many turns a chunk of Similar colors has (turnsPerChunk() in
    // colors.js); under 2 the cards are dealt the plain way.
    function _turnsPerChunk() {
        return matchColors ? Colors.turnsPerChunk(matchStrength, _dealGroups().length, singleImages.length) : 0;
    }

    // Adds a freshly shuffled deck to the stream once fewer than
    // `need` cards are left. The new deck's first cards that are among
    // the last ones before it swap places with later cards.
    function _refill(need) {
        var stream = _stream.slice();
        while (stream.length < need && singleImages.length > 0) {
            var deck = shuffledOrder(singleImages, baseSeed + 700000 + Math.imul(_deckLap, 0x9e3779b1));
            _deckLap++;
            var w = _deckWindow();
            var before = _recent.concat(stream).slice(-w);
            for (var i = 0; i < w; i++) {
                if (before.indexOf(deck[i]) === -1) {
                    continue;
                }
                for (var j = w; j < deck.length; j++) {
                    if (before.indexOf(deck[j]) === -1) {
                        var t = deck[i];
                        deck[i] = deck[j];
                        deck[j] = t;
                        break;
                    }
                }
            }
            stream = stream.concat(deck);
        }
        _stream = stream;
    }

    // Takes the next card that isn't in `taken` and, if one is left,
    // wasn't in the last turn either.
    function _take(taken, last) {
        var stream = _stream.slice();
        var pick = -1;
        for (var i = 0; i < stream.length && pick === -1; i++) {
            if (taken.indexOf(stream[i]) === -1 && last.indexOf(stream[i]) === -1) {
                pick = i;
            }
        }
        for (var j = 0; j < stream.length && pick === -1; j++) {
            if (taken.indexOf(stream[j]) === -1) {
                pick = j;
            }
        }
        if (pick === -1) {
            pick = 0;
        }
        var card = stream.splice(pick, 1)[0];
        _stream = stream;
        _recent = _recent.concat([card]).slice(-64);
        return card;
    }

    // An individual image that isn't in `shown`, while there is one: the
    // next card of the deck (Random), or the next in line.
    function _spareSingle(shown) {
        var notShown = function (url) { return shown.indexOf(url) === -1; };
        if (order !== 0) {
            var next = "";
            for (var i = 0; i < singleImages.length && (next === "" || !notShown(next)); i++) {
                _lineEnd = (_lineEnd + 1) % singleImages.length;
                next = singleImages[_lineEnd];
            }
            if (_turnsScreens !== -1) {
                _alignLine(); // else a new lap of turns is about to be
            }
            return next;
        }
        // Until the stream holds a card that isn't shown; a whole deck
        // holds every image.
        var need = 1 + _deckWindow();
        _refill(need);
        while (!_stream.some(notShown) && singleImages.some(notShown)) {
            need = _stream.length + singleImages.length;
            _refill(need);
        }
        return _take(shown, []);
    }

    // Deals this turn's cards: one per position, in name order.
    function _deal() {
        var groups = _dealGroups();
        var last = [];
        for (var name in turnSingles) {
            last.push(turnSingles[name]);
        }
        for (var other in screenNext) {
            last.push(screenNext[other]);
        }
        var cards = _forced.length === groups.length ? _forced.slice() : _dealChunk(groups.length);
        if (cards === null) {
            cards = [];
            _refill(groups.length + 2 * _deckWindow());
            for (var g = 0; g < groups.length; g++) {
                cards.push(_take(cards, last));
            }
        }
        turnSingles = _byName(groups, cards);
    }

    // Similar colors: the next turn of the chunk, grouping a new chunk
    // when this one is used up; null to deal the plain way. A chunk whose
    // colors weren't asked for yet (the first turn after a start, or after
    // the screens changed) is dealt the plain way for one turn, and its
    // colors are asked for meanwhile.
    function _dealChunk(screensNow) {
        var turns = _turnsPerChunk();
        if (turns < 2 || screensNow !== _chunkScreens) {
            var back = [];
            for (var i = 0; i < _chunk.length; i++) {
                back = back.concat(_chunk[i]);
            }
            if (back.length > 0) {
                _stream = back.concat(_stream);
            }
            _chunk = [];
            _chunkScreens = screensNow;
            if (turns < 2) {
                if (colorsWanted.length > 0) {
                    colorsWanted = [];
                    _colors = {};
                    _dealtColors = {};
                }
                return null;
            }
        }
        var size = turns * screensNow;
        if (_chunk.length === 0) {
            _refill(2 * size + _deckWindow());
            var next = _stream.slice(0, size);
            var asked = 0;
            for (var a = 0; a < next.length; a++) {
                if (colorsWanted.indexOf(next[a]) !== -1) {
                    asked++;
                }
            }
            if (asked * 2 < size) {
                _askColors(_stream.slice(screensNow, screensNow + size));
                return null;
            }
            _stream = _stream.slice(size);
            _chunk = Colors.groupByColor(next, screensNow, _colors);
            var kept = {};
            for (var k = 0; k < next.length; k++) {
                kept[next[k]] = _colors[next[k]] || null;
            }
            _dealtColors = kept;
            _askColors(_stream.slice(0, size));
        }
        var cards = _chunk[0];
        _chunk = _chunk.slice(1);
        _recent = _recent.concat(cards).slice(-64);
        return cards;
    }

    function _askColors(urls) {
        _colors = {};
        colorsWanted = urls;
    }

    // The first wanted image whose colors haven't come yet, or "": the
    // ones for next.sh color first, someone is waiting for those.
    function nextColorWanted() {
        for (var s = 0; s < searchWanted.length; s++) {
            if (!_searchColors.hasOwnProperty(searchWanted[s])) {
                return searchWanted[s];
            }
        }
        for (var i = 0; i < colorsWanted.length; i++) {
            if (!_colors.hasOwnProperty(colorsWanted[i])) {
                return colorsWanted[i];
            }
        }
        return "";
    }

    // colors: [dominant, average], each [r, g, b] from 0 to 1, or null.
    function setColors(url, colors) {
        if (colorsWanted.indexOf(url) !== -1) {
            var map = Object.assign({}, _colors);
            map[url] = colors;
            _colors = map;
        }
        if (searchWanted.indexOf(url) !== -1) {
            var found = Object.assign({}, _searchColors);
            found[url] = colors;
            _searchColors = found;
            _searchDone();
        }
    }

    // Whether an image's colors are still wanted.
    function wantsColors(url) {
        return colorsWanted.indexOf(url) !== -1 || searchWanted.indexOf(url) !== -1;
    }

    // A screen that joins in the middle of an individual turn gets an image
    // of its own, or its mirror's. The others keep theirs: images picked by
    // position changed with every step of a display reconfiguration.
    onScreensChanged: {
        if (_pickedTick === -1 || isSpanTurn || singleImages.length === 0) {
            return;
        }
        var groups = _dealGroups();
        var map = Object.assign({}, turnSingles);
        var next = Object.assign({}, screenNext);
        // What a monitor that was off had may have left the slideshow since:
        // _keepTurn() replaces images only on the monitors that are on.
        [map, next].forEach(function (images) {
            Object.keys(images).forEach(function (name) {
                if (singleImages.indexOf(images[name]) === -1) {
                    delete images[name];
                }
            });
        });
        var on = function (name) { return next[name] !== undefined ? next[name] : map[name]; };
        // With the images of monitors that are off, which may come back. If
        // there aren't enough images for that, those lose theirs.
        var taken = _urls(map).concat(_urls(next));
        var isFree = function (u) { return taken.indexOf(u) === -1; };
        for (var g = 0; g < groups.length; g++) {
            var url = groups[g].map(on).filter(function (u) { return u !== undefined; })[0];
            if (url === undefined) {
                if (!singleImages.some(isFree)) {
                    var here = [].concat.apply([], groups);
                    taken = here.map(on);
                    [map, next].forEach(function (images) {
                        Object.keys(images).forEach(function (name) {
                            if (here.indexOf(name) === -1) {
                                delete images[name];
                            }
                        });
                    });
                }
                url = _spareSingle(taken);
                taken.push(url);
            }
            for (var n = 0; n < groups[g].length; n++) {
                if (on(groups[g][n]) !== url) {
                    (next[groups[g][n]] !== undefined ? next : map)[groups[g][n]] = url;
                }
            }
        }
        if (JSON.stringify(map) !== JSON.stringify(turnSingles)) {
            turnSingles = map;
        }
        if (JSON.stringify(next) !== JSON.stringify(screenNext)) {
            screenNext = next;
        }
        Qt.callLater(_save);
    }

    // -- the journal --
    // What a black or stuck desktop needs to be explained from
    // `journalctl --user -u plasma-plasmashell.service`. Every screen runs
    // the same code, so the lines that would repeat are kept here and
    // written once, when what they say changes.
    readonly property string logPrefix: "Multi-monitor Slideshow: "
    property string _loggedCounts: ""
    property string _loggedDesk: ""
    property var _missingFolders: ({})

    function logCounts(folders) {
        var text = spanImages.length + " spanned and " + singleImages.length + " individual images in "
                 + folders + (folders === 1 ? " folder" : " folders");
        if (text !== _loggedCounts) {
            _loggedCounts = text;
            console.info(logPrefix + text);
        }
    }

    // A folder that can't be listed (see the Instantiator in main.qml).
    function logFolder(folder, missing) {
        if (missing && _missingFolders[folder] !== true) {
            _missingFolders[folder] = true;
            console.warn(logPrefix + "folder not found, skipped: " + folder);
        } else if (!missing && _missingFolders[folder] === true) {
            _missingFolders[folder] = false;
            console.info(logPrefix + "folder is back: " + folder);
        }
    }

    // The desk the spanned images are laid out on (see desk.js).
    function logDesk(desk) {
        var parts = [];
        for (var i = 0; i < desk.list.length; i++) {
            var d = desk.list[i];
            parts.push(d.names.join("=") + " " + d.w + "x" + d.h + " at " + d.x + "," + d.y
                       + " -> on the desk at " + Math.round(d.dx) + "," + Math.round(d.dy)
                       + ", scale " + d.f.toFixed(4) + (d === desk.ref ? ", reference" : ""));
        }
        var text = parts.join("; ") + (desk.usePhys ? "" : " (in pixels, not physical sizes)");
        if (text !== _loggedDesk) {
            _loggedDesk = text;
            console.info(logPrefix + "monitors: " + text);
        }
    }

    // The newest settings seen from any screen, so every screen can run with
    // the same settings. Plasma stores wallpaper settings per screen, and
    // the settings dialog only edits the screen it was opened on. The
    // dialog stamps every edit with ConfigStamp (ms since the epoch); each
    // screen offers its settings here, and any screen holding older ones
    // copies these into its own config (see main.qml's syncConfig()).
    property real configStamp: 0
    property var sharedConfig: null

    function offerConfig(stamp, values) {
        if (sharedConfig === null || stamp > configStamp) {
            sharedConfig = values;
            configStamp = stamp;
            Qt.callLater(_save);
        }
    }

    // Counts the changes that need a scan of the folders: every tick, and
    // every Previous and Next on one monitor, whose images may be gone.
    readonly property int scanRound: tickCount + _changesWithinTurn
    property int _changesWithinTurn: 0

    // Config signature of the scan that has been claimed (see claimScan),
    // when it was claimed, and the signature whose scan actually finished.
    property string scanClaim: ""
    property real scanClaimTime: 0
    property string scanCompleted: ""

    // How long a claim is honoured without having produced results.
    // Sibling instances all start within the same event-loop turn, so this
    // only has to outlast one actual folder walk.
    readonly property int scanClaimGrace: 30000

    // Every screen's wallpaper instance would otherwise run the same folder
    // scan over the same configured folders and write the result here,
    // where the last write wins - N screens paying N times the directory
    // I/O to produce one shared list. Instead the first instance to reach a
    // given signature (the config plus scanRound, see main.qml's rescan())
    // claims the scan and is the only one that walks the folders; the
    // others skip it and pick the results up through ordinary bindings on
    // this singleton. A new tick or an edited config re-arms the claim, so
    // each triggers exactly one rescan.
    //
    // A claim is only useful while its owner is alive to finish it, and
    // Plasma destroys and rebuilds wallpaper items when displays are added
    // or removed - so the claiming instance can vanish mid-walk, taking its
    // FolderListModel with it. The claim outlives the item that took it, so
    // without a liveness rule nothing would ever rescan and every screen
    // would render nothing until a config edit or a shell restart. Hence
    // the grace window: a claim that hasn't reached configure() within it
    // is presumed dead and the next caller takes it over. Stealing from a
    // scan that was merely slow costs one redundant scan and nothing else -
    // each instance walks into its own FolderListModel and its own result
    // array, and both publish the same list - which is exactly the
    // behaviour this claim replaced.
    function claimScan(signature) {
        if (scanClaim === signature
                && (scanCompleted === signature
                    || Date.now() - scanClaimTime < scanClaimGrace)) {
            return false;
        }
        if (scanClaim === signature) {
            console.info(logPrefix + "a folder scan didn't finish in " + scanClaimGrace / 1000 + " s, scanning again");
        }
        scanClaim = signature;
        scanClaimTime = Date.now();
        return true;
    }

    // Called by a screen instance that claimed and ran a scan. The lists
    // arrive unsorted; sortKeys maps each URL to its file name and
    // modification time, for the sorted orders.
    //
    // `claim` is the signature the scan was claimed with. If the current
    // claim is for other settings, the scan is dropped: it was started by
    // a screen whose settings were older (at startup, before the screens
    // have shared theirs), and its lists would replace the newer scan's,
    // or be taken for it. A scan of the same settings claimed at an
    // earlier tick is as good as the current one, and is used: a scan
    // slower than the interval would otherwise never be.
    function _claimSettings(claim) {
        return claim.slice(0, claim.lastIndexOf("|"));
    }
    // The turn on show stays while its images are in the new lists: the
    // scan follows the change of images, and picking the turn again from
    // the new lists changed them a second time. An individual image that
    // was deleted is replaced on its monitor alone.
    function configure(claim, spanList, singleList, interval, sortOrder, sortKeys) {
        if (following || _claimSettings(claim) !== _claimSettings(scanClaim)) {
            return;
        }
        picking = true;
        // Values the settings page can't produce (a config file edited by
        // hand): an unknown order is Random, as the page shows it, and an
        // interval that isn't 0 or a positive number is the default. 0
        // switches the timer off.
        var newOrder = sortOrder >= 1 && sortOrder <= 4 ? Math.floor(sortOrder) : 0;
        var before = _onShow();
        var wentBack = _backTick === tickCount && newOrder === order;
        if (newOrder !== order) {
            _dealtTick = -1;
            _pickedTick = -1;
            _turnsScreens = -1;
            _lineEnd = -1;
            screenNext = {};
        }
        order = newOrder;
        if (_turnSpan !== "" && sortKeys[_turnSpan] === undefined && _sortKeys[_turnSpan] !== undefined) {
            sortKeys[_turnSpan] = _sortKeys[_turnSpan]; // it's gone, but its place in the lap isn't
        }
        _sortKeys = sortKeys;
        spanList.sort();
        singleList.sort();
        var has = {};
        for (var i = 0; i < singleList.length; i++) {
            has[singleList[i]] = true;
        }
        var isThere = function (url) { return has[url] === true; };
        // What Previous shows goes further back when all of it is gone.
        var keep = _pickedTick === tickCount
            && (isSpanTurn ? spanList.indexOf(currentSpanImage) !== -1
                : (wentBack ? _urls(before.singles) : singleImages).some(isThere));
        // Other individual images, not just another order of them: a new
        // deck, dealt at once.
        var deckImages = singleList.join("\n");
        if (deckImages !== _deckImages) {
            _deckImages = deckImages;
            _stream = [];
            _chunk = [];
            if (!keep) {
                _dealtTick = -1;
                screenNext = {};
            }
            colorsWanted = [];
            _colors = {};
            _dealtColors = {};
            searchWanted = [];
            _searchSpans = [];
            _searchColors = {};
        }
        if (order !== 0) {
            spanList.sort(compareImages);
            singleList.sort(compareImages);
        }
        var changed = spanList.join("\n") !== spanImages.join("\n") || singleList.join("\n") !== singleImages.join("\n");
        if (changed && keep && !isSpanTurn) {
            // Held here, the images on show don't follow the lists below.
            _screenNextTick = tickCount;
            screenNext = _shownMap();
        }
        // A shuffle is a permutation of the old total, and which of its
        // slots are spanned turns goes by the old split; reshuffle for new ones.
        if (spanList.length + singleList.length !== _shuffledIndices.length
                || spanList.length !== spanImages.length) {
            _shuffledIndices = [];
            _shuffledLap = -1;
        }
        if (changed && order !== 0) {
            // The last image shown in line that is still there, and the
            // turn's first one or the one before it.
            var end = -1;
            for (var j = 0; _lineEnd !== -1 && j < singleImages.length && end === -1; j++) {
                var shownUrl = singleImages[(_lineEnd - j + singleImages.length) % singleImages.length];
                end = isThere(shownUrl) ? singleList.indexOf(shownUrl) : -1;
            }
            _lineEnd = end;
            var first = Math.min(_turnFirst, singleImages.length - 1);
            while (first >= 0 && !isThere(singleImages[first])) {
                first--;
            }
            _turnFirst = first >= 0 ? singleList.indexOf(singleImages[first]) : 0;
            if (!spanImages.some(function (url) { return spanList.indexOf(url) !== -1 || isThere(url); })
                    && !singleImages.some(function (url) { return isThere(url) || spanList.indexOf(url) !== -1; })) {
                _pickedTick = -1; // other folders
            }
        }
        var wasEmpty = spanImages.length + singleImages.length === 0;
        spanImages = spanList;
        singleImages = singleList;
        if (changed) {
            _listsHash = "";
            _turnsScreens = -1;
            _history = _history.filter(_isThere);
            if (keep) {
                _keepTurn(isThere);
            }
        }
        var newInterval = interval === 0 ? 0 : interval >= 1 ? Math.min(Math.floor(interval), 86400) : 900;
        if (newInterval !== slideInterval || wasEmpty) {
            // The timer starts over by itself, with a whole interval.
            slideInterval = newInterval;
            _timeLeft = 0;
            _shownAt = Date.now();
        }
        var resumed = _resume();
        if (resumed) {
            // The tick is another one now, and this was its scan.
            scanClaim = _claimSettings(scanClaim) + "|" + scanRound;
        }
        scanCompleted = scanClaim;
        if (keep || resumed) {
            // Nothing else to show.
        } else if (wentBack && _goBack()) {
            // What Previous showed is gone: further back.
            if (changed) {
                _anchor();
            }
        } else {
            if (order !== 0 && _pickedTick !== -1 && _turnSpan !== "" && spanImages.indexOf(_turnSpan) === -1) {
                // On to the turn after the image that is gone.
                _sortedTurns();
                _turnOffset = _turnOffset + 1;
            }
            pickCurrent();
            if (before !== null && _isThere(before)) {
                _remember(before);
            }
        }
        if (!keep && !resumed && !wasEmpty) {
            // Other images than before: a whole interval for them.
            _restartTimer();
        }
        picking = false;
        configured();
        Qt.callLater(_save);
    }
    // While configure() works out what to show from new lists: the screens
    // wait for configured(), or they would load what is only passed through.
    property bool picking: false

    // The turn on show goes on with other lists of images.
    function _keepTurn(isThere) {
        if (!isSpanTurn) {
            var groups = _dealGroups();
            var shown = _shownSingles(groups);
            var map = Object.assign({}, screenNext);
            for (var g = 0; g < groups.length; g++) {
                if (!isThere(shown[g])) {
                    shown[g] = _spareSingle(shown);
                    for (var n = 0; n < groups[g].length; n++) {
                        map[groups[g][n]] = shown[g];
                    }
                }
            }
            screenNext = map;
        }
        _anchor();
    }
    function _anchor() {
        if (order === 0) {
            _anchorLap();
        } else {
            _sortedTurns();
        }
    }
    // A scan's lists are in and the turn is picked from them.
    signal configured()

    // -- Previous --
    // What was on show before each change, the oldest first: { span: url },
    // or { singles: { connector name: url } }. The sequence itself can't be
    // walked backwards: cards are dealt once, and turns are skipped.
    // Previous leaves the sequence where it is, so Next after it goes on to
    // a new turn. A Next on one monitor is a change like any other: going
    // back over it changes that monitor only.
    readonly property int historySize: 50
    property var _history: []
    property int _backTick: -1       // the tick at which Previous was last used
    readonly property bool canGoBack: {
        var now = JSON.stringify(_onShow());
        return _history.some(function (entry) { return JSON.stringify(entry) !== now; });
    }

    // What is on show, or null.
    function _onShow() {
        if (_pickedTick === -1) {
            return null;
        }
        return isSpanTurn ? { span: currentSpanImage } : { singles: _shownMap() };
    }
    // Whether an image of an entry of _history is still in the lists.
    function _isThere(entry) {
        return entry.singles === undefined ? spanImages.indexOf(entry.span) !== -1
            : _urls(entry.singles).some(function (url) { return singleImages.indexOf(url) !== -1; });
    }
    function _urls(map) {
        return Object.keys(map).map(function (name) { return map[name]; });
    }
    function _remember(entry) {
        var last = _history[_history.length - 1];
        if (entry !== null && JSON.stringify(entry) !== JSON.stringify(last)) {
            _history = _history.concat([entry]).slice(-historySize);
        }
    }

    // Shows the last of _history that differs from what is on show. False
    // if there is none.
    function _goBack() {
        var history = _history.slice();
        var now = JSON.stringify(_onShow());
        var shown = null;
        while (shown === null && history.length > 0) {
            var entry = history.pop();
            if (entry.span === undefined) {
                entry = _singlesNow(entry.singles);
            } else if (!_isThere(entry)) {
                entry = null;
            }
            if (entry !== null && JSON.stringify(entry) !== now) {
                shown = entry;
            }
        }
        _history = history;
        if (shown === null) {
            return false;
        }
        _backTick = tickCount;
        _show(shown);
        return true;
    }

    // Puts an entry of _history on show, in place of the turn's own images.
    // As in pickCurrent(), what a screen turns to is set before isSpanTurn
    // turns it there.
    function _show(shown) {
        if (shown.span !== undefined) {
            currentSpanImage = shown.span;
            isSpanTurn = true;
            screenNext = {};
        } else {
            _screenNextTick = tickCount;
            screenNext = shown.singles;
            turnSingles = shown.singles;
            isSpanTurn = false;
            currentSpanImage = "";
        }
    }

    // Individual images of an earlier turn on the monitors there are now,
    // or null if they're all gone. A monitor whose image was deleted, or
    // that wasn't there, takes the one of a monitor that has left, else
    // keeps its own, else gets another image.
    function _singlesNow(singles) {
        var there = function (url) { return url !== undefined && singleImages.indexOf(url) !== -1; };
        var groups = _dealGroups();
        var row = groups.map(function (group) {
            return group.map(function (name) { return singles[name]; }).filter(there)[0];
        });
        var left = _urls(singles).filter(function (url, i, all) {
            return there(url) && row.indexOf(url) === -1 && all.indexOf(url) === i;
        });
        if (groups.length === 0 || (left.length === 0 && !row.some(there))) {
            return null;
        }
        var now = isSpanTurn || _pickedTick === -1 ? [] : _shownSingles(groups);
        var map = {};
        for (var g = 0; g < groups.length; g++) {
            if (row[g] === undefined && left.length > 0) {
                row[g] = left.shift();
            } else if (row[g] === undefined) {
                row[g] = there(now[g]) && row.indexOf(now[g]) === -1 ? now[g] : _spareSingle(row);
            }
            for (var n = 0; n < groups[g].length; n++) {
                map[groups[g][n]] = row[g];
            }
        }
        return { singles: map };
    }

    // How many turns it is to the next one, or the next spanned (true) or
    // individual (false) one; 0 if there is none. One that would show what
    // Previous has just put up is skipped, while there is another, and so
    // is the spanned image on show when the next lap begins with it. Within
    // two laps: in Random order the next lap is reshuffled, so the next
    // spanned turn can be up to 2 * total - 1 turns away (the rest of this
    // lap, then all of the next one).
    function _turnsTo(span) {
        var total = spanImages.length + singleImages.length;
        var laps = {};
        var found = 0;
        for (var i = 1; i <= 2 * total; i++) {
            if (span !== undefined && _isSpanAt(tickCount + i, laps) !== span) {
                continue;
            }
            if (!_isOnShow(tickCount + i, laps)) {
                return i;
            }
            found = found || i;
        }
        return found;
    }
    // Whether the turn at `tick` would show what is on show. In Random
    // order an individual one has other images (_deal()), if there are more
    // than monitors.
    function _isOnShow(tick, laps) {
        var span = _spanAt(tick, laps);
        if (isSpanTurn || span !== "") {
            return isSpanTurn && span === currentSpanImage;
        }
        var groups = _dealGroups();
        if (order === 0) {
            return _backTick === tickCount && singleImages.length <= groups.length;
        }
        return _lineUp(groups, _turnAt(tick).single + _lineShift).join("\n") === _shownSingles(groups).join("\n");
    }

    function advance() {
        _remember(_onShow());
        // Without images it only counts, for another scan (_emptyRetry).
        tickCount = tickCount + (_turnsTo() || 1);
        pickCurrent();
    }

    // Like advance(), but goes on to the next spanned (or individual)
    // turn in the existing order, rather than picking an unrelated image
    // out of sequence. The turns in between are skipped without being
    // dealt or shown: stepping through them loaded every one of them on
    // every screen, and used up their cards in the deck.
    function advanceTo(span) {
        var turns = (span ? spanImages.length : singleImages.length) > 0 ? _turnsTo(span) : 0;
        if (turns > 0) {
            _remember(_onShow());
            tickCount = tickCount + turns;
            pickCurrent();
        }
    }

    // Next, Previous, Next Individual and Next Spanned, from the menu or
    // next.sh: `kind` is "next", "previous", "individual" or "spanned". The
    // next automatic
    // change then waits a whole interval, as in the built-in Slideshow,
    // instead of following the picture just chosen a moment later.
    function step(kind) {
        if (kind === "individual") {
            advanceTo(false);
        } else if (kind === "spanned") {
            advanceTo(true);
        } else if (kind === "previous") {
            if (!_goBack()) {
                return;
            }
            _changesWithinTurn = _changesWithinTurn + 1;
        } else {
            advance();
        }
        _restartTimer();
    }

    // The images on the monitors on an individual turn, Next on one
    // monitor included: one per position in `groups` (_dealGroups()).
    function _shownSingles(groups) {
        return groups.map(function (g) { return screenNext[g[0]] !== undefined ? screenNext[g[0]] : turnSingles[g[0]]; });
    }

    // The same by connector name.
    function _shownMap() {
        var groups = _dealGroups();
        return _byName(groups, _shownSingles(groups));
    }

    // Next Individual from one monitor's menu, or from next.sh with a
    // connector name:
    // on an individual turn only that monitor (and its mirrors) changes,
    // to the next card of the deck (Random) or the next image after the
    // ones in line for this turn (the sorted orders). The other monitors
    // keep theirs until the turn ends. A spanned turn is on every monitor,
    // so there, with one monitor, or with no image to spare, it goes on to
    // the next individual turn on all of them.
    function nextOn(name) {
        var groups = _dealGroups();
        var group = null;
        for (var g = 0; g < groups.length && group === null; g++) {
            if (groups[g].indexOf(name) !== -1) {
                group = groups[g];
            }
        }
        if (isSpanTurn || group === null || groups.length < 2 || singleImages.length <= groups.length) {
            step("individual");
            return;
        }
        _remember(_onShow());
        _screenNextTick = tickCount;
        var shown = _shownSingles(groups);
        var card = order === 0 && _matchingCard(shown, groups, group) || _spareSingle(shown);
        if (order === 0) {
            _askMovedColors(groups.length);
        }
        var map = Object.assign({}, screenNext);
        for (var n = 0; n < group.length; n++) {
            map[group[n]] = card;
        }
        screenNext = map;
        _backTick = -1;
        _changesWithinTurn = _changesWithinTurn + 1;
        _restartTimer();
    }

    // Similar colors: of the cards whose colors have been read for the
    // next chunk, the one that looks most like the images on the other
    // monitors; null when none can be chosen. Only from the next chunk, at
    // the front of the stream: a card taken from further on would bring
    // the next copy of an image nearer to the last one, past what
    // _deckWindow() keeps apart.
    function _matchingCard(shown, groups, group) {
        if (_turnsPerChunk() < 2) {
            return null;
        }
        var others = [];
        for (var g = 0; g < groups.length; g++) {
            if (groups[g] !== group) {
                var c = _dealtColors[shown[g]] || _colors[shown[g]];
                if (c) {
                    others.push(Colors.labs(c));
                }
            }
        }
        if (others.length === 0) {
            return null;
        }
        var size = _turnsPerChunk() * groups.length;
        var best = -1;
        var bestCost = Infinity;
        for (var i = 0; i < Math.min(size, _stream.length); i++) {
            var url = _stream[i];
            if (shown.indexOf(url) !== -1 || !_colors[url]) {
                continue;
            }
            var labs = Colors.labs(_colors[url]);
            var cost = 0;
            for (var o = 0; o < others.length; o++) {
                cost += Colors.labDist(labs, others[o]);
            }
            if (cost < bestCost) {
                bestCost = cost;
                best = i;
            }
        }
        if (best === -1) {
            return null;
        }
        var stream = _stream.slice();
        var card = stream.splice(best, 1)[0];
        _stream = stream;
        _recent = _recent.concat([card]).slice(-64);
        var kept = Object.assign({}, _dealtColors);
        kept[card] = _colors[card];
        _dealtColors = kept;
        return card;
    }

    // Similar colors: cards have left the next chunk (one for Next
    // Individual on one monitor, up to one per monitor for next.sh color);
    // the ones that moved up into it have their colors read too, so the
    // chunk is still grouped by color.
    function _askMovedColors(screensNow) {
        var turns = _turnsPerChunk();
        if (turns < 2) {
            return;
        }
        var moved = _stream.slice(0, turns * screensNow).filter(function (url) { return colorsWanted.indexOf(url) === -1; });
        if (moved.length > 0) {
            colorsWanted = colorsWanted.concat(moved);
        }
    }

    // -- a turn in one color (next.sh color) --
    // The colors of the next few individual images (the deck's next cards
    // in Random order, the next ones in line in the sorted orders) and of
    // the next few spanned turns' images are read, ahead of those for
    // Similar colors. Then the nearest spanned image is weighed against
    // the individual images nearest the color, one per position, by the
    // farthest of them: every monitor should be in that color. A spanned
    // image wins by going to its turn, as Next Spanned does; individual
    // images by being the next individual turn. In Random order those
    // leave the deck, so they aren't shown again in it; in the sorted
    // orders they are shown instead of the turn's own images, and the line
    // goes on as before.
    readonly property int colorSearchSize: 64
    readonly property int colorSearchSpanSize: 32
    property var searchWanted: []
    property var _searchSpans: []     // the spanned ones of searchWanted
    property var _searchColors: ({})  // url -> [dominant, average], or null
    property var _searchLabs: null    // the color asked for, as labs()
    property var _forced: []          // Random: the cards of the next turn

    // color: anything Qt.color() reads, such as "#3a6ea5" or "teal".
    function showColor(color) {
        var c;
        try {
            c = Qt.color(color);
        } catch (e) {
            c = null;
        }
        if (!c || !c.valid) {
            console.warn(logPrefix + "next.sh color: not a color: " + color);
            return;
        }
        var groups = _dealGroups();
        var urls = [];
        var shown = isSpanTurn || groups.length === 0 ? [] : _shownSingles(groups);
        if (singleImages.length === 0 || groups.length === 0) {
            // No individual turn to make.
        } else if (order === 0) {
            var need = Math.min(colorSearchSize, singleImages.length);
            _refill(need + _deckWindow());
            for (var i = 0; i < _stream.length && urls.length < need; i++) {
                if (urls.indexOf(_stream[i]) === -1 && shown.indexOf(_stream[i]) === -1) {
                    urls.push(_stream[i]);
                }
            }
        } else {
            var from = _lineEnd + 1;
            for (var j = 0; j < singleImages.length && urls.length < colorSearchSize; j++) {
                var url = singleImages[(from + j) % singleImages.length];
                if (shown.indexOf(url) === -1) {
                    urls.push(url);
                }
            }
        }
        // Fewer images than monitors besides the ones shown: those too.
        for (var s = 0; singleImages.length > 0 && urls.length < groups.length && s < shown.length; s++) {
            if (urls.indexOf(shown[s]) === -1) {
                urls.push(shown[s]);
            }
        }
        var spans = [];
        var total = spanImages.length + singleImages.length;
        var laps = {};
        for (var t = 1; t <= 2 * total && spans.length < Math.min(colorSearchSpanSize, spanImages.length); t++) {
            var span = _spanAt(tickCount + t, laps);
            if (span !== "" && spans.indexOf(span) === -1 && !(isSpanTurn && span === currentSpanImage)) {
                spans.push(span);
            }
        }
        if (urls.length + spans.length === 0) {
            return;
        }
        var lab = Colors.lab([c.r, c.g, c.b]);
        _searchLabs = [lab, lab];
        var known = {};
        for (var k = 0; k < urls.length; k++) {
            if (_colors.hasOwnProperty(urls[k])) {
                known[urls[k]] = _colors[urls[k]];
            }
        }
        _searchColors = known;
        _searchSpans = spans;
        searchWanted = urls.concat(spans);
        _searchDone();
    }

    // Once every candidate's colors are in: the nearest spanned image's
    // turn, or the next individual turn with the nearest ones.
    function _searchDone() {
        if (searchWanted.length === 0) {
            return;
        }
        for (var i = 0; i < searchWanted.length; i++) {
            if (!_searchColors.hasOwnProperty(searchWanted[i])) {
                return;
            }
        }
        var target = _searchLabs;
        var dist = {};
        for (var j = 0; j < searchWanted.length; j++) {
            dist[searchWanted[j]] = Colors.labDist(Colors.labs(_searchColors[searchWanted[j]]), target);
        }
        var nearest = function (a, b) { return dist[a] - dist[b]; };
        var spans = _searchSpans;
        var singles = searchWanted.filter(function (u) { return spans.indexOf(u) === -1; });
        var groups = _dealGroups();
        var picks = singles.sort(nearest).slice(0, groups.length);
        var span = spans.slice().sort(nearest)[0];
        searchWanted = [];
        _searchSpans = [];
        _searchColors = {};
        var singlesOk = groups.length > 0 && picks.length === groups.length;
        if (span !== undefined && (!singlesOk || dist[span] <= dist[picks[picks.length - 1]])) {
            var total = spanImages.length + singleImages.length;
            var laps = {};
            for (var t = 1; t <= 2 * total; t++) {
                if (_spanAt(tickCount + t, laps) === span) {
                    _remember(_onShow());
                    tickCount = tickCount + t;
                    pickCurrent();
                    _restartTimer();
                    return;
                }
            }
        }
        if (!singlesOk) {
            return;
        }
        if (order === 0) {
            var stream = _stream.slice();
            for (var p = 0; p < picks.length; p++) {
                var at = stream.indexOf(picks[p]);
                if (at !== -1) {
                    stream.splice(at, 1);
                }
            }
            _stream = stream;
        }
        _forced = picks;
        step("individual");
        _forced = [];
        if (order === 0) {
            _askMovedColors(groups.length);
        }
    }

    // -- going on after a restart --
    // Plasma's desktop saves what is on show and where the sequence is,
    // each time that changes and at no other time, and goes on from there
    // when it starts again. The lock screen shows what it says (see below).
    // Nothing else reads or writes it. JSON in a QtCore Settings
    // file: read at once, before the first images are picked, and written
    // to a temporary file that then replaces the old one, a few ms after
    // the change.
    readonly property int stateVersion: 1
    // More cards than this aren't saved (a few bytes each, at every change
    // of images); the deck is shuffled anew then.
    readonly property int savedCards: 20000
    // GenericStateLocation came with Qt 6.7.
    readonly property bool _saves: Qt.application.name === "plasmashell" && StandardPaths.GenericStateLocation !== undefined
    property bool _resumed: false    // the saved state was used, or can't be
    property string _listsHash: ""   // of the lists, "" until it is needed
    property Component _stateFile: Component { StateFile {} }
    property var _openState: null
    function _stateText() {
        if (_openState === null) {
            _openState = _stateFile.createObject(root);
        }
        return String(_openState.value("state", ""));
    }
    function _writeState(text) {
        _openState.setValue("state", text);
    }

    function _hashOfLists() {
        if (_listsHash === "") {
            _listsHash = String(Qt.md5(spanImages.join("\n") + "\n\n" + singleImages.join("\n")));
        }
        return _listsHash;
    }

    // Called through Qt.callLater(), so a burst of changes is one write.
    // Nothing is saved before the old state was used, nor without images: a
    // drive that isn't mounted yet doesn't lose the place.
    function _save() {
        if (!_saves) {
            return;
        }
        if (_unused) {
            // The lock screen isn't to follow it any more.
            var old = _readState();
            if (old !== null && old.used) {
                old.used = false;
                _writeState(JSON.stringify(old));
            }
            return;
        }
        if (!_resumed || _pickedTick === -1) {
            return;
        }
        var text = JSON.stringify({ version: stateVersion, used: true, time: _shownAt, show: _savedShow(), look: _savedLook(),
                                    sequence: _savedSequence() });
        if (text !== _stateText()) {
            _writeState(text);
        }
    }
    // What is on show, with the images kept for monitors that are off.
    function _savedShow() {
        if (isSpanTurn) {
            return _onShow();
        }
        var all = Object.assign({}, turnSingles, screenNext, _shownMap());
        var singles = {};
        Object.keys(all).sort().forEach(function (name) { singles[name] = all[name]; });
        return { singles: singles };
    }
    // The settings that decide how the images are drawn, for the lock
    // screen (main.qml's `look`).
    function _savedLook() {
        var look = {};
        if (sharedConfig !== null) {
            ["SpanFit", "MatchPhysicalSize", "MonitorSizes", "SingleFillMode", "SingleBlur", "SingleColor"].forEach(function (key) {
                var value = sharedConfig[key];
                look[key] = key === "SingleColor" && value !== undefined ? String(value) : value;
            });
        }
        return look;
    }
    // Random: the seed, the tick, which slots of the lap are spanned
    // images', and the cards, as places in singleImages. A sorted order goes
    // on from the images themselves, so it finds its place in other lists.
    function _savedSequence() {
        var key = function (url) { return url ? _sortKeys[url] || null : null; };
        var saved = { order: order, turn: _turnSpan };
        if (order !== 0) {
            saved.turnKey = key(_turnSpan || singleImages[_turnFirst]);
            saved.lineKey = key(singleImages[_lineEnd]);
            return saved;
        }
        saved.lists = _hashOfLists();
        saved.seed = baseSeed;
        saved.tick = tickCount;
        saved.lap = [];
        for (var i = 0; i < _shuffledIndices.length; i++) {
            if (_shuffledIndices[i] < spanImages.length) {
                saved.lap[_shuffledIndices[i]] = i;
            }
        }
        var at = {};
        for (var j = 0; j < singleImages.length; j++) {
            at[singleImages[j]] = j;
        }
        var places = function (urls) {
            return urls.map(function (url) { return at[url]; }).filter(function (n) { return n !== undefined; });
        };
        saved.deck = _deckLap;
        saved.recent = places(_recent);
        // The turns of Similar colors that were grouped but not dealt.
        var cards = [].concat.apply([], _chunk).concat(_stream);
        saved.cards = cards.length <= savedCards ? places(cards) : [];
        return saved;
    }

    // The saved state, or null if there is none or it can't be used.
    function _readState() {
        var text = _stateText();
        if (text === "") {
            return null;
        }
        try {
            var s = JSON.parse(text);
            var urls = s.show.span !== undefined ? [s.show.span] : _urls(s.show.singles);
            if (s.version === stateVersion && isFinite(s.time) && urls.length > 0 && typeof s.sequence.turn === "string"
                    && urls.every(function (url) { return typeof url === "string"; })) {
                return s;
            }
        } catch (e) {
        }
        console.warn(logPrefix + "the saved state can't be used, starting a new slideshow");
        return null;
    }

    // Once, with the first lists that have images: puts what was on show
    // back, for the rest of its time by the clock. If that is over, or the
    // images are gone, the slideshow goes on to the next turn. False if
    // nothing was saved.
    function _resume() {
        if (!_saves || _resumed || spanImages.length + singleImages.length === 0) {
            return false;
        }
        _resumed = true;
        var s = _readState();
        if (s === null) {
            return false;
        }
        var now = Date.now();
        // A time to come: the clock was changed.
        var since = s.time > now ? now : s.time;
        var left = slideInterval - (now - since) / 1000;
        var wasThere = _isThere(s.show);
        var stays = wasThere && (slideInterval === 0 || left > 0);
        var same = _resumeSequence(s.sequence, _urls(s.show.singles || {}));
        var shown = s.show;
        if (stays && shown.span === undefined) {
            // A monitor that isn't up yet keeps its image for when it is.
            shown = _singlesNow(s.show.singles) || shown;
            var taken = _urls(shown.singles);
            for (var name in s.show.singles) {
                var url = s.show.singles[name];
                if (shown.singles[name] === undefined && taken.indexOf(url) === -1 && singleImages.indexOf(url) !== -1) {
                    shown.singles[name] = url;
                }
            }
        }
        _pickedTick = tickCount;
        _show(shown);
        _turnSpan = s.sequence.turn;
        if (order !== 0) {
            _turnFirst = same && _turnSpan === "" && s.sequence.turnKey ? _placeInLine(s.sequence.turnKey)
                                                                        : Math.max(0, _lineEnd - screenCount + 1);
            _turnsScreens = -1;
            _sortedTurns();
        } else {
            _dealtTick = shown.span === undefined ? tickCount : -1;
            if (!same) {
                _anchorLap();
            }
        }
        if (stays) {
            _shownAt = since;
            _timeLeft = slideInterval === 0 ? 0 : left;
        } else {
            tickCount = tickCount + (_turnsTo() || 1);
            pickCurrent();
            if (wasThere) {
                _remember(s.show);
            }
        }
        console.info(logPrefix + "going on after a restart, "
                     + (stays ? "with the images shown before" : wasThere ? "their time is over" : "the images shown before are gone")
                     + (same ? "" : "; other images or another order, so a new sequence"));
        return true;
    }

    // Takes over the saved place in the sequence. False if it doesn't fit
    // the images and the order there are now: a new sequence then, that
    // doesn't begin with the images shown before.
    function _resumeSequence(q, shown) {
        if (order !== 0) {
            var line = -1;
            if (q.order === order && q.lineKey) {
                line = _placeInLine(q.lineKey);
            } else if (singleImages.length > 0) {
                shown.forEach(function (url) { line = Math.max(line, singleImages.indexOf(url)); });
            }
            _lineEnd = line;
            if (q.order === order && q.turnKey) {
                _sortKeys[q.turnKey.url] = _sortKeys[q.turnKey.url] || q.turnKey;
            }
            return q.order === order;
        }
        var total = spanImages.length + singleImages.length;
        var lap = [];
        var fits = q.order === 0 && q.lists === _hashOfLists() && q.seed >= 0 && q.tick >= 0 && q.deck >= 0
            && [q.lap, q.recent, q.cards].every(Array.isArray);
        var slots = fits ? q.lap : [];
        for (var i = 0; i < slots.length; i++) {
            if (slots[i] >= 0 && slots[i] < total && lap[slots[i]] === undefined) {
                lap[slots[i]] = i;
            }
        }
        var spans = Object.keys(lap).length;
        if (!fits || spans !== spanImages.length) {
            _recent = shown.filter(function (url) { return singleImages.indexOf(url) !== -1; });
            return false;
        }
        for (var slot = 0, single = spans; slot < total; slot++) {
            if (lap[slot] === undefined) {
                lap[slot] = single++;
            }
        }
        var cards = function (places) {
            return places.map(function (n) { return singleImages[n]; }).filter(function (url) { return url !== undefined; });
        };
        baseSeed = q.seed;
        tickCount = q.tick;
        _shuffledLap = Math.floor(tickCount / total);
        _shuffledIndices = lap;
        _deckLap = q.deck;
        _recent = cards(q.recent);
        _stream = cards(q.cards);
        return true;
    }
    // Where an image is in line in a sorted order, or, if it's gone, the
    // one before it.
    function _placeInLine(key) {
        _sortKeys[key.url] = _sortKeys[key.url] || key;
        var before = singleImages.filter(function (url) { return compareImages(url, key.url) <= 0; }).length;
        return before > 0 ? before - 1 : singleImages.length - 1;
    }

    // -- the lock screen follows the desktop --
    // The lock screen is a process of its own. While the desktop uses the
    // plugin, it shows what the desktop saves, as soon as that changes: no
    // scan, no lists, no timer. Otherwise it runs its own slideshow, or
    // without folders of its own keeps showing the desktop's last images.
    readonly property bool _follows: Qt.application.name === "kscreenlocker_greet" && StandardPaths.GenericStateLocation !== undefined
    property bool following: false
    property var look: ({})          // the desktop's settings for drawing the images
    property string _followed: ""    // the text of the file on show
    property var _unloadable: []     // of its images
    // Lists the file again whenever something in its folder changes; the
    // desktop replaces the file, which can't be watched itself. Ready also
    // comes for the temporary files next to it.
    property Component _stateWatch: Component {
        FolderListModel {
            folder: StandardPaths.writableLocation(StandardPaths.GenericStateLocation)
                    + "/com.github.vasilkalchev.multimonitorslideshow"
            nameFilters: ["state.conf"]
            showDirs: false
            onStatusChanged: {
                if (status === FolderListModel.Ready) {
                    Qt.callLater(root._follow);
                }
            }
        }
    }
    property var _watching: null
    property bool _ownFolders: false
    // Called by every screen when it starts, before it scans; the lock
    // screen's settings are the same for all of them.
    function startFollowing(ownFolders) {
        // Without a file the desktop has never used the plugin, and its
        // folder may not be there: the model would list another one.
        if (_follows && _watching === null && _stateText() !== "") {
            _ownFolders = ownFolders;
            _watching = _stateWatch.createObject(root);
            _follow();
        }
    }
    function _syncState() {
        _openState.sync();
    }

    function _follow() {
        _syncState();
        var text = _stateText();
        if (text === _followed) {
            return;
        }
        _followed = text;
        var s = _readState();
        if (s === null || !s.look || (s.used !== true && _ownFolders)) {
            _stopFollowing();
            return;
        }
        if (!following) {
            console.info(logPrefix + "the lock screen shows the desktop's slideshow");
        }
        picking = true;
        look = s.look;
        _unloadable = [];
        following = true;
        if (spanImages.length + singleImages.length > 0) {
            // Its own slideshow was running.
            spanImages = [];
            singleImages = [];
        }
        scanClaim = "";
        scanCompleted = "";
        _pickedTick = -1;
        _show(s.show);
        picking = false;
        configured();
    }
    // On to its own slideshow (main.qml scans then).
    function _stopFollowing() {
        if (following) {
            console.info(logPrefix + "the lock screen shows its own slideshow");
            _show({ singles: {} });
            following = false;
        }
    }
    // The desktop's image on a monitor. One that has none there (it isn't
    // in the desktop's slideshow), or one that can't be loaded, takes
    // another monitor's.
    function followedSingle(name) {
        if (name === "") {
            return ""; // a moment later it has one
        }
        var loads = function (url) { return url !== undefined && _unloadable.indexOf(url) === -1; };
        var own = screenNext[name];
        return loads(own) ? own : Object.keys(screenNext).sort().map(function (n) { return screenNext[n]; }).filter(loads)[0] || "";
    }
    // None of them can be loaded, a drive that is gone for example.
    function cantLoad(url) {
        if (!following) {
            return;
        }
        _unloadable = _unloadable.concat([url]);
        var urls = isSpanTurn ? [currentSpanImage] : _urls(screenNext);
        if (urls.every(function (u) { return _unloadable.indexOf(u) !== -1; })) {
            _stopFollowing();
        }
    }

    // The time of the last command from next.sh that was carried out. The
    // Set for all screens switch in System Settings copies the Command
    // setting to every monitor, which would otherwise run it once more on
    // each of them.
    property real lastCommandTime: 0

    // -- the shape of spanned images, measured once for every screen --
    // Keyed by main.qml's _probeKey() (the URL and the modification time),
    // so a replaced file is measured again. One screen probes an image
    // (claimProbe()); the others wait for probeFinished. Kept here, not per
    // screen, so it also survives Plasma rebuilding the wallpapers when a
    // display comes or goes. A probe that failed isn't kept: the file may
    // have been half-written.
    property var _probeSizes: ({})
    property var _probing: ({})      // key -> when a screen started probing it
    // result: the size; (-1, -1) if the image couldn't be measured;
    // (0, 0) if the probing screen gave up (it moved on or was destroyed),
    // and a waiting screen should probe it itself.
    signal probeFinished(string key, size result)

    // The size, a copy (see "A QML value type" in AGENTS.md), or undefined.
    function probeSize(key) {
        var s = _probeSizes[key];
        return s !== undefined ? Qt.size(s.width, s.height) : undefined;
    }

    // Whether the caller is to probe the image: nobody is, or the screen
    // that is has taken longer than scanClaimGrace.
    function claimProbe(key) {
        var since = _probing[key];
        if (since !== undefined && Date.now() - since < scanClaimGrace) {
            return false;
        }
        _probing[key] = Date.now();
        return true;
    }

    function probed(key, result) {
        delete _probing[key];
        if (result.width > 0) {
            _probeSizes[key] = Qt.size(result.width, result.height);
        }
        probeFinished(key, Qt.size(result.width, result.height));
    }

    // QtObject has no default property to hold a bare child element, so
    // the Timer must be assigned to an explicit property instead.
    property Timer _timer: Timer {
        interval: Math.max(1, root._timeLeft || root.slideInterval) * 1000
        running: root.slideInterval > 0
                 && (root.spanImages.length + root.singleImages.length) > 0
        repeat: true
        onTriggered: {
            root.advance();
            root._restartTimer();
        }
    }
    // The images on show now get a whole interval.
    function _restartTimer() {
        _timeLeft = 0;
        _shownAt = Date.now();
        if (_timer.running) {
            _timer.restart();
        }
        Qt.callLater(_save);
    }
    property real _shownAt: 0        // when their time began, ms since the epoch
    property real _timeLeft: 0       // s, for images shown before a restart; 0: a whole interval

    // The timer above stops while there are no images, and folders are
    // only scanned on a tick, so with empty lists nothing would ever look
    // again: not when a drive with the folders is mounted after login, nor
    // when the claiming screen was destroyed before its first scan
    // finished (see claimScan()). While a scan has been claimed and the
    // lists are empty, tick every scanClaimGrace so the screens rescan.
    property Timer _emptyRetry: Timer {
        interval: root.scanClaimGrace
        running: root.scanClaim !== ""
                 && (root.spanImages.length + root.singleImages.length) === 0
        repeat: true
        onTriggered: root.advance()
    }
}
