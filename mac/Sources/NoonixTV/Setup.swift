import SwiftUI

/// first run (and settings › about), qml Setup: a few calm steps over the app itself, blurred in a
/// window in the middle; when it's done that window zooms in and comes into focus. every step works
/// with the arrows alone: up / down through the lines, ok on a line, down to continue
@MainActor @Observable
final class SetupModel {
    typealias Line = SettingsModel.Line
    static let allSteps = ["language", "welcome", "terms", "profiles", "videos", "trakt", "audio", "subtitles", "background", "playback", "benchmark", "quality", "theme", "done"]
    /// set up before, the terms are new (or changed): just them
    var termsOnly = false
    /// ios: nothing runs in the background or at login, the window is the screen
    var steps: [String] { termsOnly ? ["terms"] : Platform.ios ? Self.allSteps.filter { $0 != "background" && $0 != "playback" } : Self.allSteps }
    static var titles: [String: String] { [
        "language": L("Choose your language"),
        "welcome": L("Welcome to Noonix TV"), "terms": L("Before you start"), "profiles": L("Who watches here?"), "videos": L("Your videos"), "trakt": L("Trakt"),
        "audio": L("Audio languages"), "subtitles": L("Subtitles"), "background": L("Stay signed in"),
        "playback": L("This Mac"), "benchmark": L("Speed check"), "quality": L("Picture quality"), "theme": L("Choose a theme"), "done": L("You're all set"),
    ] }


    var step = 0 { didSet { if step != oldValue { mover.rest() } } }
    /// languages turned off since the step opened, the last one first
    private var dropped: [String: [String]] = [:]
    @ObservationIgnored let mover = Reorder()
    private func ordered(_ a: Int, _ b: Int) {
        guard let app = AppModel.current,
              let m = Langs.moved(lines(app: app), a, b, in: { $0 == "languages" ? languages : subtitles }) else { return }
        if m.list == "languages" { languages = m.codes } else { subtitles = m.codes }
    }
    var info: [String: Any]?
    var appS: [String: Any] = [:]
    var languages: [String] = ["en", "original"]
    var subtitles: [String] = ["en"]
    var langOptions: [String: Any]?
    var quality: [String: Any]?
    let speed = SpeedCheckModel()
    @ObservationIgnored private var benchAsked = false
    @ObservationIgnored private var skipSure = false
    @ObservationIgnored private var noSourceSure = false
    var busy = false
    var code: TraktCodeModel?
    var codeProfile = 0
    var loginOn = LoginItem.on
    // the focus: a line of the list, or the buttons (0 continue, 1 back)
    var index = 0
    var onButtons = true
    var button = 0
    /// the line to land on when the lines are rebuilt (-1: the step's first)
    var keepIndex = -1
    /// along a line of tiles
    var col = 0
    /// the themes on their step: a few, the one that's on among them; the rest are in settings
    private let offered: [Look] = {
        let few = Array(Look.all.prefix(6))
        return few.contains(Look.now) ? few : few.dropLast() + [Look.now]
    }()
    // the finish zoom
    var paneOpacity: Double = 1
    var reveal: CGFloat = 0
    /// the steps that are built: the one that's on, while they slide the one before it, and at rest the next one,
    /// off screen: made only at the tap it kept the slide waiting
    private(set) var panes = [0]
    @ObservationIgnored private var ahead: Task<Void, Never>?
    private var leaving: Int?
    /// how far that slide is (1: there), and which way it goes
    private(set) var slid: CGFloat = 1
    private var dir: CGFloat = 1
    private(set) var turning = false
    /// where step n stands, in pages
    func place(_ n: Int) -> CGFloat { n == step ? dir * (1 - slid) : n == leaving ? -dir * slid : 1 }
    private func buildAhead() {
        guard Platform.ios, !Platform.tv, !termsOnly, step + 1 < steps.count else { return }
        ahead = Task {
            try? await Task.sleep(for: .milliseconds(350))
            while FingerDown.shared.held, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
            if !Task.isCancelled, !turning { panes = [step, step + 1] }
        }
    }

    var name: String { name(step) }
    func name(_ n: Int) -> String { steps[safe: n] ?? "" }
    var acc: [String: Any] { info?["accounts"] as? [String: Any] ?? [:] }
    private func account(_ k: String) -> [String: Any] { acc[k] as? [String: Any] ?? [:] }
    private func appOn(_ k: String) -> Bool { appS[k] as? Bool != false }
    private var profiles: [[String: Any]] { info?["profiles"] as? [[String: Any]] ?? [] }
    /// trakt with nobody signed in: continue reads "skip for now"
    var skippable: Bool { name == "trakt" && !profiles.contains { $0["trakt"] as? String == "own" } }

