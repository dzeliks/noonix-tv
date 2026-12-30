#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

struct AddonState: Decodable, Hashable {
    var id: Int
    var name: String
    var state: String
    var count: Int
    var formatting: String?
}

/// every source for one title, ranked, filling in while the addons answer (qml Sources)
@MainActor @Observable
final class SourcesModel {
    enum Zone { case back, chips, torrents, advanced, copy, list }

    let target: PlayTarget
    var streams: [Source] = []
    var raw: [String: [String: Any]] = [:]
    var addons: [AddonState] = []
    var total = 0
    var hidden = 0
    /// torrents left out: not allowed (yet)
    var torrents = 0
    var torrentsAllowed: Bool?
    var done = false
    var only = ""
    var chip = 0
    var zone: Zone = .list
    var index = 0
    /// aiostreams' custom formatter for a manifest noonix tv can't read
    var showTemplate = false
    var template: (name: String, description: String)?
    var copied = false

    var shown: [Source] { only.isEmpty ? streams : streams.filter { $0.addon == only } }
    /// several addons: an All tab first, and it's the one on
    var tabs: [AddonState] {
        addons.count > 1 ? [AddonState(id: -1, name: "", state: "ok", count: streams.count)] + addons : addons
    }
    /// what the list holds, not what the addon sent: the same number you can scroll through
    func count(_ tab: AddonState) -> Int { tab.id == -1 ? streams.count : streams.filter { $0.addon == tab.name }.count }
    /// found but not in the list: past the best ones, or left out by the rules
    var filteredOut: Int { max(0, total - streams.count) + max(0, hidden - torrents) }
    /// the tab under the mouse: with the mouse in use only that one lights up
    var hoverChip: Int?
    var unsupported: [AddonState] { addons.filter { $0.formatting == "unsupported" } }
    /// a source of the user's answered with torrents and they were never asked: ask once
    var askTorrents: Bool { torrents > 0 && torrentsAllowed == nil }
    @ObservationIgnored private var req = ""

    /// known: the answer the finder already has, shown as is (no second load)
    init(target: PlayTarget, known: Data? = nil) {
        self.target = target
        Core.shared.on("streams", key: "sources") { [weak self] data in self?.apply(data) }
        guard let known else { start(); return }
        let turn = came + 1
        came = turn
        opening = Task {
            guard let a = await Task.detached(priority: .userInitiated, operation: { Answer(known) }).value else { start(); return }
            req = a.req
            take(a, turn)
        }
    }

    /// (again, once torrents were answered)
    func start() {
        req = "src-\(Int(Date().timeIntervalSince1970 * 1000))"
        streams = []; raw = [:]; addons = []; total = 0; hidden = 0; torrents = 0; done = false; only = ""; zone = .list; index = 0; chip = 0
        let r = req
        Task {
            if let data = try? await Core.shared.raw("streams.list", target.args(req: r)) { apply(data) } else { done = true }
        }
    }

    func askTorrentsNow(app: AppModel) {
        let h = SourcesHelpModel(topic: "torrent", asking: true)
        h.answered = { [weak self] yes in
            Task {
                _ = try? await Core.shared.raw("setup.torrents", ["on": yes])
                self?.start()
            }
        }
        app.help = h
    }

    /// an answer read. each one brings the whole list again, hundreds of lines: never on the main thread
    private struct Answer: @unchecked Sendable {
        var req = ""
        var streams: [Source] = []
        var raw: [String: [String: Any]] = [:]
        var addons: [AddonState]?
        var total = 0, hidden = 0, torrents = 0
        var allowed: Bool?
        var done = false

        init?(_ data: Data) {
            guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let r = o["req"] as? String else { return nil }
            req = r
            let decoder = JSONDecoder()
            for d in o["streams"] as? [[String: Any]] ?? [] {
                guard let json = try? JSONSerialization.data(withJSONObject: d), let s = try? decoder.decode(Source.self, from: json) else { continue }
                streams.append(s)
                raw[s.id] = d
            }
            if let a = o["addons"], let json = try? JSONSerialization.data(withJSONObject: a) { addons = try? decoder.decode([AddonState].self, from: json) }
            total = (o["total"] as? Int) ?? streams.count
            hidden = (o["hidden"] as? Int) ?? 0
            torrents = (o["torrents"] as? Int) ?? 0
            allowed = o["torrentsAllowed"] as? Bool
            done = (o["done"] as? Bool) ?? false
        }
    }
    /// the finder's answer being read: what comes meanwhile waits for it (it says which request is ours)
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private let born = Date()
    /// the finder's answer is in the list: the sheet can come up with it
    func ready() async { await opening?.value }
    @ObservationIgnored private var came = 0
    @ObservationIgnored private var taken = 0

    func apply(_ data: Data) {
        came += 1
        let turn = came
        if Dev.exp.contains("oldsrc") { if let a = Answer(data) { take(a, turn) }; return }
        Task {
            let a = await Task.detached(priority: .userInitiated) { Answer(data) }.value
            await opening?.value
            // the sheet is still sliding in: a list built halfway stops it
            let left = 0.5 - Date().timeIntervalSince(born)
            if streams.isEmpty, left > 0 { try? await Task.sleep(for: .seconds(left)) }
            if let a { take(a, turn) }
        }
    }

    private func take(_ a: Answer, _ turn: Int) {
        // a later one was read sooner
        guard a.req == req, turn > taken else { return }
        taken = turn
        // the selection stays on its source as better ones come in; the top stays the top
        let held = index > 0 ? shown[safe: index]?.id : nil
        raw = a.raw
        withAnimation(.easeOut(duration: 0.26)) {
            streams = a.streams
            if let held, let i = shown.firstIndex(where: { $0.id == held }) { index = i }
        }
        addons = a.addons ?? addons
        total = a.total
        hidden = a.hidden
        torrents = a.torrents
        torrentsAllowed = a.allowed
        done = a.done
        index = min(index, max(0, shown.count - 1))
    }

