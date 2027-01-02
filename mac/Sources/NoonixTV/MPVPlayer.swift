#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Libmpv
import Observation
#if os(tvOS)
import AVFoundation
import AVKit
import CoreMedia
#endif

/// moltenvk sets a 1x1 drawable to finish a frame early (flicker), and edr only switches on from
/// the main thread (mpv#13651). handed over async: mpv's vo thread sets it while making the
/// swapchain, and a main thread waiting on mpv (a property read) would never let a sync one in
final class VideoLayer: CAMetalLayer {
    override var drawableSize: CGSize {
        get { super.drawableSize }
        set { if newValue.width > 1 && newValue.height > 1 { super.drawableSize = newValue } }
    }

    #if !os(tvOS)
    override var wantsExtendedDynamicRangeContent: Bool {
        get { super.wantsExtendedDynamicRangeContent }
        set {
            if Thread.isMainThread {
                super.wantsExtendedDynamicRangeContent = newValue
            } else {
                DispatchQueue.main.async { self.setEDR(newValue) }
            }
        }
    }

    private func setEDR(_ on: Bool) { super.wantsExtendedDynamicRangeContent = on }
    #endif
}

/// libmpv in the window (gpu-next on moltenvk), with the core's bookkeeping around it like the
/// qt player: playback.open -> loadfile paused -> playback.loaded -> ticks -> playback.stop
@MainActor @Observable
final class MPVPlayer {
    enum State: Equatable { case idle, opening, playing, ended, failed(String) }

    var state: State = .idle { didSet { keepAwake(); told() } }
    var title = ""
    var subtitle: String?
    /// four times a second like qml's, and only while the controls show it: mpv says it every frame, and a
    /// write lays the whole window out again (keys and the mouse waited behind it). a jump shows at once
    var position: Double = 0
    /// mpv's own, every frame: not observed
    @ObservationIgnored private(set) var exactPosition: Double = 0
    @ObservationIgnored private var shownAt = Date.distantPast
    @ObservationIgnored private var shownPos: Double = 0
    /// something on screen reads the position (the controls are up)
    @ObservationIgnored var positionShown = true { didSet { if positionShown, !oldValue { position = exactPosition } } }
    /// four times a second with the controls down too (the skip pill's check): not observed
    @ObservationIgnored var onTime: (() -> Void)?
    var duration: Double = 0
    var paused = false { didSet { keepAwake(); if paused != oldValue { told() } } }
    var logo: String?
    /// the episode's still or the title's backdrop: the system's now playing picture
    @ObservationIgnored var art: String?
    var cacheAhead: Double = 0
    /// the screen's refresh rate follows the video (qml Player.refreshMatch)
    var refreshMatch = false
    var tracks: [Track] = []
    /// intro / recap / outro, from chapters, introdb or the core's guess
    var segments: [Segment] = []
    /// the next episode with its stream, once the core found it (near the end)
    var next: NextUp?
    /// seconds the subtitles are moved by (later +)
    var subDelay: Double = 0
    /// mpv's own volume (the mouse's slider in the player, qml Player.volume / muted)
    var volume: Double = 100
    var muted = false

    struct Segment: Hashable {
        var kind: String
        var start: Double
        var end: Double
        var guess = false // core's last-minute guess, not a marked outro
    }

    struct NextUp {
        var season: Int
        var episode: Int
        var title: String?
        var still: String?
        var raw: [String: Any]
    }

    struct Track: Identifiable, Hashable {
        var id: Int
        var type: String
        var lang: String?
        var title: String?
        var channels: Int?
        var selected: Bool
        var codec: String?
        var forced = false
        var sdh = false
        var external = false
        var file: String?

        /// the core's shape (playback.loaded tracks, playback.sub)
        var json: [String: Any] {
            var d: [String: Any] = ["id": id, "selected": selected, "forced": forced, "sdh": sdh, "external": external]
            if let lang { d["lang"] = lang }
            if let title { d["title"] = title }
            if let codec { d["codec"] = codec }
            if let channels { d["channels"] = channels }
            if let file { d["file"] = file }
            return d
        }
    }

    @ObservationIgnored let layer = VideoLayer()
    @ObservationIgnored private(set) var mpv: OpaquePointer?
    @ObservationIgnored private(set) var session: Int64 = 0
    /// counts opens and stops: an answer to an older one is dropped
    @ObservationIgnored private var opening = 0
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var addedSubs: Set<String> = []
    @ObservationIgnored private var subSig = ""

    init() {
        layer.framebufferOnly = true
        layer.backgroundColor = CGColor(gray: 0, alpha: 1)
        // the moment between a new window size and mpv's picture for it: the old one, in proportion
        layer.contentsGravity = .resizeAspect
    }

