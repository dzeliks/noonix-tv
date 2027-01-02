#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Foundation
import Observation
import SwiftUI
import VideoToolbox

/// the top bar's tabs, in its order
enum Page: String, CaseIterable, Identifiable {
    case search, home, movies, shows, library, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: "Home"
        case .movies: "Movies"
        case .shows: "Shows"
        case .library: "Library"
        case .search, .settings: ""
        }
    }
    var icon: String? {
        switch self {
        case .search: "magnifyingglass"
        case .settings: "gearshape"
        default: nil
        }
    }
}

/// a title on its way out of the rows, undoable until then
struct Removal: Equatable {
    let item: Item
    let until: Date
    /// clear watch progress instead of hiding: progress.clear's args
    var clear: ClearTarget? = nil
}

struct ClearTarget: Equatable {
    let profile: Int
    let kind: String
    let tmdb: Int
    var args: [String: Any] { ["profile": profile, "kind": kind, "tmdb": tmdb] }
}

/// one titled row: its items load once and stay; index = the focused card
@MainActor @Observable
final class RowModel: Identifiable {
    let row: Row
    var items: [Item] = []
    var loaded = false
    var index = 0
    nonisolated var id: String { row.id }

    init(_ row: Row) { self.row = row }
    init(_ row: Row, items: [Item]) {
        self.row = row
        self.items = items
        loaded = true
    }

    var current: Item? { items.isEmpty ? nil : items[min(index, items.count - 1)] }

    /// a removal's time ran out: the tile fades to the side, the others slide in. one before the
    /// focus takes the focus with it, so what's on screen stays
    func leave(_ key: String) {
        withAnimation(.easeOut(duration: 0.32)) {
            for i in items.indices.reversed() where AppModel.removalKey(items[i]) == key {
                items.remove(at: i)
                if i < index { index -= 1 }
            }
            index = min(index, max(0, items.count - 1))
        }
    }

    /// a catalog row comes a page at a time (core home.row, 5 pages of 20): more to ask for, and asking now
    var more = false
    var fetching = false
    @ObservationIgnored private var page = 1
    @ObservationIgnored var pages = false
    /// upright: where its covers and its name are on screen (they fly to the list from there, UprightList)
    @ObservationIgnored var places: [String: CGRect] = [:]
    @ObservationIgnored var titlePlace = CGRect.zero

    func load(force: Bool = false) async {
        guard !loaded || force else { return }
        let answer = try? await Core.shared.call("home.row", ["id": row.id], as: [Item].self)
        // nothing because there's no network: placeholders still, asked again once it's back
        if answer == nil, !Net.shared.online, !loaded { return }
        let got = answer ?? []
        let key = current?.id
        items = got
        loaded = true
        page = 1
        more = pages && !got.isEmpty
        if let key, let i = got.firstIndex(where: { $0.id == key }) { index = i } else { index = min(index, max(0, got.count - 1)) }
    }

    /// the next page, once the row's end comes near; tmdb pages overlap a little, so only new titles
    func loadMore() {
        guard more, !fetching else { return }
        fetching = true
        let next = page + 1
        Task {
            let got = (try? await Core.shared.call("home.row", ["id": row.id, "page": next], as: [Item].self))
            fetching = false
            guard let got else { return }
            let have = Set(items.map(\.id))
            let fresh = got.filter { !have.contains($0.id) }
            page = next
            more = !got.isEmpty && next < 5
            if !fresh.isEmpty { items += fresh }
        }
    }

    /// cards: the focus rests on the 2nd slot (3rd for posters) and the row slides under it
    var restSlot: Int { row.style == "poster" ? 2 : 1 }
}

/// home / movies / shows: the rows and the focused one
@MainActor @Observable
final class Rails {
    let page: Page
    var rows: [RowModel] = []
    /// home.rows answered (placeholder rows until then)
    var known = false
    var current = 0
    let scroll = PageScroll()
    @ObservationIgnored private var focusedId: String?
    private static let personal: Set = ["upnext", "continue", "continue-movie", "recent", "library", "library-movie", "library-show"]
    static let undoable: Set = ["upnext", "continue", "continue-movie", "recent"]

    init(_ page: Page) { self.page = page }
    static let placeholders = [RowModel(Row(id: "placeholder-0", title: "", style: "landscape")),
                               RowModel(Row(id: "placeholder-1", title: "", style: "poster"))]

    /// personal rows step aside while they're empty
    var shown: [RowModel] { rows.filter { !Rails.personal.contains($0.id) || !$0.loaded || !$0.items.isEmpty } }
    var focusedRow: RowModel? { let s = shown; return s.isEmpty ? nil : s[min(current, s.count - 1)] }

    func load() async {
        guard rows.isEmpty else { return }
        let specs = (try? await Core.shared.call("home.rows", ["page": page.rawValue], as: [Row].self)) ?? []
        rows = specs.map(RowModel.init)
        for r in rows where !Rails.personal.contains(r.id) { r.pages = true }
        known = true
        focusedId = rows.first?.id
        Task { await loadMix() }
        for r in rows { Task { await r.load(); self.keepFocus() } }
        guard page == .home else { return }
        Task {
            try? await Task.sleep(for: .seconds(3))
            nextLate = true
            arrange()
        }
    }

    // ---- nothing selected (the mouse on no card, no tile tapped, the keys up on the hero's button): the hero
    // goes through titles by itself: up next's first, popular ones, up next's second as the fifth (qml Home)
    private(set) var mix: [Item] = []
    /// home.mix answered
    private(set) var mixKnown = false
    private(set) var mixAt = 0
    var roaming = false
    /// a finger's: the row and the title's id
    struct Pick: Equatable { var row: String; var item: String }
    var picked: Pick?
    /// the keys are on the hero's details button
    var onInfo = false
    /// the keys left alone on the top row: nothing is selected any more, the titles go on by themselves. the next key
    /// only brings the selection back, where it was
    var resting = false
    /// counts the keys pressed here (Roamer's wait starts over)
    var keyed = 0
    /// the mouse is on it: what it opens stays put
    var holds = false
    /// turned over with left and right: no slow fade
    private(set) var byHand = false
    @ObservationIgnored private var roamed = false
    @ObservationIgnored private var before: (item: Item?, at: Date) = (nil, .distantPast)
    let clock = RoamClock()

    static let titles = 15
    @ObservationIgnored private var popular: [Item]?
    /// up next took too long to wait for
    @ObservationIgnored private var nextLate = false
    private var turns: Bool { AppModel.current?.turns != false }

    func loadMix() async {
        guard turns, popular?.isEmpty != false else { return }
        let got = (try? await Core.shared.call("home.mix", ["page": page.rawValue], as: [Item].self)) ?? []
        if popular?.isEmpty != false { popular = got }
        arrange()
    }
    func arrange() {
        guard let popular, turns else { return }
        var next: [Item] = []
        if page == .home, let r = rows.first(where: { $0.id == "upnext" }) {
            if !r.loaded, !nextLate { return }
            next = Array(r.items.prefix(2))
        }
        let keys = Set(next.map(AppModel.removalKey))
        var out = Array(popular.filter { !keys.contains(AppModel.removalKey($0)) }.prefix(Rails.titles - next.count))
        if let a = next.first { out.insert(a, at: 0) }
        if next.count > 1 { out.insert(next[1], at: min(4, out.count)) }
        let was = mix.indices.contains(mixAt) ? AppModel.removalKey(mix[mixAt]) : nil
        mixKnown = true
        guard out.map(\.id) != mix.map(\.id) else { return }
        mix = out
        // the one on screen stays, wherever it is now
        if let was, let i = out.firstIndex(where: { AppModel.removalKey($0) == was }) { mixAt = i } else { mixAt = 0; clock.t = 0 }
    }
    /// the setting went on or off
    func turnsChanged() {
        if turns { Task { await loadMix() } } else { roaming = false }
    }
    func go(_ i: Int, hand: Bool = false) {
        guard !mix.isEmpty else { return }
        if roaming { before = (hero, .now) }
        byHand = hand
        clock.t = 0
        mixAt = (i + mix.count) % mix.count
    }
    /// nobody is choosing: it starts, each time with the next one
    func roam() {
        guard !roaming, turns else { return }
        before = (hero, .now)
        if roamed { go(mixAt + 1) }
        byHand = false
        roamed = true
        roaming = true
    }
    /// left and right on the button
    func turn(_ d: Int) {
        guard !mix.isEmpty, turns else { return }
        go(roaming ? mixAt + d : mixAt, hand: true)
        roamed = true
        roaming = true
    }
    /// what's being read: the text changes 0.58 s into the slow fade, and a press just after that still
    /// means the one before
    var onScreen: Item? {
        if roaming, !byHand, let b = before.item, Date.now.timeIntervalSince(before.at) < 1.08 { return b }
        return hero
    }
    var mixNext: Item? { mix.count > 1 ? mix[(mixAt + 1) % mix.count] : nil }
    /// watched before: its place in up next or continue watching (it plays on)
    func started(_ it: Item) -> Item? {
        let k = AppModel.removalKey(it)
        for id in ["upnext", "continue", "continue-movie"] {
            if let hit = rows.first(where: { $0.id == id })?.items.first(where: { AppModel.removalKey($0) == k }) { return hit }
        }
        return nil
    }
    /// what the hero shows
    var hero: Item? {
        if roaming, !mix.isEmpty { return started(mix[mixAt]) ?? mix[mixAt] }
        if roaming, !mixKnown { return nil }
        if let p = picked, let it = rows.first(where: { $0.id == p.row })?.items.first(where: { $0.id == p.item }) { return it }
        return focusedRow?.current
    }
    /// upright: the big cards side by side
    var leads: [Item] {
        if !mix.isEmpty { return mix }
        return mixKnown ? (shown.first?.items.first).map { [$0] } ?? [] : []
    }

    func refreshPersonal() {
        for r in rows where Rails.personal.contains(r.id) { Task { await r.load(force: true); self.keepFocus() } }
    }

    func keepFocus() {
        let s = shown
        if let id = focusedId, let i = s.firstIndex(where: { $0.id == id }) { current = i }
        current = min(current, max(0, s.count - 1))
        focusedId = focusedRow?.id
        // up next may have changed with it
        if page == .home { arrange() }
    }

    func move(_ d: Int) {
        current = max(0, min(shown.count - 1, current + d))
        focusedId = focusedRow?.id
    }

    func point(_ row: RowModel, _ index: Int) {
        // the hover calls this on every move: only real changes, or the whole page lays out again
        if let i = shown.firstIndex(where: { $0 === row }), current != i { current = i }
        if focusedId != row.id { focusedId = row.id }
        if row.index != index { row.index = index }
    }

    func leaveMouse(_ active: Bool) -> Bool {
        let i = scroll.rowInView(current)
        if i != current {
            current = i
            focusedId = focusedRow?.id
        } else {
            scroll.reveal(i)
        }
        return active && !PointerMode.shared.onCard
    }
}

