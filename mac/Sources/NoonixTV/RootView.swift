import SwiftUI
import UniformTypeIdentifiers
#if !os(macOS)
import UIKit
#endif

/// the window: pages under the top bar, details over them, then sources, the finder, the player
struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Dusk()
                if g.size.width > 0 {
                    content.coordinateSpace(.named("root")).scaleEffect(app.splash?.uiScale ?? 1)
                    if let s = app.splash { SplashView(model: s, size: g.size).zIndex(30) }
                    if let e = app.dataError { DataErrorView(error: e).zIndex(31) }
                }
            }
            .onChange(of: g.size, initial: true) {
                #if !os(macOS)
                // the notch and the home bar (qml Main safeProbe): set before the size makes it all lay out again
                if let w = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first {
                    Theme.safeSide = max(w.safeAreaInsets.left, w.safeAreaInsets.right)
                    Theme.safeBottom = w.safeAreaInsets.bottom
                }
                #endif
                app.size = g.size
                #if os(iOS)
                Launch.upright(app.playing && Platform.phone && min(g.size.width, g.size.height) >= 600)
                #endif
            }
            #if os(iOS)
            .onChange(of: app.playing) { Launch.upright(app.playing && Platform.phone && min(g.size.width, g.size.height) >= 600) }
            #endif
            .onChange(of: app.watchingNow, initial: true) { if app.watchingNow { app.watchStarted() } }
            .onChange(of: app.currentProfile?.id) { if app.watching { app.reloginCheck() } }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private func page(_ p: Page) -> some View {
        switch p {
        case .home, .movies, .shows:
            if let r = app.rails[p] { RailsPage(rails: r).id(ObjectIdentifier(r)) }
        case .library: LibraryPage()
        case .search: SearchPage()
        case .settings: SettingsPage()
        }
    }

    @ViewBuilder private var content: some View {
        let W = app.size.width
        let slides = AppModel.slides
        // the page under the top title page: a third of the way out, back in as the top one leaves
        let under = slides ? -0.3 * max(0, W - app.backDrag) : 0
        let covered = !app.detailStack.isEmpty
        ZStack(alignment: .topLeading) {
            // the app itself; under setup it's a blurred window in the middle (qml Setup frame).
            // not under the player: the pages keep their place in their models
            if !app.covered {
            ZStack(alignment: .topLeading) {
                // a page stays built once shown or warmed, a switch only shows another one
                // (settings is made each time: it starts over on its first section)
                ZStack(alignment: .topLeading) {
                    ForEach(Page.allCases.filter { $0 == app.page || $0 == app.pageBehind || ($0 != .settings && app.built.contains($0)) }) { p in
                        page(p)
                            // one layer: a fade would thin its shading along with the rest
                            .compositingGroup()
                            .opacity(p == app.page || p == app.pageBehind ? 1 : 0)
                            .allowsHitTesting(p == app.page)
                            .environment(\.pageLive, p == app.page && app.detailStack.isEmpty)
                            .zIndex(p == app.page ? 1 : p == app.pageBehind ? 0.5 : 0)
                    }
                }
                .animation(.easeInOut(duration: AppModel.pageFade), value: app.page)
                .offset(x: covered ? under : 0)
                .overlay { if slides, covered { Color.black.opacity(0.25 * (1 - app.backDrag / max(1, W))).allowsHitTesting(false) } }

                // the bar goes with its page: a title page slides in over both (kept while it does),
                // and back they come in together
                if !covered || (app.detailStack.count == 1 && (app.backDrag > 0 || (slides && app.stackPushing))) {
                    TopNav()
                        .transition(!slides ? .opacity : .asymmetric(insertion: .offset(x: -0.3 * W), removal: .identity))
                        .offset(x: covered ? under : 0)
                        .opacity(slides && covered ? 0.75 + 0.25 * app.backDrag / max(1, W) : 1)
                }

                ForEach(app.detailStack) { d in
                    let top = d === app.detailStack.last
                    // the one under the top: drawn while the top is pulled, or slides in over it
                    let below = slides && app.detailStack.count > 1 && d === app.detailStack[app.detailStack.count - 2]
                        && (app.backDrag > 0 || app.stackPushing)
                    if top || below {
                        // one layer: a fade would thin its shading along with the rest
                        DetailsView(model: d)
                            .compositingGroup()
                            .overlay { if below { Color.black.opacity(0.25 * (1 - app.backDrag / max(1, W))).allowsHitTesting(false) } }
                            // the top page's edge casts a soft shade on the one it slides over
                            .background(alignment: .leading) {
                                if slides, top, app.detailStack.count > 0 {
                                    LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .leading, endPoint: .trailing)
                                        .frame(width: 30 * app.u).offset(x: -30 * app.u)
                                }
                            }
                            .offset(x: top ? app.backDrag : under)
                            .allowsHitTesting(top)
                            // pushed: in from the right edge. back: the one under comes in from a third out
                            .transition(!slides ? .opacity : app.stackPushing ? .move(edge: .trailing)
                                        : .asymmetric(insertion: .offset(x: -0.3 * W), removal: .move(edge: .trailing)))
                            .zIndex(top ? 1 : 0.9)
                    }
                }
            }
            .modifier(SetupWindow(reveal: app.setup?.reveal, u: app.u))
            }

            if !Net.shared.online && !app.playing && app.setup == nil && app.splash == nil {
                OfflinePill().transition(.opacity).zIndex(1.5)
            }
            if let s = app.sources {
                SourcesView(model: s).transition(.opacity).zIndex(2)
            }
            if app.playing {
                PlayerView(player: app.player).transition(.opacity).zIndex(3)
            }
            if let f = app.finder, f.shown {
                FinderView(model: f).transition(.opacity).zIndex(4)
            }
            if let m = app.menu {
                CardMenuView(model: m).transition(.opacity).zIndex(4.5)
            }
            // slides in from the right edge with a spring, out quickly
            if let t = app.toastText {
                ToastView(text: t)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).animation(.spring(response: 0.5, dampingFraction: 0.82)),
                                            removal: .move(edge: .trailing).animation(.easeIn(duration: 0.24))))
                    .zIndex(7)
            }
            if let p = app.picker {
                ProfilePicker(model: p).transition(.opacity).zIndex(5)
            }
            if let t = app.trakt {
                TraktCodeView(model: t).transition(.opacity.combined(with: .scale(scale: 0.96))).zIndex(6)
            }
            if let t = app.traktChoice {
                TraktChoiceView(model: t).transition(.opacity.combined(with: .scale(scale: 0.96))).zIndex(8.7)
            }
            if let s = app.site {
                SiteCardView(model: s).transition(.opacity.combined(with: .scale(scale: 0.96))).zIndex(6)
            }
            if let s = app.setup {
                SetupView(model: s).transition(.opacity).zIndex(5.5)
            }
            // the profile card floats over the picker or the wizard, which show through its glass
            if let p = app.profileEdit {
                ProfileEditView(model: p).transition(.opacity.combined(with: .scale(scale: 0.96))).zIndex(5.8)
            }
            if let c = app.exitChoice {
                ExitPromptView(choice: c).transition(.opacity).zIndex(9)
            }
            if let c = app.confirm {
                ConfirmView(model: c).transition(.opacity).zIndex(9.4)
            }
            if let e = app.extSheet {
                ExtensionSheetView(model: e).transition(.opacity).zIndex(8.8)
            }
            if let f = app.folderPicker {
                FolderPickerView(model: f).transition(.opacity).zIndex(8.8)
            }
            if let p = app.profileSheet {
                ProfileSheetView(model: p).transition(.opacity).zIndex(8.8)
            }
            if let h = app.help {
                SourcesHelpView(model: h).transition(.opacity).zIndex(9)
            }
            if let c = app.choices {
                ChoicesView(model: c).transition(.opacity).zIndex(9.2)
            }
            if let b = app.bindSheet {
                BindSheetView(model: b).transition(.opacity).zIndex(9.2)
            }
            if let s = app.speed {
                SpeedCheckView(model: s).transition(.opacity).zIndex(9.2)
            }
            // the key card slides up into place and drops away, the page dims behind it. over every
            // sheet: the folder picker and the extension sheet ask for text too
            if app.entry.isOpen {
                Color.black.opacity(0.35).ignoresSafeArea().transition(.opacity).zIndex(9.5)
                    .onTapGesture { app.entry.cancel() }
                KeyEntryView(model: app.entry)
                    .transition(.asymmetric(
                        insertion: .offset(y: 280 * app.u).combined(with: .opacity).animation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.44)),
                        removal: .offset(y: 280 * app.u).combined(with: .opacity).animation(.easeIn(duration: 0.23))))
                    .zIndex(9.6)
            }
        }
        // a push and a pop like the system's navigation stack (a fade on apple tv)
        .animation(AppModel.slides ? .spring(response: 0.42, dampingFraction: 0.94) : .easeInOut(duration: 0.26), value: app.detailStack.count)
        .animation(.easeOut(duration: 0.22), value: app.sources == nil)
        .animation(.easeOut(duration: 0.22), value: app.finder?.shown == true)
        .animation(.easeInOut(duration: 0.3), value: app.playing)
        .animation(.easeOut(duration: 0.22), value: app.picker == nil)
        .animation(.easeOut(duration: 0.18), value: app.choices == nil)
        .animation(.easeOut(duration: 0.18), value: app.bindSheet == nil)
        .animation(.easeOut(duration: 0.2), value: app.speed == nil)
        .animation(.easeOut(duration: 0.18), value: app.menu == nil)
        .animation(.easeOut(duration: 0.22), value: app.toastText)
        .animation(.easeOut(duration: 0.22), value: app.trakt == nil)
        .animation(.easeOut(duration: 0.22), value: app.site == nil)
        .animation(.easeOut(duration: 0.2), value: app.profileEdit == nil)
        .animation(.easeOut(duration: 0.23), value: app.entry.isOpen)
        .animation(.easeOut(duration: 0.18), value: app.help == nil)
        .animation(.easeOut(duration: 0.18), value: app.extSheet == nil)
        .animation(.easeOut(duration: 0.18), value: app.folderPicker == nil)
        .animation(.easeOut(duration: 0.18), value: app.profileSheet == nil)
        .animation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.18), value: app.exitChoice == nil)
        .animation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.18), value: app.confirm == nil)
        #if os(iOS)
        .fileImporter(isPresented: Binding(get: { app.systemFile != nil }, set: { _ in }), allowedContentTypes: [.item],
                      allowsMultipleSelection: false,
                      onCompletion: { r in let f = app.systemFile; app.systemFile = nil; f?.finish((try? r.get())?.first) },
                      onCancellation: { let f = app.systemFile; app.systemFile = nil; f?.finish(nil) })
        #endif
    }
}