    /// the view's size in pixels. mpvkit's context reads the layer's size only when a video is configured
    /// (no resize event), so with one on screen it's asked to configure again a moment after the last change:
    /// a format filter that changes nothing, on and off in turn (the full screen switch left the picture
    /// small in a corner, a smaller window cut it off)
    @ObservationIgnored private var sizing: Task<Void, Never>?
    func surface(_ size: CGSize) {
        // back at the size it has: a change still waiting is dropped with it
        sizing?.cancel()
        guard size.width > 1, size.height > 1, size != layer.drawableSize else { return }
        guard mpv != nil, session != 0 else { layer.drawableSize = size; return }
        sizing = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            layer.drawableSize = size
            command(["vf", "toggle", "@size:format:stereo-in=sbs2l"])
        }
    }

    private func create() -> Bool {
        if mpv != nil { return true }
        guard let m = mpv_create() else { return false }
        var wid = Int64(Int(bitPattern: Unmanaged.passUnretained(layer).toOpaque()))
        mpv_set_option(m, "wid", MPV_FORMAT_INT64, &wid)
        for (k, v) in [
            ("vo", "gpu-next"), ("gpu-api", "vulkan"), ("gpu-context", "moltenvk"), ("hwdec", "videotoolbox"),
            ("target-colorspace-hint", "yes"), ("ytdl", "no"), ("keep-open", "yes"), ("input-default-bindings", "no"),
            // mpv keeps its packets for reuse after a stop: the cache size is also what stays
            ("cache", "yes"), ("demuxer-max-bytes", Platform.ios ? "128MiB" : "200MiB"), ("demuxer-max-back-bytes", "32MiB"), ("sub-auto", "no"),
            // never the user's own mpv config or scripts (a second scrobbler), nor mpv's built-in lua
            // ones (stats, console, menus): a thread and memory each, none is used
            ("config", "no"), ("load-scripts", "no"), ("osc", "no"), ("input-vo-keyboard", "no"),
            ("load-stats-overlay", "no"), ("load-console", "no"), ("load-osd-console", "no"), ("load-select", "no"),
            ("load-positioning", "no"), ("load-commands", "no"), ("load-context-menu", "no"), ("load-auto-profiles", "no"),
            ("volume", String(Int(volume))), ("mute", muted ? "yes" : "no"),
            ("osd-level", "0"), ("ao", ProcessInfo.processInfo.environment["NOONIX_MUTE"] == "1" ? "null" : Platform.ios ? "audiounit" : "coreaudio"),
        ] {
            mpv_set_option_string(m, k, v)
        }
        #if os(iOS)
        // a phone or ipad screen is smaller than a 4k picture: it's shrunk every frame, and the careful way
        // (in linear light, hermite) plus the hdr peak scan over the whole frame are the gpu's biggest jobs.
        // the cheap way looks the same at this size (mpv's own "fast" profile, these parts of it)
        for (k, v) in [("dscale", "bilinear"), ("correct-downscaling", "no"), ("linear-downscaling", "no"),
                       ("hdr-compute-peak", "no"), ("allow-delayed-peak-detect", "yes")] {
            mpv_set_option_string(m, k, v)
        }
        #endif
        // dev: NOONIX_HWDEC=no starts in software (the retry in loaded() is then seen working)
        if let h = ProcessInfo.processInfo.environment["NOONIX_HWDEC"] { mpv_set_option_string(m, "hwdec", h) }
        // fit or fill is the app's, not the title's
        mpv_set_option_string(m, "panscan", Osd.fillOn ? "1" : "0")
        // NOONIX_MPV_LOG=<file>: mpv's own log (dev)
        if let f = ProcessInfo.processInfo.environment["NOONIX_MPV_LOG"] { mpv_set_option_string(m, "log-file", f) }
        guard mpv_initialize(m) >= 0 else { mpv_terminate_destroy(m); return false }
        mpv_observe_property(m, 1, "time-pos", MPV_FORMAT_DOUBLE)
        mpv_observe_property(m, 2, "duration", MPV_FORMAT_DOUBLE)
        mpv_observe_property(m, 3, "pause", MPV_FORMAT_FLAG)
        mpv_observe_property(m, 4, "eof-reached", MPV_FORMAT_FLAG)
        mpv_observe_property(m, 5, "demuxer-cache-duration", MPV_FORMAT_DOUBLE)
        mpv_observe_property(m, 6, "track-list", MPV_FORMAT_NONE)
        mpv_observe_property(m, 7, "volume", MPV_FORMAT_DOUBLE)
        mpv_observe_property(m, 8, "mute", MPV_FORMAT_FLAG)
        mpv_observe_property(m, 10, "paused-for-cache", MPV_FORMAT_FLAG)
        mpv_observe_property(m, 11, "seeking", MPV_FORMAT_FLAG)
        mpv_set_wakeup_callback(m, { ctx in
            guard let ctx else { return }
            // any mpv thread: the events are read on the main thread
            let me = Unmanaged<MPVPlayer>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { MainActor.assumeIsolated { me.drain() } }
        }, Unmanaged.passUnretained(self).toOpaque())
        mpv = m
        Core.shared.on("playback.skip", key: "player") { [weak self] d in self?.pushed(d) }
        Core.shared.on("playback.next", key: "player") { [weak self] d in self?.pushed(d) }
        Core.shared.on("playback.subs", key: "player") { [weak self] d in self?.subsPushed(d) }
        return true
    }

    /// asks the core for the session (start point, languages) and loads the file paused
    /// the screen stays on while a video plays, not while it's paused
    @ObservationIgnored private var awake: NSObjectProtocol?
    private func keepAwake() {
        let on = state == .playing && !paused
        #if os(macOS)
        if on, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "Playing a video")
        } else if !on, let a = awake {
            ProcessInfo.processInfo.endActivity(a)
            awake = nil
        }
        #else
        UIApplication.shared.isIdleTimerDisabled = on
        #endif
    }

    /// a youtube trailer, no bookkeeping: its end goes back (or on to the first episode)
    var trailer = false

    #if os(macOS)
    /// yt-dlp: the user's own (homebrew), never shipped with the app
    /// looked up each time: installed meanwhile works without a restart
    static var ytdlp: String? { find("yt-dlp") }
    private nonisolated static func find(_ name: String) -> String? {
        let env = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return (env + ["/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin"])
            .map { $0 + "/" + name }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// the trailer's picture and sound addresses with the headers yt-dlp used (they only work with
    /// them); nil = nothing playable
    private nonisolated static func trailerURLs(_ exe: String, url: String, height: Int) async -> (urls: [String], headers: [String])? {
        var args = ["--no-warnings", "--no-playlist", "-f", "bv*[height<=\(height)]+ba/b[height<=\(height)]/b", "-J"]
        // youtube needs a js runtime: yt-dlp only looks for deno itself
        if find("deno") == nil, let node = find("node") { args += ["--js-runtimes", "node:" + node] }
        args += ["--", url]
        return await withCheckedContinuation { c in
            DispatchQueue.global().async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exe)
                p.arguments = args
                // an app from finder has a bare PATH: homebrew's python and deno
                var env = ProcessInfo.processInfo.environment
                env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
                p.environment = env
                let out = Pipe()
                p.standardOutput = out
                p.standardError = FileHandle.nullDevice
                do { try p.run() } catch { c.resume(returning: nil); return }
                // a stuck one (no network): given up after half a minute
                let stuck = DispatchWorkItem { p.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: stuck)
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                stuck.cancel()
                guard p.terminationStatus == 0, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    c.resume(returning: nil); return
                }
                // picture and sound apart, or one file
                var picked = o["requested_formats"] as? [[String: Any]] ?? []
                if picked.isEmpty, o["url"] != nil { picked = [o] }
                let urls = picked.compactMap { $0["url"] as? String }.filter { $0.hasPrefix("http") }
                let h = picked.first?["http_headers"] as? [String: String] ?? [:]
                let headers = h.map { "\($0.key): \($0.value)".replacingOccurrences(of: ",", with: "\\,") }
                c.resume(returning: (1...2).contains(urls.count) ? (urls, headers) : nil)
            }
        }
    }

    /// false: yt-dlp found nothing (the caller plays it its other way). a stop meanwhile ends it quietly
    func playTrailer(url: String, title: String, height: Int) async -> Bool {
        guard let exe = Self.ytdlp else { return false }
        release?.cancel()
        guard create() else { return false }
        stopTicks()
        if session != 0 { stop() }
        trailer = true
        state = .opening
        self.title = title
        subtitle = nil
        logo = nil
        art = nil
        tracks = []
        segments = []
        next = nil
        addedSubs = []
        subSig = ""
        subDelay = 0
        position = 0
        exactPosition = 0
        duration = 0
        guard let found = await Self.trailerURLs(exe, url: url, height: height) else { return state != .opening }
        let urls = found.urls
        guard state == .opening, trailer else { return true }
        // mpv's edl: the picture and the sound as one file (what its own ytdl hook does)
        let esc = { (u: String) in "%\(u.utf8.count)%" + u }
        let file = urls.count == 1 ? urls[0]
            : "edl://!no_clip;!no_chapters;" + esc(urls[0]) + ";!new_stream;!no_clip;!no_chapters;" + esc(urls[1])
        // never the last source's headers (a debrid's) to youtube
        set("http-header-fields", found.headers.joined(separator: ","))
        set("aid", "auto")
        set("vid", "auto")
        set("sid", "no")
        set("force-media-title", title)
        set("pause", "yes")
        command(["loadfile", file, "replace"])
        return true
    }
    #endif

    func play(_ target: PlayTarget, stream: [String: Any], picked: Bool = false) async {
        release?.cancel()
        guard create() else { state = .failed(L("The player could not start.")); return }
        stopTicks()
        trailer = false
        opening += 1
        let mine = opening
        state = .opening
        title = target.title
        subtitle = target.season.map { "S\($0) · E\(target.episode ?? 0)" + (target.episodeTitle.map { "  " + $0 } ?? "") }
        logo = nil
        art = nil
        tracks = []
        segments = []
        next = nil
        addedSubs = []
        subSig = ""
        subDelay = 0
        position = 0
        exactPosition = 0
        duration = 0
        var args: [String: Any] = ["kind": target.kind, "tmdb": target.tmdb, "stream": stream, "picked": picked]
        if let s = target.season, let e = target.episode { args["season"] = s; args["episode"] = e }
        if let start = target.start { args["start"] = start }
        do {
            let data = try await Core.shared.raw("playback.open", args)
            guard let r = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let url = r["url"] as? String else { throw CoreError(message: "no address") }
            // cancelled (or another one started) while it opened: it mustn't start playing now
            guard mine == opening else {
                if let id = r["session"] as? NSNumber {
                    _ = try? await Core.shared.raw("playback.stop", ["session": id, "reason": "user"])
                }
                return
            }
            session = (r["session"] as? NSNumber)?.int64Value ?? 0
            if let item = r["item"] as? [String: Any] {
                if let t = item["title"] as? String { title = t }
                if let sub = item["subtitle"] as? String { subtitle = sub }
                logo = item["logo"] as? String
                art = (item["still"] as? String) ?? (item["backdrop"] as? String)
            }
            let headers = (r["headers"] as? [String] ?? []).map { $0.replacingOccurrences(of: ",", with: "\\,") }
            set("http-header-fields", headers.joined(separator: ","))
            set("alang", r["alang"] as? String ?? "")
            set("slang", r["slang"] as? String ?? "")
            // a picked track number outlives a file in mpv: the languages choose again, and subtitles
            // turned off on this show's earlier episodes stay off
            set("aid", "auto")
            // the picture, also after a video that ended while the app was away (background())
            set("vid", "auto")
            set("sid", r["subsOff"] as? Bool == true ? "no" : "auto")
            set("force-media-title", title)
            set("pause", "yes")
            let start = (r["start"] as? NSNumber)?.doubleValue ?? 0
            firstReady = false
            // a torrent's address (torrent.rs) answers once its data comes: the app decides how long to wait, not mpv
            // a network share's (shares.rs) waits for a server that's away for a moment
            func local(_ hex: Int) -> Bool { url.range(of: #"^http://127\.0\.0\.1:\d+/[0-9a-f]{"# + "\(hex)}/", options: .regularExpression) != nil }
            set("network-timeout", local(40) ? "240" : local(20) ? "120" : "60")
            command(["loadfile", url, "replace", "-1", start > 0 ? "start=\(Int(start))" : ""].filter { !$0.isEmpty })
        } catch {
            if mine == opening { state = .failed(error.localizedDescription) }
        }
    }

    func setSubDelay(_ s: Double) {
        subDelay = s
        set("sub-delay", String(s))
    }

    /// the subtitles on screen off and on again (by ear shows the line to listen for in its own box)
    func setSubVisible(_ on: Bool) { set("sub-visibility", on ? "yes" : "no") }

    // the button flips at once, mpv's own report follows
    func togglePause() { paused.toggle(); set("pause", paused ? "yes" : "no") }
    func setVolume(_ v: Double) {
        let v = min(100, max(0, v.rounded()))
        set("volume", String(Int(v)))
        // dragging up from nothing: sound again
        if muted && v > 0 { setMuted(false) }
    }
    func setMuted(_ on: Bool) { set("mute", on ? "yes" : "no") }
    /// the app went to the background (ios): the video waits
    #if os(iOS)
    /// leaving the app (home, the screen off, another app): the sound plays on and the system's
    /// controls take over; the picture goes to the small window (PiP) or stops (ios doesn't let the gpu
    /// draw in the background), and comes back with the app
    @ObservationIgnored private var hiddenVid: String?
    func background() {
        guard PiP.shared.leaving() else { hidePicture(); return }
        // no window after all (the screen went off): the sound alone
        Task {
            try? await Task.sleep(for: .milliseconds(1500))
            if !PiP.shared.active, UIApplication.shared.applicationState != .active { hidePicture() }
        }
    }
    func hidePicture() {
        guard let mpv, hiddenVid == nil, state == .playing || state == .opening else { return }
        let v = mpv_get_property_string(mpv, "vid")
        hiddenVid = v.map { String(cString: $0) } ?? "auto"
        mpv_free(v)
        set("vid", "no")
    }
    /// the picture's shape at a small window's size
    func videoShape() -> (width: Int, height: Int)? {
        guard let mpv else { return nil }
        var w: Int64 = 0, h: Int64 = 0
        guard mpv_get_property(mpv, "dwidth", MPV_FORMAT_INT64, &w) >= 0, mpv_get_property(mpv, "dheight", MPV_FORMAT_INT64, &h) >= 0, w > 0, h > 0 else { return nil }
        return w >= h ? (960, max(2, Int(960 * h / w) / 2 * 2)) : (max(2, Int(960 * w / h) / 2 * 2), 960)
    }
    /// software for the small window (frames copied back from the decoder, a quick shrink), or the gpu again
    func draw(soft: Bool) {
        if soft {
            set("sws-scaler", "bilinear"); set("sws-fast", "yes"); set("zimg-fast", "yes")
            set("sub-pos", "100")
            set("hwdec", "videotoolbox-copy")
            set("vo", "libmpv")
        } else {
            set("hwdec", ProcessInfo.processInfo.environment["NOONIX_HWDEC"] ?? "videotoolbox")
            set("vo", "gpu-next")
            setSubtitleLift(lifted)
        }
    }
    func foreground() {
        PiP.shared.returned()
        showPicture()
    }
    func showPicture() {
        guard let v = hiddenVid else { return }
        hiddenVid = nil
        if mpv != nil, state == .playing || state == .opening { set("vid", v == "no" ? "auto" : v) }
    }
    /// the system's now playing follows what plays
    private func told() {
        NowPlaying.shared.sync(self)
        PiP.shared.sync()
        Cast.shared.playing(state == .playing || state == .opening)
    }
    #else
    func background() { if mpv != nil, !paused { set("pause", "yes") } }
    func foreground() {}
    private func told() {}
    #endif
    /// the player's hz button: on / off now and from now on
    func setRefreshMatch(_ on: Bool) {
        refreshMatch = on
        guard session != 0 else { return }
        let mine = session
        Task {
            guard let data = try? await Core.shared.raw("playback.refresh", ["on": on]), mine == session,
                  let r = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            if let d = r["sync"] as? String { set("video-sync", d) }
        }
    }
    func setPaused(_ on: Bool) { paused = on; set("pause", on ? "yes" : "no") }
    /// subtitles above the osd while it's up (qml Osd chromeShown)
    /// 0 the whole picture (fit), 1 the screen filled (cropped); in between while it eases or a pinch runs
    func setFill(_ t: Double) { set("panscan", String(format: "%.3f", max(0, min(1, t)))) }
    func setSubtitleLift(_ on: Bool) { lifted = on; set("sub-pos", on ? String(Int(liftAt.rounded())) : "100") }
    @ObservationIgnored private var lifted = false
    /// where lifted subtitles end, in percent of the height: just above the seek bar (a phone's controls
    /// are bigger for its size than a tv's, 77 put the line through the bar)
    @ObservationIgnored var liftAt: Double = 77 {
        didSet { if lifted, Int(oldValue.rounded()) != Int(liftAt.rounded()) { setSubtitleLift(true) } }
    }
    /// subtitle size in percent (80 / 100 / 125 / 150), kept for this title (a show: all its episodes)
    var subSize = 100
    func setSubSize(_ percent: Int) {
        guard percent != subSize else { return }
        subSize = percent
        set("sub-scale", String(Double(percent) / 100))
        Task { _ = try? await Core.shared.raw("playback.subSize", ["size": percent]) }
    }
    /// a quick look while scrubbing: the nearest keyframe
    func seekPreview(_ s: Double) { command(["seek", String(s), "absolute+keyframes"]) }
    func seek(by s: Double) { command(["seek", String(s), "relative"]) }
    func seek(to s: Double) { command(["seek", String(s), "absolute"]) }

    /// leaves the video: saves the point (and scrobbles) like the tv app
    func stop(reason: String = "user") {
        stopTicks()
        opening += 1
        #if os(iOS)
        hiddenVid = nil
        #endif
        #if os(tvOS)
        TVDisplay.reset()
        #endif
        command(["stop"])
        releaseLater()
        if session != 0 {
            closeSession(reason)
        }
        state = .idle
    }

    private func closeSession(_ reason: String) {
        // with its id: it can land after the next one opened
        let args: [String: Any] = ["session": session, "position": exactPosition, "duration": duration, "reason": reason,
                                   "subDelayMs": Int((subDelay * 1000).rounded())]
        session = 0
        // detached: on quit the main thread waits and a main-actor task would never run
        Task.detached { _ = try? await Core.shared.raw("playback.stop", args) }
    }

    /// mpv goes a minute after the last video: its packet pool, the decoder's frames and the gpu's
    /// textures stay with it otherwise (some 700 mb after a 4k film). the next play makes a new one
    @ObservationIgnored private var release: Task<Void, Never>?
    private func releaseLater() {
        release?.cancel()
        release = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            guard let self, !Task.isCancelled, self.state == .idle, let m = self.mpv else { return }
            #if os(iOS)
            PiP.shared.drop()
            #endif
            self.mpv = nil
            mpv_set_wakeup_callback(m, nil, nil)
            // waits for mpv's own threads: not on the main one. then the allocator hands back what
            // mpv freed (it keeps freed pages otherwise, like glibc on linux: player.cpp's malloc_trim)
            Thread.detachNewThread {
                mpv_terminate_destroy(m)
                malloc_zone_pressure_relief(nil, 0)
            }
        }
    }

    // ---- mpv side

    #if os(tvOS)
    /// the decoded picture's size and colours, once the first frame is out (up to a second)
    private func videoParams() async -> TVDisplay.Video? {
        for _ in 0..<20 {
            guard let mpv else { return nil }
            var w: Int64 = 0, h: Int64 = 0
            mpv_get_property(mpv, "video-params/w", MPV_FORMAT_INT64, &w)
            mpv_get_property(mpv, "video-params/h", MPV_FORMAT_INT64, &h)
            if w > 0 && h > 0 {
                let str = { (n: String) -> String in
                    guard let c = mpv_get_property_string(mpv, n) else { return "" }
                    defer { mpv_free(c) }
                    return String(cString: c)
                }
                return TVDisplay.Video(width: Int32(w), height: Int32(h), gamma: str("video-params/gamma"),
                                       primaries: str("video-params/primaries"), codec: str("video-format"))
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }
    #endif

    private func set(_ name: String, _ value: String) {
        guard let mpv else { return }
        // async like the commands: a busy core (a seek, a slow stream) never holds up the ui
        value.withCString { v in
            var p: UnsafePointer<CChar>? = v
            _ = mpv_set_property_async(mpv, 0, name, MPV_FORMAT_STRING, &p)
        }
    }

    private func command(_ args: [String]) {
        guard let mpv else { return }
        var c = args.map { strdup($0) }
        c.append(nil)
        defer { c.forEach { free($0) } }
        c.withUnsafeMutableBufferPointer { buf in
            buf.baseAddress!.withMemoryRebound(to: UnsafePointer<CChar>?.self, capacity: buf.count) { p in
                _ = mpv_command_async(mpv, 0, p)
            }
        }
    }

    private func drain() {
        while let mpv, let e = mpv_wait_event(mpv, 0)?.pointee, e.event_id != MPV_EVENT_NONE {
            switch e.event_id {
            case MPV_EVENT_PROPERTY_CHANGE:
                guard let p = e.data?.assumingMemoryBound(to: mpv_event_property.self).pointee else { break }
                if String(cString: p.name) == "track-list" {
                    if state == .playing { readTracks(); subChanged() }
                    break
                }
                guard let data = p.data else { break }
                switch (String(cString: p.name), p.format) {
                case ("time-pos", MPV_FORMAT_DOUBLE):
                    let t = data.assumingMemoryBound(to: Double.self).pointee
                    exactPosition = t
                    if abs(t - shownPos) > 1 || Date().timeIntervalSince(shownAt) >= 0.25 {
                        // a jump: the system's clock is told the new place
                        if abs(t - shownPos) > 1.5 { told() }
                        shownAt = Date(); shownPos = t
                        if positionShown { position = t }
                        onTime?()
                    }
                case ("duration", MPV_FORMAT_DOUBLE): duration = data.assumingMemoryBound(to: Double.self).pointee; told()
                case ("pause", MPV_FORMAT_FLAG): paused = data.assumingMemoryBound(to: Int32.self).pointee != 0
                case ("demuxer-cache-duration", MPV_FORMAT_DOUBLE):
                    let c = data.assumingMemoryBound(to: Double.self).pointee
                    if abs(c - cacheAhead) >= 1 { cacheAhead = c }
                case ("volume", MPV_FORMAT_DOUBLE): volume = data.assumingMemoryBound(to: Double.self).pointee
                case ("mute", MPV_FORMAT_FLAG): muted = data.assumingMemoryBound(to: Int32.self).pointee != 0
                case ("paused-for-cache", MPV_FORMAT_FLAG):
                    dry = data.assumingMemoryBound(to: Int32.self).pointee != 0
                    cacheWait(dry)
                    bufferCheck()
                case ("seeking", MPV_FORMAT_FLAG):
                    seeking = data.assumingMemoryBound(to: Int32.self).pointee != 0
                    bufferCheck()
                case ("eof-reached", MPV_FORMAT_FLAG):
                    if data.assumingMemoryBound(to: Int32.self).pointee != 0, state == .playing {
                        position = exactPosition
                        state = .ended
                        stop(reason: "eof")
                        state = .ended
                    }
                default: break
                }
            case MPV_EVENT_PLAYBACK_RESTART:
                firstReady = true
                restartAt = Date()
            case MPV_EVENT_FILE_LOADED:
                readTracks()
                loaded()
            case MPV_EVENT_END_FILE:
                if let end = e.data?.assumingMemoryBound(to: mpv_event_end_file.self).pointee, end.reason == MPV_END_FILE_REASON_ERROR {
                    let why = String(cString: mpv_error_string(end.error))
                    stopTicks()
                    if session != 0 { closeSession("error") }
                    state = .failed(why)
                }
            default:
                break
            }
        }
    }

    /// the first picture of this file was drawn (mpv's playback restart, still paused)
    @ObservationIgnored private var firstReady = false
    private func cached() -> Double {
        var d = 0.0
        if let mpv { mpv_get_property(mpv, "demuxer-cache-duration", MPV_FORMAT_DOUBLE, &d) }
        return d
    }
    private func cacheIdle() -> Bool {
        var f: Int32 = 0
        if let mpv { mpv_get_property(mpv, "demuxer-cache-idle", MPV_FORMAT_FLAG, &f) }
        return f != 0
    }

    /// the file is open (paused): the core picks subtitles and starts scrobbling, then it plays
    private func loaded() {
        guard let mpv else { return }
        var fps = 0.0
        mpv_get_property(mpv, "container-fps", MPV_FORMAT_DOUBLE, &fps)
        // asked, not observed: the duration change can come after this event (the core's error clip check needs it)
        var length = 0.0
        if mpv_get_property(mpv, "duration", MPV_FORMAT_DOUBLE, &length) >= 0, length > 0 { duration = length }
        // a trailer: nothing for the core, it just plays
        if trailer {
            set("pause", "no")
            state = .playing
            readTracks()
            return
        }
        // the screen under the window, matched only when it's ours (full screen)
        #if os(macOS)
        let window = NSApp.keyWindow ?? NSApp.windows.first
        let output = (window?.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? ""
        let full = window?.styleMask.contains(.fullScreen) ?? false
        #else
        // a phone or tablet doesn't switch its refresh rate for us
        let output = "", full = false
        #endif
        let args: [String: Any] = ["duration": duration, "fps": fps, "output": output, "refresh": full,
                                   "chapters": chapters(), "tracks": tracks.filter { $0.type == "sub" && !$0.external }.map(\.json),
                                   "dvProfile": 0]
        let mine = session
        #if os(tvOS)
        let rate = fps
        #endif
        Task {
            let data = try? await Core.shared.raw("playback.loaded", args)
            guard mine == session else { return }
            if let r = data.flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) {
                segments = Self.segments(r["segments"])
                #if os(iOS)
                // promotion screens change their rate as they like: resampling to it stutters. by the sound
                set("video-sync", "audio")
                #else
                if let d = r["sync"] as? String { set("video-sync", d) }
                #endif
                refreshMatch = r["refresh"] as? Bool ?? false
                // subtitle size: this title's own, else the default from settings
                subSize = (r["subSize"] as? NSNumber)?.intValue ?? 100
                set("sub-scale", String(Double(subSize) / 100))
                // the core's pick among the file's subtitles: a track, or -1 = off
                let pick = (r["subPick"] as? NSNumber)?.intValue ?? 0
                if pick > 0 { set("sid", String(pick)) } else if pick == -1 { set("sid", "no") }
            }
            #if os(tvOS)
            // the tv to the video's frame rate and hdr first, then it plays
            await TVDisplay.match(fps: rate, video: videoParams())
            guard mine == session else { return }
            #endif
            // the loading screen stays until the first picture is there with a bit behind it, so it never
            // opens on black or stops right away. a picture that never comes is the start timer's (AppModel)
            var waited = 0
            while !firstReady || (waited < 50 && cached() < 2 && !cacheIdle()) {
                try? await Task.sleep(for: .milliseconds(100))
                guard mine == session, state == .opening else { return }
                if firstReady { waited += 1 }
            }
            set("pause", "no")
            state = .playing
            hardwareAgain(mine)
            tick("start")
            readTracks()
            subChanged()
            ticker = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick("tick") }
            }
        }
    }

    /// videotoolbox wasn't there when the decoder opened (seen once: a 4k hevc film on every core
    /// instead, with nothing in the log): asked once more a few seconds in
    private func hardwareAgain(_ mine: Int64) {
        Task {
            try? await Task.sleep(for: .seconds(4))
            guard mine == session, state == .playing, let mpv else { return }
            let text = { (n: String) -> String in
                guard let c = mpv_get_property_string(mpv, n) else { return "" }
                defer { mpv_free(c) }
                return String(cString: c)
            }
            guard text("hwdec-current") == "no", ["hevc", "h264"].contains(text("video-format")) else { return }
            // the same value again changes nothing: off, then on
            set("hwdec", "no")
            set("hwdec", "videotoolbox")
        }
    }

    /// the core's pushes for this session: segments, the next episode
    private func pushed(_ data: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (o["session"] as? NSNumber)?.int64Value == session, session != 0 else { return }
        if o["segments"] != nil { segments = Self.segments(o["segments"]) }
        if let n = o["next"] as? [String: Any], n["stream"] != nil,
           let se = (n["season"] as? NSNumber)?.intValue, let ep = (n["episode"] as? NSNumber)?.intValue {
            next = NextUp(season: se, episode: ep, title: n["title"] as? String, still: n["still"] as? String, raw: n)
        }
    }

    /// subtitles the core found (opensubtitles, the folder): added, the best one on only when the
    /// file had nothing for the preferences or the core says so
    private func subsPushed(_ data: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (o["session"] as? NSNumber)?.int64Value == session, session != 0 else { return }
        let take = o["take"] as? Bool ?? false
        // a later, better find: on only when the core says take (a viewer's off stays off)
        let quiet = o["quiet"] as? Bool ?? false
        let on = tracks.contains { $0.type == "sub" && $0.selected }
        var first = true
        for sub in o["subs"] as? [[String: Any]] ?? [] {
            guard let path = sub["path"] as? String, !addedSubs.contains(path) else { continue }
            addedSubs.insert(path)
            command(["sub-add", path, (take || (!on && !quiet)) && first ? "select" : "auto", sub["title"] as? String ?? "", sub["lang"] as? String ?? ""])
            first = false
        }
    }

    /// the subtitle on screen changed: the core remembers it and answers with its timing
    private func subChanged() {
        guard session != 0, state == .playing else { return }
        let on = tracks.first { $0.type == "sub" && $0.selected }
        let sig = on.map { "\($0.id)|\($0.file ?? "")" } ?? "off"
        guard sig != subSig else { return }
        subSig = sig
        let mine = session
        let args: [String: Any] = ["track": on?.json ?? NSNull()]
        Task {
            guard let data = try? await Core.shared.raw("playback.sub", args), mine == session, sig == subSig,
                  let r = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            setSubDelay(((r["delayMs"] as? NSNumber)?.doubleValue ?? 0) / 1000)
        }
    }

    private static func segments(_ v: Any?) -> [Segment] {
        (v as? [[String: Any]] ?? []).compactMap { d in
            guard let k = d["kind"] as? String, let a = (d["start"] as? NSNumber)?.doubleValue,
                  let b = (d["end"] as? NSNumber)?.doubleValue else { return nil }
            return Segment(kind: k, start: a, end: b, guess: d["source"] as? String == "guess")
        }
    }

    /// the file's chapters (title + time): intros and credits are often marked there
    private func chapters() -> [[String: Any]] {
        guard let mpv else { return [] }
        var count: Int64 = 0
        mpv_get_property(mpv, "chapter-list/count", MPV_FORMAT_INT64, &count)
        return (0..<Int(max(0, count))).map { i in
            var t = 0.0
            mpv_get_property(mpv, "chapter-list/\(i)/time", MPV_FORMAT_DOUBLE, &t)
            var title = ""
            if let c = mpv_get_property_string(mpv, "chapter-list/\(i)/title") { title = String(cString: c); mpv_free(c) }
            return ["title": title, "time": t]
        }
    }

    /// the file's audio and subtitle tracks
    func readTracks() {
        guard let mpv else { return }
        func str(_ n: String) -> String? {
            guard let c = mpv_get_property_string(mpv, n) else { return nil }
            defer { mpv_free(c) }
            return String(cString: c)
        }
        var count: Int64 = 0
        mpv_get_property(mpv, "track-list/count", MPV_FORMAT_INT64, &count)
        tracks = (0..<Int(max(0, count))).compactMap { i in
            let p = "track-list/\(i)/"
            guard let type = str(p + "type"), type != "video", let id = str(p + "id").flatMap(Int.init) else { return nil }
            return Track(id: id, type: type, lang: str(p + "lang"), title: str(p + "title"),
                         channels: str(p + "demux-channel-count").flatMap(Int.init), selected: str(p + "selected") == "yes",
                         codec: str(p + "codec"), forced: str(p + "forced") == "yes", sdh: str(p + "hearing-impaired") == "yes",
                         external: str(p + "external") == "yes", file: str(p + "external-filename"))
        }
    }

    /// a track by id, or 0 = off (subtitles)
    func select(_ type: String, _ id: Int) {
        set(type == "sub" ? "sid" : "aid", id == 0 ? "no" : String(id))
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            readTracks()
        }
    }

    private func tick(_ reason: String, stall: Double? = nil) {
        guard session != 0 else { return }
        var args: [String: Any] = ["position": exactPosition, "duration": duration, "paused": paused, "reason": reason]
        // how smooth it is (the core suggests a lower quality when it isn't)
        if let mpv {
            var a: Int64 = 0, b: Int64 = 0, f: Int64 = 0
            mpv_get_property(mpv, "frame-drop-count", MPV_FORMAT_INT64, &a)
            mpv_get_property(mpv, "decoder-frame-drop-count", MPV_FORMAT_INT64, &b)
            mpv_get_property(mpv, "estimated-frame-number", MPV_FORMAT_INT64, &f)
            args["dropped"] = a + b
            args["frames"] = f
        }
        if let stall { args["stall"] = stall }
        Task { _ = try? await Core.shared.raw("playback.tick", args) }
    }

    /// waiting for data while playing (qml m_stall), and when the picture last (re)started: a wait right after a seek is the seek's
    @ObservationIgnored private var stallAt: Date?
    @ObservationIgnored private var restartAt = Date.distantFuture

    /// no picture until more data is here. a short wait (a jump into what's loaded) doesn't say so
    private(set) var buffering = false
    @ObservationIgnored private var dry = false
    @ObservationIgnored private var seeking = false
    @ObservationIgnored private var bufferSoon: Task<Void, Never>?
    private func bufferCheck() {
        bufferSoon?.cancel()
        guard dry || seeking else { if buffering { buffering = false }; return }
        guard !buffering else { return }
        bufferSoon = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { self?.buffering = true }
        }
    }

    private func cacheWait(_ on: Bool) {
        if on, state == .playing, !paused, Date().timeIntervalSince(restartAt) > 4 {
            stallAt = Date()
        } else if !on, let at = stallAt {
            stallAt = nil
            let w = Date().timeIntervalSince(at)
            if w >= 0.5 { tick("stall", stall: w) }
        }
    }

    private func stopTicks() {
        ticker?.invalidate()
        ticker = nil
    }
}