/// how far the hero's title is through its time. it moves the dots' fill itself: as something swiftui
/// observes, every step had it go through the whole window
@MainActor
final class RoamClock {
    /// how long a title stays
    static let secs = 11.0
    /// a touch or a scroll stops it for this long, then it goes on by itself
    static let pause = 7.0
    var t = 0.0 { didSet { if t != oldValue { for f in fills.allObjects { f.place(t) } } } }
    /// the dots' fills on screen: the last one's still there as the next one comes
    let fills = NSHashTable<RoamBar>.weakObjects()

    /// in the hands, or just let go (what was touched before `since` was another page)
    static func paused(since: Date) -> Bool {
        let f = FingerDown.shared
        return f.held || f.last > since && Date().timeIntervalSince(f.last) < pause
    }
    /// the title whose pictures are here
    var ready: String?
}

@MainActor @Observable
final class AppModel {
    static weak var current: AppModel?

    var size = CGSize(width: 1920, height: 1080)
    /// where a docked on-screen keyboard starts (ios), the window's bottom while there's none
    var keyboardTop: CGFloat = .infinity
    /// the 1920x1080 grid: by height, but a taller window (16:10, a mac's own screen) scales by
    /// width and just gets more room below. a phone draws larger (qml Desktop.boost): its grid is
    /// narrower and shorter
    /// (no floor on a phone, like android: the floor cost an iphone its room under the top bar)
    var u: CGFloat {
        // upright: the grid of the same phone turned (the prompts and sheets keep their size)
        let size = upright ? CGSize(width: self.size.height, height: self.size.width) : self.size
        let boost = Platform.boost(size)
        #if os(iOS)
        // a tablet held upright: a narrower grid than the tv's (fewer titles across, the same size as
        // turned sideways), the height runs on below
        if size.height > size.width, Launch.big(size) { return size.width / max(1150, Self.uprightGrid / boost) }
        #endif
        let fit = boost * min(size.height / 1080, size.width / 1920)
        return Platform.phone ? fit : max(0.4 * boost, fit)
    }
    /// a tablet upright: grid units across (before the tablet's own boost)
    static let uprightGrid: CGFloat = 1400
    /// a video: an upright phone turns to landscape for it
    var turned: Bool { playing }
    /// a sheet's width: what it asks for, or what an upright phone has
    func fit(_ w: CGFloat) -> CGFloat { upright ? min(w * u, size.width - 32) : w * u }
    /// a phone held upright: its own layouts (Upright), not the tv-like pages
    var upright: Bool { Upright.on && size.height > size.width && min(size.width, size.height) < 600 }
    /// a phone in landscape: the layouts that run short of room (qml Theme.short)
    var short: Bool { size.height / u < 900 }

