import SwiftUI

/// the library's tabs, a grid each (qml Library)
@MainActor @Observable
final class LibraryModel {
    /// as the tabs stand beside each other. an upright phone starts with the watchlist
    static let sections = ["files", "watchlist", "history"]
    static let tall = ["watchlist", "history", "files"]

    private let grids = Dictionary(uniqueKeysWithValues: LibraryModel.sections.map { ($0, GridModel($0)) })
    private(set) var section = "watchlist"
    var headIndex = 1
    /// a library with videos opens on them, until a tab is picked
    @ObservationIgnored private var picked = false
    /// a finger pulls the pages sideways (y nil: they rest on the tab)
    let pager = PageScroll()

    /// the shown tab's
    var grid: GridModel { grids[section]! }
    func grid(_ s: String) -> GridModel { grids[s]! }
    var at: Int { Self.sections.firstIndex(of: section) ?? 1 }

    func clear() { grids.values.forEach { $0.clear() } }
    func load() async { await grid.load() }

    /// the shown tab, then the others: switching to one shows it at once
    func open() async {
        if !picked, section != "files", let d = try? await Core.shared.raw("library.status"),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], ((o["files"] as? NSNumber)?.intValue ?? 0) > 0 { show("files") }
        if !picked { headIndex = at }
        await load()
        for s in Self.sections where s != section && !grid(s).loaded { await grid(s).load() }
    }

    private func show(_ s: String) {
        let head = grid.head
        section = s
        grid.head = head || grid.items.isEmpty
    }

    /// slide: the pages go along (a finger's tap)
    func pick(_ s: String, slide: Bool = false) {
        picked = true
        guard section != s else { return }
        let w = pager.snap
        if slide, w > 0 {
            if pager.y == nil { pager.start = CGFloat(at) * w }
            show(s)
            headIndex = at
            pager.go(to: CGFloat(at) * w)
        } else {
            pager.halt()
            pager.y = nil
            show(s)
            grid.index = 0
        }
        Task { await load() }
    }

    /// the pages' width, and what a finger's throw means to the tabs
    func fit(_ w: CGFloat) {
        pager.halt()
        pager.y = nil
        pager.snap = w
        pager.byOne = true
        pager.start = CGFloat(at) * w
        pager.end = CGFloat(Self.sections.count - 1) * w
        pager.aimed = { [weak self] y in
            guard let self, let s = Self.sections[safe: Int((y / w).rounded())], s != self.section else { return }
            Haptics.select()
            self.picked = true
            self.show(s)
            self.headIndex = self.at
            Task { await self.load() }
        }
        pager.landed = { [weak self] _ in
            guard let self else { return }
            self.pager.start = CGFloat(self.at) * w
            self.pager.y = nil
        }
    }

    /// the tabs over the grid; false = up into the top bar
    func key(_ k: Key, app: AppModel) -> Bool {
        let m = grid
        // an empty tab's button is under the tabs like the grid would be
        let button = m.items.isEmpty && (m.loaded || m.failed) && !EmptyLibrary.action(m).isEmpty
        if m.head {
            switch k {
            case .left: headIndex = max(0, headIndex - 1)
            case .right: headIndex = min(Self.sections.count - 1, headIndex + 1)
            case .ok: pick(Self.sections[headIndex])
            case .down: if !m.items.isEmpty || button { m.head = false }
            case .up, .back: return false
            default: break
            }
            return true
        }
        if m.items.isEmpty {
            switch k {
            case .ok: if button { EmptyLibrary.act(m, app) }
            case .up, .back: m.head = true
            default: break
            }
            return true
        }
        // files have no card options
        if k == .menu, section == "files" { return true }
        if m.key(k, app: app) { return true }
        if k == .back { return false }
        m.head = true
        return true
    }

    /// (an iphone's tabs are narrow: "on iphone", "on ipad")
    static func name(_ s: String) -> String { s == "history" ? L("History") : s != "files" ? L("Watchlist") : Platform.ios && !Platform.tv ? L("On Mac") : L("On This Mac") }
}

