#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// hosts the player's metal layer; mpv draws into it on its own threads
#if os(macOS)
struct VideoSurface: NSViewRepresentable {
    let player: MPVPlayer

    func makeNSView(context: Context) -> NSView {
        let v = Surface()
        v.player = player
        v.layer = player.layer
        v.wantsLayer = true
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {}

    final class Surface: NSView {
        weak var player: MPVPlayer?

        // a resize (full screen, dragging the window) doesn't always lay out a view without subviews
        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            fit()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            fit()
        }

        override func layout() {
            super.layout()
            fit()
        }

        private func fit() {
            guard let player else { return }
            let scale = window?.backingScaleFactor ?? 2
            player.layer.contentsScale = scale
            player.surface(CGSize(width: bounds.width * scale, height: bounds.height * scale))
        }
    }
}
#else
struct VideoSurface: UIViewRepresentable {
    let player: MPVPlayer

    #if os(iOS)
    // a tv screen (airplay mirroring) takes the video while it's there (ExternalScreen.swift)
    func makeUIView(context: Context) -> UIView { VideoHome.phone(player) }
    #else
    func makeUIView(context: Context) -> UIView {
        let v = Surface()
        v.video = player.layer
        v.player = player
        v.layer.addSublayer(player.layer)
        v.backgroundColor = .black
        return v
    }
    #endif

    func updateUIView(_ v: UIView, context: Context) {}

    final class Surface: UIView {
        var video: CAMetalLayer?
        weak var player: MPVPlayer?

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let video else { return }
            let scale = window?.screen.nativeScale ?? 3
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            video.frame = bounds
            video.contentsScale = scale
            CATransaction.commit()
            player?.surface(CGSize(width: bounds.width * scale, height: bounds.height * scale))
        }
    }
}
#endif

/// the osd's state and keys (qml Osd): zones bar / row, a track picker over the left side
/// a held timing arrow's state (Osd.nudgeKey / holdArrow)
@MainActor
final class TimingHold {
    var dir = 0.0
    var from = Double.nan
    var t0 = Date()
    var last = Date()
    var fast = false
    var finger = false
    var ran = false
    var gen = 0
    var task: Task<Void, Never>?
}

@MainActor @Observable
final class Osd {
    @ObservationIgnored let arrowHold = TimingHold()
    static weak var shared: Osd?