/// the app as a blurred window in the middle while setup runs (reveal 0) -> the whole screen,
/// sharp (reveal 1); darker by scaling, not subtracting: the empty app's placeholders still show
private struct SetupWindow: ViewModifier {
    let reveal: CGFloat?
    let u: CGFloat

    func body(content: Content) -> some View {
        if let r = reveal {
            // a phone: the steps fill the screen, so no window in the middle (its edges cut through
            // the safe area in landscape), the whole app just blurs and darkens behind them
            let win = !Platform.phone
            content
                .blur(radius: 32 * u * (1 - r))
                .clipShape(RoundedRectangle(cornerRadius: win ? 60 * u * (1 - r) : 0))
                .overlay { Color.black.opacity(0.62 * (1 - r)).ignoresSafeArea() }
                .scaleEffect(win ? 0.84 + 0.16 * r : 1)
                .allowsHitTesting(false)
        } else {
            content
        }
    }
}

/// the glass tab pill (tvos 26) with the profile on the left and the clock on the right (qml TopNav)
struct TopNav: View {
    @Environment(AppModel.self) private var app
    /// where each tab sits in the pill: the capsule goes there
    @State private var tabs: [Int: CGRect] = [:]
    /// what the mouse is over: it lights up, only a click switches or opens (-1 the avatar)
    @State private var hover: Int?
    @State private var pillW: CGFloat = 0
    @State private var clockW: CGFloat = 0
    /// a finger on the pill (ios): the bubble follows it across the tabs, like the system's tab bar
    @State private var slideX: CGFloat?
    @State private var slideTab: Int?

