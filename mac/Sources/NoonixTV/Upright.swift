import SwiftUI

/// a phone held upright gets layouts made for a phone (in points, native pieces) while landscape
/// keeps the tv-like pages and the rail. a build has it when its Info.plist says NXUpright
/// (mac/ios.sh, unless NOONIX_UPRIGHT=0). the same variable at launch says otherwise (tests)
enum Upright {
    /// the pages' side margin
    static let margin: CGFloat = 20
    /// iphone duo closed: the clock and the signal are a column down the right, what's beside it stays clear
    static var strip: CGFloat { max(0, Theme.safeRight - 12) }
    #if os(iOS)
    private static let env = ProcessInfo.processInfo.environment["NOONIX_UPRIGHT"]
    static let on = Platform.phone && (env.map { $0 != "0" } ?? (Bundle.main.object(forInfoDictionaryKey: "NXUpright") as? Bool ?? false))
    /// dev: turned upright at launch (a simulator can't be turned without its window)
    static let start = on && env == "start"
    #else
    static let on = false
    static let start = false
    #endif
}

#if os(iOS)
/// upright: the page, a header with its name and the profile's face, a glass tab bar at the bottom
/// (home, movies, shows, library) with search as its own round button beside it
struct UprightShell: View {
    @Environment(AppModel.self) private var app
    static let tabs: [Page] = [.home, .movies, .shows, .library]

    var body: some View {
        let top = max(Theme.safeTop, 20)
        ZStack(alignment: .top) {
            Group {
                switch app.page {
                case .home, .movies, .shows:
                    if let r = app.rails[app.page] { UprightRails(rails: r).id(ObjectIdentifier(r)) }
                case .library: UprightLibrary().padding(.trailing, Upright.strip)
                case .search: UprightSearch().padding(.trailing, Upright.strip)
                case .settings: UprightSettings().padding(.trailing, Upright.strip)
                }
            }
            .safeAreaPadding(.top, top + 52)
            .safeAreaPadding(.bottom, 64 + max(Theme.safeBottom, 12))
            .animation(.easeInOut(duration: AppModel.pageFade), value: app.page)

            // a row opened as a list, over the page and under the header
            if let l = app.listed { UprightList(model: l).id(ObjectIdentifier(l)).environment(\.pressLayer, 0.5) }

            // a row's name passing under the page's never reads through it
            // (a piece of the backdrop itself: two hues have no one colour up here)
            Dusk().frame(height: app.size.height)
                .frame(height: top + 52 + 8, alignment: .top).clipped()
                .mask { LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.93), location: 0.78), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                .allowsHitTesting(false)
            UprightHeader().padding(.top, top)
        }
        .overlay(alignment: .bottom) { UprightBar().padding(.bottom, max(Theme.safeBottom - 6, 10)) }
    }
}

/// home, movies, shows upright: ten popular titles as tall cards side by side, then the rows sideways
struct UprightRails: View {
    @Environment(AppModel.self) private var app
    let rails: Rails
    /// where the cards start out
    @State private var at: String?
    /// the card in the middle, by where it is: scrollPosition's id can go stale or nil
    @State private var middle: String?
    @State private var rest = CardRest()
    /// between the last card and the first again
    @State private var gone = false

    /// one card a swipe, a dot for each under them
    private func big(_ W: CGFloat) -> some View {
        let w = W - 2 * Upright.margin, h = min(app.size.height * 0.5, w * 1.25)
        let leads = rails.leads, now = leads.firstIndex { $0.id == middle } ?? 0
        return VStack(spacing: 11) {
            if leads.isEmpty {
                UprightHero(item: nil, width: w, height: h)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(leads.enumerated()), id: \.element.id) { i, it in
                            let on = rails.started(it)
                            UprightHero(item: on ?? it, plays: on != nil, front: i == now, width: w, height: h)
                                .onGeometryChange(for: Bool.self) { abs($0.frame(in: .global).midX - W / 2) < w / 2 } action: { if $0 { middle = it.id } }
                        }
                    }
                    .scrollTargetLayout()
                    .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { rest.moved = Date(); rest.away = $0.y < -h * 0.4 }
                }
                .contentMargins(.horizontal, Upright.margin, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                .scrollPosition(id: $at)
                .scrollIndicators(.hidden)
                .frame(width: W, height: h)
                .opacity(gone ? 0 : 1)
            }
            if leads.count > 1 {
                RoamDots(clock: rails.clock, count: leads.count, at: now, dot: 6)
            }
        }
        .frame(width: W)
        .background { CardClock(rails: rails, rest: rest, turn: turn) }
        // the title the other layout was at, if it's one of these
        .onChange(of: rails.mix.isEmpty, initial: true) { _, none in
            if !none, at == nil || !rails.leads.contains(where: { $0.id == at }) { at = rails.leads[rails.mixAt < rails.leads.count ? rails.mixAt : 0].id }
        }
        .onChange(of: middle) { _, id in
            guard app.upright, !rails.mix.isEmpty, let i = rails.leads.firstIndex(where: { $0.id == id }) else { return }
            if rails.mixAt != i { rails.go(i, hand: true) }
            for k in i - 1...i + 2 where rails.leads.indices.contains(k) { app.prefetch(rails.leads[k]) }
        }
    }

    /// the clock's: on to this card
    private func turn(_ i: Int) async {
        guard rails.leads.indices.contains(i) else { return }
        // where it really is first: an id it already holds wouldn't move it
        at = middle
        // after the last one the first is there again, not all of them flying back
        if i == 0 || UIAccessibility.isReduceMotionEnabled {
            withAnimation(.easeOut(duration: 0.18)) { gone = true }
            try? await Task.sleep(for: .milliseconds(200))
            at = rails.leads[i].id
            withAnimation(.easeOut(duration: 0.26)) { gone = false }
        } else {
            try? await Task.sleep(for: .milliseconds(30))
            withAnimation(.smooth(duration: 0.55)) { at = rails.leads[i].id }
        }
    }

    var body: some View {
        let W = app.size.width
        let shown = rails.shown
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 26) {
                if app.turns { big(W) }
                ForEach(shown) { row in
                    UprightRow(row: row, width: W)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .task { await rails.load() }
        .onChange(of: Net.shared.online) { _, on in if on { Task { await rails.loadMix() } } }
    }
}