    enum Zone { case bar, row, skip, back }
    enum Button: String { case subs, audio, match, rew, play, fwd, vol, fill, full, cast, more }
    /// how the row fits the screen, worked out by OsdView from its widths: the match button joins the right
    /// side when the left gets crowded, fit and airplay fold into "more", the transport leaves the middle
    struct Row: Equatable { var matchRight = false; var more = false; var transportLeft = false; var compact = false; var short = false }
    var row = Row()
    /// airplay (iphone, ipad): the system's list; the picture follows with screen mirroring (ExternalScreen.swift)
    var castButton: Bool { Platform.ios && !Platform.tv }
    /// the way out is the back button top left for everyone (keys reach it going up, back arms it).
    /// the mouse also gets volume bottom right (refresh matching lives in settings)
    var mouse: Bool { Theme.mouse }
    /// full screen bottom right wherever the window can be something else: the mac, any input, title bar or not
    var fullButton: Bool { !Platform.ios }
    /// fit or fill (the whole run of the app): a button next to full screen; phones pinch the picture
    /// instead (ipads have both). qml Osd fillButton
    var fillButton: Bool { !Platform.phone }
    static var fillOn = false
    var fill = Osd.fillOn { didSet { Osd.fillOn = fill } }
    @ObservationIgnored private var fillT: Double = Osd.fillOn ? 1 : 0
    @ObservationIgnored private var pinchFrom: Double?
    /// the picture eases between the two
    func setFill(_ on: Bool) {
        fill = on
        let goal: Double = on ? 1 : 0
        Frames.shared.run(self) { [weak self] dt in
            guard let self else { return false }
            let left = goal - self.fillT
            self.fillT = abs(left) < 0.004 ? goal : self.fillT + left * (1 - exp(-Double(dt) / 0.07))
            self.player.setFill(self.fillT)
            return self.fillT != goal
        }
    }
    /// a pinch follows the fingers: apart fills, together fits; let go it settles on the nearer one
    func pinched(_ scale: CGFloat, _ ended: Bool) {
        guard picker == nil, match == nil else { return }
        if !ended {
            Frames.shared.stop(self)
            let from = pinchFrom ?? (fill ? 1 : 0)
            pinchFrom = from
            fillT = max(0, min(1, from + (Double(scale) - 1) * 2.5))
            player.setFill(fillT)
            return
        }
        guard pinchFrom != nil else { return }
        pinchFrom = nil
        let on = fillT > 0.5
        if on != fill { Haptics.soft() }
        setFill(on)
    }
    /// a trailer: nothing to rate
    var buttons: [Button] { player.trailer ? allButtons.filter { $0 != .match } : allButtons }
    private var allButtons: [Button] {
        let cast: [Button] = castButton ? [.cast] : []
        // phones: play and the jumps lead the row on the left, the rest follow
        if Platform.phone { return [.rew, .play, .fwd, .subs, .audio, .match] + cast + (mouse ? [.vol] : []) }
        let tracks: [Button] = [.subs, .audio] + (row.matchRight ? [] : [.match])
        let transport: [Button] = [.rew, .play, .fwd]
        // the match button beside fit (the user's pick on a crowded ipad), then airplay
        let right: [Button] = (mouse ? [.vol] : []) + (row.matchRight ? [.match] : [])
            + (row.more ? [.more] : (fillButton ? [.fill] : []) + cast) + (fullButton ? [.full] : [])
        return (row.transportLeft ? transport + tracks : tracks + transport) + right
    }
    /// "how's this one?" and the subtitle timing, over the left of the row
    var match: MatchModel?
    /// mid-screen while a reroll runs (another source, other subtitles), after a beat so an instant
    /// switch doesn't flash it (qml Switching)
    var switching: String?
    @ObservationIgnored private var switchBusy = false
    @ObservationIgnored private var switchGen = 0
    func startSwitch(_ t: String) {
        switchBusy = true
        switchGen += 1
        let g = switchGen
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            if switchBusy, g == switchGen { withAnimation(.easeOut(duration: 0.2)) { switching = t } }
        }
    }
    func stopSwitch() {
        switchBusy = false
        if switching != nil { withAnimation(.easeOut(duration: 0.2)) { switching = nil } }
    }
    var timing: Double?        // the delay before the timing sheet opened
    /// the timing sheet is listening: the lines run `advance` early
    @ObservationIgnored var timingEarly = false
    enum TimingStep { case pick, ear, which, wait, set }
    var timingStep = TimingStep.pick
    /// pick: 0 other subtitles, 1 by ear, 2 by hand; busy: other subtitles asked for, no answer yet
    var timingPick = 0
    var timingBusy = false
    var timingWhy = ""
    var timingChoice = 0
    /// the remote in the playback row under the timing (qml Timing.row "play"), and where in it
    var timingPlay = false
    var timingAt = 1
    var heardLine = ""
    @ObservationIgnored var heard: Double = 0
    @ObservationIgnored var heardLineAt: Double = -1
    @ObservationIgnored var lineAt: Double = -1
    @ObservationIgnored var waitTask: Task<Void, Never>?

    let player: MPVPlayer
    weak var app: AppModel?
    var shown = true { didSet { player.positionShown = shown; if shown != oldValue { pillCheck() } } }
    /// below the fold (iphone duo upright): nothing to cover there, the controls stay up
    var docked = false { didSet { if docked { show() } } }
    var zone: Zone = .bar
    var rowIndex = 4
    var picker: String?          // "sub" | "audio"
    /// the picker's line by its track, so tracks arriving keep the focus on the same one
    var pickerKey = ""
    var pickerIndex: Int {
        get { pickerLines.firstIndex { !$0.header && "\($0.kind):\($0.id)" == pickerKey } ?? 1 }
        set { if let l = pickerLines[safe: newValue] { pickerKey = "\(l.kind):\(l.id)" } }
    }
    /// back once more exits
    var exitArmed = false
    /// what the mouse is on (qml Theme.lit: with the mouse in use only that one is lit)
    var hover: Button?
    var hoverPill = false
    /// a row button's focus look: the keys' focus, or the mouse on it (a finger: the button's own press)
    func lit(_ b: Button) -> Bool {
        Input.pointing ? Theme.mouse && hover == b : zone == .row && buttons[safe: rowIndex] == b
    }
    /// a held left / right's jump so far, riding above the thumb
    var bubble = ""
    /// a finger holding the seek bar: the times follow it (the mouse's stay, its label says where)
    var dragT: Double?
    /// the mouse's time label sits over the logo's side of the bar: the logo and the episode line step aside
    var tipLeft = false
    @ObservationIgnored private var hide: Task<Void, Never>?
    @ObservationIgnored private var bubbleClear: Task<Void, Never>?
    @ObservationIgnored private var holdDir = 0
    @ObservationIgnored private var holdStart = Date.distantPast
    @ObservationIgnored private var holdLast = Date.distantPast
    @ObservationIgnored private var holdTotal: Double = 0

    init(player: MPVPlayer, app: AppModel) {
        self.player = player
        self.app = app
        Osd.shared = self
        player.positionShown = true
        player.onTime = { [weak self] in self?.pillCheck() }
        // the core caught an error clip (shorter than the title, tmdb's length says) or dolby vision
        // without hdr10 it can't show: on to another source (qml does the same)
        Core.shared.on("playback.dud", key: "osd") { [weak self] _ in
            Task { await self?.nextSource(say: L("That source sent an error clip · trying another")) }
        }
        Core.shared.on("playback.dv", key: "osd") { [weak self] _ in
            Task { await self?.nextSource(say: L("Dolby Vision without HDR10 · switching to another version"), keepIfNone: true) }
        }
        // it keeps stopping to load (or drops frames): one level lower until the app quits (qml suggestLower)
        Core.shared.on("playback.slow", key: "osd") { [weak self] data in
            guard let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let level = d["level"] as? String else { return }
            Task { @MainActor in self?.suggestLower(level, device: d["why"] as? String == "device") }
        }
        // every source answered (or ran out of time) and none of the subtitle languages is there
        Core.shared.on("playback.nosubs", key: "osd") { [weak self] _ in
            Task { @MainActor in self?.app?.toast(L("No subtitles found in your languages")) }
        }
        show()
    }

    /// the mouse resting brings them down sooner than a key does
    static let mouseSecs = 3.0
    /// the controls always come up on the row's play (qml show): seeking asks for the bar.
    /// left alone while playing they go down after secs, wherever the focus is
    func show(_ secs: Double = 5, _ z: Zone? = nil) {
        // timing by ear has its own capsule and bar: the controls stay down under it
        guard timing == nil else { return }
        if !shown {
            zone = z ?? .row
            rowIndex = buttons.firstIndex(of: .play) ?? 4
            shown = true
        }
        hide?.cancel()
        guard !player.paused, picker == nil, !docked else { return }
        hide = Task {
            try? await Task.sleep(for: .seconds(secs))
            if !Task.isCancelled && !player.paused && picker == nil && match == nil && timing == nil { hideNow() }
        }
    }

    /// the mouse on a row button: the focus goes there
    func point(_ b: Button) {
        let i = buttons.firstIndex(of: b) ?? 0
        if zone != .row { zone = .row }
        if rowIndex != i { rowIndex = i }
        show(Osd.mouseSecs)
    }

    // only what changes is written: the mouse calls show() with every move, and a write is a layout
    func hideNow() {
        if shown { shown = false }
        if zone != .bar { zone = .bar }
        if exitArmed { exitArmed = false }
    }

    /// left / right: 10 s a tap, held = faster and faster (gamepad.lua's curve)
    func heldSeek(_ dir: Int) {
        let now = Date()
        if dir != holdDir || now.timeIntervalSince(holdLast) > 0.45 {
            holdDir = dir; holdStart = now; holdLast = now; holdTotal = 10
            player.seek(by: Double(dir) * 10)
        } else {
            if now.timeIntervalSince(holdLast) < 0.18 { return }
            holdLast = now
            let held = now.timeIntervalSince(holdStart)
            let amount = min(max(10, 3 + held * held * 14), 60)
            holdTotal += amount
            player.seek(by: Double(dir) * amount)
        }
        bubble = (dir > 0 ? "+" : "−") + Theme.time(holdTotal)
        bubbleClear?.cancel()
        bubbleClear = Task {
            try? await Task.sleep(for: .milliseconds(1200))
            if !Task.isCancelled { bubble = ""; holdDir = 0 }
        }
        show(2, .bar)
    }

    // ---- fast-forward / rewind scrubbing (like remote.lua): x8 doubling to x1024, the other
    // button slows down then turns round; paused while the thumb moves, previews from the cache;
    // ok / play / an arrow jumps there, back cancels
    static let scrubRates: [Double] = [8, 16, 32, 64, 128, 256, 512, 1024]
    var scrubLevel = 0
    var scrubDir = 0
    var scrubT: Double = 0
    @ObservationIgnored private var scrubStart: Double = 0
    @ObservationIgnored private var scrubCacheEnd: Double = 0
    @ObservationIgnored private var scrubShown: Double = -1
    @ObservationIgnored private var scrubWasPaused = false
    @ObservationIgnored private var scrubTick: Task<Void, Never>?
    var scrubRate: Double { scrubLevel > 0 ? Self.scrubRates[scrubLevel - 1] : 0 }
    /// where the bar and the times are: the scrub's point while it runs
    var pos: Double { scrubLevel > 0 ? scrubT : player.position }

    func scrubPress(_ dir: Int) {
        if scrubLevel == 0 {
            scrubDir = dir; scrubLevel = 1
            scrubT = player.exactPosition; scrubStart = scrubT; scrubShown = -1
            scrubCacheEnd = player.exactPosition + player.cacheAhead
            scrubWasPaused = player.paused
            player.setPaused(true)
            show(0, .bar)
            zone = .bar
            scrubTick?.cancel()
            scrubTick = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard let self, !Task.isCancelled else { return }
                    self.scrubStep()
                }
            }
        } else if scrubDir == dir {
            scrubLevel = min(Self.scrubRates.count, scrubLevel + 1)
        } else {
            scrubLevel -= 1
            if scrubLevel == 0 { scrubDir = dir; scrubLevel = 1 }
        }
        show()
    }

    @discardableResult func scrubStop(_ commit: Bool) -> Bool {
        guard scrubLevel > 0 else { return false }
        scrubLevel = 0
        scrubTick?.cancel()
        if commit { player.seek(to: scrubT) } else if scrubShown >= 0 { player.seek(to: scrubStart) }
        player.setPaused(scrubWasPaused)
        show(2)
        return true
    }

    private func scrubStep() {
        guard scrubLevel > 0, player.state == .playing else {
            scrubLevel = 0; scrubTick?.cancel(); return
        }
        let dur = player.duration
        let t = scrubT + Double(scrubDir) * scrubRate * 0.25
        scrubT = max(0, dur > 0 ? min(t, dur - 1) : t)
        // the picture follows only where it's already in memory
        let cached = scrubT >= scrubStart - 20 && scrubT <= scrubCacheEnd
        if cached && (scrubShown < 0 || abs(scrubT - scrubShown) >= 1) {
            player.seekPreview(scrubT)
            scrubShown = scrubT
        }
    }

    /// the subtitles + audio buttons' span, which the picker covers
    var leftGroup: (x: CGFloat, w: CGFloat) = (0, 0)
    /// subtitles through the match button, which the match sheet spans
    var matchSpan: (x: CGFloat, w: CGFloat) = (0, 0)
    var buttonFrames: [Button: CGRect] = [:] {
        didSet {
            if let a = buttonFrames[.subs], let b = buttonFrames[.audio] { leftGroup = (a.minX, b.maxX - a.minX) }
            if let a = buttonFrames[.subs], let b = buttonFrames[.match] { matchSpan = (a.minX, b.maxX - a.minX) }
        }
    }

    struct TrackLine {
        var kind: String; var id: Int; var label: String; var detail = ""; var selected = false; var header = false; var dim = false
        /// a found one: the core's key, the player's track when it has it, the language; the size line's value
        var key = ""; var track: Int? = nil; var lang = ""; var value = ""
    }
    /// every subtitle for this video by language, the viewer's first ("mine"): the core's list, asked in the
    /// background as the video starts and kept for it, so the picker opens full. asked again as it opens and
    /// when the player's tracks change; the lines only move when the answer differs. nil until the first answer
    var allGroups: [[String: Any]]?
    var allFailed = false
    @ObservationIgnored var allData: Data?
    @ObservationIgnored var allTask: Task<Void, Never>?
    @ObservationIgnored var allSoon: Task<Void, Never>?
    /// the "All Subtitles" line opened under the main list
    var expanded = false
    static let sizes = [80, 100, 125, 150]
    static func sizeName(_ n: Int) -> String { n <= 80 ? L("Small") : n <= 100 ? L("Normal") : n <= 125 ? L("Large") : L("Larger") }

    private static func subKind(_ codec: String?) -> String {
        ["hdmv_pgs_subtitle", "dvd_subtitle", "dvb_subtitle"].contains(codec ?? "") ? L("Image") : ""
    }
    private static func groupOf(_ name: String?) -> String {
        guard let name, let m = name.firstMatch(of: #/-([A-Za-z0-9]{2,})(\.[a-z]{2,4})?$/#) else { return "" }
        return String(m.1)
    }
    private static func audioFormat(_ t: MPVPlayer.Track) -> String {
        let names = ["eac3": "Dolby Digital+", "ac3": "Dolby Digital", "truehd": "Dolby TrueHD", "dts": "DTS", "aac": "AAC",
                     "opus": "Opus", "flac": "FLAC", "mp3": "MP3"]
        let c = names[t.codec ?? ""] ?? (t.codec ?? "").uppercased()
        let ch = t.channels == 8 ? "7.1" : t.channels == 6 ? "5.1" : t.channels == 2 ? L("Stereo") : t.channels == 1 ? L("Mono") : ""
        return [c, ch].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// the picker's lines (qml Tracks.lines): a header, subtitles start with off and end with a search
    var pickerLines: [TrackLine] {
        guard let picker else { return [] }
        var out: [TrackLine] = [], seen: [String: Int] = [:]
        if picker == "more" {
            out.append(TrackLine(kind: "", id: 0, label: L("More"), header: true))
            if fillButton {
                out.append(TrackLine(kind: "fill", id: 0, label: fill ? L("Fit to screen") : L("Fill the screen"),
                                     detail: fill ? L("The whole picture, with black bars") : L("No black bars, the edges cut off")))
            }
            #if os(iOS)
            if castButton {
                let c = Cast.shared
                out.append(TrackLine(kind: "cast", id: 0, label: "AirPlay",
                                     detail: c.screen ? L("Playing on %1", c.name.isEmpty ? L("the TV") : c.name) : L("For the picture too, turn on Screen Mirroring")))
            }
            #endif
            return out
        }
        if picker == "audio" {
            out.append(TrackLine(kind: "", id: 0, label: L("Audio"), header: true))
            for t in player.tracks where t.type == "audio" {
                let label = Lang.name(t.lang)
                seen[label, default: 0] += 1
                let n = seen[label]!
                out.append(TrackLine(kind: "audio", id: t.id, label: n > 1 && (t.title ?? "").isEmpty ? "\(label) \(n)" : label,
                                     detail: [t.title ?? "", Self.audioFormat(t)].filter { !$0.isEmpty }.joined(separator: "  ·  "),
                                     selected: t.selected, lang: t.lang ?? ""))
            }
            return out
        }
        let subs = player.tracks.filter { $0.type == "sub" }
        let byId = Dictionary(subs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        out.append(TrackLine(kind: "", id: 0, label: L("Subtitles"), header: true))
        out.append(TrackLine(kind: "sub", id: 0, label: L("Off"), selected: !subs.contains(where: \.selected)))
        func trackLine(_ t: MPVPlayer.Track) -> TrackLine {
            let label = Lang.name(t.lang) + (t.forced ? " · " + L("Forced") : t.sdh ? " · SDH" : "")
            // the same language twice without a title: number them
            seen[label, default: 0] += 1
            let n = seen[label]!
            // an added one: where it's from and the release it was made for, not its file name
            let mine = t.external && (t.file ?? "").firstMatch(of: #/[\\\/]import-[^\\\/]+$/#) != nil
            let made = t.external && !mine ? Self.groupOf(t.title) : ""
            let detail = (mine ? [t.title ?? ""] : t.external ? [MatchModel.siteOf(t.file), made.isEmpty ? "" : L("made for %1", made)]
                          : [t.title ?? "", Self.subKind(t.codec), L("In the video")])
                .filter { !$0.isEmpty }.joined(separator: "  ·  ")
            return TrackLine(kind: "sub", id: t.id, label: n > 1 && (t.title ?? "").isEmpty ? "\(label) \(n)" : label,
                             detail: detail, selected: t.selected)
        }
        var found = 0
        func foundLine(_ x: [String: Any]) -> TrackLine {
            var bits = [L(x["provider"] as? String ?? "")]
            if x["fit"] as? Bool == true { bits.append(L("Fits this video")) }
            else if let m = x["made"] as? String { bits.append(L("made for %1", m)) }
            if x["hi"] as? Bool == true { bits.append("SDH") }
            if x["translated"] as? Bool == true { bits.append(L("Machine translated")) }
            if let d = (x["downloads"] as? NSNumber)?.intValue, d > 0 { bits.append(Ln("%n downloads", d)) }
            found += 1
            let lang = x["lang"] as? String ?? ""
            return TrackLine(kind: "pick", id: 1000 + found, label: lang.isEmpty ? L("Subtitles") : Lang.name(lang),
                             detail: bits.filter { !$0.isEmpty }.joined(separator: "  ·  "),
                             key: x["key"] as? String ?? "", track: (x["track"] as? NSNumber)?.intValue, lang: lang)
        }
        var rest: [(lang: String, lines: [TrackLine])] = []
        if let groups = allGroups {
            // your languages first: the video's own tracks in them and the best two found online each
            var shown = Set<Int>()
            for g in groups {
                let isMine = g["mine"] as? Bool == true
                var more: [TrackLine] = [], online = 0
                for x in g["items"] as? [[String: Any]] ?? [] {
                    let t = (x["track"] as? NSNumber).flatMap { byId[$0.intValue] }
                    if let t { shown.insert(t.id) }    // listed here, in the main list or under All Subtitles
                    let line = t.map(trackLine) ?? foundLine(x)
                    var keep = t?.selected == true
                    if isMine { if t != nil { keep = true } else if online < 2 { online += 1; keep = true } }
                    if keep { out.append(line) } else { more.append(line) }
                }
                if !more.isEmpty { rest.append((g["lang"] as? String ?? "", more)) }
            }
            // a track the list didn't cover (a file without a language, say)
            for t in subs where !shown.contains(t.id) {
                if t.selected { out.append(trackLine(t)) } else { rest.append(("", [trackLine(t)])) }
            }
            if !groups.contains(where: { $0["mine"] as? Bool == true }) && subs.isEmpty {
                out.append(TrackLine(kind: "wait", id: -5, label: allFailed ? L("Couldn't look for subtitles") : L("No subtitles in your languages"), dim: true))
            }
        } else {
            // still asking: the player's own tracks as they are
            for t in subs { out.append(trackLine(t)) }
            out.append(TrackLine(kind: "wait", id: -5, label: L("Looking for subtitles…"), dim: true))
        }
        if subs.contains(where: \.selected) {
            out.append(TrackLine(kind: "timing", id: -3, label: L("Subtitle Timing"),
                                 detail: player.subDelay != 0 ? (player.subDelay > 0 ? "+" : "−") + String(format: "%.1f s", abs(player.subDelay))
                                     : L("Other subtitles, by ear or by hand")))
        }
        out.append(TrackLine(kind: "size", id: -6, label: L("Subtitle Size"), detail: L("For this title"), value: Self.sizeName(player.subSize)))
        out.append(TrackLine(kind: "file", id: -2, label: L("Add Subtitle File"), detail: L("An .srt or .ass file of your own")))
        let n = rest.reduce(0) { $0 + $1.lines.count }
        if n > 0 {
            out.append(TrackLine(kind: "more", id: -4, label: L("All Subtitles"), detail: Ln("%n more, by language", n)))
            if expanded {
                for g in rest {
                    out.append(TrackLine(kind: "", id: 0, label: g.lang.isEmpty ? L("Other") : Lang.name(g.lang), header: true))
                    out.append(contentsOf: g.lines)
                }
            }
        }
        return out
    }

    /// a subtitle file of the viewer's own: the core keeps a copy and hands it back as a track
    func addFile() {
        guard let app else { return }
        picker = nil
        hold()
        if SystemFile.available {
            app.systemFile = SystemFile(tag: "sub", max: 8 << 20) { [weak self] r in   // the core's own limit
                guard let self else { return }
                switch r {
                case .file(let path): importSub(path)
                case .tooBig: self.app?.toast(L("That file is too big"))
                case .unreadable: self.app?.toast(L("Couldn't read that file"))
                case .none: break
                }
                release()
                show()
            }
            return
        }
        let p = FolderPickerModel()
        p.files = ["srt", "ass", "ssa", "vtt", "sub"]
        p.caption = L("Add a subtitle file")
        p.picked = { [weak self] path in self?.importSub(path) }
        p.closed = { [weak self] in self?.release() }
        app.folderPicker = p
        p.go("", app: app)
        show()
    }
    private func importSub(_ path: String) {
        Task { [weak app = self.app] in
            if (try? await Core.shared.raw("playback.importSub", ["path": path])) == nil { app?.toast(L("Couldn't read that file")) }
        }
    }

    /// a subtitle search or file pick holds the picture, and plays on after if it was playing
    @ObservationIgnored private var holds = 0
    @ObservationIgnored private var held = false
    private func hold() {
        holds += 1
        if holds == 1 && !player.paused { player.setPaused(true); held = true }
    }
    private func release() {
        guard holds > 0 else { return }
        holds -= 1
        if holds == 0 && held && player.paused && player.state != .ended { player.setPaused(false) }
        if holds == 0 { held = false }
    }

    /// the segment we're in (intro / recap / outro)
    var segment: MPVPlayer.Segment? {
        player.segments.first { player.exactPosition >= $0.start && player.exactPosition < $0.end - 1 }
    }
    /// the next episode card: Settings › Playback › Next episode from the marked outro's start (can be before it),
    /// else the other setting's time before the end. never later than 5 s before the end
    var nextUp: Bool {
        guard player.next != nil else { return false }
        if player.state == .ended { return true }
        let d = player.duration
        // no length yet (the next file starting): the last file's credits don't count
        guard d > 0 else { return false }
        var t = Double.infinity
        for s in player.segments where s.kind == "outro" && !s.guess { t = min(t, s.start) }
        if t.isFinite { return player.exactPosition >= max(0, min(t + Double(app?.nextSecs ?? 10), d - 5)) }
        return d > 300 && player.exactPosition >= d - Double(max(5, app?.nextEndSecs ?? 50))
    }
    /// kept, not worked out by its readers: they'd follow the position with the controls down
    private(set) var pillShown = false
    /// the pill's own segment (or the next card): used once, it fades and stays away until another one
    @ObservationIgnored private var pillUsed: String?
    private var pillKey: String? { nextUp ? "next" : segment.map { "\($0.kind)\($0.start)" } }
    /// a skip button goes by itself, unpressed: after Settings › Playback › Skip buttons or when its part ends,
    /// whichever is first, while a line round it drains to then. it counts while playing (a pause holds it);
    /// once it went, the controls still show it (no line) until the part ends
    @ObservationIgnored private var pillTimedKey: String?
    @ObservationIgnored private var pillAway: String?
    @ObservationIgnored private var pillLeft: Double = 0
    @ObservationIgnored private var pillTick: Date?
    /// the line: its whole time, and either when it runs out (counting) or what's left (held)
    private(set) var pillTotal: Double = 0
    private(set) var pillEnds: Date?
    private(set) var pillHeld: Double = 0
    private func pillTime(_ key: String?) {
        let rel = segment.map { max(0, $0.end - 1 - player.exactPosition) } ?? 0
        if key != pillTimedKey {
            pillTimedKey = key
            pillAway = nil
            pillTick = nil
            let secs = Double(app?.skipSecs ?? 10)
            pillTotal = segment != nil && !nextUp ? (secs > 0 ? min(secs, rel) : rel) : 0
            pillLeft = pillTotal
        }
        let counting = segment != nil && !nextUp && player.state == .playing && pillLeft > 0 && key != pillUsed
        if counting {
            let now = Date()
            if let t = pillTick { pillLeft -= now.timeIntervalSince(t) }
            pillTick = now
            // a seek inside the part leaves less of it
            pillLeft = min(pillLeft, rel)
            if pillLeft <= 0 { pillLeft = 0; pillAway = key }
        } else {
            pillTick = nil
        }
        let ends = counting && pillLeft > 0 ? Date().addingTimeInterval(pillLeft) : nil
        // only a real change wakes the ring (a tick moves the end by a hair)
        if (ends == nil) != (pillEnds == nil) || abs((ends ?? .distantPast).timeIntervalSince(pillEnds ?? .distantPast)) > 0.25 { pillEnds = ends }
        if ends == nil, abs(pillHeld - pillLeft) > 0.01 { pillHeld = pillLeft }
    }
    /// the ring shows while its button still has time
    var pillRing: Bool { pillTotal > 0 && pillLeft > 0 && pillTimedKey != pillAway }
    func pillCheck() {
        let key = pillKey
        if pillUsed != nil && key != pillUsed { pillUsed = nil }
        pillTime(key)
        let on = ((segment != nil && player.state == .playing) || nextUp) && (key == nil || key != pillUsed)
            && (nextUp || shown || key == nil || key != pillAway)
        if on {
            // what it shows stays while it fades out (the seek ends the segment at once)
            let label = segment.map { $0.kind == "intro" ? L("Skip Intro") : $0.kind == "recap" ? L("Skip Recap") : L("Skip Credits") } ?? pillLabel
            if label != pillLabel { pillLabel = label }
            if nextUp != pillNext { pillNext = nextUp }
        }
        if on != pillShown { pillShown = on }
    }
    private(set) var pillLabel = ""
    private(set) var pillNext = false

    func skipAction() {
        pillUsed = pillKey
        pillCheck()
        if nextUp { app?.playNext(); return }
        guard let seg = segment else { return }
        player.seek(to: seg.kind == "outro" ? max(0, player.duration - 1) : seg.end)
    }

    /// play / pause changes its symbol at once for a moment (a double click taking its pause back)
    private(set) var iconQuiet = false
    func quietIcon() {
        iconQuiet = true
        Task { try? await Task.sleep(for: .milliseconds(900)); iconQuiet = false }
    }

    /// any picker down (a click beside it, another control)
    func closePickers() { picker = nil; match = nil; show() }

    func act(_ b: Button) {
        // one picker at a time, its own button closes it, anything else takes it down
        let same = (b == .subs && picker == "sub") || (b == .audio && picker == "audio") || (b == .match && match != nil)
            || (b == .more && picker == "more")
        if picker != nil || match != nil {
            if same { picker = nil; match = nil; show(); return }
            // the open one stays until the next is up (the match panel waits on the core): no logo flash between
            match = nil
            if b != .match { picker = nil }
        }
        switch b {
        case .subs, .audio:
            picker = b == .subs ? "sub" : "audio"
            if b == .subs { expanded = false }
            pickerIndex = pickerLines.firstIndex { !$0.header && $0.selected } ?? 1
            if b == .subs { refreshAll() }
        case .rew: player.seek(by: -10)
        case .play: player.togglePause()
        case .fwd: player.seek(by: 10)
        case .match: openMatch()
        case .vol: player.setMuted(!player.muted)
        case .fill: setFill(!fill)
        case .cast:
            #if os(iOS)
            Cast.shared.pick()
            #endif
        case .more:
            picker = "more"
            pickerIndex = 1
        case .full:
            #if os(macOS)
            WindowState.shared.toggle()
            #endif
        }
        show()
    }

    /// ok on a line: that track and the picker goes, or the search
    func pick(_ i: Int) {
        guard let l = pickerLines[safe: i], !l.header else { return }
        if l.kind == "file" { addFile(); return }
        if l.kind == "fill" { picker = nil; setFill(!fill); show(); return }
        if l.kind == "cast" {
            picker = nil
            show()
            #if os(iOS)
            Cast.shared.pick()
            #endif
            return
        }
        if l.kind == "timing" { picker = nil; openTiming(); return }
        if l.kind == "more" { expanded.toggle(); return }
        if l.kind == "size" {
            let i = Self.sizes.firstIndex(of: player.subSize) ?? 1
            player.setSubSize(Self.sizes[(i + 1) % Self.sizes.count])
            return
        }
        if l.kind == "wait" { return }
        if l.kind == "pick" { pickAll(l); return }
        player.select(l.kind, l.id)
        // kept for the show's next episodes (the core ignores movies)
        // a subtitle stays with this file at once (the core keeps the pair)
        var kept: [String: Any] = l.kind == "sub" ? ["kind": "sub", "off": l.id == 0] : ["kind": "audio", "lang": l.lang]
        if l.kind == "sub", l.id != 0, let info = player.tracks.first(where: { $0.type == "sub" && $0.id == l.id }) { kept["track"] = info.json }
        Task { _ = try? await Core.shared.raw("playback.trackPick", kept) }
        picker = nil
        show()
    }

    /// the core's list for the subtitles picker (qml Tracks.refreshAll)
    func refreshAll(quiet: Bool = false) {
        let subs = player.tracks.filter { $0.type == "sub" }.map(\.json)
        allTask?.cancel()
        allTask = Task {
            let raw = try? await Core.shared.raw("playback.allSubs", ["tracks": subs])
            guard !Task.isCancelled else { return }
            // a failed look keeps what's there (and says nothing before the picker was ever opened)
            if raw == nil && (allGroups != nil || quiet) { return }
            if let raw, raw == allData { return }
            allData = raw
            let d = raw.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            allFailed = d == nil
            allGroups = d?["groups"] as? [[String: Any]] ?? []
        }
    }

    /// the tracks settle a moment after the video starts: then it's asked, out of sight
    func prefetchAll() {
        allSoon?.cancel()
        allSoon = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            refreshAll(quiet: true)
        }
    }

    /// another video: its own list
    func forgetAll() {
        allTask?.cancel(); allSoon?.cancel()
        allGroups = nil; allData = nil; allFailed = false
    }

    /// a pick from that list: on at once, kept as a good match for this release
    func pickAll(_ l: TrackLine) {
        var args: [String: Any] = ["key": l.key]
        if let t = l.track {
            args["track"] = t
            if let info = player.tracks.first(where: { $0.type == "sub" && $0.id == t }) { args["trackInfo"] = info.json }
        }
        picker = nil
        show()
        Task {
            guard let data = try? await Core.shared.raw("playback.pickSub", args),
                  let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                app?.toast(L("Those subtitles didn't load"))
                return
            }
            if let t = (d["select"] as? NSNumber)?.intValue { player.select("sub", t) }
            _ = try? await Core.shared.raw("playback.trackPick", ["kind": "sub", "off": false])
            app?.toast(L("Subtitles: %1", l.lang.isEmpty ? L("On") : Lang.name(l.lang)))
        }
    }

    func movePicker(_ d: Int) {
        let lines = pickerLines
        var i = pickerIndex + d
        while lines.indices.contains(i), lines[i].header { i += d }
        if lines.indices.contains(i) { pickerIndex = i }
    }

    func openMatch() {
        Task {
            guard let data = try? await Core.shared.raw("match.state"),
                  let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { picker = nil; return }
            picker = nil
            match = MatchModel(info: info)
            show()
        }
    }

    func key(_ k: Key) -> Bool {
        if k == .ff || k == .rw { if timing == nil && match == nil && picker == nil { scrubPress(k == .ff ? 1 : -1) }; return true }
        if scrubLevel > 0 {
            if k == .back { scrubStop(false) } else if [.playPause, .ok, .left, .right].contains(k) { scrubStop(true) }
            return true
        }
        if k == .stop { app?.stopPlayback(); return true }
        if k == .pageUp || k == .pageDown { player.seek(by: k == .pageUp ? 30 : -30); show(); return true }
        if k == .next { if player.next != nil { app?.playNext() }; return true }
        if let before = timing {
            if k == .playPause { player.togglePause(); return true }
            switch timingStep {
            case .pick where !timingPlay:
                switch k {
                case .left: timingPick = max(0, timingPick - 1)
                case .right: timingPick = min(2, timingPick + 1)
                case .ok: timingChoose(timingPick)
                case .down: timingPlay = true; timingAt = min(timingAt, timingOthers.count > 1 ? 3 : 2)
                case .back: closeTiming(save: false)
                default: break
                }
            case .which:
                switch k {
                case .left, .right: timingChoice = k == .left ? 0 : 1
                case .ok: pickLine(timingChoice)
                case .back: timingBack()
                default: break
                }
            case .wait:
                if k == .back { timingBack() }
            case .ear where timingPlay, .set where timingPlay, .pick:
                let last = timingOthers.count > 1 ? 3 : 2
                switch k {
                case .left: timingAt = max(0, timingAt - 1)
                case .right: timingAt = min(last, timingAt + 1)
                case .ok: timingPress(timingAt)
                case .up, .back: timingPlay = false
                default: break
                }
            case .ear, .set:
                switch k {
                case .left: nudgeKey(-1)
                case .right: nudgeKey(1)
                case .down: timingPlay = true; timingAt = min(timingAt, timingOthers.count > 1 ? 3 : 2)
                case .ok: if timingStep == .ear { heardIt() } else { closeTiming(save: true) }
                // the mouse's right click leaves with what's on screen; a key's back is undo (its hint)
                case .back: if timingStep == .ear { timingSetEarly(false); timingStep = .pick } else { closeTiming(save: Input.pointing) }
                default: break
                }
            }
            return true
        }
        if let m = match {
            switch k {
            case .up: m.index = max(0, m.index - 1)
            case .down: m.index = min(m.lines.count - 1, m.index + 1)
            case .ok: choose(m.lines[m.index].id)
            case .back, .menu, .left, .right: match = nil; show()
            default: break
            }
            return true
        }
        if k == .menu { show(); zone = .row; rowIndex = buttons.firstIndex(of: .match) ?? 2; openMatch(); return true }
        if picker != nil {
            switch k {
            case .up: movePicker(-1)
            case .down: movePicker(1)
            case .ok: pick(pickerIndex)
            case .back:
                picker = nil; show()
            default: break
            }
            return true
        }
        if k == .back {
            #if os(macOS)
            // full screen entered while this played in a window: back is the way out of that first
            if WindowState.shared.enteredPlaying, WindowState.shared.fullScreen { WindowState.shared.toggle(); return true }
            #endif
            if exitArmed || player.state == .ended { app?.stopPlayback(); return true }
            if shown { hideNow(); return true }
            // first back with the controls down: land on the back button, a second one leaves
            show()
            zone = .back
            exitArmed = true
            return true
        }
        if k == .playPause { player.togglePause(); return true }
        exitArmed = false
        if !shown {
            switch k {
            case .left: heldSeek(-1)
            case .right: heldSeek(1)
            case .ok where pillShown: skipAction()
            default: show()
            }
            return true
        }
        switch zone {
        case .bar:
            switch k {
            case .left: heldSeek(-1); return true
            case .right: heldSeek(1); return true
            case .ok: player.togglePause()
            case .down: zone = .row; rowIndex = buttons.firstIndex(of: .play) ?? 4
            case .up: zone = pillShown ? .skip : .back
            default: break
            }
        case .skip:
            switch k {
            case .down: zone = .bar
            case .up: zone = .back
            case .ok: skipAction()
            default: break
            }
            if !pillShown && zone == .skip { zone = .bar }
        case .back:
            switch k {
            case .down: zone = pillShown ? .skip : .bar
            case .ok: app?.stopPlayback(); return true
            default: break
            }
        case .row:
            switch k {
            case .left: rowIndex = max(0, rowIndex - 1)
            case .right: rowIndex = min(buttons.count - 1, rowIndex + 1)
            case .up: zone = .bar
            case .ok: act(buttons[min(rowIndex, buttons.count - 1)])
            default: break
            }
        }
        show()
        return true
    }
}

extension Osd {
    // ---- the match sheet's fixes (qml Main.matchAction)
    func choose(_ what: String) {
        match = nil
        // out of sync: the timing sheet, which leads with other subtitles
        if what == "sync" { openTiming(); return }
        Task {
            if what == "good" {
                let ok = (try? await Core.shared.raw("match.rate", ["verdict": "good"])) != nil
                app?.toast(ok ? L("Saved · Noonix TV picks these again") : L("Couldn't save that"))
                return
            }
            guard (try? await Core.shared.raw("match.rate", ["verdict": "bad", "reason": what])) != nil else {
                app?.toast(L("Couldn't save that"))
                return
            }
            if what == "av" { await nextSource() } else { await nextSubs(what) }
        }
    }

    /// the next subtitles: (asked ok, switched, how many are left). quiet: the timing sheet tells it
    @discardableResult
    private func nextSubs(_ why: String, quiet: Bool = false) async -> (Bool, Bool, Int) {
        if !quiet { startSwitch(L("Finding other subtitles…")) }
        let subs = player.tracks.filter { $0.type == "sub" }.map(\.json)
        let data = try? await Core.shared.raw("match.nextSub", ["tracks": subs])
        if !quiet { stopSwitch() }
        guard let data, let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            if !quiet { app?.toast(L("Couldn't look for other subtitles")) }
            return (false, false, 0)
        }
        let left = (d["left"] as? NSNumber)?.intValue ?? 0
        let more = left > 0 ? "  ·  " + Ln("%n more to try", left) : ""
        var switched = false
        if let sel = (d["select"] as? NSNumber)?.intValue, sel > 0 {
            player.select("sub", sel)
            switched = true
        } else if d["added"] as? Bool == true || (d["added"] as? NSNumber)?.intValue ?? 0 > 0 {
            switched = true
        }
        if !quiet { app?.toast(switched ? L("Subtitles switched") + more : L("No other subtitles in your languages")) }
        return (true, switched, left)
    }

    /// the timing sheet's three ways (qml Timing.choose)
    func timingChoose(_ i: Int) {
        switch i {
        case 0:
            guard !timingBusy else { return }
            timingBusy = true
            timingWhy = L("Finding other subtitles…")
            Task {
                // these are reported out of sync, then the next ones come
                let rated = (try? await Core.shared.raw("match.rate", ["verdict": "bad", "reason": "sync"])) != nil
                let (ok, switched, left) = rated ? await nextSubs("sync", quiet: true) : (false, false, 0)
                timingBusy = false
                guard timing != nil else { return }
                if switched {
                    // undo goes back to these as they came, not to the old file's timing
                    try? await Task.sleep(for: .milliseconds(300))
                    timing = player.subDelay
                    timingWhy = L("Switched, see if these fit") + (left > 0 ? "  ·  " + Ln("%n more to try", left) : "")
                } else {
                    timingWhy = ok ? L("No other subtitles fit, so set the timing by ear or by hand") : L("Couldn't look for other subtitles")
                    timingPick = 1
                }
            }
        case 1: timingToEar()
        default: timingWhy = ""; timingSetEarly(false); timingStep = .set
        }
    }

    func timingToEar() { timingWhy = ""; timingStep = .ear; timingSetEarly(true) }

    /// another source at the same spot; none left = the sources sheet
    /// keepIfNone: nothing else left keeps this one playing (dolby vision 5 still plays, the colours are off)
    func suggestLower(_ level: String, device: Bool) {
        let name = ["light": L("Light"), "hd": L("Full HD"), "4k": L("4K"), "max": L("Maximum")][level] ?? level
        let why = device ? L("This device is struggling with this one") : L("Playback keeps stopping to load")
        app?.toast(L("%1 · try %2 for now?", why, name), action: L("Switch"), secs: 12, run: { [weak self] in
            Task {
                guard (try? await Core.shared.raw("quality.session", ["id": level])) != nil else { return }
                await self?.nextSource(say: L("%1 until you quit · Settings › Quality changes it for good", name))
            }
        })
    }

    private func nextSource(say: String? = nil, keepIfNone: Bool = false) async {
        if let say { app?.toast(say) }
        startSwitch(L("Switching source…"))
        defer { if player.state != .opening { stopSwitch() } }
        guard let data = try? await Core.shared.raw("match.nextSource", ["position": player.exactPosition, "addon": ""]),
              let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            app?.problem(.noneLeft)
            return
        }
        guard let stream = d["stream"] as? [String: Any], let t = d["target"] as? [String: Any], let app else {
            if keepIfNone { app?.toast(L("No other version left: the colours may look off")); return }
            app?.problem(.noneLeft)
            return
        }
        // a switch that doesn't play goes to the popup, not to the first pick's runners-up
        app.retried = true
        app.fallbacks = []
        app.watchStart(stream)
        let cur = app.playTarget
        let target = PlayTarget(kind: t["kind"] as? String ?? cur?.kind ?? "movie",
                                tmdb: (t["tmdb"] as? NSNumber)?.intValue ?? cur?.tmdb ?? 0,
                                season: (t["season"] as? NSNumber)?.intValue, episode: (t["episode"] as? NSNumber)?.intValue,
                                title: cur?.title ?? "", episodeTitle: cur?.episodeTitle,
                                start: (d["start"] as? NSNumber)?.doubleValue ?? player.exactPosition)
        app.playTarget = target
        await player.play(target, stream: stream)
    }

    // ---- subtitle timing (qml Timing): by ear first (ok the moment a line starts being spoken; a line
    // already up: that one or one still to come), by hand with left / right 0.1 s. it plays on, with
    // the playback under it (down): 10 s back, play, 10 s on, another file. ok keeps, back undoes
    /// the time it takes to press after hearing it (a hand is a little slower than an ear)
    static let reaction = 0.3
    /// while listening the lines come this much early, so the one heard is already up (one choice, not
    /// a wait). the answer doesn't depend on it: a line is matched by its own time in the file
    static let advance = 1.0
    func timingSetEarly(_ on: Bool) {
        guard on != timingEarly else { return }
        timingEarly = on
        player.setSubDelay(max(-60, min(60, player.subDelay + (on ? -Self.advance : Self.advance))))
    }

    func openTiming(why: String = "") {
        hideNow()
        timing = player.subDelay
        timingWhy = why
        timingStep = .pick
        timingPick = 0
        timingBusy = false
        timingChoice = 0
        timingPlay = false
        timingAt = 1
        timingEarly = false
        player.onSubLine = { [weak self] in self?.lineCame() }
        player.watchSubLine(true)
        player.setSubtitleLift(true)
        // the bar under it follows the position (hideNow stopped that)
        player.positionShown = true
        // by ear needs the sound
        if player.paused { player.togglePause() }
    }

    /// the subtitle files to try instead: the same language as the one on, else any
    var timingOthers: [MPVPlayer.Track] {
        let subs = player.tracks.filter { $0.type == "sub" }
        guard let on = subs.first(where: \.selected) else { return [] }
        let same = subs.filter { $0.lang == on.lang }
        return same.count > 1 ? same : subs.count > 1 ? subs : []
    }

    /// the next file of that language, timed as it came (undo still puts the old timing back)
    func timingNextFile() {
        let o = timingOthers
        guard o.count > 1 else { return }
        let at = o.firstIndex(where: \.selected) ?? -1
        let next = o[(at + 1) % o.count]
        player.select("sub", next.id)
        // switched by hand: stays with this file at once (the core keeps the pair)
        if let info = player.tracks.first(where: { $0.type == "sub" && $0.id == next.id }) {
            Task { _ = try? await Core.shared.raw("playback.trackPick", ["kind": "sub", "off": false, "track": info.json]) }
        }
        timingEarly = false
        player.setSubDelay(0)
        timingSetEarly(true)
        timingStep = .ear
    }

    func timingPress(_ i: Int) {
        switch i {
        case 0: player.seek(by: -10)
        case 1: player.togglePause()
        case 2: player.seek(by: 10)
        default: timingNextFile()
        }
    }

    /// held (a key, a pad, a finger on an arrow): after 0.4 s it runs on, slow at first (0.5 s a second),
    /// then faster, 5 s a second from 3 s on (qml Timing holdShift)
    static func holdShift(_ t: Double) -> Double { t <= 0 ? 0 : t < 3 ? 0.5 * t + t * t * t / 6 : 6 + 5 * (t - 3) }

    /// a key or pad arrow: they come as repeats with no lift, a quick one (under 0.2 s) is the same press held
    func nudgeKey(_ dir: Double) {
        let now = Date()
        if arrowHold.task != nil, !arrowHold.finger, arrowHold.dir == dir, now.timeIntervalSince(arrowHold.last) < 0.2 {
            arrowHold.last = now
            arrowHold.fast = true
            return
        }
        nudge(0.1 * dir)
        startHold(dir, finger: false)
        arrowHold.from = player.subDelay
    }

    /// a finger down on an arrow (up: stop); its tap steps once, unless the hold ran
    func holdArrow(_ dir: Double, down: Bool) {
        if down { startHold(dir, finger: true) } else if arrowHold.finger, arrowHold.dir == dir { endHold() }
    }

    func tapArrow(_ dir: Double) {
        if arrowHold.ran { arrowHold.ran = false } else { nudge(0.1 * dir) }
    }

    private func startHold(_ dir: Double, finger: Bool) {
        arrowHold.task?.cancel()
        arrowHold.gen += 1
        let gen = arrowHold.gen
        arrowHold.dir = dir; arrowHold.from = .nan; arrowHold.t0 = Date(); arrowHold.last = arrowHold.t0; arrowHold.fast = false; arrowHold.finger = finger; arrowHold.ran = false
        arrowHold.task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled, self.timing != nil else { break }
                let now = Date()
                // a key let go: no more repeats
                if !self.arrowHold.finger, now.timeIntervalSince(self.arrowHold.last) > (self.arrowHold.fast ? 0.25 : 0.6) { break }
                let t = now.timeIntervalSince(self.arrowHold.t0) - 0.4
                guard t > 0, self.arrowHold.finger || self.arrowHold.fast else { continue }
                if !self.arrowHold.ran {
                    self.arrowHold.ran = true
                    if self.arrowHold.from.isNaN { self.timingSetEarly(false); self.timingStep = .set; self.arrowHold.from = self.player.subDelay + self.arrowHold.dir * 0.1 }
                }
                self.player.setSubDelay(max(-60, min(60, ((self.arrowHold.from + self.arrowHold.dir * Self.holdShift(t)) * 10).rounded() / 10)))
            }
            if let self, self.arrowHold.gen == gen { self.arrowHold.task = nil }
        }
    }

    private func endHold() {
        arrowHold.task?.cancel()
        arrowHold.task = nil
    }

    func nudge(_ d: Double) {
        timingSetEarly(false)
        timingStep = .set
        player.setSubDelay(max(-60, min(60, ((player.subDelay + d) * 10).rounded() / 10)))
    }

    private func lineCame() {
        guard !player.subText.isEmpty else { return }
        // in the file's own time: mpv's sub-start has no delay in it (2.0 with a 1.5 s delay showing it at 3.5)
        lineAt = player.subStart >= 0 ? player.subStart : player.exactPosition - player.subDelay
        if timingStep == .wait { waitTask?.cancel(); matchLine(at: lineAt) }
    }

    /// the line that starts at `at` in the file should show when it was heard: delay = heard - at, whatever
    /// the delay is now (the listening lead included)
    private func matchLine(at: Double) {
        timingStep = .set
        if at >= 0 {
            timingEarly = false
            player.setSubDelay(max(-60, min(60, ((heard - at) * 100).rounded() / 100)))
        } else { timingSetEarly(false) }
    }

    func heardIt() {
        heard = player.exactPosition - Self.reaction
        heardLine = player.subText
        heardLineAt = lineAt
        timingChoice = 0
        if heardLine.isEmpty { waitForLine() } else { timingStep = .which }
    }

    func pickLine(_ c: Int) {
        if c == 0 { matchLine(at: heardLineAt) } else { waitForLine() }
    }

    private func waitForLine() {
        timingStep = .wait
        waitTask?.cancel()
        waitTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(25))
            guard !Task.isCancelled, let self, self.timingStep == .wait else { return }
            self.timingStep = .ear
        }
    }

    func timingBack() { waitTask?.cancel(); timingStep = .ear }

    /// kept only when it moved (qml Timing.finish)
    func closeTiming(save: Bool) {
        endHold()
        let before = timing
        // undo / back / close: the timing it had (the early lines go with it); kept: as it is now
        if save { timingSetEarly(false) } else { timingEarly = false; if let before { player.setSubDelay(before) } }
        timing = nil
        waitTask?.cancel()
        player.watchSubLine(false)
        player.onSubLine = nil
        player.setSubtitleLift(shown)
        player.positionShown = shown
        guard save, player.subDelay != before else { return }
        Task {
            let ok = (try? await Core.shared.raw("match.offset", ["ms": Int((player.subDelay * 1000).rounded())])) != nil
            // an episode: the same subtitles' timing carries on to the next ones (core set_offset)
            let episode = app?.playTarget?.season != nil
            app?.toast(!ok ? L("Couldn't keep the timing") : episode ? L("Timing kept, for the next episodes too") : L("Timing kept for these subtitles"))
        }
    }
}

