import QtQuick

// settings › appearance: a theme's backdrop or an app icon to pick, its name under it
Item {
    id: lt
    property var cell: ({})              // {act, label, look} or {act, label, on, plate, pink, night}
    property bool lit: false             // the keys are on it
    readonly property bool icon: !!cell.plate
    // (a theme's own look here, not in its cell: a pick would rebuild every tile)
    readonly property bool on: cell.look ? cell.look.id === Theme.look.id : !!cell.on
    readonly property bool shown: Theme.lit(lit, tilePt)
    signal pointed()
    readonly property real u: Theme.u
    height: pic.height + name.height + 10 * u
    Item {
        id: pic
        anchors.horizontalCenter: parent.horizontalCenter
        width: lt.icon ? Math.min(lt.width, Theme.upright ? 76 * Theme.pt : 150 * lt.u) : lt.width
        height: lt.icon ? width : Math.round(width * (Theme.upright ? 1.42 : 0.62))
        readonly property real round: lt.icon ? width * 0.225 : (Theme.upright ? 16 * Theme.pt : 24 * lt.u)
        scale: lt.shown ? 1.04 : 1
        Behavior on scale { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
        Loader {
            anchors.fill: parent
            sourceComponent: lt.icon ? iconPic : lt.cell.look ? skyPic : null
        }
        // picked: the theme's own colour round it
        Rectangle {
            anchors { fill: parent; margins: -4 * lt.u - border.width }
            radius: pic.round - anchors.margins
            color: "transparent"
            border { width: Math.max(2, 4 * lt.u); color: lt.icon ? Theme.accent : lt.cell.look ? lt.cell.look.accent : Theme.accent }
            opacity: lt.on ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
        }
        FocusRing { anchors.fill: parent; radius: pic.round; on: lt.shown && !lt.on }
        Pointer { id: tilePt; tick: "select"; onPointed: lt.pointed() }
    }
    Text {
        id: name
        anchors { top: pic.bottom; topMargin: 10 * lt.u; horizontalCenter: parent.horizontalCenter }
        width: lt.width
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: lt.cell.label || ""
        color: lt.on || lt.shown ? Theme.fg : Theme.fg2
        font { family: Theme.text; pixelSize: Theme.fs(23 * lt.u); weight: lt.on ? Font.DemiBold : Font.Normal }
    }
    Component {
        id: skyPic
        Item {
            id: sp
            readonly property var look: lt.cell.look
            Item {
                id: whole
                anchors.fill: parent
                Sky { anchors.fill: parent; of: sp.look }
                MiniHome { anchors.fill: parent; look: sp.look }
            }
            Rounded { anchors.fill: parent; from: whole; round: pic.round }
            Rectangle { anchors.fill: parent; radius: pic.round; color: "transparent"; border { width: 1; color: Qt.rgba(1, 1, 1, 0.12) } }
        }
    }
    Component {
        id: iconPic
        Item {
            id: ip
            readonly property var plate: lt.cell.plate
            Item {
                id: whole
                anchors.fill: parent
                clip: true
                Rectangle {
                    // corner to corner, like the icon's
                    anchors.centerIn: parent
                    width: parent.width * 1.4143; height: width
                    rotation: -45
                    gradient: Gradient {
                        GradientStop { position: 0; color: ip.plate[0] }
                        GradientStop { position: 0.55; color: ip.plate[1] }
                        GradientStop { position: 1; color: ip.plate[2] }
                    }
                }
                // by day and by night
                Rectangle {
                    visible: !!lt.cell.night
                    x: parent.width / 2
                    width: parent.width / 2; height: parent.height
                    gradient: Gradient { GradientStop { position: 0; color: "#46464c" } GradientStop { position: 1; color: "#1c1c20" } }
                }
                Image {
                    anchors.fill: parent
                    source: lt.cell.pink ? "assets/kitty/icon-pink.svg" : "assets/kitty/icon.svg"
                    sourceSize: Qt.size(width * Theme.dpr, height * Theme.dpr)
                }
            }
            Rounded { anchors.fill: parent; from: whole; round: pic.round }
            // (oled's is as black as its page)
            Rectangle { anchors.fill: parent; radius: pic.round; color: "transparent"; border { width: 1; color: Qt.rgba(1, 1, 1, 0.12) } }
        }
    }
}
