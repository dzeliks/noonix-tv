#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// the tv app's design tokens (qml/Theme.qml): a 1920x1080 grid scaled to the window, u = height / 1080 (width / 1920 when taller)
enum Theme {
    static let fg = Color.white
    /// every on-screen keyboard's width (search's column, the cards' content), on the 1080 grid
    static let keyboardW: CGFloat = 575
    static let fg2 = Color.white.opacity(0.66)
    /// the small lines under a story: solid (see-through grey dims to nothing over a light backdrop)
    static let meta = Color(red: 0xce / 255, green: 0xcf / 255, blue: 0xd3 / 255)
    /// a story's weight: a little heavier on the tv, it's read from the couch
    #if os(tvOS)
    static let story = Font.Weight.medium
    #else
    static let story = Font.Weight.regular
    #endif
    static let fg3 = Color.white.opacity(0.42)
    /// the theme's: what's picked or how far something is, always flat: no words, icons or main buttons in it.
    /// a switch takes the fill. white says where the focus is; glass is never coloured
    static var accent: Color { Color(rgb: Look.now.accent) }
    static var accentSoft: Color { Color(rgb: Look.now.soft) }
    static var accentFill: Color { Color(rgb: Look.now.fill) }
    /// a progress bar: the accent at rest, deep to light while live (held, pointed at, focused)
    static func barFill(_ live: Bool) -> AnyShapeStyle {
        live ? AnyShapeStyle(LinearGradient(stops: [.init(color: accentFill, location: 0), .init(color: accent, location: 0.55), .init(color: accentSoft, location: 1)],
                                            startPoint: .leading, endPoint: .trailing))
             : AnyShapeStyle(accent)
    }
    static let focusFg = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
    static let cached = Color(red: 1, green: 0xD6 / 255, blue: 0x0A / 255)
    static let danger = Color(red: 1, green: 0x6F / 255, blue: 0x7D / 255)
    static let skeleton = Color.white.opacity(0.1)

    /// a notch or the island on a side, the home bar along the bottom (ios, landscape either way):
    /// content stays clear of them
    nonisolated(unsafe) static var safeSide: CGFloat = 0
    /// each side on its own: iphone duo's outer screen has its camera's strip on one side only
    nonisolated(unsafe) static var safeLeft: CGFloat = 0
    nonisolated(unsafe) static var safeRight: CGFloat = 0
    nonisolated(unsafe) static var safeBottom: CGFloat = 0
    /// the island's room over an upright phone's header
    nonisolated(unsafe) static var safeTop: CGFloat = 0
    /// a finger is what's in use (qml Theme.touch): the system keyboard types, no focus marks
    @MainActor static var touch: Bool { Platform.ios && PointerMode.shared.on }
    /// the system's interactive glass (ios 26 under a finger): it stretches and lights its own edge,
    /// so no drawn rim over it (a rim stays behind when the glass stretches)
    /// a finger pressing a button: quick in, and a springy settle as it lifts
    static let press = Animation.spring(response: 0.2, dampingFraction: 0.7)
    static let release = Animation.spring(response: 0.42, dampingFraction: 0.56)
    @MainActor static var liveGlass: Bool {
        if #available(iOS 26, macOS 26, tvOS 26, *) { return touch }
        return false
    }
    /// a mouse is in use (qml Theme.mouse): the pointer's own controls show (back top left, volume,
    /// full screen). a key ends it
    @MainActor static var mouse: Bool { !Platform.ios && PointerMode.shared.on }
    /// the focus look under the mouse (qml Theme.lit): only while the mouse is on it (the focus stays
    /// where it left, unlit), keys always
    @MainActor static func lit(_ focused: Bool, _ over: Bool) -> Bool { focused && (!mouse || over) }
    /// the words for the remote, or for a finger (qml Theme.say)
    @MainActor static func say(_ remote: String, _ tap: String) -> String { touch ? tap : remote }
    /// the rail sits in the strip the system keeps clear for the camera when it fits there (iphone duo's
    /// outer screen: 84). the plain margin already keeps that strip on both sides, so the rail needs no room
    /// of its own then. 0: it doesn't fit (an iphone's 62, the island in its middle)
    nonisolated(unsafe) static var railStrip: CGFloat = 0
    static func margin(_ u: CGFloat) -> CGFloat { plainMargin(u) + (rail && railStrip == 0 ? railW + 12 : 0) }
    /// pages the rail isn't on (a title, the player, prompts): the left margin without its room
    static func plainMargin(_ u: CGFloat) -> CGFloat { max(96 * u, safeLeft + 20 * u) }
    /// the right margin (the rail's room is on the left only; in the camera's strip it's either side)
    static func rightMargin(_ u: CGFloat) -> CGFloat { max(96 * u, safeRight + 20 * u) }
    /// phones: the side rail instead of the top bar (F1 step 1, landscape; dev: NOONIX_RAIL=0 brings the bar back)
    static let railPhone = Platform.phone && ProcessInfo.processInfo.environment["NOONIX_RAIL"] != "0"
    /// the rail only at a phone's size: a tablet-sized window (iphone duo's inner screen) gets the top bar.
    /// RootView sets it from the size, before the pages lay out
    nonisolated(unsafe) static var rail = railPhone
    /// the rail's width in points: a finger's 44 plus its glass
    static let railW: CGFloat = 60
    /// with its words out, a moment after a tap
    static let railWideW: CGFloat = 176
    /// what the top bar took at the top of a page, given back under the rail: a page's top y
    /// (a grid unit's y as if under the bar) lifted by it, never into the edge
    static func top(_ y: CGFloat, _ u: CGFloat) -> CGFloat { rail ? max(44 * u, (y - 126) * u) : y * u }

