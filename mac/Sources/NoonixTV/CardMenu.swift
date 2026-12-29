import SwiftUI

/// a card's options (qml Main's menu popup, the menu key): go to the show / play, play from the
/// beginning, library, remove from the row it's in
@MainActor @Observable
final class CardMenu {
    enum Act { case open, play, restart, library, dismiss, clear }
    let item: Item
    let row: RowModel?
    /// the card's art in the window (qml menuAt): the menu sits above it
    let at: CGRect?
    var index = 0
    /// its rows don't fit the screen and scroll (a drag scrolls them instead of closing it)
    @ObservationIgnored var scrolls = false
    var library = -1          // -1 asking, -2 failed, 0 no, 1 in the library

    init(item: Item, row: RowModel?, at: CGRect? = nil) {
        self.item = item
        self.row = row
        self.at = at
        loadLibrary()
    }

    var episode: Bool { item.kind == "episode" }
    var title: String {
        episode ? (item.showTitle ?? "") + "  ·  " + (item.episodeCode ?? "") : item.title ?? ""
    }
    var target: [String: Any] {
        ["kind": item.isMovie ? "movie" : "show", "tmdb": (episode ? item.show : item.tmdb) ?? 0]
    }

    var options: [(String, Act)] {
        var o: [(String, Act)] = []
        if episode { o.append((L("Go to Show"), .open)) } else if item.isMovie { o.append((L("Play"), .play)) }
        if (episode || item.isMovie), (item.progress ?? 0) > 0.01 { o.append((L("Play from Beginning"), .restart)) }
        // a movie card plays on a press: its page is one menu away
        if item.isMovie { o.append((L("Go to Movie"), .open)) } else if item.kind == "show" { o.insert((L("Go to Show"), .open), at: 0) }
        o.append((library == -1 ? L("Checking Library…") : library == -2 ? L("Retry Library") : library == 1 ? L("Remove from Library") : L("Add to Library"), .library))
        let rm = ["upnext": L("Remove from Up Next"), "continue": L("Remove from Continue Watching"),
                  "continue-movie": L("Remove from Continue Watching"), "recent": L("Remove from Recently Played")][row?.row.id ?? ""]
        if let rm { o.append((rm, .dismiss)) }
        if ["movie", "episode", "show"].contains(item.kind) { o.append((L("Clear Watch Progress"), .clear)) }
        return o
    }

    func loadLibrary() {
        library = -1
        Task {
            if let d = try? await Core.shared.call("library.state", target, as: [String: Bool].self) {
                library = d["inLibrary"] == true ? 1 : 0
            } else {
                library = -2
            }
        }
    }

    func key(_ k: Key, app: AppModel) {
        switch k {
        case .up: index = max(0, index - 1)
        case .down: index = min(options.count - 1, index + 1)
        case .ok: run(options[index].1, app: app)
        case .back, .menu: app.menu = nil
        default: break
        }
    }

    func run(_ a: Act, app: AppModel) {
        if a == .library && library < 0 {
            if library == -2 { loadLibrary() }
            return
        }
        app.menu = nil
        let it = item
        switch a {
        case .open:
            if it.isMovie {
                app.push(DetailsModel(item: it, app: app))
            } else if let show = it.show {
                app.push(DetailsModel(item: Item.show(show, title: it.showTitle, backdrop: it.backdrop, poster: it.poster), app: app))
            } else {
                app.open(it)
            }
        case .play:
            app.play(PlayTarget(kind: "movie", tmdb: it.tmdb ?? 0, title: it.title ?? ""))
        case .restart:
            app.play(it.isMovie ? PlayTarget(kind: "movie", tmdb: it.tmdb ?? 0, title: it.title ?? "", start: 0)
                     : PlayTarget(kind: "show", tmdb: it.show ?? 0, season: it.season, episode: it.episode,
                                  title: it.showTitle ?? "", episodeTitle: it.episodeTitle, start: 0))
        case .library:
            let on = library != 1
            var args = target
            args["on"] = on
            // gone at once: trakt can take a while to answer
            if !on {
                if let row, row.id.hasPrefix("library") {
                    row.items.removeAll { $0.id == it.id }
                    row.index = min(row.index, max(0, row.items.count - 1))
                } else if row == nil, app.page == .library {
                    app.library.grid.removeLocal(it)
                }
            }
            Task {
                let done = (try? await Core.shared.raw("library.set", args)) != nil
                app.refreshLists()
                guard done else {
                    app.toast(on ? L("Couldn't add it") : L("Couldn't remove it"))
                    return
                }
                if on { Haptics.done() }
                app.toast(on ? L("Added to Library") : L("Removed from Library"), action: L("Undo"), run: {
                    var back = args
                    back["on"] = !on
                    Task {
                        if (try? await Core.shared.raw("library.set", back)) != nil { app.refreshLists() } else { app.toast(L("Couldn't undo that change")) }
                    }
                })
            }
        case .dismiss:
            app.dismiss(it)
        case .clear:
            clear(app: app)
        }
    }

