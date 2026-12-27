#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// the frosted wallpaper the tv app puts behind library, search and settings: here the mac's own
/// desktop picture
/// what shows where there's no picture (qml WallGlass): a quiet purple dusk, never flat black
struct Dusk: View {
    /// where the covers' shading ends: the dusk's own purple, so a cover fades into the page, not into black
    static let top = Color(red: 0x1f / 255, green: 0x19 / 255, blue: 0x38 / 255)
    static let deep = Color(red: 0x12 / 255, green: 0x0f / 255, blue: 0x21 / 255)
    @Environment(AppModel.self) private var app
    var body: some View {
        // an upright phone: down to the purple (qml Theme.duskEnd), its pages have no picture behind the rows
        LinearGradient(colors: app.upright ? [Self.top, Self.deep]
                       : [Color(red: 0x1b / 255, green: 0x16 / 255, blue: 0x30 / 255), Color(red: 0x05 / 255, green: 0x05 / 255, blue: 0x08 / 255)],
                       startPoint: .top, endPoint: .bottom)
    }
}

struct Wallpaper: View {
    @State private var img: NSImage?

    var body: some View {
        ZStack {
            Dusk()
            if let img {
                Image(nsImage: img).resizable().scaledToFill()
                    .blur(radius: 70)
                    .saturation(1.3)
                    .overlay { Color.black.opacity(0.55) }
                    .transition(.opacity)
            }
        }
        .clipped()
        .task {
            #if os(macOS)
            guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return }
            #else
            // no wallpaper to borrow on ios
            guard let url = URL?.none else { return }
            #endif
            let got = await ImageStore.shared.load(url, px: 1280)
            withAnimation(.easeOut(duration: 0.3)) { img = got }
        }
    }
}

/// the videos on this mac, the watchlist and what was watched, in a grid (qml Library)
struct LibraryPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let u = app.u, W = app.size.width, H = app.size.height
        let m = app.library
        let margin = Theme.margin(u)
        let history = m.section == "history", files = m.section == "files"
        let cellW = (history ? 440 : 254) * u, cellH = (history ? 370 : 380) * u
        // the rail's room is on the left only
        let gridW = W - (margin - 20 * u) - (Theme.rightMargin(u) - 20 * u)
        let cols = max(1, Int(gridW / cellW))
        let active = !app.navFocused && app.detailStack.isEmpty
        ZStack(alignment: .topLeading) {
            Wallpaper()
            Text(L("Library")).font(Theme.display(52 * u, .bold)).foregroundStyle(Theme.fg)
                .offset(x: margin, y: Theme.top(174, u))
            GlassGroup(spacing: 24 * u) {
                HStack(spacing: 24 * u) {
                    ForEach(Array(GridModel.librarySections.enumerated()), id: \.offset) { i, s in
                        GlassButton(text: s == "history" ? L("History") : s == "files" ? L("On This Mac") : L("Watchlist"), primary: m.section == s,
                                    focused: active && m.head && m.headIndex == i, u: u)
                            .mouseMoves { phase in
                                if case .active = phase, Input.hoverLive { if app.navFocused { app.navFocused = false }; if !m.head { m.head = true }; if m.headIndex != i { m.headIndex = i } }
                            }
                            .onTap(.select) { m.pickSection(s) }
                    }
                }
            }
            .offset(x: margin, y: Theme.top(260, u))
            if history {
                Text(L("Recently watched")).font(Theme.text(23 * u)).foregroundStyle(Theme.fg3)
                    .frame(width: W - Theme.rightMargin(u), alignment: .trailing)
                    .offset(y: Theme.top(260, u) + 25 * u)
            }

            if m.items.isEmpty && m.loading && !m.known(m.section) {
                // loading with nothing to show yet: placeholder cards where the grid will be
                SkeletonGrid(style: history ? "landscape" : "poster", cols: cols, cellW: cellW, cellH: cellH,
                             height: H - Theme.top(380, u) - 40 * u, cardW: (history ? 400 : 214) * u, u: u)
                    .offset(x: margin - 20 * u, y: Theme.top(380, u))
                    .transition(.opacity)
            } else if m.items.isEmpty {
                VStack(spacing: 28 * u) {
                    Text(history ? L("Your watched movies and episodes will appear here")
                         : files ? (Platform.tv ? L("No videos from your network yet") : L("No videos from this Mac yet")) : L("Save something for later"))
                        .font(Theme.display(32 * u, .medium)).foregroundStyle(Theme.fg2)
                    if !history {
                        Text(files ? (Platform.tv ? L("Add a network share from a NAS or computer: Settings › Sources") : Platform.ios ? L("Copy them into the Files app › Noonix TV") : L("Add the folders your movies and shows are in: Settings › Sources")) : L("Open a title's options and choose Add to Library"))
                            .font(Theme.text(24 * u)).foregroundStyle(Theme.fg3)
                    }
                }
                .frame(width: W)
                .offset(y: Theme.top(380, u) + 100 * u)
            } else {
                PosterGrid(model: m, style: history ? "landscape" : "poster", cols: cols, cellW: cellW, cellH: cellH,
                           height: H - Theme.top(380, u) - 40 * u, active: active && !m.head)
                    .offset(x: margin - 20 * u, y: Theme.top(380, u))
                KeyHint(key: "MENU", label: L("Options"), u: u * 0.82, pointLabel: Platform.ios && !Platform.phone ? L("Hold an item for options") : "")
                    .frame(width: W - Theme.rightMargin(u), alignment: .trailing)
                    .offset(y: Theme.top(190, u))
                    .opacity(active && !m.head && !files ? 1 : 0)
            }
        }
        .frame(width: W, height: H, alignment: .topLeading)
        .clipped()
        .onChange(of: cols, initial: true) { m.columns = cols }
    }
}

