#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// settings like the tv (qml Settings): sections on the left, the section's lines on the right
@MainActor @Observable
final class SettingsModel {
    struct Line: Identifiable {
        var id: String { act + "|" + label }
        var label: String
        var detail = ""
        var value = ""
        var checkable = false
        var checked = false
        var badge = ""
        var header = false
        /// nothing to do here right now: greyed out
        var dim = false
        var act = ""
        /// "brand": the app's own card at the top of about
        var kind = ""
        /// an sf symbol before the label: what the line does at a glance (sources, profiles)
        var symbol = ""
        /// on the symbol's corner: "plus" adds one, "on" is one in use (qml Toggle.mark)
        var mark = ""
        /// a slider on the right (lo...hi in steps of by): left/right or a drag moves it (qml Toggle.slider)
        var slider = false
        var num = 0, lo = 0, hi = 0, by = 1
        /// a line that keeps its row as the list changes round it (languages), and one that can be dragged
        var key = ""
        var grip = false

        /// "tiles": pictures side by side, left and right go through them (the look section)
        var cells: [Cell] = []
        var across = 1
        var find = ""

        /// each line with its row's id: its own key, else its place
        struct Placed: Identifiable { let i: Int; let line: Line; var id: String { line.place(i) } }
        func place(_ i: Int) -> String { key.isEmpty ? "#\(i)" : key }
        static func placed(_ ls: [Line]) -> [Placed] { ls.enumerated().map { Placed(i: $0, line: $1) } }

        /// the source and profile lines' symbols, by what they do (qml SourcesFlow's symbol)
        static func marked(_ ls: [Line]) -> [Line] {
            ls.map { l in
                guard !l.header else { return l }
                var m = l
                let a = l.act
                // a line that adds one shows a plus; an addon or extension in use a green dot, one off is greyed
                if ["lib:add", "lib:share", "src:url", "src:file"].contains(a) { m.mark = "plus" }
                if a.hasPrefix("ext:") || a.hasPrefix("addon:") {
                    m.mark = l.value == L("Off") ? "" : "on"
                    m.dim = l.value == L("Off")
                }
                guard l.symbol.isEmpty else { return m }
                m.symbol = a == "lib:on" ? "books.vertical"
                    : a.hasPrefix("lib:remove:") || a == "lib:add" ? "folder"
                    : a.hasPrefix("lib:share") ? "externaldrive.connected.to.line.below"
                    : a == "lib:scan" ? "arrow.triangle.2.circlepath"
                    : a.hasPrefix("ext:") ? "puzzlepiece.extension"
                    : a.hasPrefix("addon:") || a == "src:url" ? "globe"
                    : a == "src:file" ? "doc"
                    : a.hasPrefix("cred:") ? "key"
                    : a.hasPrefix("help:") ? "info.circle"
                    : a == "torrents" ? "arrow.down.circle"
                    : a == "tvserver" ? "tv"
                    : a == "tvforget" ? "xmark"
                    : a.hasPrefix("edit:") ? "person"
                    : a == "add" ? "plus" : ""
                return m
            }
        }
    }

    /// a theme or an app icon to pick
    struct Cell { var act = "", label = "", on = false, look: Look?, plate: [UInt32] = [], night = false, pink = false }
    static func tiles(_ cells: [Cell], _ n: Int, _ what: String) -> [Line] {
        let find = what + " " + cells.map(\.label).joined(separator: " ")
        return stride(from: 0, to: cells.count, by: n).map {
            Line(label: "", act: "", kind: "tiles", key: cells[$0].act, cells: Array(cells[$0..<min(cells.count, $0 + n)]), across: n, find: find)
        }
    }
    @MainActor static func themeTiles(_ looks: [Look], _ n: Int) -> [Line] {
        tiles(looks.map { .init(act: "theme:" + $0.id, label: $0.title, on: $0 == Look.now, look: $0) }, n, L("Theme"))
    }
    var col = 0
    /// the home screen's icon follows a moment after the last pick. one that goes with the theme waits until
    /// you're done here: ios says so each time it changes
    @ObservationIgnored private var iconSoon: Task<Void, Never>?
    @ObservationIgnored private var iconLate = false
    private func putIcon(after ms: Int = 0) {
        iconSoon?.cancel()
        iconSoon = Task { [weak self] in
            if ms > 0 { try? await Task.sleep(for: .milliseconds(ms)) }
            guard let self, !Task.isCancelled else { return }
            iconLate = false
            AppIcon.put(appSettings["app_icon"] as? String ?? "")
        }
    }
    func iconDone() { if iconLate { putIcon() } }

    static var sections: [(id: String, name: String, symbol: String)] {
        let all: [(id: String, name: String, symbol: String)] = [("search", L("Search"), "magnifyingglass"), ("sources", L("Sources"), "puzzlepiece.extension"), ("quality", L("Quality"), "tv"), ("accounts", L("Accounts"), "key"), ("profiles", L("Profiles"), "person"),
            ("look", L("Appearance"), "paintpalette"), ("audio", L("Audio"), "speaker.wave.2"), ("subtitles", L("Subtitles"), "captions.bubble"), ("playback", L("Playback"), "play.circle"), ("controls", L("Controls"), "gamecontroller"), ("system", L("System"), "gearshape"), ("about", L("About"), "info.circle")]
        // an iphone or ipad with nothing but a finger: no buttons to set up (a controller, remote or keyboard brings them)
        return Platform.ios && !Platform.tv && !PointerMode.shared.keysSeen ? all.filter { $0.id != "controls" } : all
    }
    /// the first one is search: a visit opens on sources
    static let first = 1
    /// the skip buttons' time: the row says it short, the choices in full (the default marked)
    static func nextLabel(_ n: Int) -> String {
        n == 0 ? L("When the credits start") : n < 0 ? L("%1 s before", String(-n)) : L("%1 s after", String(n))
    }
    static func endLabel(_ n: Int) -> String { L("%1 s before the end", String(n)) }
    /// a slider line moved: the value at once, saved once it rests (qml slide)
    @ObservationIgnored private var slideSave: Task<Void, Never>?
    func slide(_ l: Line, _ v: Int, app: AppModel) {
        let v = max(l.lo, min(l.hi, v))
        switch l.act {
        case "nextsecs": app.nextSecs = v
        case "nextend": app.nextEndSecs = v
        default: return
        }
        slideSave?.cancel()
        slideSave = Task { [weak self, weak app] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let app else { return }
            _ = await self?.json("settings.setApp", ["key": "next_secs", "value": app.nextSecs])
            _ = await self?.json("settings.setApp", ["key": "next_end_secs", "value": app.nextEndSecs])
        }
    }
    static func skipLabel(_ n: Int, full: Bool = false) -> String {
        if n <= 0 { return L("Until the part ends") }
        return !full ? L("%1 s", String(n)) : n == 10 ? L("%1 seconds (default)", String(n)) : L("%1 seconds", String(n))
    }

    /// the section the menu is on, and the one the page shows: the page follows once the menu
    /// rests, out and in (running down the menu doesn't rebuild it per step)
    /// upright: the open section's page (else the list of them)
    var opened = false { didSet { if opened { fold.page = 0 } else { iconDone() } } }
    /// upright: how much of the big name has gone up into the header (0...1), the list's and the open section's
    @MainActor @Observable final class Fold { var list: CGFloat = 0; var page: CGFloat = 0 }
    @ObservationIgnored let fold = Fold()
    var section = SettingsModel.first { didSet { if section != oldValue, !Input.pointing { swapLater() } } }   // under the mouse: on the click
    /// languages turned off since the section opened, the last one first
    private var dropped: [String: [String]] = [:]
    @ObservationIgnored let mover = Reorder()
    private func ordered(_ a: Int, _ b: Int) {
        guard let app = AppModel.current, var p = prefs,
              let m = Langs.moved(lines(app: app), a, b, in: { p[$0] as? [String] ?? [] }) else { return }
        p[m.list] = m.codes
        prefs = p
        Task { _ = await json("sources.setPrefs", p) }
    }
    var shown = SettingsModel.first
    /// what search looks for (SettingsField); a remote's card filters live too
    var query = ""
    /// the mac's field: bumped, it takes the keys
    var fieldFocus = 0
    var searching = false
    @ObservationIgnored private var swapTask: Task<Void, Never>?
    var inPage = false
    var index = 0
    var prefs: [String: Any]?
    var langOptions: [String: Any]?
    var quality: [String: Any]?
    var appSettings: [String: Any] = [:]
    /// what the screen was found to show (display.state)
    var screen: [String: Any] = [:]
    var accounts: [String: Any] = [:]
    var template: [String: Any]?
    var update: [String: Any]?
    var version = ""
    var copied = false
    @ObservationIgnored private var copiedTask: Task<Void, Never>?
    /// the user's own release patterns (preferred, excluded)
    var patterns: [String: Any]?
    var updateState = ""
    /// the page fades out and in when the section changes (qml swap)
    var pageOpacity: Double = 1
    /// bumped when the login item changes (its state lives in the system, not here)
    var loginTick = 0

