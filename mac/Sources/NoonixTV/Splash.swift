#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// launch splash (qml Splash): the pink blooms out of the black window while the lockup rises
/// into place (NOONIX_SPLASH_FAST=1: starts there at once), then the kitty glides to the middle while the name slides in behind
/// it, its antennas sway from the move, it smiles, leans in and shrinks away to the middle as
/// the pink fades off the ui. a key, a button, a click or a tap: the quick way out (settings › fast
/// intro: every time, from the card)
@MainActor @Observable
final class SplashModel {
    /// the intro since (pink in, lockup up); nil before the window shows it
    var introStart: Date?
    var introRunning = false
    /// playing since; nil while what's underneath is still loading
    var start: Date?
    /// skipped at (the main run's values freeze there)
    var skipAt: Date?
    /// the ui under it, easing into place as the pink goes
    var uiScale: CGFloat = 1.05
    @ObservationIgnored var onDone: () -> Void = {}
    @ObservationIgnored private var playAsked = false
    @ObservationIgnored private var skipAsked = SplashModel.fast

    /// the iphone/ipad with fast intro: none at all, the black launch screen straight into the app (a pink
    /// card popping up only to zoom away read as a glitch)
    static let enabled: Bool = {
        #if os(iOS)
        if fast { return false }
        #endif
        return ProcessInfo.processInfo.environment["NOONIX_SPLASH"] != "0"
    }()
    /// fast intro's way out on the apple tv: from its pink launch image, slow enough to read as one move
    static let exitMs: Double = {
        #if os(tvOS)
        fast ? 620 : 300
        #else
        300
        #endif
    }()
    /// settings › fast intro, kept beside the app's settings too: the splash is up before the core answers
    static var fast: Bool {
        get { UserDefaults.standard.bool(forKey: "fast_intro") }
        set { UserDefaults.standard.set(newValue, forKey: "fast_intro") }
    }
    static let intro = ProcessInfo.processInfo.environment["NOONIX_SPLASH_FAST"] != "1" && !fast
    /// pink in + the rise, then a breath
    static let introMs = 1100.0
    /// the rise alone
    static let riseMs = 900.0
    /// dev: NOONIX_SPLASH_SLOW=4 for recordings (the main run)
    static let slow = max(0.1, Double(ProcessInfo.processInfo.environment["NOONIX_SPLASH_SLOW"] ?? "") ?? 1)

    /// the window is up: the intro runs while what's underneath loads
    func beginIntro() {
        guard Self.intro, introStart == nil else { return }
        let began = Date()
        introStart = began
        introRunning = true
        Task {
            try? await Task.sleep(for: .milliseconds(Int(Self.riseMs * Self.slow)))
            // the phone's keyboard loads the first time it's asked for (a stall on the way into search): in the
            // breath, where nothing moves
            if Theme.touch { Platform.warmKeyboard() }
            try? await Task.sleep(for: .seconds(max(0, Self.introMs * Self.slow / 1000 - Date().timeIntervalSince(began))))
            introRunning = false
            if playAsked { playAsked = false; play() }
        }
    }

    func play() {
        guard start == nil else { return }
        // after the intro (or once it has run)
        if Self.intro, introStart == nil || introRunning { playAsked = true; return }
        start = Date()
        if skipAsked { skipAsked = false; skip(); return }
        Task {
            try? await Task.sleep(for: .milliseconds(Int(2440 * Self.slow)))
            guard skipAt == nil else { return }
            withAnimation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.72 * Self.slow)) { uiScale = 1 }
            try? await Task.sleep(for: .milliseconds(Int(720 * Self.slow)))
            if skipAt == nil { onDone() }
        }
    }

    func skip() {
        if start == nil { skipAsked = true; return }
        guard start != nil, skipAt == nil else { return }
        skipAt = Date()
        withAnimation(.timingCurve(0.33, 1, 0.68, 1, duration: Self.exitMs / 1000)) { uiScale = 1 }
        Task {
            try? await Task.sleep(for: .milliseconds(Int(Self.exitMs)))
            onDone()
        }
    }
}

