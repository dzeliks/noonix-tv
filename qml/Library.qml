import QtQuick

// library: the videos on this pc, the watchlist (noonix tv + trakt) and what was watched, in a grid

FocusScope {
    id: library
    property int profileId: 0
    property string section: "watchlist"
    // each tab's list (missing: not answered yet), whether it's being asked for, whether that went wrong
    property var lists: ({})
    property var busy: ({})
    property var failed: ({})
    // short: a phone's three tabs share its width
    readonly property string filesName: Theme.deviceWord === "phone" ? qsTr("On Phone") : Theme.deviceWord === "tablet" ? qsTr("On Tablet")
                                        : Theme.android ? Theme.dev(qsTr("On This Device")) : qsTr("On This PC")
    readonly property var items: lists[section] || []
    property var menuItem: null
    property bool offline: false
    property int request: 0
    property bool ready: false
    readonly property real u: Theme.u
    readonly property bool history: section === "history"
    readonly property bool files: section === "files"
    // a library with videos opens on them, until a tab is picked
    property bool picked: false
    function tab(s) { picked = true; section = s }
    signal open(var item)
    signal menu(var item, string rowId, rect at)
    signal upFromTop()

    // the tabs in the order they're shown, and where the pages are among them (a finger pulls it along)
    readonly property var order: up ? ["watchlist", "history", "files"] : ["files", "watchlist", "history"]
    readonly property int at: order.indexOf(section)
    property real place: at
    onOrderChanged: { glide.stop(); place = at }
    onAtChanged: {
        if (swipe.active) return
        glide.stop()
        // a mouse or a remote switches at once, as before
        if (visible && ready && (Theme.touch || up)) { glide.to = at; glide.start() } else place = at
    }
    NumberAnimation { id: glide; target: library; property: "place"; duration: 340; easing.type: Easing.OutCubic }

    function put(map, s, v) { var m = Object.assign({}, library[map]); if (v === undefined) delete m[s]; else m[s] = v; library[map] = m }
    function load() {
        if (!ready) return
        var wanted = ++request, s = section
        put("busy", s, true); put("failed", s, undefined); offline = false
        Api.call("library.list", { section: s }, function (ok, d) {
            if (wanted !== library.request) { if (ok) library.take(s, d.items); library.put("busy", s, undefined); return }
            library.put("busy", s, undefined)
            if (!ok) { library.put("failed", s, true); return }
            library.take(s, d.items)
            library.offline = d.traktUnavailable
            library.prefetch()
        })
    }
    function take(s, list) { if (!lists[s] || JSON.stringify(list) !== JSON.stringify(lists[s])) put("lists", s, list) }
    // the other tabs too, once the shown one is in: switching to one shows it at once
    function prefetch() {
        ["files", "watchlist", "history"].forEach(function (s) {
            if (s === library.section || library.lists[s] !== undefined) return
            var p = library.profileId
            Api.call("library.list", { section: s }, function (ok, d) {
                if (ok && p === library.profileId && library.lists[s] === undefined) library.put("lists", s, d.items)
            })
        })
    }
    function page() { return pages.itemAt(at) }
    function toTabs() { (history ? historyTab : files ? filesTab : watchlist).forceActiveFocus() }
    // gone from the watchlist before the answer: trakt can take a while. history keeps what was watched
    function removeLocal(rowId, item) {
        if (section !== "watchlist") return
        var key = item.kind + ":" + item.id
        put("lists", "watchlist", items.filter(function (x) { return x.kind + ":" + x.id !== key }))
    }
    onSectionChanged: load()
    onProfileIdChanged: { lists = {}; failed = {}; load() }
    onVisibleChanged: if (visible) Qt.callLater(load); else { glide.stop(); place = at }
    Component.onCompleted: {
        Api.call("library.status", {}, function (ok, d) { if (ok && d.files > 0 && !library.picked) library.section = "files" })
        ready = true; Qt.callLater(load)
    }

    readonly property bool up: visible ? Theme.pagesUp : Theme.lateUp
    function settle() { var p = page(); if (p) p.settle() }
    Segments {
        visible: library.up
        x: 20 * Theme.pt; y: Theme.headH + 8 * Theme.pt
        width: parent.width - 2 * x
        options: [{ id: "watchlist", label: qsTr("Watchlist") }, { id: "history", label: qsTr("History") }, { id: "files", label: library.filesName }]
        value: library.section
        place: library.place
        onPicked: function (s) { library.tab(s) }
    }
    Text {
        visible: !library.up
        x: Theme.margin; y: Theme.top(174)
        text: qsTr("Library")
        color: Theme.fg
        font { family: Theme.display; pixelSize: Theme.fs(52 * library.u); weight: Font.Bold }
    }
    Row {
        id: tabs
        visible: !library.up
        x: Theme.margin; y: Theme.top(260)
        spacing: 24 * library.u
        GlassButton {
            id: filesTab
            text: library.filesName
            primary: library.files
            onClicked: library.tab("files")
            KeyNavigation.right: watchlist
            Keys.onDownPressed: library.page().enter()
            Keys.onUpPressed: library.upFromTop()
        }
        GlassButton {
            id: watchlist
            text: qsTr("Watchlist")
            primary: !library.history && !library.files
            focus: true
            onClicked: library.tab("watchlist")
            KeyNavigation.left: filesTab
            KeyNavigation.right: historyTab
            Keys.onDownPressed: library.page().enter()
            Keys.onUpPressed: library.upFromTop()
        }
        GlassButton {
            id: historyTab
            text: qsTr("History")
            primary: library.history
            onClicked: library.tab("history")
            KeyNavigation.left: watchlist
            Keys.onDownPressed: library.page().enter()
            Keys.onUpPressed: library.upFromTop()
        }
    }
    Text {
        visible: !library.up
        anchors { right: parent.right; rightMargin: Theme.sideMargin; verticalCenter: tabs.verticalCenter }
        text: library.offline ? qsTr("Trakt is unavailable · showing saved titles") : library.history ? qsTr("Recently watched") : ""
        color: Theme.fg3
        font { family: Theme.text; pixelSize: Theme.fs(23 * library.u) }
    }
    // off the grid (the tabs) the wheel still moves it
    function wheelScroll(w) { page().wheelScroll(w) }
    // the pages side by side: a finger slides from tab to tab, the capsule (upright) goes along
    Repeater {
        id: pages
        model: library.order
        LibraryPage {
            required property string modelData
            required property int index
            host: library
            section: modelData
            width: library.width; height: library.height
            x: (index - library.place) * width
            visible: Math.abs(index - library.place) < 0.999
            live: visible || (library.visible && Theme.touch && !Theme.lowMemory)
            enabled: index === library.at
        }
    }
    DragHandler {
        id: swipe
        property real from: 0
        property real speed: 0
        target: null
        yAxis.enabled: false
        acceptedDevices: PointerDevice.TouchScreen
        // a sheet over the page: a swipe there is theirs
        enabled: library.visible && Theme.shields === 0
        onActiveChanged: {
            if (active) { glide.stop(); from = library.place; speed = 0; return }
            // a flick goes on to the next one, a slow pull past the middle too
            var k = library.at, d = library.place - k
            if (Math.abs(speed) > 300 * Theme.pt ? speed * d < 0 : Math.abs(d) > 0.5) k += d > 0 ? 1 : -1
            k = Math.max(0, Math.min(library.order.length - 1, k))
            glide.to = k
            glide.start()
            if (k !== library.at) { Desktop.haptic("select"); library.tab(library.order[k]) }
        }
        onCentroidChanged: if (active) speed = centroid.velocity.x
        onActiveTranslationChanged: {
            if (!active) return
            var p = from - activeTranslation.x / library.width, n = library.order.length - 1
            // past the ends it gives a little
            library.place = p < 0 ? p * 0.3 : p > n ? n + (p - n) * 0.3 : p
        }
    }
    KeyHint {
        anchors { right: optionsHint.left; rightMargin: 36 * library.u; verticalCenter: optionsHint.verticalCenter }
        visible: optionsHint.visible && Theme.padHints
        key: "PLAYPAUSE"; label: qsTr("Play"); u: library.u * 0.82
    }
    KeyHint {
        id: optionsHint
        anchors { right: parent.right; rightMargin: Theme.sideMargin; top: parent.top; topMargin: Theme.top(190) }
        visible: !!library.page() && library.page().gridFocus && library.items.length > 0 && !library.up
        key: "MENU"; label: qsTr("Options"); pointLabel: Desktop.phone ? "" : Qt.platform.os === "android" ? qsTr("Hold an item for options") : qsTr("Right-click for options"); pad: Remote.inputKind === "pad"; u: library.u * 0.82
    }
}