    /// signed in to trakt: its plays go there too, so ask first (no undo after). a personal row
    /// counts the tile down like a removal, anywhere else a toast holds the undo
    private func clear(app: AppModel) {
        let t = ClearTarget(profile: app.profiles?.current ?? 0, kind: item.isMovie ? "movie" : "show",
                            tmdb: (episode ? item.show : item.tmdb) ?? 0)
        let send = {
            Task {
                let ok = (try? await Core.shared.raw("progress.clear", t.args)) != nil
                if !ok { app.toast(L("Couldn't clear the progress")) }
                app.refreshLists()
                app.refreshRows()
                return ok
            }
        }
        if let tr = app.currentProfile?.trakt, tr != "none", !tr.isEmpty {
            let name = episode ? item.showTitle ?? "" : item.title ?? ""
            app.confirm = ConfirmModel(
                title: L("Clear Watch Progress?"),
                detail: L("%1 starts over here, and its plays and paused spot are removed from Trakt too.", name),
                ok: L("Clear"),
                yes: { Task { if await send().value { app.toast(L("Watch progress cleared")) } } })
            return
        }
        // the library's history counts the tile down too
        let history = row == nil && app.page == .library && app.detailStack.isEmpty && app.library.grid.counts
        if history || (row.map { ["upnext", "continue", "continue-movie", "recent"].contains($0.row.id) } ?? false) {
            app.dismiss(item, clear: t)
            return
        }
        app.toast(L("Watch progress cleared"), action: L("Undo"), run: {}, commit: { _ = send() })
    }
}

struct CardMenuView: View {
    @Environment(AppModel.self) private var app
    let model: CardMenu
    /// the row under the mouse: only that one is lit for it
    @State private var overAt: Int?
    /// the panel as drawn (the rows' text can make it taller than the sum says)
    @State private var panelH: CGFloat = 0