/// the pink and the light over it, whole screens: views of their own, so they're drawn once and only fade
/// (inside the frame both were drawn again with every step)
private struct Pink: View {
    /// the overlay's brand ("noonix-tv")
    private static let c1 = Color(red: 0xD9 / 255, green: 0x3D / 255, blue: 0x8A / 255)
    private static let c2 = Color(red: 0x4A / 255, green: 0x0E / 255, blue: 0x2F / 255)

    var body: some View {
        Canvas { ctx, sz in
            ctx.fill(Path(CGRect(origin: .zero, size: sz)),
                     with: .linearGradient(Gradient(colors: [Self.c1, Self.c2]), startPoint: .zero, endPoint: CGPoint(x: sz.width, y: sz.height)))
        }
    }
}

private struct Glow: View {
    private static let glow = (r: 1.0, g: 0.761, b: 0.882, a: 0.14)

    var body: some View {
        Canvas { ctx, sz in
            ctx.scaleBy(x: sz.width, y: sz.height)
            var stops: [Gradient.Stop] = []
            for i in 0...10 {
                let d = Double(i) / 10, g = 1 - d
                let a = Self.glow.a * g * g * (3 - 2 * g)
                stops.append(.init(color: Color(red: Self.glow.r, green: Self.glow.g, blue: Self.glow.b).opacity(a), location: d))
            }
            ctx.fill(Path(CGRect(x: 0, y: 0, width: 1, height: 1)),
                     with: .radialGradient(Gradient(stops: stops), center: CGPoint(x: 0.22, y: 0), startRadius: 0, endRadius: 0.95))
        }
    }
}

struct SplashView: View {
    let model: SplashModel
    let size: CGSize

    private static let parts: [String: NSImage] = {
        var out: [String: NSImage] = [:]
        for n in ["antenna-left", "antenna-right", "head", "eye-left", "eye-right", "eye-happy-left",
                  "eye-happy-right", "features", "mouth", "smile", "blush"] {
            if let i = Platform.bundled(n, "svg", in: "kitty") {
                out[n] = i
            }
        }
        return out
    }()

    var body: some View {
        TimelineView(.animation(paused: model.start == nil && !model.introRunning)) { ctx in
            frame(Self.values(model, now: ctx.date))
        }
        .contentShape(.rect)
        .onTapGesture { model.skip() }
        .onAppear { model.beginIntro() }
    }

    /// everything that moves, at one moment
    struct V {
        var glide: CGFloat = 0, antenna: Double = 0, eyes: CGFloat = 1, mouth: CGFloat = 1
        var smileO: CGFloat = 0, smileS: CGFloat = 0.45, happyO: CGFloat = 0, happyS: CGFloat = 0.4, blush: CGFloat = 0.5625
        var zoom: CGFloat = 1, bg: CGFloat = 1, name: CGFloat = 1
        /// the intro: the pink over the black, the lockup's rise (1 = all the way below) and fade
        var pink: CGFloat = 1, rise: CGFloat = 0, lockup: CGFloat = 1
    }