    /// dev (srcs:<n>): five answers half a second apart, up to n lines, without any addon
    static func dev(_ n: Int) -> SourcesModel {
        func answer(_ k: Int) -> Data {
            let rows: [[String: Any]] = (0..<n * k / 5).map { i in
                ["addon": "Addon \(i % 5 + 1)", "title": "Test video \(i)", "url": "http://127.0.0.1:9/\(i).mkv",
                 "filename": "Some.Quite.Long.Test.Video.Name.2024.2160p.WEB-DL.DDP5.1.HEVC-\(i).mkv", "size": 9_000_000_000 + i * 7_000_000,
                 "resolution": i % 3 == 0 ? 2160 : 1080, "hdr": i % 2 == 0 ? ["HDR10", "DV"] : ["SDR"], "codec": "HEVC", "audio": ["Atmos"],
                 "cached": i % 2 == 0, "service": "Test", "languages": ["en"], "channels": "5.1"]
            }
            let from: [[String: Any]] = (1...5).map { ["id": $0, "name": "Addon \($0)", "state": $0 <= k ? "ok" : "loading", "count": n / 5] }
            return (try? JSONSerialization.data(withJSONObject: ["req": "dev", "streams": rows, "addons": from, "total": rows.count, "done": k == 5])) ?? Data()
        }
        let all = (1...5).map(answer)
        let m = SourcesModel(target: PlayTarget(kind: "movie", tmdb: 0, title: "Test"), known: all[0])
        Task { for d in all.dropFirst() { try? await Task.sleep(for: .milliseconds(600)); m.apply(d) } }
        return m
    }

    /// a pick returns the stream as the core sent it
    func key(_ k: Key, app: AppModel) -> [String: Any]? {
        switch zone {
        case .back:
            switch k {
            case .ok: app.sources = nil
            case .down, .right: zone = addons.count > 1 ? .chips : askTorrents ? .torrents : unsupported.isEmpty ? .list : .advanced
            default: break
            }
        case .chips:
            switch k {
            case .up: zone = .back
            case .left: chip = max(0, chip - 1)
            case .right: chip = min(tabs.count - 1, chip + 1)
            case .down: zone = askTorrents ? .torrents : unsupported.isEmpty ? .list : .advanced
            case .ok: toggleChip(chip)
            default: break
            }
        case .torrents:
            switch k {
            case .ok: askTorrentsNow(app: app)
            case .down: zone = unsupported.isEmpty ? .list : .advanced
            case .up: zone = addons.count > 1 ? .chips : .back
            default: break
            }
        case .advanced:
            switch k {
            case .ok: toggleTemplate()
            case .down: zone = showTemplate && !Platform.tv ? .copy : .list
            case .up: zone = askTorrents ? .torrents : addons.count > 1 ? .chips : .back
            default: break
            }
        case .copy:
            switch k {
            case .ok: copyTemplate()
            case .up: zone = .advanced
            case .down: zone = .list
            default: break
            }
        case .list:
            switch k {
            case .up:
                if index > 0 { index -= 1 }
                else if !unsupported.isEmpty { zone = showTemplate && !Platform.tv ? .copy : .advanced }
                else if askTorrents { zone = .torrents }
                else { zone = addons.count > 1 ? .chips : .back }
            case .down: index = min(max(0, shown.count - 1), index + 1)
            case .ok: return pick(index)
            default: break
            }
        }
        return nil
    }

    func toggleTemplate() {
        showTemplate.toggle()
        guard showTemplate, template == nil else { return }
        Task {
            if let d = try? await Core.shared.call("addons.formatter", [:], as: [String: String].self) {
                template = (d["name"] ?? "", d["description"] ?? "")
            }
        }
    }

    /// as the tv copies it: JSON.stringify(template, null, 2)
    func copyTemplate() {
        guard let t = template else { return }
        func q(_ v: String) -> String {
            (try? JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed, .withoutEscapingSlashes]))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        }
        Platform.copy("{\n  \"name\": \(q(t.name)),\n  \"description\": \(q(t.description))\n}")
        copied = true
    }

    /// picking a tab leaves the focus on the tabs: the first source lights up when you go down to it
    func toggleChip(_ i: Int) {
        guard let a = tabs[safe: i], addons.count > 1 else { return }
        chip = i
        zone = .chips
        withAnimation(.easeOut(duration: 0.26)) { only = a.id == -1 ? "" : a.name }
        index = 0
    }

    /// a pad's shoulder buttons: the addon beside, the focus stays in the list
    func turnChip(_ d: Int) {
        guard addons.count > 1, let at = tabs.firstIndex(where: { only.isEmpty ? $0.id == -1 : $0.name == only }), tabs.indices.contains(at + d) else { return }
        toggleChip(at + d)
        zone = .list
    }

    func pick(_ i: Int) -> [String: Any]? {
        // a torrent plays too once they're allowed (the core resolves it)
        guard let s = shown[safe: i], s.url != nil || s.infoHash != nil || s.packed != nil else { return nil }
        return raw[s.id]
    }
}

/// where an upright sheet stands: full screen, a bit over half of it, or on its way under a finger
@MainActor @Observable
private final class SheetPlace {
    enum Stop { case full, half }
    private(set) var stop = Stop.half
    /// how far it is from that stop (down is more)
    private(set) var off: CGFloat = 0
    /// how much lower than full the half one is
    @ObservationIgnored var gap: CGFloat = 0
    /// the sheet's top edge under full
    var y: CGFloat { (stop == .half ? gap : 0) + off }

    var going: Bool { Frames.shared.has(self) }
    func halt() { Frames.shared.stop(self) }
    func move(to y: CGFloat) { off = max(0, y) - (stop == .half ? gap : 0) }
    /// critically damped onto a stop, on with the finger's speed
    func rest(at s: Stop, speed v: CGFloat) {
        let from = y
        stop = s
        let a = from - (s == .half ? gap : 0)
        off = a
        let w: CGFloat = 17, b = v + w * a
        var t: CGFloat = 0
        Frames.shared.run(self) { [weak self] dt in
            guard let self else { return false }
            t += dt
            let e = exp(-w * t), x = (a + b * t) * e, vel = (b - w * (a + b * t)) * e
            if abs(x) < 0.4, abs(vel) < 20 { off = 0; return false }
            // never past full
            off = s == .full ? max(0, x) : x
            return true
        }
    }
}