@MainActor @Observable
final class MatchModel {
    struct Line { var id: String; var icon: String; var label: String; var detail: String }
    let info: [String: Any]
    var index = 0
    init(info: [String: Any]) { self.info = info }

    var sub: [String: Any]? { info["sub"] as? [String: Any] }
    var liked: Bool {
        func good(_ k: String) -> Bool { ((info[k] as? [String: Any])?["verdict"] as? NSNumber)?.intValue == 2 }
        return good("releaseMark") && (sub == nil || good("subMark"))
    }
    var release: String { (info["release"] as? [String: Any])?["label"] as? String ?? L("This source") }
    /// where a downloaded one came from, by the name the core saved it under (qml Tracks.siteOf)
    static func siteOf(_ file: String?) -> String {
        let f = (file ?? "").split(separator: "/").last.map(String.init) ?? ""
        return f.hasPrefix("org-") ? "OpenSubtitles.org" : f.hasPrefix("titlovi-") ? "Titlovi.com" : f.hasPrefix("sa-") ? L("Subtitle addon") : "OpenSubtitles"
    }

    /// "English · SDH · In the file", "Serbian · OpenSubtitles · made for KILLERS"
    var subLine: String {
        guard let s = sub else { return L("Subtitles off") }
        let lang = Lang.name(s["lang"] as? String)
        var parts = [lang]
        if s["embedded"] as? Bool == true {
            if let n = s["name"] as? String, !n.isEmpty, !n.lowercased().contains(lang.lowercased()) { parts.append(n) }
            parts.append(L("In the file"))
        } else {
            let p = s["provider"] as? String ?? ""
            parts.append(p == "file" ? L("Added") : p == "opensubtitles.org" ? "OpenSubtitles.org" : p == "titlovi" ? "Titlovi.com"
                         : p == "opensubtitles" || p == "v3" || p.isEmpty ? "OpenSubtitles" : p)
            if let g = s["group"] as? String, !g.isEmpty { parts.append(L("made for %1", g)) }
        }
        return parts.joined(separator: "  ·  ")
    }

