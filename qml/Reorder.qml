import QtQuick

// rows of a list dragged into another order by their grip (Toggle). the model stays as it is while one is held:
// the held row follows the finger, the ones it passes make room, moved() once it's let go
QtObject {
    id: mover
    property ListView view
    property var grips: function (i) { return false }    // is row i one of the ones that move
    property int from: -1
    property int to: -1
    property real dy: 0
    readonly property bool on: from >= 0
    property bool up: false           // lifted off the list: it comes down on its way into place
    property bool still: true         // letting go: the rows are in their new places at once, no glide back
    property var tops: []           // the rows that move: {index, y, h}
    signal moved(int from, int to)

    function start(i) {
        if (on) return
        var a = i, b = i, t = []
        while (a > 0 && grips(a - 1)) a--
        while (b < view.count - 1 && grips(b + 1)) b++
        for (var k = a; k <= b; ++k) {
            var it = view.itemAtIndex(k)
            if (!it) { if (k < i) { t = []; continue } else break }
            t.push({ index: k, y: it.y, h: it.height })
        }
        tops = t
        dy = 0
        to = i
        from = i
        still = false
        up = true
        if (Theme.touch) Desktop.haptic("grab")
    }
    function row(i) { return tops.filter(function (r) { return r.index === i })[0] }
    function drag(d) {
        if (!on || land.running) return
        var me = row(from), a = tops[0], b = tops[tops.length - 1]
        dy = Math.max(a.y - me.y, Math.min(b.y + b.h - me.y - me.h, d))
        // past the middle of a row: its place
        var n = from
        tops.forEach(function (r) {
            var mid = r.y + r.h / 2
            if (r.index < from && me.y + dy < mid) n = Math.min(n, r.index)
            if (r.index > from && me.y + me.h + dy > mid) n = Math.max(n, r.index)
        })
        if (n === to) return
        to = n
        if (Theme.touch) Desktop.haptic("step")
    }
    function drop(ok) {
        if (!on || land.running) return
        if (!ok) to = from
        var me = row(from), at = row(to)
        land.to = to > from ? at.y + at.h - me.h - me.y : at.y - me.y
        up = false
        land.restart()
    }
    property NumberAnimation land: NumberAnimation {
        target: mover; property: "dy"; duration: 260; easing.type: Easing.OutCubic
        onFinished: {
            var a = mover.from, b = mover.to
            mover.still = true
            mover.from = -1; mover.to = -1; mover.dy = 0
            if (a >= 0 && a !== b) mover.moved(a, b)
        }
    }
    // how far row i stands from its place
    function shift(i) {
        if (!on || i === from) return 0
        var room = (row(from) || { h: 0 }).h + view.spacing
        return i > from && i <= to ? -room : i < from && i >= to ? room : 0
    }
}
