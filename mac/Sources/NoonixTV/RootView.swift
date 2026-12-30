import SwiftUI
import UniformTypeIdentifiers
#if !os(macOS)
import UIKit
#endif

/// the window: pages under the top bar, details over them, then sources, the finder, the player
struct RootView: View {
    @Environment(AppModel.self) private var app
    #if os(macOS)
    @Environment(\.scenePhase) private var phase
    #endif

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
                    Theme.safeLeft = w.safeAreaInsets.left
                    Theme.safeRight = w.safeAreaInsets.right
                    if Dev.exp.contains("stripright") { swap(&Theme.safeLeft, &Theme.safeRight) }
                    // tablet size (iphone duo's inner screen): the top bar, the rail is for a phone's size
                    Theme.rail = Theme.railPhone && min(g.size.width, g.size.height) < 600
                    Theme.railStrip = Theme.rail && Theme.safeSide >= Theme.railW + 16 ? Theme.safeSide : 0
                    #if os(iOS)
                    RailState.shared.side(w)
                    #endif
                    Theme.safeBottom = w.safeAreaInsets.bottom
                    // upright the status bar shows: a phone with no notch counts its 20 pt once it's up
                    Theme.safeTop = max(w.safeAreaInsets.top, Upright.on && g.size.height > g.size.width ? 20 : 0)
                }
                #endif
                #if os(iOS)
                if Upright.on, app.size.height > app.size.width, g.size.width > g.size.height { Turn.shared.begin(app.size) }
                else if Upright.on, app.size.width > app.size.height, g.size.height > g.size.width { Turn.shared.begin(app.size) }
                #endif
                #if os(iOS)
                Theme.textLift = !Platform.phone || min(g.size.width, g.size.height) >= 600 ? 0 : Upright.on && g.size.height > g.size.width ? 0.25 : 0.14
                #endif
                app.size = g.size
                #if os(iOS)
                Launch.turn(playing: app.playing, turned: app.turned, big: min(g.size.width, g.size.height) >= 600)
                #endif
            }
            #if os(iOS)
            // turned over (landscape to landscape): the size stays, the camera's strip changes side
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                for t in [0.05, 0.5] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                        if let w = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first { RailState.shared.side(w) }
                    }
                }
            }
            .onChange(of: app.playing) { Launch.turn(playing: app.playing, turned: app.turned, big: min(g.size.width, g.size.height) >= 600) }
            .onChange(of: app.turned) { Launch.turn(playing: app.playing, turned: app.turned, big: min(g.size.width, g.size.height) >= 600) }
            #endif
            #if os(iOS)
            .onChange(of: app.topLayer) { was, now in FingerDown.shared.layered(up: now > was) }
            .onChange(of: app.page) { FingerDown.shared.layered(up: false) }
            #endif
            .onChange(of: app.watchingNow, initial: true) { if app.watchingNow { app.watchStarted() } }
            .onChange(of: app.currentProfile?.id) { if app.watching { app.reloginCheck() } }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }

    /// what a page of its own (Own) doesn't get from the window around it
    private func alone(_ v: some View) -> some View {
        #if os(macOS)
        Own(content: v.environment(app).environment(\.scenePhase, phase).environment(\.colorScheme, .dark))
        #else
        v
        #endif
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
        // how far the top title page is out to the right: pulled, sliding out, or made and not in yet
        let pull = min(W, app.backDrag + (app.entering ? W : 0))
        let under = slides ? -0.3 * max(0, W - pull) : 0
        let covered = !app.detailStack.isEmpty
        ZStack(alignment: .topLeading) {
            // the app itself; under setup it's a blurred window in the middle (qml Setup frame).
            // not under the player: the pages keep their place in their models
            if !app.covered {
            ZStack(alignment: .topLeading) {
                // a page stays built once shown or warmed, a switch only shows another one
                // (settings is made each time: it starts over on its first section)
                #if os(iOS)
                if app.upright {
                    UprightShell().offset(x: covered ? under : 0)
                }
                #endif
                if !app.upright {
                ZStack(alignment: .topLeading) {
                    ForEach(Page.allCases.filter { $0 == app.page || $0 == app.pageBehind || ($0 != .settings && app.built.contains($0)) }) { p in
                        alone(page(p).environment(\.pageLive, p == app.page && app.detailStack.isEmpty))
                            // one layer: a fade would thin its shading along with the rest. not on a phone or
                            // an ipad, where a finger switches pages without one: the layer cost a whole screen's
                            // offscreen surface every frame, and a new one at each switch (the rail's lag)
                            .modifier(PageLayer(on: !Platform.ios || Platform.tv))
                            .opacity(p == app.page || p == app.pageBehind ? 1 : 0)
                            // each on its own: the built ones out of sight stay put, moved along they cost
                            // every frame of a push as much as the one in sight
                            .offset(x: covered && (p == app.page || p == app.pageBehind) ? under : 0)
                            .allowsHitTesting(p == app.page)
                            .zIndex(p == app.page ? 1 : p == app.pageBehind ? 0.5 : 0)
                    }
                }
                .animation(Theme.touch ? nil : .easeInOut(duration: AppModel.pageFade), value: app.page)
                .overlay { if slides, covered { Color.black.opacity(0.25 * (1 - pull / max(1, W))).allowsHitTesting(false) } }

                // the bar goes with its page: a title page slides in over both (kept while it does),
                // and back they come in together
                if !covered || (app.detailStack.count == 1 && (pull > 0 || (slides && app.stackPushing))) {
                    Group { if Theme.rail { SideRail() } else { TopNav() } }
                        // (on slides it rides the page's offset: a title page now leaves before it's taken away)
                        .transition(!slides ? .opacity : .identity)
                        .offset(x: covered ? under : 0)
                        .opacity(slides && covered ? 0.75 + 0.25 * pull / max(1, W) : 1)
                }
                }

                ForEach(app.detailStack) { d in
                    let top = d === app.detailStack.last
                    // the one under the top: drawn while the top is pulled, or slides in over it
                    let below = slides && app.detailStack.count > 1 && d === app.detailStack[app.detailStack.count - 2]
                        && (pull > 0 || app.stackPushing)
                    if top || below {
                        // one layer: a fade would thin its shading along with the rest
                        Group {
                            #if os(iOS)
                            if app.upright { UprightDetails(model: d) } else { DetailsView(model: d) }
                            #else
                            alone(DetailsView(model: d).environment(\.railRoom, false))
                            #endif
                        }
                            .environment(\.railRoom, false)
                            .environment(\.pressLayer, AppModel.titleLayer(app.detailStack.firstIndex { $0 === d } ?? 0))
                            .onAppear { Dev.mark("details") }
                            .compositingGroup()
                            .overlay { if below { Color.black.opacity(0.25 * (1 - pull / max(1, W))).allowsHitTesting(false) } }
                            // the top page's edge casts a soft shade on the one it slides over
                            .background(alignment: .leading) {
                                if slides, top, app.detailStack.count > 0 {
                                    LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .leading, endPoint: .trailing)
                                        .frame(width: 30 * app.u).offset(x: -30 * app.u)
                                }
                            }
                            .offset(x: top ? pull : under)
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
                // beside it: closes it, nothing behind it reacts
                Color.black.opacity(app.upright ? 0.4 : 0.16).contentShape(.rect)
                    .onTapGesture { app.sources = nil }
                    .transition(.opacity).zIndex(1.9)
                SourcesView(model: s)
                    // slides in as one: each line placed on its own was drawn again every frame
                    .geometryGroup()
                    .transition(.move(edge: app.upright ? .bottom : .trailing)).layer(2)
            }
            if app.playing {
                PlayerView(player: app.player).transition(.opacity).layer(3)
            }
            if let f = app.finder, f.shown {
                FinderView(model: f).transition(.opacity).layer(4)
            }
            if let m = app.menu {
                CardMenuView(model: m).transition(.opacity).layer(4.5)
            }
            // always there, off the right edge until a toast slides it in: an inserted glass capsule
            // popped instead of travelling (its own glass transition, and three animations on one value)
            ToastSlot().zIndex(7)
            if app.waiting { Color.black.transition(.opacity).zIndex(20) }
            if let p = app.picker {
                ProfilePicker(model: p).transition(.opacity).layer(5)
            }
            if let t = app.trakt {
                TraktCodeView(model: t).transition(.opacity.combined(with: .scale(scale: 0.96))).layer(6)
            }
            if let t = app.traktChoice {
                TraktChoiceView(model: t).transition(.opacity.combined(with: .scale(scale: 0.96))).layer(8.7)
            }
            if let s = app.site {
                SiteCardView(model: s).transition(.opacity.combined(with: .scale(scale: 0.96))).layer(6)
            }
            if let w = app.whatsNew {
                WhatsNewView(model: w).transition(.opacity.combined(with: .scale(scale: 0.96))).layer(6)
            }
            if let s = app.setup {
                SetupView(model: s).transition(.opacity).layer(5.5)
            }
            // the profile card floats over the picker or the wizard, which show through its glass
            if let p = app.profileEdit {
                ProfileEditView(model: p).transition(.asymmetric(insertion: .identity, removal: .opacity.combined(with: .scale(scale: 0.96)))).layer(5.8)
            }
            if let c = app.exitChoice {
                ExitPromptView(choice: c).transition(.opacity).layer(9)
            }
            if let c = app.confirm {
                ConfirmView(model: c).transition(.opacity).layer(9.4)
            }
            if let e = app.extSheet {
                ExtensionSheetView(model: e).transition(.opacity).layer(8.8)
            }
            if let f = app.folderPicker {
                FolderPickerView(model: f).transition(.opacity).layer(8.8)
            }
            if let p = app.profileSheet {
                ProfileSheetView(model: p).transition(.opacity).layer(8.8)
            }
            if let h = app.help {
                SourcesHelpView(model: h).transition(.opacity).layer(9)
            }
            if let c = app.choices {
                ChoicesView(model: c).transition(.opacity).layer(9.2)
            }
            if let b = app.bindSheet {
                BindSheetView(model: b).transition(.opacity).layer(9.2)
            }
            if let s = app.speed {
                SpeedCheckView(model: s).transition(.opacity).layer(9.2)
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
                    .layer(9.6)
            }
        }
        // a push and a pop like the system's navigation stack (a fade on apple tv)
        .animation(AppModel.slides ? .spring(response: 0.42, dampingFraction: 0.94) : .easeInOut(duration: 0.26), value: app.detailStack.count)
        .animation(app.sources == nil ? .easeInOut(duration: 0.28) : .timingCurve(0.22, 1, 0.36, 1, duration: 0.46), value: app.sources == nil)
        .animation(.easeOut(duration: 0.22), value: app.finder?.shown == true)
        .animation(.easeInOut(duration: 0.3), value: app.playing)
        .animation(.easeOut(duration: 0.22), value: app.picker == nil)
        .animation(.easeOut(duration: 0.18), value: app.choices == nil)
        .animation(.easeOut(duration: 0.18), value: app.bindSheet == nil)
        .animation(.easeOut(duration: 0.2), value: app.speed == nil)
        .animation(.easeOut(duration: 0.18), value: app.menu == nil)
        .animation(.easeOut(duration: 0.22), value: app.trakt == nil)
        .animation(.easeOut(duration: 0.22), value: app.site == nil)
        .animation(.easeOut(duration: 0.22), value: app.whatsNew == nil)
        .animation(.easeOut(duration: 0.2), value: app.profileEdit == nil)
        .animation(.easeOut(duration: 0.23), value: app.entry.isOpen)
        .animation(.easeOut(duration: 0.18), value: app.help == nil)
        .animation(.easeOut(duration: 0.18), value: app.extSheet == nil)
        .animation(.easeOut(duration: 0.18), value: app.folderPicker == nil)
        .animation(.easeOut(duration: 0.18), value: app.profileSheet == nil)
        .animation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.18), value: app.exitChoice == nil)
        .animation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.18), value: app.confirm == nil)
        #if os(iOS)
        .fileImporter(isPresented: Binding(get: { app.systemFile != nil }, set: { _ in }), allowedContentTypes: [app.systemFile?.folder == true ? UTType.folder : UTType.item],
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
        #if os(iOS)
        // a phone or an ipad: the steps fill the screen, so no window in the middle (on a phone its edges cut
        // through the safe area, on an ipad it read as a black box). the app only shows as they're done: a whole
        // screen's blur under every frame of a slide or a scroll made them stutter
        // (built the same with and without setup: built anew at its end every picture loaded again, a blink)
        ZStack {
            if let r = reveal {
                Dusk().ignoresSafeArea()
                Color.black.opacity(0.42 * (1 - r)).ignoresSafeArea()
            }
            content
                .blur(radius: 32 * u * (1 - (reveal ?? 1)))
                .opacity(min(1, (reveal ?? 1) * 2.5))
                .allowsHitTesting(reveal == nil)
        }
        #else
        if let r = reveal {
            // (the shade too: square, its corners stuck out over a theme's backdrop)
            let shape = RoundedRectangle(cornerRadius: 60 * u * (1 - r))
            content
                .blur(radius: 32 * u * (1 - r))
                .clipShape(shape)
                .overlay { shape.fill(.black.opacity(0.62 * (1 - r))).ignoresSafeArea() }
                .scaleEffect(0.84 + 0.16 * r)
                .allowsHitTesting(false)
        } else {
            content
        }
        #endif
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
    /// at a side): then it moves left while the avatar keeps its air. no room for that either (an
    /// upright ipad): the pill gets a little smaller, centred between the two. too small then: the
    /// clock goes (the status bar is hidden, so ios shows none there)
    private func navFit(_ u: CGFloat, margin: CGFloat) -> (shift: CGFloat, clock: Bool, scale: CGFloat) {
        let half = (app.size.width - pillW) / 2 - margin
        // the clock wants real air (24 read as stuck on the duo), the avatar a little
        let right = half - clockW, left = half - 64 * u, want = 48 * u
        guard pillW > 0, right < want else { return (0, true, 1) }
        if left - (want - right) >= 24 * u { return (right - want, true, 1) }
        let side = max(clockW + want, 64 * u + 24 * u)
        let scale = (app.size.width - 2 * margin - 2 * side) / pillW
        return scale >= 0.74 ? (0, true, min(scale, 1)) : (0, false, 1)
    }

    var body: some View {
        let u = app.u
        let margin = Theme.margin(u)
        // a small window: the avatar clears the window's own buttons
        let top = 44 * u + WindowState.shared.navDrop(u)
        let fit = navFit(u, margin: margin)
        let shoulders = app.padHints && pillW > 0 && (app.size.width - pillW) / 2 + min(0, fit.shift) - margin - 64 * u > 110 * u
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
            .padding(.leading, margin)
            .padding(.trailing, Theme.rightMargin(u))
            .frame(height: 78 * u)
            .padding(.top, top)

            pill(u)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pillW = $0 }
                // a controller's shoulder buttons go through the tabs
                .overlay(alignment: .leading) { if shoulders { KeyHint(key: "RW", label: "", u: u * 0.9).fixedSize().frame(width: 0, alignment: .trailing).offset(x: -20 * u) } }
                .overlay(alignment: .trailing) { if shoulders { KeyHint(key: "FF", label: "", u: u * 0.9).fixedSize().frame(width: 0, alignment: .leading).offset(x: 20 * u) } }
                .scaleEffect(fit.scale, anchor: .top)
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

/// the toast's place: the capsule keeps its last words and slides with an offset (a plain transform),
/// a spring in and a quick ease out
struct ToastSlot: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var words = ""

    var body: some View {
        let on = app.toastText != nil
        ToastView(text: app.toastText ?? words)
            .offset(x: on || still ? 0 : app.size.width)
            .opacity(still && !on ? 0 : 1)
            .allowsHitTesting(on)
            .animation(on ? .spring(response: 0.5, dampingFraction: 0.82) : .easeIn(duration: 0.24), value: on)
            .onChange(of: app.toastText) { if let t = app.toastText { words = t } }
    }
}

