import QtQuick

// a titled horizontal row; the focus rests on the 2nd slot (3rd for posters) and the row
// slides under it, so what came before stays in view
FocusScope {
    id: row
    property string rowId: ""
    property string title: ""
    property string style: "poster"
    property var items: []
    property bool loading: false
    property bool optionsEnabled: false
    property var menuItem: null
    // a row that loads on (catalog rows, a page at a time): a spinner after the last card while there's more
    property bool more: false
    signal needMore()
    // upright: the whole row as a list, from the button by its name
    property bool expands: false
    signal expand()
    // the covers on their way to the list or back (what places() gave), null: none
    property var flown: null
    // where its covers are in `to`, by title (the list grows out of them)
    function places(to) {
        var out = {}
        for (var i = 0; i < cards.count; ++i) {
            var c = list.itemAtIndex(i)
            if (!c) continue
            var p = c.mapToItem(to, 0, 0)
            if (p.x < row.width && p.x + c.width > 0) out[keyOf(c.media)] = Qt.rect(p.x, p.y, c.width, c.artH)
        }
        return out
    }
    readonly property bool nearEnd: more && items.length > 0 && (list.currentIndex >= items.length - 4
        || list.contentX + list.width >= list.originX + list.contentWidth - 3 * (cardW + list.spacing))
    onNearEndChanged: if (nearEnd) needMore()
    property alias currentIndex: list.currentIndex
    readonly property bool moving: list.moving
    readonly property var current: items.length ? items[Math.min(list.currentIndex, items.length - 1)] : null
    readonly property real u: Theme.u
    // a poster's width on the 1080 grid (search's two rows draw them smaller)
    // upright: about 2.6 posters across, or a wide card and a piece of the next one
    property bool up: false
    readonly property real side: up ? 20 * Theme.pt : Theme.marginL
    // the camera's side comes in after a turn: the cards move with the margin, not under the rail
    property real hadSide: side
    onSideChanged: {
        var d = side - hadSide
        hadSide = side
        if (Desktop.upright && d) list.contentX = Math.max(list.originX - side, list.contentX - d)
    }
    readonly property real sideR: up ? side : Theme.sideMarginL
    property real posterW: up ? (width - 2 * side - 24 * Theme.pt) / 2.6 / u : 214
    // names under the posters
    readonly property bool named: up
    // upright every row is covers, an episode's too (its show's cover, the episode under it)
    readonly property string look: up ? "poster" : style
    readonly property bool episodes: up && items.length > 0 && items[0].kind === "episode"
    readonly property real linesH: !named ? 0 : episodes ? 74 * u : 44 * u
    // how far the row fades out at its right end (0: none) while there's more to the right
    property real fadeEnd: 0
    readonly property real cardH: look === "poster" ? posterW * u * 1.5 + linesH : 400 * u * 9 / 16 + 92 * u
    readonly property real cardW: (look === "poster" ? posterW : 400) * u
    readonly property int restSlot: look === "poster" ? 2 : 1
    // a hair too wide for the screen (4 landscape cards): the margin gives way, the row stays put
    readonly property real overrun: items.length * (cardW + list.spacing) - list.spacing + side + sideR - width
    readonly property real slack: overrun > 0 && overrun < side / 2 ? overrun : 0
    // first card left in view: the rest slot, or less once the row has hit its end
    // (the mouse doesn't scroll the row: then it's where the row really is)
    readonly property int firstShown: {
        var step = cardW + list.spacing
        if (Input.pointing || wheel.heldAt >= 0) return Math.round((list.contentX - list.originX + list.leftMargin) / step)
        return Math.min(list.currentIndex - restSlot, Math.ceil(Math.max(0, overrun - slack) / step - 0.01))
    }
    // a new list (a removal, an undo, a refresh) keeps the focus on the same title, else the same spot
    property string keepKey: ""
    property int keepIndex: 0
    property bool restoring: false
    function keyOf(it) { return it ? [it.kind, it.id, it.show, it.season, it.episode].join(":") : "" }
    // the model holds keys only, cards read their item from byKey (a js array as the model goes
    // through qvariant maps for every card, and that churn wakes the gc mid-scroll). changes go in as
    // inserts and removes, so a refresh rebuilds nothing and a removal is a real one: the view keeps
    // what's on screen where it is when the title left from outside it
    ListModel { id: cards }
    property var byKey: ({})
    function sync() {
        var m = byKey, want = [], used = {}, count = {}, i
        for (i = 0; i < items.length; ++i) {
            var k = keyOf(items[i]), n = count[k] || 0
            count[k] = n + 1
            var id = n ? k + "#" + n : k
            m[id] = items[i]
            want.push(id)
            used[id] = true
        }
        byKey = m
        if (!cards.count) {
            cards.append(want.map(function (x) { return { cardKey: x } }))
            return
        }
        for (i = cards.count - 1; i >= 0; --i) if (!used[cards.get(i).cardKey]) cards.remove(i)
        for (i = 0; i < want.length; ++i) {
            if (i < cards.count && cards.get(i).cardKey === want[i]) continue
            var from = -1
            for (var j = i + 1; j < cards.count && from < 0; ++j) if (cards.get(j).cardKey === want[i]) from = j
            if (from >= 0) cards.move(from, i, 1)
            else cards.insert(i, { cardKey: want[i] })
        }
    }
    onItemsChanged: {
        restoring = true
        sync()
        restore()
        // a page that brought nothing new: still at the end, ask on
        if (nearEnd) Qt.callLater(needMore)
    }
    Component.onCompleted: sync()
    // a narrower or wider row (search's keyboard column comes or goes): the cards settle back to
    // where the keys keep them
    onWidthChanged: if (!Input.pointing && items.length) Qt.callLater(settle)
    function settle() {
        var step = cardW + list.spacing, start = list.originX - list.leftMargin
        var end = Math.max(start, list.originX + list.contentWidth + list.rightMargin - list.width)
        list.contentX = Math.max(start, Math.min(end, start + (list.currentIndex - restSlot) * step))
    }
    // covers of another size (search with and without its keyboard): the same one stays first, whole
    property real hadStep: 0
    readonly property real cardStep: cardW + list.spacing
    onCardStepChanged: {
        var was = hadStep
        hadStep = cardStep
        if (!was || !items.length || Desktop.upright) return
        if (!Input.pointing) { Qt.callLater(settle); return }
        firstWas = Math.round((list.contentX - list.originX + list.leftMargin) / was)
        Qt.callLater(realign)
    }
    // by the card itself: the list guesses its origin anew while the covers change size
    property int firstWas: 0
    function realign() {
        list.forceLayout()
        list.positionViewAtIndex(Math.max(0, Math.min(items.length - 1, firstWas)), ListView.Beginning)
        var start = list.originX - list.leftMargin
        list.contentX = Math.max(start, Math.min(Math.max(start, list.originX + list.contentWidth + list.rightMargin - list.width), list.contentX - list.leftMargin))
    }
    // the next change is a removal: it animates (a refresh just changes)
    property bool sliding: false
    function slide() { sliding = true; slideEnd.restart() }
    Timer { id: slideEnd; interval: 700; onTriggered: row.sliding = false }
    // only the rows a removal is for
    readonly property bool undoable: ["upnext", "continue", "continue-movie", "recent"].indexOf(rowId) >= 0
    function restore() {
        var i = -1
        for (var k = 0; k < items.length && keepKey; ++k) if (keyOf(items[k]) === keepKey) { i = k; break }
        if (i < 0) i = Math.min(keepIndex, items.length - 1)
        if (i >= 0 && i !== list.currentIndex) {
            var d = list.highlightMoveDuration
            list.highlightMoveDuration = 0
            list.currentIndex = i
            list.highlightMoveDuration = d
        }
        restoring = false
        // a currentIndex set from here doesn't move the view (an unfocused row stayed at its start while
        // firstShown hid the cards before the rest slot): put the row where the keys would have it
        if (!Input.pointing && !sliding && items.length) Qt.callLater(settle)
        remember()
    }
    // a new list that isn't the old one changed (a new search): from its first title
    function fromStart() { keepKey = ""; keepIndex = 0 }
    function remember() { if (!restoring && items.length) { keepIndex = list.currentIndex; keepKey = keyOf(items[list.currentIndex]) } }
    // wide tiles under a finger: the first tap picks one (a ring, the page shows it), the next one is ok
    property bool picks: false
    // the keys rest here but nothing shows as selected (home going through titles by itself)
    property bool quiet: false
    property string pickedKey: ""
    signal pick(var item, string key)
    signal unpick()
    readonly property bool asks: picks && Theme.touch && look !== "poster"
    function tapped(it) {
        if (pickedKey === keyOf(it) || (undoable && win.removalOf(it))) { Desktop.haptic("soft"); activate(); return }
        Desktop.haptic("select")
        pick(it, keyOf(it))
        // half out at an edge: it comes in whole
        var c = list.currentItem
        if (!c) return
        var x = c.x - list.contentX, to = list.contentX
        if (x < side) to -= side - x
        else if (x + c.width > width - sideR) to += x + c.width - (width - sideR)
        intoView.to = Math.max(list.originX - list.leftMargin, Math.min(to, list.originX + list.contentWidth + list.rightMargin - list.width))
        if (Math.abs(intoView.to - list.contentX) > 1) intoView.restart()
    }
    NumberAnimation { id: intoView; target: list; property: "contentX"; duration: 260; easing.type: Easing.OutCubic }
    // swiped out of sight: it isn't picked any more
    onMovingChanged: {
        if (moving) { intoView.stop(); return }
        if (!pickedKey) return
        var c = list.currentItem
        if (!c || c.x + c.width / 2 < list.contentX || c.x + c.width / 2 > list.contentX + width) unpick()
    }
    signal activated(var item)
    property bool okPlays: false             // ok on a card plays it (up next)
    function activate() {
        if (!row.current) return
        var rec = row.undoable ? win.removalOf(row.current) : null
        if (rec) { if (!rec.done) win.undoRemoval(row.current); return }
        row.activated(row.current)
    }
    signal menu(var item, int index, rect at)

    // the focused card grows 10 %: leave it room under the title (less on a short screen: the
    // cards' lines come first there, but the grown art still never touches the title)
    readonly property real gap: up ? 10 * Theme.pt : Theme.short ? (look === "poster" ? cardH : cardW * 9 / 16) * 0.05 + 14 * u : 40 * u
    height: header.height + gap + cardH + (up ? 6 * Theme.pt : 30 * u)

    Text {
        id: header
        x: row.side
        text: row.title
        color: row.activeFocus && !row.quiet || row.up ? Theme.fg : Theme.fg2
        font { family: Theme.display; pixelSize: row.up ? 20 * Theme.pt : 31 * row.u; weight: row.up ? Font.Bold : Font.DemiBold }
        Behavior on color { ColorAnimation { duration: 180 } }
    }
    Item {
        visible: row.up && row.expands && row.items.length > 2
        x: header.x + header.width
        anchors.verticalCenter: header.verticalCenter
        width: 48 * Theme.pt; height: 44 * Theme.pt
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Show as a list")
        Rectangle {
            anchors.centerIn: parent
            width: 28 * Theme.pt; height: width; radius: width / 2
            color: Qt.rgba(1, 1, 1, 0.12)
            Symbol { anchors.centerIn: parent; width: 16 * Theme.pt; height: width; name: "chevronright"; rotation: 90; weight: 2.8; color: Theme.fg }
        }
        Pointer { okKey: false; takesFocus: false; tick: "soft"; onTapped: row.expand() }
    }
    // a placeholder row (no title yet) has a placeholder title
    SkeletonBar {
        visible: row.title === ""
        x: row.side
        anchors.verticalCenter: header.verticalCenter
        width: 260 * row.u; height: 24 * row.u; radius: height / 2
    }
    // the options are one key away: say so on the focused row
    KeyHint {
        id: optionsHint
        anchors { right: parent.right; rightMargin: row.sideR; verticalCenter: header.verticalCenter }
        visible: opacity > 0
        opacity: row.optionsEnabled && row.activeFocus && !row.quiet && row.items.length && !row.up ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        key: "MENU"
        label: qsTr("Options")
        pointLabel: Desktop.phone ? "" : Qt.platform.os === "android" ? qsTr("Hold an item for options") : qsTr("Right-click for options")
        pad: Remote.inputKind === "pad"
        u: row.u * 0.82
        labelColor: Theme.fg3
    }
    KeyHint {
        anchors { right: optionsHint.left; rightMargin: 36 * row.u; verticalCenter: header.verticalCenter }
        visible: optionsHint.visible && Theme.padHints && !row.okPlays
        opacity: optionsHint.opacity
        key: "PLAYPAUSE"
        label: qsTr("Play")
        u: row.u * 0.82
        labelColor: Theme.fg3
    }

    ListView {
        id: list
        y: header.height + row.gap
        width: parent.width
        height: row.cardH + 30 * row.u
        orientation: ListView.Horizontal
        focus: true
        spacing: row.up ? 12 * Theme.pt : (row.look === "poster" ? 34 : 44) * row.u
        leftMargin: row.side
        rightMargin: row.sideR - row.slack
        clip: false
        reuseItems: true
        cacheBuffer: (Theme.lowMemory ? 500 : 1200) * row.u
        keyNavigationEnabled: true
        onCurrentIndexChanged: row.remember()
        // the range would chase the current card through its slide
        highlightRangeMode: Input.pointing || row.sliding ? ListView.NoHighlightRange : ListView.ApplyRange
        preferredHighlightBegin: wheel.heldAt >= 0 ? wheel.heldAt : wheel.restX
        preferredHighlightEnd: preferredHighlightBegin + row.cardW
        highlightMoveDuration: 380
        highlightMoveVelocity: -1
        boundsBehavior: Flickable.StopAtBounds
        model: cards
        // the next page on its way: a spinner where the next card comes
        footer: Item {
            id: foot
            width: row.more ? 120 * row.u + list.spacing : 0
            height: row.look === "poster" ? row.cardH : row.cardW * 9 / 16
            Spinner {
                visible: row.more
                // past the edge it would keep the screen drawing for nothing
                running: visible && foot.x < list.contentX + list.width
                x: list.spacing + (120 * row.u - width) / 2
                anchors.verticalCenter: parent.verticalCenter
                width: 44 * row.u; height: width
                color: Theme.fg2
            }
        }
        readonly property real moreRight: contentX < originX + contentWidth + rightMargin - width - 1 ? 1 : 0
        property real fadeAmount: moreRight
        Behavior on fadeAmount { NumberAnimation { duration: 260 } }
        // a title leaves to the side, fading, while the others close up
        remove: Transition {
            enabled: row.sliding
            NumberAnimation { property: "leaveT"; to: 1; duration: 240; easing.type: Easing.OutQuad }
        }
        displaced: Transition {
            enabled: row.sliding
            NumberAnimation { property: "x"; duration: 320; easing.type: Easing.OutCubic }
        }
        delegate: Card {
            required property int index
            required property string cardKey
            media: row.byKey[cardKey] || ({})
            style: row.look
            posterW: row.posterW * row.u
            linesAt: row.linesH
            named: row.named
            up: row.up
            away: row.flown !== null && row.flown[row.keyOf(media)] !== undefined
            undoable: row.undoable
            tellsTap: row.asks
            onTapped: row.tapped(media)
            outlined: row.asks && row.pickedKey !== "" && row.pickedKey === row.keyOf(media)
            ListView.onReused: leaveT = 0
            focused: ListView.isCurrentItem && !row.quiet && (list.activeFocus || row.menuItem === media)
            z: focused ? 1 : 0
            // cards scrolled into the margin leave instead of peeking (keys, the mouse); a finger moves the
            // row freely, every card in view stays out to the screen's edge like a native row
            opacity: index < row.firstShown && !Theme.touch && !row.up ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 220 } }
        }
        Keys.onPressed: function (e) {
            if (Theme.skip(e, list, Math.max(1, Math.floor((width - row.side) / (row.cardW + spacing)) - 1))) return
            if (!Theme.playKey(e) || !row.current) return
            e.accepted = true
            if (row.undoable && win.removalOf(row.current)) row.activate(); else win.playItem(row.current)
        }
        Keys.onReturnPressed: row.activate()
        Keys.onEnterPressed: row.activate()
        Keys.onMenuPressed: function (event) {
            if (row.undoable && row.current && win.removalOf(row.current)) { row.activate(); return }
            if (!row.optionsEnabled || !row.current || !list.currentItem) { event.accepted = false; return }
            var card = list.currentItem
            var p = card.mapToItem(null, -card.width * 0.05, -card.artH * 0.05)
            row.menu(row.current, list.currentIndex, Qt.rect(p.x, p.y, card.width * 1.1, card.artH * 1.1))
        }
    }

    // the fade: the list drawn through a shader, with room for a focused card growing out of it
    ShaderEffectSource {
        id: listTex
        readonly property real pad: row.cardH * 0.08
        sourceItem: row.fadeEnd > 0 ? list : null
        hideSource: true
        visible: false
        sourceRect: Qt.rect(0, -pad, list.width, list.height + 2 * pad)
    }
    ShaderEffect {
        visible: row.fadeEnd > 0
        x: list.x; y: list.y - listTex.pad
        width: list.width; height: list.height + 2 * listTex.pad
        property var source: listTex
        property real edge: row.fadeEnd / Math.max(1, list.width)
        property real amount: list.fadeAmount
        fragmentShader: "qrc:/shaders/sidefade.frag.qsb"
    }

    ListWheel { id: wheel; view: list; across: true; cards: true; restX: row.side + row.restSlot * (row.cardW + list.spacing); cardW: row.cardW }
    RowArrows {
        view: list
        restSlot: row.restSlot
        cardW: row.cardW
        artH: row.look === "poster" ? row.cardW * 1.5 : row.cardW * 9 / 16
        visible: !row.up
    }

    // placeholder cards until the row has its titles
    Row {
        x: row.side
        y: list.y
        spacing: list.spacing
        visible: opacity > 0
        opacity: row.loading && row.items.length === 0 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 140 } }
        Repeater {
            model: Math.max(0, Math.ceil((row.width - row.side) / (row.cardW + list.spacing)))
            // required: the delegate's context would otherwise shadow the ids here (row)
            Skeleton { required property int index; style: row.look; cardW: row.cardW }
        }
    }

    Text {
        visible: !row.loading && row.items.length === 0
        x: row.side
        y: list.y + 40 * row.u
        text: qsTr("Nothing here yet")
        color: Theme.fg3
        font { family: Theme.text; pixelSize: Theme.fs(24 * row.u) }
    }
}
