#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI
import QuartzCore
import CNoonix
import GameController
import MediaPlayer
import os

enum Key { case up, down, left, right, ok, back, menu, playPause, ff, rw, pageUp, pageDown, next, stop, home }

/// the player's own keys, which nothing else uses
extension Key { var media: Bool { [.ff, .rw, .pageUp, .pageDown, .next, .stop].contains(self) } }
/// a key that moves or picks: the first of these after the mouse may only bring the selection back
extension Key { var picks: Bool { [.up, .down, .left, .right, .ok].contains(self) } }

/// a real keyboard typing into an on-screen field (qml KeyEntry, ProfileAdd, Search)
enum Typed { case text(String), erase, submit }

/// the mouse is what's in use (observed: the rows' page arrows come and go with it)
/// a finger resting on the screen (ios): what's under it shows pressed. no gesture, so the views'
/// own taps stay free; a finger that moves (a scroll) presses nothing
@MainActor
final class FingerDown {
    static let shared = FingerDown()
    /// a finger is on the screen, resting or moving
    var held = false
    private let boxes = NSHashTable<PressRect>.weakObjects()
    /// each view hears only of its own press: read by all of them, one finger drew every line of a list and
    /// every card of the pages behind it again as it landed, moved and lifted, before a scroll could start
    var at: CGPoint? {
        didSet {
            guard at != oldValue else { return }
            light { [at] b in at.map { b.r.contains($0) } ?? false }
        }
    }
    /// only what's on the layer on top: a row's place is known behind a popup too
    private func light(_ on: (PressRect) -> Bool) {
        let top = AppModel.current?.topLayer ?? 0
        for b in boxes.allObjects {
            let on = b.layer == top && on(b)
            if b.down != on { b.down = on }
        }
    }
    fileprivate func add(_ b: PressRect) { boxes.add(b) }

    /// the last touch or drag: what goes on by itself waits for the hands to rest (RoamClock)
    @ObservationIgnored private(set) var last = Date.distantPast
    @ObservationIgnored private var landed = Date.distantPast
    @ObservationIgnored private var fade: Task<Void, Never>?
    /// the finger landed on a popup's option (slideRow), and it has gone on from there
    @ObservationIgnored private var options = false
    @ObservationIgnored private(set) var sliding = false
    private var option: PressRect? { boxes.allObjects.first { $0.down && $0.act != nil } }

    /// nil: down, but pressing nothing (a second finger, a list caught as it ran)
    func land(_ p: CGPoint?) {
        fade?.cancel()
        held = true
        last = .now
        landed = last
        sliding = false
        at = p
        options = option != nil
        if options { Haptics.select() }
    }

    /// it moved: a press is over, but over options it goes from one to the next, like the system's own menus
    func move(_ p: CGPoint) {
        last = .now
        guard options else { if at != nil { at = nil }; return }
        sliding = true
        let was = option
        light { $0.act != nil && $0.r.contains(p) }
        if let now = option, now !== was { Haptics.select() }
    }

    /// something opened over what's lit, closed, or the page changed. a tap that opened it still fades by itself
    func layered(up: Bool) {
        if up && !held { return }
        fade?.cancel()
        options = false
        at = nil
        light { _ in false }
    }

    /// up again: the option it slid to is picked, a tap stays lit as long as a short press would
    func lift(_ ok: Bool = true) {
        held = false
        last = .now
        if sliding {
            let o = option
            options = false
            at = nil
            light { _ in false }
            if ok { o?.act?() }
            return
        }
        guard ok, at != nil else { at = nil; return }
        let rest = max(0.12, 0.28 - last.timeIntervalSince(landed))
        fade = Task {
            try? await Task.sleep(for: .seconds(rest))
            if !Task.isCancelled { at = nil }
        }
    }
}

/// where a pressable view is on screen, and whether a finger rests on it. the place isn't view state: it moves
/// with every frame of a slide or a scroll, and as state it made every card on the page draw again each frame
@MainActor @Observable
final class PressRect {
    @ObservationIgnored var r = CGRect.zero { didSet { if !known { known = true; FingerDown.shared.add(self) } } }
    @ObservationIgnored private var known = false
    /// what it's drawn on (AppModel.topLayer)
    @ObservationIgnored fileprivate var layer = 0.0
    fileprivate(set) var down = false
    /// an option of a popup: what lifting a finger off it does
    @ObservationIgnored fileprivate var act: (() -> Void)?
}

extension EnvironmentValues {
    /// a popup's options all fit: a finger slides over them (one that scrolls takes the drag itself)
    @Entry var slides = false
    /// which of the things over each other this is on (AppModel.topLayer)
    @Entry var pressLayer = 0.0
}

private struct PressPlace: ViewModifier {
    let box: PressRect
    @Environment(\.pressLayer) private var layer
    func body(content: Content) -> some View {
        let _ = box.layer = layer
        content.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.r = $0 }
    }
}

/// a popup's option: lit for the keys and the mouse as told, for a finger while it's on it (qml Pointer's slide)
struct SlideRow: ViewModifier {
    let lit: Bool
    let radius: CGFloat
    let act: () -> Void
    @Environment(\.slides) private var slides
    @State private var box = PressRect()

    func body(content: Content) -> some View {
        content
            .rowGlass(Theme.touch ? box.down : lit, radius: radius)
            .animation(.easeOut(duration: 0.12), value: box.down)
            .contentShape(.rect)
            .onTap(slides ? nil : .select, perform: act)
            .slides(box, slides ? act : nil)
    }
}

/// dev (NOONIX_TOUCHLOG=1, set by a devicectl launch): what fingers did, into Documents/touch.log, to find
/// out on a real phone what a simulator can't tap
enum TouchLog {
    static let on = ProcessInfo.processInfo.environment["NOONIX_TOUCHLOG"] != nil
    nonisolated(unsafe) private static var file: FileHandle?
    static func note(_ s: @autoclosure () -> String) {
        guard on else { return }
        if file == nil {
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("touch.log")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            file = try? FileHandle(forWritingTo: url)
        }
        let line = String(format: "%.3f ", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)) + s() + "\n"
        file?.write(line.data(using: .utf8)!)
    }
}

/// a soft tick under the finger when a button or a row is pressed (ios; nothing elsewhere). made
/// ready as a finger lands, so it's on time
@MainActor
enum Haptics {
    enum Kind { case soft, select }
    /// settings › system › haptics (kept here too: a tap can come before the core answers)
    static var off: Bool {
        get { UserDefaults.standard.bool(forKey: "haptics_off") }
        set { UserDefaults.standard.set(newValue, forKey: "haptics_off") }
    }
    #if os(iOS)
    // made for the window (ios 17.5+: a generator without a view may stay silent on newer systems)
    private static var gens: (soft: UIImpactFeedbackGenerator, pick: UISelectionFeedbackGenerator,
                              pop: UIImpactFeedbackGenerator, note: UINotificationFeedbackGenerator)?
    private static var made: (soft: UIImpactFeedbackGenerator, pick: UISelectionFeedbackGenerator,
                              pop: UIImpactFeedbackGenerator, note: UINotificationFeedbackGenerator) {
        if let g = gens { return g }
        let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow)
        let g: (UIImpactFeedbackGenerator, UISelectionFeedbackGenerator, UIImpactFeedbackGenerator, UINotificationFeedbackGenerator)
        if #available(iOS 17.5, *), let w {
            g = (UIImpactFeedbackGenerator(style: .soft, view: w), UISelectionFeedbackGenerator(view: w),
                 UIImpactFeedbackGenerator(style: .medium, view: w), UINotificationFeedbackGenerator(view: w))
        } else {
            g = (UIImpactFeedbackGenerator(style: .soft), UISelectionFeedbackGenerator(),
                 UIImpactFeedbackGenerator(style: .medium), UINotificationFeedbackGenerator())
        }
        if w != nil { gens = g }
        return g
    }
    /// where the finger is (the window's points): view-made generators play there
    static var at: CGPoint?
    static func ready() { let g = made; g.soft.prepare(); g.pick.prepare(); g.pop.prepare() }
    /// a hold bringing up a menu: the firmer tap a context menu gives
    static func pop() { guard !off else { return }; TouchLog.note("haptic pop"); fire(made.pop, 0.75) }
    /// something finished well (added to the library, the speed check done)
    static func done() {
        guard !off else { return }
        TouchLog.note("haptic done")
        if #available(iOS 17.5, *), let p = at { made.note.notificationOccurred(.success, at: p) } else { made.note.notificationOccurred(.success) }
    }
    /// a button: a soft tap
    static func soft(_ k: CGFloat = 0.7) { guard !off else { return }; TouchLog.note("haptic soft \(k)"); fire(made.soft, k) }
    /// a switch or a choice in a list: the lighter click a picker gives
    static func select() {
        guard !off else { return }
        TouchLog.note("haptic select")
        if #available(iOS 17.5, *), let p = at { made.pick.selectionChanged(at: p) } else { made.pick.selectionChanged() }
    }
    private static func fire(_ g: UIImpactFeedbackGenerator, _ k: CGFloat) {
        if #available(iOS 17.5, *), let p = at { g.impactOccurred(intensity: k, at: p) } else { g.impactOccurred(intensity: k) }
    }
    #else
    static func ready() {}
    static func soft(_ k: CGFloat = 0.7) {}
    static func select() {}
    static func pop() {}
    static func done() {}
    #endif
}

