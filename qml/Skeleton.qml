import QtQuick

// a card's placeholder while its row or grid loads: only for a real wait (SkeletonBar)
Column {
    id: sk
    property string style: "poster"
    property real cardW: 214 * Theme.u
    readonly property real u: Theme.u
    spacing: 16 * u
    property bool shown: false
    readonly property color tone: Qt.rgba(1, 1, 1, Theme.skeleton.a * breath.k)
    Breath { id: breath; on: sk.visible && sk.shown }
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 160 } }
    Timer { interval: 150; running: sk.visible && !sk.shown; onTriggered: sk.shown = true }
    onVisibleChanged: if (!visible) shown = false
    Rectangle {
        width: sk.cardW
        height: sk.style === "poster" ? sk.cardW * 1.5 : sk.cardW * 9 / 16
        radius: 18 * sk.u
        color: sk.tone
    }
    Rectangle { visible: sk.style !== "poster"; width: sk.cardW * 0.6; height: 20 * sk.u; radius: height / 2; color: sk.tone }
    Rectangle { visible: sk.style !== "poster"; width: sk.cardW * 0.4; height: 16 * sk.u; radius: height / 2; color: sk.tone }
}