    // sf pro is the system face: display/text by size, rounded for the clock
    static func display(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: fs(size), weight: weight) }
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: fs(size), weight: weight) }
    /// a phone's text (qml Theme.fs): the tv's sizes come out too small to read in the hand, so the small
    /// ones grow towards 20 points (more held upright), never under 11. RootView sets it with the size
    nonisolated(unsafe) static var textLift: CGFloat = 0
    static func fs(_ s: CGFloat) -> CGFloat { textLift == 0 || s >= 20 ? s : max(11, s + (20 - s) * textLift) }
    /// one line of `text(size)`, top to bottom (what a line of it takes before any extra spacing)
    static func lineHeight(_ size: CGFloat) -> CGFloat {
        #if canImport(UIKit)
        return UIFont.systemFont(ofSize: fs(size)).lineHeight
        #else
        let f = NSFont.systemFont(ofSize: size); return ceil(f.ascender - f.descender + f.leading)
        #endif
    }
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { .system(size: fs(size), weight: weight, design: .rounded) }

    /// the focus lift every card and button shares (qml SpringAnimation spring 4.2, damping 0.62):
    /// a touch of give, no wobble
    static let lift = Animation.spring(response: 0.3, dampingFraction: 0.84)
    /// the mouse coming onto or leaving something: one ease for its fill, ink, shadow and growth (qml Theme.hoverMs)
    static let hoverEase = Animation.timingCurve(0.215, 0.61, 0.355, 1, duration: 0.17)
    /// a row or page sliding to the focus: no overshoot, and a new target mid-way carries the speed
    /// on (a run of steps glides instead of starting from rest every time)
    static let slide = Animation.spring(response: 0.4, dampingFraction: 1)

    static func time(_ secs: Double) -> String {
        let s = max(0, Int(secs.isFinite ? secs : 0))
        let (h, m, r) = (s / 3600, s / 60 % 60, s % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
    }
    static func runtime(_ mins: Int) -> String {
        guard mins > 0 else { return "" }
        let (h, m) = (mins / 60, mins % 60)
        return h > 0 ? "\(h)h" + (m > 0 ? " \(m)m" : "") : "\(m)m"
    }
    /// made once: a formatter made per call was a share of every title page's first frame (episode dates)
    nonisolated(unsafe) private static let hhmm: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
    nonisolated(unsafe) private static let isoDay: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()
    nonisolated(unsafe) private static let shortDay: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE d MMM"; return f }()
    nonisolated(unsafe) private static let longDay: DateFormatter = { let f = DateFormatter(); f.dateFormat = "d MMM yyyy"; return f }()
    /// the language can change while the app runs: set it on the way in (a no-op when it's the same)
    private static func localized(_ f: DateFormatter) -> DateFormatter {
        let l = UILang.shared.locale
        if f.locale != l { f.locale = l }
        return f
    }

    /// the tv clock: 24 h, like Clock.hhmm
    static func clock(_ d: Date) -> String { hhmm.string(from: d) }
    static func endsAt(_ secs: Double) -> String {
        guard secs > 0 else { return "" }
        return hhmm.string(from: Date().addingTimeInterval(secs))
    }
    /// a moment past: "today at 14:20", "yesterday at 09:05", "Sat 5 Dec at 21:40"
    static func when(_ unix: Double) -> String {
        let d = Date(timeIntervalSince1970: unix), cal = Calendar.current
        let ago = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: Date())).day ?? 99
        let day = ago == 0 ? L("today") : ago == 1 ? L("yesterday") : localized(shortDay).string(from: d)
        return L("%1 at %2", day, clock(d))
    }
    /// "today", "tomorrow", "Sat 25 Oct"
    static func day(_ iso: String) -> String {
        guard let d = isoDay.date(from: String(iso.prefix(10))) else { return "" }
        let cal = Calendar.current
        let diff = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: d)).day ?? 99
        if diff == 0 { return L("today") }
        if diff == 1 { return L("tomorrow") }
        return localized(shortDay).string(from: d)
    }
    static func airDate(_ iso: String?) -> String? {
        guard let iso, let d = isoDay.date(from: String(iso.prefix(10))) else { return nil }
        return localized(longDay).string(from: d)
    }
}

