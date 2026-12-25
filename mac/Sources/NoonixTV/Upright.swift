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

            // a row's name passing under the page's never reads through it
            LinearGradient(stops: [.init(color: Dusk.top, location: 0), .init(color: Dusk.top.opacity(0.93), location: 0.78), .init(color: Dusk.top.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: top + 52 + 8)
                .allowsHitTesting(false)
            header.padding(.top, top)
        }
        .overlay(alignment: .bottom) { bar.padding(.bottom, max(Theme.safeBottom - 6, 10)) }
    }

    /// a settings section is open: its name, and the way back to the list
    private var inside: Bool { app.page == .settings && app.settings.opened }

    private var title: String {
        switch app.page {
        case .search: L("Search")
        case .settings: inside ? SettingsModel.sections[safe: app.settings.section]?.name ?? L("Settings") : L("Settings")
        default: L(app.page.title)
        }
    }

    /// the page's name large on the left, settings and the face (who's watching) on the right
    private var header: some View {
        HStack(spacing: 12) {
            if inside {
                Button { app.back() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.fg)
                        .frame(width: 40, height: 40)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .nxGlass(.tinted(.black.opacity(0.2)), in: .circle, interactive: true)
            }
            Text(title).font(.system(size: inside ? 24 : 32, weight: .bold)).foregroundStyle(Theme.fg).lineLimit(1)
                .textShade(.clock(u: 0.6))
            Spacer()
            if app.page != .settings {
                Button { go(.settings) } label: {
                    Image(systemName: "gearshape").font(.system(size: 18, weight: .medium)).foregroundStyle(Theme.fg)
                        .frame(width: 40, height: 40)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .nxGlass(.tinted(.black.opacity(0.2)), in: .circle, interactive: true)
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
        .padding(.horizontal, 20)
        .padding(.trailing, Upright.strip)
        .frame(height: 52)
    }

    private var bar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 0) {
                ForEach(Self.tabs) { p in tab(p) }
            }
            .padding(4)
            .nxGlass(.tinted(.black.opacity(0.25)), in: .capsule, interactive: true)
            Button { go(.search) } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20, weight: app.page == .search ? .semibold : .medium))
                    .foregroundStyle(app.page == .search ? Theme.fg : Theme.fg2)
                    .frame(width: 56, height: 56)
                    .background { if app.page == .search { Circle().fill(.white.opacity(0.16)).padding(4) } }
            }
            .buttonStyle(.plain)
            .nxGlass(.tinted(.black.opacity(0.25)), in: .circle, interactive: true)
        }
        .padding(.horizontal, 16)
    }

    private func tab(_ p: Page) -> some View {
        let on = app.page == p
        let icon = switch p { case .home: "house"; case .movies: "film"; case .shows: "tv"; default: "books.vertical" }
        return Button { go(p) } label: {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 18, weight: on ? .semibold : .medium)).symbolVariant(on ? .fill : .none)
                Text(L(p.title)).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(on ? Theme.fg : Theme.fg2)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background { if on { Capsule().fill(.white.opacity(0.16)) } }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    private func go(_ p: Page) {
        if app.page == p { Haptics.soft(0.5); return }
        Haptics.select()
        withAnimation(RailState.spring) { app.choose(p) }
        app.navFocused = false
    }
}

/// home, movies, shows upright: the first title as a tall card, then the rows sideways
struct UprightRails: View {
    @Environment(AppModel.self) private var app
    let rails: Rails