/// what the cards' clock looks at on every step: read, never watched
@MainActor final class CardRest {
    var moved = Date.distantPast
    /// scrolled out of sight
    var away = false
}

/// turns the big cards over by themselves (HomeView's Roamer, upright): its own view, so what it watches
/// doesn't lay the page out again
private struct CardClock: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityVoiceOverEnabled) private var spoken
    let rails: Rails
    let rest: CardRest
    let turn: (Int) async -> Void

    var body: some View {
        let runs = app.upright && app.turns && app.page == rails.page && app.detailStack.isEmpty && app.listed == nil && app.pageOnTop
            && phase == .active && !spoken && rails.mix.count > 1
        Color.clear.task(id: runs) { if runs { await run() } }
    }

    private func run() async {
        let since = Date()
        var last = since, waited = 0.0
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
            let d = min(0.25, Date().timeIntervalSince(last))
            last = Date()
            if rest.away || RoamClock.paused(since: since) || last.timeIntervalSince(rest.moved) < 0.3 { continue }
            if rails.clock.t < 1 { rails.clock.t = min(1, rails.clock.t + d / RoamClock.secs); continue }
            // the next one isn't all here yet: a slow line gets a few seconds more
            waited += d
            let next = (rails.mixAt + 1) % rails.leads.count
            guard waited > 5 || AppModel.key(rails.leads[next]).flatMap({ app.heroCache[$0] }) != nil else { continue }
            waited = 0
            rails.go(next, hand: true)
            await turn(next)
        }
    }
}

/// a big title: its backdrop, logo, one meta line, the start of its story, play (watched before) or details.
/// a tap on it does the same
struct UprightHero: View {
    @Environment(AppModel.self) private var app
    let item: Item?
    var plays = false
    /// the one in the middle: the piece that moves as the phone turns
    var front = true
    let width: CGFloat
    let height: CGFloat

    /// its details haven't come for a while: the list's own picture then
    @State private var late = false
    static let px = 1100
    /// the size it's drawn at: the details name the original, several times the download
    static func fit(_ url: String) -> String { url.replacingOccurrences(of: "/original/", with: "/w1280/") }

    private let dim = Color(red: 0.03, green: 0.025, blue: 0.06)
    private let gap: CGFloat = 18, button: CGFloat = 46
    /// the corners go around the button's, the same gap all along
    private var corner: CGFloat { gap + button / 2 }

    private func go() {
        guard let item else { return }
        if plays { app.playOn(item) } else { app.open(item) }
    }

    var body: some View {
        let details = AppModel.key(item).flatMap { app.heroCache[$0] }
        let episode = item?.kind == "episode"
        ZStack(alignment: .bottomLeading) {
            if item == nil {
                Theme.skeleton
                VStack(alignment: .leading, spacing: 14) {
                    RoundedRectangle(cornerRadius: 14).fill(Theme.skeleton).frame(width: width * 0.56, height: 58)
                    Capsule().fill(Theme.skeleton).frame(width: width * 0.42, height: 13)
                    ForEach([0.94, 0.88, 0.5], id: \.self) { f in Capsule().fill(Theme.skeleton).frame(width: (width - 2 * gap) * f, height: 12) }
                    Capsule().fill(Theme.skeleton).frame(height: button)
                }
                .padding(gap)
                .skeletonWait()
            } else {
                // one picture: the list's and the details' are often two, the first gave way to the second at once
                Art(url: details == nil && !late ? nil : (details?.item.backdrop ?? item?.backdrop ?? item?.still).map(Self.fit), radius: 0, px: Self.px, keeps: true)
                    .frame(width: width, height: height)
            }
            if let item {
                let story = item.overview.flatMap { $0.isEmpty ? nil : $0 } ?? item.showOverview ?? ""
                VStack(alignment: .leading, spacing: 10) {
                    LogoBox(url: details?.item.logo, title: (episode ? item.showTitle : item.title) ?? "", titleSize: 30, leading: true, bottom: true)
                        .frame(width: width * 0.7, height: 84, alignment: .bottomLeading)
                        .turnMark(front ? "herologo" : "herologo:" + item.id)
                    if episode, let code = item.episodeCode {
                        Text(code + (item.episodeTitle.map { "  " + $0 } ?? ""))
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.fg).lineLimit(1)
                    }
                    MetaLine(item: item, details: details, u: 0.5, maxWidth: width - 40)
                    if !story.isEmpty {
                        Text(story)
                            .font(.system(size: 14)).foregroundStyle(Theme.fg.opacity(0.86))
                            .lineSpacing(1.5).lineLimit(height < 360 ? 2 : 3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 10) {
                        Button { go() } label: {
                            Label(plays ? L("Play") : L("Details"), systemImage: plays ? "play.fill" : "info.circle")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.focusFg)
                                .frame(maxWidth: .infinity).frame(height: button)
                                .background(Capsule().fill(.white))
                                .contentShape(.capsule)
                        }
                        if plays {
                            Button { app.open(item) } label: {
                                Image(systemName: "info.circle").font(.system(size: 20, weight: .medium)).foregroundStyle(Theme.fg)
                                    .frame(width: button, height: button)
                            }
                            .buttonStyle(RoundGlass(look: .regular))
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(gap)
                .frame(width: width, alignment: .leading)
                // dark from just over the words down
                .background {
                    LinearGradient(stops: [.init(color: dim.opacity(0), location: 0), .init(color: dim.opacity(0.8), location: 0.46),
                                           .init(color: dim.opacity(0.94), location: 1)], startPoint: .top, endPoint: .bottom)
                        .padding(.top, -height * 0.16)
                }
            }
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: corner, style: .circular))
        .contentShape(.rect(cornerRadius: corner))
        .onTapGesture { if item != nil { Haptics.soft(); go() } }
        .task(id: item?.id) {
            app.prefetch(item)
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled, item != nil { late = true }
        }
    }
}

/// one row sideways: its name, then covers about 2.6 across
struct UprightRow: View {
    @Environment(AppModel.self) private var app
    let row: RowModel
    let width: CGFloat