/// decoded artwork at the size it is shown, kept in memory: a picture seen once is instant after
@MainActor
final class ImageStore {
    static let shared = ImageStore()
    private let cache = NSCache<NSString, NSImage>()
    private var running: [String: Task<NSImage?, Never>] = [:]

    init() { cache.totalCostLimit = 400 << 20 }

    private func key(_ url: URL, _ px: Int) -> String { "\(px)|\(url.absoluteString)" }

    func cached(_ url: URL, px: Int) -> NSImage? { cache.object(forKey: key(url, px) as NSString) }

    func load(_ url: URL, px: Int) async -> NSImage? {
        let k = key(url, px)
        if let hit = cache.object(forKey: k as NSString) { return hit }
        if let t = running[k] { return await t.value }
        let t = Task.detached(priority: .userInitiated) { () -> NSImage? in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            // decoded here, off the main thread, never at first draw
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceShouldCacheImmediately: true,
                                         kCGImageSourceCreateThumbnailWithTransform: true,
                                         kCGImageSourceThumbnailMaxPixelSize: px]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        running[k] = t
        let img = await t.value
        running[k] = nil
        if let img { cache.setObject(img, forKey: k as NSString, cost: Int(img.size.width * img.size.height * 4)) }
        return img
    }
}

/// rounded, cropped artwork; a quiet box (and the title after a moment) until it's in
struct Art: View {
    let url: String?
    var radius: CGFloat
    var px = 800
    var placeholder = ""
    var u: CGFloat = 1
    /// another picture of the same title: the one that's there stays until it's in
    var keeps = false

    @State private var img: NSImage?
    @State private var slow = false
    /// already in memory: shown as it is, no fade (a rebuilt card, a tab switched back)
    @State private var instant = false

    init(url: String?, radius: CGFloat, px: Int = 800, placeholder: String = "", u: CGFloat = 1, keeps: Bool = false) {
        self.keeps = keeps
        self.url = url
        self.radius = radius
        self.px = px
        self.placeholder = placeholder
        self.u = u
        let hit = MainActor.assumeIsolated { url.flatMap(URL.init(string:)).flatMap { ImageStore.shared.cached($0, px: px) } }
        _img = State(initialValue: hit)
        _instant = State(initialValue: hit != nil)
    }

    var body: some View {
        ZStack {
            if img == nil {
                RoundedRectangle(cornerRadius: radius).fill(Color.white.opacity(0.08))
                if slow && !placeholder.isEmpty {
                    Text(placeholder)
                        .font(Theme.display(22 * u, .medium))
                        .foregroundStyle(Theme.fg3)
                        .multilineTextAlignment(.center)
                        .padding(16 * u)
                }
            }
            if let img {
                Color.clear
                    .overlay { Image(nsImage: img).resizable().interpolation(.high).scaledToFill() }
                    .clipShape(.rect(cornerRadius: radius))
                    .id(keeps ? ObjectIdentifier(img) : nil)
                    .transition(instant ? .identity : .opacity.animation(.easeOut(duration: 0.22)))
            }
        }
        .task(id: url) {
            slow = false
            guard let s = url, let u = URL(string: s) else { img = nil; return }
            if let hit = ImageStore.shared.cached(u, px: px) { if img !== hit { instant = true; img = hit }; return }
            instant = false
            if keeps, img != nil {
                if let new = await ImageStore.shared.load(u, px: px), !Task.isCancelled { withAnimation(.easeInOut(duration: 0.3)) { img = new } }
                return
            }
            img = nil
            let wait = Task { try? await Task.sleep(for: .milliseconds(120)); if !Task.isCancelled { slow = true } }
            img = await ImageStore.shared.load(u, px: px)
            wait.cancel()
        }
    }
}

