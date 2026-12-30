import SwiftUI

/// a language list's lines (qml Theme.langLines): the chosen ones in their order, then the rest, what was
/// just turned off on top
enum Langs {
    typealias Line = SettingsModel.Line

    static func lines(_ list: String, _ opts: [[String: Any]], chosen: [String], dropped: [String]) -> [Line] {
        func at(_ codes: [String]) -> [[String: Any]] { codes.compactMap { c in opts.first { $0["code"] as? String == c } } }
        func line(_ o: [String: Any]) -> Line {
            let c = o["code"] as? String ?? "", r = chosen.firstIndex(of: c), act = "lang:\(list):\(c)"
            return Line(label: Lc(o["name"] as? String ?? c), detail: c == "balkan" ? L("Whichever fits the release best, Serbian first on a tie") : "",
                        checkable: true, checked: r != nil, badge: r.map { String($0 + 1) } ?? "", act: act,
                        key: act, grip: r != nil && chosen.count > 1)
        }
        let off = dropped.filter { !chosen.contains($0) }
        let rest = at(off) + opts.filter { let c = $0["code"] as? String ?? ""; return !chosen.contains(c) && !off.contains(c) }
        var out = [Line(label: L("Selected languages, first choice on top"), header: true, key: "lang-top")] + at(chosen).map(line)
        if !rest.isEmpty { out += [Line(label: L("More languages"), header: true, key: "lang-more")] + rest.map(line) }
        return out
    }

    /// on or off (the last one stays on)
    static func toggle(_ code: String, _ chosen: inout [String], _ dropped: inout [String]) {
        let on = chosen.contains(code)
        if on && chosen.count < 2 { return }
        dropped.removeAll { $0 == code }
        if on { chosen.removeAll { $0 == code }; dropped.insert(code, at: 0) } else { chosen.append(code) }
    }

    /// where the keys go on: one turned off is on top of the rest (ok again puts it back), one turned on
    /// leaves them on the next
    static func next(_ lines: [Line], _ act: String, _ i: Int) -> Int {
        guard let at = lines.firstIndex(where: { $0.act == act }), !lines[at].checked else { return min(i + 1, lines.count - 1) }
        return at
    }

    /// line a dragged to where line b is: the list it's in, and its new order
    static func moved(_ lines: [Line], _ a: Int, _ b: Int, in lists: (String) -> [String]) -> (list: String, codes: [String])? {
        guard let from = lines[safe: a]?.act.split(separator: ":").map(String.init), let to = lines[safe: b]?.act.split(separator: ":").map(String.init),
              from.count == 3, to.count == 3, from[1] == to[1] else { return nil }
        var l = lists(from[1])
        guard let i = l.firstIndex(of: from[2]), let k = l.firstIndex(of: to[2]) else { return nil }
        l.insert(l.remove(at: i), at: k)
        return (from[1], l)
    }
}

/// rows of a list dragged into another order (qml Reorder). the lines stay as they are while one is held: it
/// follows the finger or the mouse, the ones it passes make room, commit() once it's let go
@MainActor @Observable
final class Reorder {
    private(set) var from = -1
    private(set) var to = -1
    private(set) var dy: CGFloat = 0
    /// lifted off the list: it comes down on its way into place
    private var up = false
    /// letting go: the rows are in their new places at once, no glide back
    private(set) var still = true
    var on: Bool { from >= 0 }
    @ObservationIgnored var lines: () -> [SettingsModel.Line] = { [] }
    @ObservationIgnored var commit: (Int, Int) -> Void = { _, _ in }
    /// each line's height by its key, and the room between two
    @ObservationIgnored var heights: [String: CGFloat] = [:]
    @ObservationIgnored var gap: CGFloat = 0
    /// the rows that move: line, top, height
    @ObservationIgnored private var rows: [(i: Int, y: CGFloat, h: CGFloat)] = []
    @ObservationIgnored private var landing = false
    @ObservationIgnored private var ended = Date.distantPast
    /// a hold isn't a tap on the row too
    var quiet: Bool { on || Date().timeIntervalSince(ended) < 0.3 }

    func start(_ i: Int) {
        let ls = lines()
        guard !on, ls[safe: i]?.grip == true else { return }
        var a = i, b = i
        while a > 0, ls[a - 1].grip { a -= 1 }
        while b < ls.count - 1, ls[b + 1].grip { b += 1 }
        var y: CGFloat = 0
        rows = (a...b).map { k in
            let h = heights[ls[k].key] ?? 0
            defer { y += h + gap }
            return (k, y, h)
        }
        landing = false
        dy = 0
        to = i
        from = i
        still = false
        up = true
        Haptics.pop()
    }

