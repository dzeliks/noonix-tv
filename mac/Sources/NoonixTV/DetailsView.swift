import SwiftUI

/// a details page (qml Details): its data and where the focus is
@MainActor @Observable
final class DetailsModel: Identifiable {
    enum Zone { case back, actions, seasons, episodes, more }

    let item: Item
    @ObservationIgnored weak var app: AppModel?
    var details: Details?
    /// they didn't come
    private(set) var failed = false
    var season: Season?
    var seasonNo = 1
    var inLibrary = false
    var libraryReady = false
    let scroll = PageScroll()
    /// DetailsView's measured heights (info, identity, plot spare, buttons' width, meta, page)
    @ObservationIgnored var measured: [CGFloat] = [0, 0, 0, 0, 0, 0]
    /// where each part of the page starts
    @ObservationIgnored var zoneTops: [(Zone, CGFloat)] = []
    /// a key after the wheel: what has the focus if it's still in view, else the first thing in view
    func leaveMouse() -> Bool {
        guard let y = scroll.y else { return false }
        let seen = zoneTops.filter { $0.1 + 120 >= y && $0.1 + 120 <= y + scroll.height }
        let keep = seen.contains { $0.0 == zone }
        if !keep, let to = seen.first?.0 { zone = to }
        withAnimation(Theme.slide) { scroll.y = nil }
        return !keep
    }
    var zone: Zone = .actions
    /// the focus starts on play (the way back is the round button top left: up from the buttons, or the back key)
    var action = 0
    var seasonIndex = 0
    var episodeIndex = 0
    let more = RowModel(Row(id: "more", title: L("More Like This"), style: "poster"))

    var isMovie: Bool { item.kind == "movie" }
    var tmdbId: Int { item.kind == "episode" ? item.show ?? 0 : item.tmdb ?? 0 }
    var kind: String { isMovie ? "movie" : "show" }

    init(item: Item, app: AppModel) {
        self.item = item
        self.app = app
        details = AppModel.key(item).flatMap { app.heroCache[$0] }
        reload()
    }

    func reload() {
        Task {
            failed = false
            let got = try? await Core.shared.call("tmdb.details", ["kind": kind, "id": tmdbId], as: Details.self)
            if got == nil { failed = true }
            if let d = got {
                Dev.mark("data")
                details = d
                if let a = waits { waits = nil; act(a) }
                more.items = d.more ?? []
                more.loaded = true
                if !isMovie {
                    let t = playTarget
                    await loadSeason(t.season ?? d.seasons?.first(where: { $0.number > 0 })?.number ?? 1)
                }
            }
            if waits != nil { waits = nil; app?.toast(L("Couldn't load this. Try again.")) }
            await askLibrary()
        }
    }

    /// in front again (the title over it closed, progress came in): what changed meanwhile (watched,
    /// progress, the library) without moving anything: the season shown and its episode stay, and the
    /// row under it isn't handed the same titles again
    func refresh() {
        guard details != nil, isMovie || season != nil else { reload(); return }
        Task {
            if let d = try? await Core.shared.call("tmdb.details", ["kind": kind, "id": tmdbId], as: Details.self) {
                details = d
                if let m = d.more, m != more.items { more.items = m }
                let n = seasonNo
                if !isMovie, let s = try? await Core.shared.call("tmdb.season", ["show": tmdbId, "season": n], as: Season.self), n == seasonNo {
                    season = s
                    episodeIndex = min(episodeIndex, max(0, s.episodes.count - 1))
                }
            }
            if let st = try? await Core.shared.call("library.state", ["kind": kind, "tmdb": tmdbId], as: [String: Bool].self) {
                inLibrary = st["inLibrary"] ?? false
                libraryReady = true
            }
        }
    }

    /// last: the episode to rest on, asked for by a step past the row's end (nil: where the show is, else the first)
    func loadSeason(_ n: Int, last: Bool? = nil) async {
        seasonNo = n
        guard let s = try? await Core.shared.call("tmdb.season", ["show": tmdbId, "season": n], as: Season.self), n == seasonNo else { return }
        Dev.mark("season")
        season = s
        if let last {
            episodeIndex = last ? max(0, s.episodes.count - 1) : 0
            return
        }
        let t = playTarget
        if let i = s.episodes.firstIndex(where: { $0.season == t.season && $0.episode == t.episode }) { episodeIndex = i } else { episodeIndex = 0 }
    }

    /// the season after the one shown, if the show has one
    var nextSeason: SeasonInfo? {
        guard let i = seasons.firstIndex(where: { $0.number == (season?.number ?? seasonNo) }) else { return nil }
        return seasons[safe: i + 1]
    }

    /// past the row's end: the next season from its first episode, before the start: the one before from its last
    @discardableResult func stepSeason(_ dir: Int, first: Bool = false) -> Bool {
        guard let i = seasons.firstIndex(where: { $0.number == seasonNo }), seasons.indices.contains(i + dir) else { return false }
        seasonIndex = i + dir
        Task { await loadSeason(seasons[i + dir].number, last: dir < 0 && !first) }
        return true
    }

    /// an episode row item plays itself, else the show's next one (or S1 E1)
    var playTarget: PlayTarget {
        let title = details?.item.title ?? item.showTitle ?? item.title ?? ""
        if isMovie { return PlayTarget(kind: "movie", tmdb: tmdbId, title: title) }
        let n = details?.next
        if item.kind == "episode", let s = item.season, let e = item.episode {
            // the episode we came for got watched meanwhile: go on from it
            let eps = season?.episodes ?? []
            if let i = eps.firstIndex(where: { $0.season == s && $0.episode == e && $0.watched == true }) {
                if let n, n.season > s || (n.season == s && n.episode > e) {
                    return PlayTarget(kind: "show", tmdb: tmdbId, season: n.season, episode: n.episode, title: title)
                }
                if let x = eps[safe: i + 1], let xe = x.episode {
                    return PlayTarget(kind: "show", tmdb: tmdbId, season: x.season ?? s, episode: xe, title: title, episodeTitle: x.episodeTitle)
                }
            }
            return PlayTarget(kind: "show", tmdb: tmdbId, season: s, episode: e, title: title, episodeTitle: item.episodeTitle)
        }
        return PlayTarget(kind: "show", tmdb: tmdbId, season: n?.season ?? 1, episode: n?.episode ?? 1, title: title)
    }