    var lines: [Line] {
        let on = sub != nil
        var out = [Line(id: "good", icon: "checkmark.circle", label: liked ? L("Good match · saved") : L("Good match"),
                        detail: on ? L("Remember this source and subtitles") : L("Remember this source"))]
        // the subtitle fixes together, then the release. one line for timing: the sheet leads with other
        // subtitles, then by ear, by hand
        if on {
            out.append(Line(id: "sync", icon: "arrow.triangle.2.circlepath", label: L("Subtitles out of sync"), detail: L("Other subtitles, by ear or by hand")))
            out.append(Line(id: "wrong", icon: "captions.bubble", label: L("Wrong subtitles"), detail: L("Another episode, language or cut")))
        }
        // only when another source is left to move to
        if info["others"] as? Bool != false {
            out.append(Line(id: "av", icon: "film", label: L("Picture or sound problem"), detail: L("Another source, from the same spot")))
        }
        return out
    }
}

struct MatchSheet: View {
    let osd: Osd
    let model: MatchModel
    let u: CGFloat
    /// the line a finger is down on
    @GestureState private var downAt: Int?
    /// the line under the mouse: only that one is lit for it
    @State private var overAt: Int?

    /// the timing line says where it's set now
    private func detail(_ l: MatchModel.Line) -> String {
        let d = osd.player.subDelay
        guard l.id == "sync", d != 0 else { return l.detail }
        return (d > 0 ? "+" : "−") + String(format: "%.1f s", abs(d)) + "  ·  " + (d > 0 ? L("later") : L("earlier"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4 * u) {
                Text(L("How's this one?")).font(Theme.display(30 * u, .bold)).foregroundStyle(Theme.fg)
                Text(model.release).font(Theme.text(21 * u, .medium)).foregroundStyle(Theme.fg2)
                Text(model.subLine).font(Theme.text(20 * u)).foregroundStyle(Theme.fg3)
            }
            .lineLimit(1)
            .padding(.horizontal, 30 * u)
            .padding(.top, 14 * u)
            .padding(.bottom, 18 * u)
            ForEach(Array(model.lines.enumerated()), id: \.offset) { i, l in
                // a finger sees no focus, only the press
                let foc = Theme.touch ? downAt == i : Theme.lit(model.index == i, overAt == i)
                HStack(spacing: 24 * u) {
                    Image(systemName: l.icon).font(.system(size: 30 * u, weight: .medium))
                        .foregroundStyle(l.id == "good" && model.liked ? Theme.accent : Theme.fg)
                        .frame(width: 36 * u)
                    VStack(alignment: .leading, spacing: 4 * u) {
                        Text(l.label).font(Theme.text(26 * u, .medium)).foregroundStyle(Theme.fg)
                        Text(detail(l)).font(Theme.text(20 * u)).foregroundStyle(foc ? Theme.fg2 : Theme.fg3)
                    }
                    .lineLimit(1)
                }
                .padding(.horizontal, 30 * u)
                .frame(maxWidth: .infinity, minHeight: (Theme.touch ? 90 : 108) * u, alignment: .leading)
                .rowGlass(foc, radius: 24 * u)
                .contentShape(.rect)
                .onContinuousHover { phase in if case .active = phase, Input.hoverLive, model.index != i { model.index = i } }
                .hover { inside in overAt = inside ? i : overAt == i ? nil : overAt }
                .onTapGesture { osd.choose(l.id) }
                #if os(iOS)
                .simultaneousGesture(DragGesture(minimumDistance: 0).updating($downAt) { _, d, _ in d = i })
                #endif
            }
        }
        .padding(16 * u)
        .panelGlass(40 * u, u: u, lift: -0.35)
    }
}