    private func json(_ m: String, _ a: [String: Any] = [:]) async -> Any? {
        guard let d = try? await Core.shared.raw(m, a) else { return nil }
        return try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed])
    }

    /// what still keeps the app from working (the done step says it instead of "all set")
    func gaps(_ flow: SourcesFlow) -> [String] {
        var g: [String] = []
        let tm = account("tmdb")
        if !tm.isEmpty, tm["set"] as? Bool != true { g.append(L("Home stays empty without a TMDB key (Your videos step)")) }
        if !flow.hasSources { g.append(Platform.tv ? L("Nothing to play yet: add a network share or a source (Your videos step)") : L("Nothing to play yet: pick a video folder or add a source (Your videos step)")) }
        let ds = flow.acc["debrids"] as? [[String: Any]] ?? []
        if let m = ds.first(where: { $0["wanted"] as? Bool == true && $0["set"] as? Bool != true }) {
            g.append(L("An extension still needs your %1 key (Your videos step)", m["name"] as? String ?? ""))
        }
        return g
    }

    /// the terms, plain reading (qml Setup termsCol)
    static var terms: [String] { [
        L("Noonix TV is only a player. It comes with no videos and no sources: it plays the files on your Mac and whatever addons or extensions you add yourself."),
        L("You're responsible for what you watch and download with it. Only use videos you have the right to, and follow the laws where you live."),
        L("Noonix TV is free software (GNU GPL 3.0) and comes with no warranty. Full terms: github.com/dzeliks/noonix-tv › TERMS.md"),
    ] }

    func blurb(_ flow: SourcesFlow, _ n: Int) -> String {
        switch name(n) {
        case "language": L("You can change it any time in Settings.")
        case "welcome": L("Your own movies and shows, and the sources you add, on this Mac. A few steps and you're watching.")
        case "terms": L("Please read this, then agree to go on.")
        case "profiles": L("Everyone gets their own Up Next, progress and language choices.")
        case "videos": Platform.tv
            ? L("Noonix TV plays the videos on your network and the sources you add yourself. Add a share from a NAS or computer (SMB, WebDAV or FTP); an addon or extension is optional.")
            : Platform.ios
            ? L("Noonix TV plays the videos on this Mac and the sources you add yourself. Copy your movies and shows into Files › Noonix TV; an addon or extension is optional.")
            : L("Noonix TV plays the videos on this Mac and the sources you add yourself. Pick the folders your movies and shows are in; an addon or extension is optional.")
        case "trakt": Theme.say(L("Optional: Trakt keeps what you watched in sync. OK on a profile signs it in or out, or skip it for now."),
                                L("Optional: Trakt keeps what you watched in sync. Tap a profile to sign it in or out, or skip it for now."))
        case "audio": PointerMode.shared.on ? L("The languages you like to hear. Drag them into order: Noonix TV picks the audio track by it.")
            : L("The languages you like to hear, best first. Noonix TV picks the audio track in this order. Right jumps to Continue.")
        case "subtitles": PointerMode.shared.on ? L("The subtitle languages you want. Drag them into order: Noonix TV turns on the first one a video has and can find the ones it doesn't.")
            : L("Subtitle languages, best first. Noonix TV turns on the first one a video has and can find the ones it doesn't. Right jumps to Continue.")
        case "background": L("Logins expire when nothing uses them for a while. Noonix TV can check them once a day.")
        case "playback": L("These can be changed any time in Settings.")
        case "benchmark": L("How fast this internet connection and this Mac are. The next step picks a picture quality from it.")
        case "quality": L("Picked from the speed check. Higher ones may stutter here, lower ones always play smoothly. Sources above it still show, last and marked. You can change it in Settings.")
        case "theme": L("You'll find more in Settings › Appearance.")
        default: gaps(flow).isEmpty ? L("That's everything. You can change any of it later in Settings.") : L("Almost there. You can start now and add the rest later in Settings.")
        }
    }

    private func traktName(_ mode: String?) -> String {
        mode == "own" ? L("Signed in") : info?["traktRelogin"] as? Bool == true ? L("Sign in once more: Trakt now connects through Noonix TV itself") : L("Not signed in")
    }

    // ---- the step's lines
    func lines(app: AppModel, _ n: Int? = nil) -> [Line] {
        var out: [Line] = []
        guard let s = info else { return out }
        switch name(n ?? step) {
        case "language":
            out.append(Line(label: "English", checkable: true, checked: UILang.shared.code == "en", act: "uilang:en"))
            out.append(Line(label: "Srpski", checkable: true, checked: UILang.shared.code == "sr", act: "uilang:sr"))
        case "profiles":
            for (i, p) in profiles.enumerated() {
                out.append(Line(label: p["name"] as? String ?? "", detail: p["trakt"] as? String == "own" ? traktName("own") : "", value: "›", act: "edit:\(i)"))
            }
            out.append(Line(label: L("Add Profile"), value: "+", act: "add"))
            out = Line.marked(out)
        case "videos":
            out = app.flow.lines + app.flow.debridLines + app.flow.torrentLines
            let tm = account("tmdb")
            if !tm.isEmpty, tm["builtin"] as? Bool != true {
                let set = tm["set"] as? Bool == true
                out.append(Line(label: L("Movie and show info"), header: true))
                out.append(Line(label: L("TMDB key"), detail: set ? L("Set up") : L("A free API key from themoviedb.org › Settings › API. Without it home stays empty"),
                                value: set ? L("Change") : L("Add"), act: "cred:TMDB_API_KEY", symbol: "key"))
            }
        case "trakt":
            for p in profiles {
                let id = (p["id"] as? NSNumber)?.intValue ?? 0, mode = p["trakt"] as? String ?? "none"
                let waiting = code != nil && codeProfile == id
                out.append(Line(label: p["name"] as? String ?? "", detail: waiting ? L("Waiting for the code below") : traktName(mode), value: "›", act: "trakt:\(id):\(mode)"))
            }
        case "audio":
            guard let opts = langOptions?["audio"] as? [[String: Any]] else { break }
            out = Langs.lines("languages", opts, chosen: languages, dropped: dropped["languages"] ?? [])
        case "subtitles":
            guard let opts = langOptions?["subtitles"] as? [[String: Any]] else { break }
            // the free sources need nothing; an opensubtitles.com key or titlovi.com account stays in settings › accounts
            out.append(Line(label: L("Find extra subtitles"), detail: L("For languages the video doesn't have: free, from several subtitle sites"),
                            checkable: true, checked: appOn("extra_subs"), act: "app:extra_subs"))
            out.append(Line(label: L("Balkan mode"), detail: L("Treats Serbian, Croatian and Bosnian as one choice and always picks the best of them"),
                            checkable: true, checked: s["balkanOn"] as? Bool == true, act: "balkan"))
            out += Langs.lines("subtitles", opts, chosen: subtitles, dropped: dropped["subtitles"] ?? [])
        case "background":
            let k = s["keepalive"] as? [String: Any] ?? [:]
            // on by default: a fresh setup gets it when it finishes, unless turned off here
            let on = k["installed"] as? Bool == true || (k["chosen"] is NSNull && k["scheduler"] as? Bool != false)
            if k["scheduler"] as? Bool == false {
                out.append(Line(label: L("Checked while Noonix TV is open"), detail: L("Logins are checked whenever the app runs")))
            } else {
                out.append(Line(label: L("Check logins once a day (Recommended)"), detail: L("Trakt, OpenSubtitles and your debrid keys, even on days Noonix TV stays closed"),
                                checkable: true, checked: on, act: "keepalive"))
            }
        case "playback":
            out.append(Line(label: L("Open at login"), detail: L("Starts Noonix TV when you sign in, handy on a Mac made for the TV"),
                            checkable: true, checked: loginOn, act: "login"))
            out.append(Line(label: L("Match the screen's refresh rate"), detail: L("24 / 25 / 50 / 60 Hz for each video, never the resolution or HDR"),
                            checkable: true, checked: appS["refresh_match"] as? Bool == true, act: "refresh"))
        case "benchmark":
            let sp = speed
            out.append(Line(label: L("Speed check"),
                            detail: sp.running ? L("Measuring…") : !sp.headline.isEmpty ? L("You can watch up to %1", sp.headline) + (sp.why.isEmpty ? "" : "  ·  " + sp.why) : L("Not measured yet"),
                            value: sp.running ? "…" : L("Run"), act: "bench"))
            if let m = sp.netValue {
                out.append(Line(label: L("Internet"), detail: L("%1 Mbit/s down", String(Int(m.rounded()))), value: sp.netZones[safe: sp.netZone]?.label ?? "", act: "bench"))
            }
            if let p = sp.devValue {
                out.append(Line(label: L("Device"), detail: SpeedCheckModel.devText(p), value: sp.devZones[safe: sp.devZone]?.label ?? "", act: "bench"))
            }
        case "quality":
            out = SettingsModel.qualityLines(quality, setup: true)
        case "theme":
            out = SettingsModel.themeTiles(offered, 3)
        case "done":
            out = gaps(app.flow).map { Line(label: $0) }
        default:
            break
        }
        return out
    }

    // ---- data
    func open(app: AppModel) async {
        step = 0; panes = [0]; slid = 1
        mover.lines = { [weak self, weak app] in app.flatMap { self?.lines(app: $0) } ?? [] }
        mover.commit = { [weak self] in self?.ordered($0, $1) }
        paneOpacity = 1; reveal = 0
        onButtons = true; button = 0
        app.flow.changed = { [weak self, weak app] in Task { await self?.refresh(app: app) } }
        await refresh(app: app)
        await loadLangs()
        langOptions = await json("languages.options") as? [String: Any]
        buildAhead()
    }

    /// asked again once there's a profile: before that there's no answer, and the language steps save what's here
    private func loadLangs() async {
        if let p = await json("sources.prefs") as? [String: Any] {
            languages = p["languages"] as? [String] ?? languages
            subtitles = p["subtitles"] as? [String] ?? subtitles
        }
    }

    func refresh(app: AppModel? = nil) async {
        async let i = json("setup.state")
        async let st = json("settings.app")
        if let app { await app.flow.load() }
        info = await i as? [String: Any] ?? info
        appS = await st as? [String: Any] ?? appS
        loginOn = LoginItem.on
    }

    private func setApp(_ k: String, _ v: Any) {
        appS[k] = v
        Task { _ = await json("settings.setApp", ["key": k, "value": v]) }
    }

    /// first: set up in serbian, balkan mode leads the subtitles and english follows
    private func balkan(_ on: Bool, first: Bool = false) async {
        _ = await json("setup.setBalkan", ["on": on, "first": first])
        await refresh()
        langOptions = await json("languages.options") as? [String: Any] ?? langOptions
        await loadLangs()
    }

    func run(_ l: Line, app: AppModel) {
        keepIndex = index
        let a = l.act
        if app.flow.run(a, app: app) { return }
        if a.hasPrefix("uilang:") {
            let c = String(a.dropFirst(7))
            UILang.shared.set(c)
            setApp("ui_lang", c)
            // serbian: balkan mode on (and first), so the subtitles step already shows it picked
            if c == "sr", info?["balkanOn"] as? Bool != true { Task { await balkan(true, first: true) } }
        } else if a.hasPrefix("theme:") {
            Look.pick(String(a.dropFirst(6)))
            setApp("theme", Look.now.id)
        } else if a == "refresh" {
            setApp("refresh_match", appS["refresh_match"] as? Bool != true)
        } else if a == "add" {
            app.addProfile { [weak self] in Task { await self?.refresh(); await self?.loadLangs() } }
        } else if a.hasPrefix("edit:"), let i = Int(a.dropFirst(5)), let p = profiles[safe: i], let id = (p["id"] as? NSNumber)?.intValue {
            let profile = Profile(id: id, name: p["name"] as? String ?? "", color: p["color"] as? String ?? "green",
                                  trakt: p["trakt"] as? String ?? "", avatar: p["avatar"] as? String)
            app.editProfile(profile) { [weak self] in Task { await self?.refresh() } }
        } else if a.hasPrefix("trakt:") {
            let parts = a.split(separator: ":").map(String.init)
            let id = Int(parts[1]) ?? 0
            // signed in -> out; out -> sign in with a code
            if parts[2] == "own" {
                Task { _ = await json("profiles.setTrakt", ["id": id, "mode": "none"]); await refresh() }
            } else {
                code?.cancel()
                codeProfile = id
                let c = TraktCodeModel(profile: id, name: "")
                code = c
                c.start { [weak self] ok, say in
                    self?.code = nil
                    if let say { app.toast(say) }
                    if ok { Task { await self?.refresh(); await app.loadProfiles() } }
                    if let local = c.local { app.traktChoice = TraktChoiceModel(profile: id, local: local) }
                }
            }
        } else if a == "bench" {
            speed.measured = { [weak self] in Task { self?.quality = await self?.json("quality.options") as? [String: Any] ?? self?.quality } }
            speed.open(auto: speed.netValue == nil || speed.devValue == nil, app: app)
        } else if a == "quality:onopen" {
            Task {
                // setup: no pick yet counts as recommended
                let auto = quality?["auto"] as? Bool == true || quality?["chosen"] as? Bool != true
                let on = !(auto && quality?["checkOnOpen"] as? Bool == true)
                if on { _ = await json("quality.set", ["id": "auto"]) }
                _ = await json("settings.setApp", ["key": "bench_on_open", "value": on])
                quality = await json("quality.options") as? [String: Any] ?? quality
            }
        } else if a.hasPrefix("quality:") {
            Task { quality = await json("quality.set", ["id": String(a.dropFirst(8))]) as? [String: Any] ?? quality }
        } else if a.hasPrefix("lang:") {
            let p = a.split(separator: ":").map(String.init)
            // serbian, croatian or bosnian subtitles: balkan mode picks the best of the three
            if p[1] == "subtitles", ["sr", "hr", "bs"].contains(p[2]), info?["balkanOn"] as? Bool != true, !l.checked {
                Task { await balkan(true) }
            } else {
                var list = p[1] == "languages" ? languages : subtitles, off = dropped[p[1]] ?? []
                Langs.toggle(p[2], &list, &off)
                withAnimation(.smooth(duration: 0.34)) {
                    dropped[p[1]] = off
                    if p[1] == "languages" { languages = list } else { subtitles = list }
                }
                if !Input.pointing { index = Langs.next(lines(app: app), a, index); keepIndex = index }
            }
        } else if a == "login" {
            Task {
                do {
                    try await LoginItem.toggle()
                } catch {
                    app.toast(L("Couldn't change it: move Noonix TV to Applications first"))
                }
                loginOn = LoginItem.on
            }
        } else if a == "keepalive" {
            busy = true
            Task {
                if await json(l.checked ? "keepalive.remove" : "keepalive.install") == nil { app.toast(L("Couldn't change the daily check")) }
                busy = false
                await refresh()
            }
        } else if a.hasPrefix("cred:") {
            app.enterCredential(String(a.dropFirst(5))) { [weak self] in Task { await self?.refresh(app: app) } }
        } else if a.hasPrefix("app:") {
            let k = String(a.dropFirst(4))
            setApp(k, !appOn(k))
        } else if a == "balkan" {
            Task { await balkan(!l.checked) }
        }
    }

    // ---- steps
    /// covered: said yes on a card over the step, it's gone under that and the next one comes in as the card goes
    func next(app: AppModel, covered: Bool = false) {
        if turning { return }
        // opened in serbian (the system's language) and left as it was
        if name == "language", UILang.shared.code == "sr", let info, info["balkanOn"] as? Bool != true {
            Task { await balkan(true, first: true) }
        }
        if name == "profiles", profiles.isEmpty {
            app.addProfile { [weak self] in Task { await self?.refresh(); await self?.loadLangs() } }
            return
        }
        // no addon or extension: say plainly what that leaves, once. neutral on purpose: own videos
        // are a full answer, nothing here points anywhere
        if name == "videos", app.flow.addons.isEmpty, app.flow.exts.isEmpty, !noSourceSure {
            app.confirm = ConfirmModel(
                title: L("Continue without an addon or extension?"),
                detail: Platform.tv ? L("Noonix TV will play only the videos on your network shares. You can add an addon or extension any time in Settings › Sources.")
                    : Platform.ios ? L("Noonix TV will play only the videos you copy into Files › Noonix TV. You can add an addon or extension any time in Settings › Sources.")
                    : L("Noonix TV will play only the videos in your folders. You can add an addon or extension any time in Settings › Sources."),
                symbol: "puzzlepiece.extension", ok: L("Continue"), cancel: L("Add One"),
                yes: { [weak self, weak app] in
                    guard let self, let app else { return }
                    self.noSourceSure = true
                    self.next(app: app, covered: true)
                },
                no: { [weak self, weak app] in
                    guard let self, let app else { return }
                    // back or a tap outside land here too: only the focus moves to the add line
                    if let i = self.lines(app: app).firstIndex(where: { $0.act == "src:url" }) { self.onButtons = false; self.index = i; self.keepIndex = i }
                })
            return
        }
        // on without a reading: say what that risks, once
        if name == "benchmark", !speed.running, speed.netValue == nil, speed.devValue == nil, !skipSure {
            app.confirm = ConfirmModel(
                title: L("Skip the speed check?"),
                detail: L("Without it Noonix TV can only guess what this connection and this device can play, so some videos may stutter or not play at all. You can set the picture quality yourself any time in Settings › Quality."),
                symbol: "gauge.with.needle", ok: L("Skip Anyway"), cancel: L("Run It"),
                yes: { [weak self, weak app] in
                    guard let self, let app else { return }
                    self.skipSure = true
                    self.next(app: app, covered: true)
                },
                no: { [weak self, weak app] in
                    guard let self, let app else { return }
                    self.speed.measured = { [weak self] in Task { self?.quality = await self?.json("quality.options") as? [String: Any] ?? self?.quality } }
                    self.speed.open(auto: true, app: app)
                })
            return
        }
        // continuing without a pick keeps automatic: it follows the speed check from then on
        if name == "quality", let q = quality, q["chosen"] as? Bool != true {
            Task { quality = await json("quality.set", ["id": "auto"]) as? [String: Any] ?? quality }
        }
        if name == "audio" || name == "subtitles" {
            let l = languages, s = subtitles
            Task { _ = await json("setup.setLanguages", ["languages": l, "subtitles": s]) }
        }
        // set up again with an icon that goes with the theme (ios says so each time it changes: once, on the way out)
        if name == "theme", appS["app_icon"] as? String == "dynamic" { AppIcon.put("dynamic") }
        if name == "terms" {
            Task {
                _ = await json("setup.agree")
                if termsOnly { await finish(app: app) }
            }
            if termsOnly { return }
        }
        if name == "done" {
            Task {
                _ = await json("setup.finish")
                await finish(app: app)
            }
            return
        }
        go(step + 1, app: app, covered: covered)
    }

    func back(app: AppModel) {
        if code != nil { code?.cancel(); code = nil; return }
        if step > 0 { go(step - 1, app: app) }
    }

    /// steps slide as pages side by side: the next one is made off screen first (it takes a few frames), then both move
    private func go(_ n: Int, app: AppModel, covered: Bool = false) {
        guard !turning, n >= 0, n < steps.count else { return }
        turning = true
        ahead?.cancel()
        let old = step
        dir = n > step ? 1 : -1
        #if canImport(UIKit)
        let still = UIAccessibility.isReduceMotionEnabled
        #else
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #endif
        slid = 0
        leaving = old
        step = n
        panes = covered || still ? [n] : [old, n]
        keepIndex = -1
        col = 0
        onButtons = true
        button = 0
        index = firstLine(app: app)
        Task {
            if still { slid = 1 } else {
                await calm(most: 0.25)
                Dev.mark("slide")
                withAnimation(.smooth(duration: 0.42)) { slid = 1 }
                try? await Task.sleep(for: .milliseconds(430))
                Dev.mark("slid")
            }
            panes = [n]
            leaving = nil
            // (the step sliding out keeps its list as it was)
            if !dropped.isEmpty { dropped = [:] }
            turning = false
            // after the slide: the speed check's sheet and its work don't fight the step coming in
            entered()
            buildAhead()
        }
    }

    private func entered() {
        if name == "benchmark", !benchAsked, let app = AppModel.current {
            benchAsked = true
            speed.measured = { [weak self] in Task { self?.quality = await self?.json("quality.options") as? [String: Any] ?? self?.quality } }
            speed.open(auto: true, app: app)
        }
        if name == "quality" { Task { quality = await json("quality.options") as? [String: Any] ?? quality } }
        if name == "trakt" || name == "profiles" { Task { await refresh() } }
    }

    /// done: the words go, the app's window zooms in to the whole screen and sharpens
    private func finish(app: AppModel) async {
        withAnimation(.easeIn(duration: 0.2)) { paneOpacity = 0 }
        try? await Task.sleep(for: .milliseconds(200))
        withAnimation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.62)) { reveal = 1 }
        try? await Task.sleep(for: .milliseconds(620))
        app.setup = nil
        app.settings.section = 0
        await app.loadProfiles()
        for r in app.rails.values { r.refreshPersonal() }
        app.choose(app.page)
        // the terms only, at launch: who's watching comes after them
        if termsOnly, !app.autoLogin, app.profiles?.profiles.isEmpty == false { app.openPicker() }
    }

    var nextLabel: String {
        name == "done" ? L("Start Watching") : name == "welcome" ? L("Get Started") : name == "terms" ? L("I Agree") : skippable ? L("Skip for Now") : L("Continue")
    }

    private func firstLine(app: AppModel) -> Int { lines(app: app).firstIndex { !$0.header } ?? 0 }

    // ---- keys
    func key(_ k: Key, app: AppModel) -> Bool {
        let ls = lines(app: app)
        if k == .back { back(app: app); return true }
        if onButtons {
            switch k {
            case .up:
                // the line just above the buttons, or where the focus was in the list
                if !ls.isEmpty {
                    onButtons = false
                    if keepIndex < 0 {
                        var i = ls.count - 1
                        while i > 0, ls[i].header { i -= 1 }
                        index = i; keepIndex = i
                    } else if ls[safe: index]?.header != false {
                        index = firstLine(app: app)
                    }
                }
            case .left: button = 0
            case .right: if step > 0 { button = 1 }
            case .ok: if button == 0 { next(app: app) } else { back(app: app) }
            default: break
            }
            return true
        }
        switch k {
        case .up:
            var i = index - 1
            while i >= 0, ls[i].header { i -= 1 }
            if i >= 0 { index = i; keepIndex = i }
        case .down:
            var i = index + 1
            while i < ls.count, ls[i].header { i += 1 }
            if i >= ls.count { onButtons = true; button = 0 } else { index = i; keepIndex = i }
        case .left: if col > 0 { col -= 1 }
        case .right: if let l = ls[safe: index], col < l.cells.count - 1 { col += 1 } else { onButtons = true; button = 0 }
        case .ok:
            if let l = ls[safe: index], let c = l.cells[safe: min(col, l.cells.count - 1)] { run(.init(label: c.label, act: c.act), app: app) }
            else if let l = ls[safe: index], !l.header { run(l, app: app) }
        default: break
        }
        return true
    }
}

