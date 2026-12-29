import QtQuick

// one of the library's tabs: its covers in a grid, their places while it loads, a word when there are none
FocusScope {
    id: page
    required property var host
    required property string section
    // near enough to be seen (or swiped to): the others hold nothing
    property bool live: false
    readonly property var want: live ? host.lists[section] : undefined
    property var items: []
    readonly property bool history: section === "history"
    readonly property bool files: section === "files"
    readonly property bool busy: !!host.busy[section]
    readonly property bool failed: !!host.failed[section]
    readonly property bool known: host.lists[section] !== undefined
    readonly property bool gridFocus: grid.activeFocus
    readonly property real u: Theme.u
    readonly property bool up: host.up

    // a new list resets the view: the focus stays where it was, or goes up to the tabs
    onWantChanged: {
        var list = want || []
        if (!list.length && !items.length) return
        var i = grid.currentIndex
        items = list
        if (list.length) {
            grid.currentIndex = Math.max(0, Math.min(i, list.length - 1))
            grid.positionViewAtIndex(grid.currentIndex, GridView.Contain)
        } else if (grid.activeFocus) host.toTabs()
    }
    function settle() { grid.forceLayout() }
    function enter() {
        if (items.length) grid.forceActiveFocus()
        else if (none.visible && none.action) none.button.forceActiveFocus()
    }
    function wheelScroll(w) { gridWheel.scroll(w) }
    ListWheel { id: gridWheel; view: grid; cards: true }
    GridView {
        id: grid
        focus: true
        // upright: three covers across, their names under them, on under the tab bar. as large as on its side
        // (nothing decodes again as the phone turns)
        readonly property real third: Math.floor((parent.width - 28 * Theme.pt) / 3)
        readonly property real cellW: page.up ? third : page.history ? 440 * page.u : 254 * page.u
        readonly property real inset: page.up ? Math.max(4 * Theme.pt, (third - 214 * page.u) / 2) : 20 * page.u
        readonly property real linesH: page.history ? 74 * page.u : 44 * page.u
        readonly property real artW: cellW - 2 * inset
        x: page.up ? 14 * Theme.pt : Theme.margin - inset; y: page.up ? Theme.headH + 62 * Theme.pt : Theme.top(380)
        width: page.up ? parent.width - 2 * x : parent.width - x - (Theme.sideMargin - inset)
        height: parent.height - y - (page.up ? 0 : 40 * page.u)
        bottomMargin: page.up ? Theme.barH + 8 * Theme.pt : 0
        cellWidth: cellW
        cellHeight: page.up ? artW * 1.5 + linesH + 14 * Theme.pt : page.history ? 370 * page.u : 380 * page.u
        clip: true
        // a count: cards read their item by index, the view isn't rebuilt from a copied array
        model: page.items.length
        keyNavigationEnabled: true
        cacheBuffer: Math.max(0, height)
        delegate: Item {
            required property int index
            readonly property var modelData: page.items[index] || ({})
            width: grid.cellWidth; height: grid.cellHeight
            Card {
                id: card
                x: grid.inset; y: grid.inset
                posterW: grid.artW; wideW: grid.artW
                named: page.up
                up: page.up
                media: modelData
                style: page.history && !page.up ? "landscape" : "poster"
                linesAt: page.up ? grid.linesH : 0
                // clearing a title's progress here counts it down like the rows do
                undoable: page.history
                focused: parent.GridView.isCurrentItem && (grid.activeFocus || page.host.menuItem === modelData)
            }
        }
        Keys.onUpPressed: function (e) {
            if (currentIndex < Math.floor(width / cellWidth)) page.host.toTabs()
            else moveCurrentIndexUp()
        }
        // ok on one counting down keeps it
        function activate() {
            var it = page.items[currentIndex]
            if (page.history && win.removalOf(it)) win.undoRemoval(it); else page.host.open(it)
        }
        Keys.onPressed: function (e) {
            if (Theme.skip(e, grid, Math.max(1, Math.floor(height / cellHeight)) * Math.max(1, Math.floor(width / cellWidth)))) return
            if (!Theme.playKey(e) || currentIndex < 0) return
            e.accepted = true
            if (page.files || page.history && win.removalOf(page.items[currentIndex])) activate(); else win.playItem(page.items[currentIndex])
        }
        Keys.onReturnPressed: if (currentIndex >= 0) activate()
        Keys.onEnterPressed: if (currentIndex >= 0) activate()
        Keys.onMenuPressed: function (event) {
            if (!currentItem || page.files) { event.accepted = false; return }
            var w = grid.artW
            var h = page.history && !page.up ? w * 9 / 16 : w * 1.5
            var p = currentItem.mapToItem(null, grid.inset - w * 0.05, grid.inset - h * 0.05)
            page.host.menu(page.items[currentIndex], "library", Qt.rect(p.x, p.y, w * 1.1, h * 1.1))
        }
    }
    // loading with nothing to show yet: placeholder cards where the grid will be
    Item {
        id: placeholders
        anchors.fill: grid
        clip: true
        visible: opacity > 0
        // (a tab seen before, empty or not, never gets them)
        opacity: !page.known && !page.failed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 140 } }
        readonly property int cols: Math.max(1, Math.floor(width / grid.cellWidth))
        Repeater {
            model: page.live && !page.known ? placeholders.cols * Math.ceil(placeholders.height / grid.cellHeight) : 0
            Skeleton {
                required property int index
                x: (index % placeholders.cols) * grid.cellWidth + grid.inset
                y: Math.floor(index / placeholders.cols) * grid.cellHeight + grid.inset
                style: page.history && !page.up ? "landscape" : "poster"
                cardW: grid.artW
            }
        }
    }
    Empty {
        id: none
        visible: page.live && page.items.length === 0 && (page.failed || page.known)
        anchors.horizontalCenter: parent.horizontalCenter
        // the middle of what's free, a little up
        y: grid.y + Math.max(0, (page.height - grid.y - (page.up ? Theme.barH : 0) - height) * 0.42)
        symbol: page.failed ? "warning" : page.history ? "clock" : page.files ? "folder" : "books"
        title: page.failed ? qsTr("Couldn't load Library") : page.history ? qsTr("Nothing watched yet")
             : page.files ? (Theme.android ? Theme.dev(qsTr("No videos from this device yet")) : qsTr("No videos from this PC yet")) : qsTr("Your watchlist is empty")
        detail: page.failed ? "" : page.history ? qsTr("What you watch shows up here.")
              : page.files ? qsTr("Pick the folders your movies and shows are in.") : qsTr("Open a title's options and choose Add to Library to keep it here.")
        action: page.failed ? qsTr("Try again") : page.files ? qsTr("Choose Folders") : ""
        onActed: if (page.failed) page.host.load(); else win.openSettings("sources")
        button.Keys.onUpPressed: page.host.toTabs()
    }
}