/// phones (F1 step 1): a slim glass rail at the leading edge, after the notch's strip, instead of
/// the top bar. icons only; the profile face on top opens who's watching
/// the rail's words: out a moment after a tap (or while a finger holds it), back in by themselves or
/// as soon as a finger lands on the page.
@MainActor @Observable
final class RailState {
    static let shared = RailState()
    /// the upright tab bar's own: the same drop, held and slid sideways (lensY is the finger's x there)
    static let bar = RailState(across: true)
    let across: Bool
    init(across: Bool = false) { self.across = across }
    var open = false
    /// the camera's strip is on the right (the phone turned the other way): the rail goes there with it
    var right = false
    #if os(iOS)
    func side(_ w: UIWindow) {
        let r = w.safeAreaInsets.right > w.safeAreaInsets.left || Dev.exp.contains("stripright")
        if r != right { right = r }
        let c = Self.camera(w)
        if c != camera { camera = c }
    }
    /// the camera's cut-out in the window, from the system's own shape for it (asked by name, so a
    /// system without it gives nothing and the rail stays centred)
    static func camera(_ w: UIWindow) -> CGRect {
        guard let s = w.windowScene?.screen, s.responds(to: NSSelectorFromString("_exclusionArea")),
              let shape = s.value(forKey: "_exclusionArea") as? NSObject, shape.responds(to: NSSelectorFromString("rect")),
              let v = shape.value(forKey: "rect") as? NSValue, !v.cgRectValue.isEmpty else { return .zero }
        let r = s.fixedCoordinateSpace.convert(v.cgRectValue, to: w.coordinateSpace)
        // dev: the other turn (the simulator can't be turned without its app)
        guard Dev.exp.contains("stripright") else { return r }
        return CGRect(x: w.bounds.width - r.maxX, y: w.bounds.height - r.maxY, width: r.width, height: r.height)
    }
    #endif
    /// iphone duo's outer screen: the camera sits at one end of the strip the rail is in (the top
    /// turned one way, the bottom the other)
    var camera = CGRect.zero
    /// the tab under a holding finger (it follows the finger, the page changes on the lift)
    var lens: Int?
    /// the finger's y in the rail and its speed while it holds it (the lens follows both)
    var lensY: CGFloat = 0
    var lensV: CGFloat = 0
    /// 0 the pill, 1 the drop: its size, the copy's scale and the glass all come with it (one thing,
    /// the system tab bar's selection lifting into its lens and settling back)
    var lift: CGFloat = 0
    /// the drop is out: from a finger down until it rests on its tab as the pill again
    var dropUp = false
    /// (the drop is on screen at the pill: the finger's y goes to it from now on)
    @ObservationIgnored private var live = false
    @ObservationIgnored private var want: CGFloat = 0
    @ObservationIgnored private var landing = 0
    /// ios 18: the flat look of the other glass there (a plain pill with a rim, no lens)
    static var flat: Bool {
        if #available(iOS 26, macOS 26, tvOS 26, *) { return false }
        return true
    }
    #if os(iOS)
    private static var still: Bool { UIAccessibility.isReduceMotionEnabled }
    #else
    private static var still: Bool { false }
    #endif
    /// up: a little past and back (it pops out of the pill); down: no bounce (it lands on the pill's size)
    static var liftUp: Animation { still ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.62) }
    static var liftDown: Animation { still ? .easeOut(duration: 0.15) : .spring(response: 0.36, dampingFraction: 0.9) }
    /// how the drop follows a finger (the drop's and the hole's own, while held)
    static let follow = Animation.interactiveSpring(response: 0.24, dampingFraction: 0.72)

    /// a finger holds tab i at y: the pill (resting at rest) lifts into the drop and goes to the finger
    func lift(_ i: Int, y: CGFloat, rest: CGFloat) {
        landing += 1
        want = y
        closing?.cancel()
        if !dropUp {
            // on screen first exactly where and as the pill is, then it grows and moves
            live = false
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { lensY = rest; lift = 0; dropUp = true }
        }
        lensV = 0
        withAnimation(Self.spring) { lens = i }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.lens != nil else { return }
            self.live = true
            // the words out only now: the drop's copy of the rail is there already and widens with it
            if !self.open { withAnimation(Self.spring) { self.open = true } }
            withAnimation(Self.liftUp) { self.lift = 1 }
            self.lensY = self.want
        }
    }

    /// the finger's gone: the drop shrinks back into the pill on its tab (mid) and hands over once it's
    /// there (the same pixels: nothing fades)
    func land(at mid: CGFloat) {
        live = false
        lensV = 0
        landing += 1
        let n = landing
        // logically done hands over sooner: a spring that's only removed once fully still kept the drop up
        // (and the pill hidden) for a second or two after the lift
        withAnimation(Self.liftDown, completionCriteria: .logicallyComplete) {
            lift = 0
            lensY = mid
            lens = nil
        } completion: { [weak self] in
            guard let self, self.landing == n, self.lens == nil else { return }
            self.dropUp = false
        }
    }
    @ObservationIgnored private var stopped: Task<Void, Never>?
    /// the finger moved on the held rail: the drop goes there; a finger that stops lets the stretch go
    func moved(_ y: CGFloat, speed: CGFloat) {
        want = y
        guard live else { return }
        lensY = y
        lensV = speed
        stopped?.cancel()
        stopped = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(90))
            guard let self, !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { self.lensV = 0 }
        }
    }
    /// where the rail is in the window: a finger landing outside folds it
    @ObservationIgnored var frame = CGRect.zero
    /// the tabs' middles in the rail (dev verbs put a finger there)
    @ObservationIgnored var mids: [Int: CGFloat] = [:]
    static func tabMid(_ i: Int) -> CGFloat { shared.mids[i] ?? 0 }
    @ObservationIgnored private var closing: Task<Void, Never>?
    static let spring = Animation.spring(response: 0.34, dampingFraction: 0.82)

    /// out, and back in after a while unless a finger holds it
    func show(for secs: Double = 2.4) {
        closing?.cancel()
        if !open { withAnimation(Self.spring) { open = true } }
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(secs))
            guard let self, !Task.isCancelled, self.lens == nil else { return }
            withAnimation(Self.spring) { self.open = false }
        }
    }

    func hold() { closing?.cancel(); if !open { withAnimation(Self.spring) { open = true } } }

    /// a drop still landing hands over to the pill at once (a tap right after a drag: the pill moves now)
    func settle() {
        guard dropUp, lens == nil else { return }
        landing += 1
        live = false
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { lift = 0; dropUp = false }
    }

    /// a tap on tab i (the rail's own, or the dev script's railtap:<page>): there, and the words for a
    /// moment (on the open one: the words in or out)
    func tapped(_ i: Int) {
        guard let app = AppModel.current, let p = Page.allCases[safe: i] else { return }
        settle()
        if p == app.page {
            Haptics.soft(0.5)
            // search again: typing
            if p == .search { close(); app.search.focusField(); return }
            if open { close() } else { show() }
            return
        }
        Haptics.select()
        // only the pill moves (its own animation): the page switch in a spring made every change on the
        // new page animate too
        app.choose(p)
        app.navFocused = false
        // search: the field and the keyboard come up, the words stay in (they'd cover it)
        if p == .search { close() } else { show() }
    }

    func close() {
        closing?.cancel()
        if open { withAnimation(Self.spring) { open = false } }
    }

    /// any finger down (Touch.Down): one on the page folds the words away
    func touched(at p: CGPoint) {
        if open, lens == nil, !frame.contains(p) { close() }
    }

    /// a drag that starts here is the rail's (Touch: the page under it doesn't scroll along)
    func holds(_ p: CGPoint) -> Bool {
        (across ? AppModel.current?.upright == true && AppModel.current?.detailStack.isEmpty == true : Theme.rail)
            && !frame.isEmpty && AppModel.current?.playing != true && frame.insetBy(dx: -6, dy: -6).contains(p)
    }
}