struct SetupView: View {
    @Environment(AppModel.self) private var app
    let model: SetupModel

    var body: some View {
        let u = app.u
        ZStack(alignment: .bottom) {
            ForEach(model.panes, id: \.self) { n in
                SetupPane(model: model, step: n)
                    // the step moves as one piece: a part placed during the slide went its own way
                    .geometryGroup()
                    .modifier(PaneSlide(model: model, step: n, way: app.size.width + 60 * u))
                    .allowsHitTesting(!model.turning && n == model.step)
                    .accessibilityHidden(n != model.step)
                    // gone at once: the card over it closing faded it out, the step before flashed up under it
                    .transition(.identity)
            }
            // upright they're the same on every step: they stay, the steps slide by over them
            if app.upright {
                uprightButtons()
                    .frame(width: app.size.width - 40)
                    .padding(.bottom, SetupPane.bottomPad(u))
            }
        }
        .opacity(model.paneOpacity)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// back as a circle, the way on as wide as the page
    private func uprightButtons() -> some View {
        HStack(spacing: 10) {
            if model.step > 0 {
                Button { model.back(app: app) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.fg).frame(width: 50, height: 50)
                }
                .buttonStyle(RoundGlass(look: .tinted(.white.opacity(0.12))))
                .transition(.opacity)
            }
            Button { Haptics.soft(0.6); model.next(app: app) } label: {
                ZStack {
                    Text(model.nextLabel).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.focusFg)
                        .id(model.nextLabel).transition(.opacity)
                }
                .frame(maxWidth: .infinity).frame(height: SetupPane.uprightH)
                .background(Capsule().fill(.white))
            }
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.24), value: model.step)
    }
}