/// the subtitle timing at the top (qml Timing): by ear or by hand, the line on screen shown live.
/// the mouse or a finger get buttons for all of it, a tap outside keeps it
struct TimingSheet: View {
    let osd: Osd
    let u: CGFloat

    var body: some View {
        let player = osd.player
        let d = player.subDelay
        let step = osd.timingStep
        let pointing = Theme.mouse || Theme.touch
        let secs = String(format: "%.1f", abs(d))
        let title: String = switch step {
        case .pick: L("Subtitles out of sync")
        case .ear: L("Sync by Ear")
        case .which: L("Which line was it?")
        case .wait: L("Waiting for the line…")
        case .set: (d > 0 ? "+" : d < 0 ? "−" : "") + secs + " s"
        }
        let detail: String = switch step {
        case .pick: L("Worse as it goes on: other subtitles. Off by the same amount all through: by ear or by hand.")
        case .ear: Theme.touch ? L("Tap Heard It the moment you hear a line start") : Theme.mouse ? L("Click Heard It the moment you hear a line start")
            : L("Press OK the moment you hear a line start")
        case .which: L("The one on screen, or one that isn't up yet?")
        case .wait: L("It's matched the moment it shows")
        case .set: d > 0 ? L("Subtitles come %1 s later").replacingOccurrences(of: "%1", with: secs)
            : d < 0 ? L("Subtitles come %1 s earlier").replacingOccurrences(of: "%1", with: secs) : L("Subtitles as they came")
        }
        let hint: String = if osd.timingPlay && (step == .pick || step == .ear || step == .set) { L("◀ ▶  choose     OK  press     ▲  timing") } else { switch step {
        case .pick: L("◀ ▶  choose     OK  pick     ▼  playback     Back  close")
        case .ear: L("OK  heard it     ◀ ▶  0.1 s     ▼  playback     Back  back")
        case .which: L("◀ ▶  choose     OK  pick     Back  back")
        case .wait: L("Back  back")
        case .set: L("◀ ▶  0.1 s     ▼  playback     OK  keep     Back  undo")
        } }
        let raw = step == .which ? osd.heardLine : player.subText
        let line = raw.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        VStack(spacing: 2 * u) {
            if !osd.timingWhy.isEmpty && (step == .pick || step == .ear) {
                Text(osd.timingWhy).font(Theme.text(21 * u, .semibold)).foregroundStyle(Theme.accent)
            }
            Text(title).font(Theme.rounded((step == .set ? 50 : 40) * u, .bold)).monospacedDigit().foregroundStyle(Theme.fg).lineLimit(1)
            Text(detail).font(Theme.text(23 * u, .medium)).foregroundStyle(Theme.fg2).multilineTextAlignment(.center)
                .padding(.top, 6 * u)
            Text(line.isEmpty ? "…" : "“" + line + "”")
                .font(Theme.text(27 * u, .medium)).italic(!line.isEmpty)
                .foregroundStyle(line.isEmpty ? Theme.fg3 : Theme.fg)
                .multilineTextAlignment(.center).lineLimit(2)
                .frame(height: 2 * 34 * u)
                .padding(.top, 14 * u)
            if pointing {
                HStack(spacing: 20 * u) {
                    switch step {
                    case .pick:
                        GlassButton(text: L("Other Subtitles"), icon: "arrow.triangle.2.circlepath", primary: true, focused: false, u: u * 0.85, flat: true).onTap { osd.timingChoose(0) }
                        GlassButton(text: L("By Ear"), focused: false, u: u * 0.85, flat: true).onTap { osd.timingChoose(1) }
                        GlassButton(text: L("By Hand"), focused: false, u: u * 0.85, flat: true).onTap { osd.timingChoose(2) }
                        GlassButton(text: L("Close"), focused: false, u: u * 0.85, flat: true).onTap { osd.closeTiming(save: false) }
                    case .ear:
                        RoundButton(icon: "chevron.left", u: u, held: { osd.holdArrow(-1, down: $0) }) { osd.tapArrow(-1) }
                        GlassButton(text: L("Back"), focused: false, u: u * 0.85, flat: true).onTap { osd.timingSetEarly(false); osd.timingStep = .pick }
                        GlassButton(text: L("Heard It"), primary: true, focused: false, u: u * 0.85, flat: true).onTap { osd.heardIt() }
                        RoundButton(icon: "chevron.right", u: u, held: { osd.holdArrow(1, down: $0) }) { osd.tapArrow(1) }
                    case .which:
                        GlassButton(text: L("On Screen"), focused: false, u: u * 0.85, flat: true).onTap { osd.pickLine(0) }
                        GlassButton(text: L("Not Up Yet"), focused: false, u: u * 0.85, flat: true).onTap { osd.pickLine(1) }
                    case .wait:
                        GlassButton(text: L("Back"), focused: false, u: u * 0.85, flat: true).onTap { osd.timingBack() }
                    case .set:
                        RoundButton(icon: "chevron.left", u: u, held: { osd.holdArrow(-1, down: $0) }) { osd.tapArrow(-1) }
                        GlassButton(text: L("By Ear"), focused: false, u: u * 0.85, flat: true).onTap { osd.timingToEar() }
                        GlassButton(text: L("Undo"), focused: false, u: u * 0.85, flat: true).onTap { osd.closeTiming(save: false) }
                        GlassButton(text: L("Keep"), primary: true, focused: false, u: u * 0.85, flat: true).onTap { osd.closeTiming(save: true) }
                        RoundButton(icon: "chevron.right", u: u, held: { osd.holdArrow(1, down: $0) }) { osd.tapArrow(1) }
                    }
                }
                .padding(.top, 18 * u)
            } else {
                if step == .pick {
                    HStack(spacing: 20 * u) {
                        GlassButton(text: L("Other Subtitles"), icon: "arrow.triangle.2.circlepath", focused: !osd.timingPlay && osd.timingPick == 0, u: u * 0.8, flat: true)
                        GlassButton(text: L("By Ear"), focused: !osd.timingPlay && osd.timingPick == 1, u: u * 0.8, flat: true)
                        GlassButton(text: L("By Hand"), focused: !osd.timingPlay && osd.timingPick == 2, u: u * 0.8, flat: true)
                    }
                    .padding(.top, 12 * u)
                }
                if step == .which {
                    HStack(spacing: 20 * u) {
                        GlassButton(text: L("On Screen"), focused: osd.timingChoice == 0, u: u * 0.8, flat: true)
                        GlassButton(text: L("Not Up Yet"), focused: osd.timingChoice == 1, u: u * 0.8, flat: true)
                    }
                    .padding(.top, 12 * u)
                }
                Text(hint).font(Theme.text(19 * u, .medium)).foregroundStyle(Theme.fg3).padding(.top, 14 * u)
            }
        }
        .padding(.horizontal, 40 * u)
        .padding(.vertical, 24 * u)
        .frame(width: 760 * u)
        .panelGlass(44 * u, u: u, lift: -0.25)
    }
}

/// the playback under the timing (qml Timing's bar): replay a line, pause, try another file while timing
struct TimingBar: View {
    let osd: Osd
    let u: CGFloat
    @State private var width: CGFloat = 1

    var body: some View {
        let player = osd.player
        let others = osd.timingOthers
        let at = others.firstIndex(where: \.selected) ?? 0
        let lit = { (i: Int) in osd.timingPlay && osd.timingAt == i }
        HStack(spacing: 14 * u) {
            ForEach(0..<3, id: \.self) { i in
                let icon = i == 0 ? "gobackward.10" : i == 2 ? "goforward.10" : player.paused ? "play.fill" : "pause.fill"
                GlassButton(text: "", icon: icon, focused: lit(i), u: u * 0.9, flat: true).onTap { osd.timingPress(i) }
            }
            Text(Theme.time(player.position) + " / " + Theme.time(player.duration))
                .font(Theme.text(22 * u, .medium)).monospacedDigit().foregroundStyle(Theme.fg2)
                .padding(.horizontal, 8 * u)
            // where it is; a tap or drag seeks
            Capsule().fill(.white.opacity(0.22)).frame(height: 8 * u)
                .overlay(alignment: .leading) {
                    Capsule().fill(Theme.fg)
                        .frame(width: player.duration > 0 ? width * min(1, player.position / player.duration) : 0)
                }
                .frame(maxWidth: .infinity, minHeight: 40 * u)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max(1, $0) }
                .contentShape(.rect)
                #if !os(tvOS)
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    if player.duration > 0 { player.seek(to: max(0, min(1, g.location.x / width)) * player.duration) }
                })
                #endif
            if others.count > 1 {
                GlassButton(text: L("Other Subtitles  %1/%2", "\(at + 1)", "\(others.count)"), icon: "captions.bubble",
                            focused: lit(3), u: u * 0.9, flat: true).onTap { osd.timingNextFile() }
            }
        }
        .padding(.horizontal, 22 * u)
        .frame(height: 116 * u)
        .panelGlass(58 * u, u: u, lift: -0.25)
        .opacity(osd.timingPlay || Theme.mouse || Theme.touch ? 1 : 0.82)
        .animation(.easeOut(duration: 0.16), value: osd.timingPlay)
    }
}

/// the video full window with the tv osd over it
struct PlayerView: View {
    @Environment(AppModel.self) private var app
    let player: MPVPlayer
    @State private var osd: Osd?
    /// the last tap on the picture: two on one side jump
    @State private var lastTap: (at: Date, side: Int)?
    /// the fold across the screen (iphone duo), in this view's space
    @State private var fold: CGRect?
    /// a double tap's jump on its side: how far so far (taps in a row add up)
    @State private var jump: JumpFlash.Jump?

    /// upright on a big phone screen: the video above the fold, the controls below it (nil: one screen)
    private var split: (top: CGFloat, bottom: CGFloat)? {
        #if os(iOS)
        let s = app.size
        guard Platform.phone, s.height > s.width, min(s.width, s.height) >= 600 else { return nil }
        if let f = fold, f.width > s.width / 2, f.midY > s.height * 0.25, f.midY < s.height * 0.75 { return (f.minY, f.maxY) }
        return (s.height / 2, s.height / 2)
        #else
        return nil
        #endif
    }

