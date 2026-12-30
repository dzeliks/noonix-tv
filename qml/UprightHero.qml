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
    signal open()
    signal play()
    signal menu(rect at)

    Item {
        id: art
        anchors.fill: parent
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
    SkeletonBar { anchors.fill: parent; radius: hero.corner; visible: !hero.item }
}