    /// the episode the story talks about: the one in focus in the row, else the one continue plays
    var episodeShown: Item? {
        let eps = season?.episodes ?? []
        if zone == .episodes || Platform.phone, let e = eps[safe: episodeIndex] { return e }
        guard item.kind == "episode" else { return nil }
        let t = playTarget
        return eps.first { $0.season == t.season && $0.episode == t.episode }
    }

    var startOver: Bool { isMovie && (details?.item.position ?? 0) > 60 }

    enum Action { case back, play, over, sources, library, info }
    var actions: [Action] { startOver ? [.play, .over, .sources, .library, .info] : [.play, .sources, .library, .info] }

    /// the more info page over this one (InfoView): where a key is on it
    /// facts: nothing lit, the details under the cast in view (down from the cast)
    enum InfoZone: String { case back, trailer, cast, facts }
    var infoOpen = false
    var infoZone = InfoZone.trailer
    var infoCast = 0
    /// apple tv has no browser: the trailer stays a picture there
    var canTrailer: Bool { details?.trailer != nil }
    func openInfo() {
        guard details != nil else { return }
        infoZone = canTrailer ? .trailer : (details?.cast ?? []).isEmpty ? .back : .cast
        infoCast = 0
        withAnimation(.easeOut(duration: 0.2)) { infoOpen = true }
    }
    func closeInfo() { withAnimation(.easeOut(duration: 0.2)) { infoOpen = false } }
    /// the trailer playing in the app (Trailer.swift), over the info page
    var trailerOn = false
    /// Play Trailer on a show nobody started: when it plays to its end, the first episode follows
    @ObservationIgnored private var thenFirst = false
    func playTrailer() {
        guard let s = details?.trailer?.url else { return }
        #if os(macOS)
        // yt-dlp installed: in the player like an episode (else, or when it finds nothing: the web player)
        let first = trailerFirst && !infoOpen, target = playTarget
        let t = PlayTarget(kind: isMovie ? "movie" : "show", tmdb: tmdbId, title: target.title)
        if let app, app.playTrailer(s, title: details?.trailer?.name ?? target.title, target: t,
                                    then: first ? { [weak app] in app?.play(target) } : nil,
                                    otherwise: { [weak self] in self?.embedTrailer(s) }) { return }
        #endif
        embedTrailer(s)
    }
    private func embedTrailer(_ s: String) {
        #if os(tvOS)
        // no web view on apple tv: a qr code, the phone plays it
        app?.site = SiteCardModel(url: s, title: details?.item.title ?? item.title ?? L("Trailer"))
        #else
        #if os(iOS)
        // youtube's own app where there is one (then nothing here hears it end), else the player here
        if let id = URLComponents(string: s)?.queryItems?.first(where: { $0.name == "v" })?.value,
           let yt = URL(string: "youtube://www.youtube.com/watch?v=" + id) {
            UIApplication.shared.open(yt) { [weak self] ok in
                MainActor.assumeIsolated { if !ok { self?.embedHere(s) } }
            }
            return
        }
        #endif
        embedHere(s)
        #endif
    }
    #if !os(tvOS)
    private func embedHere(_ s: String) {
        if TrailerEmbed.on, TrailerEmbed.url(s) != nil {
            thenFirst = trailerFirst && !infoOpen
            withAnimation(.easeOut(duration: 0.2)) { trailerOn = true }
            return
        }
        if let url = URL(string: s) { Platform.open(url) }
    }
    #endif
    /// back ends it, the rest goes to its player
    func trailerKey(_ k: Key) {
        if k == .back || k == .stop { closeTrailer(); return }
        #if !os(tvOS)
        TrailerEmbed.key(k)
        #endif
    }
    func closeTrailer() { thenFirst = false; withAnimation(.easeOut(duration: 0.2)) { trailerOn = false } }
    func trailerEnded() {
        let go = thenFirst
        closeTrailer()
        if go { app?.play(playTarget) }
    }
    func infoKey(_ k: Key) {
        // the trailer: back ends it, ok / left / right go to its player
        if trailerOn { trailerKey(k); return }
        let n = details?.cast?.count ?? 0
        switch infoZone {
        case .back:
            switch k {
            case .ok: closeInfo()
            case .down, .right: infoZone = canTrailer ? .trailer : n > 0 ? .cast : .facts
            default: break
            }
        case .trailer:
            switch k {
            case .ok: playTrailer()
            case .up, .left: infoZone = .back
            case .down: infoZone = n > 0 ? .cast : .facts
            default: break
            }
        case .cast:
            switch k {
            case .left: if infoCast > 0 { infoCast -= 1 } else { infoZone = .back }
            case .right: infoCast = min(n - 1, infoCast + 1)
            case .up: infoZone = canTrailer ? .trailer : .back
            case .down: infoZone = .facts
            default: break
            }
        case .facts:
            if k == .up { infoZone = n > 0 ? .cast : canTrailer ? .trailer : .back }
        }
    }

    /// a show nobody here started yet: the trailer leads (the episodes below still play)
    // not on apple tv: its trailer is a qr code, play stays play there
    var trailerFirst: Bool { !Platform.tv && !isMovie && item.kind != "episode" && details?.started == false && canTrailer }

    var playLabel: String {
        if trailerFirst { return L("Play Trailer") }
        guard details != nil else { return L("Play") }
        if isMovie { return startOver ? L("Resume") : L("Play") }
        let t = playTarget
        return (t.season == 1 && t.episode == 1 ? L("Play") : L("Continue")) + "  S\(t.season ?? 1) E\(t.episode ?? 1)"
    }

    var seasons: [SeasonInfo] { details?.seasons ?? [] }
    var hasSeasons: Bool { !isMovie && !seasons.isEmpty }
    /// the page's layout: a show's seasons and episodes hold their place (skeletons) while its details come
    var seasonsRoom: Bool { !isMovie && (details == nil || !seasons.isEmpty) }

    /// pressed before the title's details were in: done once they are
    private(set) var waits: Action?
    /// its button shows the wait instead of its label
    func busy(_ a: Action) -> Bool {
        waits == a || (a == .library && libraryBusy) || (a == .play && app?.finder.map { !$0.shown } == true)
    }

    func act(_ a: Action) {
        guard let app else { return }
        // which episode is next (and whether a trailer leads) comes with the details
        if details == nil, a == .info || !isMovie && item.kind != "episode" && (a == .play || a == .sources) { waits = waits == a ? nil : a; return }
        switch a {
        case .back: app.back()
        case .play: if trailerFirst { playTrailer() } else { app.play(playTarget) }
        case .over:
            var t = playTarget
            t.start = 0
            app.play(t)
        case .sources: app.openSources(playTarget)
        case .library: toggleLibrary()
        case .info: openInfo()
        }
    }

