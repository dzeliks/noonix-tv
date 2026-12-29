import SwiftUI
#if os(iOS)
import UIKit
#endif

/// a theme (themes/themes.json; Themes.swift is made from it by tools/themes.py)
struct Look: Identifiable, Equatable {
    let id: String, name: String, sr: String
    /// two hues at a css angle, else one colour down to its deep one
    let two: Bool, angle: Double
    let c1: UInt32, c2: UInt32, top: UInt32, deep: UInt32, wideTop: UInt32, wideEnd: UInt32, accent: UInt32, onAccent: UInt32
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
        let name: String? = id.isEmpty ? nil : id == "dynamic" ? "dyn_" + Look.now.id : id
        guard can, UIApplication.shared.alternateIconName != name else { return }
        UIApplication.shared.setAlternateIconName(name) { e in if let e { Dev.mark("icon: \(e.localizedDescription)") } }
    }
    #else
    @MainActor static var can: Bool { false }
    @MainActor static func put(_ id: String) {}
    #endif
    static let brand: [UInt32] = [0xFF9BCF, 0xF0559F, 0xB8246E]
    static let white: [UInt32] = [0xFFFFFF, 0xFAFAFC, 0xECECF1]
}

/// settings › appearance: a theme's backdrop or an app icon to pick, its name under it (qml LookTile)
struct LookTile: View {
    let cell: SettingsModel.Cell
    let focused: Bool
    let u: CGFloat
    let width: CGFloat
    @Environment(AppModel.self) private var app
    @State private var over = false

    var body: some View {
        let lit = !Theme.touch && Theme.lit(focused, over)
        let icon = !cell.plate.isEmpty
        let w = icon ? min(width, app.upright ? 76 : 150 * u) : width, h = icon ? w : (w * 0.62).rounded()
        let round = icon ? w * 0.225 : app.upright ? 16 : 24 * u
        let shape = RoundedRectangle(cornerRadius: round, style: .continuous)
        let accent = cell.look.map { Color(rgb: $0.accent) } ?? Theme.accent
        VStack(spacing: 10 * u) {
            Group { if icon { plate(w) } else { page(w, h) } }
                .frame(width: w, height: h)
                .clipShape(shape)
                .overlay { if !icon { shape.stroke(Color.white.opacity(0.12), lineWidth: 1) } }
                .overlay { shape.stroke(.white, lineWidth: max(1.5, 2.5 * u)).opacity(lit && !cell.on ? 1 : 0) }
                // picked: the theme's own colour round it
                .overlay {
                    let line = max(2, 4 * u), out = 4 * u + line / 2
                    RoundedRectangle(cornerRadius: round + out, style: .continuous).stroke(accent, lineWidth: line).padding(-out).opacity(cell.on ? 1 : 0)
                }
                .scaleEffect(lit ? 1.04 : 1)
                .animation(.spring(duration: 0.3), value: lit)
                .animation(.easeOut(duration: 0.18), value: cell.on)
            Text(cell.label).font(Theme.text(23 * u, cell.on ? .semibold : .regular)).foregroundStyle(cell.on || lit ? Theme.fg : Theme.fg2)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(width: width)
        .contentShape(.rect)
        .onHover { over = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cell.label)
        .accessibilityAddTraits(cell.on ? [.isButton, .isSelected] : .isButton)
    }

    /// a page in small: a title, a button, a row of covers
    private func page(_ w: CGFloat, _ h: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Dusk(of: cell.look)
            Capsule().fill(.white).frame(width: w * 0.34, height: max(3, h * 0.07)).offset(x: w * 0.09, y: h * 0.17)
            Capsule().fill(Color(rgb: cell.look?.accent ?? 0)).frame(width: w * 0.2, height: max(4, h * 0.11)).offset(x: w * 0.09, y: h * 0.33)
            HStack(spacing: w * 0.035) {
                ForEach(0..<4, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: h * 0.05, style: .continuous).fill(.white.opacity(0.13)).frame(width: w * 0.178, height: h * 0.27)
                }
            }
            .offset(x: w * 0.09, y: h * 0.58)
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