    var page: Page = .home {
        didSet {
            guard page != oldValue else { return }
            Frames.shared.boost()
            // a finger: the page just switches, like the system's tab bar (two whole pages fading with
            // their glass cost frames); the rail's pill is what moves
            if Theme.touch { return }
            // the page it left stays whole under the fade
            pageBehind = oldValue
            fading?.cancel()
            fading = Task {
                try? await Task.sleep(for: .seconds(AppModel.pageFade + 0.02))
                if !Task.isCancelled { pageBehind = nil }
            }
        }
    }
    static let pageFade = 0.22
    var pageBehind: Page?
    @ObservationIgnored private var fading: Task<Void, Never>?
    var navFocused = false {
        // leaving the bar from the avatar puts the capsule back on the page's tab
        didSet { if !navFocused && navIndex < 0 { navIndex = Page.allCases.firstIndex(of: page) ?? 1 } }
    }
    var navIndex = 1
    /// the exit prompt is up: 0 = exit, 1 = stay (focused first)
    var exitChoice: Int?
    /// the db file didn't open (setup.state): that page instead of everything else
    var dataError: String?
    var confirm: ConfirmModel? {
        didSet { if let old = oldValue, old !== confirm, !old.answered { old.answered = true; old.no?() } }
    }
    /// torrents / a debrid service explained (or the torrents question), over setup or settings
    var help: SourcesHelpModel?
    /// an addon or extension: what it brings, before it's added or once it's in
    var extSheet: ExtensionSheetModel?
    /// picking a library folder with the remote (FolderPicker)
    var folderPicker: FolderPickerModel? { didSet { if oldValue !== folderPicker { oldValue?.closed() } } }
    /// a file through the system's picker (iphone, ipad)
    var systemFile: SystemFile?
    /// a profile going to or coming from a .noonix file
    var profileSheet: ProfileSheetModel?
    /// the library and the user's own sources, shared by setup and settings
    let flow = SourcesFlow()
    /// the launch splash until it has played (off with NOONIX_SPLASH=0)
    var splash: SplashModel? = SplashModel.enabled ? SplashModel() : nil
    /// no splash (fast intro on an iphone or ipad): the launch screen's black stays until it's known whether
    /// home or who's watching comes first
    var waiting = Platform.ios && !Platform.tv && !SplashModel.enabled
    /// the match tip's focused button while it's up (0 ok, 1 don't show again)
    var tipChoice: Int?
    var matchTipOff = true
    /// how long a skip button stays up unpressed (0: until its part ends)
    var skipSecs = 10
    /// titles take turns at the top of home, movies and shows
    var turns = true { didSet { if turns != oldValue { for r in rails.values { r.turnsChanged() } } } }
    /// the next episode card comes this long after the outro starts (< 0: before it)
    var nextSecs = 5
    /// without a marked outro: this long before the end
    var nextEndSecs = 50
    var matchTipShown = false
    @ObservationIgnored var tipPaused = false
    var rails: [Page: Rails] = [.home: Rails(.home), .movies: Rails(.movies), .shows: Rails(.shows)]
    var profiles: Profiles?
    var detailStack: [DetailsModel] = [] {
        didSet { if oldValue.count != detailStack.count { Frames.shared.boost(); stackMoved(push: detailStack.count > oldValue.count) } }
    }
    /// how far a finger (ios: from the left edge) or two (a mac trackpad) has pulled the top title page
    /// to the right; the page under it shows, a third of the way out (the system's push and pop)
    var backDrag: CGFloat = 0
    /// just after a title page was pushed: the one under it stays drawn while it slides aside
    var stackPushing = false
    @ObservationIgnored private var stackTask: Task<Void, Never>?
    private func stackMoved(push: Bool) {
        stackTask?.cancel()
        stackPushing = push
        guard push else { return }
        stackTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(560))
            if !Task.isCancelled { Dev.mark("pushed"); self?.stackPushing = false }
        }
    }
    /// something without a text field of its own is over the page (the phone's keyboard has no business there)
    var pageCovered: Bool {
        picker != nil || profileSheet != nil || menu != nil || confirm != nil || sources != nil || playing || finder != nil
            || choices != nil || traktChoice != nil || trakt != nil || site != nil || whatsNew != nil || help != nil || folderPicker != nil
            || exitChoice != nil || setup != nil
    }
    /// pages slide like a navigation stack (not apple tv: a fade there)
    static let slides = !Platform.tv
    /// a title page can be pulled back now: on top, nothing over it
    var canPullBack: Bool {
        guard let d = detailStack.last, !d.trailerOn, !d.infoOpen else { return false }
        return sources == nil && !playing && finder == nil && menu == nil && picker == nil
            && setup == nil && choices == nil && confirm == nil
    }
    /// upright: a page over the tab's own (a settings section, a row opened as a list)
    var layerUp: Bool { upright && detailStack.isEmpty && (listed.map { !$0.closing } ?? false || page == .settings && settings.opened) }
    var canPullLayer: Bool { layerUp && !pageCovered && !entry.isOpen && splash == nil }
    /// the waiting card has its way on: a torrent, once it took a moment
    var finderSkips: Bool { torrentWait != nil && finder?.skipReady == true }
    /// what's on top of everything: the same numbers as RootView's layers
    var topLayer: Double {
        if entry.isOpen { return 9.6 }
        if confirm != nil { return 9.4 }
        if choices != nil || bindSheet != nil || speed != nil { return 9.2 }
        if exitChoice != nil || help != nil { return 9 }
        if extSheet != nil || folderPicker != nil || profileSheet != nil { return 8.8 }
        if traktChoice != nil { return 8.7 }
        if trakt != nil || site != nil || whatsNew != nil { return 6 }
        if profileEdit != nil { return 5.8 }
        if setup != nil { return 5.5 }
        if picker != nil { return 5 }
        if menu != nil { return 4.5 }
        if finder?.shown == true { return 4 }
        if playing { return 3 }
        if sources != nil { return 2 }
        if let d = detailStack.last { return Self.titleLayer(detailStack.count - 1) + (d.infoOpen || d.trailerOn ? 0.005 : 0) }
        return layerUp ? 0.5 : 0
    }
    static func titleLayer(_ i: Int) -> Double { 1 + 0.01 * Double(i) }
    /// how far it's pulled out to the right
    var layerDrag: CGFloat = 0
    /// a row opened as a list (UprightList)
    var listed: ListedModel?
    /// a finger pulls whichever is on top
    func pull(_ x: CGFloat) {
        Frames.shared.boost()
        if canPullLayer { layerDrag = x } else { backDrag = x }
    }
    /// a row as a list: made with its covers where they are in the row, then they go to their places
    func openList(_ r: RowModel) {
        guard listed == nil else { return }
        Haptics.select()
        // the screen at its fast rate before the covers set off
        Frames.shared.boost()
        let l = ListedModel(r)
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { layerDrag = 0; listed = l }
        Task { @MainActor in
            // after the frame that made it
            try? await Task.sleep(for: .milliseconds(1))
            withAnimation(ListedModel.spring) { l.out = 1 }
        }
    }
    func closeLayer() {
        if let l = listed { l.close(app: self); return }
        withAnimation(.smooth(duration: 0.32)) { settings.opened = false }
    }
    /// the pull let go: far or fast enough finishes the slide out and goes back, else it springs home
    func endPull(commit: Bool) {
        let W = size.width
        if layerUp {
            guard commit else {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { layerDrag = 0 }
                return
            }
            // the row's covers go back to their places, a settings section goes out to the right
            if let l = listed { l.close(app: self); return }
            withAnimation(.easeOut(duration: 0.2)) { layerDrag = W } completion: { [weak self] in
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { self?.settings.opened = false; self?.settings.inPage = false; self?.layerDrag = 0 }
            }
            return
        }
        guard commit else {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { backDrag = 0 }
            return
        }
        withAnimation(.easeOut(duration: 0.2)) { backDrag = W } completion: { [weak self] in
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                self?.pop()
                self?.backDrag = 0
            }
        }
    }
    var sources: SourcesModel?
    var finder: FinderModel?
    var picker: PickerModel?
    var menu: CardMenu? { didSet { if oldValue == nil, menu != nil, Theme.touch { Haptics.pop() } } }
    /// the focused card's art in the window (Card reports it)
    @ObservationIgnored var focusedArt: CGRect?

    /// a finger held on a card: its options, at that card. the focus moves to it first and the card
    /// reports where it is a frame later: the menu waits for that (read at once it was the card focused
    /// before: a spot that looked random with no focus mark on touch)
    func menuOnHeld(moved: Bool) {
        guard moved else { _ = key(.menu); return }
        focusedArt = nil
        Task { @MainActor in
            for _ in 0..<15 where focusedArt == nil { try? await Task.sleep(for: .milliseconds(16)) }
            _ = key(.menu)
        }
    }
    var toastText: String?
    /// what menu does while the toast is up (undo), and what runs once it's gone without it
    var toastAction = ""
    @ObservationIgnored private var toastRun: (() -> Void)?
    @ObservationIgnored private var toastCommit: (() -> Void)?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    /// news nobody asked for (an update, a trakt login, a word from the core) waits until someone is
    /// watching: setup done, a profile chosen, no splash or picker. the newest one, a moment after
    @ObservationIgnored private var waitingNews: String?
    @ObservationIgnored private var reloginTask: Task<Void, Never>?
    private(set) var watching = false
    var watchingNow: Bool { setup == nil && currentProfile != nil && splash == nil && picker == nil }
    var trakt: TraktCodeModel?
    var traktChoice: TraktChoiceModel?
    var choices: ChoicesModel?
    var bindSheet: BindSheetModel?
    var speed: SpeedCheckModel?
    /// a website as a qr code (settings › about)
    var site: SiteCardModel?
    /// what's new in this version (WhatsNew.swift)
    var whatsNew: WhatsNewModel?
    let player = MPVPlayer()
    var playing = false {
        didSet {
            MediaKeys.playing(playing)
            if !playing {
                tipChoice = nil; covered = false
                #if os(macOS)
                WindowState.shared.enteredPlaying = false
                #endif
            } else if !oldValue { Task { try? await Task.sleep(for: .milliseconds(500)); if playing { covered = true } } }
        }
    }
    /// the player has faded in over the pages: they come down until it leaves. every change in the player
    /// (the time, four times a second) laid them all out again under it
    private(set) var covered = false
    let library = LibraryModel()
    let search = SearchModel()
    let settings = SettingsModel()
    var setup: SetupModel?
    /// the one key / address / login card (qml KeyEntry on the sheet layer)
    let entry = KeyEntryModel()
    /// a profile being added or edited (qml ProfileAdd)
    var profileEdit: ProfileEditModel?
    /// opens on the last profile without asking who's watching
    var autoLogin = false
    /// what was used last, for the key hints: keyboard, pad (and which pad) or the apple tv's remote
    var inputKind = Platform.tv ? "remote" : "keyboard"
    /// a controller in the hands: its buttons are on screen beside what they do
    var padHints: Bool { inputKind == "pad" && !PointerMode.shared.on }
    var heroCache: [String: Details] = [:]

    var currentProfile: Profile? {
        profiles.flatMap { p in p.profiles.first { $0.id == p.current } }
    }

    func start() async {
        AppModel.current = self
        _ = Net.shared
        Core.shared.start()
        splash?.onDone = { [weak self] in self?.splash = nil; Platform.warmKeyboardSoon() }
        // what's underneath gets its content first; anyway after 3 s
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            self?.splash?.play()
            self?.waiting = false
        }
        // the private build's own sources (nothing in this one), and new files in the library folders
        Task {
            // folders picked through the system (ios) readable again first
            await FolderAccess.restore()
            _ = try? await Core.shared.raw("local.start")
            _ = try? await Core.shared.raw("library.scan")
        }
        // the core saved where a video stopped (or trakt took it): the rows showing it load again.
        // (refreshing on the way out of the player raced the save)
        Core.shared.on("progress", key: "app") { [weak self] _ in
            guard let self else { return }
            progressRefresh?.cancel()
            progressRefresh = Task {
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled { return }
                for r in self.rails.values { r.refreshPersonal() }
                self.detailStack.last?.refresh()
                if self.page == .library { await self.library.load() }
            }
        }
        // a library scan finished: its rows and the sources lines
        Core.shared.on("library", key: "app") { [weak self] d in
            guard let self else { return }
            flow.pushed(d)
            for r in rails.values { r.refreshPersonal() }
            if page == .library { Task { await self.library.load() } }
        }
        // a word from the core (tmdb refused the key, ...)
        Core.shared.on("notice", key: "app") { [weak self] d in
            guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let m = o["message"] as? String, !m.isEmpty else { return }
            self?.notify(UILang.shared.core(m))
        }
        // a tv wants this device's torrents: allowed once, by address
        Core.shared.on("tvServer.ask", key: "app") { [weak self] d in
            guard let self, let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let ip = o["ip"] as? String else { return }
            let who = o["device"] as? String == "lg" ? L("An LG TV") : o["device"] as? String == "samsung" ? L("A Samsung TV") : L("A device")
            confirm = ConfirmModel(title: L("Allow this TV?"),
                detail: L("%1 at %2 wants to play torrents through this computer. Allow only TVs in your home: what they download is your responsibility, as if you watched it here.", who, ip),
                symbol: "tv", ok: L("Allow"),
                yes: { Task { _ = try? await Core.shared.raw("tvServer.allow", ["ip": ip, "allow": true]) } },
                no: { Task { _ = try? await Core.shared.raw("tvServer.allow", ["ip": ip, "allow": false]) } })
        }
        // updated since the last run: what's new, once, when home is up (never over setup, the picker or a video)
        Task { [weak self] in
            for _ in 0..<60 {
                try? await Task.sleep(for: .seconds(5))
                guard let self else { return }
                // home with nothing over it. the notes take a moment to come, so it's asked again once they're here
                var free: Bool { self.page == .home && self.detailStack.isEmpty && !self.pageCovered }
                if !free { continue }
                if let d = await WhatsNewModel.fetch(), d["fresh"] as? Bool == true, !((d["blocks"] as? [Any]) ?? []).isEmpty {
                    if !free { continue }
                    withAnimation(.easeOut(duration: 0.22)) { self.whatsNew = WhatsNewModel(d) }
                }
                return
            }
        }
        // a new release: one quiet line after launch, never over a video (ios: the app store's job)
        if !Platform.ios { Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard let d = try? await Core.shared.raw("update.check", ["auto": true]),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  o["available"] as? Bool == true, let latest = o["latest"] as? String, self?.playing == false else { return }
            self?.notify(L("Noonix TV %1 is out  ·  Settings › About", latest))
        } }
        #if os(macOS)
        Input.wheel = { [weak self] e in self?.wheel(e) ?? false }
        #elseif os(tvOS)
        TVRemote.install { [weak self] k in
            if self?.inputKind != "remote" { self?.inputKind = "remote" }
            return self?.key(k) ?? false
        }
        #else
        Input.wheel = { [weak self] dy in self?.drag(dy) ?? false }
        Touch.back = { [weak self] in _ = self?.key(.back) }
        Touch.install()
        PointerMode.shared.on = true
        #endif
        Input.install({ [weak self] k in
            if self?.inputKind != "keyboard" { self?.inputKind = "keyboard" }
            return self?.key(k) ?? false
        }, typed: { [weak self] t in self?.typed(t) ?? false })
        MediaKeys.install { [weak self] k in self?.key(k) ?? false }
        DevKeys.install({ [weak self] k in self?.key(k) ?? false }, typed: { [weak self] t in self?.typed(t) ?? false })
        Pads.install { [weak self] k in
            if self?.inputKind != "pad" { self?.inputKind = "pad" }
            return self?.key(k) ?? false
        }
        // now, on another screen and back in focus (hdr may have been switched meanwhile)
        reportDisplay()
        #if os(macOS)
        let changes = [NSApplication.didChangeScreenParametersNotification, NSWindow.didChangeScreenNotification, NSApplication.didBecomeActiveNotification]
        #else
        let changes = [UIApplication.didBecomeActiveNotification]
        #endif
        for name in changes {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reportDisplay() }
            }
        }
        let st = await savedSettings()
        UILang.shared.set(st?["ui_lang"] as? String ?? UILang.system)
        if let a = st {
            autoLogin = a["auto_login"] as? Bool == true
            matchTipOff = a["match_tip_off"] as? Bool == true
            take(a)
            // the app was closed before its icon followed the theme, or an update took the icon away
            if let ic = a["app_icon"] as? String, ic == "dynamic" || AppIcon.known(ic) != ic { AppIcon.put(ic) }
            // the mac's window always has its title bar (user): the old setting is ignored
            showTitleBar(!Platform.ios)
            #if os(macOS)
            WindowState.shared.restoreFullScreen()
            #endif
        }
        await loadProfiles()
        // set up before, and not signing in on its own: who's watching first (qml prepareLaunch)
        let asks = setup == nil && (!autoLogin || profiles?.profiles.isEmpty != false)
        if waiting {
            // who's watching (or setup, or a word on what's wrong) is just there; home fades in
            var t = Transaction()
            t.disablesAnimations = asks || setup != nil || dataError != nil
            t.animation = t.disablesAnimations ? nil : .easeOut(duration: 0.2)
            withTransaction(t) { if asks { openPicker() }; waiting = false }
        } else if asks { openPicker() }
        if setup != nil || picker != nil { splash?.play() }
        await rails[.home]?.load()
        splash?.play()
        warm()
    }

    /// what the screen shows, for the source ranking: edr headroom means hdr, and gpu-next
    /// reshapes dolby vision
    func reportDisplay() {
        #if os(macOS)
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        let hdr = (screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1) > 1
        #elseif os(tvOS)
        let hdr = TVDisplay.hdr
        #else
        let hdr = ((UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.potentialEDRHeadroom ?? 1) > 1
        #endif
        #if os(macOS)
        let caps: [String: Any] = ["hdr": hdr, "dv": true]
        #else
        // 4k av1 or hevc on the processor alone heats a phone and stutters on a box; a mac's manages
        let caps: [String: Any] = ["hdr": hdr, "dv": true, "hevc": VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC),
                                   "av1": VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)]
        #endif
        Task { _ = try? await Core.shared.raw("display.caps", caps) }
    }

    func loadProfiles() async {
        profiles = try? await Core.shared.call("profiles.list", as: Profiles.self)
        await openSetup()
    }

    /// the first run's steps until setup.finish (its profiles step makes the first profile)
    func openSetup(again: Bool = false) async {
        guard setup == nil else { return }
        // NOONIX_SETUP=1: the steps on every start (dev)
        var termsOnly = false
        if !again, ProcessInfo.processInfo.environment["NOONIX_SETUP"] != "1" {
            guard let d = try? await Core.shared.raw("setup.state"),
                  let st = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
            // setup on an empty db would only be lost again
            if let e = st["dataError"] as? String, !e.isEmpty {
                dataError = e
                return
            }
            // set up before but the terms are new: just those
            if st["done"] as? Bool == true {
                // automatic quality with check-on-open: the internet measured again once the start has settled
                if !Platform.tv {
                    Task { [weak self] in
                        try? await Task.sleep(for: .seconds(15))
                        if self?.playing != true { _ = try? await Core.shared.raw("quality.opened") }
                    }
                }
                guard st["termsAgreed"] as? Bool != true else { return }
                termsOnly = true
            }
        }
        let s = SetupModel()
        s.termsOnly = termsOnly
        setup = s
        await s.open(app: self)
    }

    /// the new profile card; `then` after it's added (the first one is switched to right away)
    func addProfile(then: (() -> Void)? = nil) {
        let m = ProfileEditModel()
        m.open(taken: profiles?.profiles.map(\.color) ?? [])
        m.cancel = { [weak self] in self?.profileEdit = nil }
        m.done = { [weak self] p, _ in
            guard let self else { return }
            profileEdit = nil
            let first = profiles?.profiles.isEmpty != false
            Task {
                if first {
                    _ = try? await Core.shared.raw("profiles.select", ["id": p.id])
                    await self.loadProfiles()
                    self.rails = [.home: Rails(.home), .movies: Rails(.movies), .shows: Rails(.shows)]
                    self.choose(self.page)
                    self.warm()
                } else {
                    await self.loadProfiles()
                    self.toast(L("Added %1", p.name))
                }
                then?()
            }
        }
        profileEdit = m
    }

    func editProfile(_ p: Profile, then: (() -> Void)? = nil) {
        let m = ProfileEditModel()
        m.openEdit(p)
        m.cancel = { [weak self] in self?.profileEdit = nil }
        m.done = { [weak self] _, _ in
            self?.profileEdit = nil
            Task { await self?.loadProfiles(); then?() }
        }
        profileEdit = m
    }

    func setAutoLogin(_ on: Bool) {
        autoLogin = on
        settings.appSettings["auto_login"] = on
        Task { _ = try? await Core.shared.raw("settings.setApp", ["key": "auto_login", "value": on]) }
    }

    func closePicker() {
        // nobody picked: the one watching stays (a launch picker with no profile chosen can't close)
        guard profiles?.profiles.isEmpty == false else { return }
        picker = nil
    }

    /// a real keyboard while an on-screen one is up
    func typed(_ t: Typed) -> Bool {
        if entry.isOpen { entry.typed(t); return true }
        if let p = profileEdit { p.typed(t); return true }
        // the search page's keyboard has the focus
        if page == .search, detailStack.isEmpty, sources == nil, !playing, picker == nil, setup == nil, menu == nil, finder == nil {
            // enter stays what it is on a card or a suggestion
            if case .submit = t, navFocused || !["keys", "field"].contains(search.zone) { return false }
            navFocused = false
            search.typed(t)
            return true
        }
        return false
    }

    /// top right under the clock (qml Toast); with an action, menu runs it while it's up
    func toast(_ text: String, action: String = "", secs: Double? = nil, run: (() -> Void)? = nil, commit: (() -> Void)? = nil) {
        finishToast()
        toastAction = action
        // RootView's ToastSlot animates it in and out
        toastText = text
        toastRun = run
        toastCommit = commit
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(secs ?? (action.isEmpty ? 3 : 6)))
            if !Task.isCancelled { toastText = nil; finishToast() }
        }
    }

    /// news: now, or once someone is watching
    func notify(_ text: String) {
        if watching { toast(text) } else { waitingNews = text }
    }

    /// RootView, when watchingNow turns true (and on a profile switch after that)
    func watchStarted() {
        if !watching {
            watching = true
            if let t = waitingNews {
                waitingNews = nil
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(1.2))
                    self?.toast(t)
                }
            }
        }
        reloginCheck()
    }

    /// the profile chosen has a trakt login to redo: that one hears about it
    func reloginCheck() {
        reloginTask?.cancel()
        guard currentProfile?.traktRelogin == true else { return }
        reloginTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self, !playing, currentProfile?.traktRelogin == true else { return }
            notify(L("Sign in to Trakt once more: Settings › Accounts"))
        }
    }

    private func finishToast() {
        let f = toastCommit
        toastCommit = nil
        toastRun = nil
        f?()
    }

    /// menu while a toast with an action is up: the action (undo) instead of the options
    func triggerToast() -> Bool {
        guard toastText != nil, let f = toastRun else { return false }
        toastCommit = nil
        toastRun = nil
        toastText = nil
        toastTask?.cancel()
        f()
        return true
    }

    func openPicker() {
        navFocused = true
        navIndex = -1
        picker = PickerModel(app: self)
    }

    func selectProfile(_ p: Profile) async {
        for k in removals.keys { commitRemoval(k) }
        guard (try? await Core.shared.raw("profiles.select", ["id": p.id])) != nil else { return }
        await switched()
    }

    /// another profile: its own rows, library and history, from the top bar
    private func switched() async {
        let p = picker
        detailStack = []
        await loadProfiles()
        // the picker stays over it until the new page has its first picture: seen, the old one's rows went,
        // then blanks, then the new ones
        rails = [.home: Rails(.home), .movies: Rails(.movies), .shows: Rails(.shows)]
        library.clear()
        choose(page)
        navFocused = true
        await firstPicture()
        if picker === p { picker = nil }
        warm()
    }

    /// until the page's big picture is here (or has taken too long)
    private func firstPicture(most: Double = 1.4) async {
        guard let r = rails[page] else { return }
        let end = CACurrentMediaTime() + most
        #if os(iOS)
        let px = upright ? UprightHero.px : 1920
        func fit(_ s: String) -> String { upright ? UprightHero.fit(s) : s }
        #else
        let px = 1920
        func fit(_ s: String) -> String { s }
        #endif
        while CACurrentMediaTime() < end {
            if r.known, let it = upright && turns ? r.leads.first : r.hero ?? r.leads.first {
                prefetch(it)
                if let d = AppModel.key(it).flatMap({ heroCache[$0] }) {
                    guard let s = d.item.backdrop ?? it.backdrop, let u = URL(string: fit(s)) else { return }
                    let load = Task { _ = await ImageStore.shared.load(u, px: px) }
                    while ImageStore.shared.cached(u, px: px) == nil, CACurrentMediaTime() < end { try? await Task.sleep(for: .milliseconds(20)) }
                    _ = load
                    return
                }
            } else if r.known, r.shown.first?.loaded == true, !turns { return }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    func openTrakt(_ p: Profile) {
        let t = TraktCodeModel(profile: p.id, name: p.name)
        trakt = t
        t.start { [weak self] ok, say in
            self?.closeTrakt(ok)
            if let say { self?.toast(say) }
            if let local = t.local { self?.traktChoice = TraktChoiceModel(profile: p.id, local: local) }
        }
    }

    // ---- removals: the tile stays and drains, undoable; when it runs out the title leaves every row
    // it's in. local only: trakt never hears of it, playing it again brings it back
    static let removalSecs = 6.0
    var removals: [String: Removal] = [:]

    static func removalKey(_ it: Item) -> String {
        it.kind == "episode" ? "show:\(it.show ?? 0)" : "\(it.kind):\(it.tmdb ?? 0)"
    }
    func removal(_ it: Item) -> Removal? { removals[AppModel.removalKey(it)] }

    func dismiss(_ it: Item, clear: ClearTarget? = nil) {
        let k = AppModel.removalKey(it)
        guard removals[k] == nil else { return }
        let r = Removal(item: it, until: Date().addingTimeInterval(AppModel.removalSecs), clear: clear)
        removals[k] = r
        Task {
            try? await Task.sleep(for: .seconds(AppModel.removalSecs))
            if removals[k] == r { commitRemoval(k) }
        }
    }

    /// true: it was waiting, now it stays
    @discardableResult
    func undoRemoval(_ it: Item) -> Bool { removals.removeValue(forKey: AppModel.removalKey(it)) != nil }

    private func commitRemoval(_ k: String) {
        guard let r = removals.removeValue(forKey: k) else { return }
        for rail in rails.values {
            for row in rail.rows where Rails.undoable.contains(row.id) { row.leave(k) }
            rail.keepFocus()
        }
        let profile = profiles?.current ?? 0
        Task {
            if let c = r.clear {
                if (try? await Core.shared.raw("progress.clear", c.args)) == nil { toast(L("Couldn't clear the progress")) }
            } else if (try? await Core.shared.raw("home.dismiss", ["item": r.item.json, "profile": profile])) == nil {
                toast(L("Couldn't remove it"))
            }
            try? await Task.sleep(for: .seconds(0.6))
            refreshLists()
        }
    }

    /// ok or a click on a tile: undo if it's leaving; next plays, the rest open the title
    func activate(_ row: RowModel, _ it: Item) {
        if Rails.undoable.contains(row.id), undoRemoval(it) { return }
        if row.id == "upnext" { playOn(it) } else { open(it) }
    }
    /// straight into it, where it stopped
    func playOn(_ it: Item) {
        if it.isMovie, let id = it.tmdb {
            play(PlayTarget(kind: "movie", tmdb: id, title: it.title ?? ""))
        } else if let show = it.show, let season = it.season, let episode = it.episode {
            play(PlayTarget(kind: "show", tmdb: show, season: season, episode: episode,
                            title: it.showTitle ?? it.title ?? "", episodeTitle: it.episodeTitle))
        } else {
            open(it)
        }
    }

    func refreshRows() { for r in rails.values { r.refreshPersonal() } }
    func refreshLists() {
        refreshRows()
        Task { await library.load() }
    }

    func closeTrakt(_ ok: Bool) {
        trakt?.cancel()
        trakt = nil
        if ok { Task { await loadProfiles(); for r in rails.values { r.refreshPersonal() } } }
    }

    // ---- details of titles, ahead of the focus (the hero and the details page read them)
    @ObservationIgnored private var asked: Set<String> = []
    static func key(_ item: Item?) -> String? { item?.detailsTarget.map { "\($0.kind):\($0.id)" } }
    func prefetch(_ item: Item?) {
        guard let t = item?.detailsTarget, let key = AppModel.key(item) else { return }
        guard heroCache[key] == nil, !asked.contains(key) else { return }
        asked.insert(key)
        Task {
            if let d = try? await Core.shared.call("tmdb.details", ["kind": t.kind, "id": t.id], as: Details.self) {
                heroCache[key] = d
            } else {
                asked.remove(key)
            }
        }
    }

    // ---- pages
    private func savedSettings() async -> [String: Any]? {
        (try? await Core.shared.raw("settings.app")).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
    private func take(_ a: [String: Any]) {
        Bindings.shared.load(a["controls"])
        if let n = a["skip_secs"] as? NSNumber { skipSecs = n.intValue }
        if let n = a["next_secs"] as? NSNumber { nextSecs = n.intValue }
        if let n = a["next_end_secs"] as? NSNumber { nextEndSecs = n.intValue }
        turns = a["turns_off"] as? Bool != true
        SplashModel.fast = a["fast_intro"] as? Bool == true
        Look.pick(a["theme"] as? String)
    }

    // ---- profiles as files (another computer)
    func exportProfile(_ id: Int) {
        Task {
            guard let d = try? await Core.shared.raw("profiles.exportSummary", ["id": id]),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { toast(L("Couldn't read that profile")); return }
            profileSheet = ProfileSheetModel(mode: "export", info: o, profile: id)
        }
    }

    func importProfile() {
        let p = FolderPickerModel()
        p.files = ["noonix"]
        p.caption = L("Import a profile")
        p.picked = { [weak self] path in
            guard let self else { return }
            Task {
                do {
                    let d = try await Core.shared.raw("profiles.importPreview", ["path": path])
                    guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw CancellationError() }
                    let m = ProfileSheetModel(mode: "import", info: o)
                    m.imported = { [weak self] in
                        guard let self else { return }
                        Task {
                            await self.loadProfiles()
                            // the settings of the app it comes from, if they came along
                            if let a = await self.savedSettings() {
                                if let l = a["ui_lang"] as? String { UILang.shared.set(l) }
                                self.take(a)
                                Haptics.off = a["haptics_off"] as? Bool == true
                                if let i = a["app_icon"] as? String { AppIcon.put(i) }
                            }
                            await self.settings.load(app: self)
                        }
                    }
                    self.profileSheet = m
                } catch let e as CoreError {
                    self.toast(Lc(e.message))
                } catch {
                    self.toast(L("Couldn't read that file"))
                }
            }
        }
        folderPicker = p
        p.go("", app: self)
    }

    /// pages built once (RootView keeps them): shown, or warmed while home sits idle
    var built: Set<Page> = [.home]

    /// the other pages load and build one by one after home, so a first visit has them (qml warmed)
    func warm() {
        warming?.cancel()
        warming = Task {
            // search first: it's the one opened soonest, and its first build is the heaviest
            for p in [Page.search, .movies, .shows, .library] {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                // not while the splash or a video plays or before a profile is picked
                while playing || picker != nil || setup != nil || splash != nil { try? await Task.sleep(for: .seconds(2)); if Task.isCancelled { return } }
                switch p {
                case .movies, .shows: await rails[p]?.load()
                case .library: await library.open()
                default: await search.popular()
                }
                // building one takes a moment: not under a finger
                while FingerDown.shared.held { try? await Task.sleep(for: .milliseconds(300)); if Task.isCancelled { return } }
                built.insert(p)
            }
        }
    }
    @ObservationIgnored private var warming: Task<Void, Never>?
    @ObservationIgnored private var progressRefresh: Task<Void, Never>?

    func choose(_ p: Page) {
        built.insert(p)
        if p != page { listed = nil; layerDrag = 0 }
        rails[p]?.onInfo = false
        page = p
        navIndex = Page.allCases.firstIndex(of: p) ?? 1
        switch p {
        case .home, .movies, .shows: Task { await rails[p]?.load() }
        case .library: Task { await library.open() }
        case .search: Task { await search.popular() }
        case .settings: break
        }
    }

    /// settings, open on one section (its page has the keys)
    func openSettings(_ id: String) {
        sources = nil
        detailStack = []
        choose(.settings)
        navFocused = false
        guard let i = SettingsModel.sections.firstIndex(where: { $0.id == id }) else { return }
        settings.section = i
        settings.showNow()
        settings.inPage = true
        settings.opened = true
    }

    func open(_ item: Item) {
        guard item.detailsTarget != nil else { return }
        Dev.mark("open")
        push(DetailsModel(item: item, app: self))
    }

    /// a title page is first made off the right edge, then it slides in. making it takes a few frames
    /// (~80 ms on a 13 pro): inside the slide they were a jump at its start
    var entering = false
    @ObservationIgnored private var popping = false
    private static let stackSpring = Animation.spring(response: 0.42, dampingFraction: 0.94)
    func push(_ d: DetailsModel) {
        finishPop()
        guard AppModel.slides else { detailStack.append(d); return }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { entering = true; detailStack.append(d) }
        Task { @MainActor [weak self] in
            // runs after the frame that made the page
            try? await Task.sleep(for: .milliseconds(1))
            guard let self, self.entering else { return }
            Frames.shared.boost()
            self.stackMoved(push: true)
            Dev.mark("slide")
            withAnimation(AppModel.stackSpring) { self.entering = false }
        }
    }

    func back() {
        // the more info page over a title goes first
        if let d = detailStack.last, d.trailerOn { d.closeTrailer(); return }
        if let d = detailStack.last, d.infoOpen { d.closeInfo(); return }
        finishPop()
        // upright: a settings section goes back to the list, a row's list to its row
        if layerUp { closeLayer(); return }
        guard !detailStack.isEmpty else { navFocused = true; return }
        guard AppModel.slides, !entering else { pop(); return }
        // out it slides first, then it goes (taking it apart costs frames too, off screen they don't show)
        Dev.mark("back")
        popping = true
        popGen += 1
        let gen = popGen
        leaving = detailStack.last
        // what shows under it (the bar, the page below) is made a frame ahead too
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { backDrag = 0.5 }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1))
            guard let self, self.popGen == gen else { return }
            Frames.shared.boost()
            Dev.mark("slide")
            withAnimation(.spring(response: 0.38, dampingFraction: 1), completionCriteria: .removed) { self.backDrag = self.size.width } completion: { [weak self] in
                if self?.popGen == gen { self?.finishPop() }
            }
        }
    }

    @ObservationIgnored private var popGen = 0
    @ObservationIgnored private weak var leaving: DetailsModel?
    /// a page still sliding out goes at once when something else starts (a tap, another back): it
    /// mustn't come back over the screen or eat the key
    private func finishPop() {
        guard popping else { return }
        popping = false
        popGen += 1
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { if let leaving { pop(leaving) }; backDrag = 0 }
        leaving = nil
    }

    /// the top title page, or the one that was sliding out (something may have been opened meanwhile)
    private func pop(_ d: DetailsModel? = nil) {
        guard let i = d.map({ d in detailStack.lastIndex { $0 === d } }) ?? detailStack.indices.last else { return }
        Dev.mark("popped")
        detailStack.remove(at: i)
        detailStack.last?.refresh()
    }

    // ---- playback: the finder looks for the best source unless one was picked
    var playTarget: PlayTarget?

    /// the next ranked sources when the first one doesn't play (one more try, then the problem popup)
    @ObservationIgnored var fallbacks: [[String: Any]] = []
    @ObservationIgnored var retried = false
    /// this source was chosen in the list: a failure asks, never moves on by itself
    @ObservationIgnored var handPicked = false
    /// whole lists asked again after every runner-up failed
    @ObservationIgnored var autoTries = 0

    func play(_ t: PlayTarget, stream: [String: Any]? = nil) {
        removals["\(t.kind):\(t.tmdb)"] = nil
        playTarget = t
        retried = false
        autoTries = 0
        fallbacks = []
        let f = FinderModel(target: t)
        finder = f
        if let stream { begin(stream, picked: true); return }
        findBest(t, f)
    }

    private func findBest(_ t: PlayTarget, _ f: FinderModel) {
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            if finder === f { f.shown = true }
        }
        Task {
            let req = "auto-\(Int(Date().timeIntervalSince1970 * 1000))"
            let data = try? await Core.shared.raw("streams.list", t.args(req: req))
            guard finder === f else { return }
            let o = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            // another title's file, a reported one or one that just failed never plays by itself
            let list = ((o?["streams"] as? [[String: Any]]) ?? []).filter { $0["offTitle"] as? Bool != true && $0["broken"] as? Bool != true }
            guard let first = list.first else {
                finder = nil
                // asked again after a source that didn't play: the player is up under it
                if playing, player.state != .playing { stopPlayback() }
                problem(.noSources, known: (o?["done"] as? Bool) == true ? data : nil)
                return
            }
            fallbacks = Array(list.dropFirst().prefix(5))
            begin(first)
        }
    }

    /// picked: chosen by hand in the sources list (the core keeps it as the title's file right away)
    private func begin(_ stream: [String: Any], picked: Bool = false) {
        guard let t = playTarget else { return }
        handPicked = picked
        finder?.starting(stream, again: retried && !picked)
        playing = true
        watchStart(stream)
        Task { await player.play(t, stream: stream, picked: picked) }
    }

    /// a torrent that's awaited: it starts, or the video ran dry
    var torrentWait: TorrentWait?
    /// enough of waiting for this one: the next ranked one, or the list to pick from
    func skipSource() {
        guard let t = playTarget else { return }
        if fallbacks.isEmpty { cancelFind(); openSources(t); return }
        retried = true
        begin(fallbacks.removeFirst())
    }

    @ObservationIgnored var startWatch: Task<Void, Never>?
    /// a source that never starts: on to the next (qml startTimer). a torrent first finds people; a file here waits
    func watchStart(_ stream: [String: Any]) {
        startWatch?.cancel()
        torrentWait = nil
        guard stream["local"] as? Bool != true else { return }
        // what's missing comes as null, not nil
        let own = !(stream["url"] is String), torrent = own && stream["infoHash"] is String
        // a torrent says itself when it's no use waiting, this is only in case it can't. usenet: the nzb and
        // every volume's first part come before the video
        let secs = torrent ? 200.0 : own && stream["packed"] is [String: Any] ? 75.0 : stream["cached"] as? Bool == true ? 15.0 : 25.0
        startWatch = Task { [weak self] in
            if torrent {
                let end = Date().addingTimeInterval(secs)
                while Date() < end {
                    try? await Task.sleep(for: .seconds(1))
                    let w = await TorrentWait.now()
                    guard !Task.isCancelled, let self, self.player.state == .opening else { return }
                    self.torrentWait = w
                    if w?.giveUp == true { break }
                }
            } else {
                try? await Task.sleep(for: .seconds(secs))
            }
            guard !Task.isCancelled, let self, self.player.state == .opening else { return }
            self.finder?.timedOut()
            self.playFailed("no start", say: L("That source took too long, trying another"))
        }
    }

    /// the next episode the core found, straight on with its stream (no finder, no countdown)
    func playNext() {
        guard let n = player.next, let stream = n.raw["stream"] as? [String: Any], let cur = playTarget else { return }
        let t = PlayTarget(kind: "show", tmdb: (n.raw["tmdb"] as? NSNumber)?.intValue ?? cur.tmdb, season: n.season,
                           episode: n.episode, title: cur.title, episodeTitle: n.title, start: 0)
        playTarget = t
        fallbacks = []
        retried = false
        handPicked = false
        autoTries = 0
        watchStart(stream)
        Task { await player.play(t, stream: stream) }
    }

    /// it wasn't starting: the same title in a lower quality until the app quits
    func playLower() {
        guard let t = playTarget, let f = finder, f.slow, let level = f.lower else { return }
        startWatch?.cancel()
        if playing { player.stop() }
        fallbacks = []
        retried = false
        handPicked = false
        autoTries = 0
        withAnimation(.easeOut(duration: 0.3)) { f.fresh() }
        Task {
            let ok = (try? await Core.shared.raw("quality.session", ["id": level])) != nil
            guard finder === f else { return }
            if ok { toast(L("%1 until you quit · Settings › Quality changes it for good", Quality.name(level))) }
            findBest(t, f)
        }
    }

    func cancelFind() {
        startWatch?.cancel()
        finder = nil
        if playing { player.stop(); playing = false }
    }

    func openSources(_ t: PlayTarget, known: Data? = nil) {
        #if os(iOS)
        Frames.shared.boost()
        #endif
        let m = SourcesModel(target: t, known: known)
        guard known != nil else { sources = m; return }
        Task { await m.ready(); sources = m }
    }

    /// the player said no: one of the next ranked sources once, then the popup
    /// the next ranked one, else the popup
    #if os(macOS)
    /// a trailer in the player when yt-dlp is installed; false = the caller plays it its other way.
    /// then: after it played to its end (a show nobody started: its first episode). otherwise: yt-dlp
    /// found nothing (the in-app web player then)
    @ObservationIgnored private var trailerThen: (() -> Void)?
    @ObservationIgnored private var trailerElse: (() -> Void)?
    func playTrailer(_ url: String, title: String, target: PlayTarget, then: (() -> Void)?, otherwise: @escaping () -> Void) -> Bool {
        guard MPVPlayer.ytdlp != nil else { return false }
        startWatch?.cancel()
        playTarget = target
        fallbacks = []
        trailerThen = then
        trailerElse = otherwise
        let f = FinderModel(target: target)
        f.trailer = true
        f.status = L("Starting the trailer")
        f.shown = true
        finder = f
        playing = true
        let screen = NSScreen.main.map { $0.frame.height * $0.backingScaleFactor } ?? 1080
        Task {
            if await player.playTrailer(url: url, title: title, height: screen >= 1440 ? 2160 : 1080) { return }
            trailerFailed()
        }
        return true
    }
    func trailerFailed() {
        let otherwise = trailerElse
        trailerThen = nil
        trailerElse = nil
        stopPlayback()
        otherwise?()
    }
    /// played to its end
    func trailerDone() {
        let then = trailerThen
        trailerThen = nil
        trailerElse = nil
        stopPlayback()
        then?()
    }
    #endif

    func playFailed(_ why: String, say: String = L("That source didn't play, trying another")) {
        #if os(macOS)
        if player.trailer { trailerFailed(); return }
        #endif
        startWatch?.cancel()
        // the next ranked one, a fresh list when they ran out (what failed is marked by then), else the
        // popup. quiet while the finder is up: it says what it tries
        if !fallbacks.isEmpty {
            retried = true
            if finder == nil { toast(say) }
            begin(fallbacks.removeFirst())
            return
        }
        if !handPicked, autoTries < 2, Net.shared.online, let t = playTarget {
            autoTries += 1
            retried = true
            let f = finder ?? FinderModel(target: t)
            finder = f
            f.shown = true
            findBest(t, f)
            return
        }
        stopPlayback()
        problem(.failed, raw: why)
    }

    enum Problem { case offline, noSources, failed, noneLeft }

    /// a playback problem, said in a popup (qml playProblem): what happened and the way on from it
    func problem(_ kind: Problem, raw: String = "", known: Data? = nil) {
        let t = playTarget
        let k = kind != .noneLeft && !Net.shared.online ? .offline : kind
        let why = raw.lowercased()
        switch k {
        case .offline:
            confirm = ConfirmModel(title: L("You're offline"), detail: L("Noonix TV can't reach the internet right now. Check the connection, then try again."),
                                   symbol: "wifi.slash", suggestYes: true, ok: L("Try again"), cancel: L("Close"), yes: { [weak self] in if let t { self?.play(t) } })
        case .noSources:
            confirm = ConfirmModel(title: L("No sources found"), detail: L("None of your sources has this one right now. New releases often show up a little later."),
                                   symbol: "magnifyingglass", suggestYes: true, ok: L("Show sources"), cancel: L("Close"), yes: { [weak self] in if let t { self?.openSources(t, known: known) } })
        case .noneLeft:
            confirm = ConfirmModel(title: L("No other source left"), detail: L("Every other source for this one was tried already. Pick one from the full list, or keep watching this one."),
                                   symbol: "list.bullet", suggestYes: true, ok: L("Show sources"), cancel: L("Keep watching"), yes: { [weak self] in
                                       guard let self, let t else { return }
                                       // the list lives under the player
                                       if self.playing { self.stopPlayback() }
                                       self.openSources(t)
                                   })
        case .failed:
            let detail = ["format", "nothing to play", "no audio or video"].contains(where: why.contains)
                ? L("This file is in a format that can't be played here. Another source usually works.")
                : ["output", "decod"].contains(where: why.contains)
                ? L("This device couldn't play the picture or sound of this file. Another source usually works.")
                : ["torrent", "peer"].contains(where: why.contains)
                ? L("Nobody is sharing this torrent right now. Another source usually works.")
                : why == "no start"
                ? L("Nothing started in time. Your connection might be the issue: try another network, or a lower quality in Settings › Quality.")
                : L("The source stopped answering or its link ran out. Another source usually works.")
            confirm = ConfirmModel(title: L("Couldn't play this"), detail: detail, symbol: "exclamationmark.triangle", suggestYes: true, ok: L("Pick another source"), cancel: L("Close"),
                                   yes: { [weak self] in if let t { self?.openSources(t) } })
        }
    }

    func stopPlayback() {
        startWatch?.cancel()
        Osd.shared?.picker = nil
        Osd.shared?.match = nil
        player.stop()
        playing = false
        finder = nil
        for r in rails.values { r.refreshPersonal() }
        detailStack.last?.reload()
    }

    // ---- the wheel: scrolling away from a card's options closes them; home and titles move in pixels
    private var wheelPage: PageScroll? {
        if let d = detailStack.last { return d.scroll }
        if page == .library { return library.grid.scroll }
        // search: its rows scroll sideways by themselves
        if page == .search { return nil }
        return rails[page]?.scroll
    }
    /// nothing over the page
    var pageOnTop: Bool {
        splash == nil && !entry.isOpen && help == nil && folderPicker == nil && extSheet == nil && profileSheet == nil
            && profileEdit == nil && trakt == nil && traktChoice == nil && site == nil && setup == nil && picker == nil && exitChoice == nil && confirm == nil && !playing
            && finder == nil && sources == nil && menu == nil
    }
    #if os(macOS)
    /// a two finger swipe to the right on a trackpad: 0 idle, 1 deciding its way, 2 pulling the title page,
    /// 3 eating the coast after it
    @ObservationIgnored private var pull = 0
    @ObservationIgnored private var pullLast: CGFloat = 0
    private func trackpadBack(_ e: NSEvent) -> Bool {
        guard AppModel.slides, e.hasPreciseScrollingDeltas else { return false }
        if pull == 3 {
            if e.momentumPhase != [] { if e.momentumPhase.contains(.ended) { pull = 0 }; return true }
            pull = 0
        }
        let dx = e.isDirectionInvertedFromDevice ? e.scrollingDeltaX : -e.scrollingDeltaX
        if e.phase.contains(.began) { pull = canPullBack ? 1 : 0; return false }
        switch pull {
        case 1:
            guard e.phase.contains(.changed), dx != 0 || e.scrollingDeltaY != 0 else { return false }
            // sideways and to the right: it's ours; anything else scrolls as before
            if abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) * 1.5, dx > 0 { pull = 2; backDrag = dx; pullLast = dx; return true }
            pull = 0
            return false
        case 2:
            if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
                pull = 3
                endPull(commit: backDrag > size.width * 0.3 || pullLast > 18)
            } else {
                backDrag = max(0, backDrag + dx)
                pullLast = dx
            }
            return true
        default:
            return false
        }
    }

    func wheel(_ e: NSEvent) -> Bool {
        if trackpadBack(e) { return true }
        if let m = menu { if m.scrolls { return false }; menu = nil; return true }
        if pageOnTop, let p = Input.plot { p.wheel(e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas, u: u); return true }
        guard pageOnTop, let s = wheelPage else { return false }
        s.wheel(e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas, u: u)
        return true
    }
    #else
    /// where the finger went down (search: the grid or the column beside it)
    @ObservationIgnored var touchX: CGFloat = 0
    /// a finger dragging the page up or down by dy points (true: a page took it)
    func drag(_ dy: CGFloat) -> Bool {
        // the card menu's rows scroll by themselves when they don't fit: a drag stays theirs
        if let m = menu { if !m.scrolls { menu = nil }; return true }
        guard pageOnTop, let s = wheelPage else { return false }
        s.wheel(dy, precise: true, u: u)
        return true
    }
    /// the finger let go at this speed (points a second): the page coasts on
    func fling(_ v: CGFloat) {
        guard pageOnTop, let s = wheelPage else { return }
        s.fling(v)
    }
    #endif
    /// over the video the wheel is still the arrows; a track list scrolls by itself
    var wheelSteps: Bool { playing && Osd.shared?.picker == nil }
    /// a key after the mouse: the selection if it's still in view, else the first thing in view; the
    /// page stays and follows. true: nothing was showing, the key only brought the selection back
    func leaveMouse() -> Bool {
        guard pageOnTop else { return false }
        if let d = detailStack.last { return d.leaveMouse() }
        if page == .library { return library.grid.head ? false : library.grid.leaveMouse(!navFocused) }
        if page == .search { return !navFocused && ["rows", "grid"].contains(search.zone) && !PointerMode.shared.onCard }
        return rails[page]?.leaveMouse(!navFocused) ?? false
    }

    // ---- keys
    func key(_ k: Key) -> Bool {
        if dataError != nil {
            if k == .ok || k == .back { Platform.quit() }
            return true
        }
        // the splash takes every key: straight to its way out
        if let s = splash { s.skip(); return true }
        // the cards over everything first: a key, a profile, the trakt code
        if entry.isOpen { return entry.key(k) }
        // a question is over whatever asked it
        if confirm != nil {
            confirmKey(k)
            return true
        }
        if let b = bindSheet { b.key(k, app: self); return true }
        if let c = choices { c.key(k, app: self); return true }
        if let s = speed { s.key(k, app: self); return true }
        if let h = help { h.key(k, app: self); return true }
        if let f = folderPicker { f.key(k, app: self); return true }
        if let e = extSheet { e.key(k, app: self); return true }
        if let p = profileSheet { p.key(k, app: self); return true }
        if let p = profileEdit { return p.key(k) }
        if let t = traktChoice { t.key(k, app: self); return true }
        if trakt != nil {
            if k == .back { closeTrakt(false) }
            return true
        }
        if let s = site {
            s.key(k, app: self)
            return true
        }
        if let w = whatsNew {
            w.key(k, app: self)
            return true
        }
        if let s = setup {
            picker = nil
            return s.key(k, app: self)
        }
        if let p = picker {
            p.key(k, app: self)
            return true
        }
        if exitChoice != nil {
            exitKey(k)
            return true
        }
        // menu = the toast's undo first
        if k == .menu, !playing, triggerToast() { return true }
        if let m = menu {
            m.key(k, app: self)
            return true
        }
        if playing && tipChoice != nil { tipKey(k); return true }
        if playing && finder == nil { return Osd.shared?.key(k) ?? false }
        if wakes(k) { return true }
        if (k == .rw || k == .ff), padTurn(k == .ff ? 1 : -1) { return true }
        if k == .playPause, finder == nil, sources == nil, playFocused() { return true }
        if k == .pageUp || k == .pageDown, finder == nil, skip((k == .pageUp) == (inputKind == "pad") ? 1 : -1) { return true }
        if k.media { return true }
        // home (the guide button, h): the home page from wherever the pages are
        if k == .home {
            if finder == nil, sources == nil { detailStack.removeAll(); choose(.home) }
            return true
        }
        if finder != nil {
            switch k {
            case .back: cancelFind()
            case .up, .left: finder?.step(-1, canSkip: finderSkips)
            case .down, .right: finder?.step(1, canSkip: finderSkips)
            case .ok: if finder?.onBack == true { cancelFind() } else if finder?.onSkip(finderSkips) == true { skipSource() } else { playLower() }
            default: break
            }
            return true
        }
        if let s = sources {
            if k == .back { sources = nil; return true }
            if let pick = s.key(k, app: self) { sources = nil; play(s.target, stream: pick) }
            return true
        }
        if let d = detailStack.last {
            if k == .back { back(); return true }
            d.key(k)
            return true
        }
        if k == .back, layerUp { back(); return true }
        if navFocused { return navKey(k) }
        return pageKey(k)
    }

    /// a key on a page that went on by itself: it only brings the selection back
    private func wakes(_ k: Key) -> Bool {
        guard finder == nil, sources == nil, detailStack.isEmpty, let r = rails[page] else { return false }
        r.keyed += 1
        let slept = r.resting && r.roaming
        if r.resting { r.resting = false }
        return slept && k != .back && k != .home
    }

    /// a pad's shoulder buttons: the tab beside, on a title page the season beside, in the sources the next addon
    private func padTurn(_ d: Int) -> Bool {
        guard inputKind == "pad", finder == nil else { return false }
        if let s = sources { s.turnChip(d); return true }
        if let t = detailStack.last { if !t.infoOpen { t.stepSeason(d, first: true) }; return true }
        let tabs: [Page] = upright ? [.home, .movies, .shows, .library, .search] : Page.allCases
        if let i = tabs.firstIndex(of: page), let to = tabs[safe: i + d] {
            Dev.mark("page " + to.rawValue)
            choose(to)
        }
        return true
    }
    /// play on a card: a show's page opens and plays its next episode once it knows it
    private func playFocused() -> Bool {
        if let d = detailStack.last {
            if d.infoOpen || d.trailerOn { return false }
            if d.zone == .episodes { d.playEpisode(d.episodeIndex) } else if d.zone == .more, let it = d.more.current { playItem(it) } else { d.act(.play) }
            return true
        }
        guard !navFocused, let it = focusedItem else { return false }
        if undoRemoval(it) { return true }
        playItem(it)
        return true
    }
    func playItem(_ it: Item) {
        if it.kind != "show" { playOn(it); return }
        open(it)
        detailStack.last?.act(.play)
    }
    /// page up / down (a pad's triggers) in a row or a grid: by a screen of cards at once
    private func skip(_ d: Int) -> Bool {
        func by(_ row: RowModel, wide: Bool) {
            let n = max(1, Int((size.width - Theme.margin(u)) / ((wide ? 444 : 248) * u)) - 1)
            row.index = max(0, min(row.items.count - 1, row.index + d * n))
        }
        func by(_ g: GridModel) -> Bool {
            guard !g.head || page == .search, !g.items.isEmpty else { return false }
            g.index = max(0, min(g.items.count - 1, g.index + d * 2 * max(1, g.columns)))
            return true
        }
        if let s = sources { s.zone = .list; s.index = max(0, min(s.shown.count - 1, s.index + d * 5)); return true }
        if let t = detailStack.last {
            guard !t.infoOpen else { return false }
            if t.zone == .episodes, let n = t.season?.episodes.count { t.episodeIndex = max(0, min(n - 1, t.episodeIndex + d * 3)); return true }
            if t.zone == .more { by(t.more, wide: false); return true }
            return false
        }
        guard !navFocused else { return false }
        switch page {
        case .home, .movies, .shows:
            guard let r = rails[page], !r.onInfo, let row = r.focusedRow else { return false }
            by(row, wide: row.row.style != "poster")
            return true
        case .library: return by(library.grid)
        case .search:
            if search.zone == "grid" { return by(search.grid) }
            guard search.zone == "rows" else { return false }
            by(search.lastRow == 0 ? search.shows : search.movies, wide: false)
            return true
        case .settings: return false
        }
    }

    /// what the keys are on
    private var focusedItem: Item? {
        switch page {
        case .home, .movies, .shows:
            guard let r = rails[page] else { return nil }
            return r.onInfo ? r.onScreen : r.focusedRow?.current
        case .library: return library.grid.head || library.section == "files" ? nil : library.grid.items[safe: library.grid.index]
        case .search:
            return search.zone == "rows" ? (search.lastRow == 0 ? search.shows : search.movies).current : search.zone == "grid" ? search.grid.items[safe: search.grid.index] : nil
        case .settings: return nil
        }
    }

    /// back with nothing left: the mac asks first; apple tv goes home like any app (no asking);
    /// an iphone or ipad has no leaving of its own (the system's swipe home does it)
    private func leave() {
        #if os(macOS)
        exitChoice = 1
        #elseif os(tvOS)
        Platform.quit()
        #endif
    }

    private func navKey(_ k: Key) -> Bool {
        let tabs = Page.allCases
        if navIndex < 0 {
            switch k {
            case .right: navIndex = 0; choose(tabs[0])
            case .ok: openPicker()
            case .down: navIndex = Page.allCases.firstIndex(of: page) ?? 1; navFocused = false
            case .back: if page != .home { choose(.home) } else { leave() }
            default: break
            }
            return true
        }
        switch k {
        case .left where navIndex == 0 && currentProfile != nil:
            navIndex = -1
        case .left where navIndex > 0:
            navIndex -= 1
            choose(tabs[navIndex])
        case .right where navIndex < tabs.count - 1:
            navIndex += 1
            choose(tabs[navIndex])
        case .down, .ok:
            navFocused = false
        case .back:
            // back on the bar: home first, then leave?
            if page != .home { choose(.home) } else { leave() }
        default:
            return true
        }
        return true
    }

    private func pageKey(_ k: Key) -> Bool {
        switch page {
        case .home, .movies, .shows:
            if let r = rails[page], r.onInfo { return infoKey(k, r) }
            guard let r = rails[page], let row = r.focusedRow else {
                if k == .up || k == .back { navFocused = true }
                return true
            }
            switch k {
            case .up: if r.current > 0 { r.move(-1) } else if r.hero != nil { r.onInfo = true } else { navFocused = true }
            case .down: r.move(1)
            case .left: row.index = max(0, row.index - 1)
            case .right: row.index = min(max(0, row.items.count - 1), row.index + 1)
            case .ok: if let it = row.current { activate(row, it) }
            case .menu:
                if let it = row.current, !(Rails.undoable.contains(row.id) && undoRemoval(it)) {
                    menu = CardMenu(item: it, row: row, at: focusedArt)
                }
            case .back: navFocused = true
            default: return false
            }
        case .library:
            if !library.key(k, app: self) { navFocused = true }
        case .search:
            if !search.key(k, app: self) { navFocused = true }
        case .settings:
            if !settings.key(k, app: self) { navFocused = true }
        }
        return true
    }

    /// the hero's details button: on the way up to the bar (from the bar down the keys go straight to the rows)
    private func infoKey(_ k: Key, _ r: Rails) -> Bool {
        switch k {
        case .up, .back: r.onInfo = false; navFocused = true
        case .down: r.onInfo = false
        case .left: r.turn(-1)
        case .right: r.turn(1)
        case .ok: if let it = r.onScreen { open(it) }
        default: return false
        }
        return true
    }
}

