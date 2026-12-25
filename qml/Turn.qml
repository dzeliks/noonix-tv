pragma Singleton
import QtQuick

// the phone turning between its two layouts: where every piece on screen was, then each moves from there
QtObject {
    property var marks: []
    // on screen right now, its place as shares of the window (the window's shape changes), its size in points
    function placeOf(m, w, h) {
        var it = m.parent
        if (!it || !m.key || it.width <= 0) return null
        for (var p = it; p; p = p.parent) if (!p.visible || p.opacity < 0.05) return null
        var r = it.mapToItem(null, 0, 0, it.width, it.height)
        if (r.x + r.width < 0 || r.y + r.height < 0 || r.x > w || r.y > h) return null
        return { x: (r.x + r.width / 2) / w, y: (r.y + r.height / 2) / h, w: r.width, h: r.height }
    }
    function look(w, h) {
        var out = {}
        for (var i = 0; i < marks.length; ++i) {
            var p = placeOf(marks[i], w, h)
            if (p && out[marks[i].key] === undefined) out[marks[i].key] = p
        }
        return out
    }
    // set to where they were, held there until run(): the first picture of the new layout can be a while coming
    function play(was, w, h) {
        for (var j = 0; j < marks.length; ++j) marks[j].rest()
        for (var i = 0; i < marks.length; ++i) {
            var m = marks[i], p = placeOf(m, w, h)
            if (!p) continue
            if (m.side.x || m.side.y) { m.play(m.side.x, m.side.y, 1, 0); continue }
            var o = was[m.key]
            // a wide still turning into a cover: it changes its picture on the way, softly
            var shape = o ? (o.w / o.h) / (p.w / p.h) : 1
            if (o) m.play((o.x - p.x) * w, (o.y - p.y) * h, Math.max(0.2, Math.min(4, Math.sqrt(o.w * o.h / (p.w * p.h)))), m.fades ? 0 : shape > 1.3 || shape < 0.77 ? 0.2 : 1)
            else m.play(0, 24 * Theme.pt, 0.96, 0)
        }
    }
    function run() { for (var i = 0; i < marks.length; ++i) if (marks[i].k > 0) marks[i].run() }
}