    var libraryBusy = false

    func toggleLibrary() {
        if libraryBusy { return }
        guard libraryReady else {
            // asked again, then what was pressed
            libraryBusy = true
            Task { await askLibrary(); libraryBusy = false; if libraryReady { toggleLibrary() } else { app?.toast(L("Couldn't update Library. Try again.")) } }
            return
        }
        let want = !inLibrary
        libraryBusy = true
        Task {
            let ok = (try? await Core.shared.raw("library.set", ["kind": kind, "tmdb": tmdbId, "on": want])) != nil
            libraryBusy = false
            if ok { inLibrary = want } else { app?.toast(L("Couldn't update Library. Try again.")) }
        }
    }

    private func askLibrary() async {
        let st = try? await Core.shared.call("library.state", ["kind": kind, "tmdb": tmdbId], as: [String: Bool].self)
        inLibrary = st?["inLibrary"] ?? false
        libraryReady = st != nil
    }

    func playEpisode(_ i: Int) {
        guard let eps = season?.episodes, eps.indices.contains(i), let e = eps[i].episode else { return }
        app?.play(PlayTarget(kind: "show", tmdb: tmdbId, season: eps[i].season ?? seasonNo, episode: e,
                             title: details?.item.title ?? "", episodeTitle: eps[i].episodeTitle))
    }

    func key(_ k: Key) {
        if infoOpen { infoKey(k); return }
        // the title's own Play Trailer: back ends it, ok / left / right go to its player
        if trailerOn { trailerKey(k); return }
        switch zone {
        case .back:
            switch k {
            case .ok: app?.back()
            case .down, .right: zone = .actions
            default: break
            }
        case .actions:
            switch k {
            case .up: zone = .back
            case .left: action = max(0, action - 1)
            case .right: action = min(actions.count - 1, action + 1)
            case .ok: act(actions[min(action, actions.count - 1)])
            case .down:
                if hasSeasons { focusSeasons(); zone = .seasons } else if !more.items.isEmpty { zone = .more }
            default: break
            }
        case .seasons:
            switch k {
            case .left: seasonIndex = max(0, seasonIndex - 1)
            case .right: seasonIndex = min(seasons.count - 1, seasonIndex + 1)
            case .ok: Task { await loadSeason(seasons[seasonIndex].number) }
            case .up: zone = .actions
            case .down: zone = .episodes
            default: break
            }
        case .episodes:
            let n = season?.episodes.count ?? 0
            switch k {
            case .left: if episodeIndex == 0 { stepSeason(-1) } else { episodeIndex -= 1 }
            case .right: if episodeIndex >= n - 1 { stepSeason(1) } else { episodeIndex += 1 }
            case .ok: playEpisode(episodeIndex)
            case .menu:
                if let e = season?.episodes[safe: episodeIndex], let ep = e.episode {
                    app?.openSources(PlayTarget(kind: "show", tmdb: tmdbId, season: e.season ?? seasonNo, episode: ep,
                                                title: details?.item.title ?? "", episodeTitle: e.episodeTitle))
                }
            case .up: focusSeasons(); zone = .seasons
            case .down: if !more.items.isEmpty { zone = .more }
            default: break
            }
        case .more:
            switch k {
            case .left: more.index = max(0, more.index - 1)
            case .right: more.index = min(max(0, more.items.count - 1), more.index + 1)
            case .ok: if let it = more.current { app?.open(it) }
            case .menu: if let it = more.current { app?.menu = CardMenu(item: it, row: nil, at: app?.focusedArt) }
            case .up: zone = hasSeasons ? .episodes : .actions
            default: break
            }
        }
    }

    func focusSeasons() {
        seasonIndex = seasons.firstIndex(where: { $0.number == seasonNo }) ?? 0
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

struct DetailsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.railRoom) private var railRoom
    let model: DetailsModel
    @State private var infoH: CGFloat
    @State private var identityH: CGFloat
    @State private var heldY: CGFloat?
    /// the episode line's whole width against the story's: a long name moves into the story
    @State private var epTitleW: CGFloat = 0
    @State private var storyW: CGFloat = 0
    private var epTitleFits: Bool { storyW == 0 || epTitleW <= storyW + 0.5 }
    @State private var plotSpare: CGFloat
    @State private var actionsW: CGFloat
    @State private var metaH: CGFloat
    /// the whole page's height: its end is what's really there (the row's title, the home bar)
    @State private var pageH: CGFloat

    /// the page under another title is taken down and made again on the way back: it starts from
    /// what it measured before, not from nothing (the first frames laid it out wrong, then it jumped)
    init(model: DetailsModel) {
        self.model = model
        let m = model.measured
        _infoH = State(initialValue: m[0]); _identityH = State(initialValue: m[1]); _plotSpare = State(initialValue: m[2])
        _actionsW = State(initialValue: m[3]); _metaH = State(initialValue: m[4]); _pageH = State(initialValue: m[5])
    }
    /// the season pill under the mouse: only that one is lit for it
    @State private var overSeason: Int?

    // a phone in landscape: the episode cards and their two lines still fit the first screen, the
    // logo gives up the room, the plot runs down beside the buttons (qml Details tight)
    private var tight: Bool { app.short }
    private var sp: CGFloat { (tight ? 22 : 34) * app.u }
    private var actionsH: CGFloat { (tight ? 66 : 90) * app.u }
    private var pillsH: CGFloat { (tight ? 46 : 60) * app.u }
    /// under the info: buttons, pills, the episode cards with their lines, the gaps
    private var underInfo: CGFloat { actionsH + pillsH + (400 * 9 / 16 + 92) * app.u + 4 * sp }
    private var edge: CGFloat { (tight ? 36 : 44) * app.u }
    private var headroom: CGFloat { (tight ? 36 : 60) * app.u }
    /// tight: the story's end sits beside the buttons when they leave it the room
    private var lend: CGFloat {
        let W = app.size.width
        return tight && Theme.plainMargin(app.u) + actionsW + 40 * app.u < W - Theme.rightMargin(app.u) - W * 0.36 ? actionsH + sp : 0
    }