/// a grid of posters (library, search) with a focused cell
@MainActor @Observable
final class GridModel {
    var items: [Item] = []
    var index = 0
    var columns = 6
    /// a library tab's list ("": search's)
    let section: String
    // library: the tabs above the grid have the focus
    var head = true
    /// answered once (empty or not): showing it again never brings placeholders
    var loaded = false
    /// it couldn't be loaded, and there's nothing from before
    var failed = false
    /// the wheel on the grid (rowsTop: a line's height, height: the grid's)
    let scroll = PageScroll()

    init(_ section: String = "") { self.section = section }

    /// (a library tab) what it held shows on until the answer is in
    func load() async {
        gen += 1
        let mine = gen
        let got = (try? await Core.shared.call("library.list", ["section": section], as: LibraryList.self))?.items
        guard mine == gen else { return }
        if failed != (got == nil && !loaded) { failed.toggle() }
        guard let got else { return }
        if got != items { items = got }
        index = min(index, max(0, items.count - 1))
        if items.isEmpty { head = true }
        loaded = true
    }
    @ObservationIgnored private var gen = 0
    func clear() { gen += 1; items = []; index = 0; loaded = false; failed = false; head = true; scroll.y = nil }

    /// the history counts a cleared title down like the rows do (ok or a click keeps it)
    var counts: Bool { section == "history" }
    @MainActor func activate(_ i: Int, app: AppModel) {
        guard let it = items[safe: i] else { return }
        if counts, app.undoRemoval(it) { return }
        app.open(it)
    }