extension GridModel {
    static let librarySections = ["files", "watchlist", "history"]

    /// the library page: on the videos on this mac when there are any, until a tab is picked
    func openLibrary() async {
        if !picked, section != "files", let d = try? await Core.shared.raw("library.status"),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], ((o["files"] as? NSNumber)?.intValue ?? 0) > 0 {
            section = "files"
            headIndex = 0
        }
        if !picked { headIndex = Self.librarySections.firstIndex(of: section) ?? 1 }
        await load()
        await prefetch()
    }

    func pickSection(_ s: String) {
        picked = true
        guard section != s else { return }
        section = s
        items = cache[s] ?? []
        index = 0
        Task { await load() }
    }

    /// library: the tabs over the grid; false = up into the top bar
    func libraryKey(_ k: Key, app: AppModel) -> Bool {
        if head {
            switch k {
            case .left: headIndex = max(0, headIndex - 1)
            case .right: headIndex = min(Self.librarySections.count - 1, headIndex + 1)
            case .ok: pickSection(Self.librarySections[headIndex])
            case .down: if !items.isEmpty { head = false }
            case .up, .back: return false
            default: break
            }
            return true
        }
        // files have no card options
        if k == .menu, section == "files" { return true }
        if key(k, app: app) { return true }
        if k == .back { return false }
        head = true
        return true
    }
}

/// a scrolling grid of cards with the focused cell kept in view
struct PosterGrid: View {
    @Environment(AppModel.self) private var app
    let model: GridModel
    let style: String
    let cols: Int
    let cellW: CGFloat
    let cellH: CGFloat
    let height: CGFloat
    let active: Bool
    var posterW: CGFloat?
    @State private var heldLine: Int?

    var body: some View {
        let u = app.u
        let line = model.index / max(1, cols)
        let lines = (model.items.count + cols - 1) / max(1, cols)
        // the focused line stays in view, a line's worth of room above it once it moved down
        let maxScroll = max(0, CGFloat(lines) * cellH - height + 40 * u)
        let keyed = min(maxScroll, max(0, CGFloat(heldLine ?? line) * cellH - cellH * 0.6))
        // the wheel's y moves the cells through ScrollShift; only the line it's on decides what's built
        let atLine = model.scroll.free ? model.scroll.bucket : Int(keyed / cellH)
        let first = max(0, atLine - 1) * cols
        let last = min(model.items.count, first + (Int(height / cellH) + 3) * cols)
        ScrollShift(scroll: model.scroll, base: keyed) {
        ZStack(alignment: .topLeading) {
            ForEach(first..<last, id: \.self) { i in
                let it = model.items[i]
                Card(media: it, style: style, focused: active && model.index == i, u: u, posterW: posterW,
                     removal: model.counts && model === app.library ? app.removal(it) : nil)
                    .turnMark("card:" + it.id)
                    .contentShape(.rect)
                    .mouseMoves { phase in
                        if case .active = phase, Input.hoverLive { if app.navFocused { app.navFocused = false }; if model.head { model.head = false }; if model.index != i { model.index = i }; if app.page == .search, app.search.zone != "grid" { app.search.zone = "grid" } }
                    }
                    .onTapGesture { if !PageScroll.caught { model.index = i; model.activate(i, app: app) } }
                    #if os(iOS)
                    .onLongPressGesture(minimumDuration: 0.45) {
                        let moved = app.navFocused || model.head || model.index != i || app.page == .search && app.search.zone != "grid"
                        app.navFocused = false; model.head = false; model.index = i
                        if app.page == .search { app.search.zone = "grid" }
                        app.menuOnHeld(moved: moved)
                    }
                    #endif
                    .zIndex(active && model.index == i ? 1 : 0)
                    .geometryGroup()
                    .offset(x: CGFloat(i % cols) * cellW + 20 * u, y: CGFloat(i / cols) * cellH + 20 * u)
            }
        }
        .frame(width: CGFloat(cols) * cellW, height: height, alignment: .topLeading)
        }
        .frame(width: CGFloat(cols) * cellW, height: height, alignment: .topLeading)
        .clipped()
        // the pointer moving the focus doesn't scroll the grid (the wheel does)
        .onChange(of: model.index) { old, _ in heldLine = Input.pointerHolds ? heldLine ?? old / max(1, cols) : nil }
        .onChange(of: PointerMode.shared.on) { _, on in if !on { heldLine = nil } }
        .onChange(of: keyed + maxScroll + cellH, initial: true) {
            model.scroll.bucketH = cellH
            model.scroll.start = keyed
            model.scroll.end = maxScroll
            model.scroll.rowsTop = cellH
            model.scroll.height = height
        }
    }
}