extension View {
    /// the view's own tap, with the tick that fits it (one gesture: a tick gesture inside a row would
    /// win over the row's tap and swallow it). nil = no tick (a line with nothing to do)
    func onTap(_ kind: Haptics.Kind? = .soft, perform: @escaping () -> Void) -> some View {
        onTapGesture {
            if PageScroll.caught || FingerDown.shared.sliding { return }
            TouchLog.note("tap \(String(describing: kind))")
            switch kind {
            case .soft: Haptics.soft()
            case .select: Haptics.select()
            case nil: break
            }
            perform()
        }
    }

    /// drawn over the page at `z`: a finger lights only what's on the one on top
    func layer(_ z: Double) -> some View { environment(\.pressLayer, z).zIndex(z) }

    /// keeps `box` on the view's place on screen (box.down = pressed)
    func pressBox(_ box: PressRect) -> some View {
        #if os(iOS)
        modifier(PressPlace(box: box))
        #else
        self
        #endif
    }

    /// pressBox for a popup's option: sliding a finger onto it and lifting does `act` (its tap is its own)
    @ViewBuilder func slides(_ box: PressRect, _ act: (() -> Void)?) -> some View {
        if let act {
            let _ = box.act = act
            pressBox(box).onAppear { box.act = act }.onDisappear { box.act = nil }
        } else {
            pressBox(box)
        }
    }
}

@MainActor @Observable
final class PointerMode {
    static let shared = PointerMode()
    var on = false
    /// what pressed the last key: keyboard | pad | remote (the dev fifo stands in for a remote)
    var kind = Platform.tv ? "remote" : "keyboard"
    func pressed(_ k: String) { if kind != k { kind = k }; if !keysSeen { TouchLog.note("keys seen: \(k)"); keysSeen = true } }
    /// a controller, remote or keyboard has been used (or a controller is connected): a phone or
    /// tablet shows its controls settings only then
    var keysSeen = false
    /// the mouse is on a card: with the mouse in use only that card is lifted (moving off lets it down)
    private(set) var onCard = false
    @ObservationIgnored private var cards = Set<UUID>()
    func card(_ id: UUID, _ inside: Bool) {
        if inside { cards.insert(id) } else { cards.remove(id) }
        if onCard != !cards.isEmpty { onCard = !cards.isEmpty }
    }
}

/// how a sheet or the search tab is typed, picked as it opens (qml InputMode): "osk" the glass keyboard
/// (a remote, a pad, apple tv), "keys" the field for a real keyboard and the mouse, "ime" the system's
/// keyboard for a finger. a remote or a pad taking over later brings the glass keyboard up
@MainActor
enum InputMode {
    static var remote: Bool { !PointerMode.shared.on && ["pad", "remote"].contains(PointerMode.shared.kind) }
    static func pick() -> String { Platform.tv || remote ? "osk" : Theme.touch ? "ime" : "keys" }
}

/// every withAnimation in the app goes through here (it shadows swiftui's): a promotion iphone runs
/// what it starts at 120 hz, finger or not. a spring can run past its nominal time, so a second
@discardableResult
func withAnimation<R>(_ animation: Animation? = .default, _ body: () throws -> R) rethrows -> R {
    if animation != nil, Thread.isMainThread { MainActor.assumeIsolated { Frames.shared.boost(1.0) } }
    return try SwiftUI.withAnimation(animation, body)
}

/// until what was just built is laid out and drawn (the main thread answers in time twice in a row): an
/// animation started before that loses its first frames, and what's measured late moves by itself
@MainActor
func calm(most: Double = 0.35) async {
    let end = CACurrentMediaTime() + most
    var good = 0
    while good < 2 {
        let t = CACurrentMediaTime()
        try? await Task.sleep(for: .milliseconds(8))
        let now = CACurrentMediaTime()
        if now > end || Task.isCancelled { return }
        good = now - t < 0.016 ? good + 1 : 0
    }
}

/// one display link for every glide (ios: up to 120 hz on promotion screens). a step returns false once done
@MainActor
final class Frames: NSObject {
    static let shared = Frames()
    private var link: CADisplayLink?
    private var steps: [ObjectIdentifier: (CGFloat) -> Bool] = [:]
    private var last: CFTimeInterval = 0
    /// promotion iphones: swiftui's own animations (page slides, sheets, presses) only run at 120 hz while a
    /// display link asks for it, so one keeps asking a moment past anything that starts one. not a glide:
    /// stopAll leaves it and a tap is never taken as catching one
    private var boostUntil: CFTimeInterval = 0
    func boost(_ secs: Double = 0.9) {
        #if os(iOS)
        boostUntil = max(boostUntil, CACurrentMediaTime() + secs)
        start()
        #endif
    }

    func run(_ key: AnyObject, _ step: @escaping (CGFloat) -> Bool) {
        steps[ObjectIdentifier(key)] = step
        start()
    }
    private func start() {
        guard link == nil else { return }
        #if os(macOS)
        guard let l = (NSApp.keyWindow?.screen ?? NSScreen.main)?.displayLink(target: self, selector: #selector(tick(_:))) else { return }
        #else
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        #endif
        last = 0
        l.add(to: .main, forMode: .common)
        link = l
    }
    func stop(_ key: AnyObject) { steps[ObjectIdentifier(key)] = nil }
    func has(_ key: AnyObject) -> Bool { steps[ObjectIdentifier(key)] != nil }
    /// true: something was gliding
    @discardableResult func stopAll() -> Bool { defer { steps.removeAll() }; return !steps.isEmpty }

    @objc private func tick(_ l: CADisplayLink) {
        let now = l.targetTimestamp
        let dt = CGFloat(last == 0 ? l.targetTimestamp - l.timestamp : min(0.05, now - last))
        last = now
        for (k, step) in steps where !step(max(0.001, dt)) { steps[k] = nil }
        if steps.isEmpty && now >= boostUntil { l.invalidate(); link = nil }
    }
}

/// the wheel on a page, a grid or a row (qml PageWheel): pixels, it moves as one, the focus stays
/// with the mouse. nil = where the keys have it. glides run frame by frame (never a swiftui animation
/// on y: the rows only build the cards in view, and a finger must be able to stop one where it is)
/// a page's content moved by its wheel: only this reads y, so a frame of scrolling lays out nothing but
/// an offset (the page around it, its rows and cards stay as they were)
struct ScrollShift<Content: View>: View {
    let scroll: PageScroll
    /// where the keys have it (y nil)
    var base: CGFloat = 0
    /// the keys' moves slide (off: whoever holds this animates base itself)
    var slides = true
    /// a row: y is how far it moved sideways
    var sideways = false
    @ViewBuilder var content: Content