    /// centred, unless that crowds the clock (a narrow screen, iphone duo's outer one with its island
    /// at a side): then it moves left while the avatar keeps its air. no room for that either: the
    /// clock goes (the status bar is hidden, so ios shows none there) and the pill stays centred
    private func navFit(_ u: CGFloat, margin: CGFloat) -> (shift: CGFloat, clock: Bool) {
        let half = (app.size.width - pillW) / 2 - margin
        // the clock wants real air (24 read as stuck on the duo), the avatar a little
        let right = half - clockW, left = half - 64 * u, want = 48 * u
        guard pillW > 0, right < want else { return (0, true) }
        return left - (want - right) >= 24 * u ? (right - want, true) : (0, false)
    }

    var body: some View {
        let u = app.u
        let margin = Theme.margin(u)
        // a small window: the avatar clears the window's own buttons
        let top = 44 * u + WindowState.shared.navDrop(u)
        let fit = navFit(u, margin: margin)
        ZStack(alignment: .top) {
            HStack {
                if let p = app.currentProfile {
                    // left of the tabs: ok there asks who's watching
                    let on = app.navIndex < 0 && !Theme.touch && Theme.lit(app.navFocused, hover == -1)
                    Avatar(colour: p.color, letter: String(p.name.prefix(1)).uppercased(), size: 64 * u, image: p.avatar)
                        .overlay { Circle().stroke(.white, lineWidth: 4 * u).padding(-7 * u).opacity(on ? 1 : 0) }
                        .scaleEffect(on ? 1.16 : hover == -1 && Input.pointing ? 1.08 : 1)
                        .animation(Theme.lift, value: on)
                        .animation(Theme.lift, value: hover)
                        .contentShape(.circle)
                        .hover { inside in hover = inside ? -1 : hover == -1 ? nil : hover }
                        .onTapGesture { if Theme.touch { Haptics.soft(0.6) }; app.openPicker() }
                }
                Spacer()
                TimelineView(.everyMinute) { ctx in
                    Text(Theme.clock(ctx.date))
                        .font(Theme.rounded(40 * u, .bold))
                        .foregroundStyle(Theme.fg)
                        .monospacedDigit()
                        .textShade(.clock(u: u))
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { clockW = $0 }
                }
                .opacity(fit.clock ? 1 : 0)
            }
            .padding(.horizontal, margin)
            .frame(height: 78 * u)
            .padding(.top, top)

            pill(u)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pillW = $0 }
                .offset(x: fit.shift)
                .padding(.top, top)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 150 * u, alignment: .top)
    }

    private func pill(_ u: CGFloat) -> some View {
        // white capsule for the remote's focus; a finger just sees where it is
        // the mouse: white only while it's on a tab
        let focus = !Theme.touch && Theme.lit(app.navFocused, hover != nil && hover != -1)
        // on the avatar no tab is on and the capsule fades out where it was
        let sel = slideTab ?? (app.navIndex < 0 ? (Page.allCases.firstIndex(of: app.page) ?? 1) : app.navIndex)
        let rest = tabs[sel] ?? .zero
        // under a sliding finger the bubble rides with it, a little swollen
        let spot = slideX.map { x in
            let lo = (tabs.values.map(\.minX).min() ?? 0) + rest.width / 2
            let hi = (tabs.values.map(\.maxX).max() ?? 0) - rest.width / 2
            return CGRect(x: min(max(x, lo), hi) - rest.width / 2, y: rest.minY, width: rest.width, height: rest.height)
        } ?? rest
        let sliding = slideX != nil
        return ZStack(alignment: .topLeading) {
            // the focus capsule glides between tabs, under the letters
            Capsule()
                .fill(focus ? Color.white : Color.white.opacity(sliding ? 0.22 : 0.16))
                .frame(width: spot.width, height: spot.height)
                .scaleEffect(sliding ? 1.12 : 1)
                .offset(x: spot.minX, y: spot.minY)
                .opacity(app.navIndex < 0 && !sliding ? 0 : 1)
            tabRow { i, p in
                let lit = hover == i && Input.pointing && app.navIndex != i
                label(i, p, u, ink: false)
                    .background { Capsule().fill(Color.white.opacity(lit ? 0.1 : 0)).animation(.easeOut(duration: 0.14), value: lit) }
                    .contentShape(.capsule)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("pill")) } action: { tabs[i] = $0 }
                    .hover { inside in hover = inside ? i : hover == i ? nil : hover }
                    #if !os(iOS)
                    .onTapGesture { pick(i, p) }
                    #endif
            }
            #if os(iOS)
            // a tap or a slide: the tab under the finger as it lifts
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("pill"))
                .onChanged { g in
                    let i = tabs.min { abs($0.value.midX - g.location.x) < abs($1.value.midX - g.location.x) }?.key
                    if slideX != nil, i != slideTab { Haptics.select() }
                    slideTab = i
                    // a tap stays put; a real slide lets the bubble follow
                    if slideX != nil || abs(g.translation.width) > 8 { slideX = g.location.x }
                }
                .onEnded { _ in
                    let i = slideTab
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) { slideX = nil; slideTab = nil }
                    if let i { pick(i, Page.allCases[i]) }
                })
            #endif
            // a black copy of the tabs seen only through the capsule, so letters ink as it passes
            tabRow { i, p in label(i, p, u, ink: true) }
                .mask(alignment: .topLeading) {
                    Capsule().frame(width: spot.width, height: spot.height).offset(x: spot.minX, y: spot.minY)
                }
                .opacity(focus && app.navIndex >= 0 ? 1 : 0)
                .allowsHitTesting(false)
        }
        .coordinateSpace(.named("pill"))
        // qml dims the whole pill to 0.86 off focus; glass can't take opacity, so only its tabs
        .opacity(focus ? 1 : 0.86)
        .padding(7 * u)
        .frame(height: 78 * u)
        .nxGlass(.tinted(.black.opacity(0.25)), in: .capsule, interactive: Theme.touch)
        .overlay { if !Theme.liveGlass { GlassRim(shape: Capsule(), u: u, glint: false) } }
        // a light bounce as the capsule lands on the tab (qml's spring, ~2 % past it)
        .animation(.spring(response: 0.36, dampingFraction: 0.78), value: app.navIndex)
        .animation(.interactiveSpring(response: 0.22, dampingFraction: 0.8), value: slideX)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: slideTab)
        .animation(.easeOut(duration: 0.16), value: focus)
    }

    private func pick(_ i: Int, _ p: Page) {
        TouchLog.note("tab pick \(i)")
        if Theme.touch { if app.navIndex != i { Haptics.select() } else { Haptics.soft(0.5) } }
        app.navFocused = true
        if app.navIndex != i { app.choose(p) } else { app.navFocused = false }
    }

    private func tabRow<Tab: View>(@ViewBuilder _ tab: @escaping (Int, Page) -> Tab) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(Page.allCases.enumerated()), id: \.element) { i, p in tab(i, p) }
        }
    }

    private func label(_ i: Int, _ p: Page, _ u: CGFloat, ink: Bool) -> some View {
        let on = app.navIndex == i
        let lit = hover == i && Input.pointing && !on
        return Group {
            if let icon = p.icon {
                Image(systemName: icon).font(.system(size: 26 * u, weight: .medium))
            } else {
                Text(L(p.title)).font(Theme.display(28 * u, .medium))
            }
        }
        .foregroundStyle(ink ? Theme.focusFg : on || lit ? Theme.fg : Theme.fg2)
        .modifier(TabWidth(icon: p.icon != nil, u: u))
    }
}