/// phones: the pages down the left side in a glass column (the top bar's tabs), the profile on top.
/// a tap goes to a page and shows the words for a moment; a finger held (or dragged) on it slides
/// from tab to tab with a tick each, the words out, and the lift goes there
struct SideRail: View {
    @Environment(AppModel.self) private var app
    @State private var rail = RailState.shared
    /// the tabs' frames in the rail (the finger's tab is found by its y)
    @State private var tabs: [Int: CGRect] = [:]
    @State private var faceFrame = CGRect.zero
    @State private var pressed = false
    @State private var held: Task<Void, Never>?
    /// the time (the status bar is hidden) above the rail: the top bar clock's face and shade, smaller and softer
    private var clock: some View {
        TimelineView(.everyMinute) { ctx in
            Text(Theme.clock(ctx.date))
                .font(Theme.rounded(clockSize, .semibold))
                .foregroundStyle(Theme.fg.opacity(0.86))
                .monospacedDigit()
                .textShade(.clock(u: app.u))
                .fixedSize()
        }
        .allowsHitTesting(false)
    }

    private var clockSize: CGFloat { max(30 * app.u, 16) }
    /// the clock's line and its gap to the rail (the room kept above the rail)
    private var clockRoom: CGFloat { ceil(clockSize * 1.2) + 10 }

