#if os(iOS)
import UIKit
import SwiftUI

/// fingers on the window (android: the qml flickables): a drag up or down moves the page, sideways
/// the row of cards under it; a swipe in from the left edge is back. taps stay with the views
@MainActor
enum Touch {
    static var back: (() -> Void)?
    /// two fingers pinching (the player: fit or fill). scale from the start, ended once they lift
    static var pinch: ((_ scale: CGFloat, _ ended: Bool) -> Void)?
    /// the row of cards the finger went down on (the top one there: the views hit-test it)
    static var claimed: PageScroll?
    /// a box that scrolls up and down by itself the finger went down on (a title's story)
    static var claimedV: PageScroll?
    /// test runs only (the keys fifo): each row's middle on screen, for hdrag/hfling
    static let testing = ProcessInfo.processInfo.environment["NOONIX_KEYS"] != nil || ProcessInfo.processInfo.environment["NOONIX_SCRIPT"] != nil
    static var testRows: [ObjectIdentifier: (y: CGFloat, row: PageScroll)] = [:]
    static func testRow(near y: CGFloat) -> PageScroll? { testRows.values.min { abs($0.y - y) < abs($1.y - y) }?.row }

    private static var installed = false
    private static let handler = Handler()

    /// on the key window once there is one
    static func install() {
        guard !installed else { return }
        guard let w = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) else {
            Task { try? await Task.sleep(for: .milliseconds(200)); install() }
            return
        }
        installed = true
        let pan = UIPanGestureRecognizer(target: handler, action: #selector(Handler.pan(_:)))
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.delegate = handler
        w.addGestureRecognizer(pan)
        let back = BackPan(target: handler, action: #selector(Handler.back(_:)))
        back.delegate = handler
        w.addGestureRecognizer(back)
        let pinch = UIPinchGestureRecognizer(target: handler, action: #selector(Handler.pinch(_:)))
        pinch.cancelsTouchesInView = false
        pinch.delaysTouchesBegan = false
        pinch.delegate = handler
        w.addGestureRecognizer(pinch)
        // a docked keyboard: what's typed into moves up above it
        let kb = { (n: Notification) in
            let f = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .null
            let top = f.isNull || f.height < 1 || f.minY >= w.bounds.height ? CGFloat.infinity : f.minY
            MainActor.assumeIsolated { withAnimation(.easeOut(duration: 0.22)) { AppModel.current?.keyboardTop = top } }
        }
        NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main, using: kb)
        NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { withAnimation(.easeOut(duration: 0.22)) { AppModel.current?.keyboardTop = .infinity } }
        }
        let down = Down(target: nil, action: nil)
        down.cancelsTouchesInView = false
        down.delaysTouchesBegan = false
        down.delaysTouchesEnded = false
        down.delegate = handler
        w.addGestureRecognizer(down)
    }

    enum Axis { case none, vertical, horizontal }

    final class Handler: NSObject, UIGestureRecognizerDelegate {
        private var axis = Axis.none
        private var row: PageScroll?
        private var box: PageScroll?
        private var last = CGPoint.zero
        private var multi = false
        /// went down on the side rail: its own drag picks the tab, the page stays put
        private var onRail = false

        // a swipe back is alone: what else had the finger lets go of it
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { !(g is BackPan) }
        /// the rows and lists wait the few points it takes to tell (BackPan says no at once anywhere it can't start)
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy o: UIGestureRecognizer) -> Bool {
            g is BackPan && o is UIPanGestureRecognizer && o.view is UIScrollView
        }

