#if os(iOS)
import SwiftUI

/// how far out the page over the tab's own is (1: all the way in, 0: gone)
@MainActor private func layerK(_ app: AppModel) -> CGFloat {
    let k = 1 - min(1, app.layerDrag / max(1, app.size.width))
    if let l = app.listed { return l.out * k }
    return app.page == .settings && app.settings.opened ? k : 0
}

/// a pulled page and the one under it. its own modifier: a frame of the pull lays out nothing else
struct PullShift: ViewModifier {
    @Environment(AppModel.self) private var app
    let under: Bool
    func body(content: Content) -> some View {
        let W = app.size.width, open = app.settings.opened
        content
            .overlay { if under { Color.black.opacity(open ? 0.25 * layerK(app) : 0).allowsHitTesting(false).ignoresSafeArea() } }
            .offset(x: under ? (open ? -0.3 * (W - app.layerDrag) : 0) : app.layerDrag)
    }
}

/// the page's name large on the left, settings and the face (who's watching) on the right. a page over it (a
/// settings section, a row's list): its name and the way back, in and out with the finger
struct UprightHeader: View {
    @Environment(AppModel.self) private var app

    private var root: String {
        switch app.page {
        case .search: L("Search")
        case .settings: L("Settings")
        default: L(app.page.title)
        }
    }

    var body: some View {
        // a row's list has no buttons up here: its name gets their room too
        let tools: CGFloat = app.listed != nil ? 0 : (app.page == .settings ? 0 : 52) + (app.currentProfile == nil ? 0 : 56)
        ZStack(alignment: .leading) {
            Names(root: root, inner: app.listed.map { Lc($0.row.row.title) } ?? (app.settings.opened && app.page == .settings ? SettingsModel.sections[safe: app.settings.section]?.name : nil))
                .padding(.trailing, tools)
            HStack(spacing: 0) { Spacer(minLength: 0); Tools() }
        }
        .padding(.horizontal, 20)
        .padding(.trailing, Upright.strip)
        .frame(height: 52)
    }

    /// settings and the face, gone while a row is open as a list. reads the pull on its own
    private struct Tools: View {
        @Environment(AppModel.self) private var app
        var body: some View {
            HStack(spacing: 12) {
                if app.page != .settings {
                    Button { UprightBar.go(.settings, app) } label: {
                        Image(systemName: "gearshape").font(.system(size: 18, weight: .medium)).foregroundStyle(Theme.fg)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(RoundGlass())
                    .accessibilityLabel(L("Settings"))
                }
                if let p = app.currentProfile {
                    Button { app.openPicker() } label: {
                        Avatar(colour: p.color, letter: String(p.name.prefix(1)).uppercased(), size: 38, image: p.avatar)
                            .frame(width: 44, height: 44)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Who's watching?"))
                }
            }
            .opacity(app.listed == nil ? 1 : 1 - layerK(app))
            .allowsHitTesting(app.listed == nil)
            .accessibilityHidden(app.listed != nil)
        }
    }

    /// reads the pull on its own
    private struct Names: View {
        @Environment(AppModel.self) private var app
        let root: String
        let inner: String?
        var body: some View {
            let k = layerK(app)
            ZStack(alignment: .leading) {
                Text(root).font(.system(size: 32, weight: .bold)).foregroundStyle(Theme.fg).lineLimit(1)
                    .textShade(.clock(u: 0.6))
                    .opacity((1 - k) * (app.page == .settings ? app.settings.fold.list : 1))
                    // the next tab's name is there at once: settings, big in the middle, faded out up here first
                    .animation(nil, value: root)
                if let inner {
                    let from = app.listed.flatMap { $0.flies ? $0.title : nil }
                    HStack(spacing: 12) {
                        Button { app.back() } label: {
                            Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.fg)
                                .frame(width: 40, height: 40)
                        }
                        .buttonStyle(RoundGlass())
                        .opacity(k)
                        // a row's name goes up here from its row and back
                        Text(inner).font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.fg).lineLimit(1)
                            .textShade(.clock(u: 0.6))
                            .opacity(from == nil ? k * (app.listed == nil ? app.settings.fold.page : 1) : 1)
                            .visualEffect { c, g in
                                let f = g.frame(in: .global), t = from == nil ? 0 : 1 - k
                                return c.scaleEffect(1 + (20.0 / 24 - 1) * t, anchor: .leading)
                                    .offset(x: from.map { ($0.minX - f.minX) * t } ?? 0, y: from.map { ($0.midY - f.midY) * t } ?? 0)
                            }
                    }
                    .transition(.opacity)
                }
            }
        }
    }
}

/// the glass tab bar at the bottom: home, movies, shows, library in one capsule, search as its own round
/// button. a tap goes there; a finger held (or slid) on the capsule lifts the pill into the side rail's
/// drop, which follows it from tab to tab with a tick each, and the lift goes there
struct UprightBar: View {
    @Environment(AppModel.self) private var app
    @State private var rail = RailState.bar
    /// the tabs' frames in the capsule
    @State private var tabs: [Int: CGRect] = [:]
    @State private var pressed = false
    @State private var held: Task<Void, Never>?

    static func go(_ p: Page, _ app: AppModel) {
        if app.page == p {
            Haptics.soft(0.5)
            // again: search types, a page over the tab's own goes
            if p == .search { app.search.fieldFocus += 1 } else if app.layerUp { app.closeLayer() }
            return
        }
        Haptics.select()
        withAnimation(RailState.spring) { app.choose(p) }
        app.navFocused = false
    }