    /// the room kept clear above and below the clock and rail: a camera in the rail's strip, and the
    /// part of the strip past it (the group goes to the longer side, always the same one for that turn)
    private var clear: (top: CGFloat, bottom: CGFloat) {
        let c = rail.camera, H = app.size.height
        let x = right ? app.size.width - Theme.railStrip : 0
        guard Theme.railStrip > 0, !c.isEmpty, c.maxX > x, c.minX < x + Theme.railStrip else { return (0, 0) }
        return c.midY < H / 2 ? (c.maxY + 6, 6) : (6, H - c.minY + 6)
    }

    /// a tab's height: 44, less on a short screen so the clock and the rail fit with air (an se turned)
    private var tabH: CGFloat {
        let room = app.size.height - clear.top - clear.bottom - 24 - clockRoom - (Theme.railW - 8) - 12 - 10
        return min(44, max(34, room / 6))
    }

    private func icon(_ p: Page) -> String {
        switch p {
        case .search: "magnifyingglass"
        case .home: "house"
        case .movies: "film"
        case .shows: "tv"
        case .library: "books.vertical"
        case .settings: "gearshape"
        }
    }

    private func name(_ p: Page) -> String {
        switch p {
        case .search: L("Search")
        case .settings: L("Settings")
        default: L(p.title)
        }
    }