    var body: some View {
        let W = app.size.width
        let shown = rails.shown
        let lead = shown.first?.items.first
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 26) {
                UprightHero(item: lead, row: shown.first, width: W - 2 * Upright.margin, height: min(app.size.height * 0.5, (W - 2 * Upright.margin) * 1.25))
                    .padding(.horizontal, Upright.margin)
                ForEach(shown) { row in
                    UprightRow(row: row, width: W)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .task { await rails.load() }
    }
}

/// the lead title: its backdrop, logo, one meta line, play (or open) and details
struct UprightHero: View {
    @Environment(AppModel.self) private var app
    let item: Item?
    let row: RowModel?
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let details = AppModel.key(item).flatMap { app.heroCache[$0] }
        let episode = item?.kind == "episode"
        ZStack(alignment: .bottomLeading) {
            Art(url: details?.item.backdrop ?? item?.backdrop ?? item?.still, radius: 0, px: 1100)
                .frame(width: width, height: height)
            LinearGradient(stops: [.init(color: .black.opacity(0), location: 0.35), .init(color: .black.opacity(0.85), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            if let item {
                VStack(alignment: .leading, spacing: 10) {
                    LogoBox(url: details?.item.logo, title: (episode ? item.showTitle : item.title) ?? "", titleSize: 30, leading: true, bottom: true)
                        .frame(width: width * 0.7, height: 84, alignment: .bottomLeading)
                        .turnMark("herologo")
                    if episode, let code = item.episodeCode {
                        Text(code + (item.episodeTitle.map { "  " + $0 } ?? ""))
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.fg).lineLimit(1)
                    }
                    MetaLine(item: item, details: details, u: 0.5, maxWidth: width - 40)
                    HStack(spacing: 10) {
                        Button { if let row { app.activate(row, item) } else { app.open(item) } } label: {
                            Label(row?.id == "upnext" ? L("Play") : L("Details"), systemImage: row?.id == "upnext" ? "play.fill" : "info.circle")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.focusFg)
                                .frame(maxWidth: .infinity).frame(height: 46)
                                .background(Capsule().fill(.white))
                        }
                        if row?.id == "upnext" {
                            Button { app.open(item) } label: {
                                Image(systemName: "info.circle").font(.system(size: 20, weight: .medium)).foregroundStyle(Theme.fg)
                                    .frame(width: 46, height: 46)
                            }
                            .nxGlass(.regular, in: .circle, interactive: true)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(18)
            }
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: 28, style: .continuous))
        .contentShape(.rect(cornerRadius: 28))
        .onTapGesture { if let item { app.open(item) } }
        .task(id: item?.id) { app.prefetch(item) }
    }
}

/// one row sideways: its name, then covers about 2.3 across
struct UprightRow: View {
    @Environment(AppModel.self) private var app
    let row: RowModel
    let width: CGFloat

    var body: some View {
        // held upright every row is covers: stills are for the wide screen
        let cw = (width - 2 * Upright.margin - 2 * 12) / 2.3
        VStack(alignment: .leading, spacing: 10) {
            Text(Lc(row.row.title)).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.fg)
                .padding(.horizontal, Upright.margin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    if !row.loaded {
                        ForEach(0..<4, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.08))
                                .frame(width: cw, height: cw * 1.5)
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
    let tap: () -> Void
    @State private var place = CGRect.zero
    @State private var down = false

    var body: some View {
        let title = item.kind == "episode" ? item.showTitle ?? item.title ?? "" : item.title ?? ""
            VStack(alignment: .leading, spacing: 5) {
                ZStack(alignment: .bottom) {
                    // as large as on its side: nothing decodes again as the phone turns
                    Art(url: item.poster, radius: 14, px: 700, placeholder: title, u: 0.5)
                        .frame(width: width, height: width * 1.5)
                    if let p = item.progress, p > 0.01, p < 0.97 {
                        Capsule().fill(.white.opacity(0.28)).frame(height: 4)
                            .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(.white).frame(width: g.size.width * p) } }
                            .padding(10)
                    }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("root")) } action: { place = $0 }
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
                if options { app.menu = CardMenu(item: item, row: row, at: place) }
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
    let tap: (Int) -> Void

    var body: some View {
        let cw = (width - 2 * Upright.margin - 2 * 10) / 3
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(cw), spacing: 10), count: 3), alignment: .leading, spacing: 16) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                UprightTile(item: it, width: cw, options: options) { tap(i) }
            }
        }
        .padding(.horizontal, Upright.margin)
    }
}

/// the library upright: its lists as a segmented control over the grid
struct UprightLibrary: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let m = app.library
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                Picker("", selection: Binding(get: { m.section }, set: { m.pickSection($0) })) {
                    ForEach(GridModel.librarySections, id: \.self) { s in
                        Text(s == "history" ? L("History") : s == "files" ? L("On This Mac") : L("Watchlist")).tag(s)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
                .padding(.horizontal, Upright.margin)
                if m.items.isEmpty && !m.loading {
                    Text(L("Nothing here yet")).font(.system(size: 15)).foregroundStyle(Theme.fg2)
                        .frame(maxWidth: .infinity).padding(.top, 60)
                }
                // files have no card options
                UprightGrid(items: m.items, width: app.size.width - Upright.strip, options: m.section != "files") { i in m.activate(i, app: app) }
            }
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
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
                // still coming: the tiles' places
                if s.busy && s.grid.items.isEmpty {
                    let cw = (app.size.width - Upright.strip - 2 * Upright.margin - 2 * 10) / 3
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(cw), spacing: 10), count: 3), alignment: .leading, spacing: 16) {
                        ForEach(0..<9, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 14).fill(Theme.skeleton).frame(width: cw, height: cw * 1.5).skeletonWait()
                        }
                    }
                    .padding(.horizontal, Upright.margin)
                    .allowsHitTesting(false)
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
    }
}

