import SwiftUI
#if os(iOS)
import UIKit
#endif

/// a theme (themes/themes.json; Themes.swift is made from it by tools/themes.py)
struct Look: Identifiable, Equatable {
    let id: String, name: String, sr: String
    /// two hues at a css angle, else one colour down to its deep one
    let two: Bool
    /// no desktop picture shows through it (oled)
    let plain: Bool
    let angle: Double
    let c1: UInt32, c2: UInt32, top: UInt32, deep: UInt32, wideTop: UInt32, wideEnd: UInt32, accent: UInt32, soft: UInt32, fill: UInt32
    /// the app icon's plate in its colours, light to dark
    let icon: [UInt32]

    @MainActor var title: String { UILang.shared.code == "sr" ? sr : name }
    static func == (a: Look, b: Look) -> Bool { a.id == b.id }
    /// one that's gone since is the default
    static func of(_ id: String?) -> Look { all.first { $0.id == id } ?? all[0] }

    /// the one that's on (settings › appearance), kept beside the settings too: the first frame has it already
    @Observable final class Current: @unchecked Sendable {
        var look = Look.of(UserDefaults.standard.string(forKey: "theme"))
    }
    static let current = Current()
    static var now: Look { current.look }
    @MainActor static func pick(_ id: String?) {
        let l = of(id)
        UserDefaults.standard.set(l.id, forKey: "theme")
        guard l != now else { return }
        withAnimation(.easeInOut(duration: 0.32)) { current.look = l }
    }
}

extension Color {
    init(rgb: UInt32) { self.init(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255) }
}

/// the theme's backdrop (qml Sky): what shows where there's no picture, never flat black
struct Dusk: View {
    /// where the covers' shading ends: a cover fades into the page, not into black
    static var top: Color { Color(rgb: Look.now.top) }
    static var deep: Color { Color(rgb: Look.now.deep) }
    @Environment(AppModel.self) private var app
    /// another theme's (its tile in settings)
    var of: Look?
    /// a title page: the deep colour on top, the hues rise from the foot
    var rise = false

