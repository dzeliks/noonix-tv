import QtQuick

// a sideways list's scroll bar for the pointer: a slim capsule under the list, its thumb dragged left and
// right (the track clicked jumps there). in while the mouse is over the list or a finger moves it, out
// with the first key: a remote or a pad never sees it
Item {
    id: sb
    required property ListView view
    readonly property real u: Theme.u
    readonly property real startX: view.originX - view.leftMargin
    readonly property real endX: Math.max(startX, view.originX + view.contentWidth + view.rightMargin - view.width)
    readonly property real span: endX - startX
    readonly property bool needed: span > 2 && view.count > 0 && view.visible
    readonly property bool dragging: trackPress.pressed
    // the mouse anywhere over the list (or on the bar), a finger while it moves the list
    readonly property bool hovered: (listHover.hovered || barHover.hovered) && Theme.mouse && Input.pointing === true
    readonly property bool shown: needed && (hovered || dragging || (Theme.touch && (view.moving || hold.running)))
    height: 28 * u
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: shown ? 160 : 420; easing.type: Easing.OutCubic } }
    // a finger's flick: the bar stays a moment after the list stops
    Timer { id: hold; interval: 900 }
    Connections { target: sb.view; function onMovingChanged() { if (!sb.view.moving && Theme.touch) hold.restart() } }

    HoverHandler { id: listHover; parent: sb.view }
    HoverHandler { id: barHover }

    readonly property real frac: span > 0 ? Math.max(0, Math.min(1, (view.contentX - startX) / span)) : 0
    // the thumb is the share of the row in view, never too small to grab
    readonly property real thumbW: Math.max(90 * u, track.width * Math.min(1, view.width / Math.max(1, view.width + span)))
    function seek(f) {
        view.cancelFlick()
        view.contentX = startX + Math.max(0, Math.min(1, f)) * span
        Theme.wheelAt = Date.now()
    }

    Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        // thicker under the mouse, like macos' overlay bars
        height: (sb.hovered && barHover.hovered || sb.dragging ? 10 : 6) * sb.u
        Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        radius: height / 2
        color: Qt.rgba(1, 1, 1, 0.12)
        Rectangle {
            id: thumb
            x: sb.frac * (track.width - width)
            width: sb.thumbW
            height: parent.height
            radius: height / 2
            color: Qt.rgba(1, 1, 1, sb.dragging || thumbHover.hovered ? 0.82 : 0.5)
            Behavior on color { ColorAnimation { duration: 140 } }
            HoverHandler { id: thumbHover; cursorShape: Qt.PointingHandCursor }
        }
    }
    // the whole height is the grip (the visible line is thin); a finger's press comes here as a mouse's
    MouseArea {
        id: trackPress
        anchors.fill: parent
        preventStealing: true
        enabled: sb.visible
        cursorShape: Qt.PointingHandCursor
        property real grab: -1
        onPressed: function (m) {
            var tx = thumb.x
            // on the thumb: it keeps its place under the pointer; beside it: the thumb's middle jumps there
            grab = m.x >= tx && m.x <= tx + thumb.width ? m.x - tx : thumb.width / 2
            move(m.x)
        }
        onPositionChanged: function (m) { if (pressed) move(m.x) }
        onReleased: grab = -1
        function move(mx) {
            var room = track.width - thumb.width
            sb.seek(room > 0 ? (mx - grab) / room : 0)
        }
    }
}