#if os(iOS)
/// a finger anywhere on the sheet: up it grows to the whole screen, there its list scrolls; down the list
/// goes to its top first, then the sheet comes along: to half, then away
@MainActor
private final class SheetPan: NSObject, UIGestureRecognizerDelegate {
    let place: SheetPlace
    var close: () -> Void = {}
    /// the sheet is what's on top, and where it starts at full
    var live: () -> Bool = { false }
    var full: CGFloat = 0
    private weak var list: UIScrollView?
    private weak var host: UIView?
    private var pan: UIPanGestureRecognizer?
    private var watch: NSKeyValueObservation?
    /// the sheet is moving: the list stays here
    private var pin: CGFloat?
    private var last: CGFloat = 0
    private var from = SheetPlace.Stop.half
    private var onHead = false
    var headH: CGFloat = 0

    init(place: SheetPlace) { self.place = place }

    func attach(_ s: UIScrollView) {
        guard list !== s, let w = s.window else { return }
        drop()
        list = s
        var v: UIView = s
        while let up = v.superview, up !== w { v = up }
        host = v
        let g = UIPanGestureRecognizer(target: self, action: #selector(moved(_:)))
        g.delegate = self
        g.maximumNumberOfTouches = 1
        v.addGestureRecognizer(g)
        pan = g
        watch = s.observe(\.contentOffset, options: [.new]) { [weak self] s, _ in
            MainActor.assumeIsolated {
                guard let self, let pin = self.pin, abs(s.contentOffset.y - pin) > 0.1 else { return }
                s.contentOffset.y = pin
            }
        }
    }
    func drop() {
        if let pan { host?.removeGestureRecognizer(pan) }
        watch?.invalidate()
        watch = nil; pan = nil; list = nil; pin = nil
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        live() && touch.location(in: host).y >= full + place.y
    }
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let p = g as? UIPanGestureRecognizer else { return true }
        // sideways: the addons' row under the finger scrolls
        let v = p.velocity(in: host)
        return abs(v.y) > abs(v.x)
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        other === list?.panGestureRecognizer
    }

    @objc private func moved(_ g: UIPanGestureRecognizer) {
        guard let list else { return }
        let t = g.translation(in: host).y
        switch g.state {
        case .began:
            place.halt()
            from = place.stop
            last = t
            onHead = g.location(in: host).y - t < full + place.y + headH
            if place.y > 0 || onHead { pin = max(0, list.contentOffset.y) }
        case .changed:
            var d = t - last
            last = t
            let y = place.y
            if d < 0, y > 0 {
                let use = max(d, -y)
                place.move(to: y + use)
                d -= use
                // pulled up from half it only grows: the list scrolls from the next touch on
                if place.y > 0 || onHead || from == .half { return }
                pin = nil
            } else if d > 0, y > 0 || onHead || list.contentOffset.y <= 0 {
                if pin == nil { pin = max(0, list.contentOffset.y); list.contentOffset.y = pin ?? 0 }
                place.move(to: y + d)
            }
        case .ended, .cancelled, .failed:
            let y = place.y, v = g.state == .ended ? g.velocity(in: host).y : 0, gap = place.gap
            // (its own throw would carry the list on)
            if pin != nil { list.setContentOffset(list.contentOffset, animated: false) }
            let held = pin
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(80))
                if let self, self.pin == held { self.pin = nil }
            }
            guard y > 0 || pin != nil else { return }
            if y > gap, y - gap > 90 && v > -200 || v > 700, y - gap > 8 || from == .half { close(); return }
            let to = y + v * 0.14
            place.rest(at: to < gap * (from == .half ? 0.75 : 0.25) ? .full : .half, speed: v)
        default: break
        }
    }
}

/// tells the pan which scroll view the list is
private struct ListFinder: UIViewRepresentable {
    let pan: SheetPan
    final class Spot: UIView {
        var pan: SheetPan?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var v = superview
            while let x = v, !(x is UIScrollView) { v = x.superview }
            if let s = v as? UIScrollView { pan?.attach(s) }
        }
    }
    func makeUIView(context: Context) -> Spot { let v = Spot(); v.isUserInteractionEnabled = false; v.pan = pan; return v }
    func updateUIView(_ v: Spot, context: Context) {}
}
#endif

struct SourcesView: View {
    @Environment(AppModel.self) private var app
    let model: SourcesModel
    @State private var place: SheetPlace
    #if os(iOS)
    @State private var pan: SheetPan
    #endif

    init(model: SourcesModel) {
        self.model = model
        let p = SheetPlace()
        _place = State(initialValue: p)
        #if os(iOS)
        _pan = State(initialValue: SheetPan(place: p))
        #endif
    }
    @State private var headH: CGFloat = 0

    /// its lines and gaps: the page's scale, upright a phone's points
    private var e: CGFloat { app.upright ? 0.62 : app.u }

    var body: some View {
        if app.upright { tall } else { wide }
    }