    var body: some View {
        let y = scroll.y ?? base
        content
            .offset(x: sideways ? -y : 0, y: sideways ? 0 : -y)
            .animation(scroll.y == nil && slides ? Theme.slide : nil, value: y)
    }
}

/// shown once the page is scrolled past a point (a shade under the top bar); reads y on its own
struct ScrollShade<Content: View>: View {
    let scroll: PageScroll
    var base: CGFloat = 0
    let past: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        let on = (scroll.y ?? base) > past
        content
            .opacity(on ? 1 : 0)
            .animation(.easeOut(duration: 0.18), value: on)
    }
}

@MainActor @Observable
final class PageScroll {
    var y: CGFloat? {
        didSet {
            if (y != nil) != free { free = y != nil }
            if bucketH > 0, let y { let b = Int(y / bucketH); if b != bucket { bucket = b } }
        }
    }
    /// a grid builds the lines near y: it reads this (a line's height apart), not y
    @ObservationIgnored var bucketH: CGFloat = 0
    private(set) var bucket = 0
    /// y is set (a finger or the wheel moved the page): flips only at the edges, so a page reads this
    /// instead of y and isn't laid out again for every frame of a scroll
    private(set) var free = false
    @ObservationIgnored var start: CGFloat = 0
    @ObservationIgnored var end: CGFloat = 0
    @ObservationIgnored var tops: [CGFloat] = []
    /// where the rows start in the window, what the bar and its fade cover, the window's height
    @ObservationIgnored var rowsTop: CGFloat = 0
    @ObservationIgnored var clearY: CGFloat = 0
    @ObservationIgnored var height: CGFloat = 0
    @ObservationIgnored private var goal: CGFloat = 0
    /// a row pulled on past either end (the episodes: the next or the previous season)
    @ObservationIgnored var past: ((Int) -> Void)?
    @ObservationIgnored private var pull: CGFloat = 0
    @ObservationIgnored private var quiet = Date.distantPast

    func wheel(_ delta: CGFloat, precise: Bool, u: CGFloat, coasting: Bool = false) {
        // the rest of the swipe that switched (and its coasting) doesn't scroll the new cards: a pause first
        if Date() < quiet { quiet = Date().addingTimeInterval(0.35); return }
        if let past, !coasting {
            let at = y == nil ? start : precise ? y! : goal
            if precise {
                let want = at - delta
                pull = want > end ? pull + want - end : want < 0 ? pull + want : 0
            } else {
                // a notch once the row is at that end already
                pull = at >= end - 1 && delta < 0 ? 1e6 : at <= 1 && delta > 0 ? -1e6 : 0
            }
            if abs(pull) > 140 * u {
                let dir = pull > 0 ? 1 : -1
                pull = 0
                quiet = Date().addingTimeInterval(0.35)
                past(dir)
                return
            }
        }
        if y == nil { goal = start; y = start }
        if precise {
            Frames.shared.stop(self)
            goal = max(0, min(end, (y ?? start) - delta))
            y = goal
        } else {
            // a mouse wheel's lines come sped up by the system already (a quick spin sends 5-10 a
            // notch): squeezed to at most 3 notches, 110 a notch (140 ran a little quick). the glide keeps its
            // speed on a new goal
            let notches = min(3, abs(delta).squareRoot()) * (delta < 0 ? -1 : 1)
            goal = max(0, min(end, goal - notches * 110 * u))
            glide(0.07)
        }
    }
    /// a finger let go at v points a second: it carries on at that speed and slows down like the
    /// system's lists (0.998 a millisecond), stopping at either end
    func fling(_ v: CGFloat) {
        guard y != nil else { return }
        guard abs(v) > 40 else { settle(); return }
        // a row that rests on a card: where this throw would come to rest (0.998 a ms covers v * 0.5 s),
        // the card's edge nearest it, and straight there with the throw's speed (no slow coast first)
        if snap > 0, let now = y {
            let near = byOne ? (v < 0 ? (now / snap).rounded(.up) : (now / snap).rounded(.down)) : ((now - v * 0.5) / snap).rounded()
            spring(to: max(0, min(end, near * snap)), from: -v)
            return
        }
        var vel = -v
        Frames.shared.run(self) { [weak self] dt in
            guard let self, let now = self.y else { return false }
            let to = max(0, min(self.end, now + vel * dt))
            vel *= pow(0.998, dt * 1000)
            self.goal = to
            self.y = to
            let on = abs(vel) > 12 && to > 0 && to < self.end
            // (the frame loop drops this step after it returns: the settling glide goes in after)
            if !on, self.snap > 0 { DispatchQueue.main.async { self.settle() } }
            return on
        }
    }
    /// a row that rests on a card (phones' episodes): a card's width apart, and who hears where it landed
    @ObservationIgnored var snap: CGFloat = 0
    @ObservationIgnored var landed: ((CGFloat) -> Void)?
    /// (the library's pages) a throw goes to the next one, not past it; where it's going, as it sets off
    @ObservationIgnored var byOne = false
    @ObservationIgnored var aimed: ((CGFloat) -> Void)?
    /// (dev verbs) what a finger down on the row does
    @ObservationIgnored var touchDown: (() -> Void)?
    /// a glide or a throw is under way
    var gliding: Bool { Frames.shared.has(self) }
    /// the finger's done: on to the nearest card's edge, then landed
    func settle() {
        guard snap > 0, let now = y else { return }
        spring(to: max(0, min(end, (now / snap).rounded() * snap)), from: 0)
    }
    /// a tapped card comes to the row's start, then landed
    func go(to: CGFloat) {
        if y == nil { y = start }
        spring(to: max(0, min(end, to)), from: 0)
    }
    /// critically damped onto a card from speed v (no bounce, ~0.35 s whatever the way), then landed
    private func spring(to: CGFloat, from v: CGFloat) {
        guard let x0 = y else { return }
        goal = to
        aimed?(to)
        let w: CGFloat = 20, a = x0 - to, b = v + w * a
        var t: CGFloat = 0
        Frames.shared.run(self) { [weak self] dt in
            guard let self else { return false }
            t += dt
            let e = exp(-w * t), off = (a + b * t) * e, vel = (b - w * (a + b * t)) * e
            if abs(off) < 1.5 && abs(vel) < 30 {
                self.y = to
                DispatchQueue.main.async { [weak self] in if let self, let y = self.y { self.landed?(y) } }
                return false
            }
            self.y = max(0, min(self.end, to + off))
            return true
        }
    }
    /// stops a glide where it is (a finger down)
    func halt() { Frames.shared.stop(self) }
    /// straight to a place (a scroll bar's thumb dragged)
    func set(_ to: CGFloat) {
        Frames.shared.stop(self)
        goal = max(0, min(end, to))
        y = goal
    }
    /// a finger down stops every glide; the tap that did it opens nothing (like the system's lists)
    static func haltAll() { caught = Frames.shared.stopAll() }
    static var caught = false
    /// eases y to goal frame by frame (tau: seconds to cover ~63 % of the way)
    private func glide(_ tau: CGFloat, done: (() -> Void)? = nil) {
        Frames.shared.run(self) { [weak self] dt in
            guard let self, let now = self.y else { return false }
            let left = self.goal - now
            if abs(left) < 0.4 { self.y = self.goal; if let done { DispatchQueue.main.async(execute: done) }; return false }
            self.y = now + left * (1 - exp(-dt / tau))
            return true
        }
    }
    /// the keys on the scrolled page: row i comes in whole, the top row ends it
    func reveal(_ i: Int) {
        guard let now = y, tops.indices.contains(i) else { return }
        if i == 0 { halt(); withAnimation(Theme.slide) { y = nil }; return }
        let top = rowsTop + tops[i], bottom = rowsTop + (i + 1 < tops.count ? tops[i + 1] : end + height - rowsTop)
        var to = now
        if top - to < clearY { to = top - clearY } else if bottom - to > height { to = bottom - height }
        goal = max(0, min(end, to))
        glide(0.08)
    }
    /// a key after the mouse: the row kept if at least half of it is in view, else the first such row
    func rowInView(_ current: Int) -> Int {
        let at = y ?? start
        func half(_ i: Int) -> Bool {
            guard tops.indices.contains(i) else { return false }
            let top = rowsTop + tops[i] - at, h = (i + 1 < tops.count ? tops[i + 1] : end + height - rowsTop) - tops[i]
            return min(top + h, height) - max(top, clearY) >= h / 2
        }
        return half(current) ? current : tops.indices.first(where: half) ?? current
    }
}