    var body: some View {
        let u = app.u
        let opts = model.options
        let W = app.size.width, H = app.size.height
        // above the card, left edges aligned; below it when there's no room (qml optPanel). no
        // card: the margin, above the middle
        let at = model.at ?? CGRect(x: Theme.margin(u), y: H / 2, width: 440 * u, height: 0)
        let w = max(440 * u, at.width)
        // a short screen (a phone on its side): the rows scroll inside what fits
        let rowsH = opts.reduce(0) { $0 + ($1.1 == .dismiss ? 108 : 84) * u }
        let rowsMax = H - (120 + 40 + 64 + 32 + 40) * u - Theme.safeBottom
        let h = panelH > 0 ? panelH : (64 + 32) * u + min(rowsH, rowsMax)
        // above the card when it fits, else below it; neither: beside it (right if there's room), so the
        // menu never covers the card it's for (qml optPanel side)
        let gap = 20 * u
        let aboveY = at.minY - h - gap, belowY = at.maxY + gap
        let side = model.at == nil || aboveY >= 120 * u ? 0 : belowY + h <= H - 40 * u ? 1 : 2
        let rightOf = at.maxX + gap + w <= W - 40 * u || at.minX - gap - w < 40 * u
        let x = side < 2 ? max(40 * u, min(at.minX, W - w - 40 * u))
            : rightOf ? min(at.maxX + gap, W - w - 40 * u) : max(40 * u, at.minX - gap - w)
        let y = side == 0 ? max(120 * u, aboveY) : side == 1 ? belowY
            : max(120 * u, min(H - h - 40 * u, at.midY - h / 2))
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001).contentShape(.rect).onTapGesture { app.menu = nil }
            VStack(alignment: .leading, spacing: 0) {
                Text(model.title)
                    .font(Theme.display(24 * u, .semibold)).foregroundStyle(Theme.fg2).lineLimit(1)
                    .padding(.horizontal, 30 * u)
                    .frame(height: 64 * u)
                FitList(maxHeight: rowsMax, focus: model.index, u: u) {
                VStack(spacing: 0) {
                ForEach(Array(opts.enumerated()), id: \.offset) { i, o in
                    let foc = Theme.lit(model.index == i, overAt == i)
                    Text(o.0)
                        .font(Theme.text(27 * u, .medium))
                        .foregroundStyle(Theme.fg)
                        .opacity(o.1 == .library && model.library == -1 ? 0.5 : 1)
                        .padding(.horizontal, 30 * u)
                        .frame(maxWidth: .infinity, minHeight: (o.1 == .dismiss ? 108 : 84) * u, alignment: .leading)
                        .rowGlass(foc, radius: 24 * u)
                        .contentShape(.rect)
                        .mouseMoves { phase in if case .active = phase, Input.hoverLive { if model.index != i { model.index = i } } }
                        .hover { inside in overAt = inside ? i : overAt == i ? nil : overAt }
                        .onTapGesture { model.run(o.1, app: app) }
                        .id(i)
                }
                }
                }
            }
            .padding(16 * u)
            .onChange(of: rowsH * 1.1 > rowsMax, initial: true) { model.scrolls = rowsH * 1.1 > rowsMax }
            .frame(width: w)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelH = $0 }
            .panelGlass(40 * u, u: u)
            .offset(x: x, y: y)
        }
        .frame(width: app.size.width, height: app.size.height, alignment: .topLeading)
    }
}

/// a short note top right just under the bar (qml Toast): the tab pill's height and glass, with
/// its action key
struct ToastView: View {
    @Environment(AppModel.self) private var app
    let text: String

    var body: some View {
        let u = app.u
        HStack(spacing: 26 * u) {
            Text(text).font(Theme.display(28 * u, .medium)).foregroundStyle(Theme.fg).lineLimit(1).minimumScaleFactor(0.7)
            if !app.toastAction.isEmpty {
                KeyHint(key: "MENU", label: app.toastAction, u: u * 0.9, labelSize: 28 / 0.9, pointLabel: app.toastAction)
            }
        }
        .padding(.horizontal, 36 * u)
        .frame(height: 78 * u)
        .nxGlass(.tinted(.black.opacity(0.3)), in: .capsule)
        .overlay { GlassRim(shape: Capsule(), u: u) }
        // one with an action (undo): a tap runs it (qml Toast TapHandler)
        .contentShape(.capsule)
        .onTapGesture { _ = app.triggerToast() }
        .allowsHitTesting(!app.toastAction.isEmpty)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        // under the bar, or under the player's clock and end time
        .padding(.top, app.upright && !app.playing ? max(Theme.safeTop, 20) + 60 : (app.playing ? 168 : 140) * u)
        .padding(.trailing, app.upright ? 16 + Upright.strip : Theme.rightMargin(u))
    }
}

/// the network's gone: a small capsule at the bottom of the browse pages (saved rows still show), gone once
/// it's back. playback and popups say it their own way
struct OfflinePill: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let u = app.u
        HStack(spacing: 16 * u) {
            Image(systemName: "wifi.slash").font(.system(size: 24 * u, weight: .semibold))
            Text(L("You're offline")).font(Theme.display(26 * u, .semibold))
        }
        .foregroundStyle(Theme.fg)
        .padding(.horizontal, 32 * u)
        .frame(height: 64 * u)
        .nxGlass(.tinted(.black.opacity(0.3)), in: .capsule)
        .overlay { GlassRim(shape: Capsule(), u: u) }
        .allowsHitTesting(false)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, max(30 * u, Theme.safeBottom + 8 * u))
    }
}