/// the videos on this mac, the watchlist and what was watched, in a grid (qml Library)
struct LibraryPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let u = app.u, W = app.size.width, H = app.size.height
        let m = app.library, g = m.grid
        let margin = Theme.margin(u)
        let history = m.section == "history", files = m.section == "files"
        let active = !app.navFocused && app.detailStack.isEmpty
        let swipes = Platform.ios && !Platform.tv
        ZStack(alignment: .topLeading) {
            Wallpaper()
            if swipes {
                ForEach(Array(LibraryModel.sections.enumerated()), id: \.element) { i, s in
                    LibraryGrid(model: m.grid(s), active: active && s == m.section)
                        .modifier(PagePlace(library: m, index: i, width: W))
                }
            } else {
                LibraryGrid(model: g, active: active).id(m.section)
            }
            Text(L("Library")).font(Theme.display(52 * u, .bold)).foregroundStyle(Theme.fg)
                .offset(x: margin, y: Theme.top(174, u))
            GlassGroup(spacing: 24 * u) {
                HStack(spacing: 24 * u) {
                    ForEach(Array(LibraryModel.sections.enumerated()), id: \.offset) { i, s in
                        GlassButton(text: LibraryModel.name(s), picked: m.section == s, focused: active && g.head && m.headIndex == i, u: u)
                            .mouseMoves { phase in
                                if case .active = phase, Input.hoverLive { if app.navFocused { app.navFocused = false }; if !g.head { g.head = true }; if m.headIndex != i { m.headIndex = i } }
                            }
                            .onTap(.select) { m.pick(s, slide: swipes && Theme.touch) }
                    }
                }
            }
            .offset(x: margin, y: Theme.top(260, u))
            if history {
                Text(L("Recently watched")).font(Theme.text(23 * u)).foregroundStyle(Theme.fg3)
                    .frame(width: W - Theme.rightMargin(u), alignment: .trailing)
                    .offset(y: Theme.top(260, u) + 25 * u)
            }
            HStack(spacing: 36 * u) {
                if app.padHints { KeyHint(key: "PLAYPAUSE", label: L("Play"), u: u * 0.82) }
                KeyHint(key: "MENU", label: L("Options"), u: u * 0.82, pointLabel: Platform.ios && !Platform.phone ? L("Hold an item for options") : "")
            }
            .frame(width: W - Theme.rightMargin(u), alignment: .trailing)
            .offset(y: Theme.top(190, u))
            .opacity(active && !g.head && !files && !g.items.isEmpty ? 1 : 0)
        }
        .frame(width: W, height: H, alignment: .topLeading)
        .clipped()
        #if os(iOS)
        // a finger down here: a sideways drag pulls the tabs' pages (Touch)
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in if Touch.claimed !== m.pager { Touch.claimed = m.pager } }.onEnded { _ in
            // the pan's own end throws it: a moment later it's gliding, or it needs the nudge
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { if !m.pager.gliding, m.pager.y != nil { m.pager.settle() } }
        })
        .onChange(of: W, initial: true) { m.fit(W) }
        .onAppear { if Touch.testing { Touch.testRows[ObjectIdentifier(m.pager)] = (Theme.top(600, u), m.pager) } }
        .onDisappear { Touch.testRows[ObjectIdentifier(m.pager)] = nil }
        #endif
    }
}

/// a tab's page beside the others: off screen ones aren't drawn. reads the pull on its own
private struct PagePlace: ViewModifier {
    let library: LibraryModel
    let index: Int
    let width: CGFloat
    func body(content: Content) -> some View {
        let x = CGFloat(index) * width - (library.pager.y ?? CGFloat(library.at) * width)
        content.offset(x: x).opacity(abs(x) < width - 0.5 ? 1 : 0).allowsHitTesting(library.at == index)
    }
}

/// one tab: its grid, the covers' places while it loads, a word when there are none
private struct LibraryGrid: View {
    @Environment(AppModel.self) private var app
    let model: GridModel
    let active: Bool

    var body: some View {
        let u = app.u, W = app.size.width, H = app.size.height
        let margin = Theme.margin(u), top = Theme.top(380, u)
        let wide = model.section == "history", style = wide ? "landscape" : "poster"
        let cellW = (wide ? 440 : 254) * u, cellH = (wide ? 370 : 380) * u
        // the rail's room is on the left only
        let free: CGFloat = W - margin - Theme.rightMargin(u) + 40 * u
        let cols = max(1, Int(free / cellW))
        ZStack(alignment: .topLeading) {
            if !model.items.isEmpty {
                PosterGrid(model: model, style: style, cols: cols, cellW: cellW, cellH: cellH, height: H - top - 40 * u, active: active && !model.head)
                    .offset(x: margin - 20 * u, y: top)
            } else if model.loaded || model.failed {
                // the middle of what's free, a little up
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    EmptyLibrary(model: model, focused: active && !model.head)
                    Spacer(minLength: 0)
                    Spacer(minLength: 0).frame(maxHeight: 60 * u)
                }
                .frame(width: W - (Theme.margin(u) - Theme.rightMargin(u)), height: H - top)
                .offset(x: Theme.margin(u) - Theme.rightMargin(u), y: top)
            } else {
                SkeletonGrid(style: style, cols: cols, cellW: cellW, cellH: cellH, height: H - top - 40 * u, cardW: (wide ? 400 : 214) * u, u: u)
                    .offset(x: margin - 20 * u, y: top)
                    .transition(.opacity)
            }
        }
        .frame(width: W, height: H, alignment: .topLeading)
        .onChange(of: cols, initial: true) { model.columns = cols }
    }
}

/// a library tab with nothing in it (or that couldn't load): its words and its button
struct EmptyLibrary: View {
    @Environment(AppModel.self) private var app
    let model: GridModel
    var focused = false

    static func action(_ m: GridModel) -> String {
        m.failed ? L("Try again") : m.section != "files" ? "" : Platform.tv ? L("Open Settings") : L("Choose Folders")
    }
    static func act(_ m: GridModel, _ app: AppModel) {
        if m.failed { Task { await m.load() } } else { app.openSettings("sources") }
    }

    var body: some View {
        let failed = model.failed, history = model.section == "history", files = model.section == "files"
        Empty(symbol: failed ? "exclamationmark.triangle" : history ? "clock" : files ? "folder" : "books.vertical",
              title: failed ? L("Couldn't load Library") : history ? L("Nothing watched yet")
                  : files ? (Platform.tv ? L("No videos from your network yet") : L("No videos from this Mac yet")) : L("Your watchlist is empty"),
              detail: failed ? "" : history ? L("What you watch shows up here.")
                  : files ? (Platform.tv ? L("Add a network share from a NAS or computer: Settings › Sources")
                             : Platform.ios ? L("Add a folder, or copy videos into Files › Noonix TV") : L("Pick the folders your movies and shows are in."))
                  : L("Open a title's options and choose Add to Library to keep it here."),
              action: Self.action(model), focused: focused) { Self.act(model, app) }
    }
}