    func drag(_ d: CGFloat) {
        guard on, !landing, let me = rows.first(where: { $0.i == from }), let a = rows.first, let b = rows.last else { return }
        dy = max(a.y - me.y, min(b.y + b.h - me.y - me.h, d))
        // past the middle of a row: its place
        var n = from
        for r in rows {
            let mid = r.y + r.h / 2
            if r.i < from, me.y + dy < mid { n = min(n, r.i) }
            if r.i > from, me.y + me.h + dy > mid { n = max(n, r.i) }
        }
        if n != to { to = n; Haptics.select() }
    }

    func drop(_ ok: Bool) {
        guard on, !landing else { return }
        ended = Date()
        if !ok { to = from }
        guard let me = rows.first(where: { $0.i == from }), let at = rows.first(where: { $0.i == to }) else { rest(); return }
        landing = true
        withAnimation(.smooth(duration: 0.28)) {
            up = false
            dy = to > from ? at.y + at.h - me.h - me.y : at.y - me.y
        } completion: { [weak self] in
            guard let self, self.landing else { return }
            let a = self.from, b = self.to
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                self.rest()
                if a != b { self.commit(a, b) }
            }
        }
    }

    func rest() { landing = false; still = true; up = false; from = -1; to = -1; dy = 0 }

    func holds(_ i: Int) -> Bool { up && from == i }

    /// how far line i stands from its place
    func shift(_ i: Int) -> CGFloat {
        guard on, i != from else { return 0 }
        let room = (rows.first { $0.i == from }?.h ?? 0) + gap
        return i > from && i <= to ? -room : i < from && i >= to ? room : 0
    }
}

/// a line that can be dragged: by the whole row held a moment (or the mouse moving with the button down).
/// the grip where its number stands takes a finger at once (SettingsRow)
struct Carried: ViewModifier {
    let mover: Reorder
    let line: SettingsModel.Line
    let i: Int
    let gap: CGFloat

    func body(content: Content) -> some View {
        // a language on or off (no grip) is the same row: built another way it was swapped, not moved
        if line.act.hasPrefix("lang:") {
            let held = mover.from == i, up = mover.holds(i)
            content
                .modifier(Carry(mover: mover, i: i, hold: 0.24, on: line.grip))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { mover.heights[line.key] = $0; mover.gap = gap }
                .scaleEffect(up ? 1.02 : 1)
                .shadow(color: .black.opacity(up ? 0.4 : 0), radius: 14, y: 8)
                .animation(.smooth(duration: up ? 0.18 : 0.28), value: up)
                .offset(y: held ? mover.dy : 0)
                .animation(mover.still ? nil : .smooth(duration: 0.28)) { $0.offset(y: mover.shift(i)) }
                .zIndex(held ? 1 : 0)
                .onDisappear { if mover.from == i { mover.rest() } }
        } else {
            content
        }
    }
}

/// what starts and moves it: a hold (0: at once) for a finger, a drag for a mouse
struct Carry: ViewModifier {
    let mover: Reorder
    let i: Int
    let hold: Double
    var on = true

    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 18, *) {
            content.gesture(HoldPan(secs: hold, on: on, began: { mover.start(i) }, moved: { mover.drag($0) }, ended: { mover.drop($0) }))
        } else {
            content.highPriorityGesture(LongPressGesture(minimumDuration: max(0.01, hold)).sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
                .onChanged { v in
                    guard case .second(true, let d) = v else { return }
                    if !mover.on { mover.start(i) }
                    if let d { mover.drag(d.translation.height) }
                }
                .onEnded { _ in mover.drop(true) }, including: on ? .all : .subviews)
        }
        #elseif os(macOS)
        content.gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { v in
                if !mover.on { mover.start(i) }
                mover.drag(v.translation.height)
            }
            .onEnded { _ in mover.drop(true) }, including: on ? .all : .subviews)
        #else
        content
        #endif
    }
}

#if os(iOS)
/// the system's own hold recognizer: once it has the finger the list under it doesn't scroll, before that it does
@available(iOS 18, *)
private struct HoldPan: UIGestureRecognizerRepresentable {
    let secs: Double
    let on: Bool
    let began: () -> Void
    let moved: (CGFloat) -> Void
    let ended: (Bool) -> Void

    final class From { var y: CGFloat = 0 }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> From { From() }
    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = secs
        g.allowableMovement = 8
        g.isEnabled = on
        return g
    }
    func updateUIGestureRecognizer(_ g: UILongPressGestureRecognizer, context: Context) { if g.isEnabled != on { g.isEnabled = on } }
    func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
        let y = g.location(in: nil).y
        switch g.state {
        case .began: context.coordinator.y = y; began()
        case .changed: moved(y - context.coordinator.y)
        case .ended: ended(true)
        case .cancelled, .failed: ended(false)
        default: break
        }
    }
}
#endif
