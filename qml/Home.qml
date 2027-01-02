import QtQuick

// home / movies / shows: hero of the focused item over the rows (kodi order)
FocusScope {
    id: home
    property string page: "home"
    property int profileId: 0
    property int generation: 0
    property var specs: []
    property bool known: false        // home.rows answered
    property var cache: ({})          // row id -> items, survives delegate reuse
    property int version: 0           // bumped when cache changes
    property var menuItem: null
    readonly property real u: Theme.u
    readonly property var current: rows.currentItem ? rows.currentItem.current : null
    // the wheel running cards past a resting mouse: the hero and what's fetched wait for the page to stop
    property var shownItem: null
    function settle() { shownItem = current; Qt.callLater(preloadAround) }
    onCurrentChanged: if (wheel.running) settleLater.restart(); else settle()
    Timer { id: settleLater; interval: 160; onTriggered: if (wheel.running) restart(); else home.settle() }
    // ---- nothing selected (the mouse on no card, no tile tapped, the keys up on the hero's button): the hero
    // goes through titles by itself. home's first is what to watch next, its fifth the one after that in up next,
    // the rest are popular
    readonly property int titles: 15
    property var popular: null           // home.mix's answer
    property var mix: []
    property bool mixKnown: false
    property int mixAt: 0
    property var mixItem: null
    property var picked: null            // a finger's: { row, key, item }
    readonly property bool idle: Theme.turns && menuItem === null && (!Input.pointing ? infoButton.activeFocus || unpicked : Theme.touch ? picked === null : win.pointedCard === null)
    property bool roaming: false
    // the keys left alone on the top row for as long as a finger's pick lasts: nothing is selected any more and the
    // titles go on by themselves. the next key only brings the selection back, where it was
    readonly property bool canLeave: Theme.turns && here && !up && !Input.pointing && rows.activeFocus && topRow === 0 && rows.currentIndex === 0
                                     && !scrolled && menuItem === null && mix.length > 1
    property bool unpicked: false
    onCanLeaveChanged: { unpicked = false; if (canLeave) { leaves.interval = pickEnds.interval; leaves.restart() } else leaves.stop() }
    onUnpickedChanged: Input.sleep(unpicked)
    Timer {
        id: leaves
        onTriggered: {
            var rest = pickEnds.interval - Input.keyRested()
            if (rest > 0) { interval = rest; restart() } else home.unpicked = true
        }
    }
    Connections {
        target: Input
        function onWoke() { if (!home.unpicked) return; home.unpicked = false; leaves.interval = pickEnds.interval; leaves.restart() }
    }
    readonly property var heroItem: roaming && !(mixKnown && !mix.length) ? mixItem : Theme.touch && picked ? picked.item : shownItem
    onIdleChanged: if (!idle) { roamSoon.stop(); if (!infoButton.opening) roaming = false } else if (Theme.touch) roam(); else roamSoon.restart()
    // from one card to the next, or past the button to the bar, is no pause
    Timer { id: roamSoon; interval: 1200; onTriggered: home.roam() }
    function roam() { if (roaming || !Theme.turns) return; roaming = true; if (mixItem) goMix(mixAt + 1) }
    function loadMix() {
        if (!Theme.turns) return
        Api.call("home.mix", { page: page }, function (ok, d) {
            if (home.popular && home.popular.length) return
            home.popular = ok && d ? d : []
            home.arrange()
        })
    }
    // up next of this profile is here (its generation), or took too long to wait for
    property int upNextOf: -1
    property bool upNextLate: false
    Timer { id: upNextWait; interval: 3000; running: Theme.turns && home.page === "home"; onTriggered: { home.upNextLate = true; home.arrange() } }
    function arrange() {
        if (!popular || !Theme.turns) return
        var next = []
        if (page === "home") {
            if (upNextOf !== generation && !upNextLate) return
            if (upNextOf === generation) next = (cache.upnext || []).slice(0, 2)
        }
        var keys = next.map(win.itemKey)
        var out = popular.filter(function (x) { return keys.indexOf(win.itemKey(x)) < 0 }).slice(0, titles - next.length)
        if (next.length) out.unshift(next[0])
        if (next.length > 1) out.splice(Math.min(4, out.length), 0, next[1])
        var was = mixKnown ? win.itemKey(mix[mixAt]) : ""
        mixKnown = true
        if (out.map(spotOf).join() === mix.map(spotOf).join()) return
        // the one on screen stays, wherever it is now
        var at = out.findIndex(function (x) { return win.itemKey(x) === was })
        mix = out
        if (was && at >= 0) { mixAt = at; mixItem = started(mix[at]) || mix[at]; arranged() }
        else { goMix(0); arranged() }
    }
    // the titles changed their places: the cards follow
    signal arranged()
    Connections {
        target: Theme
        function onTurnsChanged() {
            if (!Theme.turns) { roamSoon.stop(); home.roaming = false; return }
            if (home.popular) home.arrange(); else home.loadMix()
            if (home.idle) home.roam()
        }
    }
    // by hand (left and right on the button) it's there at once
    property bool byHand: false
    function goMix(i, hand) {
        if (!mix.length) { mixItem = null; return }
        byHand = hand === true
        mixAt = (i + mix.length) % mix.length
        mixItem = started(mix[mixAt]) || mix[mixAt]
        roamT = 0; roamWait = 0
        prefetch(mixItem)
        prefetch(mix[(mixAt + 1) % mix.length])
    }
    // watched before: its place in up next or continue watching (the hero plays it on)
    readonly property var startedRows: ["upnext", "continue", "continue-movie"]
    function startedRow(it) {
        var k = win.itemKey(it)
        for (var i = 0; i < startedRows.length; ++i)
            if ((cache[startedRows[i]] || []).some(function (x) { return win.itemKey(x) === k })) return startedRows[i]
        return ""
    }
    function started(it) {
        var r = startedRow(it), k = win.itemKey(it)
        return r ? cache[r].filter(function (x) { return win.itemKey(x) === k })[0] : null
    }
    function spotOf(it) { return it ? [it.kind, it.id, it.show, it.season, it.episode].join(":") : "" }
    // what's being read: a press just after it changed by itself still means the one before
    function onScreen() {
        if (!roaming || byHand) return heroItem
        return hero.before && Date.now() - hero.since < 500 ? hero.before : hero.cur
    }
    // the page's big picture tapped or clicked
    function openHero() {
        var it = onScreen()
        if (!it) return
        var s = started(it)
        if (s) play(s); else open(it)
    }
    // the clock behind the dots on the hero. it steps: an animation would draw every frame for as
    // long as nobody touches anything
    readonly property int roamMs: 11000
    property real roamT: 0
    property int roamWait: 0
    property double roamAt: 0
    // a touch or a scroll stops it for this long, then it goes on by itself (what was touched on another page doesn't)
    readonly property int roamPause: 7000
    readonly property bool here: visible && win.pageClear
    property double hereAt: 0
    onHereChanged: hereAt = Date.now()
    // held upright: the cards are in sight and no finger is on them
    property bool cardsRest: false
    readonly property bool roamRuns: mix.length > 1 && visible && (up ? cardsRest : roaming && !scrolled && !(Theme.mouse && infoButton.lit))
                                     && win.pageClear && Qt.application.state === Qt.ApplicationActive
    // only the dots move: what the glass shows can stand (Main backdropLive), not drawn again with each step
    readonly property bool resting: roamRuns && calm
    property bool calm: false
    property double stirred: 0
    function stir() { stirred = Date.now(); calm = false }
    Connections {
        target: home
        function onVersionChanged() { home.stir() }
        function onDetailsVersionChanged() { home.stir() }
        function onMixAtChanged() { home.stir() }
    }
    onRoamRunsChanged: { roamAt = Date.now(); stir() }
    Timer {
        // a phone: finer than the fill's pixels (one in about 90 ms), they come evenly. a pc: each tick is a step
        interval: Theme.android ? 40 : 48; repeat: true; running: home.roamRuns
        onTriggered: {
            var now = Date.now(), d = Math.min(250, now - home.roamAt)
            home.roamAt = now
            if (!home.calm && now - home.stirred > 1800) home.calm = true
            var rest = Input.rested()
            if (rest < home.roamPause && now - rest > home.hereAt) return
            if (home.roamT < 1) { home.roamT = Math.min(1, home.roamT + d / home.roamMs); return }
            // the next one isn't all here yet: a slow line gets a few seconds more
            home.roamWait += d
            var cards = home.up ? upright.item : null, next = cards ? (home.mixAt + 1) % cards.leads.length : home.mixAt + 1
            if (!(cards ? home.details[home.keyOf(home.mix[next])] : nextUp.ready) && home.roamWait <= 5000) return
            home.goMix(next)
            if (cards) cards.turn(next)
        }
    }
    // the top is whole (another profile's page, still under the picker): its title, and its picture has had a moment
    readonly property var firstTop: Theme.turns ? (mixKnown && mix.length ? mix[0] : null) : shownItem
    onFirstTopChanged: prefetch(firstTop)
    readonly property bool topReady: known && (firstTop ? !!(detailsVersion, details[keyOf(firstTop)]) : Theme.turns && mixKnown)
    // the next one whole before its turn, at the hero's own sizes
    Item {
        id: nextUp
        visible: false
        readonly property var it: home.roaming && home.visible && !home.up && home.mix.length ? home.mix[(home.mixAt + 1) % home.mix.length] : null
        readonly property var d: (home.detailsVersion, it ? home.details[home.keyOf(it)] || null : null)
        function there(i) { return String(i.source) === "" || i.status === Image.Ready || i.status === Image.Error }
        readonly property bool ready: d !== null && there(nextLogo) && there(nextBack)
        Image { id: nextLogo; asynchronous: true; source: nextUp.d ? nextUp.d.logo || "" : ""; sourceSize.height: Math.ceil(hero.logoHeight * Theme.dpr) }
        Image { id: nextBack; asynchronous: true; source: nextUp.d ? nextUp.d.backdrop || nextUp.it.backdrop || "" : ""; sourceSize.width: Math.round(hero.width * Theme.dpr * Theme.backdropScale) }
    }
    // a pick ends by itself, with the page moving on, or with its title gone
    Timer { id: pickEnds; interval: 30000; onTriggered: home.picked = null }
    onScrolledChanged: if (scrolled) picked = null
    onVisibleChanged: if (!visible) { picked = null; letGo() }
    // details pressed: its page opens whole. one that isn't here yet gets a moment (the button's spinner), then the
    // page comes with its placeholders. moving on lets go of it
    property var opens: null
    function openSoon(it) {
        opens = it
        prefetch(it)
        if (details[keyOf(it)] !== null) openNow(); else openLate.restart()
    }
    function openNow() {
        var it = opens
        if (!it) return
        letGo()
        infoButton.opening = infoButton.activeFocus
        open(it)
    }
    function letGo() { opens = null; openLate.stop() }
    Timer { id: openLate; interval: 700; onTriggered: home.openNow() }
    onDetailsVersionChanged: if (opens && details[keyOf(opens)] !== null) openNow()
    signal open(var item)
    signal play(var item)               // up next: straight into the next episode
    signal menu(var item, string rowId, rect at)
    signal upFromTop()

    // ---- the wheel: hero and rows are one page that moves in pixels. keys take it over as it is and
    // follow the selection; at the top row it's the tv's page again, the hero and one row
    property bool scrolled: false
    // the rows don't follow the current row: the mouse has the page, or the keys and the glide do. it
    // ends only once the page is where the tv's rows have it: strict range picks the current row from
    // wherever the view is
    property bool free: false
    // the row at the top for the keys (those above hide behind the hero): the mouse picking one doesn't change it
    property int topRow: 0
    readonly property real pageY: rows.contentY - rows.originY
    readonly property real heroY: scrolled ? pageY : 0
    // below the bar and the fade
    readonly property real clearY: 210 * u
    PageWheel {
        id: wheel
        view: rows
        onRunningChanged: if (!running) home.free = Input.pointing || home.scrolled
    }
    function wheelScroll(w) {
        if (home.up) { upright.item.wheelScroll(w); return }
        scrolled = true
        free = true
        wheel.scroll(w)
    }
    function fingerDown() {
        wheel.stop()
        scrolled = true
        free = true
    }
    function fingerUp() {
        if (pageY < 0.5) { scrolled = false; topRow = 0 }
    }
    onPageYChanged: if (scrolled && pageY < 0.5 && (Input.pointing || rows.currentIndex === 0)) { scrolled = false; topRow = 0 }
    Connections {
        target: Input
        function onPointingChanged() {
            if (Input.pointing) { home.free = true; return }
            home.picked = null
            var i = home.rowInView()
            if (rows.activeFocus && !win.pointedCard) Input.holdKey()
            rows.currentIndex = i
            home.reveal(i)
        }
    }
    // a key after the mouse: the selection if it's still in view, else the first row in view
    function rowInView() {
        var it = rows.currentItem
        if (it) {
            var y = rows.y + it.y - rows.contentY
            if (Math.min(y + it.height, height) - Math.max(y, clearY) >= it.height / 2) return rows.currentIndex
        }
        var at = Math.max(rows.originY, scrolled ? rows.contentY - rows.y + clearY : rows.contentY)
        var i = rows.indexAt(rows.width / 2, at + 100 * u)
        return i >= 0 ? i : rows.currentIndex
    }
    // the keys' way with the free page: the row comes in whole, the top row takes it all the way up
    function reveal(i) {
        var it = rows.itemAtIndex(i)
        if (!it) return
        var to = rows.contentY
        if (!scrolled) { to = it.y; topRow = i }
        else if (i === 0) to = rows.originY
        else if (it.y < to - rows.y + clearY) to = it.y + rows.y - clearY
        else if (it.y + it.height > to + rows.height) to = it.y + it.height - rows.height
        wheel.vel = 0
        wheel.goal = wheel.clamp(to)
        wheel.start()
    }

    function load() {
        Api.call("home.rows", { page: page }, function (ok, d) { home.known = true; if (ok) { home.specs = d; home.updateShown() } })
    }
    // personal rows step aside while they're empty (a new profile starts on the catalog rows)
    readonly property var personal: ["upnext", "continue", "continue-movie", "recent", "library", "library-movie", "library-show"]
    property var shown: []
    function updateShown() {
        var out = specs.filter(function (r) {
            var c = cache[r.id]
            return personal.indexOf(r.id) < 0 || c === undefined || c.length > 0
        })
        if (out.map(function (r) { return r.id }).join() === shown.map(function (r) { return r.id }).join()) return
        var was = rows.currentIndex >= 0 && shown[rows.currentIndex] ? shown[rows.currentIndex].id : ""
        // at the top of the page a row arriving above takes the hero's place (the view starts over at it)
        var top = !scrolled && rows.currentIndex <= 0
        shown = out
        if (top) { rows.currentIndex = 0; topRow = 0; rows.positionViewAtBeginning(); return }
        for (var i = 0; i < out.length; ++i) if (out[i].id === was) {
            rows.currentIndex = i
            rows.positionViewAtIndex(i, ListView.Beginning)
            // the rows above it hide behind the hero (touch doesn't move topRow by itself)
            if (!scrolled) topRow = i
            break
        }
    }
    // upright builds: the other layout is built too once this one stands, so turning only swaps them
    property bool twin: false
    readonly property bool up: visible ? Theme.pagesUp : Theme.lateUp
    // (the pages out of sight after it, one by one)
    Timer { interval: home.visible ? 1500 : home.page === "movies" ? 4000 : 5500; running: Desktop.upright && !home.twin && !Theme.lowMemory; onTriggered: home.twin = true }
    property bool marked: false
    // catalog rows come a page at a time (core home.row, 5 pages of 20): id -> { page, more, busy }
    property var paging: ({})
    function loadMore(id) {
        var p = paging[id]
        if (!p || !p.more || p.busy) return
        p.busy = true
        var request = generation
        Api.call("home.row", { id: id, page: p.page + 1 }, function (ok, d) {
            if (request !== home.generation || home.paging[id] !== p) return
            p.busy = false
            if (!ok) return
            // tmdb pages overlap a little: only new titles
            var have = {}, old = home.cache[id] || []
            old.forEach(function (x) { have[win.itemKey(x)] = true })
            var fresh = (d || []).filter(function (x) { return !have[win.itemKey(x)] })
            p.page++
            p.more = !!d && d.length > 0 && p.page < 5
            var c = home.cache
            c[id] = fresh.length ? old.concat(fresh) : old
            home.cache = c
            home.version++
        })
    }
    function loadRow(id) {
        var request = generation
        Api.call("home.row", { id: id }, function (ok, d) {
            if (!ok || request !== home.generation) return
            if (!home.marked && d && d.length) { home.marked = true; Desktop.mark("first row: " + home.page) }
            Desktop.mark("row " + id)
            if (id === "upnext") home.upNextOf = request
            home.paging[id] = { page: 1, more: home.personal.indexOf(id) < 0 && !!d && d.length > 0, busy: false }
            var c = home.cache
            c[id] = d
            home.cache = c
            home.version++
            home.updateShown()
            if (id === "upnext") home.arrange()
        })
    }
    onProfileIdChanged: {
        generation++
        // someone else's titles: from the first one again
        mixKnown = false; mix = []; mixItem = null; mixAt = 0; upNextLate = false
        upNextWait.restart()
        for (var i = 0; i < specs.length; ++i) loadRow(specs[i].id)
        // (the titles' details are nobody's own: asked for again, each big picture loaded twice)
        Qt.callLater(preloadAround)
    }
    // back online: the rows that didn't come
    Connections {
        target: Input
        function onOnlineChanged() {
            if (!Input.online) return
            if (!home.popular || !home.popular.length) home.loadMix()
            for (var i = 0; i < home.specs.length; ++i) if (home.cache[home.specs[i].id] === undefined) home.loadRow(home.specs[i].id)
        }
    }
    // after playback or a dismiss: the personal rows change, the catalog ones don't
    function refreshPersonal() {
        for (var i = 0; i < specs.length; ++i)
            if (personal.indexOf(specs[i].id) >= 0) loadRow(specs[i].id)
    }
    readonly property real upScroll: upright.item ? upright.item.scrolled : 0
    function toTop() { if (upright.item) upright.item.toTop() }
    // upright: a row open as a list
    readonly property string listTitle: upright.item ? upright.item.listTitle : ""
    function closeList() { return upright.item ? upright.item.closeList() : false }
    function removeLocal(rowId, item) {
        // by what it is: the item came through a signal, it isn't the same object any more
        var c = cache, key = rowId.indexOf("library") === 0 ? null : win.itemKey(item), same = [item.kind, item.id, item.show, item.season, item.episode].join(":")
        c[rowId] = (c[rowId] || []).filter(function (x) {
            return key ? win.itemKey(x) !== key : [x.kind, x.id, x.show, x.season, x.episode].join(":") !== same
        })
        cache = c
        version++
        if (rowId === "upnext") arrange()
        // the row's last title first plays out its exit
        if (c[rowId].length) updateShown(); else emptied.restart()
    }
    Timer { id: emptied; interval: 280; onTriggered: home.updateShown() }
    // a removal's end, in every row it sits in
    function leave(item) {
        ["upnext", "continue", "continue-movie", "recent"].forEach(function (id) {
            var i = shown.findIndex(function (s) { return s.id === id }), r = home.up ? upright.item.rowOf(id) : i >= 0 ? rows.itemAtIndex(i) : null
            if (r) r.slide()
            removeLocal(id, item)
        })
    }
    Component.onCompleted: { free = Input.pointing; roaming = idle; load(); loadMix() }

    // ---- ahead of the focus: details of the 3 next items in every direction (same row both ways, the
    // focused card of the 3 rows above and below), the logo and backdrop of the next one each way
    // (a decoded backdrop is a whole screen of memory), so the hero is instant
    property var details: ({})        // "show:123" -> tmdb details (null while asked)
    property int detailsVersion: 0
    property var ahead: []
    property var near: []
    function keyOf(it) {
        if (!it) return ""
        return it.kind === "movie" ? "movie:" + it.id : "show:" + (it.kind === "episode" ? it.show : it.id)
    }
    function prefetch(it) {
        var k = keyOf(it)
        if (!k || details[k] !== undefined) return
        details[k] = null
        var p = k.split(":")
        Api.call("tmdb.details", { kind: p[0], id: Number(p[1]) }, function (ok, d) {
            if (ok) home.details[k] = d; else delete home.details[k]
            home.detailsVersion++
        })
    }
    function preloadAround() {
        var row = rows.currentItem
        if (!row) return
        var out = [], c = row.currentIndex, items = row.items, close = []
        for (var d = 1; d <= 3; ++d) {
            if (d === 2) close = out.slice()
            if (items[c + d]) out.push(items[c + d])
            if (c - d >= 0 && items[c - d]) out.push(items[c - d])
            // along the row the second one's picture too: a quick press gets there before it could load
            if (d === 2 && items[c + 2]) close.push(items[c + 2])
            for (var side = -1; side <= 1; side += 2) {
                var r = rows.currentIndex + side * d
                if (r < 0 || r >= shown.length) continue
                var other = rows.itemAtIndex(r), list = cache[shown[r].id] || []
                var it = list[other ? Math.min(other.currentIndex, list.length - 1) : 0]
                if (it) out.push(it)
            }
        }
        prefetch(current)
        out.forEach(prefetch)
        ahead = out
        near = close
    }
    onVersionChanged: {
        Qt.callLater(preloadAround)
        if (mix.length) { var it = started(mix[mixAt]) || mix[mixAt]; if (spotOf(it) !== spotOf(mixItem)) mixItem = it }
        if (picked && !(cache[picked.row] || []).some(function (x) { return spotOf(x) === picked.key })) picked = null
    }
    // a hidden page keeps none
    readonly property var aheadDetails: {
        var v = detailsVersion, out = []
        if (!home.visible || Theme.lowMemory || home.up) return out
        for (var i = 0; i < near.length; ++i) {
            var d = details[keyOf(near[i])]
            if (d) out.push(d)
        }
        return out
    }
    // invisible images keep the decoded pixmaps in qt's cache at the hero's exact sizes. the model is
    // a count: a list of detail maps as the model regenerated (and converted) them on every move
    Repeater {
        model: home.aheadDetails.length
        Item {
            required property int index
            readonly property var d: home.aheadDetails[index] || ({})
            Image { visible: false; asynchronous: true; source: d.logo || ""; sourceSize.height: Math.ceil(hero.logoHeight * Theme.dpr) }
            Image { visible: false; asynchronous: true; source: d.backdrop || ""; sourceSize.width: Math.round(hero.width * Theme.dpr * Theme.backdropScale) }
        }
    }

    // the page itself: what the top edge below blurs
    Item {
        id: scene
        anchors.fill: parent
        visible: !home.up
    Hero {
        id: hero
        anchors.fill: parent
        item: home.heroItem
        slow: home.roaming && !home.byHand
        foot: infoButton.height + (Theme.short ? 12 : 22) * home.u
        known: home.details
        knownVersion: home.detailsVersion
        band: Math.max(height * 0.475, rows.height)
        visible: home.heroY < height
        transform: Translate { y: -home.heroY }
    }

    // the big picture opens its title (or plays on), between the bar and the rows
    Item {
        anchors { left: parent.left; leftMargin: Theme.marginL; right: parent.right; bottom: rows.top }
        height: Math.max(0, rows.y - (Theme.short ? 100 : 165) * home.u)
        visible: !home.scrolled && Input.pointing && hero.cur !== null
        Pointer { okKey: false; takesFocus: false; sinks: false; tick: "soft"; onTapped: home.openHero() }
    }
    // the shown title's page. the keys stop here on the way from the top row to the bar (from the bar down
    // they go straight to the rows): left and right turn the titles over by hand
    GlassButton {
        id: infoButton
        primary: true
        anchors { left: parent.left; leftMargin: Theme.marginL; bottom: rows.top; bottomMargin: (Theme.short ? 14 : 30) * home.u }
        height: (Theme.short ? 50 : 56) * home.u
        u: home.u * 0.8
        icon: "info"
        text: qsTr("Details")
        pointerFocus: false
        readonly property bool here: hero.cur !== null && !home.scrolled && home.topRow === 0
        opacity: here ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        // back from that page lands here again, on the same title
        property bool opening: false
        loading: home.opens !== null
        onClicked: {
            var it = home.onScreen()
            if (!it) return
            home.openSoon(it)
        }
        function landed() { opening = false; if (!home.idle) home.roaming = false }
        Keys.onUpPressed: { rows.focus = true; home.upFromTop() }
        Keys.onDownPressed: rows.forceActiveFocus()
        Keys.onLeftPressed: step(-1)
        Keys.onRightPressed: step(1)
        Keys.onPressed: function (e) { if (Theme.playKey(e)) { win.playItem(home.onScreen()); e.accepted = true } }
        function step(d) {
            if (!home.mix.length || !Theme.turns) return
            var on = home.roaming
            roamSoon.stop()
            home.roaming = true
            home.goMix(on ? home.mixAt + d : home.mixAt, true)
        }
        // the page left any other way (back, a tab): the rows have the focus when it's back
        onActiveFocusChanged: {
            if (activeFocus) Qt.callLater(landed)
            else {
                if (!opening) home.letGo()
                if (!opening && !home.activeFocus && home.visible) rows.focus = true
            }
        }
    }
    RoamDots {
        anchors { left: infoButton.right; leftMargin: 26 * home.u; verticalCenter: infoButton.verticalCenter }
        dot: Math.max(4, 8 * home.u)
        count: home.mix.length
        at: home.mixAt
        t: home.roamT
        opacity: home.roaming && home.mix.length > 1 && infoButton.here ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 260 } }
    }

    ListView {
        id: rows
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        // short (a phone): one whole row of either kind (posters are the taller, their own room under
        // the cards included), clear of the gesture bar; the next row doesn't peek in
        // (the gesture bar sits in the room under the cards, not under that room)
        height: Math.max(parent.height * 0.47, Theme.short ? (40 + 18 + 214 * 1.5) * home.u + Math.max(30 * home.u, Theme.safeBottom + 6 * home.u) : 0)
        focus: true
        clip: false
        model: home.up && !home.twin ? [] : home.shown
        spacing: 8 * home.u
        // every row built ahead while idle (about ten): one built on the way down costs ~25 ms
        // held upright only what a turn moves (the rest follows once it has turned)
        cacheBuffer: (Theme.lateUp ? 0 : Theme.lowMemory ? 1.5 : 6) * parent.height
        // the view is the bottom half of the page: drawn up to the top of the window, or a row
        // would vanish as it leaves the view
        displayMarginBeginning: y
        keyNavigationEnabled: true
        // a phone: the last row ends well clear of the gesture bar
        footer: Item { width: 1; height: Theme.short ? 56 * home.u + Theme.safeBottom : 0 }
        // a held key: the glide keeps up with the repeats instead of starting over a row behind each time
        property real lastStep: 0
        Timer { id: stepRest; interval: 300; onTriggered: rows.highlightMoveDuration = 420 }
        onCurrentIndexChanged: {
            var now = Date.now()
            highlightMoveDuration = now - lastStep < 300 ? 140 : 420
            lastStep = now
            // the move under way took the length set before it: back to the long one once the keys rest
            stepRest.restart()
            if (!home.free) home.topRow = currentIndex
            else if (!Input.pointing) home.reveal(currentIndex)
        }
        // free: a range nothing leaves, so the view stays put and the highlight keeps up
        highlightRangeMode: home.free ? ListView.ApplyRange : ListView.StrictlyEnforceRange
        preferredHighlightBegin: home.free ? -100000 : 0
        preferredHighlightEnd: home.free ? 100000 : 80 * home.u
        // an invisible highlight: without one the view follows the current row directly and
        // jumps, the move duration only animates a highlight
        highlight: Item {}
        highlightMoveDuration: 420
        highlightMoveVelocity: -1
        boundsBehavior: Flickable.StopAtBounds
        // a finger takes the page like the wheel does, the hero goes with it
        onMovementStarted: home.fingerDown()
        onMovementEnded: home.fingerUp()
        Keys.onUpPressed: function (e) {
            if (currentIndex > 0) decrementCurrentIndex()
            else if (infoButton.here) infoButton.forceActiveFocus()
            else home.upFromTop()
        }
        delegate: MediaRow {
            id: homeRow
            required property var modelData
            required property int index
            width: rows.width
            rowId: modelData.id
            okPlays: modelData.id === "upnext"
            optionsEnabled: true
            menuItem: home.menuItem
            title: Theme.dev(qsTranslate("core", modelData.title))
            style: modelData.style
            items: (home.version, home.cache[modelData.id] || [])
            loading: (home.version, home.cache[modelData.id] === undefined)
            more: (home.version, !!home.paging[modelData.id] && home.paging[modelData.id].more)
            onNeedMore: home.loadMore(modelData.id)
            // rows above the focus hide behind the hero: one leaving is gone at once, one coming
            // back fades in with its slide (a behavior would pick the duration of the old state)
            // only once the page has carried it up there: a held key runs the selection ahead of the
            // glide, and the rows it still slides past have to stay
            readonly property bool above: index < home.topRow && !home.scrolled && y < rows.contentY + 1
            opacity: 1
            onAboveChanged: {
                fade.stop()
                fade.to = above ? 0 : 1
                // held key: rows come back as fast as the glide brings them
                fade.duration = above ? 100 : rows.highlightMoveDuration < 420 ? 160 : 450
                fade.easing.type = above || rows.highlightMoveDuration < 420 ? Easing.OutQuad : Easing.InQuad
                fade.start()
            }
            NumberAnimation { id: fade; target: homeRow; property: "opacity" }
            Component.onCompleted: {
                opacity = above ? 0 : 1
                if (home.cache[modelData.id] === undefined) home.loadRow(modelData.id)
            }
            picks: true
            quiet: home.unpicked && home.roaming
            pickedKey: home.picked && home.picked.row === modelData.id ? home.picked.key : ""
            onPick: function (item, key) { home.picked = { row: modelData.id, key: key, item: item }; home.prefetch(item); pickEnds.restart() }
            onUnpick: home.picked = null
            onActivated: function (item) { if (modelData.id === "upnext") home.play(item); else home.open(item) }
            onMenu: function (item, index, at) { home.menu(item, modelData.id, at) }
        }
    }
    // the view is only the bottom half of the page: above it a finger still moves the page, the
    // handler takes nothing from the tiles under it until it's a drag
    Item {
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: rows.top }
        DragHandler {
            property real from: 0
            property real speed: 0
            target: null
            acceptedDevices: PointerDevice.TouchScreen
            // a sheet or the setup over the page: a swipe there is theirs
            enabled: Theme.shields === 0
            xAxis.enabled: false
            onActiveChanged: {
                if (active) {
                    from = rows.contentY
                    home.fingerDown()
                    return
                }
                wheel.fling(speed)
                home.fingerUp()
            }
            onActiveTranslationChanged: rows.contentY = wheel.clamp(from - activeTranslation.y)
            onCentroidChanged: if (active) speed = centroid.velocity.y
        }
    }
    }
    // scrolled: towards the top of the screen the page blurs and sinks into black, coming on with the
    // scroll, the first pixels stay black. what's under it takes no hover
    GlassSource { id: sceneGlass; sourceItem: scene; live: edge.visible }
    ShaderEffect {
        id: edge
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 340 * home.u
        visible: amount > 0.001 && home.visible && !home.up
        property real band: height / home.height
        property real amount: { var t = Math.min(1, home.heroY / (560 * home.u)); return t * t * (3 - 2 * t) }
        property variant tex: sceneGlass.tex
        property vector2d frostSize: Qt.vector2d(Theme.frostSize.width, Theme.frostSize.height)
        property variant frost: sceneGlass.frost
        vertexShader: "qrc:/shaders/edge.vert.qsb"
        fragmentShader: "qrc:/shaders/edge.frag.qsb"
        MouseArea { width: parent.width; height: parent.height * 0.62; hoverEnabled: true; acceptedButtons: Qt.NoButton; enabled: home.heroY > 120 * home.u }
    }
    // the rows before the page has them: placeholders where they'll be
    Column {
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: parent.height * 0.53 }
        spacing: rows.spacing
        visible: !home.known && !home.up
        Repeater {
            model: ["landscape", "poster"]
            MediaRow { required property string modelData; width: parent.width; style: modelData; loading: true }
        }
    }
    // a phone held upright: the same rows drawn its own way
    Loader {
        id: upright
        width: Theme.landH; height: Theme.landW
        active: home.up || home.twin
        visible: home.up
        sourceComponent: UprightHome { host: home }
    }
}