        /// a page over another follows the finger out (a title, a settings section, a row's list);
        /// anything else with a back (sources, sheets) goes back once the swipe is long or quick enough
        private var pulling = false
        @objc func back(_ g: BackPan) {
            MainActor.assumeIsolated {
                let x = max(0, g.moved.x)
                switch g.state {
                case .began:
                    TouchLog.note("back began at \(Int(g.from.x)),\(Int(g.from.y))")
                    FingerDown.shared.at = nil
                    pulling = AppModel.slides && (AppModel.current?.canPullBack == true || AppModel.current?.canPullLayer == true)
                    if pulling { AppModel.current?.pull(x) }
                case .changed:
                    if pulling { AppModel.current?.pull(x) }
                case .ended:
                    if pulling, let app = AppModel.current {
                        let go = (x > app.size.width * 0.35 && g.speed > -200) || g.speed > 600
                        if go { Haptics.soft(0.45) }
                        app.endPull(commit: go)
                    } else if x > 80 || g.speed > 600 { Touch.back?() }
                    pulling = false
                default:
                    if pulling { AppModel.current?.endPull(commit: false) }
                    pulling = false
                }
            }
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            MainActor.assumeIsolated {
                switch g.state {
                case .began, .changed: Touch.pinch?(g.scale, false)
                case .ended: Touch.pinch?(g.scale, true)
                default: Touch.pinch?(1, true)
                }
            }
        }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            MainActor.assumeIsolated {
                let v = g.view, t = g.translation(in: v)
                switch g.state {
                case .began:
                    axis = .none; row = nil; box = nil; last = .zero
                    let from = CGPoint(x: g.location(in: v).x - t.x, y: g.location(in: v).y - t.y)
                    onRail = RailState.shared.holds(from) || RailState.bar.holds(from)
                    TouchLog.note("pan began at \(Int(from.x))")
                    Input.touched()
                case .changed:
                    // two fingers are a pinch (the player), never a scroll
                    if g.numberOfTouches > 1 { multi = true }
                    if multi || onRail || BackPan.busy { return }
                    if axis == .none {
                        guard hypot(t.x, t.y) > 10 else { return }
                        let start = CGPoint(x: g.location(in: v).x - t.x, y: g.location(in: v).y - t.y)
                        // the slop before deciding isn't a step: the page starts moving from here, no jump
                        last = t
                        if abs(t.x) > abs(t.y) {
                            axis = .horizontal
                            row = Touch.claimed
                        } else {
                            axis = .vertical
                            box = Touch.claimedV
                            AppModel.current?.touchX = start.x
                        }
                    }
                    let d = CGPoint(x: t.x - last.x, y: t.y - last.y)
                    last = t
                    Input.touched()
                    switch axis {
                    case .vertical:
                        if let box, let u = AppModel.current?.u { box.wheel(d.y, precise: true, u: u) } else { _ = Input.wheel?(d.y) }
                    case .horizontal: if let row, let u = AppModel.current?.u { row.wheel(d.x, precise: true, u: u) }
                    case .none: break
                    }
                case .ended:
                    let vel = g.velocity(in: v)
                    switch multi || onRail ? Axis.none : axis {
                    case .vertical: if let box { box.fling(vel.y) } else { AppModel.current?.fling(vel.y) }
                    case .horizontal: row?.fling(vel.x)
                    case .none: break
                    }
                    axis = .none; row = nil; box = nil; multi = false; onRail = false; Touch.claimed = nil; Touch.claimedV = nil
                default:
                    axis = .none; row = nil; box = nil; multi = false; onRail = false; Touch.claimed = nil; Touch.claimedV = nil
                }
            }
        }
    }

    /// the swipe back: a finger going right, from a strip along the left edge, or from anywhere on an upright
    /// page over another where nothing under it can scroll back to the left. decided in a few points: a finger
    /// going any other way ends it at once and the rows and lists have it
    final class BackPan: UIGestureRecognizer {
        /// one is still being told, or going
        static var busy = false
        private(set) var from = CGPoint.zero
        private(set) var moved = CGPoint.zero
        private(set) var speed: CGFloat = 0
        private var edge = false
        private var at: TimeInterval = 0
        private weak var finger: UITouch?

        private func fail() { state = .failed; Self.busy = false }

        /// under the finger: a row scrolled away from its start (its own then), or a slider or a switch
        private func taken(_ p: CGPoint) -> Bool {
            var v = view?.hitTest(p, with: nil)
            while let x = v {
                if x is UIControl { return true }
                if let s = x as? UIScrollView, s.contentSize.width > s.bounds.width + 1, s.contentOffset.x > 1 - s.adjustedContentInset.left { return true }
                v = x.superview
            }
            return false
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard finger == nil, let t = touches.first, (event.allTouches?.count ?? 1) == 1 else {
                if state == .possible { fail() }
                return
            }
            let p = t.location(in: nil)
            let app = AppModel.current
            let free = app.map { $0.upright && ($0.canPullBack || $0.canPullLayer) } ?? false
            // sideways the side rail starts right there: a narrow strip
            edge = p.x < (app?.upright == true ? 44 : 28)
            guard !RailState.shared.holds(p), !RailState.bar.holds(p), edge || free && !taken(p) else { fail(); return }
            finger = t; from = p; moved = .zero; speed = 0; at = t.timestamp
            Self.busy = true
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let t = finger, touches.contains(t) else { return }
            let p = t.location(in: nil), was = moved
            moved = CGPoint(x: p.x - from.x, y: p.y - from.y)
            let dt = max(0.001, t.timestamp - at)
            at = t.timestamp
            speed = speed * 0.4 + (moved.x - was.x) / dt * 0.6
            if state != .possible { state = .changed; return }
            guard hypot(moved.x, moved.y) >= 8 else { return }
            // from the edge half sideways will do, elsewhere it has to mean it
            if moved.x > abs(moved.y) * (edge ? 1 : 1.7) { state = .began } else { fail() }
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let t = finger, touches.contains(t) else { return }
            // held still before the lift: no throw
            if t.timestamp - at > 0.08 { speed = 0 }
            if state == .possible { fail() } else { state = .ended }
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            if state == .possible { fail() } else { state = .cancelled }
        }
        override func reset() { super.reset(); finger = nil; Self.busy = false }
    }

    /// any finger down: the pointer takes over (before a tap lands); where it rests is pressed
    /// (FingerDown) until it lifts or moves. never recognizes, so it takes nothing from the views
    final class Down: UIGestureRecognizer {
        private var start = CGPoint.zero
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            let all = event.allTouches ?? touches
            let p = touches.first?.location(in: nil) ?? .zero
            start = p
            MainActor.assumeIsolated {
                Haptics.at = p
                if TouchLog.on {
                    var chain: [String] = []
                    var v = view?.hitTest(p, with: nil)
                    while let x = v, chain.count < 4 { chain.append("\(type(of: x))".prefix(40) + " \(Int(x.convert(x.bounds, to: nil).minX)),\(Int(x.convert(x.bounds, to: nil).minY)) \(Int(x.bounds.width))x\(Int(x.bounds.height))"); v = x.superview }
                    let a = AppModel.current
                    TouchLog.note("down \(Int(p.x)),\(Int(p.y)) page=\(a?.page.rawValue ?? "") details=\(a?.detailStack.count ?? -1) canPull=\(a?.canPullBack ?? false) hits: " + chain.joined(separator: " < "))
                }
                Input.touched()
                Haptics.ready()
                RailState.shared.touched(at: p)
                PageScroll.haltAll()
                Frames.shared.boost()
                FingerDown.shared.held = true
                FingerDown.shared.at = all.count == 1 && !PageScroll.caught ? p : nil
            }
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let p = touches.first?.location(in: nil), hypot(p.x - start.x, p.y - start.y) > 10 else { return }
            MainActor.assumeIsolated { if FingerDown.shared.at != nil { FingerDown.shared.at = nil } }
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift() }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift() }
        private func lift() {
            // what the lift starts (a push, a sheet, the press springing back) runs at 120 hz
            MainActor.assumeIsolated { FingerDown.shared.held = false; FingerDown.shared.at = nil; Frames.shared.boost(1.2) }
            state = .failed
        }
        // another gesture took the finger: no lift comes
        override func reset() { super.reset(); FingerDown.shared.held = false }
    }
}