/// only this reads how far the slide is: the step under it isn't laid out again for it
private struct PaneSlide: ViewModifier {
    let model: SetupModel
    let step: Int
    let way: CGFloat
    func body(content: Content) -> some View { content.offset(x: model.place(step) * way) }
}

/// one step: its words, its lines, and (not upright) the buttons under them
private struct SetupPane: View {
    @Environment(AppModel.self) private var app
    let model: SetupModel
    let step: Int
    @State private var listH: CGFloat = 0
    private var on: Bool { step == model.step }
    static let uprightH: CGFloat = 50
    @MainActor static func bottomPad(_ u: CGFloat) -> CGFloat { max(40 * u, Theme.safeBottom + 28 * u) }

    var body: some View {
        let u = app.u
        let lines = model.lines(app: app, step)
        let paneW = paneW(u)
        let bottomPad = Self.bottomPad(u)
        // a step taller than the screen: it scrolls, the buttons stay at the bottom. a
        // phone always: switching layouts by the measured height jumped the box for a frame
        let up = app.upright, buttonsH = up ? Self.uprightH : sideH
        let scrolls = up || app.short && (Platform.ios || headH + 22 * u + buttonsH + 80 * u > app.size.height)
        let under = buttonsH + 64 * u + bottomPad
        // upright: a step starts where a thumb reaches, its lines a bit over half the screen (a short one lower
        // still), and takes the whole screen as it's scrolled
        let low = max(max(Theme.safeTop, 20) + 28, app.size.height * 0.42 - wordsH - 22 * u, app.size.height - headH - under)
        Group {
            if scrolls {
                ZStack(alignment: .bottom) {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical) {
                            head(lines, u)
                                .frame(width: paneW, alignment: .leading)
                                // a short step sits in the middle, like the window it is elsewhere
                                .frame(minHeight: max(0, app.size.height - 40 * u - under), alignment: up ? .top : .center)
                                .padding(.top, up ? low : 40 * u)
                                .animation(model.turning || !settled ? nil : .easeOut(duration: 0.32), value: low)
                                .padding(.bottom, under)
                                .frame(maxWidth: .infinity)
                        }
                        .scrollIndicators(.never)
                        // the lines fade out where the buttons start (no shade: the ground is already dark,
                        // and a shade in the pane fading with each step pulsed the bottom of the screen)
                        .mask {
                            VStack(spacing: 0) {
                                // upright: out from under the clock too
                                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: up ? Theme.safeTop : 0)
                                Color.black
                                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 56 * u)
                                Color.clear.frame(height: buttonsH + bottomPad + 8 * u)
                            }
                        }
                        .onChange(of: model.index) { if !Input.pointing, !model.turning { withAnimation(.easeOut(duration: 0.14)) { proxy.scrollTo(lines[safe: model.index]?.place(model.index), anchor: .center) } } }
                    }
                    if !up {
                        sideButtons(u)
                            .frame(width: paneW, alignment: .leading)
                            .padding(.bottom, bottomPad)
                            .frame(maxWidth: .infinity)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 22 * u) {
                    head(lines, u)
                    sideButtons(u)
                }
                .frame(width: paneW, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { try? await Task.sleep(for: .milliseconds(600)); settled = true }
        .onChange(of: lines.count) {
            guard on else { return }
            // rebuilt lines keep the focus where it was (or the step's first); something just added
            // gets it instead
            var i = model.keepIndex < 0 ? (lines.firstIndex { !$0.header } ?? 0) : min(model.keepIndex, max(0, lines.count - 1))
            if !app.flow.focusAct.isEmpty, let added = lines.firstIndex(where: { $0.act == app.flow.focusAct }) {
                i = added
                model.keepIndex = added
                app.flow.focusAct = ""
            }
            model.index = i
        }
    }