/// settings upright: the sections as a list, each one its own page (the header has the way back)
struct UprightSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let u = app.u, m = app.settings
        ZStack {
            Wallpaper().ignoresSafeArea()
            if m.opened { section(m, u).transition(.move(edge: .trailing).combined(with: .opacity)) }
            else { list(m, u).transition(.move(edge: .leading).combined(with: .opacity)) }
        }
        .task { await m.load(app: app) }
        .onDisappear { if app.page != .settings { m.reset() } }
    }

    private func list(_ m: SettingsModel, _ u: CGFloat) -> some View {
        ScrollView(.vertical) {
            VStack(spacing: 6 * u) {
                ForEach(Array(SettingsModel.sections.enumerated()), id: \.offset) { i, s in
                    SettingsRow(line: .init(label: s.name, value: "›"), focused: false, u: u)
                        .onTap(.select) {
                            m.section = i
                            m.showNow()
                            m.inPage = true
                            withAnimation(.smooth(duration: 0.3)) { m.opened = true }
                            if s.id == "search" { m.openSearch(app: app) }
                        }
                }
            }
            .padding(.horizontal, Upright.margin - 10)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
    }

    private func section(_ m: SettingsModel, _ u: CGFloat) -> some View {
        let lines = m.lines(app: app)
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: 6 * u) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                        Group {
                            if l.header {
                                SettingsHeader(text: l.label, height: (i == 0 ? 52 : 90) * u, u: u).padding(.horizontal, 30 * u)
                            } else if l.kind == "brand" {
                                BrandRow(version: l.value, focused: false, u: u)
                                    .onTap(l.act.isEmpty ? nil : .soft) { m.index = i; m.run(l, app: app) }
                            } else {
                                SettingsRow(line: l, focused: false, u: u, inert: l.act.isEmpty && !l.checkable, slid: { m.index = i; m.slide(l, $0, app: app) })
                                    .onTap(l.act.isEmpty ? nil : l.checkable ? .select : .soft) { m.index = i; m.run(l, app: app) }
                            }
                        }
                        .id(i)
                    }
                }
                .padding(.horizontal, Upright.margin - 10)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
            // something just added: into view
            .onChange(of: lines.count) {
                if !app.flow.focusAct.isEmpty, let i = lines.firstIndex(where: { $0.act == app.flow.focusAct }) {
                    m.index = i
                    app.flow.focusAct = ""
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(i, anchor: .center) }
                }
            }
        }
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
            Dusk.deep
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
                        LogoBox(url: d?.item.logo, title: (episode ? model.item.showTitle : model.item.title) ?? "", titleSize: 30, leading: true, bottom: true)
                            .frame(width: W * 0.72, height: 80, alignment: .bottomLeading)
                            .turnMark("logo")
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
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, -60)

                    if model.hasSeasons { seasons; episodes }
                    if let cast = d?.cast, !cast.isEmpty { castRow(cast) }
                    if !model.more.items.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L("More Like This")).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.fg).padding(.horizontal, 20)
                            ScrollView(.horizontal) {
                                LazyHStack(spacing: 12) {
                                    ForEach(model.more.items) { m in
                                        UprightTile(item: m, width: (W - 2 * Upright.margin - 2 * 12) / 2.3) { app.open(m) }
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
            .buttonStyle(.plain)
            .nxGlass(.tinted(.black.opacity(0.2)), in: .circle, interactive: true)
            .padding(.leading, 16)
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
                    .foregroundStyle(Theme.focusFg)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(Capsule().fill(.white))
            }
            if model.startOver { round("arrow.counterclockwise") { model.act(.over) } }
            // the trailer (play already is it for a show nobody started)
            if model.canTrailer && !model.trailerFirst { round("film") { model.playTrailer() } }
            round("list.bullet") { model.act(.sources) }
            round(model.inLibrary ? "checkmark" : "plus") { Haptics.soft(0.5); model.act(.library) }
        }
        .buttonStyle(.plain)
    }

    private func round(_ icon: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.fg)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 48, height: 48)
        }
        .buttonStyle(.plain)
        .nxGlass(.tinted(.white.opacity(0.12)), in: .circle, interactive: true)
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
                            .background { Capsule().fill(.white.opacity(on ? 1 : 0.12)) }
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
                    RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.06)).frame(height: 76)
                }
            }
            ForEach(Array(eps.enumerated()), id: \.element.id) { i, e in
                Button { Haptics.soft(0.6); model.playEpisode(i) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        ZStack(alignment: .bottom) {
                            Art(url: e.still, radius: 10, px: 400, placeholder: "", u: 0.5)
                                .frame(width: W * 0.36, height: W * 0.36 * 9 / 16)
                            if let p = e.progress, p > 0.01, p < 0.97 {
                                Capsule().fill(.white.opacity(0.28)).frame(height: 3)
                                    .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(.white).frame(width: g.size.width * p) } }
                                    .padding(6)
                            }
                        }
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
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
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
