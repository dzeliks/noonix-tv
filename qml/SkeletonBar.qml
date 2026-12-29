import QtQuick

// a placeholder's piece: only for a real wait. it comes in once the wait has gone on a moment, so an
// answer from memory or the cache (a tab switched back, a title opened again) never flashes it
Rectangle {
    id: bar
    color: Qt.rgba(1, 1, 1, Theme.skeleton.a * breath.k)
    Breath { id: breath; on: bar.visible && bar.shown }
    property bool shown: false
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 160 } }
    Timer { interval: 150; running: bar.visible && !bar.shown; onTriggered: bar.shown = true }
    onVisibleChanged: if (!visible) shown = false
}
