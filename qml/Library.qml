import QtQuick

// library: the videos on this pc, the watchlist (noonix tv + trakt) and what was watched, in a grid

FocusScope {
    id: library
    property int profileId: 0
    property string section: "watchlist"
    property var items: []
    property var menuItem: null
    property bool busy: false
    property bool failed: false
    property bool offline: false
    property int request: 0
    property bool ready: false
    // each tab's last list: switching back shows it at once (no placeholders), then it refreshes
    property var cache: ({})
    readonly property real u: Theme.u
    readonly property bool history: section === "history"
    readonly property bool files: section === "files"
    // a library with videos opens on them, until a tab is picked
    property bool picked: false
    function tab(s) { picked = true; section = s }
    signal open(var item)
    signal menu(var item, string rowId, rect at)
    signal upFromTop()

    function load() {
        if (!ready) return
        var wanted = ++request, s = section
        busy = true; failed = false; offline = false
        Api.call("library.list", { section: s }, function (ok, d) {
            if (ok) library.cache[s] = d.items
            if (wanted !== library.request) return
            library.busy = false
            library.failed = !ok
            if (ok) {
                if (JSON.stringify(d.items) !== JSON.stringify(library.items)) library.setItems(d.items)
                library.offline = d.traktUnavailable
                library.prefetch()
            }
        })
    }
    // the other tabs too, once the shown one is in: switching to one shows it at once
    function prefetch() {
        ["files", "watchlist", "history"].forEach(function (s) {
            if (s === library.section || library.cache[s] !== undefined) return
            var p = library.profileId
            Api.call("library.list", { section: s }, function (ok, d) {
                if (ok && p === library.profileId && library.cache[s] === undefined) library.cache[s] = d.items
            })
        })
    }
    // a new list resets the view: the focus stays where it was, or goes up to the tabs
    function setItems(list) {
        var i = grid.currentIndex
        items = list
        if (list.length) {
            grid.currentIndex = Math.max(0, Math.min(i, list.length - 1))
            grid.positionViewAtIndex(grid.currentIndex, GridView.Contain)
        } else if (grid.activeFocus) {
            (library.history ? historyTab : library.files ? filesTab : watchlist).forceActiveFocus()
        }
    }
    // gone from the watchlist before the answer: trakt can take a while. history keeps what was watched
    function removeLocal(rowId, item) {
        if (section !== "watchlist") return
        var key = item.kind + ":" + item.id
        setItems(items.filter(function (x) { return x.kind + ":" + x.id !== key }))
        cache[section] = items
    }
    onSectionChanged: { items = cache[section] || []; load() }
    onProfileIdChanged: { cache = {}; items = []; load() }
    onVisibleChanged: if (visible) Qt.callLater(load)
    Component.onCompleted: {
        Api.call("library.status", {}, function (ok, d) { if (ok && d.files > 0 && !library.picked) library.section = "files" })
        ready = true; Qt.callLater(load)
    }

    readonly property bool up: visible ? Theme.pagesUp : Theme.lateUp
    function settle() { grid.forceLayout() }
    Segments {
        visible: library.up
        x: 20 * Theme.pt; y: Theme.headH + 8 * Theme.pt
        width: parent.width - 2 * x
        options: [{ id: "watchlist", label: qsTr("Watchlist") }, { id: "history", label: qsTr("History") }, { id: "files", label: (Theme.android ? Theme.dev(qsTr("On This Device")) : qsTr("On This PC")) }]
        value: library.section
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
            text: (Theme.android ? Theme.dev(qsTr("On This Device")) : qsTr("On This PC"))
            primary: library.files
            onClicked: library.tab("files")
            KeyNavigation.right: watchlist
            Keys.onDownPressed: if (library.items.length) grid.forceActiveFocus(); else if (library.failed) retry.forceActiveFocus()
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
            Keys.onDownPressed: if (library.items.length) grid.forceActiveFocus(); else if (library.failed) retry.forceActiveFocus()
            Keys.onUpPressed: library.upFromTop()
        }
        GlassButton {
            id: historyTab
            text: qsTr("History")
            primary: library.history
            onClicked: library.tab("history")
            KeyNavigation.left: watchlist
            Keys.onDownPressed: if (library.items.length) grid.forceActiveFocus(); else if (library.failed) retry.forceActiveFocus()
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
    function wheelScroll(w) { gridWheel.scroll(w) }
    ListWheel { id: gridWheel; view: grid; cards: true }
    GridView {
        id: grid
        // upright: three covers across, their names under them, on under the tab bar. as large as on its side
        // (nothing decodes again as the phone turns)
        readonly property real third: Math.floor((parent.width - 28 * Theme.pt) / 3)
        readonly property real cellW: library.up ? third : library.history ? 440 * library.u : 254 * library.u
        readonly property real inset: library.up ? Math.max(4 * Theme.pt, (third - 214 * library.u) / 2) : 20 * library.u
        readonly property real linesH: library.history ? 74 * library.u : 44 * library.u
        readonly property real artW: cellW - 2 * inset
        x: library.up ? 14 * Theme.pt : Theme.margin - inset; y: library.up ? Theme.headH + 62 * Theme.pt : Theme.top(380)
        width: library.up ? parent.width - 2 * x : parent.width - x - (Theme.sideMargin - inset)
        height: parent.height - y - (library.up ? 0 : 40 * library.u)
        bottomMargin: library.up ? Theme.barH + 8 * Theme.pt : 0
        cellWidth: cellW
        cellHeight: library.up ? artW * 1.5 + linesH + 14 * Theme.pt : library.history ? 370 * library.u : 380 * library.u
        clip: true
        // a count: cards read their item by index, the view isn't rebuilt from a copied array
        model: library.items.length
        keyNavigationEnabled: true
        cacheBuffer: height
        delegate: Item {
            required property int index
            readonly property var modelData: library.items[index] || ({})
            width: grid.cellWidth; height: grid.cellHeight
            Card {
                id: card
                x: grid.inset; y: grid.inset
                posterW: grid.artW; wideW: grid.artW
                named: library.up
                up: library.up
                media: modelData
                style: library.history && !library.up ? "landscape" : "poster"
                linesAt: library.up ? grid.linesH : 0
                // clearing a title's progress here counts it down like the rows do
                undoable: library.history
                focused: parent.GridView.isCurrentItem && (grid.activeFocus || library.menuItem === modelData)
            }
        }
        Keys.onUpPressed: function (e) {
            if (currentIndex < Math.floor(width / cellWidth)) (library.history ? historyTab : library.files ? filesTab : watchlist).forceActiveFocus()
            else moveCurrentIndexUp()
        }
        // ok on one counting down keeps it
        function activate() {
            var it = library.items[currentIndex]
            if (library.history && win.removalOf(it)) win.undoRemoval(it); else library.open(it)
        }
        Keys.onPressed: function (e) {
            if (Theme.skip(e, grid, Math.max(1, Math.floor(height / cellHeight)) * Math.max(1, Math.floor(width / cellWidth)))) return
            if (!Theme.playKey(e) || currentIndex < 0) return
            e.accepted = true
            if (library.files || library.history && win.removalOf(library.items[currentIndex])) activate(); else win.playItem(library.items[currentIndex])
        }
        Keys.onReturnPressed: if (currentIndex >= 0) activate()
        Keys.onEnterPressed: if (currentIndex >= 0) activate()
        Keys.onMenuPressed: function (event) {
            if (!currentItem || library.files) { event.accepted = false; return }
            var w = grid.artW
            var h = library.history && !library.up ? w * 9 / 16 : w * 1.5
            var p = currentItem.mapToItem(null, grid.inset - w * 0.05, grid.inset - h * 0.05)
            library.menu(library.items[currentIndex], "library", Qt.rect(p.x, p.y, w * 1.1, h * 1.1))
        }
    }
    // loading with nothing to show yet: placeholder cards where the grid will be
    Item {
        id: placeholders
        anchors.fill: grid
        clip: true
        visible: opacity > 0
        // (a tab seen before, empty or not, never gets them)
        opacity: library.busy && library.items.length === 0 && library.cache[library.section] === undefined ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 140 } }
        readonly property int cols: Math.max(1, Math.floor(width / grid.cellWidth))
        Repeater {
            model: placeholders.cols * Math.ceil(placeholders.height / grid.cellHeight)
            Skeleton {
                required property int index
                x: (index % placeholders.cols) * grid.cellWidth + grid.inset
                y: Math.floor(index / placeholders.cols) * grid.cellHeight + grid.inset
                style: library.history && !library.up ? "landscape" : "poster"
                cardW: grid.artW
            }
        }
    }
    Column {
        visible: library.items.length === 0 && (!library.busy || library.cache[library.section] !== undefined)
        anchors { horizontalCenter: parent.horizontalCenter; top: grid.top; topMargin: 100 * library.u }
        spacing: 28 * library.u
        width: library.width - 2 * Theme.margin
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, parent.width); wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
            text: library.failed ? qsTr("Couldn't load Library")
                : library.history ? qsTr("Your watched movies and episodes will appear here")
                : library.files ? (Theme.android ? Theme.dev(qsTr("No videos from this device yet")) : qsTr("No videos from this PC yet")) : qsTr("Save something for later")
            color: Theme.fg2
            font { family: Theme.display; pixelSize: Theme.fs(32 * library.u); weight: Font.Medium }
        }
        Text {
            visible: !library.failed && !library.history
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, parent.width); wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
            text: library.files ? qsTr("Add the folders your movies and shows are in: Settings › Sources") : qsTr("Open a title's options and choose Add to Library")
            color: Theme.fg3
            font { family: Theme.text; pixelSize: Theme.fs(24 * library.u) }
        }
        GlassButton {
            id: retry
            visible: library.failed
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Try again")
            onClicked: library.load()
            Keys.onUpPressed: (library.history ? historyTab : library.files ? filesTab : watchlist).forceActiveFocus()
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
        visible: grid.activeFocus && library.items.length > 0 && !library.up
        key: "MENU"; label: qsTr("Options"); pointLabel: Desktop.phone ? "" : Qt.platform.os === "android" ? qsTr("Hold an item for options") : qsTr("Right-click for options"); pad: Remote.inputKind === "pad"; u: library.u * 0.82
    }
}