/// the speed check: decodes the clip the way playback does (videotoolbox, copied back) on a second,
/// silent mpv and counts frames. `progress(fps, done)` on the main thread, fps 0 = failed
enum DecodeBench {
    static func run(_ path: String, progress: @escaping @MainActor (Double, Bool) -> Void) {
        Thread.detachNewThread {
            let report = { (fps: Double, done: Bool) in Task { @MainActor in progress(fps, done) } }
            guard let m = mpv_create() else { report(0, true); return }
            for (k, v) in [("config", "no"), ("terminal", "no"), ("load-scripts", "no"), ("ytdl", "no"), ("vo", "null"),
                           ("ao", "null"), ("audio", "no"), ("untimed", "yes"), ("loop-file", "inf"), ("hwdec", "videotoolbox-copy")] {
                mpv_set_option_string(m, k, v)
            }
            func get(_ p: String) -> Double {
                var v = -1.0
                return mpv_get_property(m, p, MPV_FORMAT_DOUBLE, &v) >= 0 ? v : -1
            }
            var fps = 0.0
            var load: [UnsafePointer<CChar>?] = [UnsafePointer(strdup("loadfile")), UnsafePointer(strdup(path)), nil]
            defer { load.compactMap { $0 }.forEach { free(UnsafeMutablePointer(mutating: $0)) } }
            if mpv_initialize(m) >= 0, mpv_command(m, &load) >= 0 {
                // the first frame (the decoder takes a moment to open), then a short warm-up
                var t0 = Date()
                while get("time-pos") < 0.2, Date().timeIntervalSince(t0) < 10 { usleep(20_000) }
                let rate = get("container-fps") > 0 ? get("container-fps") : 24
                let length = get("duration") > 0 ? get("duration") : 1
                var last = get("time-pos"), played = 0.0
                if last >= 0 {
                    t0 = Date()
                    var shown = t0
                    while Date().timeIntervalSince(t0) < 2.5 {
                        usleep(50_000)
                        let t = get("time-pos")
                        if t < 0 { continue }
                        played += t >= last ? t - last : length - last + t   // looped
                        last = t
                        fps = played * rate / Date().timeIntervalSince(t0)
                        if Date().timeIntervalSince(shown) > 0.2 { shown = Date(); report(fps, false) }
                    }
                }
            }
            mpv_terminate_destroy(m)
            report(fps, true)
        }
    }
}

