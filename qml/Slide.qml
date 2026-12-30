import QtQuick

// a popup's options under a finger, like the system's own menus: the one it's on is lit, sliding goes from one
// to the next with a tick each, lifting picks it (swift SlideRow). a list that doesn't fit flicks as before
MouseArea {
    id: sl
    property ListView view
    property var skips: function (i) { return false }    // a header
    property int at: -1
    anchors.fill: view
    enabled: Theme.touch && !!view && view.contentHeight < view.height + 1
    visible: enabled
    preventStealing: true
    function to(m) {
        var i = contains(Qt.point(m.x, m.y)) ? view.indexAt(m.x + view.contentX, m.y + view.contentY) : -1
        if (skips(i)) i = -1
        if (i === at) return
        at = i
        if (i < 0) return
        view.currentIndex = i
        Desktop.haptic("select")
    }
    onPressed: function (m) { glow.stop(); at = -1; to(m) }
    onPositionChanged: function (m) { to(m) }
    onReleased: {
        if (at < 0) return
        glow.restart()
        view.forceActiveFocus()
        Remote.pointerKey("OK")
    }
    onCanceled: at = -1
    Timer { id: glow; interval: 160; onTriggered: sl.at = -1 }
}