/// a clearlogo in a fixed box; the title only when there's no logo (never while it loads)
struct LogoBox: View {
    let url: String?
    let title: String
    var loading = false
    var titleSize: CGFloat
    var leading = false
    /// sits on the box's bottom edge (the player: on the line under it)
    var bottom = false

    @State private var img: NSImage?
    @State private var failed = false
    @State private var instant = false

    init(url: String?, title: String, loading: Bool = false, titleSize: CGFloat, leading: Bool = false, bottom: Bool = false) {
        self.url = url
        self.title = title
        self.loading = loading
        self.titleSize = titleSize
        self.leading = leading
        self.bottom = bottom
        let hit = MainActor.assumeIsolated { url.flatMap(URL.init(string:)).flatMap { ImageStore.shared.cached($0, px: 1200) } }
        _img = State(initialValue: hit)
        _instant = State(initialValue: hit != nil)
    }

    var body: some View {
        let align: Alignment = leading ? (bottom ? .bottomLeading : .leading) : (bottom ? .bottom : .center)
        ZStack(alignment: align) {
            if let img {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: align)
                    .transition(instant ? .identity : .opacity.animation(.easeOut(duration: 0.26)))
            } else if !loading && (url == nil || failed) {
                Text(title)
                    .font(Theme.display(titleSize, .bold))
                    .foregroundStyle(Theme.fg)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(leading ? .leading : .center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: align)
            }
        }
        .task(id: url) {
            failed = false
            guard let s = url, let u = URL(string: s) else { img = nil; return }
            if let hit = ImageStore.shared.cached(u, px: 1200) { if img !== hit { instant = true; img = hit }; return }
            instant = false
            img = nil
            img = await ImageStore.shared.load(u, px: 1200)
            failed = img == nil
        }
    }
}

/// a soft shade behind text over artwork (qml TextShade): each line a rounded bar its own length,
/// blurred, under the text. set on a stack, every text in it gets one
struct TextShade {
    var u: CGFloat
    var strength: Double = 0.28
    /// how far the bars reach past the text and how wide the blur is (a lone short line, a clock,
    /// wants both close: blurred wide it leaves nothing)
    var reach = CGSize(width: 22, height: 8)
    var blur: CGFloat = 32
    /// the clocks: close round the line like a description's rows (qml TopNav/Osd)
    static func clock(u: CGFloat) -> TextShade { TextShade(u: u, strength: 0.17, reach: CGSize(width: 16, height: 6), blur: 16) }
    /// only the lines in this band (in the text's own coordinates) get a bar
    var window: ClosedRange<CGFloat>? = nil
    /// a line's bar fades over this much at the window's edges, as its text does under a soft mask
    /// (on/off at the line's middle flickered while the story rolled)
    var fade: CGFloat = 0
}

/// the bars alone, unblurred: the copy behind the text draws them, the blur is the view's. a renderer's
/// display padding (room for its own blur) moves the line breaks with the ios 27 sdk
@available(macOS 15, iOS 18, tvOS 18, *)
struct ShadeBars: TextRenderer {
    let shade: TextShade
    // the text's own size, said outright: swiftui's default asks dyld for the sdk version on every layout
    func sizeThatFits(proposal: ProposedViewSize, text: TextProxy) -> CGSize { text.sizeThatFits(proposal) }
    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        for line in layout {
            let r = line.typographicBounds.rect
            var a = 1.0
            if let w = shade.window {
                let m = r.midY, f = shade.fade
                a = f > 0 ? Double(min(1, max(0, min(m - w.lowerBound, w.upperBound - m) / f))) : w.contains(m) ? 1 : 0
            }
            guard a > 0 else { continue }
            var c = ctx
            c.opacity = a
            c.fill(Capsule().path(in: r.insetBy(dx: -shade.reach.width * shade.u, dy: -shade.reach.height * shade.u)), with: .color(.black))
        }
    }
}