    var body: some View {
        // held upright every row is covers: stills are for the wide screen
        let cw = (width - 2 * Upright.margin - 2 * 12) / 2.6
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(Lc(row.row.title)).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.fg).lineLimit(1)
                    // it's the one on its way to the header (or back). the button and the names stay, the list comes over them
                    .opacity(app.listed.map { $0.row === row && $0.flies } == true ? 0 : 1)
                    .animation(nil, value: app.listed?.flies)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { row.titlePlace = $0 }
                // all of them in a list, the room of the whole screen
                if row.items.count > 2 {
                    Button { app.openList(row) } label: {
                        Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.fg)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(.white.opacity(0.12)))
                            .frame(width: 44, height: 28)
                            .contentShape(.rect.inset(by: -8))
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, -8)
                    .accessibilityLabel(L("Show as a list"))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Upright.margin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    if !row.loaded {
                        ForEach(0..<4, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: 8) {
                                RoundedRectangle(cornerRadius: 14).fill(Theme.skeleton).frame(width: cw, height: cw * 1.5)
                                Capsule().fill(Theme.skeleton).frame(width: cw * 0.66, height: 11)
                            }
                            .skeletonWait()
                        }
                    }
                    ForEach(Array(row.items.enumerated()), id: \.element.id) { i, it in
                        UprightTile(item: it, row: row, width: cw) { app.activate(row, it) }
                            .onAppear { if i >= row.items.count - 4 { row.loadMore() } }
                    }
                }
                .padding(.horizontal, Upright.margin)
            }
            .scrollIndicators(.hidden)
            .task { await row.load() }
        }
    }
}

/// a cover with its name under it, and the episode's line where there is one. held: its options
struct UprightTile: View {
    @Environment(AppModel.self) private var app
    let item: Item
    var row: RowModel?
    let width: CGFloat
    var options = true
    /// the library's history: a title there can be on its way out too
    var counts = false
    let tap: () -> Void
    // not view state: it moves with every frame of a scroll
    @State private var place = PressRect()
    @State private var down = false

    var body: some View {
        let title = item.kind == "episode" ? item.showTitle ?? item.title ?? "" : item.title ?? ""
        let removal = counts || row.map { Rails.undoable.contains($0.id) } == true ? app.removal(item) : nil
            VStack(alignment: .leading, spacing: 5) {
                ZStack(alignment: .bottom) {
                    // as large as on its side: nothing decodes again as the phone turns
                    Art(url: item.poster, radius: 14, px: 700, placeholder: title, u: 0.5)
                        .padding(removal == nil ? 0 : 8)
                        .opacity(removal == nil ? 1 : 0.55)
                        .frame(width: width, height: width * 1.5)
                    if let removal {
                        UndoFace(removal: removal, radius: 14, u: 0.5, width: width)
                            .frame(width: width, height: width * 1.5)
                            .transition(.opacity)
                    }
                    if removal == nil, let p = item.progress, p > 0.01, p < 0.97 {
                        Capsule().fill(.white.opacity(0.28)).frame(height: 4)
                            .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(Theme.accent).frame(width: g.size.width * p) } }
                            .padding(10)
                    }
                }
                .animation(.easeInOut(duration: 0.42), value: removal == nil)
                // on its way to the row's list (or back): that one is it
                .opacity(app.listed.map { $0.row === row && $0.flies && $0.from[item.id] != nil } == true ? 0 : 1)
                .animation(nil, value: app.listed?.flies)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("root")) } action: { place.r = $0; row?.places[item.id] = $0 }
                .onDisappear { row?.places[item.id] = nil }
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.fg).lineLimit(1)
                if item.kind == "episode", let code = item.episodeCode {
                    Text(code + (item.episodeTitle.map { "  " + $0 } ?? "")).font(.system(size: 13)).foregroundStyle(Theme.fg2).lineLimit(1)
                }
            }
            .frame(width: width, alignment: .leading)
            .scaleEffect(down ? 0.96 : 1)
            .animation(.easeOut(duration: 0.14), value: down)
            .contentShape(.rect)
            .onTapGesture { Haptics.soft(0.5); tap() }
            .onLongPressGesture(minimumDuration: 0.45) {
                // on its way out: a hold takes it back too
                if removal != nil { Haptics.soft(0.5); app.undoRemoval(item) } else if options { app.menu = CardMenu(item: item, row: row, at: place.r) }
            } onPressingChanged: { down = $0 }
            .turnMark("card:" + item.id)
            .accessibilityAddTraits(.isButton)
    }
}