/// the tv app's input everywhere (Main.qml): arrows / return / escape, the wheel scrolls a page (the
/// arrows elsewhere), right click is back or a card's options, the mouse focuses what it moves over
/// (only real movement counts)
@MainActor
enum Input {
    private static var monitors: [Any] = []
    private static var lastMove = Date.distantPast
    private static var accY: CGFloat = 0
    private static var accX: CGFloat = 0
    /// a trackpad gesture's axis, kept through its coasting: two fingers never go straight, and
    /// event by event the drift kept handing a sideways swipe to the page and back
    private static var axis: (x: Bool, decided: Bool, gx: CGFloat, gy: CGFloat) = (false, false, 0, 0)
    /// holding back leaves from anywhere (input.cpp holdMs)
    static let holdBack = 0.65
    private static var escDown = Date.distantFuture
    private static var escFired = false

    /// the pointer really moved just now (a list sliding under a resting cursor doesn't count, unless
    /// the wheel slid it: then the hover is the mouse's)
    static var pointerLive: Bool { Date().timeIntervalSince(lastMove) < 0.15 || Date().timeIntervalSince(lastWheel) < 0.4 }
    /// the hover may move the focus: not while a scroll is still going (each new row under the mouse
    /// rebuilt the page mid-scroll); rehover's late move picks the row once it lands
    static var hoverLive: Bool { pointerLive && Date().timeIntervalSince(lastWheel) > 0.15 }
    private static var lastWheel = Date.distantPast
    /// the row of cards under the mouse: sideways, the wheel moves it
    static var row: PageScroll?
    /// the story box under the mouse: the wheel scrolls it, not the page
    static var plot: PageScroll?
    #if os(macOS)
    /// the page moved under a resting mouse: a move of nothing, so what's under it now takes the hover
    private static var rehoverTask: Task<Void, Never>?
    private static func rehover() {
        lastWheel = Date()
        rehoverTask?.cancel()
        rehoverTask = Task {
            // once as it moves, once when the glide has landed
            for wait in [40, 300] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !Task.isCancelled, let w = NSApp.keyWindow,
                      let e = NSEvent.mouseEvent(with: .mouseMoved, location: w.mouseLocationOutsideOfEventStream, modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { return }
                NSApp.postEvent(e, atStart: false)
            }
        }
    }
    #else
    private static func rehover() { lastWheel = Date() }
    #endif

    /// the mouse moved last (no key since): lists don't scroll for it, the wheel and keys do
    /// (qml Input.pointing); the rows show their page arrows meanwhile
    static var pointing: Bool { PointerMode.shared.on }
    static var pointerHolds: Bool { pointing && pointerLive }
    /// true: this first key after the mouse only brought the selection back
    static func keyed() -> Bool {
        guard PointerMode.shared.on else { return false }
        PointerMode.shared.on = false
        return AppModel.current?.leaveMouse() ?? false
    }
    #if os(macOS)
    /// a page that scrolls in pixels takes the wheel (true: it did)
    static var wheel: ((NSEvent) -> Bool)?

    /// what a key typed while an on-screen keyboard is up means (nil: a normal key)
    private static func typing(_ e: NSEvent) -> Typed? {
        let cmd = e.modifierFlags.contains(.command), ctrl = e.modifierFlags.contains(.control)
        switch e.keyCode {
        case 36, 76: return .submit
        case 51: return .erase
        default: break
        }
        if cmd, e.charactersIgnoringModifiers == "v" {
            return NSPasteboard.general.string(forType: .string).map { .text($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        guard !cmd, !ctrl, let c = e.characters, c.count == 1, let s = c.unicodeScalars.first,
              s.value >= 32, s.value != 127, !(0xF700...0xF8FF).contains(s.value) else { return nil }
        return .text(c)
    }

    static func install(_ to: @escaping (Key) -> Bool, typed: @escaping (Typed) -> Bool) {
        guard monitors.isEmpty else { return }
        let send = { (k: Key) -> Bool in
            if keyed(), k.picks { return true }
            return to(k)
        }
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { e in
            lastMove = Date()
            PlayerCursor.show()
            if !PointerMode.shared.on { PointerMode.shared.on = true }
            return e
        } as Any)
        // not a key: the mouse stays in charge, the page doesn't jump to the focus
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { e in
            _ = to(PointerMode.shared.onCard ? .menu : .back)
            return nil
        } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            // a notch is 120 in qt; a trackpad sends small precise deltas
            let scale: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 40
            var dx = e.scrollingDeltaX * scale, dy = e.scrollingDeltaY * scale
            if e.modifierFlags.contains(.shift) { dx = dy; dy = 0 }
            if PointerMode.shared.on == false { PointerMode.shared.on = true }
            if e.hasPreciseScrollingDeltas {
                if e.phase == .began || e.phase == .mayBegin { axis = (false, false, 0, 0) }
                if !axis.decided {
                    // the first few points of the swipe pick the way
                    axis.gx += dx; axis.gy += dy
                    if max(abs(axis.gx), abs(axis.gy)) < 3 { return nil }
                    axis = (abs(axis.gx) > abs(axis.gy), true, 0, 0)
                }
                if axis.x { dy = 0 } else { dx = 0 }
            }
            if dy != 0, abs(dy) >= abs(dx), wheel?(e) == true { rehover(); return nil }
            if dx != 0, abs(dx) > abs(dy), let r = row {
                r.wheel(e.hasPreciseScrollingDeltas || e.scrollingDeltaX != 0 ? e.scrollingDeltaX : e.scrollingDeltaY,
                        precise: e.hasPreciseScrollingDeltas, u: AppModel.current?.u ?? 1, coasting: !e.momentumPhase.isEmpty)
                rehover()
                return nil
            }
            // only over the video it's the arrows. elsewhere the lists scroll by themselves
            guard AppModel.current?.wheelSteps == true else { rehover(); return e }
            if e.phase == .began { accX = 0; accY = 0 }
            // a trackpad's coasting after the fingers lift would keep stepping on its own
            if !e.momentumPhase.isEmpty { return nil }
            accY += dy; accX += dx
            // over the video the mouse stays the mouse: up and down turn the volume (like its slider),
            // sideways seeks 10 s
            let step: CGFloat = 40
            var vol = 0.0, seek = 0.0
            while accY >= step { accY -= step; vol += 5 }
            while accY <= -step { accY += step; vol -= 5 }
            while accX >= step { accX -= step; seek -= 10 }
            while accX <= -step { accX += step; seek += 10 }
            if let p = AppModel.current?.player, vol != 0 || seek != 0 {
                if vol != 0 { p.setVolume((p.muted ? 0 : p.volume) + vol) }
                if seek != 0 { p.seek(by: seek) }
                Osd.shared?.show()
            }
            return nil
        } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            PointerMode.shared.pressed("keyboard")
            let typing = NSApp.keyWindow?.firstResponder is NSTextView
            // an on-screen keyboard is up: letters, delete, return and cmd+v type into it
            if !typing, let t = Input.typing(e), typed(t) { return nil }
            let name = Bindings.keyName(e)
            // settings waiting for a key: this one, not what it does
            if !typing, let name, !e.isARepeat, Bindings.shared.captured("keys", name) { return nil }
            let key: Key?
            switch e.keyCode {
            case 126: key = .up
            case 125: key = .down
            case 123: key = typing ? nil : .left
            case 124: key = typing ? nil : .right
            // a text field keeps its keys, all but escape
            case _ where typing: key = e.keyCode == 53 ? .back : nil
            default: key = name.flatMap { Bindings.shared.action("keys", $0) }.flatMap(Bindings.key)
            }
            guard let key else { return e }
            // a held back only counts the time; the first press is back as usual
            if key == .back {
                if !e.isARepeat { escDown = Date(); escFired = false }
                else {
                    if !escFired, Date().timeIntervalSince(escDown) >= holdBack { escFired = true; Platform.quit() }
                    return nil
                }
            }
            return send(key) ? nil : e
        } as Any)
    }
    #else
    /// a page that scrolls in pixels takes a finger's drag (true: it did)
    static var wheel: ((CGFloat) -> Bool)?
    /// a hardware keyboard (ipad): arrows, return, escape and the bound keys; letters type into an
    /// on-screen keyboard that's up
    private static var keyboardOn = false
    private static var shift = false
    /// a touch: the pointer is what's in use (no focus marks, lists don't follow the focus)
    static func touched() {
        lastMove = Date()
        if !PointerMode.shared.on { PointerMode.shared.on = true }
    }
    static func install(_ to: @escaping (Key) -> Bool, typed: @escaping (Typed) -> Bool) {
        guard !keyboardOn else { return }
        keyboardOn = true
        let send = { (k: Key) -> Bool in
            if keyed(), k.picks { return true }
            return to(k)
        }
        func attach(_ kb: GCKeyboard?) {
            kb?.keyboardInput?.keyChangedHandler = { _, _, code, down in
                MainActor.assumeIsolated {
                    if code == .leftShift || code == .rightShift { shift = down; return }
                    guard down else { return }
                    PointerMode.shared.pressed("keyboard")
                    let name = Bindings.keyName(code)
                    if let t = Bindings.typed(code, shift: shift), typed(t) { return }
                    if let name, Bindings.shared.captured("keys", name) { return }
                    let key: Key?
                    switch code {
                    case .upArrow: key = .up
                    case .downArrow: key = .down
                    case .leftArrow: key = .left
                    case .rightArrow: key = .right
                    default: key = name.flatMap { Bindings.shared.action("keys", $0) }.flatMap(Bindings.key)
                    }
                    if let key { _ = send(key) }
                }
            }
        }
        attach(GCKeyboard.coalesced)
        NotificationCenter.default.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) { n in
            MainActor.assumeIsolated { attach(n.object as? GCKeyboard) }
        }
    }
    #endif
}