    // ---- a panel on the right
    private var wide: some View {
        let u = app.u, W = app.size.width, H = app.size.height
        let w = W * 0.5, h = H - 80 * u, pad = 44 * u
        return VStack(alignment: .leading, spacing: 0) {
            head(pad: pad).padding(.top, 40 * u).padding(.bottom, 6 * u)
            GeometryReader { g in
                list(height: g.size.height, top: 20 * u, pad: pad, side: 24 * u, radius: 32 * u, bottom: 30 * u)
                    // the rows sink away under the head and keep inside the panel's round corners
                    .mask {
                        UnevenRoundedRectangle(bottomLeadingRadius: 56 * u, bottomTrailingRadius: 56 * u, style: .continuous)
                            .fill(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: min(0.4, 20 * u / max(1, g.size.height))),
                                                         .init(color: .black, location: 1 - min(0.4, 44 * u / max(1, g.size.height))), .init(color: .clear, location: 1)],
                                                 startPoint: .top, endPoint: .bottom))
                    }
            }
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .panelGlass(56 * u, u: u)
        .padding(40 * u)
        .frame(width: W, height: H, alignment: .trailing)
    }

    // ---- upright: a sheet from the bottom, a bit over half the screen. pulled up it's the whole screen, pulled
    // down half again, then it goes
    private var tall: some View {
        let W = app.size.width, H = app.size.height
        let full = max(Theme.safeTop, 20) + 10, gap = max(0, H * 0.4 - full)
        let _ = place.gap = gap
        return ZStack(alignment: .top) {
            Color.clear.frame(width: W, height: H + 80)
                .panelGlass(34, u: 0.5, lift: -0.5)
                .overlay(alignment: .top) { Capsule().fill(.white.opacity(0.3)).frame(width: 36, height: 5).padding(.top, 7) }
            // (at half its last rows are past the screen's bottom: it only scrolls once it's full)
            list(height: H - full, top: headH + 14, pad: 24, side: 12, radius: 22, bottom: max(Theme.safeBottom, 12) + 12)
                .frame(height: H - full)
                .mask {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: headH)
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14)
                        Color.black
                    }
                }
            head(pad: 24)
                .padding(.top, 20).padding(.bottom, 4)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headH = $0 }
        }
        .geometryGroup()
        .modifier(SheetTop(place: place, full: full))
        .frame(width: W, height: H, alignment: .top)
        // the glass runs on past the screen's bottom
        .clipped()
        #if os(iOS)
        .onChange(of: headH, initial: true) { _, h in
            pan.headH = h; pan.full = full
            pan.live = { [weak app] in app?.topLayer == 2 }
            pan.close = { [weak app] in if app?.sources != nil { Haptics.soft(0.5); app?.sources = nil } }
        }
        .onDisappear { pan.drop() }
        // a tap on it on its way stopped it there: on to its stop
        .onChange(of: FingerDown.shared.held) { _, on in if !on, place.off != 0, !place.going { place.rest(at: place.stop, speed: 0) } }
        #endif
    }

    /// the whole sheet moves as one, only this reads where to
    private struct SheetTop: ViewModifier {
        let place: SheetPlace
        let full: CGFloat
        func body(content: Content) -> some View { content.offset(y: full + place.y) }
    }

    // ---- the head: back, what it's for, the addons
    private func head(pad: CGFloat) -> some View {
        let up = app.upright, u = app.u
        return VStack(alignment: .leading, spacing: 16 * e) {
            HStack(spacing: 18 * e) {
                RoundButton(icon: "chevron.left", u: up ? 1 : u, size: up ? 40 : 60, lit: model.zone == .back && !Input.pointing) { app.sources = nil }
                    .accessibilityLabel(L("Back"))
                    .padding(.leading, up ? -8 : -12 * u)
                VStack(alignment: .leading, spacing: 2 * e) {
                    Text(L("Sources")).font(up ? .system(size: 22, weight: .bold) : Theme.display(36 * u, .bold)).foregroundStyle(Theme.fg)
                    Text(title).font(up ? .system(size: 14) : Theme.text(22 * u)).foregroundStyle(Theme.fg2)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if app.padHints, !up, model.addons.count > 1 {
                    HStack(spacing: 10 * u) { KeyHint(key: "RW", label: "", u: u * 0.82); KeyHint(key: "FF", label: "", u: u * 0.82) }
                }
            }
            .padding(.horizontal, pad)
            // (its place is kept while nothing has answered: the rows don't move when it comes)
            if model.addons.count > 1 || (!model.done && model.addons.isEmpty) { chips(pad: pad) }
            Group {
                if model.askTorrents { torrentAsk }
                if !model.unsupported.isEmpty { unsupported }
                if model.showTemplate { templateBox }
            }
            .padding(.horizontal, pad)
        }
    }

    /// one chip per addon: answering / count / error. one line, more of them slide under the panel's edge
    private func chips(pad: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 14 * e) {
                    if model.addons.isEmpty {
                        ForEach([92, 150, 128], id: \.self) { w in Capsule().fill(Theme.skeleton).frame(width: w * e, height: 48 * e).skeletonWait() }
                    }
                    ForEach(Array(model.tabs.enumerated()), id: \.element.id) { i, a in
                        let foc = model.zone == .chips && model.chip == i && !Theme.touch && (!PointerMode.shared.on || model.hoverChip == i)
                        AddonChip(addon: a, count: model.count(a), on: a.id == -1 ? model.only.isEmpty : model.only == a.name, focused: foc, e: e)
                            .mouseMoves { phase in
                                if case .active = phase, Input.hoverLive { if model.zone != .chips { model.zone = .chips }; if model.chip != i { model.chip = i }; if model.hoverChip != i { model.hoverChip = i } }
                                else if case .ended = phase, model.hoverChip == i { model.hoverChip = nil }
                            }
                            .modifier(RowPress())
                            .onTap(.select) { model.toggleChip(i) }
                            .id(i)
                    }
                }
                .padding(.horizontal, pad)
                .padding(.vertical, 4 * e)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(model.addons.isEmpty)
            .onChange(of: model.chip) { _, i in if !Input.pointerHolds { withAnimation(.easeOut(duration: 0.22)) { proxy.scrollTo(i, anchor: .center) } } }
        }
        .frame(height: 56 * e)
        // they fade out at the panel's edges (a scroll view beside the notch draws on past its own)
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: pad * 0.5)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: pad * 0.5)
            }
        }
    }

    /// a line about what was found, and its button
    private func note(_ text: String, _ colour: Color, _ button: String, _ zone: SourcesModel.Zone, _ act: @escaping () -> Void) -> some View {
        HStack(spacing: 16 * e) {
            Text(text).font(app.upright ? .system(size: 14, weight: .semibold) : Theme.text(23 * e, .semibold)).foregroundStyle(colour).lineLimit(app.upright ? 2 : 1)
            Spacer(minLength: 0)
            GlassButton(text: button, focused: model.zone == zone, u: e, height: 60 * e, flat: true)
                .mouseMoves { phase in if case .active = phase, Input.hoverLive { if model.zone != zone { model.zone = zone } } }
                .onTap { model.zone = zone; act() }
        }
        .frame(height: 64 * e)
    }
    // torrents found, never decided: what they are, then yes or no
    private var torrentAsk: some View {
        note(Ln("%n torrent source(s) hidden", model.torrents), Theme.fg2, L("Torrents?"), .torrents) { model.askTorrentsNow(app: app) }
    }
    // a custom manifest whose stream text noonix tv can't read
    private var unsupported: some View {
        note(L("Unsupported formatting") + "  ·  " + model.unsupported.map(\.name).joined(separator: ", "), Theme.cached, L("Advanced"), .advanced) { model.toggleTemplate() }
    }

    // the template to paste into aiostreams > formatter > custom
    private var templateBox: some View {
        VStack(alignment: .leading, spacing: 10 * e) {
            Text(L("In AIOStreams open Formatter, choose Custom and paste these as Name and Description. Noonix TV then reads every detail exactly."))
                .font(app.upright ? .system(size: 13) : Theme.text(20 * e)).foregroundStyle(Theme.fg2)
                .fixedSize(horizontal: false, vertical: true)
            Text(model.template.map { $0.name + "\n" + $0.description } ?? "…")
                .font(.system(size: max(17 * e, app.upright ? 11 : 0), design: .monospaced)).foregroundStyle(Theme.fg)
                .lineLimit(6)
            // apple tv: nothing to copy to, the text is there to read
            if !Platform.tv {
                GlassButton(text: model.copied ? L("Copied") : L("Copy"), icon: "doc.on.doc", focused: model.zone == .copy, u: e, height: 56 * e, flat: true)
                    .mouseMoves { phase in if case .active = phase, Input.hoverLive { if model.zone != .copy { model.zone = .copy } } }
                    .onTap { model.zone = .copy; model.copyTemplate() }
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(24 * e)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 24 * e, style: .continuous).fill(Color.black.opacity(0.35)) }
    }

    private var title: String {
        let t = model.target
        guard let s = t.season, let e = t.episode else { return t.title }
        return "\(t.title)  ·  S\(s) · E\(e)"
    }

    // ---- the list
    /// top: the first row's own air (upright also the head's height)
    private func list(height: CGFloat, top: CGFloat, pad: CGFloat, side: CGFloat, radius: CGFloat, bottom: CGFloat) -> some View {
        let shown = model.shown, up = app.upright
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: top)
                        #if os(iOS)
                        .background { if up { ListFinder(pan: pan) } }
                        #endif
                    if shown.isEmpty && !model.done {
                        waiting(height: height - (up ? headH : 0), radius: radius, pad: pad - side).padding(.horizontal, side)
                    } else if shown.isEmpty {
                        none.padding(.horizontal, pad).frame(maxWidth: .infinity).padding(.top, max(0, (height - (up ? place.gap : 0) - top - 300 * (up ? 1 : e * 1.6)) * 0.4))
                    } else {
                        LazyVStack(spacing: 8 * e) {
                            ForEach(Array(shown.enumerated()), id: \.element.id) { i, s in
                                SourceRow(s: s, focused: model.zone == .list && model.index == i, e: e, up: up, pad: pad - side, radius: radius)
                                    .mouseMoves { phase in
                                        if case .active = phase, Input.hoverLive { if model.zone != .list { model.zone = .list }; if model.index != i { model.index = i } }
                                    }
                                    .onTap { if let pick = model.pick(i) { app.sources = nil; app.play(model.target, stream: pick) } }
                                    .contextMenu {
                                        Button(L("Open in Another Player")) { if let raw = s.url, let url = URL(string: raw) { HandOff.open(url) } }
                                    }
                                    .transition(.opacity)
                            }
                        }
                        .padding(.horizontal, side)
                        footer(pad: pad)
                    }
                    Color.clear.frame(height: bottom)
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: model.index) { _, i in
                guard !Input.pointerHolds, let id = model.shown[safe: i]?.id else { return }
                withAnimation(.easeOut(duration: 0.26)) { proxy.scrollTo(id, anchor: UnitPoint(x: 0, y: 0.4)) }
            }
        }
        // a list of its own per tab: rows added above would keep the old scroll position
        .id(up ? "" : model.only)
        .transition(.opacity)
    }

    /// nothing in yet: the rows' places
    private func waiting(height: CGFloat, radius: CGFloat, pad: CGFloat) -> some View {
        let h = SourceRow.height(e, app.upright)
        return VStack(spacing: 8 * e) {
            ForEach(0..<max(1, min(6, Int(height / (h + 8 * e)))), id: \.self) { i in
                VStack(alignment: .leading, spacing: 14 * e) {
                    HStack(spacing: 12 * e) {
                        RoundedRectangle(cornerRadius: 8 * e).fill(Theme.skeleton).frame(width: 62 * e, height: 30 * e)
                        Capsule().fill(Theme.skeleton).frame(width: 180 * e, height: 20 * e)
                    }
                    Capsule().fill(Theme.skeleton).frame(height: 17 * e).padding(.trailing, CGFloat(120 + i % 3 * 50) * e)
                    if app.upright { Capsule().fill(Theme.skeleton).frame(width: 170 * e, height: 15 * e) }
                }
                .skeletonWait()
                .padding(.horizontal, pad)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: h)
                .background { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.white.opacity(0.045)) }
                .opacity(1 - Double(i) * 0.15)
            }
        }
        .transition(.opacity)
        .allowsHitTesting(false)
    }

    private var none: some View {
        let any = !model.addons.isEmpty
        return Empty(symbol: any ? "magnifyingglass" : "folder", title: any ? L("No sources found") : L("No sources set up yet"),
                     detail: !any ? (Platform.tv ? L("Add a network share or a source in Settings › Sources.") : L("Add a video folder or a source in Settings › Sources."))
                         : model.torrents > 0 ? (model.torrentsAllowed == false ? L("%1 torrents (off in Settings › Sources)", model.torrents) : "")
                         : L("Nothing you've added has this one."))
    }

    private func footer(pad: CGFloat) -> some View {
        let text: String = {
            if !model.done { return L("Looking for more sources") }
            var t = L("%1 shown", model.shown.count)
            func add(_ s: String) { t += "  ·  " + s }
            if model.filteredOut > 0, model.only.isEmpty { add(L("%1 filtered out (lower ranked, cam, 3D, too big or your hidden patterns)", model.filteredOut)) }
            if model.torrents > 0, model.torrentsAllowed == false { add(L("%1 torrents (off in Settings › Sources)", model.torrents)) }
            return t
        }()
        return HStack(spacing: 14 * e) {
            if !model.done { Spinner(size: 24 * e, color: Theme.fg3) }
            Text(text).font(app.upright ? .system(size: 13) : Theme.text(20 * e)).foregroundStyle(Theme.fg3).multilineTextAlignment(.center)
        }
        .padding(.horizontal, pad)
        .frame(maxWidth: .infinity, minHeight: 80 * e)
    }
}