    var body: some View {
        let u = app.u, W = app.size.width, H = app.size.height
        let margin = Theme.plainMargin(u)
        let sp = self.sp
        let shows = model.seasonsRoom
        let episodesH = 400 * u * 9 / 16 + 150 * u
        // a movie: a story taller than the logo side takes its extra from up here (qml Details topRoom)
        let top = !shows ? max(headroom, H * 0.2 - max(0, infoH - identityH)) : max(headroom, H - edge - (infoH + underInfo))
        let yActions = top + sp + infoH + sp
        let ySeasons = yActions + actionsH + sp
        let yEpisodes = ySeasons + pillsH + sp
        let yMore = shows ? yEpisodes + episodesH + sp : yActions + actionsH + sp
        let yFor = { (z: DetailsModel.Zone) -> CGFloat in
            switch z {
            // buttons, seasons and episodes keep the page as it opened: episodes the bottom row, the whole story above
            case .back, .actions, .seasons, .episodes: 0
            case .more: max(0, yMore - H * 0.3)
            }
        }
        // the pointer moving the focus doesn't scroll the page (the wheel does). the wheel's own y is read
        // only by ScrollShift and ScrollShade: a frame of scrolling doesn't lay this page out again
        let keyedY = heldY ?? yFor(model.zone)
        let d = model.details

        ZStack(alignment: .topLeading) {
            // the artwork and its shading
            ZStack(alignment: .bottom) {
                Backdrop(url: d?.item.backdrop ?? model.item.backdrop)
                LinearGradient(stops: [.init(color: .black.opacity(0.9), location: 0),
                                       .init(color: .black.opacity(0.6), location: 0.55),
                                       .init(color: .black.opacity(0.42), location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                LinearGradient(stops: [.init(color: Dusk.deep.opacity(0), location: 0),
                                       .init(color: Dusk.deep.opacity(0.9), location: 0.6),
                                       .init(color: Dusk.deep, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: H * 0.55)
            }
            .frame(width: W, height: H)

            ScrollShift(scroll: model.scroll, base: keyedY) {
            VStack(alignment: .leading, spacing: sp) {
                Color.clear.frame(width: 1, height: top)
                info(u: u, W: W, margin: margin, top: top)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { infoH = $0 }
                actions(u: u, margin: margin)
                if shows {
                    seasonPills(u: u, margin: margin)
                    episodes(u: u, W: W, height: episodesH)
                }
                if !model.more.items.isEmpty {
                    MediaRowView(model: model.more, active: app.sources == nil && model.zone == .more, u: u, width: W,
                                 point: { i in if model.zone != .more { model.zone = .more }; if model.more.index != i { model.more.index = i } },
                                 activate: { i in if let it = model.more.items[safe: i] { app.open(it) } })
                }
                Color.clear.frame(width: 1, height: 80 * u)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pageH = $0 }
            .geometryGroup()
            }

            // the way back, top left in line with play wherever the page is scrolled (keys reach it going up
            // from the buttons, like the player's). scrolled, the page slides under a shade like under a toolbar
            ScrollShade(scroll: model.scroll, base: keyedY, past: 20 * u) {
                // soft: lighter at the top and eased out over a longer way (no line where it ends)
                LinearGradient(stops: [.init(color: .black.opacity(0.62), location: 0), .init(color: .black.opacity(0.46), location: 0.25),
                                       .init(color: .black.opacity(0.26), location: 0.5), .init(color: .black.opacity(0.09), location: 0.75),
                                       .init(color: .black.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(width: W, height: 240 * u)
            }
            .allowsHitTesting(false)
            RoundButton(icon: "chevron.left", u: u, size: 72, lit: app.sources == nil && model.zone == .back && !Input.pointing) {
                _ = app.key(.back)
            }
                .offset(x: margin, y: WindowState.shared.belowLights(40 * u))
                .transition(.opacity)
            // the more info page over all of it (back closes it first: AppModel.back)
            if model.infoOpen {
                InfoView(model: model).transition(.opacity).environment(\.pressLayer, app.topLayer)
            }
            #if !os(tvOS)
            // Play Trailer from the title itself (the info page has its own)
            if model.trailerOn, !model.infoOpen, let s = d?.trailer?.url, let embed = TrailerEmbed.url(s) {
                TrailerLayer(embed: embed, u: u, margin: margin, close: { model.closeTrailer() }, ended: { model.trailerEnded() })
                    .transition(.opacity)
            }
            #endif
        }
        .onChange(of: model.zone) { old, _ in heldY = Input.pointerHolds ? heldY ?? yFor(old) : nil }
        .onChange(of: PointerMode.shared.on) { _, on in if !on { heldY = nil } }
        // back online: what didn't come while it was off
        .onChange(of: Net.shared.online) { _, on in if on, model.details == nil || (model.hasSeasons && model.season == nil) { model.reload() } }
        .onChange(of: [yFor(.more) + (heldY ?? yFor(model.zone)), pageH, model.more.items.isEmpty ? 0 : 1], initial: true) {
            model.scroll.start = heldY ?? yFor(model.zone)
            model.zoneTops = (shows ? [(DetailsModel.Zone.actions, yActions), (.seasons, ySeasons), (.episodes, yEpisodes)] : [(.actions, yActions)])
                + (model.more.items.isEmpty ? [] : [(.more, yMore)])
            model.scroll.height = H
            model.scroll.end = model.more.items.isEmpty ? yFor(shows ? .episodes : .actions)
                : max(0, max(yMore + MediaRowView.height("poster", u: u) + 80 * u, pageH) + Theme.safeBottom - H)
        }
        .onChange(of: [infoH, identityH, plotSpare, actionsW, metaH, pageH]) { _, m in model.measured = m }
        .frame(width: W, height: H, alignment: .topLeading)
        .clipped()
        .background { Dusk() }
    }

    // identity on the left, the story on the right (room for the whole plot)
    private func info(u: CGFloat, W: CGFloat, margin: CGFloat, top: CGFloat) -> some View {
        let d = model.details
        let ep = model.episodeShown
        let meta: Item? = d.map { dd in
            var it = dd.item
            if model.isMovie, let p = dd.item.position { it.position = p; it.duration = dd.item.duration }
            return it
        }
        let H = app.size.height
        let idSpacing = (tight ? 14 : 20) * u
        // tight: as tall as what's left over the episode row (never under 90)
        let logoH = !tight ? 226 * u : !model.seasonsRoom ? 170 * u
            : max(90 * u, min(200 * u, H - edge - headroom - underInfo - idSpacing - metaH))
        let logoPad = (tight ? 8 : 16) * u
        // the back button top left would sit on the logo: it steps right of the button
        let logoTop = top + infoH - (logoH + idSpacing + metaH)
        let backOver = logoTop < WindowState.shared.belowLights(40 * u) + 72 * u
        // with episodes: as many plot lines as fit above them (two at least); a line more would push the
        // episode row down for that story only
        let fixedH = (34 + 14 + 26 + 14 + 26 + 14) * u
        let room = H - edge - headroom - underInfo + lend - fixedH
        let plotLines = !tight && !model.seasonsRoom ? 7 : !model.seasonsRoom ? min(7, 4 + max(0, Int(((H * 0.2 - headroom) / (29 * u)).rounded(.down))))
            : max(2, min(7, Int(((room - 28 * u) / (33.4 * u)).rounded(.down))))
        // the identity column ends 40 before the story's (a narrow screen: the duo's outer one)
        let rightM = Theme.rightMargin(u)
        let idW: CGFloat = min(W * 0.44, W - margin - rightM - W * 0.36 - 40 * u)
        return HStack(alignment: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: idSpacing) {
                LogoBox(url: d?.item.logo, title: d?.item.title ?? model.item.showTitle ?? model.item.title ?? "",
                        loading: d == nil && !model.failed, titleSize: (tight ? 56 : 72) * u)
                    .frame(width: min((tight ? 460 : 600) * u, idW - (backOver ? (72 + 20) * u : 0)), height: logoH - logoPad)
                    .turnMark("logo")
                    .overlay(alignment: .bottomLeading) {
                        if d == nil, !model.failed { RoundedRectangle(cornerRadius: 26 * u).fill(Theme.skeleton).frame(width: 420 * u, height: min(120 * u, logoH - logoPad)).skeletonWait() }
                    }
                    // room under the logo: a tall one doesn't sit on the line below
                    .padding(.bottom, logoPad)
                    .padding(.leading, backOver ? (72 + 20) * u : 0)
                // up to the story
                MetaLine(item: meta, details: d, u: u, maxWidth: W * 0.64 - margin - rightM - 24 * u)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { metaH = $0 }
            }
            .frame(width: idW, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { identityH = $0 }
            .padding(.leading, margin)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 14 * u) {
                if let ep, let s = ep.season, let e = ep.episode {
                    let full = L("Season %1, Episode %2", s, e) + (ep.episodeTitle.map { "  ·  " + $0 } ?? "")
                    // a long episode name goes whole into the story's first line instead of being cut
                    Text(epTitleFits ? full : L("Season %1, Episode %2", s, e))
                        .font(Theme.display(26 * u, .semibold)).foregroundStyle(Theme.fg).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(alignment: .leading) {
                            Text(full).font(Theme.display(26 * u, .semibold)).fixedSize().hidden()
                                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { epTitleW = $0 }
                        }
                } else if let t = d?.tagline, !t.isEmpty {
                    Text(t).font(Theme.display(26 * u, .semibold)).foregroundStyle(Theme.fg)
                } else if !model.isMovie {
                    Text(" ").font(Theme.display(26 * u, .semibold))
                }
                PlotBox(text: (ep?.overview).flatMap { $0.isEmpty ? nil : $0 } ?? d?.item.overview ?? "", u: u,
                        head: ep != nil && !epTitleFits ? ep?.episodeTitle ?? "" : "", spare: $plotSpare, lines: plotLines)
                    .overlay(alignment: .topLeading) {
                        if d == nil, !model.failed {
                            WaitLines(widths: Array([1, 0.96, 0.98, 0.9, 0.6].prefix(plotLines)), width: W * 0.36, height: 22 * u, gap: 11.4 * u)
                        }
                    }
                let cast = (d?.cast ?? []).prefix(4).compactMap(\.name)
                if !cast.isEmpty {
                    Text(L("Starring %1", cast.joined(separator: ", "))).font(Theme.text(21 * u)).foregroundStyle(Theme.meta).lineLimit(1)
                }
                let facts = factsLine(d)
                if !facts.isEmpty {
                    Text(facts).font(Theme.text(21 * u, .medium)).foregroundStyle(Theme.meta).lineLimit(1)
                }
            }
            .frame(width: W * 0.36, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { storyW = $0 }
            .textShade(TextShade(u: u))
            .padding(.bottom, -lend)
            .padding(.trailing, rightM)
        }
        .frame(width: W)
    }

    private func factsLine(_ d: Details?) -> String {
        guard let d else { return "" }
        var f: [String] = []
        if let n = d.network { f.append(n) }
        if let s = d.seasons, !s.isEmpty { f.append(Ln("%n season(s)", s.count)) }
        if let a = d.nextAir?.airDate { f.append(L("New episode %1", Theme.day(a))) }
        else if let s = d.status, s != "Released", s != "Returning Series" { f.append(Lc(s)) }
        return f.joined(separator: "  ·  ")
    }

    private func actions(u: CGFloat, margin: CGFloat) -> some View {
        // short of room (an ipad held upright): info goes without its word first
        return ViewThatFits(in: .horizontal) {
            actionRow(u: u, infoWord: true)
            actionRow(u: u, infoWord: false)
        }
        .frame(maxWidth: app.size.width - margin - Theme.rightMargin(u), alignment: .leading)
        .frame(height: actionsH)
        .padding(.leading, margin)
    }

    private func actionRow(u: CGFloat, infoWord: Bool) -> some View {
        let acts = model.actions
        return GlassGroup(spacing: 26 * u) {
            HStack(spacing: 26 * u * (tight ? 0.85 : 1)) {
                ForEach(Array(acts.enumerated()), id: \.offset) { i, a in
                    // the sources sheet over the page has the focus (qml: nothing here is lit then)
                    let focused = app.sources == nil && model.zone == .actions && min(model.action, acts.count - 1) == i
                    // tight: smaller buttons rather than the story moving up; a finger: play is the white one
                    GlassButton(text: a == .info && !infoWord ? "" : label(a), icon: icon(a), primary: a == .play, focused: focused, u: u * (tight ? 0.85 : 1), loading: model.busy(a))
                        .mouseMoves { phase in
                            if case .active = phase, Input.hoverLive { if model.zone != .actions { model.zone = .actions }; if model.action != i { model.action = i } }
                        }
                        .onTap { model.zone = .actions; model.action = i; model.act(a) }
                }
            }
            .fixedSize()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { actionsW = $0 }
    }

    private func label(_ a: DetailsModel.Action) -> String {
        switch a {
        case .back: L("Back")
        case .play: model.playLabel
        case .over: L("Start Over")
        case .sources: L("Sources")
        case .library: L("Library")
        // a phone: the icon alone
        case .info: Platform.phone ? "" : L("Info")
        }
    }

    private func icon(_ a: DetailsModel.Action) -> String {
        switch a {
        case .back: "arrow.left"
        case .play: "play.fill"
        case .over: "gobackward.10"
        case .sources: "list.bullet"
        case .library: model.inLibrary ? "checkmark" : "plus"
        case .info: "info.circle"
        }
    }

    // seasons: text pills
    private func seasonPills(u: CGFloat, margin: CGFloat) -> some View {
        // a row that scrolls (qml ListView): a long show keeps its pills whole
        ScrollViewReader { proxy in
        ScrollView(.horizontal) {
        GlassGroup(spacing: 16 * u) {
        HStack(spacing: 16 * u * (tight ? 0.85 : 1)) {
            if app.padHints, model.seasons.count > 1 {
                HStack(spacing: 10 * u) { KeyHint(key: "RW", label: "", u: u * 0.82); KeyHint(key: "FF", label: "", u: u * 0.82) }.padding(.trailing, 6 * u)
            }
            // still coming: the pills' places
            if model.seasons.isEmpty {
                ForEach(0..<3, id: \.self) { _ in
                    Capsule().fill(Theme.skeleton).frame(width: 190 * u * (tight ? 0.85 : 1), height: (tight ? 44 : 56) * u).skeletonWait()
                }
            }
            ForEach(Array(model.seasons.enumerated()), id: \.offset) { i, s in
                let sel = s.number == model.seasonNo
                let foc = Theme.lit(app.sources == nil && model.zone == .seasons && model.seasonIndex == i, overSeason == i)
                Text(s.name.map { $0.hasPrefix("Season ") && Int($0.dropFirst(7)) != nil } == false ? s.name! : L("Season %1", s.number))
                    .font(Theme.display(25 * u * (tight ? 0.85 : 1), .semibold))
                    .lineLimit(1).fixedSize()
                    .foregroundStyle(foc || sel ? Theme.focusFg : Theme.fg2)
                    .padding(.horizontal, 22 * u * (tight ? 0.85 : 1))
                    .frame(height: (tight ? 44 : 56) * u)
                    #if os(tvOS)
                    .background { Capsule().fill(foc ? Color.white : sel ? Theme.accent : .clear) }
                    #else
                    // the system's own glass buttons (a finger's press swells them); focused by keys: the white pill
                    .background { Capsule().fill(foc ? Color.white : Theme.accent).opacity(foc || sel ? 1 : 0) }
                    .nxGlass(sel ? .identity : .regular, in: Capsule(), interactive: true)
                    #endif
                    .contentShape(.capsule)
                    .mouseMoves { phase in
                        if case .active = phase, Input.hoverLive { if model.zone != .seasons { model.zone = .seasons }; if model.seasonIndex != i { model.seasonIndex = i } }
                    }
                    .hover { inside in overSeason = inside ? i : overSeason == i ? nil : overSeason }
                    .onTapGesture { model.seasonIndex = i; Task { await model.loadSeason(s.number) } }
                    .id(i)
            }
        }
        }
        // room round the pills inside the scroll view: a held pill's swell isn't cut, and a finger a little
        // above or below one still lands in the row (taken back outside, the page keeps its layout)
        .padding(.vertical, 14 * u)
        .frame(height: pillsH + 28 * u)
        }
        .contentMargins(.leading, margin, for: .scrollContent)
        .contentMargins(.trailing, Theme.rightMargin(u), for: .scrollContent)
        .scrollClipDisabled()
        .scrollIndicators(.never)
        .padding(.vertical, -14 * u)
        .onChange(of: model.seasonIndex) { _, i in if !Input.pointerHolds { withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo(i) } } }
        }
        .animation(.easeOut(duration: 0.14), value: model.seasonIndex)
    }

    private func episodes(u: CGFloat, W: CGFloat, height: CGFloat) -> some View {
        let eps = model.season?.episodes ?? []
        // a phone: the leftmost episode is always the lit one (its story above), the row rests on it
        let phone = Platform.phone
        return ZStack(alignment: .topLeading) { CardStrip(items: eps, style: "episode", index: model.episodeIndex, focused: app.sources == nil && model.zone == .episodes, u: u, width: W,
                         restSlot: phone ? 0 : 1, spacing: 44 * u,
                         labels: { e in
                             let n = e.episode ?? 0
                             let sub = [e.runtime.map { Theme.runtime($0) }, Theme.airDate(e.airDate)].compactMap { $0 }.filter { !$0.isEmpty }
                             return ("\(n).  " + (e.episodeTitle ?? L("Episode %1", n)), sub.joined(separator: "  ·  "))
                         },
                         badge: { $0.watched == true },
                         pastEnd: { model.stepSeason($0) },
                         tail: model.nextSeason.map { _ in L("Next Season") },
                         tailTap: { model.stepSeason(1) },
                         snaps: phone,
                         point: { i in if model.zone != .episodes { model.zone = .episodes }; if model.episodeIndex != i { model.episodeIndex = i } },
                         activate: { i in model.playEpisode(i) })
            // another season: the whole row crossfades in at its start, no card slides across from the old one
            .id(model.season?.number ?? -1)
            .transition(.opacity)
            // the first season still coming: its cards' places
            if eps.isEmpty && model.season == nil {
                HStack(alignment: .top, spacing: 44 * u) {
                    ForEach(0..<max(1, Int((W / (444 * u)).rounded(.up))), id: \.self) { _ in SkeletonCard(style: "wide", cardW: 400 * u, u: u) }
                }
                .padding(.leading, railRoom ? Theme.margin(u) : Theme.plainMargin(u))
                .frame(width: W, alignment: .leading)
                .clipped()
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: model.season?.number)
        .frame(height: height, alignment: .top)
    }
}

/// a plot in a box of at most seven lines, sitting on the line below it and growing up. a longer
/// plot scrolls slowly inside it and comes back
struct PlotBox: View {
    let text: String
    let u: CGFloat
    /// a long episode name, whole, as the first line (it didn't fit the line above)
    var head = ""
    /// the room left under seven lines (the scrim keeps its size with it)
    @Binding var spare: CGFloat
    /// at most this many lines before it scrolls (fewer on a phone)
    var lines = 7
    @State private var tall: CGFloat = 0
    @State private var seven: CGFloat = 0
    /// where it rests between rolls
    @State private var y: CGFloat = 0
    /// a roll on its way: from, to, since, how long. the frames work out y themselves, so the text and
    /// its shade always sit at the same place (an animated offset left the shade behind: a flicker)
    @State private var roll: (from: CGFloat, to: CGFloat, at: Date, d: Double)?
    /// a finger or the wheel on it: it stays where it was put
    @State private var hand = PageScroll()

    private func edges(_ e: CGFloat, from lo: CGFloat) -> LinearGradient {
        let out: Color = e > 0 ? .clear : .black
        return LinearGradient(stops: [.init(color: out, location: 0), .init(color: out, location: lo), .init(color: .black, location: e),
                                      .init(color: .black, location: 1 - e), .init(color: out, location: 1 - lo), .init(color: out, location: 1)],
                              startPoint: .top, endPoint: .bottom)
    }

    private func line(_ t: String, head: String = "") -> some View {
        (head.isEmpty ? Text(t) : Text(head).fontWeight(.semibold) + Text(t.isEmpty ? "" : "\n" + t))
            .font(Theme.text(24 * u, Theme.story)).lineSpacing(24 * u * 0.19).fixedSize(horizontal: false, vertical: true)
    }

    /// one roll to v over d seconds; false: cancelled or a hand took over
    private func go(to v: CGFloat, _ d: Double) async -> Bool {
        guard hand.y == nil else { return false }
        roll = (y, v, Date(), d)
        guard (try? await Task.sleep(for: .seconds(d))) != nil, hand.y == nil else { return false }
        y = v
        roll = nil
        return true
    }

    /// y and the soft edges (0 at rest, 1 moving) at this moment
    private func at(_ now: Date) -> (CGFloat, Double) {
        if let h = hand.y { return (-h, h > 0.5 ? 1 : 0) }
        guard let r = roll else { return (y, 0) }
        let t = min(1, max(0, now.timeIntervalSince(r.at) / r.d))
        let e = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
        let soft = min(1, now.timeIntervalSince(r.at) / 0.22, (r.d - now.timeIntervalSince(r.at)) / 0.22 + 1)
        return (r.from + (r.to - r.from) * e, max(0, soft))
    }

    var body: some View {
        let pad = 14 * u
        let full = seven + 2 * pad, need = tall + 2 * pad
        let h = min(need, full)
        let over = max(0, need - h)
        TimelineView(.animation(paused: roll == nil)) { tl in
            let (y, soft) = at(tl.date)
            line(text, head: head)
                .foregroundStyle(Theme.fg)
                // its shade is drawn outside the clip, below
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                .padding(.vertical, pad)
                .offset(y: y)
                .frame(height: h, alignment: .top)
                .clipped()
                .mask {
                    // at rest a clean cut on the line edge (no sliver of the next line), soft edges while it moves
                    let e = over > 1 ? min(0.5, pad / max(1, h)) : 0
                    ZStack {
                        edges(e, from: e * 0.999).opacity(1 - soft)
                        edges(e, from: 0).opacity(soft)
                    }
                }
                // the shade of the lines in view, not cut by the clip
                .background(alignment: .top) {
                    line(text, head: head)
                        .shadeOnly(TextShade(u: u, window: -(pad + y)...(h - pad - y), fade: over > 1 ? pad : 0))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, pad)
                        .offset(y: y)
                        .allowsHitTesting(false)
                }
        }
        .background(alignment: .topLeading) {
            line(Array(repeating: "x", count: lines).joined(separator: "\n")).hidden()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { seven = $0 }
        }
        .padding(.vertical, -pad)
        .contentShape(.rect)
        // the wheel over it or a finger on it scrolls the story itself (not the page)
        .hover { inside in
            if inside, over > 1 { Input.plot = hand } else if Input.plot === hand { Input.plot = nil }
        }
        .onDisappear { if Input.plot === hand { Input.plot = nil } }
        #if os(iOS)
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in
            if over > 1, Touch.claimedV !== hand { Touch.claimedV = hand }
        }.onEnded { _ in
            // a tap only: the next drag elsewhere moves the page again
            DispatchQueue.main.async { if Touch.claimedV === hand { Touch.claimedV = nil } }
        })
        #endif
        .onChange(of: full - h, initial: true) { _, v in spare = max(0, v) }
        .onChange(of: over, initial: true) { _, o in hand.end = o; hand.start = 0 }
        .onChange(of: hand.y) { _, v in if v != nil { roll = nil } }
        .task(id: "\(text)|\(Int(over))") {
            y = 0
            roll = nil
            hand.y = nil
            guard over > 1 else { return }
            let down = Double(over / u) * 0.055
            // twice, then the screen rests (qml Details plot)
            for _ in 0..<2 {
                guard (try? await Task.sleep(for: .seconds(4.5))) != nil else { return }
                guard await go(to: -over, down) else { return }
                guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
                guard await go(to: 0, 0.8) else { return }
            }
        }
    }
}

/// a tvos button (qml GlassButton): liquid glass at rest, white and lifted when focused
struct GlassButton: View {
    let text: String
    var icon: String?
    var primary = false
    /// one of a few that's on: flat in the accent, never glass
    var picked = false
    let focused: Bool
    let u: CGFloat
    var height: CGFloat?
    /// a flat fill at rest instead of the glass (qml glass: false, setup's buttons)
    var flat = false
    /// a set width (the prompts' button pairs) instead of hugging the label
    var width: CGFloat?
    /// what it does is under way: a spinner where its label is
    var loading = false

    /// a finger down on it (reset when a scroll takes the touch)
    @State private var box = PressRect()
    private var down: Bool { box.down }

    @State private var over = false
    /// a finger: the main one is always white, the rest light while pressed; the mouse: the one under it,
    /// even one the keys can't reach (the player's sync buttons); keys: the focused one (qml lit)
    private var lit: Bool { Theme.touch ? primary || down : Theme.mouse ? over : focused }

    var body: some View {
        let h = height ?? 76 * u
        let lit = lit, lift = lit && !Theme.touch
        HStack(spacing: 14 * u) {
            if icon == "tv.subtitles" {
                SubtitlesGlyph().stroke(style: StrokeStyle(lineWidth: 2.2 * 34 * u / 24, lineCap: .round, lineJoin: .round))
                    .frame(width: 34 * u, height: 34 * u)
            } else if let icon {
                Image(systemName: icon)
                    .font(.system(size: 26 * u, weight: .semibold))
                    .frame(width: 34 * u, height: 34 * u)
                    .contentTransition(.symbolEffect(.replace))
            }
            if !text.isEmpty {
                Text(text).font(Theme.display(27 * u, .semibold)).lineLimit(1).fixedSize()
            }
        }
        .waits(loading, size: 32 * u, color: lit || picked ? Theme.focusFg : Theme.fg)
        .foregroundStyle(lit || picked ? Theme.focusFg : Theme.fg)
        // qml: the label + 64, + 44 more with an icon (icon 34 + gap 14 leaves 30 a side)
        .padding(.horizontal, text.isEmpty ? 0 : icon == nil ? 32 * u : 30 * u)
        .frame(minWidth: h, minHeight: h, maxHeight: h)
        .frame(width: width)
        // the glass stays: the white fades in over it (swapping the glass out pops)
        .background {
            ZStack {
                if flat || picked { Capsule().fill(picked ? Theme.accent : Color.white.opacity(primary ? 0.24 : 0.14)) }
                Capsule().fill(Color.white).opacity(lit ? 1 : 0)
            }
        }
        .overlay { if !Theme.liveGlass { GlassRim(shape: Capsule(), u: u, glint: false).opacity(lit || picked ? 0 : 1) } }
        .animation(Theme.hoverEase, value: lit)
        // the lift inside the glass: the white grows over it and covers it whole. a finger: it swells a
        // little and lights, and springs back as it lifts (the system's glass buttons)
        .scaleEffect(lift ? 1.08 : down ? 1.06 : 1)
        // the mouse: the growth eases with the white (a spring after a fade read as two steps); keys keep the spring
        .animation(Theme.mouse ? Theme.hoverEase : Theme.lift, value: lift)
        .animation(down ? Theme.press : Theme.release, value: down)
        .nxGlass(flat || picked ? .identity : .tinted(.white.opacity(primary ? 0.2 : 0.12)), in: .capsule, interactive: Theme.touch && !flat && !picked)
        .contentShape(.capsule)
        .hover { over = $0 }
        .shadow(color: .black.opacity(lit ? 0.5 : 0), radius: 18 * u, y: 14 * u)
        .animation(Theme.hoverEase, value: lit)
        #if !os(macOS)
        .pressBox(box)
        #endif
    }
}

/// a button's label gives its place to a spinner while what it does is under way (from 0.12 s on: a quick
/// answer never flashes it). the button keeps its size
private struct Waits: ViewModifier {
    let on: Bool
    let size: CGFloat
    let color: Color
    @State private var spins = false
    func body(content: Content) -> some View {
        content
            .opacity(spins ? 0 : 1)
            .overlay { if spins { Spinner(size: size, color: color).transition(.opacity) } }
            .task(id: on) {
                if on { guard (try? await Task.sleep(for: .milliseconds(120))) != nil else { return } }
                withAnimation(.easeOut(duration: 0.14)) { spins = on }
            }
    }
}

extension View {
    func waits(_ on: Bool, size: CGFloat, color: Color = .white) -> some View { modifier(Waits(on: on, size: size, color: color)) }
}

/// the tv's subtitles symbol (qml Symbol "subtitles"): a box with two lines of captions; sf has
/// none without a speech bubble
struct SubtitlesGlyph: Shape {
    func path(in r: CGRect) -> Path {
        let k = min(r.width, r.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * k, y: r.minY + y * k) }
        var path = Path()
        path.addLines([p(3.5, 5.5), p(20.5, 5.5), p(20.5, 18.5), p(3.5, 18.5)])
        path.closeSubpath()
        for (a, b) in [((6.5, 14.5), (11, 14.5)), ((13, 14.5), (17.5, 14.5)), ((6.5, 11), (9, 11)), ((11, 11), (17.5, 11))] {
            path.move(to: p(a.0, a.1)); path.addLine(to: p(b.0, b.1))
        }
        return path
    }
}

/// a round glass back arrow (pointer only): white under the pointer, like a focused button
/// a round glass button for the pointer (qml RoundButton): a row's page arrows
struct RoundButton: View {
    var icon = "chevron.left"
    let u: CGFloat
    /// across, on the 1920 grid
    var size: CGFloat = 64
    /// white without the mouse too (the player's back, armed by a key)
    var lit = false
    /// a finger down on it / lifted (the timing arrows run on while held)
    var held: ((Bool) -> Void)? = nil
    let action: () -> Void
    @State private var hover = false
    @State private var box = PressRect()
    /// the mouse button held on it (a finger comes through FingerDown)
    @State private var pressed = false

    var body: some View {
        // under the mouse while it's the one in use (a key leaves it unlit, qml Theme.hover); a finger: while down
        let down = Theme.touch && box.down
        let white = (hover && Theme.mouse) || lit || down
        let glyph = 26 * size / 64 * u
        Image(systemName: icon)
            .font(.system(size: glyph, weight: .semibold))
            .foregroundStyle(white ? Theme.focusFg : Theme.fg)
            // the chevrons' drawing sits off their box toward the point (measured: 8 % of the size), less
            // 3 %: half a unit toward the point like qml RoundButton (the arms read heavier)
            .offset(x: (icon == "chevron.left" ? 0.05 : icon == "chevron.right" ? -0.05 : 0) * glyph)
            .frame(width: size * u, height: size * u)
            .background { Circle().fill(Color.white).opacity(white ? 1 : 0) }
            .overlay { if !Theme.liveGlass { GlassRim(shape: Circle(), u: u, glint: false).opacity(white ? 0 : 1) } }
            .animation(Theme.hoverEase, value: white)
            .scaleEffect(white ? 1.08 : 1)
            // the mouse: one ease for the white and the growth (two timings read as two steps)
            .animation(down ? Theme.press : Theme.mouse && !lit ? Theme.hoverEase : white ? Theme.lift : Theme.release, value: white)
            // the buttons' glass (GlassButton), not the bar's darker panel: it read greyer beside them
            // not interactive: that stretches the circle toward the finger
            .nxGlass(.tinted(.white.opacity(0.12)), in: .circle)
            .contentShape(.circle)
            .shadow(color: .black.opacity(white ? 0.5 : 0), radius: 18 * size / 76 * u, y: 14 * size / 76 * u)
            .animation(Theme.hoverEase, value: white)
            .mouseMoves { phase in
                if case .active = phase { hover = true } else { hover = false }
            }
            .onTap(perform: action)
            .pressBox(box)
            .onChange(of: down) { held?(down) }
            #if !os(tvOS)
            // the mouse held: the timing arrows run on too (the tap after a run is dropped: tapArrow)
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if held != nil, !Theme.touch, !pressed { pressed = true; held?(true) } }
                .onEnded { _ in if pressed { pressed = false; held?(false) } },
                including: held != nil && !Theme.touch ? .all : .subviews)
            #endif
    }
}