/// an icon tab is 76 wide, a text tab its label + 56; the capsule sits 7 in
private struct TabWidth: ViewModifier {
    let icon: Bool
    let u: CGFloat
    func body(content: Content) -> some View {
        if icon {
            content.frame(width: 76 * u, height: 64 * u)
        } else {
            content.padding(.horizontal, 28 * u).frame(height: 64 * u).fixedSize()
        }
    }
}

/// a profile's circle: its colour with a little depth and the initial on it
struct Avatar: View {
    let colour: String
    let letter: String
    let size: CGFloat
    /// a picture from the avatars folder instead of the letter
    var image: String?
    /// or one in memory (a profile file's)
    var picture: NSImage?

    private var base: Color {
        switch colour {
        case "pink": Color(red: 1, green: 0x5F / 255, blue: 0xA2 / 255)
        case "blue": Color(red: 0x3D / 255, green: 0x8B / 255, blue: 1)
        case "orange": Color(red: 1, green: 0x9F / 255, blue: 0x0A / 255)
        case "purple": Color(red: 0xA5 / 255, green: 0x6B / 255, blue: 1)
        default: Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)
        }
    }

    var body: some View {
        Circle()
            .fill(base)
            // white 15 % over the top, black 18 % at the bottom (color.mix is macos 15+)
            .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(0.15), .black.opacity(0.18)], startPoint: .top, endPoint: .bottom)))
            .frame(width: size, height: size)
            .overlay {
                if let img = picture ?? image.flatMap({ $0.isEmpty ? nil : NSImage(contentsOfFile: $0) }) {
                    Image(nsImage: img).resizable().scaledToFill().clipShape(.circle)
                } else {
                    Text(letter).font(Theme.rounded(size * 0.45, .bold)).foregroundStyle(.white)
                }
            }
    }
}

extension EnvironmentValues {
    /// the page in front (not one kept alive under it, nor under a title's details)
    @Entry var pageLive = true
}