/// three covers across (library, search)
struct UprightGrid: View {
    let items: [Item]
    let width: CGFloat
    var options = true
    var counts = false
    let tap: (Int) -> Void

    var body: some View {
        let cw = (width - 2 * Upright.margin - 2 * 10) / 3
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(cw), spacing: 10), count: 3), alignment: .leading, spacing: 16) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                UprightTile(item: it, width: cw, options: options, counts: counts) { tap(i) }
            }
        }
        .padding(.horizontal, Upright.margin)
    }
}

#if os(iOS)
/// the system's segmented control with the pick in the theme's accent (swiftui's takes no colour)
private struct Segments: UIViewRepresentable {
    let names: [String]
    let at: Int
    let tint: Color
    let pick: (Int) -> Void

    func makeCoordinator() -> Picked { Picked() }
    func makeUIView(context: Context) -> UISegmentedControl {
        let c = UISegmentedControl(items: names)
        c.addTarget(context.coordinator, action: #selector(Picked.changed), for: .valueChanged)
        let font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        c.setTitleTextAttributes([.font: font, .foregroundColor: UIColor.white], for: .normal)
        c.setTitleTextAttributes([.font: font, .foregroundColor: UIColor(Theme.focusFg)], for: .selected)
        return c
    }
    func updateUIView(_ c: UISegmentedControl, context: Context) {
        context.coordinator.pick = pick
        for (i, n) in names.enumerated() where c.titleForSegment(at: i) != n { c.setTitle(n, forSegmentAt: i) }
        c.selectedSegmentTintColor = UIColor(tint)
        if c.selectedSegmentIndex != at { c.selectedSegmentIndex = at }
    }
    func sizeThatFits(_ p: ProposedViewSize, uiView: UISegmentedControl, context: Context) -> CGSize? {
        CGSize(width: p.width ?? uiView.intrinsicContentSize.width, height: p.height ?? 40)
    }

    final class Picked: NSObject {
        var pick: (Int) -> Void = { _ in }
        @objc func changed(_ c: UISegmentedControl) { pick(c.selectedSegmentIndex) }
    }
}
#endif

/// the library upright: its lists as a segmented control over their grids, side by side: a finger slides from one
/// to the next
struct UprightLibrary: View {
    @Environment(AppModel.self) private var app
    /// the page in the middle, by where it is, and where the pages were sent (the picked tab can change before
    /// they're laid out: the position alone then says one and shows another)
    @State private var seen = 0
    @State private var sent: String?
    @State private var fresh = true
    /// a picked tab is on its way until then: the pages it passes aren't picks
    @State private var led = Date().addingTimeInterval(0.6)

    var body: some View {
        let m = app.library, W = app.size.width - Upright.strip
        VStack(spacing: 6) {
            #if os(iOS)
            Segments(names: LibraryModel.tall.map(LibraryModel.name), at: LibraryModel.tall.firstIndex(of: m.section) ?? 0, tint: Theme.accent) { i in
                withAnimation(.easeOut(duration: 0.34)) { m.pick(LibraryModel.tall[i]) }
            }
            .frame(height: 40)
            .padding(.horizontal, Upright.margin)
            .padding(.top, 8)
            #endif
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(LibraryModel.tall, id: \.self) { s in
                        page(m.grid(s), W).frame(width: W)
                    }
                }
                .scrollTargetLayout()
                .onGeometryChange(for: Int.self) { Int((-$0.frame(in: .scrollView).minX / max(1, W)).rounded()) } action: { n in
                    seen = n
                    if Date() > led, let s = LibraryModel.tall[safe: n], s != m.section { Haptics.select(); m.pick(s) }
                }
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: Binding(get: { sent ?? m.section }, set: { sent = $0 }))
            .onChange(of: m.section) { _, s in
                if LibraryModel.tall[safe: seen] != s { led = Date().addingTimeInterval(0.5) }
                if sent != s, LibraryModel.tall[safe: seen] != s { sent = s }
            }
            .task(id: m.section) {
                try? await Task.sleep(for: .milliseconds(fresh ? 60 : 450))
                fresh = false
                guard !Task.isCancelled, !FingerDown.shared.held, LibraryModel.tall[safe: seen] != m.section else { return }
                led = Date().addingTimeInterval(0.5)
                sent = LibraryModel.tall[safe: seen]
                try? await Task.sleep(for: .milliseconds(30))
                sent = m.section
            }
            .scrollIndicators(.hidden)
            // the grids go on under the tab bar
            .ignoresSafeArea(edges: .bottom)
        }
    }

    @ViewBuilder private func page(_ g: GridModel, _ W: CGFloat) -> some View {
        let under = 64 + max(Theme.safeBottom, 12)
        if g.items.isEmpty, g.loaded || g.failed {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                EmptyLibrary(model: g)
                Spacer(minLength: 0)
                Spacer(minLength: 0).frame(maxHeight: 40)
            }
            .padding(.bottom, under)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.vertical) {
                Group {
                    if g.items.isEmpty {
                        UprightWait(width: W)
                    } else {
                        // files have no card options
                        UprightGrid(items: g.items, width: W, options: g.section != "files", counts: g.counts) { i in g.activate(i, app: app) }
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, under)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// the covers' places while a grid is on its way
private struct UprightWait: View {
    let width: CGFloat
    var body: some View {
        let cw = (width - 2 * Upright.margin - 2 * 10) / 3
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(cw), spacing: 10), count: 3), alignment: .leading, spacing: 16) {
            ForEach(0..<12, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: 14).fill(Theme.skeleton).frame(width: cw, height: cw * 1.5)
                    Capsule().fill(Theme.skeleton).frame(width: cw * 0.66, height: 11)
                }
                .skeletonWait()
            }
        }
        .padding(.horizontal, Upright.margin)
        .allowsHitTesting(false)
    }
}