/// one addon: answering / count / error
private struct AddonChip: View {
    let addon: AddonState
    let count: Int
    let on: Bool
    let focused: Bool
    let e: CGFloat

    var body: some View {
        // the pick in the accent, white under the remote
        let ink = focused || on, bad = addon.state == "error"
        HStack(spacing: 9 * e) {
            Text(addon.id == -1 ? L("All") : UILang.addonName(addon.name)).font(Theme.text(21 * e, .semibold)).lineLimit(1)
                // a very long addon name stays inside the sheet
                .frame(maxWidth: 420 * e)
                .foregroundStyle(ink ? Theme.focusFg : Theme.fg)
            if addon.state == "loading" {
                Spinner(size: 20 * e, color: ink ? Theme.focusFg : Theme.fg2)
            } else {
                Text(bad ? L("no answer") : String(count)).font(Theme.text(21 * e, .medium)).monospacedDigit()
                    .foregroundStyle(ink ? Theme.focusFg.opacity(0.6) : bad ? Color(red: 1, green: 0.54, blue: 0.54) : Theme.fg3)
            }
        }
        .fixedSize()
        .padding(.horizontal, 18 * e)
        .frame(height: 48 * e)
        .background { Capsule().fill(focused ? Color.white : on ? Theme.accent : Color.white.opacity(0.1)) }
        .scaleEffect(focused ? 1.05 : 1)
        .animation(.easeOut(duration: 0.14), value: ink)
        .animation(.easeOut(duration: 0.14), value: focused)
        .contentShape(.capsule)
    }
}