    var body: some View {
        let split = split
        let W = app.size.width
        // below the fold: a phone's size, drawn like one
        let low = CGSize(width: W, height: app.size.height - (split?.bottom ?? 0))
        let lowU = split == nil ? app.u : Platform.boost(low) * min(low.height / 1080, low.width / 1920)
        let osdSize = split == nil ? app.size : low
        ZStack {
            Color.black
            VideoSurface(player: player)
                .frame(width: W, height: split?.top ?? app.size.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            #if os(iOS)
            // the picture is on the tv (airplay mirroring): the phone says so, its controls work on
            if Cast.shared.screen {
                VStack(spacing: 14 * lowU) {
                    Image(systemName: "airplayvideo").font(.system(size: 64 * lowU, weight: .semibold))
                    Text(L("Playing on %1", Cast.shared.name.isEmpty ? L("the TV") : Cast.shared.name))
                        .font(Theme.text(30 * lowU, .semibold))
                }
                .foregroundStyle(Theme.fg2)
                .frame(width: W, height: split?.top ?? app.size.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)
            }
            #endif

            if let osd {
                // gone, not just see-through, while hidden: glass over a moving picture is redrawn by the
                // system every frame (cpu, battery) even at opacity 0, and nothing follows the position
                if (osd.shown || player.state == .ended || split != nil) && osd.timing == nil {
                    OsdView(osd: osd, u: lowU, size: osdSize)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .transition(.opacity.animation(.easeOut(duration: 0.26)))
                }
                PillHost(osd: osd, u: lowU, size: osdSize)
                    .frame(width: osdSize.width, height: osdSize.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .opacity(osd.timing == nil ? 1 : 0)
                    .allowsHitTesting(osd.timing == nil)
                // the timing capsule stays up with the controls down
                if osd.timing != nil {
                    // a tap beside the box does nothing (it closes by Close, Undo or Keep only); it doesn't reach the player
                    Color.clear.contentShape(.rect).onTapGesture {}
                    TimingSheet(osd: osd, u: lowU)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .padding(.top, 64 * lowU + (split?.bottom ?? 0))
                    if osd.timingStep != .which {
                        TimingBar(osd: osd, u: lowU)
                            .frame(maxWidth: min(osdSize.width - 96 * lowU, 1240 * lowU))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, 56 * lowU)
                    }
                }
            }
            if let t = osd?.switching {
                SwitchingCard(text: t, u: app.u)
                    .frame(width: W, height: split?.top ?? app.size.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
            #if os(iOS)
            if let j = jump {
                JumpFlash(state: j, u: app.u)
                    .frame(width: W * 0.36, height: split?.top ?? app.size.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: j.side < 0 ? .topLeading : .topTrailing)
                    .allowsHitTesting(false)
                    .transition(.opacity.animation(.easeOut(duration: 0.3)))
            }
            #endif
            if let c = app.tipChoice {
                // below the fold, off the picture
                MatchTipView(choice: c)
                    .frame(width: osdSize.width, height: osdSize.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity.animation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.22)))
            }
        }
        .contentShape(.rect)
        #if os(iOS)
        .onGeometryChange(for: CGRect?.self) { g in
            guard #available(iOS 27.1, *) else { return nil }
            return g.reservedRegions(kind: .division, options: .includeInactive).first?.frame
        } action: { fold = $0 }
        .onChange(of: split == nil, initial: true) { _, one in osd?.docked = !one }
        #endif
        .onContinuousHover { _ in if Input.pointerLive { osd?.show(Osd.mouseSecs) } }
        #if os(iOS)
        // a finger: a tap shows or hides them (like phone players), a double tap on a side jumps 10 s
        .onTapGesture(coordinateSpace: .local) { at in
            if osd?.picker != nil || osd?.match != nil { osd?.closePickers(); return }
            // under the fold the controls stay: a tap on the picture is play / pause there
            if split != nil {
                if at.y < (split?.top ?? 0) { player.togglePause() }
                return
            }
            let W = app.size.width
            let side = at.x < W / 3 ? -1 : at.x > W * 2 / 3 ? 1 : 0
            let now = Date()
            if let last = lastTap, side != 0, last.side == side, now.timeIntervalSince(last.at) < 0.35 {
                // the first tap of the pair toggled the controls: keep them up while jumping
                player.seek(by: Double(side * 10))
                osd?.show()
                lastTap = (now, side)
                // the side says how far: a tap more in a row adds 10
                let n = (jump?.n ?? 0) + 1
                let secs = jump?.side == side ? (jump?.secs ?? 0) + 10 : 10
                withAnimation(.easeOut(duration: 0.12)) { jump = JumpFlash.Jump(side: side, secs: secs, n: n) }
                Haptics.soft()
                Task {
                    try? await Task.sleep(for: .milliseconds(800))
                    if jump?.n == n { jump = nil }
                }
                return
            }
            lastTap = (now, side)
            if osd?.shown == true { osd?.hideNow() } else { osd?.show() }
        }
        #else
        .onTapGesture {
            #if os(macOS)
            // the second click of a pair: full screen, and the first one's pause taken back. counted here, not
            // with a count: 2 gesture: swiftui then holds every click, the buttons' too, until a second can't come
            if let last = lastTap, Date().timeIntervalSince(last.at) < NSEvent.doubleClickInterval {
                lastTap = nil
                // the pause comes back as it was, without the symbol's swap: it ran into the window growing
                if last.side == 1 { osd?.quietIcon(); player.togglePause() }
                // a few frames on: the system's full screen zoom is a picture of the window as it is drawn then
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { WindowState.shared.toggle() }
                return
            }
            let pauses = osd?.picker == nil && osd?.match == nil && osd?.shown == true
            lastTap = (Date(), pauses ? 1 : 0)
            #endif
            if osd?.picker != nil || osd?.match != nil { osd?.closePickers() }
            else if osd?.shown == true { player.togglePause() } else { osd?.show() }
        }
        #endif
        .onAppear {
            osd = Osd(player: player, app: app)
            osd?.docked = split != nil
            #if os(iOS)
            let o = osd
            Touch.pinch = { [weak o] k, ended in o?.pinched(k, ended) }
            #endif
        }
        #if os(iOS)
        .onDisappear { Touch.pinch = nil }
        #endif
        // paused: up for good; playing again: down soon
        .onChange(of: player.paused) {
            MediaKeys.playing(true, paused: player.paused)
            if osd?.scrubLevel == 0 { osd?.show(player.paused ? 5 : 2) }
        }
        // the end: the next episode card takes the focus, otherwise back to where we were
        // tracks arriving: the list again, at once while the picker is up, else in the background
        .onChange(of: player.tracks.filter { $0.type == "sub" }.count) { if osd?.picker == "sub" { osd?.refreshAll() } else { osd?.prefetchAll() } }
        .onChange(of: player.state) {
            osd?.pillCheck()
            if player.state == .opening { osd?.forgetAll() }
            if player.state != .opening { osd?.stopSwitch(); app.startWatch?.cancel() }
            if player.state == .playing { osd?.show(5); if !player.trailer { app.scheduleTip() }; player.setSubtitleLift(true); if osd?.allGroups == nil { osd?.prefetchAll() } }
            if case .failed(let why) = player.state { app.playFailed(why); return }
            guard player.state == .ended else { return }
            #if os(macOS)
            if player.trailer { app.trailerDone(); return }
            #endif
            if player.next != nil { osd?.show(); osd?.zone = .skip } else { app.stopPlayback() }
        }
        .onChange(of: (osd?.shown ?? true) || player.state == .ended, initial: true) { _, up in player.setSubtitleLift(up) }
        // the lifted line ends 30 above the seek bar (OsdView: H - 224); upright split: the video has its own half
        .onChange(of: app.size, initial: true) {
            let H = app.size.height
            if split == nil, H > 0 { player.liftAt = max(50, min(85, 100 * (H - 254 * app.u) / H)) }
        }
        #if os(macOS)
        // a trackpad pinch: fit or fill, like the iphone's
        .simultaneousGesture(MagnifyGesture()
            .onChanged { v in osd?.pinched(v.magnification, false) }
            .onEnded { v in osd?.pinched(v.magnification, true) })
        // the cursor goes with the controls, and is back the moment the mouse moves (Input)
        .onChange(of: osd?.shown ?? true) { _, up in if up { PlayerCursor.show() } else { PlayerCursor.hide() } }
        .onDisappear { PlayerCursor.show() }
        #endif
    }
}

/// the player's cursor. hide and unhide are counted by the system, so they're paired here; set-hidden-until-
/// the-mouse-moves didn't hold (the controls going took it back)
@MainActor enum PlayerCursor {
    #if os(macOS)
    private(set) static var hidden = false
    /// only over our own window, and only while it's the one in front
    static func hide() {
        guard !hidden, NSApp.isActive, let w = NSApp.keyWindow, w.frame.contains(NSEvent.mouseLocation) else { return }
        hidden = true
        NSCursor.hide()
    }
    static func show() {
        guard hidden else { return }
        hidden = false
        NSCursor.unhide()
    }
    #else
    static func hide() {}
    static func show() {}
    #endif
}

struct OsdView: View {
    let osd: Osd
    let u: CGFloat
    let size: CGSize
    @State private var fullLeftW: CGFloat = 0
    @State private var shortLeftW: CGFloat = 0
    @State private var iconW: CGFloat = 0
    @State private var volW: CGFloat = 0
    @State private var transportW: CGFloat = 0

    var body: some View {
        let p = osd.player
        let W = size.width, H = size.height, margin = Theme.plainMargin(u), rm = Theme.rightMargin(u)
        let pos = osd.dragT ?? osd.pos, dur = p.duration
        let picking = osd.picker != nil || osd.match != nil
        // the scrub / held-seek chip rides above the thumb: the title steps aside for it
        let chip = !osd.bubble.isEmpty || osd.scrubLevel > 0 || osd.tipLeft
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [.init(color: .black.opacity(0), location: 0),
                                   .init(color: .black.opacity(0.42), location: 0.55),
                                   .init(color: .black.opacity(0.7), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(width: W, height: 560 * u)
                .offset(y: H - 560 * u)
            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .frame(width: W, height: 220 * u)

            // clock + ends at, top right
            VStack(alignment: .trailing, spacing: 2 * u) {
                TimelineView(.everyMinute) { ctx in
                    // sf rounded's tabular digits stop short of their advance: the ink lines up with "ends at" under it
                    Text(Theme.clock(ctx.date))
                        .font(Theme.rounded(46 * u, .bold)).foregroundStyle(Theme.fg).monospacedDigit()
                        .offset(x: 12 * u)
                    if dur - pos > 1 {
                        Text(L("Ends at %1", Theme.endsAt(dur - pos))).font(Theme.text(25 * u, .medium)).foregroundStyle(Theme.fg2)
                    }
                }
            }
            .textShade(.clock(u: u))
            .frame(width: W - rm, alignment: .trailing)
            .padding(.top, 56 * u)

            // the way out, top left like every page's back (a key reaches it going up, back arms it)
            RoundButton(icon: "chevron.left", u: u, size: 76, lit: osd.exitArmed || (osd.zone == .back && !Input.pointing)) {
                osd.app?.stopPlayback()
            }
            .offset(x: margin, y: WindowState.shared.belowLights(56 * u))

            // logo / title in a fixed box, bottom edge at H-336, the episode line under it
            // a soft shade under it by its own shape (qml Osd TextShade): a blue one on a bright meadow still reads
            LogoBox(url: p.logo, title: p.title, titleSize: 54 * u, leading: true, bottom: true)
                .frame(width: 520 * u, height: 150 * u)
                .shadow(color: .black.opacity(0.4), radius: 32 * u)
                // on the episode line, or down in its place when there's none (a movie)
                .offset(x: margin, y: H - ((p.subtitle ?? "").isEmpty ? 258 : 336) * u - 150 * u)
                .opacity(picking || chip ? 0 : 1)
                .animation(.easeInOut(duration: 0.16), value: picking || chip)
            if let sub = p.subtitle {
                Text(sub).font(Theme.display(30 * u, .semibold)).foregroundStyle(Theme.fg)
                    .textShade(TextShade(u: u, strength: 0.4))
                    .offset(x: margin, y: H - 298 * u)
                    .opacity(picking || chip ? 0 : 1)
                    .animation(.easeInOut(duration: 0.16), value: picking || chip)
            }

            // under a track list it would run through the glass: gone while one is up
            SeekBar(osd: osd, u: u)
                .frame(width: W - margin - rm, height: 8 * u)
                .offset(x: margin, y: H - 224 * u)
                .opacity(picking ? 0 : 1)
                .animation(.easeInOut(duration: 0.16), value: picking)

            // the times 10 up from the old H-170: air between them and the buttons
            Text(Theme.time(pos)).font(Theme.text(25 * u, .medium)).monospacedDigit().foregroundStyle(Theme.fg2)
                .offset(x: margin, y: H - 180 * u)
                .opacity(picking ? 0 : 1)
            Text("-" + Theme.time(dur - pos)).font(Theme.text(25 * u, .medium)).monospacedDigit().foregroundStyle(Theme.fg2)
                .frame(width: W - rm, alignment: .trailing)
                .offset(y: H - 180 * u)
                .opacity(picking ? 0 : 1)

            buttonRow(W: W, H: H, margin: margin)

            if osd.picker != nil {
                TrackPicker(osd: osd, u: u, size: size)
            }
            if let m = osd.match {
                // spans the left group (subtitles, audio, match), its bottom just above the row; with the
                // match button on the right, it ends over that button instead
                let right = osd.row.matchRight && !Platform.phone
                let w = right ? min(640 * u, W - margin - rm) : max(osd.matchSpan.w, 540 * u)
                let endX = osd.buttonFrames[.match]?.maxX ?? (W - rm)
                MatchSheet(osd: osd, model: m, u: u)
                    .frame(width: w)
                    .offset(x: right ? max(margin, min(endX, W - rm) - w) : min(osd.matchSpan.w > 0 ? osd.matchSpan.x : margin, W - w - rm))
                    .frame(width: W, height: H - 140 * u, alignment: .bottomLeading)
            }
        }
        .frame(width: W, height: H, alignment: .topLeading)
        .coordinateSpace(.named("osd"))
    }

    private func buttonRow(W: CGFloat, H: CGFloat, margin: CGFloat) -> some View {
        let p = osd.player
        let focusOf: (Osd.Button) -> Bool = { b in osd.lit(b) }
        let subLabel = p.tracks.first { $0.type == "sub" && $0.selected }.map { Lang.name($0.lang) } ?? L("Off")
        let subCode = p.tracks.first { $0.type == "sub" && $0.selected }.map { Lang.code($0.lang) } ?? L("Off")
        let audioCode = p.tracks.first { $0.type == "audio" && $0.selected }.map { ($0.lang ?? "").isEmpty || $0.lang == "und" ? "" : Lang.code($0.lang) } ?? ""
        let audioLabel: String = {
            guard let t = p.tracks.first(where: { $0.type == "audio" && $0.selected }) else { return L("Audio") }
            let ch = t.channels == 6 ? "5.1" : t.channels == 8 ? "7.1" : t.channels == 2 ? L("Stereo") : ""
            // a track without a language says what it is, not "unknown"
            let known = !(t.lang ?? "").isEmpty && t.lang != "und"
            return (known ? Lang.name(t.lang) : L("Audio")) + (ch.isEmpty ? "" : "  ·  " + ch)
        }()
        let phone = Platform.phone
        let gap = 18 * u, rm = Theme.rightMargin(u)
        // what fits, tried in order: everything; the match button over to the right beside fit; fit and
        // airplay folded into "more"; the languages short (EN); subtitles and audio without their labels; the transport off the
        // middle to the left (where it can't be centred). never two rows, never a button cut off
        let extras = (osd.fillButton ? 1 : 0) + (osd.castButton ? 1 : 0)
        let fold = extras >= 2
        func rightW(match: Bool, more: Bool) -> CGFloat {
            let n = (match ? 1 : 0) + (more ? 1 : extras) + (osd.fullButton ? 1 : 0)
            let parts = n + (volW > 0 ? 1 : 0)
            return volW + CGFloat(n) * iconW + CGFloat(max(parts - 1, 0)) * gap
        }
        let centre = (W - transportW) / 2
        func fits(_ left: CGFloat, _ right: CGFloat) -> Bool {
            margin + left + gap <= centre && centre + transportW + gap <= W - rm - right
        }
        let iconsW = 2 * iconW + gap
        let row: Osd.Row = {
            if phone || iconW == 0 { return Osd.Row() }
            if fits(fullLeftW + gap + iconW, rightW(match: false, more: false)) { return Osd.Row() }
            if fits(fullLeftW, rightW(match: true, more: false)) { return Osd.Row(matchRight: true) }
            if fold, fits(fullLeftW, rightW(match: true, more: true)) { return Osd.Row(matchRight: true, more: true) }
            if shortLeftW > 0, fits(shortLeftW, rightW(match: true, more: fold)) { return Osd.Row(matchRight: true, more: fold, short: true) }
            if fits(iconsW, rightW(match: true, more: fold)) { return Osd.Row(matchRight: true, more: fold, compact: true) }
            func roomy(_ w: CGFloat) -> Bool { margin + transportW + gap + w + gap <= W - rm - rightW(match: true, more: fold) }
            let short = !roomy(fullLeftW) && shortLeftW > 0 && roomy(shortLeftW)
            return Osd.Row(matchRight: true, more: fold, transportLeft: true, compact: !roomy(fullLeftW) && !short, short: short)
        }()
        let r = osd.row
        let compact = r.compact
        // a phone has nothing on the right (no volume, no full screen): the track buttons take that side,
        // the transport stays under the left thumb
        let toRight = phone && !osd.buttons.contains(.vol) && !osd.buttons.contains(.full) && !osd.buttons.contains(.fill)
        let left = HStack(spacing: gap) {
            rowButton(.subs, text: compact ? "" : r.short ? subCode : subLabel, icon: "tv.subtitles", focused: focusOf(.subs))
            rowButton(.audio, text: compact ? "" : r.short ? audioCode : audioLabel, icon: "speaker.wave.2", focused: focusOf(.audio))
            if (phone || !r.matchRight) && !osd.player.trailer { rowButton(.match, text: "", icon: "questionmark.circle", focused: focusOf(.match)) }
            if phone, osd.castButton { rowButton(.cast, text: "", icon: "airplayvideo", focused: focusOf(.cast)) }
        }
        let transportFirst = phone || r.transportLeft
        return ZStack(alignment: .topLeading) {
            GlassGroup(spacing: gap) {
                HStack(spacing: gap) {
                    if toRight { Spacer(minLength: transportW + gap) }
                    left
                        .padding(.leading, transportFirst && !toRight ? transportW + gap : 0)
                        // the widths with the labels and of one round button, to know what fits
                        .background(alignment: .leading) {
                            HStack(spacing: gap) {
                                GlassButton(text: subLabel, icon: "tv.subtitles", focused: false, u: u)
                                GlassButton(text: audioLabel, icon: "speaker.wave.2", focused: false, u: u)
                            }
                            .fixedSize()
                            .hidden()
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fullLeftW = $0 }
                        }
                        .background(alignment: .leading) {
                            HStack(spacing: gap) {
                                GlassButton(text: subCode, icon: "tv.subtitles", focused: false, u: u)
                                GlassButton(text: audioCode, icon: "speaker.wave.2", focused: false, u: u)
                            }
                            .fixedSize()
                            .hidden()
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { shortLeftW = $0 }
                        }
                        .background(alignment: .leading) {
                            GlassButton(text: "", icon: "questionmark.circle", focused: false, u: u)
                                .fixedSize()
                                .hidden()
                                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { iconW = $0 }
                        }
                    if !toRight { Spacer(minLength: 0) }
                    HStack(spacing: gap) {
                        if osd.buttons.contains(.vol) {
                            VolumeControl(osd: osd, u: u)
                                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { volW = $0 }
                        }
                        if !phone, r.matchRight, !osd.player.trailer { rowButton(.match, text: "", icon: "questionmark.circle", focused: focusOf(.match)) }
                        if r.more {
                            rowButton(.more, text: "", icon: "ellipsis", focused: focusOf(.more))
                        } else {
                            if osd.buttons.contains(.fill) {
                                rowButton(.fill, text: "", icon: osd.fill ? "rectangle.arrowtriangle.2.inward" : "rectangle.arrowtriangle.2.outward",
                                          focused: focusOf(.fill))
                            }
                            if !phone, osd.buttons.contains(.cast) { rowButton(.cast, text: "", icon: "airplayvideo", focused: focusOf(.cast)) }
                        }
                        if osd.buttons.contains(.full) {
                            rowButton(.full, text: "", icon: WindowState.shared.fullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                      focused: focusOf(.full))
                        }
                    }
                }
            }
            .padding(.leading, margin).padding(.trailing, rm)
            .frame(width: W, height: 104 * u)

            // transport in one glass capsule: 14 round the 76 circles, 10 round play. iphone and ipad: as
            // tall as the other buttons (76), 6 round its 64 play
            let small = Platform.ios
            HStack(spacing: (small ? 4 : 10) * u) {
                ForEach([Osd.Button.rew, .play, .fwd], id: \.self) { b in
                    TransportKey(osd: osd, b: b, focused: focusOf(b), small: small, u: u)
                }
            }
            .padding(.horizontal, (small ? 6 : 14) * u)
            .frame(height: (small ? 76 : 104) * u)
            // the buttons' glass: plain .regular read darker than the row beside it
            .overlay { GlassRim(shape: Capsule(), u: u, glint: false) }
            .nxGlass(.tinted(.white.opacity(0.12)), in: .capsule)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { transportW = $0 }
            .frame(height: 104 * u)
            // centred: the row above was picked so that it fits there
            .offset(x: transportFirst ? margin : (W - transportW) / 2)
        }
        .frame(width: W, height: 104 * u, alignment: .topLeading)
        .offset(y: H - 86 * u - 52 * u)
        .onChange(of: row, initial: true) { _, v in if osd.row != v { osd.row = v } }
    }