    /// the tab at y: on it (a tap), or the nearest (a finger sliding past the ends)
    private func tab(at y: CGFloat, near: Bool) -> Int? {
        if let hit = tabs.first(where: { y >= $0.value.minY - 1 && y <= $0.value.maxY + 1 }) { return hit.key }
        guard near else { return nil }
        return tabs.min(by: { abs($0.value.midY - y) < abs($1.value.midY - y) })?.key
    }

    private func go(_ i: Int) {
        let p = Page.allCases[i]
        guard p != app.page else { return }
        app.choose(p)
        app.navFocused = false
    }

    /// the selected tab's pill at rest: a plain capsule behind the labels (the system tab bar's
    /// selection). it slides from tab to tab; while the drop is out the drop is the pill (it lifts out of
    /// it and lands back on it), so this one steps aside at once, no fade
    private func pill(_ f: CGRect) -> some View {
        Capsule()
            .fill(.white.opacity(0.16))
            .frame(width: f.width, height: f.height)
            .position(x: f.midX, y: f.midY)
            .animation(RailState.spring, value: f)
            .opacity(rail.dropUp ? 0 : 1)
            .animation(nil, value: rail.dropUp)
            .allowsHitTesting(false)
    }

    /// a tab's pill size (the drop's size at rest)
    private func f0(_ i: Int) -> CGSize { tabs[i]?.size ?? CGSize(width: Theme.railW - 8, height: tabH) }

