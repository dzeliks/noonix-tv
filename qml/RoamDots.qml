import QtQuick

// where the big picture is among the others, the current dot filling up until the next one comes
Row {
    id: dots
    property int count: 0
    property int at: 0
    property real t: 0
    property real dot: 8
    // a phone's fill moves by whole pixels, two at a time where they're tiny: each step draws the window again.
    // a pc's pixels are big, whole ones look like a stutter: a part of one with every tick of Home's clock
    readonly property real px: Math.max(1, Math.round(Screen.devicePixelRatio * 0.75)) / Screen.devicePixelRatio
    spacing: dot
    Repeater {
        model: dots.count
        Rectangle {
            required property int index
            readonly property bool on: index === dots.at
            width: dots.dot * (on ? 7 : 1); height: dots.dot; radius: height / 2
            color: Qt.rgba(1, 1, 1, 0.3)
            Behavior on width { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
            Rectangle {
                visible: parent.on
                width: Math.min(parent.width, Math.max(height, Theme.android ? Math.round(parent.width * dots.t / dots.px) * dots.px : parent.width * dots.t)); height: parent.height; radius: parent.radius
                color: Theme.accent
            }
        }
    }
}