/// search (qml Search). a remote or a pad gets the tv terminal: results on the left, a right column
/// with the query, suggestions and the on-screen keyboard. a mouse, a keyboard or a finger get one
/// column: a real field (select, copy, paste), suggestion chips, then the results. results come in two
/// rows, shows then movies, each scrolling sideways
/// all | shows | movies for the one sideways row a small screen has: a white capsule slides to the pick
struct KindPill: View {
    let kind: String
    let u: CGFloat
    var native = false
    let pick: (String) -> Void
    @Namespace private var ns

    var body: some View {
        let opts = [("all", L("All")), ("show", L("Shows")), ("movie", L("Movies"))]
        let glass = native && Theme.liveGlass
        HStack(spacing: 0) {
            ForEach(opts, id: \.0) { id, label in
                let on = kind == id
                ZStack {
                    // sized for the bold pick: nothing shifts when it moves
                    Text(label).font(Theme.display(24 * u, .semibold)).hidden()
                    Text(label).font(Theme.display(24 * u, on ? .semibold : .medium))
                        .foregroundStyle(on ? Theme.focusFg : Theme.fg2)
                }
                .padding(.horizontal, 26 * u)
                .frame(maxHeight: .infinity)
                .background {
                    if on {
                        // a finger on ios 26: the pick is a lens of glass (lit white) that swells under it
                        Capsule().fill(.white.opacity(glass ? 0.82 : 1))
                            .nxGlass(glass ? .tinted(.white.opacity(0.5)) : .identity, in: .capsule, interactive: glass)
                            .matchedGeometryEffect(id: "pick", in: ns)
                    }
                }
                .contentShape(.capsule)
                .onTapGesture { withAnimation(.easeOut(duration: 0.24)) { pick(id) } }
            }
        }
        .padding(6 * u)
        .fixedSize(horizontal: true, vertical: false)
        .background {
            if glass {
                Capsule().fill(.clear).nxGlass(.regular, in: .capsule)
            } else {
                Capsule().fill(Color.white.opacity(0.1))
                    .overlay { Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1 * u) }
            }
        }
    }
}

struct SearchPage: View {
    @Environment(AppModel.self) private var app
    /// bumped to bring up the system keyboard (touch)
    @State private var imeOpen = 0