    private func box(_ w: CGFloat) -> CGSize { CGSize(width: w, height: rail.frame.height) }
    private func full(_ w: CGFloat) -> CGSize { CGSize(width: w + 18, height: tabH + 12) }

    /// the selected tab's middle (where the pill rests)
    private var restY: CGFloat { tabs[Page.allCases.firstIndex(of: app.page) ?? 1]?.midY ?? rail.lensY }

    private func label(_ p: Page, on: Bool, wide: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon(p))
                .font(.system(size: 19, weight: on ? .semibold : .medium))
                .symbolVariant(on ? .fill : .none)
                .frame(width: 44)
            if wide {
                Text(name(p)).font(.system(size: 16, weight: on ? .semibold : .medium))
                    .lineLimit(1).fixedSize()
                    .transition(.opacity.combined(with: .offset(x: -8)))
            }
        }
        .foregroundStyle(on ? Theme.fg : Theme.fg2)
    }

    /// the rail on the right, in the camera's strip there
    private var right: Bool { Theme.railStrip > 0 && rail.right }

    /// the face and the tabs (measure: the rail's own, whose frames the finger is matched with; else the
    /// lens's larger copy)
    private func column(wide: Bool, w: CGFloat, sel: Int, measure: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let p = app.currentProfile {
                HStack(spacing: 10) {
                    Avatar(colour: p.color, letter: String(p.name.prefix(1)).uppercased(), size: 40, image: p.avatar)
                        .frame(width: 44, height: 44)
                    if wide {
                        Text(p.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.fg)
                            .lineLimit(1).transition(.opacity.combined(with: .offset(x: -8)))
                    }
                }
                .padding(.leading, 4)
                // as tall as the rail is wide less the padding: the face sits in the rail's round top
                .frame(width: w - 8, height: Theme.railW - 12, alignment: .leading)
                .contentShape(.rect)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("rail")) } action: { if measure { faceFrame = $0 } }
                .padding(.bottom, 2)
            }
            ForEach(Array(Page.allCases.enumerated()), id: \.element) { i, p in
                let on = i == sel
                label(p, on: on, wide: wide)
                // the sign changes at once: a fade had the plain and the filled one over each other under the lens
                .animation(nil, value: on)
                .padding(.leading, 4)
                .frame(width: w - 8, height: tabH, alignment: .leading)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("rail")) } action: { if measure, tabs[i] != $0 { tabs[i] = $0; rail.mids[i] = $0.midY } }
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .frame(width: w, alignment: .leading)
    }


    var body: some View {
        let wide = rail.open
        let w = wide ? Theme.railWideW : Theme.railW
        let sel = rail.lens ?? Page.allCases.firstIndex(of: app.page) ?? 1
        column(wide: wide, w: w, sel: sel, measure: true)
            // under the lens the tabs give way to its larger copy (no double image)
            .mask { if rail.dropUp, !RailState.flat, tabs[0] != nil { LensHole(rail: rail, lo: tabs[0]?.midY ?? 0, hi: tabs[Page.allCases.count - 1]?.midY ?? 0, box: box(w), full: full(w), pill: tabs[sel]?.size ?? .zero) } else { Rectangle() } }
        .contentShape(.rect)
        // (no drags on apple tv, which never shows the rail)
        #if !os(tvOS)
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("rail"))
            .onChanged { v in
                if !pressed {
                    pressed = true
                    Haptics.ready()
                    // held still: the words out and the lens on the tab under the finger
                    held = Task {
                        try? await Task.sleep(for: .milliseconds(260))
                        guard !Task.isCancelled, pressed, rail.lens == nil, let i = tab(at: v.startLocation.y, near: false) else { return }
                        Haptics.pop()
                        rail.lift(i, y: v.startLocation.y, rest: restY)
                    }
                }
                if rail.lens != nil { rail.moved(v.location.y, speed: v.velocity.height) }
                // a slide along it does the same at once
                if rail.lens == nil, abs(v.translation.height) > 10, !faceFrame.contains(v.startLocation) {
                    held?.cancel()
                    Haptics.select()
                    if let i = tab(at: v.location.y, near: true) { rail.lift(i, y: v.location.y, rest: restY) } else { rail.hold() }
                } else if let now = rail.lens, let i = tab(at: v.location.y, near: true), i != now {
                    Haptics.select()
                    withAnimation(RailState.spring) { rail.lens = i }
                }
            }
            .onEnded { v in
                held?.cancel()
                pressed = false
                if let i = rail.lens {
                    // the drop shrinks back into the pill on the tab it went to
                    rail.land(at: tabs[i]?.midY ?? rail.lensY)
                    go(i)
                    rail.show(for: 1.4)
                } else if faceFrame.contains(v.location) {
                    Haptics.soft(0.6)
                    rail.close()
                    app.openPicker()
                } else if let i = tab(at: v.location.y, near: false) {
                    rail.tapped(i)
                }
            })
        #endif
        // around the gesture: the finger's y and the tabs' frames are in the same space
        .coordinateSpace(.named("rail"))
        // under the labels, over the rail's glass
        .background(alignment: .topLeading) {
            if let f = tabs[sel] { pill(f) }
            // ios 18: the drop is a flat pill under the labels (no lens to show them larger)
            if RailState.flat, rail.dropUp, let lo = tabs[0]?.midY, let hi = tabs[Page.allCases.count - 1]?.midY {
                FlatDrop(rail: rail, lo: lo, hi: hi, box: box(w), full: full(w), pill: f0(sel))
            }
        }
        .nxGlass(.tinted(.black.opacity(0.25)), in: RoundedRectangle(cornerRadius: Theme.railW / 2, style: .continuous), interactive: true)
        // over the rail's glass, never melted into it (no shared container)
        // over the rail's glass: our own drop of glass while a finger holds it (RailDrop)
        .overlay(alignment: .topLeading) {
            if rail.dropUp, !RailState.flat, let lo = tabs[0]?.midY, let hi = tabs[Page.allCases.count - 1]?.midY {
                RailDrop(rail: rail, lo: lo, hi: hi, box: box(w), full: full(w), pill: f0(sel),
                         copy: column(wide: wide, w: w, sel: sel, measure: false))
                    .transition(.identity)
                    .allowsHitTesting(false)
            }
        }
        .shadow(color: .black.opacity(wide ? 0.35 : 0), radius: 24, x: right ? -8 : 8)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rail.frame = $0 }
        .onDisappear { rail.frame = .zero }
        // the clock over the rail's middle, the two centred together (the same room above and below)
        .overlay(alignment: .topLeading) {
            clock.frame(width: Theme.railW).alignmentGuide(.top) { $0[.bottom] + 10 }
        }
        .padding(.top, clockRoom)
        .frame(maxHeight: .infinity)
        .padding(.top, clear.top)
        .padding(.bottom, clear.bottom)
        // in the camera's strip when it fits there (centred in it), else just past it
        .padding(.leading, Theme.railStrip > 0 ? (Theme.railStrip - Theme.railW) / 2 : max(Theme.safeSide, 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        // the strip on the right: the rail mirrored there (icons on the outside, words opening inwards)
        .environment(\.layoutDirection, right ? .rightToLeft : .leftToRight)
    }
}