extension View {
    /// the bars, or before macos 15 / ios 18 (no text renderers) the glyphs themselves in black, a little
    /// fuller: blurred they make the same soft shade
    @ViewBuilder fileprivate func shadeShape(_ s: TextShade) -> some View {
        if #available(macOS 15, iOS 18, tvOS 18, *) {
            textRenderer(ShadeBars(shade: s))
        } else {
            foregroundStyle(.black).shadow(color: .black, radius: s.reach.height * s.u)
        }
    }

    /// the text with its shade behind it: a copy of it drawing only the bars, blurred
    func textShade(_ s: TextShade) -> some View { background { shadeOnly(s) } }
    /// only the shade (a clipped text's, drawn outside its clip)
    func shadeOnly(_ s: TextShade) -> some View {
        shadeShape(s)
            .blur(radius: s.blur * s.u)
            .opacity(s.strength)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// the tv's glass light (qml glass.frag): a crisp rim lit from the top left (weaker across, a
/// reflection opposite) and a soft glint along the lit shoulder
struct GlassRim<S: InsettableShape>: View {
    let shape: S
    let u: CGFloat
    var glint = true

    var body: some View {
        ZStack {
            if glint {
                shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.10), location: 0), .init(color: .white.opacity(0), location: 0.35)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 18 * u)
                    .blur(radius: 9 * u)
                    .clipShape(shape)
            }
            shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.30), location: 0), .init(color: .white.opacity(0.10), location: 0.5),
                                                      .init(color: .white.opacity(0.18), location: 1)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.6 * u)
        }
        .allowsHitTesting(false)
    }
}

/// what the glass looks like: liquid glass on macos / ios / tvos 26 and later, before that a dark
/// material in the same shape (same sizes, same layout)
enum GlassLook: Equatable {
    case regular, tinted(Color), identity, clear

    @available(macOS 26, iOS 26, tvOS 26, *)
    var glass: Glass {
        switch self {
        case .regular: .regular
        case .tinted(let c): .regular.tint(c)
        case .identity: .identity
        case .clear: .clear
        }
    }
}

extension View {
    /// glassEffect where the system has it
    /// interactive: it answers a finger (ios 26: the press swells and glints like the system's bars)
    @ViewBuilder func nxGlass(_ look: GlassLook = .regular, in shape: some Shape, interactive: Bool = false) -> some View {
        if #available(macOS 26, iOS 26, tvOS 26, *) {
            glassEffect(look.glass.interactive(interactive), in: shape)
        } else {
            let tint: Color = if case .tinted(let c) = look { c } else if look == .clear { .white.opacity(0.06) } else { .clear }
            background {
                ZStack {
                    shape.fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
                    shape.fill(tint)
                }
                .opacity(look == .identity ? 0 : 1)
            }
        }
    }

    /// the tv's panel glass (qml Glass kind "panel"): a touch lighter than what's behind (below 0:
    /// darker, over video), lit like the tv's
    /// tall: a panel many screens high (a long list in a scrolling page) gets a plain fill and a rim
    /// without the blurred glint: glass and the blur over its whole height made every slide stutter
    @ViewBuilder func panelGlass(_ radius: CGFloat, u: CGFloat, lift: Double = 0.025, tall: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if tall {
            background { shape.fill(Color(red: 0.16, green: 0.16, blue: 0.19).opacity(0.72)) }
                // one colour: a gradient's rim is drawn by the cpu as a picture as high as the list, again each
                // time its height changed (a lazy list's does as it's scrolled)
                .overlay { shape.strokeBorder(.white.opacity(0.17), lineWidth: 1.6 * u).allowsHitTesting(false) }
        } else {
            nxGlass(.tinted(lift >= 0 ? .white.opacity(lift) : .black.opacity(-lift)), in: shape)
                .overlay { GlassRim(shape: shape, u: u) }
        }
    }
}

/// a small round glass button under a finger: it swells and lights up evenly. not the system's interactive
/// glass, that one stretches toward the finger and a circle comes out an egg
struct RoundGlass: ButtonStyle {
    var look: GlassLook = .tinted(.black.opacity(0.2))
    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        configuration.label
            .contentShape(.circle)
            .background { Circle().fill(.white.opacity(down ? 0.2 : 0)) }
            .nxGlass(look, in: .circle)
            .scaleEffect(down ? 1.1 : 1)
            .animation(down ? Theme.press : Theme.release, value: down)
    }
}

/// GlassGroup as a modifier (a chain of modifiers keeps going)
struct GlassGroupMod: ViewModifier {
    let spacing: CGFloat
    func body(content: Content) -> some View { GlassGroup(spacing: spacing) { content } }
}

/// GlassEffectContainer where the system has it (glass shapes near each other melt together)
struct GlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content
    var body: some View {
        if #available(macOS 26, iOS 26, tvOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

extension View {
    /// a lit row's highlight (qml RowGlass): grey frosted glass instead of white; `rest` while it isn't lit
    @ViewBuilder func rowGlass(_ lit: Bool, radius: CGFloat, rest: Color = .clear, dim: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        background {
            ZStack {
                shape.fill(rest).opacity(lit ? 0 : 1)
                if lit { Color.clear.nxGlass(.tinted(.white.opacity(0.12)), in: shape).opacity(dim ? 0.6 : 1) }
            }
        }
    }
}