    var body: some View {
        let u = app.u, W = app.size.width, H = app.size.height
        let s = app.search
        let margin = Theme.margin(u)
        let columnW = Theme.keyboardW * u
        let columnX = W - Theme.rightMargin(u) - columnW
        let topY = Theme.top(150, u) + WindowState.shared.navDrop(u)
        let osk = s.osk
        // a finger: the phone's own keyboard types. the layout ends where it starts
        let ime = s.ime || app.keyboardTop < H
        let bottomY = (ime ? min(H, app.keyboardTop) : H) - 44 * u
        let gap = 40 * u
        let titleH = 31 * u * 1.3
        let sugs = s.suggestions
        let fullW = W - margin - Theme.rightMargin(u)   // the rail's room is on the left only
        let fieldY = topY - 8 * u, fieldH = 64 * u
        let chipsY = fieldY + fieldH + 18 * u, chipsH = 56 * u
        // the phone's keyboard up and too little room for covers under the chips: the covers win
        let chipsShown = s.chipsShown && !(ime && (bottomY - (chipsY + chipsH + 26 * u) - 26 * u) / 1.5 < 110 * u)
        let listTop = (chipsShown ? chipsY + chipsH : fieldY + fieldH) + 26 * u
        // the results' box: left of the column with the keyboard, under the field without it
        let areaTop = osk ? topY : listTop
        let areaRight = osk ? columnX - 56 * u : W
        // the rows fade out where they run on (into the keyboard column, or off the screen)
        let fadeEnd = (osk ? 150 : 190) * u
        let rowGap = MediaRowView.gap(u)
        // two rows share the height (a lone row gets the same size: nothing jumps between searches)
        // between the two rows: a title sits nearer its own posters than the row above (no lines under posters here)
        let sectionGap = (app.short ? 12 : 30) * u
        let rowPoster = min(214, ((bottomY - areaTop - sectionGap) / 2 - 38 * u - rowGap - 30 * u) / 1.5 / u)
        // a docked phone keyboard leaves less than two rows: one row of both, sideways, right above it
        let rowPosterW = (bottomY - listTop - 26 * u) / 1.5
        #if os(iOS)
        // a finger on a phone or tablet: one grid scrolling down under the field (the chips scroll with it),
        // a drag down takes the keyboard with it. no room is left empty, whatever the keyboard does
        let touchGrid = !s.osk && Theme.touch
        #else
        let touchGrid = false
        #endif
        let squeezed = touchGrid || !osk && rowPoster < 110
        // too little even for that: the field and the chips only, the results come back when the
        // keyboard goes (a chip tap sends it away)
        let tight = !touchGrid && squeezed && rowPosterW < 64 * u
        let posterW = max(64 * u, min(230 * u, rowPosterW))
        let active = !app.navFocused && app.detailStack.isEmpty
        let loading = !s.popularKnown && !s.typing
        let showRows = [(0, s.shows, s.typing ? L("Shows") : L("Popular Shows")), (1, s.movies, s.typing ? L("Movies") : L("Popular Movies"))]
            .filter { !$0.1.items.isEmpty || loading }
        let rowH = MediaRowView.height("poster", u: u, posterW: rowPoster * u)
        // the keyboard on the terminal's 2160 grid, at the bottom of the column
        let ku = u / 2
        let kbH = KeyboardView.height(width: columnW, u: ku)
        let sugY = fieldY + fieldH + 30 * u
        let sugH = bottomY - kbH - 22 * u - sugY
        let fits = max(1, min(sugs.count, Int((sugH - titleH - 12 * u + 8 * u) / (46 * u + 8 * u))))
        let chipH = min(62 * u, (sugH - titleH - 12 * u - CGFloat(fits - 1) * 8 * u) / CGFloat(fits))
        let fieldX = osk ? columnX : margin, fieldW = osk ? columnW : fullW
        let keyboardUp = app.keyboardTop < H
        #if os(macOS)
        let editable = !osk && !ime, native = false
        #elseif os(tvOS)
        let editable = false, native = false
        #else
        // the system's own field (select, paste) whenever there's no on-screen keyboard
        let editable = false, native = !osk
        #endif
        ZStack(alignment: .topLeading) {
            Wallpaper()
                // a tap on nothing: the phone's keyboard goes
                .contentShape(.rect)
                .onTapGesture { if keyboardUp { Platform.hideKeyboard() } }
            if !squeezed {
                // shows, then movies (the column with the keyboard cuts them off on the right)
                VStack(alignment: .leading, spacing: sectionGap) {
                    ForEach(showRows, id: \.0) { r, model, title in
                        MediaRowView(model: model, active: active && s.zone == "rows" && s.lastRow == r, u: u, width: areaRight,
                                     posterW: rowPoster * u, title: title, fadeEnd: fadeEnd,
                                     point: { i in if app.navFocused { app.navFocused = false }; if s.zone != "rows" { s.zone = "rows" }; if s.lastRow != r { s.lastRow = r }; if model.index != i { model.index = i } },
                                     activate: { i in
                                         guard model.items.indices.contains(i) else { return }
                                         model.index = i
                                         app.open(model.items[i])
                                     })
                            .frame(height: rowH, alignment: .top)
                    }
                }
                .frame(width: areaRight, height: bottomY - areaTop, alignment: .topLeading)
                #if os(iOS)
                // looking through the results: the phone's keyboard steps out of the way
                .simultaneousGesture(DragGesture(minimumDistance: 12 * u).onChanged { _ in if keyboardUp { Platform.hideKeyboard() } })
                #endif
                // cut off at the keyboard column; without it the cards keep their lift room
                .mask { Rectangle().padding(osk ? 0 : -300 * u) }
                .offset(y: areaTop)
                // new results on the way over the old ones
                if s.busy && !(s.shows.items.isEmpty && s.movies.items.isEmpty) {
                    Spinner(size: 30 * u, color: Theme.fg2)
                        .offset(x: areaRight - margin - 30 * u, y: areaTop + 2 * u)
                }
            } else if touchGrid {
                #if os(iOS)
                TouchResults(chips: chipsShown || !sugs.isEmpty || s.suggestionsLoading, u: u, margin: margin,
                             right: Theme.rightMargin(u), bottomRoom: keyboardUp ? H - app.keyboardTop : 0)
                    .frame(width: W, height: H - (fieldY + fieldH + 10 * u))
                    .offset(y: fieldY + fieldH + 10 * u)
                #endif
            } else if !tight {
                // one row sideways, to the screen's edges, starting in line with the field
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: gap) {
                            ForEach(Array(s.grid.items.enumerated()), id: \.offset) { i, it in
                                Card(media: it, style: "poster", focused: active && s.zone == "grid" && s.grid.index == i, u: u, posterW: posterW)
                                    .contentShape(.rect)
                                    .onTapGesture { if !PageScroll.caught { s.grid.index = i; Platform.hideKeyboard(); app.open(it) } }
                                    .id(i)
                            }
                        }
                        .padding(.leading, margin).padding(.trailing, Theme.rightMargin(u))
                        .padding(.vertical, 10 * u)
                        .id("start")
                    }
                    .onChange(of: [s.kind, s.query]) { proxy.scrollTo("start", anchor: .leading) }
                    .onChange(of: s.grid.index) { _, i in if !Input.pointerHolds { withAnimation(Theme.slide) { proxy.scrollTo(i, anchor: .center) } } }
                }
                .frame(width: W, height: posterW * 1.5 + 24 * u)
                .offset(y: listTop - 8 * u)
            }
            // the first results on their way
            if s.busy && s.shows.items.isEmpty && s.movies.items.isEmpty && !tight {
                Spinner(size: 72 * u, color: .white)
                    .frame(width: areaRight)
                    .offset(y: squeezed ? listTop + (bottomY - listTop) / 2 - 36 * u : areaTop + 240 * u)
            }
            // nothing found: say so where the results would be
            let none = s.shows.items.isEmpty && s.movies.items.isEmpty
            let offline = !Net.shared.online
            // offline titles on this mac still come up: the note only when nothing did
            if offline && none && !s.busy && !tight {
                // no network: that, not "no results" (the page picks up again once it's back)
                VStack(spacing: 22 * u) {
                    Image(systemName: "wifi.slash").font(.system(size: 64 * u, weight: .light)).foregroundStyle(Theme.fg3)
                    Text(L("You're offline")).font(Theme.display(34 * u, .semibold)).foregroundStyle(Theme.fg)
                    Text(L("Search needs the internet. It picks up again once you're back online."))
                        .font(Theme.text(25 * u)).foregroundStyle(Theme.fg2).multilineTextAlignment(.center)
                        .frame(maxWidth: areaRight - 2 * margin)
                }
                .frame(width: areaRight)
                .offset(y: areaTop + (squeezed ? 40 : 160) * u)
            } else if s.typing && !s.busy && (squeezed ? s.grid.items.isEmpty : none) && !tight {
                let q = s.query.trimmingCharacters(in: .whitespaces)
                VStack(spacing: 22 * u) {
                    Image(systemName: "magnifyingglass").font(.system(size: 64 * u, weight: .light)).foregroundStyle(Theme.fg3)
                    Text(none || s.kind == "all" ? L("No results for “%1”", q) : s.kind == "show" ? L("No shows for “%1”", q) : L("No movies for “%1”", q))
                        .font(Theme.display(34 * u, .semibold)).foregroundStyle(Theme.fg).lineLimit(1)
                        .frame(maxWidth: areaRight - 2 * margin)
                    Text(L("Check the spelling, or try the original title")).font(Theme.text(25 * u)).foregroundStyle(Theme.fg2)
                }
                .frame(width: areaRight)
                .offset(y: areaTop + (squeezed ? 40 : 160) * u)
            }

            // the query: the column's top with the keyboard, the full width without it; on a small
            // screen the all | shows | movies pill beside it
            HStack(spacing: 16 * u) {
                HStack(spacing: 16 * u) {
                    Image(systemName: "magnifyingglass").font(.system(size: 20 * u, weight: .semibold)).foregroundStyle(Theme.fg2)
                        .frame(width: 26 * u, height: 26 * u)
                    if editable {
                        #if os(macOS)
                        EditLine(text: s.query, placeholder: L("Movies and shows"), size: 26 * u, focus: s.fieldFocus,
                                 holds: active && s.zone == "field" && app.menu == nil,
                                 edited: { s.query = $0 },
                                 done: { s.focusRows(0) },
                                 focused: { on in if on { app.navFocused = false; s.zone = "field" } })
                        #endif
                    } else if native {
                        ImeField(text: s.query, open: imeOpen, search: true, shown: true, size: 26 * u, placeholder: L("Movies and shows"),
                                 edited: { s.query = $0 }, done: {
                                     Platform.hideKeyboard()
                                     s.focusRows(0)
                                 })
                    } else {
                        FieldLine(text: s.query, placeholder: L("Movies and shows"), active: active && s.zone == "keys", size: 26 * u, u: u)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 24 * u)
                .frame(maxWidth: .infinity)
                .frame(height: fieldH)
                .background {
                    let on = active && s.zone == "field" && editable || ime && keyboardUp
                    Capsule().fill(Color.white.opacity(on ? 0.14 : 0.1))
                        .overlay { Capsule().stroke(Color.white.opacity(on ? 0.3 : 0.14), lineWidth: 1 * u) }
                }
                .contentShape(.capsule)
                .onTapGesture {
                    app.navFocused = false
                    // a finger on the field: the system's keyboard types (never both)
                    if Theme.touch, !s.ime { s.ime = true; s.setOsk(false) }
                    if s.osk { s.zone = "keys" } else { s.focusField() }
                }
                if squeezed {
                    KindPill(kind: s.kind, u: u, native: touchGrid) { k in
                        s.kind = k
                        // the keyboard covers the results: picking means looking
                        Platform.hideKeyboard()
                    }
                }
            }
            .frame(width: fieldW, height: fieldH)
            .offset(x: fieldX, y: fieldY)

            if chipsShown && !touchGrid {
                // without the keyboard column: the suggestions as one row of chips under the field
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12 * u) {
                            // the suggestions on their way: chip shaped placeholders
                            if sugs.isEmpty && s.suggestionsLoading {
                                ForEach([190, 150, 230, 170, 140], id: \.self) { w in
                                    Capsule().fill(Theme.skeleton).frame(width: w * u, height: chipsH).skeletonWait()
                                }
                            }
                            ForEach(Array(sugs.enumerated()), id: \.offset) { i, t in
                                SearchChip(text: t, focused: !ime && active && s.zone == "chips" && s.chip == i, u: u, height: chipsH)
                                    .id(i)
                                    .mouseMoves { phase in
                                        if case .active = phase, Input.hoverLive { if app.navFocused { app.navFocused = false }; if s.zone != "chips" { s.zone = "chips" }; if s.chip != i { s.chip = i } }
                                    }
                                    .onTapGesture { s.query = t; Platform.hideKeyboard() }
                            }
                        }
                        .padding(.leading, margin).padding(.trailing, Theme.rightMargin(u))
                    }
                    // a lit chip grows past the row's height: its shadow and edges aren't cut
                    .scrollClipDisabled()
                    .onChange(of: s.chip) { _, i in if !Input.pointerHolds { withAnimation(Theme.slide) { proxy.scrollTo(i, anchor: .center) } } }
                }
                .frame(width: W, height: chipsH + 16 * u)
                .offset(y: chipsY - 8 * u)
            }
            if osk {
                if sugs.isEmpty && s.suggestionsLoading {
                    SearchSection(text: L("Suggestions"), u: u).offset(x: columnX, y: sugY)
                    // the suggestions on their way: their places, as tall as they'll be
                    let n = max(1, min(6, Int((sugH - titleH - 12 * u + 8 * u) / (54 * u + 8 * u))))
                    ForEach(0..<n, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 14 * u).fill(Theme.skeleton)
                            .frame(width: columnW, height: 54 * u)
                            .offset(x: columnX, y: sugY + titleH + 12 * u + CGFloat(i) * 62 * u)
                            .skeletonWait()
                    }
                }
                if !sugs.isEmpty {
                    SearchSection(text: L("Suggestions"), u: u).offset(x: columnX, y: sugY)
                    ForEach(Array(sugs.prefix(fits).enumerated()), id: \.offset) { i, t in
                        SuggestionChip(text: t, focused: active && s.zone == "suggestions" && s.suggestion == i, u: u)
                            .frame(width: columnW, height: chipH)
                            .offset(x: columnX, y: sugY + titleH + 12 * u + CGFloat(i) * (chipH + 8 * u))
                            .mouseMoves { phase in
                                if case .active = phase, Input.hoverLive { if app.navFocused { app.navFocused = false }; if s.zone != "suggestions" { s.zone = "suggestions" }; if s.suggestion != i { s.suggestion = i } }
                            }
                            .onTapGesture { s.query = t }
                    }
                }
                KeyboardView(model: s.kb, u: ku, width: columnW, active: active && s.zone == "keys")
                    .offset(x: columnX, y: bottomY - kbH)
                    .mouseMoves { phase in if case .active = phase, Input.hoverLive { if app.navFocused { app.navFocused = false }; if s.zone != "keys" { s.zone = "keys" } } }
            }
        }
        .frame(width: W, height: H, alignment: .topLeading)
        .clipped()
        .task(id: s.query) {
            try? await Task.sleep(for: .milliseconds(320))
            if !Task.isCancelled { await s.run() }
        }
        .onChange(of: squeezed, initial: true) { _, q in
            s.squeezed = q
            if q, s.zone == "rows" { s.zone = "grid" } else if !q, s.zone == "grid" { s.focusRows() }
        }
        .onAppear {
            s.upFromTop = { [weak app] in app?.navFocused = true }
            s.imeOpen = { imeOpen += 1 }
        }
        // the keyboard is picked by what came into search; the page stays alive under the others, so
        // the phone's keyboard goes with the page (or a title opened over it)
        .onChange(of: app.page == .search, initial: true) { _, here in
            if !here { Platform.hideKeyboard(); return }
            s.pickKeyboard()
            if !s.osk, s.zone == "keys" || s.zone == "suggestions" { s.zone = "field" }
            if s.osk, s.zone == "field" || s.zone == "chips" { s.zone = "keys" }
            // opened by touch: typing is what search is for. not when the page is only built again under
            // a title (back from the player): the keyboard came up over the details
            // after the page's fade: the keyboard's slide and the fade don't share frames. a finger waits
            // a little longer: passing through search on the way to another tab brings no keyboard up and
            // down (its show and hide were most of a quick switch's dropped frames)
            let settle = Theme.touch ? 0.45 : AppModel.pageFade
            if s.ime, app.detailStack.isEmpty, !app.playing { DispatchQueue.main.asyncAfter(deadline: .now() + settle) { if app.page == .search { imeOpen += 1 } } }
        }
        // back online: what didn't come while offline
        .onChange(of: Net.shared.online) { _, on in
            guard on else { return }
            Task { await s.popular(); if s.typing { await s.run() } }
        }
        // a remote or a pad taking over (the top bar has the keys, or no key came this way)
        .onChange(of: InputMode.remote) { _, r in if r, app.page == .search { s.remoteTookOver() } }
        .onChange(of: app.detailStack.isEmpty) { _, none in if !none { Platform.hideKeyboard() } }
        // the profile button, a card's options, a popup: the keyboard doesn't stay up behind them
        .background { CoverWatch() }
    }
}