/// where the held drop sits on the rail (box: its size): the finger's place along it, kept between the first and the last tab
@MainActor private func dropAt(_ rail: RailState, lo: CGFloat, hi: CGFloat, box: CGSize) -> CGPoint {
    let p = min(max(rail.lensY, lo - 6), hi + 6)
    return rail.across ? CGPoint(x: p, y: box.height / 2) : CGPoint(x: box.width / 2, y: p)
}

/// the drop's size: the pill's at rest (lift 0), larger than the rail as it lifts (lift 1: `full`), and a liquid
/// stretch along the way it moves with the finger's speed
@MainActor private func dropSize(_ rail: RailState, full: CGSize, pill: CGSize) -> CGSize {
    let l = rail.lift, k = min(1, abs(rail.lensV) / 1600)
    let along = 1 + 0.10 * k, over = 1 - 0.05 * k
    return CGSize(width: (pill.width + (full.width - pill.width) * l) * (rail.across ? along : over),
                  height: (pill.height + (full.height - pill.height) * l) * (rail.across ? over : along))
}

/// the drop follows a held finger with its own little spring; let go, the landing's spring carries it
private struct Follow: ViewModifier {
    let rail: RailState
    func body(content: Content) -> some View {
        content.transaction(value: rail.lensY) { t in
            if rail.lens != nil, t.animation == nil { t.animation = RailState.follow }
        }
    }
}

/// the rail's own tabs with a hole where the drop is (its copy shows there instead: the same pixels at
/// rest, larger as it lifts). reads the finger on its own: a frame of the drag lays out nothing else
struct LensHole: View {
    let rail: RailState
    let lo: CGFloat, hi: CGFloat
    /// the rail's size, the lifted drop's
    let box: CGSize, full: CGSize
    let pill: CGSize
    var body: some View {
        let size = dropSize(rail, full: full, pill: pill)
        let c = dropAt(rail, lo: lo, hi: hi, box: box)
        ZStack(alignment: .topLeading) {
            Rectangle()
            Capsule()
                .frame(width: size.width, height: size.height)
                .position(c)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
        .modifier(Follow(rail: rail))
    }
}

/// what's under the drop, seen through it: larger in the middle, and at the rim exactly what's beside it. drawn in
/// rings from the rim in, each a little larger than the one around it (the steps stay under a pixel), so nothing
/// shows twice or goes missing however slowly it slides
private struct LensCopy<Copy: View>: View, Animatable {
    var at: CGPoint
    var size: CGSize
    /// how much larger the middle is
    var mag: CGFloat
    let box: CGSize
    let copy: Copy
    private let rings = 24
    /// the drop reaches past the rail
    private let pad: CGFloat = 14

    nonisolated var animatableData: AnimatablePair<CGPoint.AnimatableData, AnimatablePair<CGSize.AnimatableData, CGFloat>> {
        get { .init(at.animatableData, .init(size.animatableData, mag)) }
        set { at.animatableData = newValue.first; size.animatableData = newValue.second.first; mag = newValue.second.second }
    }