/// rows of chips that wrap
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let d = s.sizeThatFits(.unspecified)
            if x > 0 && x + d.width > w { x = 0; y += line + spacing; line = 0 }
            x += d.width + spacing
            line = max(line, d.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(w, widest), height: subviews.isEmpty ? 0 : y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for s in subviews {
            let d = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + d.width > bounds.maxX { x = bounds.minX; y += line + spacing; line = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += d.width + spacing
            line = max(line, d.height)
        }
    }
}

/// one source: what it is and how large, the file's own name, where it's from (upright that has its own line)
struct SourceRow: View {
    let s: Source
    let focused: Bool
    /// a finger down on it (reset when a scroll takes the touch)
    @State private var box = PressRect()
    private var down: Bool { box.down }
    @State private var over = false
    /// a finger sees no focus, only the press (qml foc); the mouse only while it's on it
    private var lit: Bool { Theme.touch ? down : Theme.lit(focused, over) }
    let e: CGFloat
    var up = false
    var pad: CGFloat = 0
    var radius: CGFloat = 0

    static func height(_ e: CGFloat, _ up: Bool) -> CGFloat { (up ? 134 : 104) * e }

    var body: some View {
        VStack(alignment: .leading, spacing: 8 * e) {
            HStack(spacing: 14 * e) {
                HStack(spacing: 7 * e) {
                    Badge(text: s.label, strong: true, onLight: false, tint: .white, u: e * 0.94)
                    ForEach(s.hdr.filter { $0 != "SDR" }, id: \.self) { Badge(text: $0, strong: false, onLight: false, tint: .white, u: e * 0.94) }
                }
                .fixedSize()
                Text(([up ? nil : s.codec, s.audio.prefix(2).joined(separator: " "), s.channels] as [String?]).compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let g = s.gb { Text(g).monospacedDigit().fixedSize() }
            }
            .font(Theme.text(23 * e, .semibold)).foregroundStyle(Theme.fg)
            .frame(height: 32 * e)
            HStack(spacing: 20 * e) {
                // too long for the row: reads through once it's the selected one
                Marquee(text: s.filename ?? s.title, font: Theme.text(20 * e), active: lit, u: e)
                    .foregroundStyle(lit ? Theme.fg : Theme.fg2)
                if !up { from.layoutPriority(1) }
            }
            .frame(height: 28 * e)
            if up { from.frame(height: 24 * e) }
        }
        .padding(.horizontal, pad)
        .frame(height: Self.height(e, up))
        .background { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.white.opacity(lit ? 0.2 : 0.045)) }
        .scaleEffect(lit ? (Theme.touch ? 0.985 : 1.012) : 1)
        .animation(Theme.lift, value: lit)
        .contentShape(.rect)
        .hover { over = $0 }
        #if !os(macOS)
        .pressBox(box)
        #endif
    }

