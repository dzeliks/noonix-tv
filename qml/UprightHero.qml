import QtQuick
import QtQuick.Effects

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
    readonly property bool episode: !!item && item.kind === "episode"
    readonly property bool next: ["upnext", "continue", "continue-movie"].indexOf(rowId) >= 0
    property bool loading: false         // its page was asked for
    signal open()
    signal play()
    signal menu(rect at)

    Item {
        id: art
        anchors.fill: parent
        TurnMark { key: hero.front ? "hero" : "" }
        Art {
            anchors.fill: parent
            radius: 28 * hero.pt
            shade: 0
            source: hero.item ? (hero.details && hero.details.backdrop) || hero.item.backdrop || hero.item.still || "" : ""
        }
        // dark from just over the words down, inside the same corners
        Rectangle {
            id: shade
            anchors.fill: parent
            radius: 28 * hero.pt
            readonly property real from: words.y / Math.max(1, hero.height)
            gradient: Gradient {
                GradientStop { position: Math.max(0, shade.from - 0.16); color: Qt.rgba(0.03, 0.025, 0.06, 0) }
                GradientStop { position: shade.from + (1 - shade.from) * 0.32; color: Qt.rgba(0.03, 0.025, 0.06, 0.8) }
                GradientStop { position: 1; color: Qt.rgba(0.03, 0.025, 0.06, 0.94) }
            }
        }
        Rectangle { anchors.fill: parent; radius: 28 * hero.pt; color: "transparent"; border { width: 1; color: Qt.rgba(1, 1, 1, 0.1) } }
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
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 18 * hero.pt }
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
    SkeletonBar { anchors.fill: parent; radius: 28 * hero.pt; visible: !hero.item }
}
