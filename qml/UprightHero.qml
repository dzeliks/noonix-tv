import QtQuick
import QtQuick.Effects

// one of the page's big titles, upright: its backdrop as a tall card with the logo, one line about it and
// play (watched before) or details. a tap on it does the same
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
        // the lower part goes dark under the words, inside the same corners
        Rectangle {
            anchors.fill: parent
            radius: 28 * hero.pt
            gradient: Gradient {
                GradientStop { position: 0.3; color: Qt.rgba(0, 0, 0, 0) }
                GradientStop { position: 0.72; color: Qt.rgba(0.03, 0.025, 0.06, 0.62) }
                GradientStop { position: 1; color: Qt.rgba(0.03, 0.025, 0.06, 0.92) }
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
        Row {
            width: parent.width
            spacing: 10 * hero.pt
            topPadding: 2 * hero.pt
            UpButton {
                width: parent.width - (infoBtn.visible ? infoBtn.width + parent.spacing : 0)
                height: 46 * hero.pt
                white: true
                icon: hero.next ? "play" : "info"
                text: hero.next ? qsTr("Play") : qsTr("Details")
                onClicked: if (hero.next) hero.play(); else hero.open()
            }
            UpButton {
                id: infoBtn
                visible: hero.next
                width: 46 * hero.pt; height: width
                icon: "info"
                onClicked: hero.open()
            }
        }
    }
    SkeletonBar { anchors.fill: parent; radius: 28 * hero.pt; visible: !hero.item }
}