    /// gone from the watchlist before the answer. history keeps what was watched
    func removeLocal(_ it: Item) {
        guard section == "watchlist" else { return }
        items.removeAll { $0.id == it.id }
        index = min(index, max(0, items.count - 1))
        if items.isEmpty { head = true }
    }

    func leaveMouse(_ active: Bool) -> Bool {
        guard let y = scroll.y else { return active && !PointerMode.shared.onCard }
        let cols = max(1, columns), h = scroll.rowsTop
        let mid = CGFloat(index / cols) * h + h / 2
        let seen = mid >= y && mid <= y + scroll.height
        if !seen { index = min(max(0, items.count - 1), Int((y / max(1, h)).rounded(.up)) * cols + index % cols) }
        withAnimation(Theme.slide) { scroll.y = nil }
        return active && (!seen || !PointerMode.shared.onCard)
    }

    /// false: up from the first line or back (the owner takes the focus)
    func key(_ k: Key, app: AppModel) -> Bool {
        switch k {
        case .up:
            if index < columns { return false }
            index -= columns
        case .down: index = min(max(0, items.count - 1), index + columns)
        case .left: index = max(0, index - 1)
        case .right: index = min(max(0, items.count - 1), index + 1)
        case .ok: activate(index, app: app)
        case .menu: if items.indices.contains(index) { app.menu = CardMenu(item: items[index], row: nil, at: app.focusedArt) }
        case .back: return false
        default: break
        }
        return true
    }
}