/// search upright: the field, then shows and movies as one grid (popular ones until something's typed)
struct UprightSearch: View {
    @Environment(AppModel.self) private var app
    @FocusState private var field: Bool
    @State private var run: Task<Void, Never>?

    var body: some View {
        @Bindable var s = app.search
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.fg2)
                    TextField(L("Search"), text: $s.query)
                        .focused($field)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .foregroundStyle(Theme.fg)
                    if !s.query.isEmpty {
                        Button { s.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.fg2) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .nxGlass(.tinted(.black.opacity(0.2)), in: .capsule, interactive: true)
                .padding(.horizontal, Upright.margin)
                .onTapGesture { field = true }
                let kinds = ["all", "show", "movie"]
                Segments(names: [L("All"), L("Shows"), L("Movies")], at: kinds.firstIndex(of: s.kind) ?? 0, tint: Theme.accent) { i in
                    s.kind = kinds[i]; field = false
                }
                .frame(height: 40)
                .padding(.horizontal, Upright.margin)
                // still coming: the tiles' places
                if s.busy && s.grid.items.isEmpty {
                    UprightWait(width: app.size.width - Upright.strip)
                } else if s.grid.items.isEmpty, !Net.shared.online {
                    Empty(symbol: "wifi.slash", title: L("You're offline"), detail: L("Search needs the internet. It picks up again once you're back online."))
                        .frame(maxWidth: .infinity).padding(.top, 60)
                } else if s.grid.items.isEmpty, s.typing {
                    SearchNone().frame(maxWidth: .infinity).padding(.top, 60)
                }
                UprightGrid(items: s.grid.items, width: app.size.width - Upright.strip) { i in
                    if let it = s.grid.items[safe: i] { field = false; app.open(it) }
                }
            }
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .onChange(of: s.query) {
            run?.cancel()
            run = Task {
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { await s.run() }
            }
        }
        .task { await s.popular() }
        // the search button again: typing
        .onChange(of: s.fieldFocus) { field = true }
    }
}