    var body: some View {
        let l = of ?? Look.now
        if l.two {
            GeometryReader { g in
                let s = g.size, a = l.angle * .pi / 180, dx = sin(a), dy = -cos(a)
                let half = (abs(s.width * dx) + abs(s.height * dy)) / 2
                let ux = dx * half / max(1, s.width), uy = dy * half / max(1, s.height)
                ZStack {
                    LinearGradient(stops: [.init(color: Color(rgb: l.c1), location: 0.08), .init(color: Color(rgb: l.c2), location: 0.92)],
                                   startPoint: .init(x: 0.5 - ux, y: 0.5 - uy), endPoint: .init(x: 0.5 + ux, y: 0.5 + uy))
                    LinearGradient(stops: rise ? [.init(color: Color(rgb: l.deep), location: 0.3), .init(color: Color(rgb: l.deep).opacity(0.1), location: 1)]
                                       : [.init(color: Color(rgb: l.deep).opacity(0), location: 0), .init(color: Color(rgb: l.deep).opacity(0.82), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
        } else if rise {
            Color(rgb: l.deep)
        } else {
            // an upright phone: down to its deep colour, its pages have no picture behind the rows
            let flat = app.upright || of != nil
            LinearGradient(colors: [Color(rgb: flat ? l.top : l.wideTop), Color(rgb: flat ? l.deep : l.wideEnd)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// the home screen's icon (tools/icons.py): "" the app's own, "dynamic" the theme's by day and the dark one by night
enum AppIcon {
    #if os(iOS)
    @MainActor static var can: Bool { UIApplication.shared.supportsAlternateIcons }
    @MainActor static func put(_ id: String) {
        let id = known(id)
        let name: String? = id.isEmpty ? nil : id == "dynamic" ? "dyn_" + Look.now.id : id
        guard can, UIApplication.shared.alternateIconName != name else { return }
        UIApplication.shared.setAlternateIconName(name) { e in if let e { Dev.mark("icon: \(e.localizedDescription)") } }
    }
    #else
    @MainActor static var can: Bool { false }
    @MainActor static func put(_ id: String) {}
    #endif
    /// one that's gone since (its theme was) is the app's own
    static func known(_ id: String) -> String { id == "dynamic" || id == "white" || Look.all.contains { $0.id == id } ? id : "" }
    static let brand: [UInt32] = [0xFF9BCF, 0xF0559F, 0xB8246E]
    static let white: [UInt32] = [0xFFFFFF, 0xFAFAFC, 0xECECF1]
}

/// settings › appearance: a theme's backdrop or an app icon to pick, its name under it (qml LookTile)
struct LookTile: View {
    static func round(_ upright: Bool, _ u: CGFloat) -> CGFloat { upright ? 16 : 24 * u }
    let cell: SettingsModel.Cell
    let focused: Bool
    let u: CGFloat
    let width: CGFloat
    @Environment(AppModel.self) private var app
    @State private var over = false
    /// a finger down on it: it sinks in like a cover
    @State private var box = PressRect()

    var body: some View {
        let down = Theme.touch && box.down
        let lit = !Theme.touch && Theme.lit(focused, over)
        let icon = !cell.plate.isEmpty
        let w = icon ? min(width, app.upright ? 76 : 150 * u) : width, h = icon ? w : (w * (app.upright ? 1.42 : 0.62)).rounded()
        let round = icon ? w * 0.225 : Self.round(app.upright, u)
        let shape = RoundedRectangle(cornerRadius: round, style: .continuous)
        let accent = cell.look.map { Color(rgb: $0.accent) } ?? Theme.accent
        VStack(spacing: 10 * u) {
            Group { if icon { plate(w) } else { page(w, h) } }
                .frame(width: w, height: h)
                .clipShape(shape)
                .overlay { shape.stroke(Color.white.opacity(0.12), lineWidth: 1) }
                .overlay { shape.stroke(.white, lineWidth: max(1.5, 2.5 * u)).opacity(lit && !cell.on ? 1 : 0) }
                // picked: the theme's own colour round it
                .overlay {
                    let line = max(2, 4 * u), out = 4 * u + line / 2
                    RoundedRectangle(cornerRadius: round + out, style: .continuous).stroke(accent, lineWidth: line).padding(-out).opacity(cell.on ? 1 : 0)
                }
                .scaleEffect(lit ? 1.04 : down ? 0.95 : 1)
                .animation(.spring(duration: 0.3), value: lit)
                .animation(.easeOut(duration: down ? 0.12 : 0.22), value: down)
                .animation(.easeOut(duration: 0.18), value: cell.on)
            Text(cell.label).font(Theme.text(23 * u, cell.on ? .semibold : .regular)).foregroundStyle(cell.on || lit || down ? Theme.fg : Theme.fg2)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(width: width)
        .contentShape(.rect)
        .hover { over = $0 }
        .pressBox(box)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cell.label)
        .accessibilityAddTraits(cell.on ? [.isButton, .isSelected] : .isButton)
    }

    private func page(_ w: CGFloat, _ h: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Dusk(of: cell.look)
            MiniHome(look: cell.look ?? Look.now, s: w / 100, tall: app.upright)
        }
    }

    private func plate(_ w: CGFloat) -> some View {
        ZStack {
            LinearGradient(stops: zip(cell.plate, [0, 0.55, 1]).map { .init(color: Color(rgb: $0), location: $1) }, startPoint: .topLeading, endPoint: .bottomTrailing)
            // by day and by night
            if cell.night {
                HStack(spacing: 0) {
                    Color.clear
                    LinearGradient(colors: [Color(rgb: 0x46464C), Color(rgb: 0x1C1C20)], startPoint: .top, endPoint: .bottom)
                }
            }
            if let i = Platform.bundled(cell.pink ? "icon-pink" : "icon", "svg", in: "kitty") { Image(nsImage: i).resizable().scaledToFit() }
        }
    }
}

/// home in small for the theme tiles (over its backdrop): the page this screen has, the accent where the app
/// has it (qml MiniHome). s: a hundredth of the width
private struct MiniHome: View {
    let look: Look
    let s: CGFloat
    let tall: Bool
    private var accent: Color { Color(rgb: look.accent) }

    private func bit(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: Color = .white) -> some View {
        Capsule().fill(c).frame(width: w * s, height: h * s).offset(x: x * s, y: y * s)
    }
    private func dots(_ d: CGFloat) -> some View {
        HStack(spacing: 1.6 * s) {
            Capsule().fill(accent).frame(width: 4 * d * s, height: d * s)
            ForEach(0..<4, id: \.self) { _ in Circle().fill(.white.opacity(0.3)).frame(width: d * s, height: d * s) }
        }
    }
    private func covers(_ n: Int, _ w: CGFloat, _ h: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: gap * s) {
            ForEach(0..<n, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2.4 * s, style: .continuous).fill(.white.opacity(0.16))
                    .overlay(alignment: .bottom) {
                        if i == 0 {
                            Capsule().fill(.white.opacity(0.3)).frame(height: 1.6 * s)
                                .overlay(alignment: .leading) { Capsule().fill(accent).frame(width: (w - 4) * 0.6 * s) }
                                .padding(2 * s)
                        }
                    }
                    .frame(width: w * s, height: h * s)
            }
        }
    }
    private func tabs(_ w: CGFloat, _ h: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: gap * s) {
            ForEach(0..<4, id: \.self) { i in Capsule().fill(.white.opacity(i == 0 ? 1 : 0.5)).frame(width: w * s, height: h * s) }
        }
    }

    var body: some View {
        if tall { phone } else { wide }
    }

    private var phone: some View {
        ZStack(alignment: .topLeading) {
            bit(7, 9, 30, 6)
            bit(84, 7.5, 9, 9, .white.opacity(0.3))
            RoundedRectangle(cornerRadius: 11.5 * s, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.07)], startPoint: .top, endPoint: .bottom))
                .frame(width: 86 * s, height: 60 * s).offset(x: 7 * s, y: 21 * s)
            bit(13, 50, 42, 5)
            bit(13, 58, 58, 2.6, .white.opacity(0.45))
            bit(13, 64, 74, 11)
            dots(2.2).frame(width: 100 * s).offset(y: 85 * s)
            covers(3, 27, 40, gap: 4).offset(x: 7 * s, y: 93 * s)
            Group {
                bar(69).overlay { tabs(5.5, 5.5, gap: 11) }.offset(x: 7 * s)
                bar(16).offset(x: 77 * s)
            }
            .offset(y: 120 * s)
        }
    }
    private func bar(_ w: CGFloat) -> some View {
        Capsule().fill(Color(rgb: look.deep)).overlay(Capsule().fill(.white.opacity(0.2))).frame(width: w * s, height: 16 * s)
    }

    private var wide: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [.white.opacity(0.13), .white.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(width: 100 * s, height: 40 * s)
            Capsule().fill(.white.opacity(0.16)).frame(width: 44 * s, height: 6.4 * s)
                .overlay { tabs(6.6, 2, gap: 3.6) }.offset(x: 28 * s, y: 4 * s)
            bit(6, 16.5, 29, 4.6)
            bit(6, 23.6, 22, 1.8, .white.opacity(0.45))
            bit(6, 28.6, 15, 6.2, .white.opacity(0.34))
            dots(1.8).offset(x: 24 * s, y: 30.9 * s)
            covers(4, 21, 13.5, gap: 2.6).offset(x: 6 * s, y: 40 * s)
            bit(6, 57.6, 16, 1.8, .white.opacity(0.45))
        }
    }
}