/// game pads (input.cpp): the buttons by position through the bindings (Controls.swift); the d-pad
/// and the left stick repeat like held arrows (380 ms, then 110)
@MainActor
enum Pads {
    private static var send: ((Key) -> Bool)?
    private static var held: Key?
    private static var repeatTask: Task<Void, Never>?
    private static var stick: Key?
    private static var backHold: Task<Void, Never>?

    static func install(_ f: @escaping (Key) -> Bool) {
        send = { k in
            PointerMode.shared.pressed("pad")
            if Input.keyed(), k.picks { return true }
            return f(k)
        }
        GCController.shouldMonitorBackgroundEvents = false
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { n in
            guard let c = n.object as? GCController else { return }
            MainActor.assumeIsolated { attach(c) }
        }
        GCController.controllers().forEach(attach)
        GCController.startWirelessControllerDiscovery {}
    }

    /// the pad's ok is down (held backspace keeps deleting)
    static var okHeld = false

    private static func attach(_ c: GCController) {
        guard let g = c.extendedGamepad else { return }
        TouchLog.note("pad \(c.vendorName ?? "?")")
        // the simulator always has a virtual pad: there only a press counts
        #if !targetEnvironment(simulator)
        PointerMode.shared.keysSeen = true
        #endif
        let kind = Bindings.kind(c)
        Bindings.shared.padKind = kind
        // buttons by position (input.cpp names), through the bindings
        func button(_ b: GCControllerButtonInput?, _ name: String) {
            b?.pressedChangedHandler = { _, _, down in
                MainActor.assumeIsolated {
                    let action = Bindings.shared.action("pad", name)
                    if action.flatMap(Bindings.key) == .ok { okHeld = down }
                    // holding back leaves from anywhere
                    if action == "BACK" {
                        backHold?.cancel()
                        if down {
                            backHold = Task {
                                try? await Task.sleep(for: .seconds(Input.holdBack))
                                if !Task.isCancelled { Platform.quit() }
                            }
                        }
                    }
                    guard down else { return }
                    // two connected: the hints are for the one in the hands
                    if Bindings.shared.padKind != kind { Bindings.shared.padKind = kind }
                    if Bindings.shared.captured("pad", name) { return }
                    if let k = action.flatMap(Bindings.key) { _ = send?(k) }
                }
            }
        }
        button(g.buttonA, "south")
        button(g.buttonB, "east")
        button(g.buttonX, "west")
        button(g.buttonY, "north")
        button(g.leftShoulder, "lb")
        button(g.rightShoulder, "rb")
        button(g.leftTrigger, "lt")
        button(g.rightTrigger, "rt")
        button(g.buttonOptions, "back")
        button(g.buttonMenu, "start")
        button(g.buttonHome, "guide")
        button(g.leftThumbstickButton, "ls")
        button(g.rightThumbstickButton, "rs")
        if let ds = g as? GCDualSenseGamepad { button(ds.touchpadButton, "touchpad") } else if let d4 = g as? GCDualShockGamepad { button(d4.touchpadButton, "touchpad") }
        func arrow(_ b: GCControllerButtonInput, _ k: Key) {
            b.pressedChangedHandler = { _, _, down in
                MainActor.assumeIsolated { down ? hold(k) : release(k) }
            }
        }
        arrow(g.dpad.up, .up)
        arrow(g.dpad.down, .down)
        arrow(g.dpad.left, .left)
        arrow(g.dpad.right, .right)
        g.leftThumbstick.valueChangedHandler = { _, x, y in
            MainActor.assumeIsolated {
                // past half way on one axis counts as that arrow
                let k: Key? = abs(x) < 0.5 && abs(y) < 0.5 ? nil
                    : abs(x) > abs(y) ? (x > 0 ? .right : .left) : (y > 0 ? .up : .down)
                guard k != stick else { return }
                if let s = stick { release(s) }
                stick = k
                if let k { hold(k) }
            }
        }
    }

    private static func hold(_ k: Key) {
        held = k
        _ = send?(k)
        repeatTask?.cancel()
        repeatTask = Task {
            try? await Task.sleep(for: .milliseconds(380))
            while !Task.isCancelled, held == k {
                _ = send?(k)
                try? await Task.sleep(for: .milliseconds(110))
            }
        }
    }

    private static func release(_ k: Key) {
        guard held == k else { return }
        held = nil
        repeatTask?.cancel()
    }
}