    static func values(_ m: SplashModel, now: Date) -> V {
        var intro = V()
        if SplashModel.intro {
            let i = m.introStart.map { now.timeIntervalSince($0) * 1000 / SplashModel.slow } ?? 0
            intro.pink = inOutSine(clamp(i / 700))
            intro.rise = 1 - bezier(0.16, 1, 0.3, 1, i / SplashModel.riseMs)
            intro.lockup = outSine(clamp(i / 550))
        }
        guard let start = m.start else { return intro }
        let t = (m.skipAt ?? now).timeIntervalSince(start) * 1000 / SplashModel.slow
        var v = V()
        v.glide = bezier(0.5, 0, 0.1, 1, t / 1000)
        // the antennas, dragged by the glide and springing back
        let swing: [(Double, Double, (Double) -> Double)] = [(310, -7, outSine), (430, 9, inOutSine), (320, -5, inOutSine),
                                                               (280, 2.5, inOutSine), (260, -1, inOutSine), (240, 0, outSine)]
        var at = 0.0, from = 0.0
        for (d, to, ease) in swing {
            if t < at + d { v.antenna = from + (to - from) * ease(max(0, (t - at) / d)); break }
            at += d; from = to; v.antenna = to
        }
        // the smile: eyes close into themselves and open as happy arcs, the mouth grows open
        let e = t - 1160
        v.eyes = 1 - inQuad(clamp(e / 150))
        v.mouth = 1 - inQuad(clamp(e / 120))
        v.smileO = clamp((e - 70) / 140)
        v.smileS = 0.45 + 0.55 * outCubic(clamp((e - 70) / 420))
        v.happyO = clamp((e - 130) / 120)
        v.happyS = 0.4 + 0.6 * outCubic(clamp((e - 130) / 360))
        v.blush = 0.5625 + 0.4375 * inOutSine(clamp(e / 520))
        // lean in, then all the way out to the middle as the pink lifts
        if t < 1920 { v.zoom = 1 } else if t < 2300 { v.zoom = 1 + 0.08 * inOutSine((t - 1920) / 380) } else {
            v.zoom = 1.08 * (1 - bezier(0.6, 0, 0.4, 1, (t - 2300) / 640))
        }
        v.bg = 1 - inOutSine(clamp((t - 2440) / 520))
        if let skip = m.skipAt, m.start != nil {
            let s = now.timeIntervalSince(skip) * 1000, d = SplashModel.exitMs
            v.zoom *= 1 - (d > 300 ? inOutSine(clamp(s / d)) : inCubic(clamp(s / d)))
            v.bg *= 1 - inOutSine(clamp(s / d))
            v.name = 1 - clamp(s / (d / 2))
        }
        return v
    }

    @ViewBuilder private func frame(_ v: V) -> some View {
        let W = size.width, H = size.height
        // the launch card's lockup: an 800x480 box at 62.5 % of the width, centred; icon 168 at
        // x 91, the name 88 bold at x 289 on a baseline of 270.8.
        // higher than wide: larger, the name under the icon and as wide as it; the icon comes down to
        // the middle as the name goes up behind it. all from the same values: a turn midway carries on
        let tall = H > W
        let icon = tall ? min(W * 0.5, H * 0.24) : W * 0.625 / 800 * 168
        let k = icon / 168
        let font = tall ? Self.fontSize(width: icon) : 88 * k
        // the icon's centre at rest, and now
        let restX = tall ? W / 2 : W / 2 - 225 * k, restY = tall ? H / 2 - 28 * k : H / 2
        let cx = restX + (W / 2 - restX) * v.glide, cy = restY + (H / 2 - restY) * v.glide
        // the name's start and baseline from the icon's centre
        let nameX = tall ? -icon / 2 : 114 * k - (Self.nameWidth(font) + 118 * k) * v.glide
        let nameY = tall ? 140 * k - 144 * k * v.glide : 30.8 * k
        let lift = 70 * k * v.rise
        ZStack(alignment: .topLeading) {
            // what the pink blooms out of
            if SplashModel.intro { Color.black.opacity(v.bg) }
            Pink().opacity(v.bg * v.pink)

            // the name, clipped at the icon's centre: it slides in behind the icon and never
            // comes out the other side
            Color.clear
                .frame(width: W, height: H)
                .overlay(alignment: .topLeading) {
                    Text("Noonix TV")
                        .font(.system(size: font, weight: .bold)).tracking(-2 * font / 88)
                        .foregroundStyle(.white)
                        .fixedSize()
                        .alignmentGuide(.top) { d in d[.firstTextBaseline] }
                        .offset(x: nameX + (tall ? W / 2 : 0), y: nameY + (tall ? 0 : H / 2))
                        .opacity(v.name)
                }
                .clipped()
                .offset(x: tall ? cx - W / 2 : cx, y: (tall ? cy : cy - H / 2) + lift)
                .opacity(v.lockup)

            kitty(v)
                .frame(width: 1024, height: 1024, alignment: .topLeading)
                .scaleEffect(v.zoom)
                .scaleEffect(icon / 1024, anchor: .topLeading)
                .frame(width: icon, height: icon, alignment: .topLeading)
                .offset(x: cx - icon / 2, y: cy - icon / 2 + lift)
                .opacity(v.lockup)

            // the top-left light, over everything (the card lights its art too)
            Glow().opacity(v.bg * v.pink).allowsHitTesting(false)
        }
        .frame(width: W, height: H, alignment: .topLeading)
    }