/// search (qml Search): results on the left, a right column with the query, suggestions and the
/// glass keyboard; the focus is in one of three zones
@MainActor @Observable
final class SearchModel {
    /// small screens: the one sideways row shows all, shows or movies (the pill beside the field)
    var kind = "all" {
        didSet { if kind != oldValue { grid.index = 0; regrid() } }
    }
    var query = "" {
        // busy from the first letter: the wait isn't "no results"
        didSet {
            if query != oldValue { busy = typing }
            // a new search starts on all; back from a title keeps the pick
            if query.trimmingCharacters(in: .whitespaces).isEmpty { kind = "all" }
        }
    }
    var typing: Bool { query.trimmingCharacters(in: .whitespaces).count > 1 }
    var busy = false
    /// keys | suggestions (the terminal's column) | field | chips | rows | grid (one squeezed row)
    var zone = "keys"
    var suggestion = 0
    var chip = 0
    /// how search is typed is picked as the tab opens (InputMode): the glass keyboard for a remote or a
    /// pad, the field for a real keyboard and the mouse, the system's keyboard for a finger. a remote or
    /// pad taking over brings the glass keyboard up; nothing takes it away while here
    var osk = false
    /// a finger types with the system's keyboard (picked on entry, or a tap on the field)
    var ime = false
    /// bumped: the field takes the focus, the caret at the end
    var fieldFocus = 0
    /// the row the focus was in: 0 shows, 1 movies
    var lastRow = 0
    var trending: [Item] = []
    /// popular answered (placeholder rows until then)
    var popularKnown = false
    let shows = RowModel(Row(id: "search-shows", title: "", style: "poster"))
    let movies = RowModel(Row(id: "search-movies", title: "", style: "poster"))
    /// a docked phone keyboard leaves room for one sideways row of both
    let grid = GridModel()
    let kb = KeyboardModel()
    @ObservationIgnored private var popShows: [Item] = []
    @ObservationIgnored private var popMovies: [Item] = []
    /// up out of the page (into the top bar)
    @ObservationIgnored var upFromTop: () -> Void = {}
    /// the touch path: bring up the phone's keyboard
    @ObservationIgnored var imeOpen: () -> Void = {}
    /// the suggestion chips are showing (no column, something to suggest, or skeletons while it comes)
    var chipsShown: Bool { !osk && (!suggestions.isEmpty || suggestionsLoading) }
    /// trending answered (the suggestions before typing)
    var trendingKnown = false
    var suggestionsLoading: Bool { !typing && !trendingKnown && Net.shared.online }