#if os(tvOS)
/// apple tv: the tv's mode follows the video (frame rate, hdr10 / hlg). tvos only switches when
/// match content is on in its settings (video and audio), like for every other app
@MainActor
enum TVDisplay {
    struct Video {
        var width: Int32
        var height: Int32
        var gamma: String
        var primaries: String
        var codec: String
    }

    /// nil where the system has none (the simulator)
    private static var manager: AVDisplayManager? {
        guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first,
              w.responds(to: NSSelectorFromString("avDisplayManager")) else { return nil }
        return w.avDisplayManager
    }

    /// the tv can show hdr (whether it's in an hdr mode right now or not)
    static var hdr: Bool { AVPlayer.eligibleForHDRPlayback }

    static func match(fps: Double, video: Video?) async {
        guard let manager, manager.isDisplayCriteriaMatchingEnabled, let video else { return }
        var ext: [CFString: Any] = [:]
        switch video.gamma {
        case "pq":
            ext[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ
        case "hlg":
            ext[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG
        default:
            ext[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_ITU_R_709_2
        }
        let wide = video.primaries == "bt.2020"
        ext[kCMFormatDescriptionExtension_ColorPrimaries] = wide ? kCMFormatDescriptionColorPrimaries_ITU_R_2020 : kCMFormatDescriptionColorPrimaries_ITU_R_709_2
        ext[kCMFormatDescriptionExtension_YCbCrMatrix] = wide ? kCMFormatDescriptionYCbCrMatrix_ITU_R_2020 : kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2
        let codec = video.codec.contains("hevc") ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264
        var desc: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreate(allocator: nil, codecType: codec, width: video.width, height: video.height,
                                             extensions: ext as CFDictionary, formatDescriptionOut: &desc) == noErr,
              let desc else { return }
        manager.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: Float(fps > 0 ? fps : 0), formatDescription: desc)
        // the tv goes dark while it switches: the video waits for it (never longer than 8 s)
        try? await Task.sleep(for: .milliseconds(250))
        let start = Date()
        while manager.isDisplayModeSwitchInProgress, Date().timeIntervalSince(start) < 8 {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// back to the mode the tv had for the menus
    static func reset() { manager?.preferredDisplayCriteria = nil }
}
#endif