    private func rowButton(_ b: Osd.Button, text: String, icon: String, focused: Bool) -> some View {
        GlassButton(text: text, icon: icon, focused: focused, u: u)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("osd")) } action: { osd.buttonFrames[b] = $0 }
            .onContinuousHover { phase in
                if case .active = phase {
                    if osd.hover != b { osd.hover = b }
                    if Input.pointerLive { osd.point(b) }
                } else if osd.hover == b { osd.hover = nil }
            }
            .onTap { osd.act(b) }
    }
}

/// a spinner and what's happening, mid-screen in glass (qml Switching)
struct SwitchingCard: View {
    let text: String
    let u: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Spinner(size: 64 * u).padding(.top, 54 * u)
            Spacer(minLength: 0)
            Text(text).font(Theme.text(27 * u, .medium)).foregroundStyle(Theme.fg).lineLimit(1)
                .padding(.bottom, 46 * u)
        }
        .padding(.horizontal, 48 * u)
        .frame(minWidth: 320 * u)
        .frame(height: 232 * u)
        .fixedSize(horizontal: true, vertical: false)
        .panelGlass(44 * u, u: u)
    }
}

/// a double tap's jump: a soft glow from that edge, the arrow and how far
struct JumpFlash: View {
    struct Jump: Equatable { let side: Int; let secs: Int; let n: Int }
    let state: Jump
    let u: CGFloat

    var body: some View {
        let back = state.side < 0
        ZStack {
            // the glow hugs the edge it came from
            Ellipse()
                .fill(RadialGradient(colors: [.white.opacity(0.16), .white.opacity(0)], center: .center, startRadius: 0, endRadius: 420 * u))
                .frame(width: 900 * u, height: 1100 * u)
                .offset(x: (back ? -1 : 1) * 260 * u)
            VStack(spacing: 10 * u) {
                Image(systemName: back ? "gobackward" : "goforward")
                    .font(.system(size: 64 * u, weight: .semibold))
                    .symbolEffect(.bounce, value: state.n)
                Text(back ? L("%1 s back", state.secs) : L("%1 s ahead", state.secs))
                    .font(Theme.text(28 * u, .semibold)).monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.15), value: state.secs)
            }
            .foregroundStyle(Theme.fg)
            .textShade(TextShade(u: u, strength: 0.4))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
}

/// rewind / play / forward in the transport capsule
private struct TransportKey: View {
    let osd: Osd
    let b: Osd.Button
    let focused: Bool
    var small = false
    let u: CGFloat
    @State private var box = PressRect()
    private var down: Bool { FingerDown.on(box.r) }

    var body: some View {
        // touch: play is the white one, the others light while pressed
        let foc = Theme.touch ? b == .play || down : focused
        let d = (small ? (b == .play ? 64 : 58) : (b == .play ? 84 : 76)) * u
        Image(systemName: b == .play ? (osd.player.paused ? "play.fill" : "pause.fill") : b == .rew ? "arrow.counterclockwise" : "arrow.clockwise")
            .font(.system(size: (b == .play ? 34 : 28) * (small ? 0.76 : 1) * u, weight: .semibold))
            .contentTransition(osd.iconQuiet ? .identity : .symbolEffect(.replace, options: .speed(2.5)))
            .foregroundStyle(foc ? Theme.focusFg : Theme.fg)
            .frame(width: d, height: d)
            .background { Circle().fill(foc ? Color.white : .clear).scaleEffect(foc ? 1.1 : 1) }
            .animation(Theme.lift, value: foc)
            .contentShape(.circle)
            .onContinuousHover { phase in
                if case .active = phase {
                    if osd.hover != b { osd.hover = b }
                    if Input.pointerLive { osd.point(b) }
                } else if osd.hover == b { osd.hover = nil }
            }
            .onTap { osd.act(b) }
            #if !os(macOS)
            .pressBox(box)
            #endif
    }
}

/// skip intro / recap / credits, or the next episode card near the end (no countdown, house
/// rule); white while it has the focus, which it has whenever the controls are down
/// the pill only while it shows
struct PillHost: View {
    let osd: Osd
    let u: CGFloat
    let size: CGSize

    var body: some View {
        // not over an open panel (a phone's subtitle list reaches the pill's corner)
        if osd.pillShown && osd.picker == nil && osd.match == nil {
            SkipPill(osd: osd, u: u, size: size)
                .transition(.opacity.animation(.easeOut(duration: 0.3)))
        }
    }
}

struct SkipPill: View {
    let osd: Osd
    let u: CGFloat
    let size: CGSize

    var body: some View {
        let p = osd.player
        let next = osd.pillNext
        // alone on screen it's the white one; with the controls up, the mouse lights it by being on it
        let foc = !osd.shown || (Input.pointing ? Theme.mouse && osd.hoverPill : osd.zone == .skip)
        let label = osd.pillLabel
        let cardW = 340 * u
        ZStack {
            if next, let n = p.next {
                VStack(alignment: .leading, spacing: 0) {
                    Art(url: n.still, radius: 18 * u, px: 700, u: u)
                        .frame(width: cardW - 24 * u, height: (cardW - 24 * u) * 9 / 16)
                    Spacer(minLength: 0)
                    Text(L("Next Episode"))
                        .font(Theme.text(16 * u, .semibold))
                        .foregroundStyle(foc ? Theme.focusFg.opacity(0.6) : Theme.fg2)
                    Text("S\(n.season) · E\(n.episode)" + (n.title.map { "  " + $0 } ?? ""))
                        .font(Theme.display(21 * u, .semibold)).lineLimit(1)
                        .foregroundStyle(foc ? Theme.focusFg : Theme.fg)
                }
                .padding(12 * u)
                .padding(.bottom, 6 * u)
                .frame(width: cardW, height: (cardW - 24 * u) * 9 / 16 + 88 * u, alignment: .topLeading)
                .background { RoundedRectangle(cornerRadius: 30 * u).fill(Color.white).opacity(foc ? 1 : 0) }
                .nxGlass(.regular, in: .rect(cornerRadius: 30 * u))
            } else {
                Text(label)
                    .font(Theme.display(29 * u, .semibold))
                    .foregroundStyle(foc ? Theme.focusFg : Theme.fg)
                    .padding(.horizontal, 40 * u)
                    .frame(height: 84 * u)
                    .background { Capsule().fill(Color.white).opacity(foc ? 1 : 0) }
                    .nxGlass(.regular, in: .capsule)
                    // its time, draining round the inside of the edge (like a card's undo)
                    .overlay {
                        if osd.pillRing {
                            PillRingView(osd: osd, u: u, color: foc ? Color(white: 0.1).opacity(0.38) : Color.white.opacity(0.65))
                        }
                    }
            }
        }
        .shadow(color: .black.opacity(foc ? 0.55 : 0.28), radius: 22 * u, y: 16 * u)
        .animation(.easeOut(duration: 0.14), value: foc)
        // a new label or the next card grows into place
        .animation(.easeOut(duration: 0.26), value: label)
        .animation(.easeOut(duration: 0.26), value: next)
        .contentShape(.rect)
        .hover { osd.hoverPill = $0 }
        .onTap { osd.skipAction() }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(.trailing, Theme.rightMargin(u))
        .padding(.bottom, (osd.shown ? 300 : 150) * u)
        .animation(.easeOut(duration: 0.26), value: osd.shown)
    }
}

/// a skip button's time left: a line clockwise from the top centre, its end backing off as it runs out
struct PillRingView: View {
    let osd: Osd
    let u: CGFloat
    let color: Color

    var body: some View {
        if let ends = osd.pillEnds {
            TimelineView(.animation) { ctx in
                ring(max(0, ends.timeIntervalSince(ctx.date)) / max(0.001, osd.pillTotal))
            }
        } else {
            ring(osd.pillHeld / max(0.001, osd.pillTotal))
        }
    }

    private func ring(_ f: Double) -> some View {
        PillOutline(inset: 7 * u)
            .trim(from: 0, to: min(1, max(0, f)))
            .stroke(color, style: StrokeStyle(lineWidth: 3.5 * u, lineCap: .butt))
            .allowsHitTesting(false)
    }
}

/// a capsule's outline from the top centre, clockwise
struct PillOutline: Shape {
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let b = rect.insetBy(dx: inset, dy: inset)
        let r = b.height / 2
        var p = Path()
        p.move(to: CGPoint(x: b.midX, y: b.minY))
        p.addLine(to: CGPoint(x: b.maxX - r, y: b.minY))
        p.addArc(center: CGPoint(x: b.maxX - r, y: b.midY), radius: r, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: b.minX + r, y: b.maxY))
        p.addArc(center: CGPoint(x: b.minX + r, y: b.midY), radius: r, startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// the seek bar: buffered ahead, played, the thumb (purple fill while it has the focus). the mouse gets
/// a dot and the time where it points; held by a pointer the thumb stays under it, the picture follows
/// on keyframes while it's in the cache and goes to the exact spot on release
struct SeekBar: View {
    let osd: Osd
    let u: CGFloat
    @State private var hoverX: CGFloat?
    @State private var dragX: CGFloat?
    @State private var dragMouse = false
    /// after a release: the bar waits at the spot until the seek lands
    @State private var landT: Double?
    @State private var cacheLo: Double = 0
    @State private var cacheHi: Double = 0
    @State private var shownT: Double = -1
    @State private var previewAt = Date.distantPast

    var body: some View {
        let p = osd.player
        GeometryReader { g in
            let w = g.size.width
            let held: Double? = dragX.map { max(0, min(1, $0 / w)) * p.duration } ?? landT
            let frac = p.duration > 0 ? min(1, (held ?? osd.pos) / p.duration) : 0
            let foc = (osd.zone == .bar && osd.shown) || dragX != nil || (Theme.mouse && hoverX != nil)
            let ahead = p.duration > 0 ? min(1, (p.position + p.cacheAhead) / p.duration) : 0
            // never narrower than it is tall: a shorter capsule loses its round ends
            let fill = { (f: CGFloat) in f > 0 ? max(g.size.height, w * f) : 0 }
            let tipX: CGFloat? = Theme.mouse ? (dragX != nil ? (dragMouse ? dragX : nil) : hoverX) : nil
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25))
                Capsule().fill(Color.white.opacity(0.22)).frame(width: fill(ahead))
                Capsule().fill(Theme.barFill(foc)).frame(width: fill(frac))
            }
            .frame(height: g.size.height)
            // the mouse's dot where it points (the play dot stays)
            .overlay(alignment: .leading) {
                if Theme.mouse, let x = hoverX, dragX == nil {
                    Circle().fill(Color.white.opacity(0.5))
                        .frame(width: 30 * u, height: 30 * u)
                        .offset(x: max(0, min(w, x)) - 15 * u)
                        .allowsHitTesting(false)
                }
            }
            // the knob only while the bar has focus: the fill says where it is otherwise. an
            // overlay: inside the stack it stretched the whole bar to its own height
            .overlay(alignment: .leading) {
                Circle().fill(.white)
                    .frame(width: 26 * u, height: 26 * u)
                    .shadow(color: .black.opacity(0.35), radius: 6 * u, y: 2 * u)
                    .scaleEffect(foc ? 1 : 0.2)
                    .opacity(foc ? 1 : 0)
                    .offset(x: w * frac - 13 * u)
                    .animation(.easeOut(duration: 0.16), value: foc)
            }
            .overlay(alignment: .topLeading) { chip(w: w, frac: frac) }
            .overlay(alignment: .topLeading) {
                if let x = tipX, p.duration > 0, osd.scrubLevel == 0, osd.bubble.isEmpty {
                    tip(time: max(0, min(1, x / w)) * p.duration, x: max(0, min(w, x)), w: w)
                }
            }
            .contentShape(.rect.inset(by: -24 * u))
            #if !os(tvOS)
            .onContinuousHover { phase in
                if case .active(let at) = phase { hoverX = at.x } else { hoverX = nil }
                let left = Theme.mouse && hoverX.map { $0 < 520 * u } == true
                if osd.tipLeft != left { osd.tipLeft = left }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    guard p.duration > 0 else { return }
                    if dragX == nil {
                        if osd.picker != nil || osd.match != nil { osd.closePickers() }
                        dragMouse = Theme.mouse
                        cacheLo = p.exactPosition - 20
                        cacheHi = p.exactPosition + p.cacheAhead
                        shownT = -1
                        landT = nil
                    }
                    dragX = max(0, min(w, v.location.x))
                    let t = max(0, min(1, v.location.x / w)) * p.duration
                    if !dragMouse { osd.dragT = t }
                    // keyframes while it's in the cache, a few times a second
                    if t >= cacheLo, t <= cacheHi, abs(t - shownT) >= 1, Date().timeIntervalSince(previewAt) >= 0.12 {
                        p.seekPreview(t)
                        shownT = t
                        previewAt = Date()
                    }
                    osd.show(5, .bar)
                }
                .onEnded { v in
                    guard p.duration > 0 else { dragX = nil; return }
                    let t = max(0, min(1, v.location.x / w)) * p.duration
                    dragX = nil
                    landT = t
                    if !dragMouse { osd.dragT = t }
                    p.seek(to: t)
                    osd.show(dragMouse ? Osd.mouseSecs : 5, .bar)
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(3))
                        if landT == t { landT = nil; if osd.dragT == t { osd.dragT = nil } }
                    }
                })
            .onChange(of: p.position) { _, now in
                if let l = landT, abs(now - l) < 1.5 { landT = nil; if osd.dragT != nil { osd.dragT = nil } }
            }
            #endif
        }
    }

    /// the time where the mouse points, in a glass capsule above the bar
    private func tip(time: Double, x: CGFloat, w: CGFloat) -> some View {
        let margin = Theme.plainMargin(u)
        return Text(Theme.time(time))
            .font(Theme.text(22 * u, .semibold)).monospacedDigit()
            .foregroundStyle(Theme.fg)
            .padding(.horizontal, 18 * u)
            .frame(height: 48 * u)
            .nxGlass(.regular, in: .capsule)
            .fixedSize()
            .alignmentGuide(.leading) { d in -max(-margin + 24 * u, min(w - d.width + margin - 24 * u, x - d.width / 2)) }
            .alignmentGuide(.top) { d in d.height + 26 * u }
            .allowsHitTesting(false)
    }
}