    /// the page's own margins either side when the screen is narrower (an ipad held upright)
    private func paneW(_ u: CGFloat) -> CGFloat {
        app.upright ? app.size.width - 40 : min(1100 * u, app.size.width - Theme.plainMargin(u) - Theme.rightMargin(u))
    }
    @State private var headH: CGFloat = 0
    @State private var wordsH: CGFloat = 0
    @State private var sideH: CGFloat = 0
    /// up for a moment: what changes its height from now on moves
    @State private var settled = false

    private func head(_ lines: [SettingsModel.Line], _ u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 22 * u) {
            let up = app.upright, top = Theme.safeTop + 12
            VStack(alignment: .leading, spacing: 22 * u) {
                Text(L("Step %1 of %2", step + 1, model.steps.count)).font(Theme.text(23 * u, .medium)).foregroundStyle(Theme.fg3)
                    .opacity(model.termsOnly ? 0 : 1)
                Text(SetupModel.titles[model.name(step)] ?? "").font(Theme.display(56 * u, .bold)).foregroundStyle(Theme.fg)
                    .fixedSize(horizontal: false, vertical: true)
                Text(model.blurb(app.flow, step)).font(Theme.text(28 * u)).foregroundStyle(Theme.fg2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wordsH = $0 }
            // upright: they fade on their way out of the screen, before they'd run under the clock
            .visualEffect { c, g in
                c.opacity(up ? min(1, max(0, 1 - (top - g.frame(in: .scrollView).minY) / max(1, g.size.height * 0.7))) : 1)
            }
            Color.clear.frame(height: 8 * u)
            if !lines.isEmpty { list(lines, u) }
            if model.name(step) == "terms" { termsPanel(u) }
            if model.name(step) == "trakt", let c = model.code { codePanel(c, u) }
            Color.clear.frame(height: 10 * u)
        }
        // (past a screen it's all the same: a lazy list's height is a guess that changes as it's scrolled, and
        // every change laid the step out again)
        .onGeometryChange(for: CGFloat.self) { [H = app.size.height] g in min(g.size.height.rounded(), H) } action: { headH = $0 }
    }