    private var from: some View {
        let soft = lit ? Theme.fg2 : Theme.fg3
        return HStack(spacing: 9 * e) {
            // may stutter here (above the picture quality level, few people sharing)
            if let w = s.warn {
                Text(w == "level" ? L("May not play smoothly here") : w == "seeders" ? L("Few people sharing") : "")
                    .font(Theme.text(19 * e, .semibold)).foregroundStyle(Color(red: 1, green: 0xB3 / 255, blue: 0x40 / 255)).fixedSize()
            }
            Text([up ? s.codec : nil, s.from, s.service, s.sharing].compactMap { $0 }.joined(separator: "  ·  "))
                .font(Theme.text(20 * e, .medium)).foregroundStyle(soft).lineLimit(1)
            if let c = s.cached {
                Image(systemName: c ? "bolt.fill" : "hourglass").font(.system(size: 18 * e, weight: .semibold))
                    .foregroundStyle(c ? Theme.cached : soft)
            }
        }
    }
}

/// small spec tag: 4K, HDR10, DV, Atmos
struct Badge: View {
    let text: String
    let strong: Bool
    let onLight: Bool
    let tint: Color
    let u: CGFloat

    var body: some View {
        Text(text)
            .font(Theme.text(19 * u, .bold))
            .tracking(0.4 * u)
            .padding(.leading, 0.4 * u)
            .foregroundStyle(strong ? (onLight ? .white : Theme.focusFg) : (onLight ? Theme.focusFg : Theme.fg))
            .padding(.horizontal, 9 * u)
            .frame(height: 34 * u)
            .background {
                RoundedRectangle(cornerRadius: 8 * u)
                    .fill(strong ? tint : .clear)
                    .stroke(strong ? .clear : (onLight ? Color.black.opacity(0.45) : Color.white.opacity(0.5)), lineWidth: 1.6 * u)
            }
    }
}

/// how a torrent that's awaited is doing (playback.waiting; nil: none is)
struct TorrentWait: Decodable, Equatable {
    let phase: String
    let speed: Double
    let people: Int
    let giveUp: Bool

    static func now() async -> TorrentWait? {
        guard let d = try? await Core.shared.raw("playback.waiting") else { return nil }
        return try? JSONDecoder().decode(TorrentWait.self, from: d)
    }
    /// bytes a second, as downloads say it
    var rate: String {
        if speed < 1e6 { return "\(Int((speed / 1000).rounded())) KB/s" }
        let m = speed / 1e6
        return m.formatted(.number.precision(.fractionLength(m < 10 ? 1 : 0)).grouping(.never)) + " MB/s"
    }
    var said: String {
        switch phase {
        case "looking": L("Looking for people sharing this…")
        case "stalled": L("No data right now, waiting a little…")
        default: speed >= 1000 ? L("Downloading, %1", rate) : L("Connecting…")
        }
    }
}

/// "finding the best source": a glass card in the middle over the frosted page, up from the search
/// until the first video frame; back cancels (qml Finder)
@MainActor @Observable
final class FinderModel {
    let target: PlayTarget
    var details: Details?
    var status = L("Finding the best source…")
    var detail = ""
    /// held from the press on, drawn only once the search takes a moment:
    /// nothing found right away goes straight to the sources sheet without a flash
    var shown = false
    /// it isn't starting (three timeouts, or half a minute gone): the card moves up for what might help
    private(set) var slow = false
    /// the level under what's loading (nil: none): one press plays in it
    private(set) var lower: String?
    /// where the keys are: back, a torrent's way on, the advice's button (0, 1, 2)
    private var spot = 2
    var onBack: Bool { spot == 0 }
    func onSkip(_ can: Bool) -> Bool { can && (spot == 1 || spot == 2 && !(slow && lower != nil)) }
    func step(_ d: Int, canSkip can: Bool) {
        if d < 0 { spot = onSkip(can) || !can || spot == 0 ? 0 : 1 } else { spot = spot == 0 && can ? 1 : 2 }
    }
    /// a torrent's button comes once it took a moment: an ok pressed twice mustn't skip it
    private(set) var skipReady = false
    @ObservationIgnored private var skipLater: Task<Void, Never>?
    @ObservationIgnored var trailer = false
    @ObservationIgnored private var strikes = 0
    @ObservationIgnored private var stream: [String: Any]?
    @ObservationIgnored private var clock: Task<Void, Never>?

    /// the clock from the top (another go in a lower quality)
    func fresh() {
        slow = false
        lower = nil
        strikes = 0
        stream = nil
        status = L("Finding the best source…")
        detail = ""
        clock?.cancel()
        clock = Task { [weak self] in
            try? await Task.sleep(for: .seconds(35))
            if !Task.isCancelled { self?.advise() }
        }
    }
    func timedOut() {
        strikes += 1
        if strikes > 2 { advise() }
    }
    private func advise() {
        guard !slow, !trailer, AppModel.current?.finder === self else { return }
        // a torrent says how it's doing itself
        if strikes < 3, AppModel.current?.torrentWait != nil { return }
        withAnimation(.easeOut(duration: 0.42)) { slow = true }
        askLower()
    }
    private func askLower() {
        guard let s = stream else { return }
        let res = (s["resolution"] as? NSNumber)?.intValue ?? 0
        Task {
            let d = try? await Core.shared.raw("quality.lower", ["resolution": res, "remux": s["source"] as? String == "Remux"])
            let level = d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["level"] as? String
            if slow, level != lower { withAnimation(.easeOut(duration: 0.3)) { lower = level } }
        }
    }

    init(target: PlayTarget) {
        self.target = target
        fresh()
        Task {
            details = try? await Core.shared.call("tmdb.details", ["kind": target.kind == "movie" ? "movie" : "show", "id": target.tmdb],
                                                  as: Details.self)
        }
    }

    /// what was picked, while it opens
    /// again: the one before it didn't play
    func starting(_ s: [String: Any], again: Bool = false) {
        shown = true
        stream = s
        skipLater?.cancel()
        skipReady = false
        skipLater = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.3)) { self?.skipReady = true } }
        }
        if slow { askLower() }
        status = again ? L("Trying another source…") : L("Starting")
        var bits: [String] = []
        let res = (s["resolution"] as? Int) ?? 0
        if res >= 2160 { bits.append(L("4K")) } else if res > 0 { bits.append("\(res)p") }
        let hdr = (s["hdr"] as? [String]) ?? []
        if hdr.contains("DV") { bits.append("Dolby Vision") } else if let h = hdr.first { bits.append(h) }
        if let src = s["source"] as? String { bits.append(src) }
        if let g = s["group"] as? String { bits.append(g) }
        detail = bits.joined(separator: "  ·  ")
    }
}