    private func json(_ m: String, _ a: [String: Any] = [:]) async -> Any? {
        guard let d = try? await Core.shared.raw(m, a) else { return nil }
        return try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed])
    }

    func load(app: AppModel? = nil) async {
        mover.lines = { [weak self] in AppModel.current.flatMap { self?.lines(app: $0) } ?? [] }
        mover.commit = { [weak self] in self?.ordered($0, $1) }
        if let flow = (app ?? AppModel.current)?.flow {
            flow.changed = { [weak self] in Task { await self?.load() } }
            await flow.load()
        }
        async let pt = json("patterns.get")
        async let p = json("sources.prefs")
        async let l = json("languages.options")
        async let q = json("quality.options")
        async let st = json("settings.app")
        async let acc = json("setup.accounts")
        async let t = json("addons.formatter")
        async let v = json("ping")
        async let ds = json("display.state")
        patterns = await pt as? [String: Any] ?? patterns
        prefs = await p as? [String: Any] ?? prefs
        langOptions = await l as? [String: Any] ?? langOptions
        quality = await q as? [String: Any] ?? quality
        appSettings = await st as? [String: Any] ?? appSettings
        accounts = await acc as? [String: Any] ?? accounts
        template = await t as? [String: Any] ?? template
        version = (await v as? [String: Any])?["version"] as? String ?? version
        screen = await ds as? [String: Any] ?? screen
        if update == nil { update = await json("update.check", ["auto": true]) as? [String: Any] }
    }

    private func on(_ k: String) -> Bool { appSettings[k] as? Bool != false }

    private func swapLater() {
        swapTask?.cancel()
        swapTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            guard let self, !Task.isCancelled, shown != section else { return }
            withAnimation(.easeIn(duration: 0.09)) { self.pageOpacity = 0 }
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            showNow()
            withAnimation(.easeOut(duration: 0.18)) { self.pageOpacity = 1 }
        }
    }

    /// the page on the menu's section at once (going into it, a fresh visit)
    /// the next visit starts at the top, like a fresh page
    func reset() { section = SettingsModel.first; showNow(); inPage = false; query = ""; opened = false; iconDone() }
    func showNow() {
        if shown != section { shown = section; index = 0; dropped = [:]; mover.rest() }
        pageOpacity = 1
    }

    /// picture quality levels as lines (qml Theme.qualityLines): the recommended one says so, the
    /// ones above it say why they may not play well here; setup shows the recommended one checked
    /// until something is picked
    static func qualityLines(_ q: [String: Any]?, setup: Bool) -> [Line] {
        guard let q, let levels = q["levels"] as? [[String: Any]] else { return [] }
        let names = ["light": L("Light"), "hd": L("Full HD"), "4k": L("4K"), "max": L("Maximum")]
        let about = ["light": L("Up to 1080p in smaller files. Smooth even on slow internet"), "hd": L("1080p at full quality"),
                     "4k": L("4K and HDR, without the biggest untouched copies"), "max": L("Everything, up to untouched copies of 60 GB and more")]
        let rec = q["recommended"] as? String
        // automatic: the recommendation of the last speed check, whatever it is then (setup's pick unless one is chosen)
        let auto = q["auto"] as? Bool == true || (setup && q["chosen"] as? Bool != true)
        let cur = auto ? nil : q["current"] as? String
        let recIndex = levels.firstIndex { $0["id"] as? String == rec } ?? 0
        var out: [Line] = []
        // the player's "try lower for now" taken: said here, with the way back
        if !setup, let ses = q["session"] as? String {
            out.append(Line(label: L("%1 for now", names[ses] ?? ses), detail: L("Until you quit, after playback kept stopping. OK goes back now"),
                            value: L("Undo"), act: "quality:session"))
        }
        // the speed check's pick; it moves on its own only when the check runs on open (the line under it)
        out.append(Line(label: L("Recommended"), detail: L("%1 here, from the last speed check", names[rec ?? ""] ?? ""), checkable: true, checked: auto, act: "quality:auto"))
        // the apple tv: not every open (it would hold the start up on a big screen)
        if !Platform.tv {
            out.append(Line(label: L("Check the speed when the app opens"), detail: L("Measures your connection in the background and plays in the quality it suggests"),
                            checkable: true, checked: auto && q["checkOnOpen"] as? Bool == true, act: "quality:onopen"))
        }
        return out + levels.enumerated().map { i, l in
            let id = l["id"] as? String ?? ""
            let warn = i <= recIndex ? ""
                : l["netOk"] as? Bool == false ? L("May stutter: wants about %1 Mbit/s, this connection has %2", "\(l["needMbps"] ?? "?")", "\(q["mbps"] ?? "?")")
                : l["deviceOk"] as? Bool == false ? L("May be too much for this Mac") : L("Not measured yet: may stutter here")
            return Line(label: names[id] ?? id,
                        detail: (about[id] ?? "") + (warn.isEmpty ? "" : "  ·  " + warn), checkable: true, checked: id == cur, act: "quality:" + id)
        }
    }

    func lines(app: AppModel) -> [Line] {
        let id = Self.sections[shown].id
        return id == "search" ? searchLines(app: app) : lines(id, app: app)
    }

    /// any case, no accents needed
    private static func fold(_ t: String) -> String {
        t.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "đ", with: "dj")
    }

    /// every section's lines whose words hold all the typed ones, under their section's name
    func searchLines(app: AppModel) -> [Line] {
        let q = (searching && app.entry.isOpen ? app.entry.text : query).trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [Line(label: L("Find a setting by its name or what it does"), header: true)] }
        var out: [Line] = []
        let words = Self.fold(q).split(separator: " ").map(String.init)
        var found = 0
        for sec in Self.sections where sec.id != "search" {
            let name = Self.fold(sec.name)
            let hits = lines(sec.id, app: app).filter { l in
                guard !l.header else { return false }
                let hay = name + " " + Self.fold(l.label) + " " + Self.fold(l.detail) + " " + Self.fold(l.value + " " + l.find)
                return words.allSatisfy { hay.contains($0) }
            }
            guard !hits.isEmpty else { continue }
            out.append(Line(label: sec.name, header: true))
            out += hits
            found += hits.count
        }
        if found == 0 { out.append(Line(label: L("Nothing matches"), detail: L("Try another word, or fewer of them"))) }
        return out
    }

    /// typed and entered: the focus on the first thing found
    func enterResults(app: AppModel) {
        let ls = lines(app: app)
        guard let i = ls.firstIndex(where: { !$0.header && !$0.act.isEmpty }) else { return }
        index = i
        inPage = true
    }

    /// a remote or a pad: the glass keyboard's card (anything else types into the field itself)
    func openSearch(app: AppModel) {
        searching = true
        app.entry.open(title: L("Search settings"), symbol: "magnifyingglass", placeholder: L("A setting"), text: query, allowEmpty: true, after: { [weak self] v in
            guard let self else { return }
            query = v
            searching = false
            enterResults(app: app)
        })
        app.entry.cancelled = { [weak self] in self?.searching = false }
    }

    func lines(_ id: String, app: AppModel) -> [Line] {
        var out: [Line] = []
        switch id {
        case "sources":
            out = app.flow.lines + app.flow.torrentLines
            out.append(Line(label: L("Release patterns"), header: true))
            let pr = patterns?["preferred"] as? [String] ?? [], ex = patterns?["excluded"] as? [String] ?? []
            out.append(Line(label: L("Prefer"), detail: pr.isEmpty ? L("None. Words in a release name you like, best first, like REMUX or a language tag") : pr.joined(separator: ", "),
                            value: "›", act: "patterns:preferred"))
            out.append(Line(label: L("Hide"), detail: ex.isEmpty ? L("None. Releases with these words never show") : ex.joined(separator: ", "),
                            value: "›", act: "patterns:excluded"))
            out.append(Line(label: L("Advanced"), header: true))
            // apple tv has no clipboard to copy it to
            if !Platform.tv { out.append(Line(label: L("Noonix formatter for AIOStreams"), detail: L("If you run your own AIOStreams: paste it into its Formatter › Custom when a source says Unsupported formatting"),
                            value: copied ? L("Copied") : L("Copy"), act: "copy-template")) }
            if let p = prefs {
                out.append(Line(label: L("Show sources that need downloading"), checkable: true, checked: p["showUncached"] as? Bool == true, act: "pref:showUncached"))
            }
        case "quality":
            if let q = quality, q["levels"] is [[String: Any]] {
                out.append(Line(label: L("Picture quality"), header: true))
                out += Self.qualityLines(q, setup: false)
                let mbps = q["mbps"].flatMap { $0 is NSNull ? nil : $0 }
                let dev = (q["device"] as? NSNumber).map {
                    SpeedCheckModel.devText($0.doubleValue)
                }
                let at = (quality?["checkedAt"] as? NSNumber)?.doubleValue
                out.append(Line(label: L("Speed check"),
                                detail: mbps != nil ? (at.map { L("Checked %1", Theme.when($0)) + "  ·  " } ?? "")
                                        + L("%1 Mbit/s down, %2", "\(mbps!)", dev ?? "–")
                                    : dev != nil ? L("Last time: no internet reading, %1", dev!)
                                    : L("Not measured yet: the recommendation is a guess"),
                                value: L("Run"), act: "bench"))
            }
            let hs = appSettings["hdr_screen"] as? String ?? "auto"
            let found = (screen["hdr"] as? Bool).map { $0 ? L("HDR") : L("no HDR") }
            out.append(Line(label: L("HDR on this screen"), detail: L("Picks the sources that suit it best. Set it yourself if the screen is guessed wrong"),
                            value: hs == "on" ? L("On") : hs == "off" ? L("Off") : found.map { L("Automatic (%1)", $0) } ?? L("Automatic"), act: "hdrscreen"))
        case "accounts":
            let os = accounts["opensubtitles"] as? [String: Any] ?? [:]
            let osOn = os["set"] as? Bool == true && on("opensubtitles")
            out += app.flow.debridLines
            if !out.isEmpty { out.append(Line(label: L("Other accounts"), header: true)) }
            if let me = app.currentProfile {
                let t = me.trakt == "own"
                out.append(Line(label: L("Trakt"), detail: t ? L("%1 is signed in: Up Next and watch history stay in sync", me.name) : L("Up Next and watch history for %1", me.name),
                                value: t ? L("Sign out") : L("Sign in"), act: "trakt"))
            }
            let tm = accounts["tmdb"] as? [String: Any] ?? [:]
            let own = tm["own"] as? String
            out.append(Line(label: tm["builtin"] as? Bool == true ? L("Your own TMDB key") : L("Movie and show info (TMDB)"),
                            detail: tm["refused"] as? Bool == true ? L("TMDB refused the key in use: add your own (themoviedb.org › Settings › API)")
                                : own ?? (tm["builtin"] as? Bool == true ? L("Optional: Noonix TV's own key is built in") : L("Not set: home stays empty")),
                            value: own != nil ? L("Change") : L("Add"), act: "cred:TMDB_API_KEY"))
            // the region's own subtitle site: a free account (its api wants one)
            let tl = accounts["titlovi"] as? [String: Any] ?? [:]
            let tlUser = tl["user"] as? String
            out.append(Line(label: L("Titlovi.com account"),
                            detail: tlUser.map { L("Signed in as %1", $0) } ?? L("Free account: more Serbian, Croatian and Bosnian subtitles"),
                            value: tlUser != nil ? L("Change") : L("Sign in"), act: "titlovi"))
            out.append(Line(label: L("Use my OpenSubtitles.com account"), detail: L("Also searches there with your own key; the free sources work without it"),
                            checkable: true, checked: osOn, act: "os"))
            if osOn {
                out.append(Line(label: L("OpenSubtitles API key"), detail: os["preview"] as? String ?? "", value: L("Change"), act: "cred:OPENSUBTITLES_API_KEY"))
                let user = os["user"] as? String
                out.append(Line(label: L("OpenSubtitles sign-in"), detail: user.map { L("Signed in as %1", $0) } ?? L("Optional: raises the daily limit"),
                                value: user != nil ? L("Change") : "›", act: "oslogin"))
            }
        case "profiles":
            for p in app.profiles?.profiles ?? [] {
                out.append(Line(label: p.name, detail: L("Name, colour and picture"), value: "›", act: "profile:\(p.id)"))
            }
            out.append(Line(label: L("Add profile"), value: "+", act: "profile-add"))
            out.append(Line(label: L("Auto sign in"), detail: L("Open on the last profile without asking who's watching"),
                            checkable: true, checked: app.autoLogin, act: "auto-login"))
            // apple tv: no files of its own to save to or pick from (network shares: later)
            if !Platform.tv {
                out.append(Line(label: L("Another device"), header: true))
                out.append(Line(label: L("Export this profile"), detail: L("%1's languages, sources and history as a file, for Noonix TV on another device", app.currentProfile?.name ?? ""),
                                value: "›", act: "profile-export"))
                out.append(Line(label: L("Import a profile"), detail: L("A .noonix file from another device, as a new profile"), value: "+", act: "profile-import"))
            }
        case "audio":
            guard let p = prefs, let opts = langOptions?["audio"] as? [[String: Any]] else { break }
            out += Langs.lines("languages", opts, chosen: p["languages"] as? [String] ?? [], dropped: dropped["languages"] ?? [])
        case "subtitles":
            guard let p = prefs, let opts = langOptions?["subtitles"] as? [[String: Any]] else { break }
            out.append(Line(label: L("Subtitle size"), detail: L("For every video; the player's subtitles menu changes it for one title"),
                            value: Osd.sizeName((appSettings["sub_size"] as? NSNumber)?.intValue ?? 100), act: "subsize"))
            out.append(Line(label: L("Balkan mode"), detail: L("Treats Serbian, Croatian and Bosnian subtitles as one choice and always picks the best of them; sources that have them come first"),
                            checkable: true, checked: appSettings["balkan_subs"] as? Bool == true, act: "balkan"))
            out += Langs.lines("subtitles", opts, chosen: p["subtitles"] as? [String] ?? [], dropped: dropped["subtitles"] ?? [])
        case "playback":
            if !Platform.ios {
                out.append(Line(label: L("Match the screen's refresh rate"), detail: L("Switches the screen to 24 / 25 / 50 / 60 Hz for each video (never the resolution or HDR)"),
                                checkable: true, checked: appSettings["refresh_match"] as? Bool == true, act: "refresh"))
            }
            out.append(Line(label: L("Skip buttons"), detail: L("How long Skip Intro and Skip Recap stay up if you don't press them"),
                            value: Self.skipLabel(app.skipSecs), act: "skipsecs"))
            out.append(Line(label: L("Next episode"), detail: L("When Next Episode shows up, counted from the start of the credits"),
                            value: Self.nextLabel(app.nextSecs), act: "nextsecs", slider: true, num: app.nextSecs, lo: -60, hi: 60, by: 5))
            out.append(Line(label: L("Next episode without marked credits"), detail: L("When Next Episode shows up if nobody marked where the credits start"),
                            value: Self.endLabel(app.nextEndSecs), act: "nextend", slider: true, num: app.nextEndSecs, lo: 10, hi: 180, by: 5))
            #if os(macOS)
            // trailers: in this player with the user's own yt-dlp (never shipped), else youtube's in the app.
            // only a quiet row: how to get it is one press away, nothing pops up anywhere
            if MPVPlayer.ytdlp != nil {
                out.append(Line(label: L("Trailers"), detail: L("Play here like an episode, with yt-dlp"), value: L("In the player")))
            } else {
                out.append(Line(label: L("Trailers"), detail: L("To play them here like an episode, install the free yt-dlp"),
                                value: L("In the app"), act: "ytdlp"))
            }
            #endif
            out.append(Line(label: L("Find extra subtitles"), detail: L("From OpenSubtitles, Titlovi.com and your subtitle addons, for your languages the file doesn't have"),
                            checkable: true, checked: on("extra_subs"), act: "app:extra_subs"))
        case "system":
            // the language's own name, whichever one is on
            out.append(Line(label: L("Language"), value: UILang.shared.code == "sr" ? "Srpski" : "English", act: "uilang"))
            // ios: no login item
            if !Platform.ios {
                out.append(Line(label: L("Open at login"), detail: L("Starts Noonix TV when you sign in to this Mac"),
                                checkable: true, checked: loginTick >= 0 && LoginItem.on, act: "login"))
            }
            out.append(Line(label: L("Fast intro"), detail: L("Opens without the launch animation"),
                            checkable: true, checked: appSettings["fast_intro"] as? Bool == true, act: "fastintro"))
            // an iphone (an ipad has no haptic engine)
            if Platform.phone {
                out.append(Line(label: L("Haptics"), detail: L("A light touch you feel on taps and switches"),
                                checkable: true, checked: !Haptics.off, act: "haptics"))
            }
        case "look":
            out.append(Line(label: L("Theme"), header: true))
            out += Self.themeTiles(Look.all, app.upright && Platform.phone ? 3 : 5)
            if AppIcon.can {
                let ic = AppIcon.known(appSettings["app_icon"] as? String ?? "")
                out.append(Line(label: L("App icon"), header: true))
                out += Self.tiles([.init(act: "icon:", label: "Noonix", on: ic.isEmpty, plate: AppIcon.brand),
                                   .init(act: "icon:dynamic", label: L("Dynamic"), on: ic == "dynamic", plate: Look.now.icon, night: true),
                                   .init(act: "icon:white", label: L("White"), on: ic == "white", plate: AppIcon.white, pink: true)]
                    + Look.all.filter { $0.id != "noonix" }.map { .init(act: "icon:" + $0.id, label: $0.title, on: ic == $0.id, plate: $0.icon) }, app.upright && Platform.phone ? 3 : app.size.height > app.size.width ? 5 : 6, L("App icon"))
                out.append(Line(label: L("Dynamic"), detail: L("Goes with your theme, and turns dark when this device is in dark mode")))
            }
            out.append(Line(label: L("Home"), header: true))
            out.append(Line(label: L("Dynamic suggestion tiles"),
                            detail: app.upright ? L("The big cards at the top of Home, Movies and Shows. Off: only the rows")
                                : L("Home, Movies and Shows go through titles at the top by themselves. Off: only the one you're on"),
                            checkable: true, checked: app.turns, act: "turns"))
        case "controls":
            // (qml Settings controls) each action's buttons and keys; ok on one waits for the new one
            let bd = Bindings.shared, all = bd.all
            let labels = ["OK": L("Select"), "BACK": L("Back"), "MENU": L("Options"), "PLAYPAUSE": L("Play / Pause"), "RW": L("Rewind"),
                          "FF": L("Fast-forward"), "CH_DOWN": L("Back 30 seconds"), "CH_UP": L("Forward 30 seconds"), "HOME": L("Home")]
            out.append(Line(label: L("Controller"), header: true))
            for a in Bindings.actions {
                let v = (all["pad"]?[a] ?? []).map(bd.padText).joined(separator: "  ·  ")
                out.append(Line(label: labels[a] ?? a, value: v.isEmpty ? "–" : v, act: "bind:pad:" + a))
            }
            out.append(Line(label: L("Keyboard"), header: true))
            for a in Bindings.actions {
                let v = (all["keys"]?[a] ?? []).map(Bindings.keyText).joined(separator: "  ·  ")
                out.append(Line(label: labels[a] ?? a, value: v.isEmpty ? "–" : v, act: "bind:keys:" + a))
            }
            out.append(Line(label: L("Built in"), header: true))
            out.append(Line(label: L("Moving around"), detail: L("The d-pad, the left stick and the arrow keys")))
            if Platform.ios {
                out.append(Line(label: L("Touch"), detail: L("Tap to select, swipe to scroll, swipe in from the left edge to go back")))
            } else {
                out.append(Line(label: L("Mouse"), detail: L("Point to move, click to select, right click goes back, the wheel scrolls")))
            }
            out.append(Line(label: L("Reset controls"), detail: L("The controller and keyboard as they came"), value: L("Reset"), act: "bind-reset"))
        case "about":
            // who made it, with the website a press away (qr for the phone)
            out.append(Line(label: "Noonix TV", value: version, act: "site", kind: "brand"))
            let u = update ?? [:]
            let det: String
            if updateState == "checking" { det = L("Checking…") }
            else if !updateState.isEmpty { det = updateState }
            else if u["available"] as? Bool == true { det = "\(u["latest"] ?? "") is out: download it from the releases page" }
            else { det = u["latest"] != nil ? L("Up to date") : L("Looks for a new version once a day") }
            if !Platform.ios {
                out.append(Line(label: L("Updates"), detail: det, value: u["available"] as? Bool == true ? L("Open") : L("Check"), act: "update"))
            }
            out.append(Line(label: L("What's new"), detail: L("The release notes for %1", version), value: "›", act: "whatsnew"))
            out.append(Line(label: L("Show what's new after an update"), checkable: true, checked: on("notes_auto"), act: "app:notes_auto"))
            out.append(Line(label: L("Run setup again"), detail: L("Language, profiles, Trakt, sources, picture quality, subtitles"), value: "›", act: "setup-again"))
            out.append(Line(label: L("License"), detail: L("Free software under the GNU GPL 3.0 or later. Source: github.com/dzeliks/noonix-tv")))
            out.append(Line(label: L("Terms"), detail: L("A player for your own videos and the sources you add; you answer for what you watch. github.com/dzeliks/noonix-tv › TERMS.md")))
            out.append(Line(label: L("Credits"), header: true))
            out.append(Line(label: "", detail: L("This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB."), act: "", kind: "tmdb"))
            out.append(Line(label: L("Trakt"), detail: L("Up Next, watch history and scrobbling through the Trakt API. Not affiliated with Trakt.")))
            out.append(Line(label: "OpenSubtitles.com", detail: L("Extra subtitles")))
            out.append(Line(label: "IntroDB", detail: L("Intro, recap and credits times")))
            out.append(Line(label: L("Stremio addons"), detail: L("Noonix TV ships no sources: videos come from your library and the addons and extensions you add")))
            out.append(Line(label: "mpv · FFmpeg", detail: L("Video playback through MPVKit (LGPL)")))
            out.append(Line(label: L("Licenses"), detail: L("Every bundled library with its license and source: THIRD-PARTY.txt in the app's " + (Platform.ios ? "files" : "Resources"))))
        default:
            break
        }
        return out
    }

    func run(_ l: Line, app: AppModel) {
        let a = l.act
        if app.flow.run(a, app: app) { return }
        if a.hasPrefix("patterns:") {
            let which = String(a.dropFirst(9))
            let pt = patterns ?? [:]
            app.entry.open(title: which == "preferred" ? L("Preferred release patterns") : L("Hidden release patterns"),
                           hint: L("Commas between them. Words match whole words in any case; /…/ is a regular expression. Empty clears it"),
                           placeholder: "REMUX, HDR10+, /\\bITA\\b/", text: (pt[which] as? [String] ?? []).joined(separator: ", "), allowEmpty: true,
                           check: { [weak self] v in
                               var p: [String: Any] = ["preferred": pt["preferred"] as? [String] ?? [], "excluded": pt["excluded"] as? [String] ?? []]
                               p[which] = v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                               do {
                                   let d = try await Core.shared.raw("patterns.set", p)
                                   let got = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
                                   await MainActor.run { self?.patterns = got }
                                   return (true, L("Saved"))
                               } catch let e as CoreError {
                                   return (false, e.message)
                               } catch {
                                   return (false, L("Couldn't save it"))
                               }
                           })
            return
        }
        Task {
            if a == "ytdlp" {
                // yt-dlp's own install page (the app never installs it)
                #if os(macOS)
                app.site = SiteCardModel.ytdlp()
                #endif
                return
            }
            if a == "site" {
                // the phone in hand already: no code to scan, the browser straight away
                if Platform.ios && !Platform.tv, let u = URL(string: "https://aleksa.sh") { Platform.open(u) }
                else { app.site = SiteCardModel(url: "https://aleksa.sh", title: "aleksa.sh") }
                return
            } else if a == "quality:session" {
                quality = await json("quality.session", ["id": NSNull()]) as? [String: Any] ?? quality
                return
            } else if a == "quality:onopen" {
                let on = !(quality?["auto"] as? Bool == true && quality?["checkOnOpen"] as? Bool == true)
                // on: it sets the quality too, so recommended is what plays
                if on { _ = await json("quality.set", ["id": "auto"]) }
                _ = await json("settings.setApp", ["key": "bench_on_open", "value": on])
                quality = await json("quality.options") as? [String: Any] ?? quality
                return
            } else if a.hasPrefix("quality:") {
                quality = await json("quality.set", ["id": String(a.dropFirst(8))]) as? [String: Any] ?? quality
                return
            } else if a == "bench" {
                let sc = SpeedCheckModel()
                sc.measured = { [weak self] in Task { await self?.load() } }
                sc.open(auto: true, app: app)
                return
            } else if a == "trakt" {
                guard let p = app.currentProfile else { return }
                if p.trakt == "own" {
                    _ = await json("profiles.setTrakt", ["id": p.id, "mode": "none"])
                    await app.loadProfiles()
                } else {
                    app.openTrakt(p)
                }
                return
            } else if a == "setup-again" {
                inPage = false
                await app.openSetup(again: true)
                return
            } else if a == "copy-template", let t = template {
                Platform.copy("\(t["name"] ?? "")\n\n\(t["description"] ?? "")")
                app.toast(L("Copied"))
                copied = true
                copiedTask?.cancel()
                copiedTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(2.5))
                    if !Task.isCancelled { self?.copied = false }
                }
                return
            } else if a.hasPrefix("pref:"), var p = prefs {
                let k = String(a.dropFirst(5))
                p[k] = !(p[k] as? Bool ?? false)
                prefs = p
                _ = await json("sources.setPrefs", p)
                return
            } else if a.hasPrefix("lang:") {
                let parts = a.split(separator: ":").map(String.init)
                // serbian, croatian or bosnian subtitles: balkan mode picks the best of the three
                if parts[1] == "subtitles", ["sr", "hr", "bs"].contains(parts[2]), appSettings["balkan_subs"] as? Bool != true, !l.checked {
                    _ = await json("setup.setBalkan", ["on": true])
                } else if var p = prefs {
                    var list = p[parts[1]] as? [String] ?? [], off = dropped[parts[1]] ?? []
                    Langs.toggle(parts[2], &list, &off)
                    p[parts[1]] = list
                    withAnimation(.smooth(duration: 0.34)) {
                        dropped[parts[1]] = off
                        prefs = p
                    }
                    if !Input.pointing { index = Langs.next(lines(app: app), a, index) }
                    _ = await json("sources.setPrefs", p)
                    return
                }
            } else if a == "skipsecs" {
                app.choices = ChoicesModel(title: L("Skip buttons"),
                                           detail: L("How long Skip Intro and Skip Recap stay up if you don't press them. With the controls up, they're there until the part ends"),
                                           options: [5, 10, 15, 30, 0].map { .init(id: String($0), label: Self.skipLabel($0, full: true)) },
                                           current: String(app.skipSecs)) { [weak self, weak app] v in
                    guard let n = Int(v) else { return }
                    app?.skipSecs = n
                    Task { _ = await self?.json("settings.setApp", ["key": "skip_secs", "value": n]) }
                }
                return
            } else if a == "whatsnew" {
                let w = WhatsNewModel()
                app.whatsNew = w
                Task {
                    if let d = await WhatsNewModel.fetch() { w.take(d) } else { w.busy = false; w.error = L("Couldn't reach GitHub") }
                }
                return
            } else if a == "subsize" {
                app.choices = ChoicesModel(title: L("Subtitle size"), detail: L("For every video; the player's subtitles menu changes it for one title"),
                                           options: Osd.sizes.map { .init(id: String($0), label: Osd.sizeName($0)) },
                                           current: String((appSettings["sub_size"] as? NSNumber)?.intValue ?? 100)) { [weak self] v in
                    guard let n = Int(v) else { return }
                    self?.appSettings["sub_size"] = n
                    Task { _ = await self?.json("settings.setApp", ["key": "sub_size", "value": n]) }
                }
                return
            } else if a == "hdrscreen" {
                let found = (screen["hdr"] as? Bool).map { $0 ? L("HDR") : L("no HDR") }
                app.choices = ChoicesModel(title: L("HDR on this screen"),
                                           detail: L("Picks the sources that suit it best. Set it yourself if the screen is guessed wrong"),
                                           options: [.init(id: "auto", label: found.map { L("Automatic (%1)", $0) } ?? L("Automatic")),
                                                     .init(id: "on", label: L("On")), .init(id: "off", label: L("Off"))],
                                           current: appSettings["hdr_screen"] as? String ?? "auto") { [weak self] v in
                    self?.appSettings["hdr_screen"] = v
                    Task { _ = await self?.json("settings.setApp", ["key": "hdr_screen", "value": v]) }
                }
                return
            } else if a.hasPrefix("bind:") {
                let p = a.split(separator: ":").map(String.init)
                app.bindSheet = BindSheetModel(side: p[1], action: p[2], title: l.label)
                return
            } else if a == "bind-reset" {
                Bindings.shared.reset()
                return
            } else if a == "uilang" {
                let nl = UILang.shared.code == "sr" ? "en" : "sr"
                UILang.shared.set(nl)
                appSettings["ui_lang"] = nl
                _ = await json("settings.setApp", ["key": "ui_lang", "value": nl])
                // serbian: balkan mode for the subtitles too
                if nl == "sr", appSettings["balkan_subs"] as? Bool != true { _ = await json("setup.setBalkan", ["on": true]) }
            } else if a == "refresh" {
                let v = appSettings["refresh_match"] as? Bool != true
                appSettings["refresh_match"] = v
                _ = await json("settings.setApp", ["key": "refresh_match", "value": v])
                return
            } else if a.hasPrefix("app:") {
                let k = String(a.dropFirst(4))
                let v = !(k == "auto_login" ? appSettings[k] as? Bool != false : on(k))
                appSettings[k] = v
                _ = await json("settings.setApp", ["key": k, "value": v])
                return
            } else if a == "balkan" {
                _ = await json("setup.setBalkan", ["on": appSettings["balkan_subs"] as? Bool != true])
            } else if a == "update" {
                if update?["available"] as? Bool == true, let url = URL(string: "https://github.com/dzeliks/noonix-tv/releases/latest") {
                    Platform.open(url)
                    return
                }
                updateState = "checking"
                if let u = await json("update.check", ["auto": false]) as? [String: Any] { update = u; updateState = "" } else { updateState = L("Couldn't check") }
                return
            } else if a.hasPrefix("cred:") {
                app.enterCredential(String(a.dropFirst(5))) { [weak self] in Task { await self?.load() } }
                return
            } else if a == "os" {
                let was = (accounts["opensubtitles"] as? [String: Any])?["set"] as? Bool == true && on("opensubtitles")
                appSettings["opensubtitles"] = !was
                _ = await json("settings.setApp", ["key": "opensubtitles", "value": !was])
                if !was, (accounts["opensubtitles"] as? [String: Any])?["set"] as? Bool != true {
                    app.enterCredential("OPENSUBTITLES_API_KEY") { [weak self] in Task { await self?.load() } }
                }
                return
            } else if a == "titlovi" {
                app.enterTitloviLogin { [weak self] in Task { await self?.load() } }
            } else if a == "oslogin" {
                app.enterOpenSubtitlesLogin { [weak self] in Task { await self?.load() } }
                return
            } else if a.hasPrefix("profile:"), let id = Int(a.dropFirst(8)), let p = app.profiles?.profiles.first(where: { $0.id == id }) {
                app.editProfile(p)
                return
            } else if a == "profile-add" {
                app.addProfile()
                return
            } else if a == "profile-export" {
                if let id = app.currentProfile?.id { app.exportProfile(id) }
                return
            } else if a == "profile-import" {
                app.importProfile()
                return
            } else if a == "haptics" {
                Haptics.off.toggle()
                appSettings["haptics_off"] = Haptics.off
                if !Haptics.off { Haptics.select() }
                _ = await json("settings.setApp", ["key": "haptics_off", "value": Haptics.off])
            } else if a.hasPrefix("theme:") {
                Look.pick(String(a.dropFirst(6)))
                appSettings["theme"] = Look.now.id
                if appSettings["app_icon"] as? String == "dynamic" { iconLate = true }
                _ = await json("settings.setApp", ["key": "theme", "value": Look.now.id])
            } else if a.hasPrefix("icon:") {
                let id = String(a.dropFirst(5))
                appSettings["app_icon"] = id
                putIcon(after: 700)
                _ = await json("settings.setApp", ["key": "app_icon", "value": id])
            } else if a == "turns" {
                app.turns.toggle()
                appSettings["turns_off"] = !app.turns
                _ = await json("settings.setApp", ["key": "turns_off", "value": !app.turns])
            } else if a == "fastintro" {
                let v = appSettings["fast_intro"] as? Bool != true
                appSettings["fast_intro"] = v
                SplashModel.fast = v
                _ = await json("settings.setApp", ["key": "fast_intro", "value": v])
            } else if a == "login" {
                do {
                    try await LoginItem.toggle()
                } catch {
                    app.toast(L("Couldn't change it: move Noonix TV to Applications first"))
                }
                loginTick += 1
                return
            } else if a == "auto-login" {
                app.setAutoLogin(!app.autoLogin)
                return
            } else {
                return
            }
            await load()
        }
    }

    // ---- keys: the section list, then its lines (headers are only titles)
    func key(_ k: Key, app: AppModel) -> Bool {
        let ls = lines(app: app)
        if !inPage {
            switch k {
            case .up: if section == 0 { return false } else { section -= 1 }
            case .down:
                // typed into with real keys: on to what it found (qml)
                if section == 0, !query.isEmpty, InputMode.pick() != "osk" { enterResults(app: app); if inPage { return true } }
                section = min(Self.sections.count - 1, section + 1)
            case .right, .ok:
                swapTask?.cancel()
                showNow()
                // search: straight to typing
                if k == .ok, Self.sections[section].id == "search" {
                    if InputMode.pick() == "osk" { openSearch(app: app) } else { fieldFocus += 1 }
                    return true
                }
                if let i = lines(app: app).firstIndex(where: { !$0.header }) { index = i; inPage = true }
            case .back:
                // the search clears first (qml leaveSearch)
                guard section == 0, !query.isEmpty else { return false }
                query = ""
            default: break
            }
            return true
        }
        switch k {
        // above the first line: up to the tabs (qml upFromTop)
        case .up: if !step(-1, ls) { return false }
        case .down: step(1, ls)
        // on a slider left and right move it (back still leaves)
        case .left: if let l = ls[safe: index], !l.cells.isEmpty, col > 0 { col = min(col, l.cells.count - 1) - 1 } else if let l = ls[safe: index], l.slider { slide(l, l.num - l.by, app: app) } else { inPage = false }
        case .right: if let l = ls[safe: index], !l.cells.isEmpty { col = min(col + 1, l.cells.count - 1) } else if let l = ls[safe: index], l.slider { slide(l, l.num + l.by, app: app) }
        case .back: inPage = false
        case .ok: if let l = ls[safe: index], let c = l.cells[safe: min(col, l.cells.count - 1)] { run(.init(label: c.label, act: c.act), app: app) } else if let l = ls[safe: index], !l.header, !l.slider { run(l, app: app) }
        default: break
        }
        return true
    }

    @discardableResult private func step(_ d: Int, _ ls: [Line]) -> Bool {
        var i = index + d
        while i >= 0, i < ls.count, ls[i].header { i += d }
        guard i >= 0, i < ls.count else { return false }
        index = i
        return true
    }
}

