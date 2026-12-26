import QtQuick

// a row of home, movies or shows opened as a list (upright): a cover on the left, its lines beside it, like
// the episodes of a show. it grows out of the row: the covers that were in view go to their places in the
// list, the rest comes in under them
FocusScope {
    id: ul
    property var host
    property string rowId: ""
    property string title: ""
    // key -> where its cover was in the row
    property var from: ({})
    // the row's own cover size: nothing decodes again on the way
    property real rowW: 130 * pt
    readonly property real pt: Theme.pt
    readonly property var items: (host.version, host.cache[rowId] || [])
    readonly property real scrolled: (list.contentY - list.originY) / pt
    // 0 in the row, 1 the list
    property real k: 0
    // they go back to the row (the list at its top). scrolled on, it slides out to the right like a page
    property bool flies: true
    property bool closing: false
    signal gone()
    function keyOf(it) { return it ? [it.kind, it.id, it.show, it.season, it.episode].join(":") : "" }

    Component.onCompleted: { k = 0; way.to = 1; way.start(); list.forceActiveFocus() }
    function close() {
        if (closing) return
        closing = true
        list.cancelFlick()
        flies = k < 1 || scrolled < 40
        way.stop()
        way.to = 0
        way.duration = 380
        way.start()
    }
    NumberAnimation {
        id: way
        target: ul; property: "k"
        duration: 460
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1]
        onFinished: if (ul.closing) ul.gone()
    }
    // its last title went
    onItemsChanged: if (!items.length) close()

    x: flies ? 0 : (1 - k) * width
    enabled: !closing
    // the page under it gets no touches
    MouseArea { anchors.fill: parent; hoverEnabled: true }
    Rectangle {
        anchors.fill: parent
        opacity: ul.flies ? Math.min(1, ul.k * 1.25) : 1
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.duskTop }
            GradientStop { position: 1; color: Theme.duskEnd }
        }
    }
    PageWheel { id: wheel; view: list }
    function wheelScroll(w) { wheel.scroll(w) }
    ListView {
        id: list
        anchors.fill: parent
        focus: true
        model: ul.items.length
        spacing: 16 * ul.pt
        boundsBehavior: Flickable.DragOverBounds
        highlightFollowsCurrentItem: true
        highlightMoveDuration: 220
        highlightRangeMode: Input.pointing ? ListView.NoHighlightRange : ListView.ApplyRange
        preferredHighlightBegin: Theme.headH + 12 * ul.pt
        preferredHighlightEnd: height - Theme.barH - 12 * ul.pt
        cacheBuffer: (Theme.lowMemory ? 0.4 : 1) * height
        readonly property real coverW: 88 * ul.pt
        header: Item { width: 1; height: Theme.headH + 12 * ul.pt }
        footer: Item {
            width: list.width
            readonly property bool more: (ul.host.version, !!ul.host.paging[ul.rowId] && ul.host.paging[ul.rowId].more)
            height: Theme.barH + (more ? 76 : 16) * ul.pt
            Spinner {
                visible: parent.more
                running: visible && list.atYEnd
                y: 16 * ul.pt
                anchors.horizontalCenter: parent.horizontalCenter
                width: 30 * ul.pt; height: width
                color: Theme.fg2
            }
        }
        readonly property bool nearEnd: contentY + height > originY + contentHeight - 6 * 148 * ul.pt
        onNearEndChanged: if (nearEnd) ul.host.loadMore(ul.rowId)
        onCountChanged: if (nearEnd) Qt.callLater(function () { if (list.nearEnd) ul.host.loadMore(ul.rowId) })
        Keys.onReturnPressed: if (currentItem) currentItem.go()
        Keys.onMenuPressed: if (currentItem) currentItem.options()
        delegate: Item {
            id: line
            required property int index
            property var media: ul.items[index] || ({})
            readonly property var was: ul.flies ? ul.from[ul.keyOf(media)] || null : null
            readonly property real t: ul.flies ? 1 - ul.k : 0
            readonly property bool episode: media.kind === "episode"
            readonly property bool lit: ListView.isCurrentItem && list.activeFocus && !Theme.pointing
            width: list.width
            height: list.coverW * 1.5
            // the ones that were in the row over the others
            z: was ? 100 - index : 0
            opacity: was ? 1 : Math.max(0, 1 - t * 1.6)
            function go() {
                Desktop.haptic("soft")
                if (win.removalOf(media) && cover.undoable) { win.undoRemoval(media); return }
                if (ul.rowId === "upnext") ul.host.play(media); else ul.host.open(media)
            }
            function options() {
                var p = cover.mapToItem(null, 0, 0)
                ul.host.menu(media, ul.rowId, Qt.rect(p.x, p.y, list.coverW, list.coverW * 1.5))
            }
            Item {
                id: body
                width: parent.width
                height: parent.height
                transform: Translate { y: line.was ? 0 : line.t * 80 * ul.pt }
                Rectangle {
                    anchors { fill: parent; leftMargin: 10 * ul.pt; rightMargin: 10 * ul.pt; topMargin: -8 * ul.pt; bottomMargin: -8 * ul.pt }
                    radius: 18 * ul.pt
                    color: Qt.rgba(1, 1, 1, 0.12)
                    visible: line.lit
                }
                Card {
                    id: cover
                    readonly property real small: list.coverW / posterW
                    enabled: false
                    media: line.media
                    style: "poster"
                    up: true
                    posterW: ul.rowW
                    turnKey: ""
                    undoable: ["upnext", "continue", "continue-movie", "recent"].indexOf(ul.rowId) >= 0
                    transformOrigin: Item.TopLeft
                    scale: line.was ? small + (line.was.width / posterW - small) * line.t : small
                    x: 20 * ul.pt + (line.was ? (line.was.x - 20 * ul.pt) * line.t : 0)
                    y: line.was ? (line.was.y - (line.y - list.contentY)) * line.t : 0
                }
                Column {
                    x: 20 * ul.pt + list.coverW + 14 * ul.pt + (line.was ? line.t * 30 * ul.pt : 0)
                    y: 2 * ul.pt
                    width: parent.width - x - 20 * ul.pt
                    spacing: 4 * ul.pt
                    opacity: line.was ? Math.max(0, 1 - line.t * 1.6) : 1
                    Text {
                        width: parent.width
                        text: (line.episode ? line.media.showTitle || line.media.title : line.media.title) || ""
                        color: Theme.fg
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        font { family: Theme.display; pixelSize: 17 * ul.pt; weight: Font.DemiBold }
                    }
                    Text {
                        width: parent.width
                        visible: line.episode
                        text: line.episode ? "S" + line.media.season + " · E" + line.media.episode + (line.media.episodeTitle ? "  " + line.media.episodeTitle : "") : ""
                        color: Theme.fg
                        elide: Text.ElideRight
                        font { family: Theme.text; pixelSize: 14 * ul.pt; weight: Font.Medium }
                    }
                    Text {
                        width: parent.width
                        visible: text !== ""
                        text: [line.media.year || "", line.media.runtime > 0 ? Theme.runtime(line.media.runtime) : "", line.media.rating > 0 ? "★ " + line.media.rating.toFixed(1) : ""].filter(function (x) { return x !== "" }).join("  ·  ")
                        color: Theme.fg3
                        elide: Text.ElideRight
                        font { family: Theme.text; pixelSize: 13 * ul.pt }
                    }
                    Text {
                        width: parent.width
                        visible: text !== ""
                        text: line.media.overview || ""
                        color: Theme.fg2
                        wrapMode: Text.WordWrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        font { family: Theme.text; pixelSize: 13 * ul.pt }
                    }
                }
                Pointer {
                    okKey: false; takesFocus: false; menuOnHold: true; holdMenuKey: false
                    onTapped: line.go()
                    onHeld: line.options()
                }
            }
        }
    }
}