/// the mac's media keys and the now playing controls (qml: the remote's play / ff / rw / next / stop)
@MainActor
enum MediaKeys {
    static func install(_ send: @escaping (Key) -> Bool) {
        let c = MPRemoteCommandCenter.shared()
        func on(_ cmd: MPRemoteCommand, _ k: Key) {
            cmd.addTarget { _ in MainActor.assumeIsolated { send(k) } ? .success : .commandFailed }
        }
        on(c.togglePlayPauseCommand, .playPause)
        on(c.nextTrackCommand, .next)
        on(c.stopCommand, .stop)
        // held ff / rw: each press steps the scrub speed, like the remote
        for (cmd, k) in [(c.seekForwardCommand, Key.ff), (c.seekBackwardCommand, Key.rw)] {
            cmd.addTarget { e in
                guard (e as? MPSeekCommandEvent)?.type != .endSeeking else { return .success }
                return MainActor.assumeIsolated { send(k) } ? .success : .commandFailed
            }
        }
    }

    /// the keys only reach the app while it says it's playing
    static func playing(_ on: Bool, paused: Bool = false) {
        MPNowPlayingInfoCenter.default().playbackState = !on ? .stopped : paused ? .paused : .playing
    }
}

/// dev: NOONIX_KEYS=<fifo> takes a key name a line (up, ok, back, menu, play, ff, rw, pageup,
/// pagedown, next, stop) or text:<abc> / erase / submit, so tests can drive the app over ssh.
/// shot:<png path> draws the window into a file (no screen recording permission over ssh; the
/// system's glass and the video don't show in it)
/// dev: signposts the traces read (Instruments' os_signpost / points of interest)
enum Dev {
    static let log = Logger(subsystem: "io.github.dzeliks.noonix-tv", category: "dev")
    static let poi = OSSignposter(subsystem: "io.github.dzeliks.noonix-tv", category: .pointsOfInterest)
    static func mark(_ name: String) {
        poi.emitEvent("mark", "\(name, privacy: .public)")
        let now = CACurrentMediaTime()
        Task { @MainActor in Probe.note(name, at: now) }
    }
    /// dev: NOONIX_EXP=sample: the probe also samples the main thread's stacks (probe:<file> -> <file>.s)
    static let exp = Set((ProcessInfo.processInfo.environment["NOONIX_EXP"] ?? "").split(separator: ",").map(String.init))
}