#if os(iOS)
/// search under a finger: the chips, then every result in a grid that scrolls down (all | shows | movies
/// beside the field picks what's in it). dragging down pulls the keyboard down with the finger
private struct TouchResults: View {
    @Environment(AppModel.self) private var app
    let chips: Bool
    let u: CGFloat
    let margin: CGFloat
    let right: CGFloat
    let bottomRoom: CGFloat

    var body: some View {
        let s = app.search
        let sugs = s.suggestions
        let gap = 28 * u
        let width = app.size.width - margin - right
        // posters about 170 across on the grid (5-7 on a phone turned), never fewer than 3
        let cols = max(3, Int((width + gap) / (170 * u + gap)))
        let posterW = floor((width - CGFloat(cols - 1) * gap) / CGFloat(cols))
        ScrollViewReader { proxy in
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 22 * u) {
                if chips {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12 * u) {
                            if sugs.isEmpty && s.suggestionsLoading {
                                ForEach([190, 150, 230, 170, 140], id: \.self) { w in
                                    Capsule().fill(Theme.skeleton).frame(width: w * u, height: 56 * u).skeletonWait()
                                }
                            }
                            ForEach(Array(sugs.enumerated()), id: \.offset) { _, t in
                                SearchChip(text: t, focused: false, u: u, height: 56 * u)
                                    .onTapGesture { s.query = t; Platform.hideKeyboard() }
                            }
                        }
                        // glass beside glass samples right only inside one container
                        .modifier(GlassGroupMod(spacing: 4 * u))
                        .padding(.leading, margin).padding(.trailing, right)
                        .padding(.vertical, 4 * u)
                    }
                    .scrollClipDisabled()
                }
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(posterW), spacing: gap, alignment: .top), count: cols),
                          alignment: .leading, spacing: 30 * u) {
                    ForEach(Array(s.grid.items.enumerated()), id: \.offset) { i, it in
                        Card(media: it, style: "poster", focused: false, u: u, posterW: posterW)
                            .contentShape(.rect)
                            .onTapGesture { if !PageScroll.caught { s.grid.index = i; Platform.hideKeyboard(); app.open(it) } }
                    }
                }
                .padding(.leading, margin)
            }
            .padding(.top, 6 * u)
            // the last line clear of the keyboard and the home bar
            .padding(.bottom, bottomRoom + 40 * u)
            .id("top")
        }
        // another list starts at its top, not as far down as the one before it was
        .onChange(of: [s.kind, s.query]) { proxy.scrollTo("top", anchor: .top) }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        // under the field: a soft edge instead of a cut
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14 * u)
                Color.black
            }
        }
        }
    }
}
#endif

