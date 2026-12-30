import QtQuick

// the wheel on a page or a list: pixels, not steps. it glides after its goal and notches in a quick
// run throw it further and further. a touchpad follows the fingers: it has scroll phases, a wheel has
// none (on wayland both send pixels, a wheel's are only 15 a notch). the focus isn't touched: that's
// the mouse's (Pointer). across: sideways
FrameAnimation {
    required property Flickable view
    property bool across: false
    property real goal: 0
    property real rush: 1
    property real dir: 0
    property double last: 0
    // a finger's throw: coasts and slows like a phone list (0.998 a ms), no goal
    property real vel: 0
    property real padVel: 0
    property double padAt: 0

    // a finger's flick on android: as fast and as far as the system's own lists (qt stops at 2500, a third of it)
    Component.onCompleted: if (Theme.android) { view.maximumFlickVelocity = 8000; view.flickDeceleration = 2800 }

    function at() { return across ? view.contentX : view.contentY }
    function put(p) { if (across) view.contentX = p; else view.contentY = p; Theme.wheelAt = Date.now() }
    function top() { return across ? view.originX - view.leftMargin : view.originY - view.topMargin }
    function end() {
        return Math.max(top(), across ? view.originX + view.contentWidth + view.rightMargin - view.width
                                      : view.originY + view.contentHeight + view.bottomMargin - view.height)
    }
    function clamp(p) { return Math.max(top(), Math.min(end(), p)) }
    function fling(v) {
        stop()
        vel = Math.abs(v) > 40 ? -v : 0
        if (vel) start()
    }
    onRunningChanged: if (!running) vel = 0
    onTriggered: {
        if (vel) {
            var dt = Math.min(frameTime, 0.05)
            var q = clamp(at() + vel * dt)
            vel *= Math.pow(0.998, dt * 1000)
            put(q)
            goal = q
            if (Math.abs(vel) < 12 || q <= top() || q >= end()) { vel = 0; stop() }
            return
        }
        var p = at() + (goal - at()) * (1 - Math.exp(-Math.min(frameTime, 0.05) / 0.08))
        var done = Math.abs(goal - p) < 0.5
        put(done ? goal : p)
        if (done) stop()
    }
    function scroll(w) {
        Input.setPointing(true)
        if (w.phase !== Qt.NoScrollPhase) {
            var t = Date.now()
            // the fingers lifted: coast on like a phone list (wayland sends no momentum of its own; where
            // the system does, its first momentum event stops this and takes over)
            if (w.phase === Qt.ScrollEnd) { if (t - padAt < 80) fling(padVel); return }
            stop()
            var d = across ? w.pixelDelta.x || w.pixelDelta.y : w.pixelDelta.y
            if (w.phase === Qt.ScrollUpdate && d) {
                var v = d / Math.max(4, t - padAt) * 1000
                padVel = t - padAt < 100 ? padVel * 0.4 + v * 0.6 : v
                padAt = t
            } else if (w.phase !== Qt.ScrollUpdate) padAt = 0
            put(clamp(at() - d))
            return
        }
        // sideways is a tilt, or shift on the wheel
        var notches = (across ? w.angleDelta.x || w.angleDelta.y : w.angleDelta.y) / 120
        var now = Date.now(), d = notches > 0 ? 1 : -1
        // the other way stops the throw where it is
        if (vel) { vel = 0; goal = at() }
        if (!running || d !== dir) goal = at()
        // a notch ~170 (was 240: too quick, user), a quick run builds up gentler too
        rush = now - last < 160 && d === dir ? Math.min(12, rush + 0.6 * Math.abs(notches)) : 1
        last = now
        dir = d
        goal = clamp(goal - notches * 170 * Theme.u * rush)
        start()
    }
}