enum DevKeys {
    #if os(macOS)
    @MainActor static func shot(_ path: String) {
        guard let w = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { return }
        // the app's own window as the screen shows it (the sdk hides the call, the system still has it)
        typealias Grab = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        if let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
           let img = unsafeBitCast(sym, to: Grab.self)(.null, 1 << 3, UInt32(w.windowNumber), 1 << 0 | 1 << 3)?.takeRetainedValue() {
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            return
        }
        guard let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
    /// the mouse without one (a locked screen takes no real events): move / click / dbl at x,y, window
    /// points from the top left. posted to the app, so they go the way a real one does from there on
    @MainActor static func mouse(_ what: String, _ at: String) {
        let p = at.split(separator: ",").compactMap { Double($0) }
        guard p.count == 2, let w = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { return }
        let spot = NSPoint(x: p[0], y: w.frame.height - p[1])
        let post = { (t: NSEvent.EventType, n: Int, after: Double) in
            DispatchQueue.main.asyncAfter(deadline: .now() + after) {
                if let e = NSEvent.mouseEvent(with: t, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: t == .leftMouseDown ? 1 : 0) {
                    NSApp.postEvent(e, atStart: false)
                }
            }
        }
        post(.mouseMoved, 0, 0)
        guard what != "move" else { return }
        post(.leftMouseDown, 1, 0.03); post(.leftMouseUp, 1, 0.05)
        if what == "dbl" { post(.leftMouseDown, 2, 0.2); post(.leftMouseUp, 2, 0.22) }
    }
    #else
    /// the simulator is shot from outside (simctl io)
    @MainActor static func shot(_ path: String) {}
    #endif
    #if os(iOS)
    @MainActor static func hit(_ arg: String) {
        let parts = arg.split(separator: ":", maxSplits: 1).map(String.init)
        let p = parts.first?.split(separator: ",").compactMap { Double($0) } ?? []
        guard parts.count == 2, p.count == 2, let w = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        var out = ""
        var v = w.hitTest(CGPoint(x: p[0], y: p[1]), with: nil)
        while let x = v { out += "\(type(of: x)) \(x.convert(x.bounds, to: w))\n"; v = x.superview }
        try? out.write(toFile: parts[1], atomically: true, encoding: .utf8)
    }
    /// the window's layers as they are this instant (in-flight animations included); the system's
    /// glass and the video don't show
    @MainActor static func film(_ arg: String) {
        let p = arg.split(separator: ":").map(String.init)
        guard p.count == 3, let secs = Double(p[1]), let fps = Double(p[2]), let w = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        let r = UIGraphicsImageRenderer(bounds: w.bounds, format: f)
        let n = Int(secs * fps)
        for i in 0..<n {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) / fps) {
                let img = r.image { ctx in (w.layer.presentation() ?? w.layer).render(in: ctx.cgContext) }
                try? img.jpegData(compressionQuality: 0.6)?.write(to: dir.appendingPathComponent(String(format: "%@-%03d.jpg", p[0], i)))
            }
        }
    }
    /// the window's size, insets, turn and the camera's area (private, only asked here): safe:<file>
    @MainActor static func safe(_ name: String) {
        guard let w = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first,
              let sc = w.windowScene else { return }
        let i = w.safeAreaInsets
        var out = "size \(w.bounds.size) l=\(i.left) r=\(i.right) t=\(i.top) b=\(i.bottom) turn=\(sc.effectiveGeometry.interfaceOrientation.rawValue)\n"
        let sel = NSSelectorFromString("_exclusionArea")
        if sc.screen.responds(to: sel), let v = sc.screen.value(forKey: "_exclusionArea") { out += "exclusion \(v)\n" }
        out += "camera \(RailState.camera(w))\n"
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? out.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    #endif

    static func install(_ send: @escaping @MainActor (Key) -> Bool, typed: @escaping @MainActor (Typed) -> Bool) {
        let env = ProcessInfo.processInfo.environment
        // a real phone has no fifo: NOONIX_SCRIPT="wait:6;tap:0:1;wait:3;back" runs the same lines from launch
        if let script = env["NOONIX_SCRIPT"] {
            Task { @MainActor in
                for line in script.split(separator: ";").map({ $0.trimmingCharacters(in: .whitespaces) }) {
                    if line.hasPrefix("wait:"), let s = Double(line.dropFirst(5)) { try? await Task.sleep(for: .seconds(s)); continue }
                    handle(line, send: send, typed: typed)
                }
                Dev.log.info("script done")
            }
        }
        guard let path = env["NOONIX_KEYS"] else { return }
        Thread.detachNewThread {
            while true {
                guard let f = fopen(path, "r") else { sleep(1); continue }
                var buf: UnsafeMutablePointer<CChar>?
                var cap = 0
                while getline(&buf, &cap, f) > 0, let buf {
                    let line = String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
                    DispatchQueue.main.async { MainActor.assumeIsolated { handle(line, send: send, typed: typed) } }
                }
                fclose(f)
            }
        }
    }

    @MainActor static func handle(_ line: String, send: @MainActor (Key) -> Bool, typed: @MainActor (Typed) -> Bool) {
        let names: [String: Key] = ["up": .up, "down": .down, "left": .left, "right": .right, "ok": .ok, "back": .back,
                                    "menu": .menu, "play": .playPause, "ff": .ff, "rw": .rw, "pageup": .pageUp,
                                    "pagedown": .pageDown, "next": .next, "stop": .stop]
        #if os(iOS)
        // a finger, without one: touch mode, a page drag, letting go at a speed
        if line == "touch" { Input.touched(); return }
        if line.hasPrefix("drag:"), let d = Double(line.dropFirst(5)) { Input.touched(); _ = Input.wheel?(d); return }
        if line.hasPrefix("fling:"), let v = Double(line.dropFirst(6)) { AppModel.current?.fling(v); return }
        // a finger sideways on the row nearest y (window points): hdrag:<y>:<dx>, hfling:<y>:<v>
        for what in ["hdrag:", "hfling:"] where line.hasPrefix(what) {
            let p = line.dropFirst(what.count).split(separator: ":").compactMap { Double($0) }
            guard p.count == 2, let row = Touch.testRow(near: p[0]), let u = AppModel.current?.u else { return }
            Input.touched()
            row.touchDown?()
            if what == "hdrag:" { row.wheel(p[1], precise: true, u: u) } else { Dev.mark("fling"); row.fling(p[1]) }
            return
        }
        // the side rail without a finger: rail:open (words out, held), rail:lens:<i> (a finger held on tab i), rail:close
        if line == "rail:open" { RailState.shared.hold(); return }
        if line.hasPrefix("rail:lens:"), let i = Int(line.dropFirst(10)) {
            let r = RailState.shared
            // the finger on the tab's middle; the drop lifts out of the selected tab's pill
            let sel = AppModel.current.flatMap { Page.allCases.firstIndex(of: $0.page) } ?? 1
            r.lift(i, y: RailState.tabMid(i), rest: RailState.tabMid(sel))
            return
        }
        // the held finger moved: rail:y:<y in the rail>:<speed>
        if line.hasPrefix("rail:y:") {
            let p = line.dropFirst(7).split(separator: ":").compactMap { Double($0) }
            if p.count == 2 { RailState.shared.moved(p[0], speed: p[1]) }
            return
        }
        // the same on the upright bar: bar:lens:<i>, bar:x:<x in the bar>:<speed>, bar:land:<i>
        if line.hasPrefix("bar:") {
            let p = line.split(separator: ":").map(String.init), b = RailState.bar
            guard p.count >= 3, let n = Double(p[2]) else { return }
            Input.touched()
            switch p[1] {
            case "lens": b.lift(Int(n), y: b.mids[Int(n)] ?? 0, rest: b.mids[UprightShell.tabs.firstIndex(of: AppModel.current?.page ?? .home) ?? 0] ?? 0)
            case "x": b.moved(n, speed: Double(p[safe: 3] ?? "") ?? 0)
            default: b.land(at: b.mids[Int(n)] ?? 0)
            }
            return
        }
        // rail:land:<i> the finger lifts on tab i (it goes there)
        if line.hasPrefix("rail:land:"), let i = Int(line.dropFirst(10)), let p = Page.allCases[safe: i] {
            RailState.shared.land(at: RailState.tabMid(i))
            AppModel.current?.choose(p)
            return
        }
        if line == "rail:close" { RailState.shared.land(at: RailState.tabMid(AppModel.current.flatMap { Page.allCases.firstIndex(of: $0.page) } ?? 1)); RailState.shared.close(); return }
        // a tap on the rail's tab for that page, the way a finger's goes: railtap:<page>
        if line.hasPrefix("railtap:"), let p = Page(rawValue: String(line.dropFirst(8))), let i = Page.allCases.firstIndex(of: p) {
            Input.touched(); Frames.shared.boost(1.2); RailState.shared.tapped(i); return
        }
        // the phone turned: turn:up | turn:side. a settings section: section:<id>. a sheet: sheet:<what>
        if line.hasPrefix("turn:") {
            for sc in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
                sc.requestGeometryUpdate(.iOS(interfaceOrientations: line.hasSuffix("up") ? .portrait : .landscapeRight))
            }
            return
        }
        if line.hasPrefix("section:"), let app = AppModel.current, let i = SettingsModel.sections.firstIndex(where: { $0.id == line.dropFirst(8) }) {
            Input.touched(); app.choose(.settings); app.settings.section = i; app.settings.showNow(); app.settings.inPage = true; app.settings.opened = true; return
        }
        // what a line in settings does: act:theme:wine
        if line.hasPrefix("act:"), let app = AppModel.current { Input.touched(); app.settings.run(.init(label: "", act: String(line.dropFirst(4))), app: app); return }
        // made-up sources from a file, a library tab, setup's steps, a language line dragged by so much
        if line.hasPrefix("fake:"), let app = AppModel.current, let d = app.detailStack.last,
           let data = FileManager.default.contents(atPath: String(line.dropFirst(5))) {
            Input.touched(); app.sources = SourcesModel(target: d.playTarget, known: data); return
        }
        if line.hasPrefix("lib:"), let app = AppModel.current { Input.touched(); app.choose(.library); withAnimation(.easeOut(duration: 0.34)) { app.library.pick(String(line.dropFirst(4)), slide: true) }; return }
        if line == "next", let app = AppModel.current { Input.touched(); app.setup?.next(app: app); return }
        if line.hasPrefix("carry:") {
            let p = line.dropFirst(6).split(separator: ":").compactMap { Double($0) }
            guard p.count == 2, let app = AppModel.current else { return }
            let m = app.setup?.mover ?? app.settings.mover
            Input.touched()
            m.start(Int(p[0]))
            Task {
                for k in 1...20 { try? await Task.sleep(for: .milliseconds(25)); m.drag(p[1] * Double(k) / 20) }
                try? await Task.sleep(for: .milliseconds(1500))
                m.drop(true)
            }
            return
        }
        if line.hasPrefix("pad:"), let app = AppModel.current { Bindings.shared.padKind = String(line.dropFirst(4)); app.inputKind = "pad"; return }
        if line.hasPrefix("sheet:"), let app = AppModel.current {
            Input.touched()
            switch line.dropFirst(6) {
            case "who": app.openPicker()
            case "help": app.help = SourcesHelpModel(topic: "debrid")
            case "news": let w = WhatsNewModel(); app.whatsNew = w; Task { if let d = await WhatsNewModel.fetch() { w.take(d) } }
            case "setup": Task { await app.openSetup(again: true) }
            case "sources": if let d = app.detailStack.last { app.openSources(d.playTarget) }
            default: break
            }
            return
        }
        // the player's subtitle list, its timing box, by ear. an upright page scrolled to y: scroll:<y>
        if ["subs", "timing", "ear"].contains(line), let o = Osd.shared {
            Input.touched()
            if line == "subs" { o.show(); o.picker = "sub" } else if line == "timing" { o.picker = nil; o.openTiming() } else { o.timingPress("ear") }
            return
        }
        if line.hasPrefix("scroll:"), let y = Double(line.dropFirst(7)) {
            func tall(_ v: UIView) -> [UIScrollView] {
                ((v as? UIScrollView).map { $0.contentSize.height > $0.bounds.height + 40 && $0.window != nil ? [$0] : [] } ?? []) + v.subviews.flatMap(tall)
            }
            let all = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).flatMap(tall)
            all.last?.setContentOffset(CGPoint(x: 0, y: y), animated: true)
            return
        }
        if line == "addprofile" { Input.touched(); AppModel.current?.addProfile(); return }
        if line.hasPrefix("srcs:"), let n = Int(line.dropFirst(5)) { Input.touched(); let m = SourcesModel.dev(n); Task { await m.ready(); Dev.mark("in"); AppModel.current?.sources = m }; return }
        if line.hasPrefix("kind:") { withAnimation(.easeOut(duration: 0.24)) { AppModel.current?.search.kind = String(line.dropFirst(5)) }; return }
        if line.hasPrefix("page:"), let p = Page(rawValue: String(line.dropFirst(5))) { Input.touched(); AppModel.current?.choose(p); AppModel.current?.navFocused = false; return }
        // what a finger at x,y (window points) would land on: hit:<x>,<y>:<file>
        if line.hasPrefix("hit:") { hit(String(line.dropFirst(4))); return }
        // what a finger on a card does (RailsPage's point + activate): tap:<row>:<card> on this page
        // ftap: like a finger: down (what's under it shows pressed), 80 ms, up, then the tap
        if line.hasPrefix("tap:") || line.hasPrefix("ftap:") {
            let finger = line.hasPrefix("f")
            let n = line.dropFirst(finger ? 5 : 4).split(separator: ":").compactMap { Int($0) }
            guard n.count == 2, let app = AppModel.current, let r = app.rails[app.page] else { return }
            let shown = r.shown
            guard shown.indices.contains(n[0]), shown[n[0]].items.indices.contains(n[1]) else { return }
            let row = shown[n[0]], it = row.items[n[1]]
            guard finger else { Input.touched(); r.point(row, n[1]); app.activate(row, it); return }
            Task { @MainActor in
                FingerDown.shared.at = CGPoint(x: app.size.width * 0.25, y: app.size.height * 0.75)
                Frames.shared.boost()
                try? await Task.sleep(for: .milliseconds(80))
                FingerDown.shared.at = nil
                Frames.shared.boost(1.2)
                Input.touched(); r.point(row, n[1]); app.activate(row, it)
            }
            return
        }
        // frames of what's on screen for a while: film:<name>:<secs>:<fps> -> documents/<name>-<n>.jpg
        if line.hasPrefix("film:") { film(String(line.dropFirst(5))); return }
        if line.hasPrefix("toast:") { AppModel.current?.toast(String(line.dropFirst(6))); return }
        if line == "ime" { Input.touched(); AppModel.current?.search.imeOpen(); return }
        if line.hasPrefix("safe:") { DevKeys.safe(String(line.dropFirst(5))); return }
        if line == "tapback" { Input.touched(); AppModel.current?.back(); return }
        // a card in the title page's more like this row, as a finger's tap: moretap:<i>
        if line.hasPrefix("moretap:"), let i = Int(line.dropFirst(8)), let app = AppModel.current, let d = app.detailStack.last, let it = d.more.items[safe: i] {
            Input.touched(); Frames.shared.boost(1.2); d.zone = .more; d.more.index = i; app.open(it); return
        }
        // the title page's info page: info (open), infozone:<trailer|cast|facts> (its animated scroll there)
        if line == "info" { Input.touched(); AppModel.current?.detailStack.last?.openInfo(); return }
        if line.hasPrefix("infozone:"), let z = DetailsModel.InfoZone(rawValue: String(line.dropFirst(9))) { AppModel.current?.detailStack.last?.infoZone = z; return }
        // a title page pulled back by x points (pull:<x>), let go (pullend:1 goes back, 0 springs home)
        if line.hasPrefix("pull:"), let x = Double(line.dropFirst(5)) { AppModel.current?.backDrag = x; return }
        if line.hasPrefix("pullend:") { AppModel.current?.endPull(commit: line.hasSuffix("1")); return }
        #endif
        #if os(macOS)
        if line == "fullscreen" { WindowState.shared.toggle(); return }
        #endif
        if line.hasPrefix("mark:") { Dev.mark(String(line.dropFirst(5))); return }
        if let k = names[line] { PointerMode.shared.pressed("remote"); if !(Input.keyed() && k.picks) { _ = send(k) } }
        else if line.hasPrefix("text:") { PointerMode.shared.pressed("keyboard"); _ = typed(.text(String(line.dropFirst(5)))) }
        else if line == "erase" { _ = typed(.erase) }
        else if line == "submit" { _ = typed(.submit) }
        else if line.hasPrefix("shot:") { shot(String(line.dropFirst(5))) }
        // a file straight into the player as a movie (play:<tmdb id>:<path>), no source needed
        else if line.hasPrefix("play:"), let colon = line.dropFirst(5).firstIndex(of: ":"), let tmdb = Int(line[line.index(line.startIndex, offsetBy: 5)..<colon]) {
            let path = String(line[line.index(after: colon)...])
            AppModel.current?.play(PlayTarget(kind: "movie", tmdb: tmdb, title: (path as NSString).lastPathComponent, start: 0), stream: ["addon": "Library", "title": "test", "url": path, "local": true, "headers": [], "resolution": 0, "hdr": [], "audio": [], "languages": [], "score": 0])
        }
        #if os(macOS)
        for what in ["move", "click", "dbl"] where line.hasPrefix(what + ":") { mouse(what, String(line.dropFirst(what.count + 1))) }
        if line.hasPrefix("cursor:") { try? (PlayerCursor.hidden ? "hidden" : "shown").write(toFile: String(line.dropFirst(7)), atomically: true, encoding: .utf8) }
        #endif
        // main thread stalls: "probe" starts counting, "probe:<file>" writes what it saw since
        // (ios: a bare name lands in the app's documents)
        if line == "probe" { Probe.start() }
        if line.hasPrefix("probe:") { Probe.dump(String(line.dropFirst(6))) }
    }
}