    private func tab(at x: CGFloat, near: Bool) -> Int? {
        if let hit = tabs.first(where: { x >= $0.value.minX && x <= $0.value.maxX }) { return hit.key }
        return near ? tabs.min(by: { abs($0.value.midX - x) < abs($1.value.midX - x) })?.key : nil
    }

    /// the tabs (measure: the bar's own; else the drop's larger copy)
    private func row(_ sel: Int?, measure: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(UprightShell.tabs.enumerated()), id: \.element) { i, p in
                let on = i == sel
                let icon = switch p { case .home: "house"; case .movies: "film"; case .shows: "tv"; default: "books.vertical" }
                VStack(spacing: 2) {
                    Image(systemName: icon).font(.system(size: 18, weight: on ? .semibold : .medium)).symbolVariant(on ? .fill : .none)
                        .frame(height: 22)
                    Text(L(p.title)).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                }
                .foregroundStyle(on ? Theme.fg : Theme.fg2)
                // the sign changes at once: a fade had the plain and the filled one over each other under the lens
                .animation(nil, value: on)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .contentShape(.capsule)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("bar")) } action: { if measure, tabs[i] != $0 { tabs[i] = $0; rail.mids[i] = $0.midX; rail.mids[i] = $0.midX } }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { Self.go(p, app) }
            }
        }
        .padding(4)
    }

    var body: some View {
        let W = max(200, app.size.width - 2 * 16 - 12 - 56)
        let box = CGSize(width: W, height: 56)
        let sel = rail.lens ?? UprightShell.tabs.firstIndex(of: app.page)
        let pill = tabs[sel ?? 0]?.size ?? CGSize(width: W / 4, height: 48)
        let full = CGSize(width: pill.width + 14, height: 56 + 14)
        let lo = tabs[0]?.midX ?? 0, hi = tabs[UprightShell.tabs.count - 1]?.midX ?? 0
        HStack(spacing: 12) {
            row(sel, measure: true)
                .frame(width: W)
                // under the drop the tabs give way to its larger copy
                .mask { if rail.dropUp, !RailState.flat { LensHole(rail: rail, lo: lo, hi: hi, box: box, full: full, pill: pill) } else { Rectangle() } }
                .contentShape(.capsule)
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("bar"))
                    .onChanged { v in
                        if !pressed {
                            pressed = true
                            Haptics.ready()
                            held = Task {
                                try? await Task.sleep(for: .milliseconds(260))
                                guard !Task.isCancelled, pressed, rail.lens == nil, let i = tab(at: v.startLocation.x, near: true) else { return }
                                Haptics.pop()
                                lift(i, v.startLocation.x)
                            }
                        }
                        if rail.lens != nil { rail.moved(v.location.x, speed: v.velocity.width) }
                        if rail.lens == nil, abs(v.translation.width) > 10 {
                            held?.cancel()
                            Haptics.select()
                            if let i = tab(at: v.location.x, near: true) { lift(i, v.location.x) }
                        } else if let now = rail.lens, let i = tab(at: v.location.x, near: true), i != now {
                            Haptics.select()
                            withAnimation(RailState.spring) { rail.lens = i }
                        }
                    }
                    .onEnded { v in
                        held?.cancel()
                        pressed = false
                        if let i = rail.lens {
                            rail.land(at: tabs[i]?.midX ?? rail.lensY)
                            // the drop said it already (a tick per tab)
                            if UprightShell.tabs[i] != app.page { app.choose(UprightShell.tabs[i]); app.navFocused = false }
                        } else if let i = tab(at: v.location.x, near: true) {
                            rail.settle()
                            Self.go(UprightShell.tabs[i], app)
                        }
                    })
                .coordinateSpace(.named("bar"))
                .background(alignment: .topLeading) {
                    if let sel, let f = tabs[sel] {
                        Capsule().fill(.white.opacity(0.16))
                            .frame(width: f.width, height: f.height)
                            .position(x: f.midX, y: f.midY)
                            .animation(RailState.spring, value: f)
                            .opacity(rail.dropUp ? 0 : 1)
                            .animation(nil, value: rail.dropUp)
                    }
                    if RailState.flat, rail.dropUp { FlatDrop(rail: rail, lo: lo, hi: hi, box: box, full: full, pill: pill) }
                }
                .nxGlass(.tinted(.black.opacity(0.25)), in: .capsule, interactive: true)
                .overlay(alignment: .topLeading) {
                    if rail.dropUp, !RailState.flat {
                        RailDrop(rail: rail, lo: lo, hi: hi, box: box, full: full, pill: pill, copy: row(sel, measure: false).frame(width: W))
                            .transition(.identity)
                            .allowsHitTesting(false)
                    }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rail.frame = $0 }
                .onDisappear { rail.frame = .zero; held?.cancel(); pressed = false }
            Button { Self.go(.search, app) } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20, weight: app.page == .search ? .semibold : .medium))
                    .foregroundStyle(app.page == .search ? Theme.fg : Theme.fg2)
                    .frame(width: 56, height: 56)
                    .background { if app.page == .search { Circle().fill(.white.opacity(0.16)).padding(4) } }
            }
            .buttonStyle(RoundGlass(look: .tinted(.black.opacity(0.25))))
        }
        .padding(.horizontal, 16)
    }

    private func lift(_ i: Int, _ x: CGFloat) {
        // from the pill on the tab that's open; with none (search, settings) it comes up under the finger
        let at = UprightShell.tabs.firstIndex(of: app.page).flatMap { tabs[$0]?.midX } ?? tabs[i]?.midX ?? x
        rail.lift(i, y: x, rest: at)
    }
}
#endif