    init() {
        kb.enterLabel = L("search")
        kb.typed = { [weak self] t in self?.query += t }
        kb.special = { [weak self] n in
            guard let self else { return }
            switch n {
            case "backspace": if !query.isEmpty { query.removeLast() }
            case "clear": query = ""
            case "enter": _ = focusRows(0)
            default: break
            }
        }
        kb.leave = { [weak self] d in
            guard let self else { return }
            if d == "up" {
                if !suggestions.isEmpty { zone = "suggestions"; suggestion = suggestions.count - 1 } else { upFromTop() }
            } else if d == "left" {
                _ = focusRows(1)
            }
        }
    }

    /// the core's completions for what's typed (keyless)
    var suggested: [String] = []

    /// up to six titles: trending before typing, then what the core says completes the query
    var suggestions: [String] {
        var out: [String] = []
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        for t in typing ? suggested : trending.compactMap(\.title) {
            guard out.count < 6 else { break }
            if !out.contains(t), t.lowercased() != q { out.append(t) }
        }
        return out
    }

    func pickKeyboard() {
        kb.enterLabel = L("search")
        let m = InputMode.pick()
        ime = m == "ime"
        setOsk(m == "osk")
    }
    /// a remote or a pad took over: the glass keyboard comes up (and stays)
    func remoteTookOver() {
        guard !osk else { return }
        if ime { ime = false; Platform.hideKeyboard() }
        setOsk(true)
    }
    func setOsk(_ on: Bool) {
        // apple tv: always ours (a keyboard types into it too; the system's takes the whole screen)
        let on = on || Platform.tv
        guard on != osk else { return }
        osk = on
        if on, ["field", "chips"].contains(zone) { zone = "keys" } else if !on, ["keys", "suggestions"].contains(zone) { focusField() }
    }