/// dev (keys fifo / script only): mac: a 4 ms tick on the main thread, a late tick is a frame the ui
/// couldn't draw. ios: the display link at 120 hz, each gap past 1.5 frames is a frame that didn't come
@MainActor enum Probe {
    #if os(iOS)
    private static var link: CADisplayLink?
    private final class Tick: NSObject { @objc func step(_ l: CADisplayLink) { MainActor.assumeIsolated { Probe.tick(l.timestamp) } } }
    private static let target = Tick()
    #else
    private static var timer: Timer?
    #endif
    private static var last = 0.0, ticks = 0, missed = 0, over25 = 0, over50 = 0, worst = 0.0
    private static var gaps: [Double] = []
    /// when (since start) the long gaps and the marks came
    private static var t0 = 0.0, events: [(Double, String)] = []
    static func note(_ name: String, at t: Double) { if t0 > 0 { events.append((t, "mark " + name)) } }
    static func start() {
        (last, ticks, missed, over25, over50, worst) = (0, 0, 0, 0, 0, 0)
        gaps = []; events = []; t0 = CACurrentMediaTime()
        if Dev.exp.contains("sample") { nx_sampler_start() }
        #if os(iOS)
        link?.invalidate()
        let l = CADisplayLink(target: target, selector: #selector(Tick.step(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 120, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
        #else
        timer?.invalidate()
        let t = Timer(timeInterval: 0.004, repeats: true) { _ in MainActor.assumeIsolated { tick(CACurrentMediaTime()) } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        #endif
    }
    fileprivate static func tick(_ now: Double) {
        defer { last = now }
        guard last > 0 else { return }
        let gap = (now - last) * 1000
        ticks += 1; worst = max(worst, gap); gaps.append(gap)
        if gap > 12.5 { missed += Int((gap / 8.33).rounded()) - 1; events.append((now - gap / 1000, String(format: "gap %.1f", gap))) }
        if gap > 25 { over25 += 1 }
        if gap > 50 { over50 += 1 }
    }
    static func dump(_ name: String) {
        var path = name
        #if os(iOS)
        if !name.hasPrefix("/") { path = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(name).path }
        link?.invalidate(); link = nil
        #else
        timer?.invalidate(); timer = nil
        #endif
        let sorted = gaps.sorted(), p = { (q: Double) in sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * q))] }
        let out = String(format: "ticks %d  missed %d  >25ms %d  >50ms %d  worst %.0fms  p50 %.1f  p95 %.1f  p99 %.1f\n",
                         ticks, missed, over25, over50, worst, p(0.5), p(0.95), p(0.99))
            + events.sorted { $0.0 < $1.0 }.map { String(format: "%8.1f  ", ($0.0 - t0) * 1000) + $0.1 }.joined(separator: "\n") + "\n"
        t0 = 0
        if Dev.exp.contains("sample") { nx_sampler_stop(path + ".s") }
        try? out.write(toFile: path, atomically: true, encoding: .utf8)
    }
}
