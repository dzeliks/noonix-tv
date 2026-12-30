import QtQuick

// how bright a placeholder is right now: it breathes while something is on its way, and stands still
// offline or in low memory mode
Item {
    id: br
    property bool on: false
    property real k: 1
    visible: false
    SequentialAnimation {
        running: br.on && Input.online && !Theme.lowMemory
        // what still isn't here after that isn't coming soon: it stops, breathing draws every frame
        loops: 12
        onRunningChanged: if (!running) br.k = 1
        NumberAnimation { target: br; property: "k"; to: 0.45; duration: 800; easing.type: Easing.InOutSine }
        NumberAnimation { target: br; property: "k"; to: 1; duration: 800; easing.type: Easing.InOutSine }
    }
}
