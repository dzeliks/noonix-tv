import QtQuick

// one of the page's big titles, upright: its backdrop as a tall card with the logo, a line about it, the
// start of its story and play (watched before) or details. a tap on it does the same
Item {
    id: hero
    property var item: null
    property var details: null
    // up next or continue watching has it: it plays on
    property string rowId: ""
    // the one in the middle: the piece that moves as the phone turns
    property bool front: true
    readonly property real pt: Theme.pt
    // the corners go around the button's, the same gap all along
    readonly property real gap: 18 * pt
    readonly property real corner: gap + go.height / 2
    readonly property bool episode: !!item && item.kind === "episode"
    readonly property bool next: ["upnext", "continue", "continue-movie"].indexOf(rowId) >= 0
    property bool loading: false         // its page was asked for
    // its details haven't come for a while: the list's own picture then
    property bool late: false
    Timer { interval: 700; running: !!hero.item && !hero.details; onTriggered: hero.late = true }
    // removed from its row: it waits out its undo time here too (Card's own look)
    readonly property var removal: next ? (win.removalsVersion, win.removalOf(item)) : null
    property real shrink: removal ? 1 : 0
    Behavior on shrink { NumberAnimation { duration: 420; easing.type: Easing.InOutCubic } }
    function syncDrain() {
        drainAnim.stop()
        if (!removal) return
        var rest = Math.max(0, removal.until - Date.now())
        drainAnim.from = rest / removal.total
        drainAnim.duration = Math.max(1, rest)
        drainAnim.start()
    }
    onRemovalChanged: syncDrain()
    Component.onCompleted: syncDrain()
    signal open()
    signal play()
    signal menu(rect at)

    Item {
        id: art
        anchors.fill: parent
        scale: 1 - 0.05 * hero.shrink
        opacity: 1 - 0.45 * hero.shrink
        TurnMark { key: hero.front ? "hero" : "" }
        Art {
            anchors.fill: parent
            radius: hero.corner
            // dark from just over the words down
            low: words.y / Math.max(1, hero.height)
            // one picture: the list's and the details' are often two, the first gave way to the second at once. at
            // the size it's drawn: the details name the original, several times the download
            source: !hero.item || !hero.details && !hero.late ? "" : String((hero.details && hero.details.backdrop) || hero.item.backdrop || hero.item.still || "").replace("/original/", "/w1280/")
        }
    }
    Pointer {
        okKey: false; takesFocus: false; menuOnHold: true; holdMenuKey: false
        tick: "soft"
        onTapped: if (hero.item) { if (hero.next) hero.play(); else hero.open() }
        onHeld: {
            if (!hero.item) return
            var p = hero.mapToItem(null, 0, 0)
            hero.menu(Qt.rect(p.x, p.y, hero.width, hero.height))
        }
    }
    Column {
        id: words
        opacity: 1 - hero.shrink
        enabled: !hero.removal
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: hero.gap }
        spacing: 10 * hero.pt
        visible: !!hero.item
        Logo {
            width: parent.width * 0.74; height: 84 * hero.pt
            align: Qt.AlignLeft
            TurnMark { key: hero.front ? "herologo" : "" }
            bottomAligned: true
            source: hero.details && hero.details.logo ? hero.details.logo : ""
            loading: !hero.details
            holdsPlace: true
            title: hero.item ? (hero.episode ? hero.item.showTitle : hero.item.title) || "" : ""
            titleSize: 30 * hero.pt
        }
        Text {
            visible: hero.episode
            width: parent.width
            elide: Text.ElideRight
            text: hero.episode ? "S" + hero.item.season + " · E" + hero.item.episode + (hero.item.episodeTitle ? "  " + hero.item.episodeTitle : "") : ""
            color: Theme.fg
            font { family: Theme.display; pixelSize: 15 * hero.pt; weight: Font.DemiBold }
        }
        MetaLine { item: hero.item; details: hero.details; maxWidth: parent.width }
        Text {
            visible: text !== ""
            width: parent.width
            text: hero.item ? hero.item.overview || hero.item.showOverview || "" : ""
            color: Theme.fg
            opacity: 0.86
            font { family: Theme.text; pixelSize: 14 * hero.pt }
            lineHeight: 1.12
            wrapMode: Text.WordWrap
            maximumLineCount: hero.height < 360 * hero.pt ? 2 : 3
            elide: Text.ElideRight
        }
        Row {
            width: parent.width
            spacing: 10 * hero.pt
            topPadding: 2 * hero.pt
            UpButton {
                id: go
                width: parent.width - (infoBtn.visible ? infoBtn.width + parent.spacing : 0)
                height: 46 * hero.pt
                primary: true
                icon: hero.next ? "play" : "info"
                text: hero.next ? qsTr("Play") : qsTr("Details")
                loading: hero.loading && !hero.next
                onClicked: if (hero.next) hero.play(); else hero.open()
            }
            UpButton {
                id: infoBtn
                visible: hero.next
                width: 46 * hero.pt; height: width
                icon: "info"
                loading: hero.loading
                onClicked: hero.open()
            }
        }
    }
    Item {
        anchors.fill: parent
        opacity: hero.shrink
        visible: opacity > 0
        Rectangle {
            anchors.fill: parent
            radius: hero.corner
            color: Qt.rgba(0, 0, 0, 0.5)
            border { width: 1; color: Qt.rgba(1, 1, 1, 0.22) }
        }
        ShaderEffect {
            id: ring
            anchors.fill: parent
            property size size: Qt.size(width, height)
            property real inset: 6 * hero.pt
            property real radius: hero.corner - inset
            property real stroke: 2.5 * hero.pt
            property real drain: 1
            property color color: "white"
            fragmentShader: "qrc:/shaders/ring.frag.qsb"
            UniformAnimator { id: drainAnim; target: ring; uniform: "drain"; to: 0 }
        }
        Column {
            anchors.centerIn: parent
            spacing: 10 * hero.pt
            Symbol { anchors.horizontalCenter: parent.horizontalCenter; name: "undo"; width: 34 * hero.pt; height: width; color: "white"; weight: 2.2 }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Theme.say(qsTr("Press OK to undo"), qsTr("Tap to undo"), qsTr("Click to undo"))
                color: "white"
                font { family: Theme.display; pixelSize: 18 * hero.pt; weight: Font.DemiBold }
            }
        }
        // over the card's own: a tap or a hold keeps the title
        Pointer {
            enabled: hero.removal !== null
            okKey: false; takesFocus: false; menuOnHold: true; holdMenuKey: false
            tick: "soft"
            onTapped: win.undoRemoval(hero.item)
            onHeld: win.undoRemoval(hero.item)
        }
    }
    SkeletonBar { anchors.fill: parent; radius: hero.corner; visible: !hero.item }
}