/// hides the phone's keyboard once something covers the page. its own view: what it reads (every sheet
/// the app has) would otherwise lay the whole search page out again on each of them
private struct CoverWatch: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        Color.clear.onChange(of: app.pageCovered) { _, on in if on { Platform.hideKeyboard() } }
    }
}

/// a suggestion under the field: a capsule key, white and lifted when focused (qml KeyCap fn)
private struct SearchChip: View {
    let text: String
    let focused: Bool
    let u: CGFloat
    let height: CGFloat

    @State private var over = false

    var body: some View {
        #if os(iOS)
        if Theme.touch {
            // a finger: a capsule of the system's glass that swells and glints under it (ios 26)
            Text(text).font(Theme.display(24 * u, .medium)).foregroundStyle(.white).lineLimit(1)
                .padding(.horizontal, 24 * u)
                .frame(height: height)
                .contentShape(.capsule)
                .nxGlass(.regular, in: .capsule, interactive: true)
                .padding(.vertical, 8 * u)
        } else { lit }
        #else
        lit
        #endif
    }

    private var lit: some View {
        let focused = Theme.lit(self.focused, over)
        return Text(text).font(Theme.display(24 * u, .medium)).foregroundStyle(focused ? Theme.focusFg : .white).lineLimit(1)
            .padding(.horizontal, 24 * u)
            .frame(height: height)
            .background {
                Capsule().fill(focused ? Color.white.opacity(0.97) : Color.white.opacity(0.10))
                    .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 10 * u, y: 7 * u)
            }
            .scaleEffect(focused ? 1.06 : 1)
            .animation(Theme.lift, value: focused)
            .padding(.vertical, 8 * u)
            .contentShape(.capsule)
            .hover { over = $0 }
    }
}

/// a small caps title in the search page (qml Search Section)
private struct SearchSection: View {
    let text: String
    let u: CGFloat

    var body: some View {
        Text(text).font(Theme.display(31 * u, .semibold)).foregroundStyle(Theme.fg2)
            .frame(height: 31 * u * 1.3)
    }
}

/// a suggestion: a dark key with the title, white and lifted when focused (qml KeyCap + Marquee)
private struct SuggestionChip: View {
    let text: String
    let focused: Bool
    let u: CGFloat

    @State private var over = false

    var body: some View {
        let focused = Theme.lit(self.focused, over)
        Text(text).font(Theme.display(25 * u, .medium)).foregroundStyle(focused ? Theme.focusFg : .white)
            .lineLimit(1)
            .padding(.horizontal, 22 * u)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 14 * u)
                    .fill(focused ? Color.white.opacity(0.97) : Color.white.opacity(0.10))
                    .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 10 * u, y: 7 * u)
            }
            .scaleEffect(focused ? 1.04 : 1)
            .animation(Theme.lift, value: focused)
            .contentShape(.rect)
            .hover { over = $0 }
    }
}
