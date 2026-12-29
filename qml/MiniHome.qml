import QtQuick

// home in small for the theme tiles (over its Sky): the page this screen has, the accent where the app has it
Item {
    id: m
    property var look: ({})
    readonly property real s: width / 100
    readonly property color accent: look.accent || "white"
    clip: true
    component Bit: Rectangle { radius: height / 2; color: "white" }
    component Cover: Rectangle {
        property bool started: false
        radius: 2.4 * m.s
        color: Qt.rgba(1, 1, 1, 0.16)
        Bit {
            visible: parent.started
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 2 * m.s }
            height: 1.6 * m.s; color: Qt.rgba(1, 1, 1, 0.3)
            Bit { width: parent.width * 0.6; height: parent.height; color: m.accent }
        }
    }
    component Dots: Row {
        spacing: 1.6 * m.s
        property real d: 1.8 * m.s
        Bit { width: parent.d * 4; height: parent.d; color: m.accent }
        Repeater { model: 4; Bit { width: parent.d; height: width; color: Qt.rgba(1, 1, 1, 0.3) } }
    }
    Loader { anchors.fill: parent; sourceComponent: Theme.upright ? tall : wide }

    Component {
        id: tall
        Item {
            Bit { x: 7 * m.s; y: 9 * m.s; width: 30 * m.s; height: 6 * m.s }
            Bit { x: 84 * m.s; y: 7.5 * m.s; width: 9 * m.s; height: width; color: Qt.rgba(1, 1, 1, 0.3) }
            Rectangle {
                x: 7 * m.s; y: 21 * m.s
                width: 86 * m.s; height: 60 * m.s
                radius: 6 * m.s
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.24) }
                    GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0.07) }
                }
                Bit { x: 6 * m.s; y: 29 * m.s; width: 42 * m.s; height: 5 * m.s }
                Bit { x: 6 * m.s; y: 37 * m.s; width: 58 * m.s; height: 2.6 * m.s; color: Qt.rgba(1, 1, 1, 0.45) }
                Bit { x: 6 * m.s; y: 44 * m.s; width: 74 * m.s; height: 11 * m.s; color: m.accent }
            }
            Dots { anchors.horizontalCenter: parent.horizontalCenter; y: 85 * m.s; d: 2.2 * m.s }
            Row {
                x: 7 * m.s; y: 93 * m.s
                spacing: 4 * m.s
                Repeater { model: 4; Cover { required property int index; width: 27 * m.s; height: 40 * m.s; started: index === 0 } }
            }
            Bit {
                x: 7 * m.s; y: m.height - 22 * m.s
                width: 69 * m.s; height: 16 * m.s
                color: Qt.tint(m.look.deep || "black", Qt.rgba(1, 1, 1, 0.2))
                Row {
                    anchors.centerIn: parent
                    spacing: 11 * m.s
                    Repeater { model: 4; Bit { required property int index; width: 5.5 * m.s; height: width; color: index === 0 ? m.accent : Qt.rgba(1, 1, 1, 0.5) } }
                }
            }
            Bit {
                x: 77 * m.s; y: m.height - 22 * m.s
                width: 16 * m.s; height: width
                color: Qt.tint(m.look.deep || "black", Qt.rgba(1, 1, 1, 0.2))
            }
        }
    }
    Component {
        id: wide
        Item {
            Rectangle {
                width: parent.width; height: 40 * m.s
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.13) }
                    GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0) }
                }
            }
            Bit {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 4 * m.s
                width: 44 * m.s; height: 6.4 * m.s
                color: Qt.rgba(1, 1, 1, 0.16)
                Row {
                    anchors.centerIn: parent
                    spacing: 3.6 * m.s
                    Repeater { model: 4; Bit { required property int index; width: 6.6 * m.s; height: 2 * m.s; color: index === 0 ? m.accent : Qt.rgba(1, 1, 1, 0.5) } }
                }
            }
            Bit { x: 6 * m.s; y: 16.5 * m.s; width: 29 * m.s; height: 4.6 * m.s }
            Bit { x: 6 * m.s; y: 23.6 * m.s; width: 22 * m.s; height: 1.8 * m.s; color: Qt.rgba(1, 1, 1, 0.45) }
            Bit { x: 6 * m.s; y: 28.6 * m.s; width: 15 * m.s; height: 6.2 * m.s; color: m.accent }
            Dots { x: 24 * m.s; y: 30.9 * m.s }
            Row {
                x: 6 * m.s; y: 40 * m.s
                spacing: 2.6 * m.s
                Repeater { model: 5; Cover { required property int index; width: 21 * m.s; height: 13.5 * m.s; started: index === 0 } }
            }
            Bit { x: 6 * m.s; y: 57.6 * m.s; width: 16 * m.s; height: 1.8 * m.s; color: Qt.rgba(1, 1, 1, 0.45) }
        }
    }
}