    /// the name's width at a size, known before it's drawn (a turn changes it from one frame to the next)
    private static func nameWidth(_ size: CGFloat) -> CGFloat {
        if let w = widths[size] { return w }
        #if os(macOS)
        let f = NSFont.systemFont(ofSize: size, weight: .bold)
        #else
        let f = UIFont.systemFont(ofSize: size, weight: .bold)
        #endif
        let w = NSAttributedString(string: "Noonix TV", attributes: [.font: f, .kern: -2 * size / 88]).size().width
        widths[size] = w
        return w
    }
    private static var widths: [CGFloat: CGFloat] = [:]
    /// the size that makes it this wide
    private static func fontSize(width: CGFloat) -> CGFloat {
        guard width > 0 else { return 1 }
        let first = 88 * width / nameWidth(88)
        return first * width / nameWidth(first)
    }

    /// the icon's parts in its 1024 units (the svgs' viewboxes)
    @ViewBuilder private func kitty(_ v: V) -> some View {
        ZStack(alignment: .topLeading) {
            Self.plate
            // mirrored, same beat: they spread apart, swing back together and settle
            part("antenna-left", 312, 100, 400, 312, rotate: v.antenna)
            part("antenna-right", 312, 100, 400, 312, rotate: -v.antenna)
            part("head", 232, 300, 560, 544)
            part("eye-left", 376, 544, 88, 112, scale: 0.25 + 0.75 * v.eyes, opacity: v.eyes)
            part("eye-right", 560, 544, 88, 112, scale: 0.25 + 0.75 * v.eyes, opacity: v.eyes)
            part("eye-happy-left", 376, 544, 88, 112, scale: v.happyS, opacity: v.happyO)
            part("eye-happy-right", 560, 544, 88, 112, scale: v.happyS, opacity: v.happyO)
            part("features", 280, 640, 464, 96)
            part("mouth", 456, 688, 112, 48, opacity: v.mouth)
            part("smile", 432, 680, 160, 112, scale: v.smileS, anchor: .top, opacity: v.smileO)
            part("blush", 334, 662, 356, 56, opacity: v.blush)
        }
    }

    /// kitty/plate.svg, drawn: as a picture it was 7 mb of gradient
    private static var plate: some View {
        RoundedRectangle(cornerRadius: 230, style: .circular)
            .fill(LinearGradient(stops: zip(AppIcon.brand, [0, 0.55, 1]).map { .init(color: Color(rgb: $0), location: $1) }, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: 230, style: .circular)
                .fill(RadialGradient(colors: [.white.opacity(0.35), .white.opacity(0)], center: UnitPoint(x: 0.3, y: 0.18), startRadius: 0, endRadius: 768)))
            .frame(width: 1024, height: 1024)
    }

    private func part(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, rotate: Double = 0,
                      scale: CGFloat = 1, anchor: UnitPoint = .center, opacity: CGFloat = 1) -> some View {
        Group {
            if let img = Self.parts[name] { Image(nsImage: img).resizable() } else { Color.clear }
        }
        .frame(width: w, height: h)
        .scaleEffect(scale, anchor: anchor)
        .rotationEffect(.degrees(rotate), anchor: .bottom)
        .opacity(opacity)
        .offset(x: x, y: y)
    }

    // ---- easing
    static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    static func inQuad(_ x: Double) -> Double { x * x }
    static func inCubic(_ x: Double) -> Double { x * x * x }
    static func outCubic(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
    static func outSine(_ x: Double) -> Double { sin(x * .pi / 2) }
    static func inOutSine(_ x: Double) -> Double { -(cos(.pi * x) - 1) / 2 }
    /// css cubic-bezier(x1, y1, x2, y2) at progress x
    static func bezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ x: Double) -> Double {
        let x = clamp(x)
        func b(_ t: Double, _ p1: Double, _ p2: Double) -> Double { 3 * (1 - t) * (1 - t) * t * p1 + 3 * (1 - t) * t * t * p2 + t * t * t }
        var lo = 0.0, hi = 1.0, t = x
        for _ in 0..<30 {
            t = (lo + hi) / 2
            if b(t, x1, x2) < x { lo = t } else { hi = t }
        }
        return b(t, y1, y2)
    }
}