    func focusField() {
        zone = "field"
        #if !os(macOS)
        imeOpen()
        #else
        fieldFocus += 1
        #endif
    }

    /// the rows: the one the focus was in, or the first that has titles. false: nothing to go to
    @discardableResult
    func focusRows(_ which: Int? = nil) -> Bool {
        if squeezed {
            guard !grid.items.isEmpty else { return false }
            zone = "grid"
            return true
        }
        var r = which ?? lastRow
        if r == 1 && movies.items.isEmpty { r = 0 }
        if r == 0 && shows.items.isEmpty { r = 1 }
        guard !(r == 0 ? shows : movies).items.isEmpty else { return false }
        zone = "rows"
        lastRow = r
        return true
    }
    /// back in the results: typing again first (a remote alone had no short way there), then the bar
    private func backToTyping() -> Bool {
        if Theme.touch { return false }
        if osk { zone = "keys" } else { focusField() }
        return true
    }
    /// a docked phone keyboard leaves less than two rows (the view says)
    @ObservationIgnored var squeezed = false

    /// up out of the results: the chips, the field, or the bar (the keyboard column is to the right)
    private func upFromRows() -> Bool {
        // the glass keyboard: up goes back to typing (the bar is up from its top row)
        if osk { zone = "keys"; return true }
        if chipsShown && !Theme.touch { zone = "chips" } else { focusField() }
        return true
    }

    /// the page before typing: popular shows + movies and the trending suggestions, all asked at once.
    /// nothing came while offline: it stays unknown, and coming back online asks again
    func popular() async {
        async let ps = popularKnown ? nil : try? Core.shared.call("home.row", ["id": "popular-tv"], as: [Item].self)
        async let pm = popularKnown ? nil : try? Core.shared.call("home.row", ["id": "popular-movie"], as: [Item].self)
        async let tr = trendingKnown ? nil : try? Core.shared.call("home.row", ["id": "trending-tv"], as: [Item].self)
        let (s, m, t) = await (ps, pm, tr)
        if !popularKnown, s != nil || m != nil || Net.shared.online {
            popShows = s ?? []
            popMovies = m ?? []
            popularKnown = true
        }
        if !trendingKnown, t != nil || Net.shared.online {
            trending = t ?? []
            trendingKnown = true
        }
        if !typing { show(popShows, popMovies) }
    }

    private func regrid() {
        grid.items = kind == "show" ? shows.items : kind == "movie" ? movies.items : shows.items + movies.items
    }

    private func show(_ s: [Item], _ m: [Item]) {
        let same = shows.items.map(\.id) == s.map(\.id) && movies.items.map(\.id) == m.map(\.id)
        let loaded = popularKnown || typing
        // the same again (a visit to the page): nothing changes, nothing is laid out again mid-switch
        if same, shows.loaded == loaded, movies.loaded == loaded, !grid.items.isEmpty || s.isEmpty && m.isEmpty { return }
        shows.items = s
        movies.items = m
        shows.loaded = popularKnown || typing
        movies.loaded = shows.loaded
        if !same { shows.index = 0; movies.index = 0; grid.index = 0 }
        regrid()
        // the focus was in a row that went empty
        if zone == "rows", (lastRow == 0 ? s : m).isEmpty, !focusRows() { zone = osk ? "keys" : "field" }
    }

    func run() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count > 1 else { show(popShows, popMovies); suggested = []; busy = false; return }
        busy = true
        Task {
            let got = (try? await Core.shared.call("tmdb.suggest", ["query": q], as: [String].self)) ?? []
            if q == query.trimmingCharacters(in: .whitespaces) { suggested = got }
        }
        let found = (try? await Core.shared.call("tmdb.search", ["query": q], as: [Item].self)) ?? []
        if q == query.trimmingCharacters(in: .whitespaces) {
            show(found.filter { !$0.isMovie }, found.filter(\.isMovie))
            busy = false
        }
    }

    /// a real keyboard while the field doesn't have it (the bar, a row, the terminal's keys)
    func typed(_ t: Typed) {
        switch t {
        case .text(let s):
            query += s
            if osk { zone = "keys" } else { focusField() }
        case .erase: if !query.isEmpty { query.removeLast() }
        case .submit: Platform.hideKeyboard(); focusRows(0)
        }
    }

    /// the zones (qml Search); false = up into the top bar
    func key(_ k: Key, app: AppModel) -> Bool {
        // the key that brought a remote or a pad only shows the glass keyboard
        if !osk, InputMode.remote { remoteTookOver(); return true }
        switch zone {
        case "suggestions":
            let n = suggestions.count
            if n == 0 { zone = "keys"; return kb.key(k) }
            switch k {
            case .up: if suggestion > 0 { suggestion -= 1 } else { return false }
            case .down:
                if suggestion < n - 1 { suggestion += 1 } else { zone = "keys"; kb.enterAt("top", 0.5) }
            case .left: focusRows()
            case .ok: if let t = suggestions[safe: suggestion] { query = t }
            case .back: return false
            default: break
            }
            return true
        case "field":
            switch k {
            case .up, .back: return false
            case .down: if chipsShown && !Theme.touch { zone = "chips" } else { focusRows(0) }
            case .ok: focusRows(0)
            default: break
            }
            return true
        case "chips":
            let n = suggestions.count
            if n == 0 { focusField(); return true }
            chip = min(chip, n - 1)
            switch k {
            case .left: chip = max(0, chip - 1)
            case .right: chip = min(n - 1, chip + 1)
            case .up: focusField()
            case .down: focusRows(0)
            case .ok: if let t = suggestions[safe: chip] { query = t }
            case .back: return false
            default: break
            }
            return true
        case "rows":
            let row = lastRow == 0 ? shows : movies
            switch k {
            case .left: row.index = max(0, row.index - 1)
            case .right:
                if row.index < row.items.count - 1 { row.index += 1 } else if osk { zone = lastRow == 0 && !suggestions.isEmpty ? "suggestions" : "keys" }
            case .up:
                if lastRow == 1, !shows.items.isEmpty { lastRow = 0 } else { return upFromRows() }
            case .down: if lastRow == 0, !movies.items.isEmpty { lastRow = 1 }
            case .ok: if let it = row.current { app.open(it) }
            case .menu: if let it = row.current { app.menu = CardMenu(item: it, row: nil, at: app.focusedArt) }
            case .back: return backToTyping()
            default: break
            }
            return true
        case "grid":
            switch k {
            case .left: grid.index = max(0, grid.index - 1)
            case .right: grid.index = min(max(0, grid.items.count - 1), grid.index + 1)
            case .up: return upFromRows()
            case .ok: if grid.items.indices.contains(grid.index) { app.open(grid.items[grid.index]) }
            case .menu: if grid.items.indices.contains(grid.index) { app.menu = CardMenu(item: grid.items[grid.index], row: nil, at: app.focusedArt) }
            case .back: return backToTyping()
            default: break
            }
            return true
        default:
            if k == .back { return false }
            return kb.key(k)
        }
    }
}

/// what a play button asks the sources for
struct PlayTarget: Identifiable, Hashable {
    var kind: String
    var tmdb: Int
    var season: Int?
    var episode: Int?
    var title: String
    var episodeTitle: String?
    /// seconds; nil = the saved point
    var start: Double?
    var id: String { "\(kind)\(tmdb)-\(season ?? 0)-\(episode ?? 0)" }

    func args(req: String) -> [String: Any] {
        var a: [String: Any] = ["req": req, "kind": kind, "tmdb": tmdb]
        if let season, let episode { a["season"] = season; a["episode"] = episode }
        return a
    }
}