struct FinderView: View {
    @Environment(AppModel.self) private var app
    let model: FinderModel
    @State private var shown = false

    var body: some View {
        let u = app.u
        let t = model.target
        // a phone on its side has no room for both cards as they are: less air in them
        let tight = model.slow && app.short && !app.upright
        ZStack {
            Rectangle().fill(.ultraThinMaterial).overlay { Color.black.opacity(0.5) }
            VStack(spacing: (tight ? 14 : 24) * u) {
            VStack(spacing: (tight ? 11 : 18) * u) {
                LogoBox(url: model.details?.item.logo, title: model.details?.item.title ?? t.title,
                        loading: model.details == nil, titleSize: 52 * u)
                    .frame(width: min(440 * u, app.fit(760) - 128 * u), height: (tight ? 84 : 120) * u)
                if t.kind != "movie", let s = t.season, let e = t.episode {
                    Text("S\(s) · E\(e)" + (t.episodeTitle.map { "  " + $0 } ?? ""))
                        .font(Theme.display(26 * u, .semibold)).foregroundStyle(Theme.fg2).lineLimit(1)
                }
                // qml: 14 and 6 spacer items around it, each with the column's 18 on both sides
                Spinner(size: 60 * u).padding(.top, (tight ? 24 : 32) * u).padding(.bottom, (tight ? 16 : 24) * u)
                Text(app.torrentWait?.said ?? model.status).font(Theme.display(29 * u, .semibold)).monospacedDigit().foregroundStyle(Theme.fg)
                    .multilineTextAlignment(.center)
                if !model.detail.isEmpty {
                    Text(model.detail).font(Theme.text(23 * u, .medium)).foregroundStyle(Theme.fg2).lineLimit(1)
                }
                if app.finderSkips {
                    GlassButton(text: L("Try another source"), focused: model.onSkip(true), u: u)
                        .onTap { app.skipSource() }
                        .padding(.top, 12 * u)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 64 * u)
            .padding(.vertical, (tight ? 28 : 56) * u)
            .frame(width: app.fit(760))
            .panelGlass(56 * u, u: u)
            if model.slow { advice(u, tight: tight).transition(.opacity.combined(with: .offset(y: 30 * u))) }
            }
            .scaleEffect(shown ? 1 : 0.94)
        }
        // played by accident, or it takes too long: the way back where every page has it
        .overlay(alignment: .topLeading) {
            if app.upright {
                Button { app.cancelFind() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.fg)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(RoundGlass(look: .tinted(.white.opacity(0.12))))
                .accessibilityLabel(L("Back"))
                .offset(x: 16, y: max(Theme.safeTop, 20))
            } else {
                RoundButton(icon: "chevron.left", u: u, size: 76, lit: model.onBack && !Input.pointing) { app.cancelFind() }
                    .accessibilityLabel(L("Back"))
                    .offset(x: Theme.plainMargin(u), y: WindowState.shared.belowLights(56 * u))
            }
        }
        .ignoresSafeArea()
        .onAppear { withAnimation(Theme.lift) { shown = true } }
        // up until the first frame, or until it fails
        .onChange(of: app.player.state) {
            switch app.player.state {
            // failed: the next source is tried under it (playFailed), it goes with the last one
            case .playing: app.finder = nil
            default: break
            }
        }
    }

    /// under the card once it's slow: what might help, and the one press that does
    private func advice(_ u: CGFloat, tight: Bool) -> some View {
        VStack(spacing: 12 * u) {
            Text(L("Your connection might be the issue")).font(Theme.display(27 * u, .semibold)).foregroundStyle(Theme.fg)
            Text(model.lower != nil ? L("Try another network, or a lower quality for now.") : L("Try another network if you have one."))
                .font(Theme.text(23 * u)).foregroundStyle(Theme.fg2)
            if let l = model.lower {
                GlassButton(text: L("Play in %1", Quality.name(l)), primary: Theme.touch, focused: !model.onBack && !model.onSkip(app.finderSkips), u: u)
                    .onTap { app.playLower() }
                    .padding(.top, 16 * u)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 48 * u)
        .padding(.vertical, (tight ? 24 : 40) * u)
        .frame(width: app.fit(760))
        .panelGlass(56 * u, u: u)
    }
}

/// the picture quality levels' names
enum Quality {
    static func name(_ id: String) -> String {
        ["light": L("Light"), "hd": L("Full HD"), "4k": L("4K"), "max": L("Maximum")][id] ?? id
    }
}

/// a hand-off to another player app (a source's context menu)
enum HandOff {
    #if os(macOS)
    static func open(_ url: URL) {
        let ws = NSWorkspace.shared
        if ws.urlForApplication(withBundleIdentifier: "com.colliderli.iina") != nil,
           let iina = URL(string: "iina://weblink?url=" + (url.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")) {
            ws.open(iina)
            return
        }
        for id in ["io.mpv", "org.videolan.vlc"] {
            if let app = ws.urlForApplication(withBundleIdentifier: id) {
                ws.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                return
            }
        }
        ws.open(url)
    }
    #else
    /// vlc, then infuse, then outplayer; none of them: the link is copied
    @MainActor static func open(_ url: URL) {
        let e = url.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let tries = ["vlc-x-callback://x-callback-url/stream?url=" + e, "infuse://x-callback-url/play?url=" + e,
                     "outplayer://" + url.absoluteString].compactMap(URL.init(string:))
        func next(_ i: Int) {
            guard i < tries.count else {
                Platform.copy(url.absoluteString)
                AppModel.current?.toast(L("No player app found: the link is copied"))
                return
            }
            UIApplication.shared.open(tries[i]) { ok in if !ok { MainActor.assumeIsolated { next(i + 1) } } }
        }
        next(0)
    }
    #endif
}