/// settings upright: the sections as a list, each one its own page (the header has the way back)
struct UprightSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let u = app.u, m = app.settings
        ZStack {
            Wallpaper().ignoresSafeArea()
            list(m, u)
                .modifier(PullShift(under: true))
            if m.opened {
                section(m, u)
                    .environment(\.pressLayer, 0.5)
                    // a new theme fades in with both half there: something solid under them, or the list shows
                    .background { ZStack { LinearGradient(colors: [Dusk.top, Dusk.deep], startPoint: .top, endPoint: .bottom); Wallpaper() }.ignoresSafeArea() }
                    .modifier(PullShift(under: false))
                    .transition(.move(edge: .trailing))
            }
        }
        .task { await m.load(app: app) }
        .onDisappear { if app.page != .settings { m.reset(); m.fold.list = 0 } }
    }

    /// where the lines start: as far down as setup's, in a thumb's reach. looking something up they get the room
    private var low: CGFloat { max(0, app.size.height * 0.42 - Self.head) }
    fileprivate static var head: CGFloat { max(Theme.safeTop, 20) + 52 }
    /// the lines are at least this tall: a short page folds its name away too
    private var least: CGFloat { max(0, app.size.height - Self.head - 64 - max(Theme.safeBottom, 12)) }

    private func list(_ m: SettingsModel, _ u: CGFloat) -> some View {
        let found = !m.query.trimmingCharacters(in: .whitespaces).isEmpty
        let big = found || app.keyboardTop < app.size.height ? 0 : low
        return ScrollView(.vertical) {
            BigName(text: L("Settings"), height: big, fold: \.list)
            Group {
                if found { rows(m.searchLines(app: app), m, u) }
                else {
                    VStack(spacing: 6 * u) {
                        ForEach(Array(SettingsModel.sections.enumerated().dropFirst()), id: \.offset) { i, s in
                            SettingsRow(line: .init(label: s.name, value: "›", symbol: s.symbol), focused: false, u: u)
                                .onTap(.select) {
                                    Platform.hideKeyboard()
                                    m.section = i
                                    m.showNow()
                                    m.inPage = true
                                    withAnimation(.smooth(duration: 0.32)) { m.opened = true }
                                }
                        }
                    }
                }
            }
            .padding(.horizontal, Upright.margin - 10)
            .padding(.vertical, 12)
            .padding(.bottom, 60)
            .frame(minHeight: big > 0 ? least : 0, alignment: .top)
        }
        .scrollTargetBehavior(Folds(height: big))
        .animation(.smooth(duration: 0.3), value: big)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        // the field at the thumb: over the tab bar, over the keyboard while it's up
        .overlay(alignment: .bottom) {
            let bar = 64 + max(Theme.safeBottom, 12)
            SettingsField(u: u, height: 46, size: 16)
                .nxGlass(.tinted(.black.opacity(0.35)), in: .capsule)
                // lined up with the tab bar under it, as far from it as the bar's own parts
                .padding(.horizontal, 16)
                .padding(.bottom, app.keyboardTop < app.size.height ? 8 : 56 + max(Theme.safeBottom - 6, 10) + 12 - bar)
                .offset(y: -max(0, app.size.height - min(app.size.height, app.keyboardTop) - bar))
        }
    }

    private func rows(_ lines: [SettingsModel.Line], _ m: SettingsModel, _ u: CGFloat) -> some View {
        LazyVStack(spacing: 6 * u) {
            ForEach(SettingsModel.Line.placed(lines)) { p in
                let i = p.i, l = p.line
                Group {
                    if l.header {
                        SettingsHeader(text: l.label, height: (i == 0 ? 52 : 90) * u, u: u).padding(.horizontal, 30 * u)
                    } else if l.kind == "brand" {
                        BrandRow(version: l.value, focused: false, u: u)
                            .onTap(l.act.isEmpty ? nil : .soft) { m.index = i; m.run(l, app: app) }
                    } else if l.kind == "tiles" {
                        TilesRow(line: l, on: nil, width: app.size.width - 2 * Upright.margin, u: u) { c in m.index = i; m.run(.init(label: c.label, act: c.act), app: app) }
                            .padding(.horizontal, 10)
                    } else {
                        SettingsRow(line: l, focused: false, u: u, inert: l.act.isEmpty && !l.checkable, slid: { m.index = i; m.slide(l, $0, app: app) }, mover: m.mover, at: i)
                            .onTap(l.act.isEmpty ? nil : l.checkable ? .select : .soft) {
                                if m.mover.quiet { return }
                                Platform.hideKeyboard(); m.index = i; m.run(l, app: app)
                            }
                    }
                }
                .modifier(Carried(mover: m.mover, line: l, i: i, gap: 6 * u))
            }
        }
    }

    private func section(_ m: SettingsModel, _ u: CGFloat) -> some View {
        let lines = m.lines(app: app)
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                BigName(text: SettingsModel.sections[safe: m.section]?.name ?? "", height: low, fold: \.page)
                rows(lines, m, u)
                .padding(.horizontal, Upright.margin - 10)
                .padding(.vertical, 12)
                .frame(minHeight: least, alignment: .top)
            }
            .scrollTargetBehavior(Folds(height: low))
            .scrollIndicators(.hidden)
            // something just added: into view
            .onChange(of: lines.count) {
                if !app.flow.focusAct.isEmpty, let i = lines.firstIndex(where: { $0.act == app.flow.focusAct }) {
                    m.index = i
                    app.flow.focusAct = ""
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(lines[i].place(i), anchor: .center) }
                }
            }
        }
    }
}

/// a settings page's name, big in the middle over its lines. scrolled it goes, and stands in the header instead
private struct BigName: View {
    @Environment(AppModel.self) private var app
    let text: String
    let height: CGFloat
    let fold: ReferenceWritableKeyPath<SettingsModel.Fold, CGFloat>

    var body: some View {
        let head = UprightSettings.head, height = height, f = app.settings.fold
        Text(text).font(.system(size: 42, weight: .bold)).foregroundStyle(Theme.fg)
            .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 24)
            // the middle of what's over the lines, the header's row counted in
            .offset(y: -20)
            .visualEffect { c, g in
                let mid = g.frame(in: .global).midY
                return c.opacity(height < 1 ? 0 : min(1, max(0, (mid - head - 24) / (height * 0.25))))
            }
            .frame(maxWidth: .infinity).frame(height: height)
            .accessibilityHidden(true)
            .onGeometryChange(for: CGFloat.self) { g in
                height < 1 ? 1 : min(1, max(0, ((head - g.frame(in: .global).minY) / height - 0.45) / 0.3))
            } action: { if f[keyPath: fold] != $0 { f[keyPath: fold] = $0 } }
    }
}

/// let go halfway, the big name is either all there or gone
private struct Folds: ScrollTargetBehavior {
    let height: CGFloat
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let y = target.rect.minY, most = context.contentSize.height - context.containerSize.height
        guard height > 1, y > 0, y < height, most >= height else { return }
        target.rect.origin.y = y < height / 2 ? 0 : height
    }
}

/// a title upright: the backdrop on top (it stretches when pulled down), the logo and meta line, a
/// full-width play with round buttons beside it, the story (three lines, a tap shows all), seasons as
/// pills over a list of episodes, the cast and more like this
struct UprightDetails: View {
    @Environment(AppModel.self) private var app
    let model: DetailsModel
    @State private var story = false
    @State private var long = false
    /// the page slid under the clock and the back button
    @State private var under = false