/// the field takes the keyboard only when asked (open) or touched: the system gave it back by itself
/// whenever a page it had it on showed again, so passing through search brought the keyboard up and down
final class AskedField: UITextField {
    var asked = false
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        asked = true
        super.touchesBegan(touches, with: event)
    }
    override func becomeFirstResponder() -> Bool {
        guard asked else { return false }
        return super.becomeFirstResponder()
    }
    override func resignFirstResponder() -> Bool {
        asked = false
        return super.resignFirstResponder()
    }
}

/// the phone's own keyboard typing into a field, unseen (qml ImeInput): the field's line shows what's
/// typed. `open` changing brings the keyboard up; return is done
struct ImeField: UIViewRepresentable {
    let text: String
    var secret = false
    var limit = 400
    var open = 0
    var words = false
    /// the return key says search
    var search = false
    /// the field itself shows (select, copy, paste): no drawn line over it
    var shown = false
    var size: CGFloat = 26
    var placeholder = ""
    let edited: (String) -> Void
    let done: () -> Void

    func makeUIView(context: Context) -> UITextField {
        let f = AskedField()
        f.alpha = shown ? 1 : 0.02
        f.tintColor = shown ? .white : .clear
        f.textColor = shown ? .white : .clear
        if shown {
            f.font = .systemFont(ofSize: Theme.fs(size), weight: .medium)
            f.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: UIColor.white.withAlphaComponent(0.42)])
        }
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.autocorrectionType = .no
        f.spellCheckingType = .no
        f.autocapitalizationType = words ? .words : .none
        f.returnKeyType = search ? .search : .done
        f.keyboardAppearance = .dark
        f.delegate = context.coordinator
        f.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return f
    }

    func updateUIView(_ f: UITextField, context: Context) {
        context.coordinator.owner = self
        f.isSecureTextEntry = secret
        if f.text != text { f.text = text }
        if context.coordinator.opened != open {
            context.coordinator.opened = open
            DispatchQueue.main.async { (f as? AskedField)?.asked = true; f.becomeFirstResponder() }
        }
    }

    static func dismantleUIView(_ f: UITextField, coordinator: Coordinator) { f.resignFirstResponder() }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var owner: ImeField
        var opened = 0
        init(_ o: ImeField) { owner = o }
        @objc func changed(_ f: UITextField) {
            var t = f.text ?? ""
            if t.count > owner.limit { t = String(t.prefix(owner.limit)); f.text = t }
            MainActor.assumeIsolated { owner.edited(t) }
        }
        func textFieldShouldReturn(_ f: UITextField) -> Bool {
            MainActor.assumeIsolated { owner.done() }
            return false
        }
    }
}
#else
import SwiftUI
/// (ios only: the phone's own keyboard)
struct ImeField: View {
    let text: String
    var secret = false
    var limit = 400
    var open = 0
    var words = false
    var search = false
    var shown = false
    var size: CGFloat = 26
    var placeholder = ""
    let edited: (String) -> Void
    let done: () -> Void
    var body: some View { EmptyView() }
}
#endif