struct SettingsPage: View {
    @Environment(AppModel.self) private var app
    /// the mouse over the sections: all of them read; off them, the open one stands out (qml menuHover)
    @State private var overMenu = false

    var body: some View {
        let u = app.u, W = app.size.width, H = app.size.height
        let m = app.settings
        let active = !app.navFocused && app.detailStack.isEmpty
        let margin = Theme.margin(u)
        let lines = m.lines(app: app)
        // the rail's room is on the left only; on a narrow screen (iphone duo's outer one) the section
        // list gives way so the lines keep a readable width
        let rightM = Theme.rightMargin(u), avail = W - margin - rightM
        let listW = min(420 * u, max(170, avail * 0.38)), gap = min(80 * u, avail * 0.06)
        let pageX = margin + listW + gap
        // the search field: over the sections, on a phone under them (over its keyboard while it's up)
        let below = Platform.phone, fieldH = below ? 42 : 68 * u
        let kb = min(H, app.keyboardTop), top = Theme.top(200, u)
        let fieldY = below ? kb - fieldH - (kb < H ? 8 : max(Theme.safeBottom, 14)) : top
        let listY = below ? top : top + fieldH + 18 * u
        ZStack(alignment: .topLeading) {
            Wallpaper()
            // a short screen (a phone): the sections scroll too
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 8 * u) {
                        ForEach(Array(SettingsModel.sections.enumerated().dropFirst()), id: \.offset) { i, s in
                            SettingsRow(line: .init(label: s.name, value: "›", symbol: s.symbol), focused: active && !m.inPage && m.section == i && (!Theme.mouse || overMenu), u: u)
                                // the open section keeps a quiet fill under the white (an ipad sidebar's): a finger
                                // sees no focus, and the mouse off the list still sees which one is open
                                .background {
                                    if Theme.touch || Theme.mouse, m.section == i {
                                        RoundedRectangle(cornerRadius: 24 * u).fill(Color.white.opacity(0.12))
                                    }
                                }
                                .opacity(Theme.touch || m.section == i || (Theme.mouse ? overMenu : active && !m.inPage) ? 1 : 0.5)
                                .animation(Theme.hoverEase, value: overMenu)
                                .mouseMoves { phase in
                                    if case .active = phase, Input.hoverLive { if app.navFocused { app.navFocused = false }; if m.inPage { m.inPage = false }; if m.section != i { m.section = i } }
                                }
                                .contentShape(.rect)
                                .onTap(m.section != i ? .select : nil) {
                                    Platform.hideKeyboard()
                                    if app.navFocused { app.navFocused = false }
                                    m.inPage = false
                                    m.section = i
                                    m.showNow()
                                }
                                .id(i)
                        }
                    }
                    // room for the lit row's lift: the scroll view clips at its own edge
                    .padding(.horizontal, 24 * u)
                    .padding(.bottom, 40 * u + Theme.safeBottom)
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
                // keys keep the section well inside the list (scrolled only into view, the last ones sat on its edge)
                .onChange(of: m.section) { if !Input.pointerHolds { withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo(m.section, anchor: .center) } } }
                .hover { overMenu = $0 }
            }
            .frame(width: listW + 48 * u, height: max(0, (below ? fieldY - 8 : H) - listY))
            .offset(x: margin - 24 * u, y: listY)

            SettingsField(u: u, height: fieldH, size: below ? 16 : 26 * u, lit: active && !m.inPage && m.section == 0)
                .frame(width: listW)
                .offset(x: margin, y: fieldY)

            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    // lazy: each line in view costs a finger landing anywhere a little time (the hit test walks them all)
                    LazyVStack(spacing: 6 * u) {
                        ForEach(SettingsModel.Line.placed(lines)) { p in
                            let i = p.i, l = p.line
                            Group {
                                if l.header {
                                    // a section that opens with a header starts where the others' first row does
                                    SettingsHeader(text: l.label, height: (i == 0 ? 52 : 90) * u, u: u)
                                } else if l.kind == "brand" {
                                    BrandRow(version: l.value, focused: active && m.inPage && m.index == i, u: u)
                                        .mouseMoves { phase in
                                            if case .active = phase, Input.hoverLive { if app.navFocused { app.navFocused = false }; if !m.inPage { m.inPage = true }; if m.index != i { m.index = i } }
                                        }
                                        .onTap(l.act.isEmpty ? nil : l.checkable ? .select : .soft) { m.inPage = true; m.index = i; m.run(l, app: app) }
                                } else if l.kind == "tiles" {
                                    TilesRow(line: l, on: active && m.inPage && m.index == i ? min(m.col, l.cells.count - 1) : nil, width: W - pageX - rightM, u: u) { c in
                                        m.inPage = true; m.index = i; m.run(.init(label: c.label, act: c.act), app: app)
                                    } over: { n in if app.navFocused { app.navFocused = false }; m.inPage = true; m.index = i; m.col = n }
                                } else {
                                    SettingsRow(line: l, focused: active && m.inPage && m.index == i, u: u, inert: l.act.isEmpty && !l.checkable,
                                                slid: { m.inPage = true; m.index = i; m.slide(l, $0, app: app) }, mover: m.mover, at: i)
                                        .mouseMoves { phase in
                                            if case .active = phase, Input.hoverLive { if app.navFocused { app.navFocused = false }; if !m.inPage { m.inPage = true }; if m.index != i { m.index = i } }
                                        }
                                        .onTap(l.act.isEmpty ? nil : l.checkable ? .select : .soft) {
                                            if m.mover.quiet { return }
                                            m.inPage = true; m.index = i; m.run(l, app: app)
                                        }
                                }
                            }
                            .modifier(Carried(mover: m.mover, line: l, i: i, gap: 6 * u))
                        }
                    }
                    .padding(.horizontal, 24 * u)
                    .padding(.top, 12 * u)
                    .padding(.bottom, 40 * u)
                }
                .scrollIndicators(.never)
                .onChange(of: m.index) { if !Input.pointerHolds { withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo(lines[safe: m.index]?.place(m.index), anchor: .center) } } }
                .onChange(of: m.shown) { proxy.scrollTo(lines.first?.place(0), anchor: .top) }
            }
            .frame(width: W - pageX - rightM + 48 * u, height: kb - top)
            .offset(x: pageX - 24 * u, y: Theme.top(200, u))
            .opacity(m.pageOpacity)
        }
        .frame(width: W, height: H, alignment: .topLeading)
        .clipped()
        .task { await m.load(app: app) }
        // something just added: the focus goes to its row
        .onChange(of: lines.count) {
            if !app.flow.focusAct.isEmpty, let i = lines.firstIndex(where: { $0.act == app.flow.focusAct }) {
                m.inPage = true
                m.index = i
                app.flow.focusAct = ""
            }
        }
        // the next visit starts at the top, like a fresh page
        .onDisappear { if app.page != .settings { m.reset() } }
    }
}