extension SeekBar {
    /// the scrub speed or held-seek jump above the thumb, kept a little inside the screen edges
    fileprivate func chip(w: CGFloat, frac: CGFloat) -> some View {
        let margin = Theme.plainMargin(u)
        let on = osd.scrubLevel > 0 || !osd.bubble.isEmpty
        return HStack(spacing: 10 * u) {
            if osd.scrubLevel > 0 {
                Image(systemName: osd.scrubDir > 0 ? "forward.fill" : "backward.fill")
                    .font(.system(size: 18 * u, weight: .semibold))
                    .frame(width: 26 * u, height: 26 * u)
            }
            Text(osd.scrubLevel > 0 ? "×\(Int(osd.scrubRate))   " + Theme.time(osd.scrubT) : osd.bubble)
                .font(Theme.text(24 * u, .semibold)).monospacedDigit()
        }
            .foregroundStyle(Theme.fg)
            .padding(.horizontal, 20 * u)
            .frame(height: 56 * u)
            .nxGlass(.regular, in: .capsule)
            .fixedSize()
            .alignmentGuide(.leading) { d in
                let x = max(-margin + 24 * u, min(w - d.width + margin - 24 * u, frac * w - d.width / 2))
                return -x
            }
            .alignmentGuide(.top) { d in d.height + 26 * u }
            .opacity(on ? 1 : 0)
            .animation(.easeInOut(duration: 0.16), value: on)
    }
}

/// the subtitle or audio picker: a glass popover over the subtitles + audio buttons, its bottom
/// just above the row (qml Tracks)
struct TrackPicker: View {
    let osd: Osd
    let u: CGFloat
    let size: CGSize

    var body: some View {
        let lines = osd.pickerLines
        let linesH = lines.reduce(0) { $0 + ($1.header ? 84 : $1.detail.isEmpty ? 84 : 108) } * u
        let h = min(size.height - 200 * u, linesH + 32 * u)
        let g = osd.leftGroup
        let m = Theme.plainMargin(u)
        // "more" opens over its own button on the right
        let more = osd.picker == "more"
        let endX = min(osd.buttonFrames[.more]?.maxX ?? size.width, size.width - Theme.rightMargin(u))
        let w = more ? min(size.width - m - Theme.rightMargin(u), 600 * u)
            : min(size.width - m - Theme.rightMargin(u), max(g.w > 0 ? g.w : 470 * u, osd.picker == "sub" ? 760 * u : 0))
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                        if l.header {
                            Text(l.label)
                                .font(Theme.display(28 * u, .bold)).foregroundStyle(Theme.fg2)
                                .padding(.leading, 30 * u).padding(.bottom, 22 * u)
                                .frame(maxWidth: .infinity, minHeight: 84 * u, alignment: .bottomLeading)
                        } else {
                            let value = l.kind == "more" ? (osd.expanded ? "⌃" : "⌄") : l.kind == "size" ? l.value
                                : ["file", "timing", "cast"].contains(l.kind) ? "›" : l.selected ? "✓" : ""
                            // no lift: it would eat the inset and crowd the corners
                            SettingsRow(line: SettingsModel.Line(label: l.label, detail: l.detail, value: value, dim: l.dim),
                                        focused: osd.pickerIndex == i, u: u, grow: 1)
                                .id(i)
                                .onContinuousHover { phase in if case .active = phase, Input.hoverLive, osd.pickerIndex != i { osd.pickerIndex = i } }
                                .onTap(.select) { osd.pickerIndex = i; osd.pick(i) }
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(linesH + 32 * u <= h)
            // keys only: under the mouse a list stays where it is (the wheel moves it)
            .onChange(of: osd.pickerIndex) { _, i in if !Input.pointerHolds { withAnimation(.easeOut(duration: 0.16)) { proxy.scrollTo(i) } } }
        }
        // 16 all round: the rows' 24 radius + 16 = the panel's 40, corners stay concentric
        .padding(16 * u)
        .frame(width: w, height: h)
        .panelGlass(40 * u, u: u, lift: -0.35)
        // from its pills' left edge, but never past the right margin (a phone: the subtitle pill sits far
        // right and the list is wider than the pills)
        .offset(x: more ? max(m, endX - w) : max(m, min(g.w > 0 ? g.x : m, size.width - m - w)), y: size.height - 140 * u - h)
    }
}

/// track language tags (iso 639-1/2, with or without a region: en-US, es-419) as names (qml Theme.langName)
enum Lang {
    /// the tag short, for a button with little room: EN, SR, PT-BR (qml Theme.langCode)
    static func code(_ tag: String?) -> String {
        let parts = (tag ?? "").split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
        guard let first = parts.first?.lowercased(), !first.isEmpty, first != "und" else { return L("On") }
        let two = ["eng": "en", "srp": "sr", "scc": "sr", "hrv": "hr", "scr": "hr", "bos": "bs", "ger": "de", "deu": "de",
                   "fre": "fr", "fra": "fr", "spa": "es", "ita": "it", "rus": "ru", "jpn": "ja", "kor": "ko", "por": "pt",
                   "slv": "sl", "mac": "mk", "mkd": "mk", "pol": "pl", "dut": "nl", "nld": "nl", "tur": "tr", "chi": "zh",
                   "zho": "zh", "bul": "bg", "gre": "el", "ell": "el", "cze": "cs", "ces": "cs", "slo": "sk", "slk": "sk",
                   "hun": "hu", "rum": "ro", "ron": "ro", "swe": "sv", "dan": "da", "nor": "no", "nob": "nb", "nno": "nn",
                   "fin": "fi", "ukr": "uk", "ara": "ar", "heb": "he", "hin": "hi", "tha": "th", "vie": "vi", "ind": "id",
                   "alb": "sq", "sqi": "sq"]
        let code = (two[first] ?? first).uppercased()
        return parts.count > 1 && parts[1].count == 2 ? code + "-" + parts[1].uppercased() : code
    }
    private static let regional = ["es-419": "Spanish (Latin America)", "pt-BR": "Portuguese (Brazil)", "fr-CA": "French (Canada)",
                                   "zh-HANT": "Chinese (Traditional)", "zh-TW": "Chinese (Traditional)", "zh-HK": "Chinese (Hong Kong)"]
    private static let names = [
        "eng": "English", "en": "English", "srp": "Serbian", "sr": "Serbian", "scc": "Serbian", "hrv": "Croatian",
        "hr": "Croatian", "scr": "Croatian", "bos": "Bosnian", "bs": "Bosnian", "ger": "German", "deu": "German",
        "de": "German", "fre": "French", "fra": "French", "fr": "French", "spa": "Spanish", "es": "Spanish",
        "ita": "Italian", "it": "Italian", "rus": "Russian", "ru": "Russian", "jpn": "Japanese", "ja": "Japanese",
        "kor": "Korean", "ko": "Korean", "por": "Portuguese", "pt": "Portuguese", "slv": "Slovenian", "sl": "Slovenian",
        "mac": "Macedonian", "mkd": "Macedonian", "pol": "Polish", "pl": "Polish", "dut": "Dutch", "nld": "Dutch",
        "nl": "Dutch", "tur": "Turkish", "tr": "Turkish", "chi": "Chinese", "zho": "Chinese", "zh": "Chinese",
        "bul": "Bulgarian", "bg": "Bulgarian", "gre": "Greek", "ell": "Greek", "el": "Greek", "cze": "Czech", "ces": "Czech",
        "cs": "Czech", "slo": "Slovak", "slk": "Slovak", "sk": "Slovak", "hun": "Hungarian", "hu": "Hungarian",
        "rum": "Romanian", "ron": "Romanian", "ro": "Romanian", "swe": "Swedish", "sv": "Swedish", "dan": "Danish",
        "da": "Danish", "nor": "Norwegian", "nob": "Norwegian", "no": "Norwegian", "nb": "Norwegian", "fin": "Finnish",
        "fi": "Finnish", "ice": "Icelandic", "isl": "Icelandic", "est": "Estonian", "et": "Estonian", "lav": "Latvian",
        "lv": "Latvian", "lit": "Lithuanian", "lt": "Lithuanian", "ukr": "Ukrainian", "uk": "Ukrainian", "ara": "Arabic",
        "ar": "Arabic", "heb": "Hebrew", "he": "Hebrew", "hin": "Hindi", "hi": "Hindi", "tha": "Thai", "th": "Thai",
        "vie": "Vietnamese", "vi": "Vietnamese", "ind": "Indonesian", "id": "Indonesian", "may": "Malay", "msa": "Malay",
        "ms": "Malay", "fil": "Filipino", "tgl": "Filipino", "cat": "Catalan", "ca": "Catalan", "baq": "Basque",
        "eus": "Basque", "glg": "Galician", "gl": "Galician", "per": "Persian", "fas": "Persian", "fa": "Persian",
        "alb": "Albanian", "sqi": "Albanian", "sq": "Albanian", "tam": "Tamil", "ta": "Tamil", "tel": "Telugu",
        "te": "Telugu", "is": "Icelandic", "mk": "Macedonian", "mon": "Mongolian", "mn": "Mongolian", "kaz": "Kazakh",
        "kk": "Kazakh", "geo": "Georgian", "kat": "Georgian", "ka": "Georgian", "arm": "Armenian", "hye": "Armenian",
        "hy": "Armenian", "ben": "Bengali", "bn": "Bengali", "urd": "Urdu", "ur": "Urdu", "kan": "Kannada", "kn": "Kannada",
        "mal": "Malayalam", "ml": "Malayalam", "mar": "Marathi", "mr": "Marathi", "lat": "Latin", "la": "Latin",
        "wel": "Welsh", "cym": "Welsh", "cy": "Welsh", "gle": "Irish", "ga": "Irish", "swa": "Swahili", "sw": "Swahili",
        "afr": "Afrikaans", "af": "Afrikaans", "zul": "Zulu", "zu": "Zulu", "yue": "Cantonese", "nno": "Norwegian",
    ]

    static func name(_ tag: String?) -> String {
        let parts = (tag ?? "").split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
        guard let first = parts.first, !first.isEmpty else { return L("Unknown") }
        let l = first.lowercased(), region = parts.count > 1 ? parts[1] : ""
        if let r = regional[l + "-" + region.uppercased()] ?? regional[l + "-" + region] { return Lc(r) }
        if let n = names[l] { return Lc(n) }
        return l.uppercased()
    }
}

/// the mouse's volume (mac): a speaker (mute) and a slider in one capsule, the wheel turns it too
private struct VolumeControl: View {
    let osd: Osd
    let u: CGFloat
    @State private var onSpeaker = false
    @State private var onTrack = false
    @State private var dragging = false

    var body: some View {
        let p = osd.player
        let frac = p.muted ? 0 : max(0, min(1, p.volume / 100))
        let speaker = onSpeaker && Theme.mouse
        let live = (onTrack && Theme.mouse) || dragging
        HStack(spacing: -2 * u) {
            Image(systemName: p.muted || p.volume <= 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 26 * u, weight: .semibold))
                .foregroundStyle(speaker ? Theme.focusFg : Theme.fg)
                .frame(width: 68 * u, height: 68 * u)
                .background { Circle().fill(Color.white).opacity(speaker ? 1 : 0) }
                .animation(.easeOut(duration: 0.14), value: speaker)
                .contentShape(.circle)
                .hover { onSpeaker = $0 }
                .onTapGesture { osd.act(.vol); osd.show() }
                .padding(.leading, 4 * u)
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.25)).frame(height: 8 * u)
                    Capsule().fill(Theme.barFill(live)).frame(width: frac * w, height: 8 * u)
                    Circle().fill(Color.white).frame(width: 22 * u, height: 22 * u)
                        .scaleEffect(live ? 1 : 0.5)
                        .animation(.easeOut(duration: 0.14), value: live)
                        .offset(x: frac * w - 11 * u)
                }
                .frame(width: w, height: g.size.height)
                .contentShape(.rect)
                .hover { onTrack = $0 }
                #if !os(tvOS)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in dragging = true; p.setVolume(v.location.x / max(1, w) * 100); osd.show() }
                    .onEnded { _ in dragging = false })
                #endif
            }
            // its right end on the centre of the capsule's round end
            .padding(.trailing, 38 * u)
        }
        .frame(width: 300 * u, height: 76 * u)
        // the same glass as the buttons beside it (qml chip tint 0.12)
        .overlay { GlassRim(shape: Capsule(), u: u, glint: false) }
        .nxGlass(.tinted(.white.opacity(0.12)), in: .capsule)
    }
}
