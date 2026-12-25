import QtQuick

// a piece both layouts of an upright build have (a cover, the hero's picture, the bar): when the phone
// turns, the new layout's one starts where the old one's was and moves to its place (Turn runs it).
// one nobody had before fades in. transforms only: nothing is laid out while it moves
Item {
    id: mark
    property string key: ""
    property bool fades: false            // it changes its shape on the way: comes in while it moves
    property point side: Qt.point(0, 0)   // from its own edge of the screen instead (the bars): this far off
    property real k: 0
    property real dx: 0
    property real dy: 0
    property real s: 1
    property real from: 1                 // the opacity it starts at
    visible: false
    Scale { id: grow; origin.x: mark.parent ? mark.parent.width / 2 : 0; origin.y: mark.parent ? mark.parent.height / 2 : 0; xScale: 1 + (mark.s - 1) * mark.k; yScale: xScale }
    Translate { id: move; x: mark.dx * mark.k; y: mark.dy * mark.k }
    property real shade: 1 - (1 - from) * k
    Binding { target: mark.parent; property: "opacity"; value: mark.shade; when: mark.k > 0 && mark.from < 1 }
    NumberAnimation { id: anim; target: mark; property: "k"; from: 1; to: 0; duration: 420; easing.type: Easing.OutCubic }
    function play(x, y, scale, o) { dx = x; dy = y; s = scale; from = o; k = 1 }
    function run() { anim.restart() }
    function rest() { anim.stop(); k = 0 }
    Component.onCompleted: {
        if (!Desktop.upright || !parent) return
        var t = [grow, move]
        for (var i = 0; i < parent.transform.length; ++i) t.push(parent.transform[i])
        parent.transform = t
        Turn.marks.push(mark)
    }
    Component.onDestruction: { var i = Turn.marks.indexOf(mark); if (i >= 0) Turn.marks.splice(i, 1) }
}