/// settings' search field: typed in place, its finds are the page beside it (upright: under the header).
/// a remote or a pad presses it for the glass keyboard's card
struct SettingsField: View {
    @Environment(AppModel.self) private var app
    let u: CGFloat
    let height: CGFloat
    let size: CGFloat
    /// the keys are on it
    var lit = false
    #if os(iOS)
    @FocusState private var on: Bool
    #else
    private let on = false
    #endif

    var body: some View {
        @Bindable var m = app.settings
        HStack(spacing: size * 0.5) {
            Image(systemName: "magnifyingglass").font(.system(size: size * 0.9, weight: .semibold)).foregroundStyle(Theme.fg2)
            #if os(iOS)
            TextField(L("Search settings"), text: $m.query)
                .focused($on)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .font(.system(size: size))
                .foregroundStyle(Theme.fg)
                .onChange(of: on) {
                    app.navFocused = false
                    m.inPage = false
                    if on { m.section = 0; m.showNow() } else if m.query.isEmpty, m.section == 0 { m.section = SettingsModel.first; m.showNow() }
                }
            #elseif os(macOS)
            EditLine(text: m.query, placeholder: L("Search settings"), size: size, focus: m.fieldFocus, holds: lit && app.menu == nil,
                     edited: { m.query = $0 },
                     done: { m.enterResults(app: app) },
                     focused: { on in if on { app.navFocused = false; m.inPage = false; if m.section != 0 { m.section = 0 }; m.showNow() } })
            #else
            Text(m.query.isEmpty ? L("Search settings") : m.query).font(.system(size: size, weight: .medium)).lineLimit(1)
                .foregroundStyle(m.query.isEmpty ? Theme.fg2 : Theme.fg)
            #endif
            Spacer(minLength: 0)
            if !m.query.isEmpty, !Platform.tv {
                Image(systemName: "xmark.circle.fill").font(.system(size: size * 0.95)).foregroundStyle(Theme.fg2)
                    .frame(width: height * 0.8, height: height)
                    .contentShape(.rect)
                    .onTap { m.query = ""; m.inPage = false }
            }
        }
        .padding(.leading, height * 0.36)
        .padding(.trailing, m.query.isEmpty ? height * 0.36 : height * 0.08)
        .frame(height: height)
        .background {
            let hot = lit || on
            Capsule().fill(Color.white.opacity(hot ? 0.15 : 0.1))
                .overlay { Capsule().stroke(Color.white.opacity(hot ? 0.32 : 0.14), lineWidth: max(1, 1.5 * u)) }
        }
        .contentShape(.capsule)
        #if os(iOS)
        .onTapGesture { on = true }
        #elseif os(macOS)
        .onTapGesture { app.navFocused = false; m.inPage = false; m.section = 0; m.showNow(); m.fieldFocus += 1 }
        #endif
    }
}