    var body: some View {
        let W = app.size.width
        let d = model.details
        let it = d?.item ?? model.item
        let episode = model.item.kind == "episode"
        ZStack(alignment: .topLeading) {
            Dusk(rise: true)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18) {
                    // the picture: taller as the page is pulled past its top
                    GeometryReader { g in
                        let pull = max(0, g.frame(in: .scrollView).minY)
                        Art(url: it.backdrop ?? model.item.backdrop, radius: 0, px: 1100)
                            .frame(width: W, height: g.size.height + pull)
                            .overlay {
                                LinearGradient(stops: [.init(color: Dusk.deep.opacity(0), location: 0.45), .init(color: Dusk.deep, location: 1)],
                                               startPoint: .top, endPoint: .bottom)
                            }
                            .offset(y: -pull)
                            .onChange(of: g.frame(in: .scrollView).minY < -W * 0.25) { _, on in
                                withAnimation(.easeOut(duration: 0.2)) { under = on }
                            }
                    }
                    .frame(height: W * 9 / 16 + Theme.safeTop * 0.6)

                    VStack(alignment: .leading, spacing: 12) {
                        LogoBox(url: d?.item.logo, title: (episode ? model.item.showTitle : model.item.title) ?? "", loading: d == nil && !model.failed,
                                titleSize: 30, leading: true, bottom: true)
                            .frame(width: W * 0.72, height: 80, alignment: .bottomLeading)
                            .turnMark("logo")
                            .overlay(alignment: .bottomLeading) {
                                if d == nil, !model.failed { RoundedRectangle(cornerRadius: 14).fill(Theme.skeleton).frame(width: W * 0.5, height: 56).skeletonWait() }
                            }
                        MetaLine(item: it, details: d, u: 0.5, maxWidth: W - 40)
                        buttons
                        if let o = it.overview, !o.isEmpty {
                            HStack(alignment: .bottom, spacing: 12) {
                                Text(o).font(.system(size: 15)).foregroundStyle(Theme.fg2)
                                    .lineLimit(story ? nil : 3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(alignment: .top) {
                                        // all of it, unseen: is there more than the three lines
                                        Text(o).font(.system(size: 15)).fixedSize(horizontal: false, vertical: true).hidden()
                                            .onGeometryChange(for: Bool.self) { $0.size.height > 62 } action: { long = $0 }
                                    }
                                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.fg3)
                                    .rotationEffect(.degrees(story ? 180 : 0)).padding(.bottom, 4)
                                    .opacity(long ? 1 : 0)
                            }
                            .contentShape(.rect)
                            .onTapGesture { if long { withAnimation(.easeOut(duration: 0.24)) { story.toggle() } } }
                        } else if d == nil, !model.failed {
                            WaitLines(widths: [1, 0.96, 0.7], width: W - 40, height: 12, gap: 9)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, -60)

                    if model.hasSeasons { seasons; episodes }
                    if let cast = d?.cast, !cast.isEmpty { castRow(cast) } else if d == nil, !model.failed { castWait }
                    if !model.more.items.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L("More Like This")).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.fg).padding(.horizontal, 20)
                            ScrollView(.horizontal) {
                                LazyHStack(spacing: 12) {
                                    ForEach(model.more.items) { m in
                                        UprightTile(item: m, width: (W - 2 * Upright.margin - 2 * 12) / 2.6) { app.open(m) }
                                    }
                                }
                                .padding(.horizontal, 20)
                            }
                            .scrollIndicators(.hidden)
                        }
                    }
                    facts
                }
                .padding(.bottom, max(Theme.safeBottom, 16) + 20)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea()

            // the clock and the back button stay readable: over a bright picture, then over the page passing under
            LinearGradient(colors: [.black.opacity(0.42), .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: max(Theme.safeTop, 20) + 44)
                .opacity(under ? 0 : 1)
                .allowsHitTesting(false)
            LinearGradient(stops: [.init(color: Dusk.deep, location: 0), .init(color: Dusk.deep.opacity(0.9), location: 0.65), .init(color: Dusk.deep.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: max(Theme.safeTop, 20) + 76)
                .opacity(under ? 1 : 0)
                .allowsHitTesting(false)

            Button { app.back() } label: {
                Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.fg)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(RoundGlass())
            .padding(.leading, Upright.margin)
            .padding(.top, max(Theme.safeTop, 20))
            #if !os(tvOS)
            // the trailer in the app, over the page (back or its button closes it)
            if model.trailerOn, let s = d?.trailer?.url, let embed = TrailerEmbed.url(s) {
                TrailerLayer(embed: embed, u: 0.5, margin: 16, close: { model.closeTrailer() }, ended: { model.trailerEnded() })
                    .transition(.opacity)
            }
            #endif
        }
        .frame(width: W, height: app.size.height)
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Button { Haptics.soft(0.6); model.act(.play) } label: {
                Label(model.playLabel, systemImage: "play.fill")
                    .font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    .waits(model.busy(.play), size: 20, color: Theme.focusFg)
                    .foregroundStyle(Theme.focusFg)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(Capsule().fill(.white))
            }
            if model.startOver { round("arrow.counterclockwise") { model.act(.over) } }
            // the trailer (play already is it for a show nobody started)
            if model.canTrailer && !model.trailerFirst { round("film") { model.playTrailer() } }
            round("list.bullet", waits: model.busy(.sources)) { model.act(.sources) }
            round(model.inLibrary ? "checkmark" : "plus", waits: model.busy(.library)) { Haptics.soft(0.5); model.act(.library) }
        }
        .buttonStyle(.plain)
    }

    private func round(_ icon: String, waits: Bool = false, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.fg)
                .contentTransition(.symbolEffect(.replace))
                .waits(waits, size: 20)
                .frame(width: 48, height: 48)
        }
        .buttonStyle(RoundGlass(look: .tinted(.white.opacity(0.12))))
    }

    private var seasons: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(model.seasons.enumerated()), id: \.element.id) { i, s in
                    let on = s.number == model.seasonNo
                    Button {
                        Haptics.select()
                        model.seasonIndex = i
                        Task { await model.loadSeason(s.number) }
                    } label: {
                        Text(s.name.map { $0.hasPrefix("Season ") && Int($0.dropFirst(7)) != nil } == false ? s.name! : L("Season %1", s.number)).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            .foregroundStyle(on ? Theme.focusFg : Theme.fg)
                            .padding(.horizontal, 16).frame(height: 36)
                            .background { Capsule().fill(on ? Theme.accent : .white.opacity(0.12)) }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
    }

    private var episodes: some View {
        let W = app.size.width
        let eps = model.season?.number == model.seasonNo ? model.season?.episodes ?? [] : []
        return LazyVStack(alignment: .leading, spacing: 14) {
            if eps.isEmpty {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(alignment: .top, spacing: 12) {
                        RoundedRectangle(cornerRadius: 10).fill(Theme.skeleton).frame(width: W * 0.36, height: W * 0.36 * 9 / 16)
                        VStack(alignment: .leading, spacing: 9) {
                            Capsule().fill(Theme.skeleton).frame(width: W * 0.34, height: 13)
                            Capsule().fill(Theme.skeleton).frame(height: 11)
                            Capsule().fill(Theme.skeleton).frame(width: W * 0.28, height: 11)
                        }
                        .padding(.top, 4)
                    }
                    .skeletonWait()
                }
            }
            ForEach(Array(eps.enumerated()), id: \.element.id) { i, e in
                HStack(alignment: .top, spacing: 12) {
                    ZStack(alignment: .bottom) {
                        Art(url: e.still, radius: 10, px: 400, placeholder: "", u: 0.5)
                            .frame(width: W * 0.36, height: W * 0.36 * 9 / 16)
                        if let p = e.progress, p > 0.01, p < 0.97 {
                            Capsule().fill(.white.opacity(0.28)).frame(height: 3)
                                .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(Theme.accent).frame(width: g.size.width * p) } }
                                .padding(6)
                        }
                    }
                    .frame(width: W * 0.36, height: W * 0.36 * 9 / 16)
                    .turnMark("card:" + e.id)
                    .overlay(alignment: .topTrailing) {
                        if e.watched == true {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(.white, .black.opacity(0.5)).padding(5)
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(e.episode ?? i + 1). " + (e.episodeTitle ?? e.title ?? "")).font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.fg).lineLimit(1)
                        if let r = e.runtime, r > 0 { Text("\(r)m").font(.system(size: 13)).foregroundStyle(Theme.fg3) }
                        if let o = e.overview, !o.isEmpty {
                            Text(o).font(.system(size: 13)).foregroundStyle(Theme.fg2).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                // not a button: one fires as long as the finger lifts on the row, however far it slid
                .contentShape(.rect)
                .modifier(RowPress())
                .onTap(nil) { Haptics.soft(0.6); model.playEpisode(i) }
                .accessibilityAddTraits(.isButton)
            }
        }
        .padding(.horizontal, 20)
    }

    /// the info page's own part, where the page ends
    @ViewBuilder private var facts: some View {
        let all = InfoView.facts(model)
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("Details")).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.fg)
                if let t = model.details?.tagline, !t.isEmpty {
                    Text(t).font(.system(size: 15).italic()).foregroundStyle(Theme.fg2).fixedSize(horizontal: false, vertical: true)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20, alignment: .topLeading), count: 2), alignment: .leading, spacing: 16) {
                    ForEach(Array(all.enumerated()), id: \.offset) { _, f in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(f.0).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.fg3).lineLimit(1)
                            Text(f.1).font(.system(size: 15)).foregroundStyle(Theme.fg).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private var castWait: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(0..<5, id: \.self) { _ in
                VStack(spacing: 9) {
                    Circle().fill(Theme.skeleton).frame(width: 72, height: 72)
                    Capsule().fill(Theme.skeleton).frame(width: 58, height: 10)
                }
                .frame(width: 84)
            }
        }
        .padding(.leading, 20)
        .frame(width: app.size.width, alignment: .leading)
        .clipped()
        .skeletonWait()
    }

    private func castRow(_ cast: [Details.Person]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Cast")).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.fg).padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(Array(cast.prefix(15).enumerated()), id: \.offset) { _, p in
                        VStack(spacing: 6) {
                            Art(url: p.photo, radius: 36, px: 200, placeholder: "", u: 0.5).frame(width: 72, height: 72)
                            Text(p.name ?? "").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.fg).lineLimit(1)
                            Text(p.role ?? "").font(.system(size: 12)).foregroundStyle(Theme.fg3).lineLimit(1)
                        }
                        .frame(width: 84)
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }
}
#endif

/// a whole row gives under the finger
struct RowPress: ViewModifier {
    @State private var box = PressRect()
    private var down: Bool { box.down }
    func body(content: Content) -> some View {
        content.pressBox(box).scaleEffect(down ? 0.98 : 1).opacity(down ? 0.8 : 1).animation(.easeOut(duration: 0.14), value: down)
    }
}