    var body: some View {
        Canvas { ctx, _ in
            guard let seen = ctx.resolveSymbol(id: 0) else { return }
            let c = CGPoint(x: at.x + pad, y: at.y + pad), r = min(size.width, size.height) / 2
            let n = abs(mag - 1) < 0.002 ? 1 : rings
            for i in 0..<n {
                // as deep in as the bend (its edge to the 3.5th) has eased off by one more step
                let depth = r * (1 - pow(1 - CGFloat(i) / CGFloat(n), 1 / 3.5))
                let w = size.width - 2 * depth, h = size.height - 2 * depth
                let ring = Capsule().path(in: CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h))
                if i > 0 {
                    ctx.blendMode = .clear
                    ctx.fill(ring, with: .color(.black))
                    ctx.blendMode = .normal
                }
                let edge = 1 - (CGFloat(i) + 0.5) / CGFloat(n)
                let k = 1 / (1 / mag + (1 - 1 / mag) * edge)
                ctx.drawLayer { l in
                    l.clip(to: ring)
                    l.translateBy(x: c.x, y: c.y)
                    l.scaleBy(x: k, y: k)
                    l.translateBy(x: -c.x, y: -c.y)
                    l.draw(seen, at: CGPoint(x: pad, y: pad), anchor: .topLeading)
                }
            }
        } symbols: {
            copy.tag(0)
        }
        .frame(width: box.width + 2 * pad, height: box.height + 2 * pad)
        .padding(-pad)
    }
}

/// the held lens: a drop of clear glass of our own (no system material, nothing blurred live). it grows
/// out of the pill (lift), follows the finger with a little spring and stretches with its speed; what's under
/// it comes up larger and bends over its shoulder (LensCopy), a hairline rim, a soft sheen along its top, a
/// shadow: the glass gets thicker as it grows. let go, it lands back on the pill (lift 0: the pill's size and
/// white, the copy at 1:1)
struct RailDrop<Copy: View>: View {
    let rail: RailState
    let lo: CGFloat, hi: CGFloat
    /// the rail's size, the lifted drop's
    let box: CGSize, full: CGSize
    let pill: CGSize
    let copy: Copy
    var body: some View {
        let c = dropAt(rail, lo: lo, hi: hi, box: box)
        let size = dropSize(rail, full: full, pill: pill)
        let l = rail.lift, g = min(1, max(0, l))
        ZStack(alignment: .topLeading) {
            // the glass body under the copy: from the pill's white to nearly clear (the system lens)
            Capsule()
                .fill(Color.black.opacity(0.12 * g))
                .overlay(Capsule().fill(Color.white.opacity(0.16 + (0.05 - 0.16) * g)))
                .shadow(color: .black.opacity(0.2 * g), radius: 12, y: 5)
                .frame(width: size.width, height: size.height)
                .position(c)
            LensCopy(at: c, size: size, mag: 1 + (rail.across ? 0.26 : 0.15) * l, box: box, copy: copy)
            // its shoulder takes a little light
            Capsule()
                .strokeBorder(.white.opacity(0.12 * g), lineWidth: 5)
                .blur(radius: 3)
                .clipShape(.capsule)
                .frame(width: size.width, height: size.height)
                .position(c)
                .blendMode(.plusLighter)
            // a hairline rim, brightest along the top and the bottom, and a soft sheen inside the top
            Capsule()
                .strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.5), location: 0), .init(color: .white.opacity(0.07), location: 0.45),
                                                     .init(color: .white.opacity(0.07), location: 0.6), .init(color: .white.opacity(0.3), location: 1)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
                .frame(width: size.width, height: size.height)
                .position(c)
                .opacity(g)
            Capsule()
                .fill(LinearGradient(colors: [.white.opacity(0.08), .white.opacity(0)], startPoint: .top, endPoint: .bottom))
                .frame(width: max(0, size.width - 16), height: size.height * 0.46)
                .position(x: c.x, y: c.y - size.height * 0.2)
                .opacity(g)
        }
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .modifier(Follow(rail: rail))
    }
}

/// ios 18's drop: the pill itself, a little larger and lighter with a rim while held (the flat look of
/// the other glass there), under the labels
struct FlatDrop: View {
    let rail: RailState
    let lo: CGFloat, hi: CGFloat
    /// the rail's size, the lifted drop's
    let box: CGSize, full: CGSize
    let pill: CGSize
    var body: some View {
        let l = rail.lift, g = min(1, max(0, l))
        let size = CGSize(width: pill.width + 8 * l, height: pill.height + 6 * l)
        Capsule()
            .fill(.white.opacity(0.16 + 0.08 * g))
            .overlay { GlassRim(shape: Capsule(), u: 1, glint: false).opacity(g) }
            .frame(width: size.width, height: size.height)
            .position(dropAt(rail, lo: lo, hi: hi, box: box))
            .frame(width: box.width, height: box.height, alignment: .topLeading)
            .modifier(Follow(rail: rail))
            .allowsHitTesting(false)
    }
}

/// a page as one layer (on: fixed per platform, so the page's state never resets with it)
#if os(macOS)
/// a page in a view of its own: swiftui goes over everything in its tree for every frame something moves in,
/// so the pages kept ready out of sight made each slide three times the work
private struct Own<Content: View>: NSViewRepresentable {
    let content: Content

    func makeNSView(context: Context) -> NSHostingView<Content> {
        let v = NSHostingView(rootView: content)
        v.sizingOptions = []
        v.safeAreaRegions = []
        return v
    }
    func updateNSView(_ v: NSHostingView<Content>, context: Context) { v.rootView = content }
    // always the window's size: asked, it would lay the whole page out for an answer
    func sizeThatFits(_ p: ProposedViewSize, nsView: NSHostingView<Content>, context: Context) -> CGSize? { p.replacingUnspecifiedDimensions() }
}
#endif

private struct PageLayer: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.compositingGroup() } else { content }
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
