import QtQuick

// home, movies and shows on a phone held upright: the first title as a tall card, then the rows sideways.
// the lists, their paging and the titles' details are Home's
Item {
    id: uh
    property var host
    readonly property real pt: Theme.pt
    // as the list opens the header keeps the page's shade until the list's own ground is solid
    readonly property real paged: (list.contentY - list.originY) / pt
    readonly property real scrolled: opened.item && !opened.item.closing
        ? Math.max(opened.item.scrolled, paged * (1 - Math.min(1, opened.item.k * 1.25))) : paged
    // a row opened as a list
    readonly property string listTitle: opened.item && !opened.item.closing ? opened.item.title : ""
    property Item listed: null
    function openList(id, title, row) {
        if (opened.active) return
        wheel.stop(); glide.stop(); list.cancelFlick()
        var places = row.places(uh)
        opened.setSource("UprightList.qml", { host: uh.host, rowId: id, title: title, from: places, rowW: row.cardW })
        opened.active = true
        listed = row
    }
    // back closes it (true: it was open)
    function closeList() {
        if (!opened.item || opened.item.closing) return false
        opened.item.close()
        return true
    }
    function dropList() { opened.active = false; listed = null }
    // another tab: the page comes back as it was
    Connections { target: win; function onPageChanged() { uh.dropList() } }
    readonly property var leadRow: host.shown.length ? host.shown[0] : null
    readonly property var lead: (host.version, leadRow && host.cache[leadRow.id] ? host.cache[leadRow.id][0] || null : null)
    onLeadChanged: if (lead) host.prefetch(lead)
    Component.onCompleted: if (lead) host.prefetch(lead)
    function rowOf(id) {
        for (var i = 0; i < host.shown.length; ++i) if (host.shown[i].id === id) return list.itemAtIndex(i)
        return null
    }
    PageWheel { id: wheel; view: list }
    function wheelScroll(w) { if (opened.item) opened.item.wheelScroll(w); else wheel.scroll(w) }
    function toTop() { if (closeList()) return; wheel.stop(); glide.restart() }
    NumberAnimation { id: glide; target: list; property: "contentY"; to: list.originY; duration: 380; easing.type: Easing.OutCubic }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.duskTop }
            GradientStop { position: 1; color: Theme.duskEnd }
        }
    }
    ListView {
        id: list
        anchors.fill: parent
        focus: true
        // the rows change under it (something watched, a row emptied): it stays where it was
        model: uh.host.shown
        property real keepY: 0
        // moved by a hand (or the wheel, or a tap on the tab): that's the place to keep
        onContentYChanged: if (moving || wheel.running || glide.running) keepY = contentY - originY
        // the hero's height settling: the top stays the top
        onOriginYChanged: if (!moving && keepY < 1) Qt.callLater(function () { if (!list.moving && list.keepY < 1) list.contentY = list.originY })
        onModelChanged: Qt.callLater(function () { list.contentY = list.originY + Math.min(list.keepY, Math.max(0, list.contentHeight - list.height)) })
        spacing: 10 * uh.pt
        cacheBuffer: (Theme.lowMemory ? 0.6 : 2) * height
        boundsBehavior: Flickable.DragOverBounds
        highlightFollowsCurrentItem: false
        header: Item {
            width: list.width
            height: Theme.headH + 8 * uh.pt + hero.height + 26 * uh.pt
            UprightHero {
                id: hero
                x: 20 * uh.pt
                y: Theme.headH + 8 * uh.pt
                width: parent.width - 2 * x
                height: Math.min(uh.height * 0.5, width * 1.25)
                item: uh.lead
                rowId: uh.leadRow ? uh.leadRow.id : ""
                details: (uh.host.detailsVersion, uh.host.details[uh.host.keyOf(uh.lead)] || null)
                onOpen: uh.host.open(uh.lead)
                onPlay: uh.host.play(uh.lead)
                onMenu: function (at) { uh.host.menu(uh.lead, rowId, at) }
            }
        }
        footer: Item { width: 1; height: Theme.barH + 16 * uh.pt }
        delegate: MediaRow {
            required property var modelData
            required property int index
            up: true
            width: list.width
            rowId: modelData.id
            optionsEnabled: true
            menuItem: uh.host.menuItem
            title: Theme.dev(qsTranslate("core", modelData.title))
            style: modelData.style
            items: (uh.host.version, uh.host.cache[modelData.id] || [])
            loading: (uh.host.version, uh.host.cache[modelData.id] === undefined)
            more: (uh.host.version, !!uh.host.paging[modelData.id] && uh.host.paging[modelData.id].more)
            onNeedMore: uh.host.loadMore(modelData.id)
            Component.onCompleted: if (uh.host.cache[modelData.id] === undefined) uh.host.loadRow(modelData.id)
            onActivated: function (item) { if (modelData.id === "upnext") uh.host.play(item); else uh.host.open(item) }
            onMenu: function (item, index, at) { uh.host.menu(item, modelData.id, at) }
            expands: true
            onExpand: uh.openList(modelData.id, title, this)
            // its covers are on their way to the list (or back). the rest of the row stays under the list, so
            // its name and button are there as it leaves
            flown: uh.listed === this && opened.item !== null && opened.item.flies ? opened.item.from : null
        }
    }
    Loader {
        id: opened
        anchors.fill: parent
        active: false
        Connections { target: opened.item; ignoreUnknownSignals: true; function onGone() { uh.dropList() } }
    }
}