    private func sideButtons(_ u: CGFloat) -> some View {
        HStack(spacing: 24 * u) {
            GlassButton(text: model.nextLabel,
                        primary: true, focused: model.onButtons && model.button == 0, u: u, flat: true)
                .mouseMoves { phase in if case .active = phase, Input.hoverLive { if !model.onButtons { model.onButtons = true }; if model.button != 0 { model.button = 0 } } }
                .onTap { model.next(app: app) }
            if step > 0 {
                GlassButton(text: L("Back"), focused: model.onButtons && model.button == 1, u: u, flat: true)
                    .mouseMoves { phase in if case .active = phase, Input.hoverLive { if !model.onButtons { model.onButtons = true }; if model.button != 1 { model.button = 1 } } }
                    .onTap { model.back(app: app) }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sideH = $0 }
    }

    private func rows(_ lines: [SettingsModel.Line], _ u: CGFloat) -> some View {
        ForEach(SettingsModel.Line.placed(lines)) { p in
            let i = p.i, l = p.line
            Group {
                if l.header {
                    Text(l.label).font(Theme.display(26 * u, .semibold)).foregroundStyle(Theme.fg2)
                        .padding(.leading, 30 * u).padding(.bottom, 12 * u)
                        .frame(maxWidth: .infinity, minHeight: 76 * u, alignment: .bottomLeading)
                } else if !l.cells.isEmpty {
                    // in from the panel's edge: the picked one's ring has room
                    TilesRow(line: l, on: on && !model.onButtons && model.index == i ? min(model.col, l.cells.count - 1) : nil, width: paneW(u) - 60 * u, u: u) { c in
                        model.onButtons = false; model.index = i; model.col = l.cells.firstIndex { $0.act == c.act } ?? 0
                        model.run(.init(label: c.label, act: c.act), app: app)
                    } over: { n in
                        if model.onButtons { model.onButtons = false }
                        if model.index != i { model.index = i }
                        if model.col != n { model.col = n }
                    }
                    .padding(.horizontal, 14 * u)
                    .padding(.top, (i == 0 ? 8 : 6) * u)
                } else {
                    SettingsRow(line: l, focused: on && !model.onButtons && model.index == i && app.profileEdit == nil, u: u, grow: 1, inert: l.act.isEmpty && !l.checkable, mover: model.mover, at: i)
                        .mouseMoves { phase in if case .active = phase, Input.hoverLive { if model.onButtons { model.onButtons = false }; if model.index != i { model.index = i } } }
                        .onTap(l.act.isEmpty ? nil : l.checkable ? .select : .soft) {
                            if model.mover.quiet { return }
                            model.onButtons = false; model.index = i; model.run(l, app: app)
                        }
                }
            }
            .modifier(Carried(mover: model.mover, line: l, i: i, gap: 0))
        }
    }

    /// round the theme pictures it follows their corners
    private func listRound(_ u: CGFloat) -> CGFloat { model.name(step) == "theme" ? LookTile.round(app.upright, u) + 30 * u : 40 * u }

    @ViewBuilder
    private func list(_ lines: [SettingsModel.Line], _ u: CGFloat) -> some View {
        if app.upright || app.short && Platform.ios {
            // a phone: the page scrolls (a list in a scrolling page traps the swipe). lazy: the
            // subtitles step has a switch per language, all of them at once made it stutter in
            LazyVStack(spacing: 0) { rows(lines, u) }
                .padding(16 * u)
                .panelGlass(listRound(u), u: u, tall: true)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 0) { rows(lines, u) }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listH = $0 }
                }
                .scrollIndicators(.never)
                .frame(height: min((model.name(step) == "theme" ? 580 : 530) * u, listH))
                .onChange(of: model.index) { if !Input.pointing, !model.turning { withAnimation(.easeOut(duration: 0.14)) { proxy.scrollTo(lines[safe: model.index]?.place(model.index), anchor: .center) } } }
            }
            .padding(16 * u)
            .panelGlass(listRound(u), u: u, tall: Platform.ios && !Platform.tv)
        }
    }

    /// the terms: plain reading, nothing to pick
    private func termsPanel(_ u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 24 * u) {
            ForEach(Array(SetupModel.terms.enumerated()), id: \.offset) { i, t in
                Text(t).font(Theme.text((i == 2 ? 24 : 28) * u)).foregroundStyle(i == 2 ? Theme.fg3 : Theme.fg2)
                    .lineSpacing(3 * u)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 46 * u)
        .padding(.vertical, 36 * u)
        .panelGlass(40 * u, u: u, tall: Platform.ios && !Platform.tv)
    }

    /// the trakt code, big enough to read from the couch
    private func codePanel(_ c: TraktCodeModel, _ u: CGFloat) -> some View {
        VStack(spacing: 12 * u) {
            TraktCodeLine(code: c.userCode, url: c.url, u: u)
            Text(c.userCode ?? "· · · ·").font(Theme.rounded(84 * u, .bold)).tracking(8 * u).padding(.leading, 8 * u).foregroundStyle(Theme.fg)
                .selectable()
            Spinner(size: 44 * u)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32 * u)
        .panelGlass(40 * u, u: u, tall: Platform.ios && !Platform.tv)
    }
}