/// a title between settings lines (qml Settings headerLine)
struct SettingsHeader: View {
    let text: String
    let height: CGFloat
    let u: CGFloat

    var body: some View {
        Text(text).font(Theme.display(26 * u, .semibold)).foregroundStyle(Theme.fg2)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .bottomLeading)
            .padding(.bottom, 14 * u)
    }
}

/// a line of pictures to pick from (qml tilesLine)
struct TilesRow: View {
    let line: SettingsModel.Line
    /// the one the keys are on
    let on: Int?
    let width: CGFloat
    let u: CGFloat
    let pick: (SettingsModel.Cell) -> Void
    var over: ((Int) -> Void)?
    @Environment(AppModel.self) private var app

    var body: some View {
        let gap = app.upright ? 12 : 24 * u
        let w = (width - gap * CGFloat(line.across - 1)) / CGFloat(line.across)
        HStack(spacing: gap) {
            ForEach(Array(line.cells.enumerated()), id: \.element.act) { n, c in
                LookTile(cell: c, focused: on == n, u: u, width: w)
                    .mouseMoves { phase in if case .active = phase, Input.hoverLive { over?(n) } }
                    .onTap(.select) { pick(c) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 6 * u)
        .padding(.bottom, 10 * u)
    }
}

/// the app's own card at the top of about (qml brandLine): icon, name, version, who made it
struct BrandRow: View {
    let version: String
    let focused: Bool
    /// a finger down on it (reset when a scroll takes the touch)
    @State private var box = PressRect()
    private var down: Bool { box.down }
    @State private var over = false
    /// a finger sees no focus, only the press (qml foc); the mouse only while it's on it
    private var lit: Bool { Theme.touch ? down : Theme.lit(focused, over) }
    let u: CGFloat

    /// "Created by **aleksa.sh**", the name bold wherever the language puts it
    private var createdBy: Text {
        let p = L("Created by %1").components(separatedBy: "%1")
        return Text(p.first ?? "") + Text("aleksa.sh").bold() + Text(p.count > 1 ? p[1] : "")
    }

    var body: some View {
        HStack(spacing: 36 * u) {
            Image(nsImage: Platform.icon ?? NSImage()).resizable()
                #if os(iOS)
                // the glass icon's flat copy: square, with a light seam at its edge. the home screen's corners, the seam cut off
                .scaleEffect(1.06)
                .frame(width: 140 * u, height: 140 * u)
                .clipShape(.rect(cornerRadius: 140 * u * 0.2237, style: .continuous))
                #else
                .frame(width: 140 * u, height: 140 * u)
                #endif
            VStack(alignment: .leading, spacing: 6 * u) {
                Text("Noonix TV").font(Theme.display(44 * u, .bold)).foregroundStyle(Theme.fg)
                if !version.isEmpty {
                    Text(L("Version %1", version)).font(Theme.text(22 * u))
                        .foregroundStyle(lit ? Theme.fg2 : Theme.fg3)
                }
                createdBy.font(Theme.text(26 * u))
                    .foregroundStyle(lit ? Theme.fg : Theme.fg2)
                    .padding(.top, 8 * u)
            }
            Spacer(minLength: 0)
            Text("›").font(Theme.text(34 * u)).foregroundStyle(lit ? Theme.fg : Theme.fg2)
        }
        .padding(.leading, 40 * u)
        .padding(.trailing, 40 * u)
        .frame(height: 220 * u)
        // the card's corners follow the icon's: its radius + the 40 around it (macos' icon sits inside its own margin)
        .rowGlass(lit, radius: (Platform.ios ? 72 : 79) * u, rest: Color.white.opacity(0.06))
        .scaleEffect(lit ? (Theme.touch ? 0.98 : 1.02) : 1)
        .animation(Theme.lift, value: lit)
        .contentShape(.rect)
        .hover { over = $0 }
        #if !os(macOS)
        .pressBox(box)
        #endif
    }
}

/// one settings line (qml Toggle): label + detail, a value, a rank badge or a switch; white when focused
struct SettingsRow: View {
    let line: SettingsModel.Line
    let focused: Bool
    /// a finger down on it (reset when a scroll takes the touch)
    @State private var box = PressRect()
    private var down: Bool { box.down }
    @State private var over = false
    /// a finger sees no focus, only the press (qml foc); the mouse only while it's on it
    private var lit: Bool { inert && PointerMode.shared.on ? false : Theme.touch ? down : Theme.lit(focused, over) }
    let u: CGFloat
    /// the focus lift; 1 inside tight panels (the setup list)
    var grow: CGFloat = 1.02
    /// the one that's on, in a list to pick from
    var dot = false
    /// nothing to do on it: lit for keys only, never under a finger or the mouse
    var inert = false
    /// a smaller switch, for a line that stands alone
    var small = false
    /// a slider line's new value (a drag)
    var slid: ((Int) -> Void)? = nil
    /// a popup's option: what a finger that slid onto it picks
    var option: (() -> Void)?
    /// a line that can be dragged into another place: its list's mover, and which line it is
    var mover: Reorder?
    var at = 0
    private var held: Bool { mover?.holds(at) == true && line.grip }
    private var wideSlider: Bool { line.slider && Platform.ios && !Platform.tv }
    /// a finger or a mouse: the grip where the number is
    private var grips: Bool { line.grip && mover != nil && PointerMode.shared.on && !Platform.tv }

    var body: some View {
        let lit = lit || held
        HStack(spacing: 18 * u) {
            // a wide logo before the text (the tmdb credit)
            if line.kind == "tmdb", let img = Platform.bundled("tmdb", "pdf") {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(height: 30 * u)
                    .padding(.trailing, 8 * u)
            }
            if !line.symbol.isEmpty {
                Image(systemName: line.symbol).font(.system(size: 27 * u, weight: .regular))
                    .foregroundStyle(lit ? Theme.fg : Theme.fg2)
                    .frame(width: 36 * u)
                    .overlay(alignment: .bottomTrailing) {
                        if !line.mark.isEmpty {
                            let plus = line.mark == "plus"
                            Circle().fill(plus ? Theme.fg : Theme.accent)
                                .overlay { if plus { Image(systemName: "plus").font(.system(size: 11 * u, weight: .heavy)).foregroundStyle(.black) } }
                                .frame(width: (plus ? 19 : 15) * u, height: (plus ? 19 : 15) * u)
                                .overlay(Circle().stroke(Color.black, lineWidth: 2.5 * u))
                                .offset(x: (plus ? 5 : 3) * u, y: (plus ? 5 : 3) * u)
                        }
                    }
                    .opacity(line.dim && !lit ? 0.45 : 1)
            }
            VStack(alignment: .leading, spacing: 4 * u) {
                if !line.label.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 18 * u) {
                        Text(line.label).font(Theme.text(26 * u, line.badge == "1" ? .bold : .medium)).foregroundStyle(Theme.fg)
                            .opacity(line.dim && !lit ? 0.45 : 1)
                            // one word never breaks in two (an ipad's narrow menu)
                            .lineLimit(Theme.touch && line.label.contains(" ") ? 2 : 1)
                            .minimumScaleFactor(0.8)
                        // beside the name, so every slider is as long as the row
                        if wideSlider {
                            Spacer(minLength: 0)
                            Text(line.value).font(Theme.text(24 * u)).foregroundStyle(lit ? Theme.fg : Theme.fg2)
                                .lineLimit(1).fixedSize()
                        }
                    }
                }
                if !line.detail.isEmpty {
                    // other words (the library on or off): one fades into the other, their letters never morph
                    ZStack(alignment: .topLeading) {
                        Text(line.detail).font(Theme.text(20 * u))
                            .foregroundStyle(lit ? Theme.fg2 : Theme.fg3)
                            .lineLimit(lit || Theme.touch ? 8 : 2)
                            .id(line.detail)
                            .transition(.opacity)
                    }
                }
                // phones and ipads: the slider gets the whole width, under the words
                if wideSlider {
                    SlideTrack(line: line, lit: lit, u: u, slid: slid, wide: true).padding(.top, 6 * u)
                }
            }
            // the text sets the height (qml Toggle), the switch sits inside it
            .padding(.vertical, 20 * u)
            if !wideSlider { Spacer(minLength: 12 * u) }
            if !line.badge.isEmpty {
                Circle().fill(Theme.accent).frame(width: 40 * u, height: 40 * u)
                    .overlay { Text(line.badge).font(Theme.rounded(22 * u, .bold)).foregroundStyle(Theme.focusFg) }
                    .opacity(grips ? 0 : 1)
                    .overlay {
                        Image(systemName: "line.3.horizontal").font(.system(size: 27 * u, weight: .medium))
                            .foregroundStyle(lit ? Theme.fg : Theme.fg2)
                            .opacity(grips ? 1 : 0)
                    }
                    .animation(.easeOut(duration: 0.14), value: grips)
                    .overlay {
                        if grips, let mover {
                            Color.clear.frame(width: max(76 * u, 48), height: 84 * u).contentShape(.rect)
                                .modifier(Carry(mover: mover, i: at, hold: 0))
                        }
                    }
            }
            if dot { Circle().fill(Theme.accent).frame(width: 14 * u, height: 14 * u).padding(.trailing, 4 * u) }
            if line.checkable {
                #if os(tvOS)
                // apple tv has no switch of its own: the tv ui's
                Capsule()
                    .fill(line.checked ? Theme.accentFill : Color.white.opacity(lit ? 0.28 : 0.2))
                    .frame(width: 84 * u, height: 48 * u)
                    .overlay(alignment: line.checked ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 40 * u, height: 40 * u).padding(4 * u)
                    }
                    .animation(.spring(response: 0.3, dampingFraction: 0.6), value: line.checked)
                #else
                // the system's liquid glass switch; the row flips it (keys, a click or a tap)
                Toggle("", isOn: .constant(line.checked))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(Theme.accentFill)
                    #if os(macOS)
                    .controlSize(small ? .small : .large)
                    #else
                    .scaleEffect(small ? 0.78 : 1, anchor: .trailing)
                    #endif
                    .allowsHitTesting(false)
                #endif
            } else if wideSlider {
                EmptyView()
            } else if line.slider {
                Text(line.value).font(Theme.text(24 * u)).foregroundStyle(lit ? Theme.fg : Theme.fg2)
                    .frame(minWidth: 150 * u, alignment: .trailing)
                SlideTrack(line: line, lit: lit, u: u, slid: slid)
            } else if !line.value.isEmpty {
                Text(line.value).font(Theme.text(24 * u)).foregroundStyle(lit ? Theme.fg : Theme.fg2)
                    // copy turning into copied can't push the text next to it onto a new line
                    .frame(minWidth: 100 * u, alignment: .trailing)
            }
        }
        .padding(.horizontal, 30 * u)
        .frame(maxWidth: .infinity, minHeight: (line.detail.isEmpty ? 84 : 108) * u, alignment: .leading)
        .rowGlass(lit, radius: 24 * u, dim: line.dim)
        .scaleEffect(held ? 1 : lit ? (Theme.touch ? 0.98 : grow) : 1)
        .animation(Theme.lift, value: lit)
        .contentShape(.rect)
        .hover { over = $0 }
        #if !os(macOS)
        .slides(box, option)
        #endif
    }
}

/// a settings slider: the system's where there's a pointer or a finger, drawn on apple tv (keys only)
struct SlideTrack: View {
    let line: SettingsModel.Line
    let lit: Bool
    let u: CGFloat
    var slid: ((Int) -> Void)?
    /// the row's whole width (under the words, for a finger)
    var wide = false

    var body: some View {
        #if os(tvOS)
        let f = line.hi > line.lo ? CGFloat(line.num - line.lo) / CGFloat(line.hi - line.lo) : 0
        let knob = 32 * u, w = 300 * u
        ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.2)).frame(height: 8 * u)
            Capsule().fill(Theme.accent).frame(width: knob / 2 + f * (w - knob), height: 8 * u)
            if line.lo < 0, line.hi > 0 {
                Capsule().fill(Color.white.opacity(0.4)).frame(width: 3 * u, height: 22 * u)
                    .offset(x: knob / 2 + CGFloat(-line.lo) / CGFloat(line.hi - line.lo) * (w - knob) - 1.5 * u)
            }
            Circle().fill(.white).frame(width: knob, height: knob)
                .offset(x: f * (w - knob))
        }
        .frame(width: w, height: 40 * u)
        .animation(.easeOut(duration: 0.12), value: line.num)
        #else
        Slider(value: Binding(get: { Double(line.num) }, set: { v in
            let n = Int((v / Double(line.by)).rounded()) * line.by
            if n != line.num { slid?(n) }
        }), in: Double(line.lo)...Double(line.hi))
        .tint(Theme.accent)
        .frame(width: wide ? nil : 300 * u)
        .frame(maxWidth: wide ? .infinity : nil)
        #endif
    }
}
