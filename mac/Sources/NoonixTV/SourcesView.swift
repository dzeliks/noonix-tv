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
    enum Zone { case chips, torrents, advanced, copy, list }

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
        if let known, let o = try? JSONSerialization.jsonObject(with: known) as? [String: Any], let r = o["req"] as? String {
            req = r
            apply(known)
        } else {
            start()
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

    private func apply(_ data: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], (o["req"] as? String) == req else { return }
        var got: [Source] = []
        var raws: [String: [String: Any]] = [:]
        for d in o["streams"] as? [[String: Any]] ?? [] {
            guard let json = try? JSONSerialization.data(withJSONObject: d),
                  let s = try? JSONDecoder().decode(Source.self, from: json) else { continue }
            got.append(s)
            raws[s.id] = d
        }
        // the selection stays on its source as better ones come in; the top stays the top
        let held = index > 0 ? shown[safe: index]?.id : nil
        withAnimation(.easeOut(duration: 0.26)) {
            streams = got
            if let held, let i = shown.firstIndex(where: { $0.id == held }) { index = i }
        }
        raw = raws
        if let a = o["addons"], let json = try? JSONSerialization.data(withJSONObject: a) {
            addons = (try? JSONDecoder().decode([AddonState].self, from: json)) ?? addons
        }
        total = (o["total"] as? Int) ?? got.count
        hidden = (o["hidden"] as? Int) ?? 0
        torrents = (o["torrents"] as? Int) ?? 0
        torrentsAllowed = o["torrentsAllowed"] as? Bool
        done = (o["done"] as? Bool) ?? false
        index = min(index, max(0, shown.count - 1))
    }

    /// a pick returns the stream as the core sent it
    func key(_ k: Key, app: AppModel) -> [String: Any]? {
        switch zone {
        case .chips:
            switch k {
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
            case .up: if addons.count > 1 { zone = .chips }
            default: break
            }
        case .advanced:
            switch k {
            case .ok: toggleTemplate()
            case .down: zone = showTemplate && !Platform.tv ? .copy : .list
            case .up: zone = askTorrents ? .torrents : addons.count > 1 ? .chips : .advanced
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
                else if addons.count > 1 { zone = .chips }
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

    func pick(_ i: Int) -> [String: Any]? {
        // a torrent plays too once they're allowed (the core resolves it)
        guard let s = shown[safe: i], s.url != nil || s.infoHash != nil || s.packed != nil else { return nil }
        return raw[s.id]
    }
}

struct SourcesView: View {
    @Environment(AppModel.self) private var app
    let model: SourcesModel

    var body: some View {
        let u = app.u, W = app.size.width, H = app.size.height
        let up = app.upright
        ZStack(alignment: up ? .bottom : .trailing) {
            // a click beside the panel closes it
            Color.black.opacity(up ? 0.5 : 0.001)
                .onTapGesture { app.sources = nil }
            VStack(alignment: .leading, spacing: 24 * u) {
                head(u: u)
                    .padding([.horizontal, .top], (up ? 48 : 56) * u)
                list(u: u)
            }
            // upright: a sheet from the bottom, most of the screen
            .frame(width: up ? W - 16 : W * 0.5, height: up ? H * 0.8 : H - 80 * u, alignment: .top)
            .panelGlass(56 * u, u: u)
            .padding(up ? 8 : 40 * u)
            .transition(up ? .move(edge: .bottom) : .opacity)
        }
        .frame(width: W, height: H)
    }

    private func head(u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 14 * u) {
            Text(L("Sources")).font(Theme.display(46 * u, .bold)).foregroundStyle(Theme.fg)
            Text(title).font(Theme.text(25 * u)).foregroundStyle(Theme.fg2).lineLimit(1)
            FlowLayout(spacing: 12 * u) {
                ForEach(Array(model.tabs.enumerated()), id: \.offset) { i, a in
                    AddonChip(addon: a, count: model.count(a), spin: model.addons.count > 1, on: model.only == a.name && model.addons.count > 1,
                              focused: model.zone == .chips && model.chip == i && (!PointerMode.shared.on || model.hoverChip == i), u: u)
                        .mouseMoves { phase in
                            if case .active = phase, Input.hoverLive { if model.zone != .chips { model.zone = .chips }; if model.chip != i { model.chip = i }; if model.hoverChip != i { model.hoverChip = i } }
                            else if case .ended = phase, model.hoverChip == i { model.hoverChip = nil }
                        }
                        .onTapGesture { model.toggleChip(i) }
                }
            }
            if model.askTorrents { torrentAsk(u: u) }
            if !model.unsupported.isEmpty { unsupported(u: u) }
            if model.showTemplate { templateBox(u: u) }
        }
    }

    // torrents found, never decided: what they are, then yes or no
    private func torrentAsk(u: CGFloat) -> some View {
        HStack {
            Text(Ln("%n torrent source(s) hidden", model.torrents))
                .font(Theme.text(23 * u, .semibold)).foregroundStyle(Theme.fg2).lineLimit(1)
            Spacer()
            GlassButton(text: L("Torrents?"), focused: model.zone == .torrents, u: u, height: 60 * u, flat: true)
                .mouseMoves { phase in if case .active = phase, Input.hoverLive { if model.zone != .torrents { model.zone = .torrents } } }
                .onTap { model.zone = .torrents; model.askTorrentsNow(app: app) }
        }
        .frame(height: 64 * u)
    }

    // a custom manifest whose stream text noonix tv can't read
    private func unsupported(u: CGFloat) -> some View {
        HStack {
            Text(L("Unsupported formatting") + "  ·  " + model.unsupported.map(\.name).joined(separator: ", "))
                .font(Theme.text(23 * u, .semibold)).foregroundStyle(Theme.cached).lineLimit(1)
            Spacer()
            GlassButton(text: L("Advanced"), focused: model.zone == .advanced, u: u, height: 60 * u, flat: true)
                .mouseMoves { phase in if case .active = phase, Input.hoverLive { if model.zone != .advanced { model.zone = .advanced } } }
                .onTap { model.zone = .advanced; model.toggleTemplate() }
        }
        .frame(height: 64 * u)
    }

    // the template to paste into aiostreams > formatter > custom
    private func templateBox(u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10 * u) {
            Text(L("In AIOStreams open Formatter, choose Custom and paste these as Name and Description. Noonix TV then reads every detail exactly."))
                .font(Theme.text(20 * u)).foregroundStyle(Theme.fg2)
                .fixedSize(horizontal: false, vertical: true)
            Text(model.template.map { $0.name + "\n" + $0.description } ?? "…")
                .font(.system(size: 17 * u, design: .monospaced)).foregroundStyle(Theme.fg)
                .lineLimit(6)
        }
        .padding(24 * u)
        .padding(.bottom, 96 * u - 24 * u)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 24 * u).fill(Color.black.opacity(0.35)) }
        .overlay(alignment: .bottomTrailing) {
            // apple tv: nothing to copy to, the text is there to read
            if !Platform.tv {
                GlassButton(text: model.copied ? L("Copied") : L("Copy"), icon: "doc.on.doc", focused: model.zone == .copy, u: u, height: 56 * u, flat: true)
                    .padding(18 * u)
                    .mouseMoves { phase in if case .active = phase, Input.hoverLive { if model.zone != .copy { model.zone = .copy } } }
                    .onTap { model.zone = .copy; model.copyTemplate() }
            }
        }
    }

    private var title: String {
        let t = model.target
        guard let s = t.season, let e = t.episode else { return t.title }
        return "\(t.title)  ·  S\(s) · E\(e)"
    }

    @ViewBuilder private func list(u: CGFloat) -> some View {
        let shown = model.shown
        if shown.isEmpty && !model.done {
            // nothing in yet: the rows' places (qml Sources)
            GeometryReader { g in
                VStack(alignment: .leading, spacing: 10 * u) {
                    ForEach(0..<max(1, min(6, Int(g.size.height / ((app.upright ? 178 : 126) * u)))), id: \.self) { i in
                        HStack(spacing: 26 * u) {
                            RoundedRectangle(cornerRadius: 10 * u).fill(Theme.skeleton).frame(width: 78 * u, height: 34 * u).skeletonWait()
                                .frame(width: 104 * u, alignment: .leading)
                            VStack(alignment: .leading, spacing: 12 * u) {
                                Capsule().fill(Theme.skeleton).frame(width: (g.size.width - 260 * u) * 0.62, height: 22 * u).skeletonWait()
                                Capsule().fill(Theme.skeleton).frame(width: (g.size.width - 260 * u) * 0.34, height: 16 * u).skeletonWait()
                            }
                        }
                        .padding(.leading, 54 * u)
                        .frame(height: (app.upright ? 168 : 116) * u)
                        .opacity(1 - Double(i) * 0.14)
                    }
                }
                .padding(.top, 8 * u)
            }
            .transition(.opacity)
            .allowsHitTesting(false)
        } else {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 10 * u) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, s in
                        SourceRow(s: s, focused: model.zone == .list && model.index == i, u: u, up: app.upright)
                            .contentShape(.rect)
                            .mouseMoves { phase in
                                if case .active = phase, Input.hoverLive { if model.zone != .list { model.zone = .list }; if model.index != i { model.index = i } }
                            }
                            .onTap {
                                if let pick = model.pick(i) { app.sources = nil; app.play(model.target, stream: pick) }
                            }
                            .contextMenu {
                                Button(L("Open in Another Player")) {
                                    if let raw = s.url, let url = URL(string: raw) { HandOff.open(url) }
                                }
                            }
                            .transition(.opacity)
                    }
                    footer(u: u)
                }
                // the focused line's lift stays inside the scroll view
                .padding(.top, 8 * u)
                .padding(.bottom, 30 * u)
            }
            .scrollIndicators(.hidden)
            .onChange(of: model.index) { _, i in
                guard !Input.pointerHolds, let id = model.shown[safe: i]?.id else { return }
                withAnimation(.easeOut(duration: 0.26)) { proxy.scrollTo(id, anchor: UnitPoint(x: 0, y: 0.4)) }
            }
            // a list of its own per tab: rows added above would keep the old scroll position
            .id(model.only)
            .transition(.opacity)
        }
        }
    }

    private func footer(u: CGFloat) -> some View {
        let text: String = {
            if !model.done { return L("Looking for more sources") }
            if model.streams.isEmpty && model.addons.isEmpty { return Platform.tv ? L("Nothing here yet: add a network share or a source in Settings › Sources") : L("Nothing here yet: add a video folder or a source in Settings › Sources") }
            if model.streams.isEmpty && model.torrents == 0 { return L("No sources found") }
            var t = L("%1 shown", model.shown.count)
            func add(_ s: String) { t += "  ·  " + s }
            if model.filteredOut > 0, model.only.isEmpty { add(L("%1 filtered out (lower ranked, cam, 3D, too big or your hidden patterns)", model.filteredOut)) }
            if model.torrents > 0, model.torrentsAllowed == false { add(L("%1 torrents (off in Settings › Sources)", model.torrents)) }
            return t
        }()
        return HStack(spacing: 14 * u) {
            if !model.done { Spinner(size: 24 * u, color: Theme.fg3) }
            Text(text).font(Theme.text(20 * u)).foregroundStyle(Theme.fg3)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 80 * u)
    }
}

/// one addon: answering / count / error
private struct AddonChip: View {
    let addon: AddonState
    let count: Int
    let spin: Bool
    let on: Bool
    let focused: Bool
    let u: CGFloat

    var body: some View {
        HStack(spacing: 10 * u) {
            Text((addon.id == -1 ? L("All") : UILang.addonName(addon.name)) + (addon.state == "loading" ? "" : "  " + (addon.state == "error" ? L("no answer") : String(count))))
                .font(Theme.text(20 * u, .medium))
                .lineLimit(1)
                // a very long addon name stays inside the sheet
                .frame(maxWidth: 760 * u)
                .foregroundStyle(focused ? Theme.focusFg : on ? Theme.fg : Theme.fg2)
            if addon.state == "loading" && spin { Spinner(size: 20 * u, color: focused ? Theme.focusFg : Theme.fg2) }
        }
        .padding(.horizontal, 16 * u)
        .frame(height: 44 * u)
        .background {
            Capsule().fill(focused ? Color.white : on ? Color.white.opacity(0.32)
                           : addon.state == "error" ? Color(red: 1, green: 0.3, blue: 0.35).opacity(0.22) : Color.white.opacity(0.1))
        }
        .overlay { if on && !focused { Capsule().stroke(.white, lineWidth: 2 * u) } }
        .scaleEffect(focused ? 1.06 : 1)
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

/// one source: resolution + hdr badges, the release name, its details, service and cache state
struct SourceRow: View {
    let s: Source
    let focused: Bool
    /// a finger down on it (reset when a scroll takes the touch)
    @State private var box = PressRect()
    private var down: Bool { box.down }
    @State private var over = false
    /// a finger sees no focus, only the press (qml foc); the mouse only while it's on it
    private var lit: Bool { Theme.touch ? down : Theme.lit(focused, over) }
    let u: CGFloat
    var up = false

    private var hdr: [String] { s.hdr.filter { $0 != "SDR" } }
    private var badges: some View {
        HStack(spacing: 8 * u) {
            Badge(text: s.label, strong: true, onLight: false, tint: .white, u: u)
            ForEach(hdr, id: \.self) { Badge(text: $0, strong: false, onLight: false, tint: .white, u: u) }
        }
        .fixedSize()
    }

    var body: some View {
        Group {
            if up {
                // upright: what it is and where from on one line, its name under it
                VStack(alignment: .leading, spacing: 10 * u) {
                    HStack(spacing: 12 * u) { badges; Spacer(minLength: 8 * u); marks }
                    names
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                wide
            }
        }
        .padding(.horizontal, 26 * u)
        .frame(height: (up ? 168 : 116) * u)
        .rowGlass(lit, radius: 28 * u)   // + 28 = the panel's 56
        .scaleEffect(lit ? (Theme.touch ? 0.98 : 1.02) : 1)
        .animation(Theme.lift, value: lit)
        .contentShape(.rect)
        .hover { over = $0 }
        .padding(.horizontal, (up ? 20 : 28) * u)
        #if !os(macOS)
        .pressBox(box)
        #endif
    }

    private var wide: some View {
        HStack(spacing: 16 * u) {
            badges
            // three marks keep the column, fewer leave their room to the title
            .frame(minWidth: (hdr.count >= 2 ? 210 : 104) * u, alignment: .leading)
            names
            Spacer(minLength: 16 * u)
            marks
        }
    }

    private var names: some View {
            VStack(alignment: .leading, spacing: 6 * u) {
                Text(s.filename ?? s.title)
                    .font(Theme.text(23 * u, .medium))
                    .foregroundStyle(Theme.fg)
                    .lineLimit(1)
                    .truncationMode(.middle)
                // too long for the row: reads through once it's the selected one
                Marquee(text: s.detailLine, font: Theme.text(20 * u), active: lit, u: u)
                    .foregroundStyle(lit ? Theme.fg2 : Theme.fg3)
            }
    }

    private var marks: some View {
            HStack(spacing: 8 * u) {
                // may stutter here (above the picture quality level, few people sharing)
                if let w = s.warn {
                    Text(w == "level" ? L("May not play smoothly here") : w == "seeders" ? L("Few people sharing") : "")
                        .font(Theme.text(19 * u, .semibold))
                        .foregroundStyle(Color(red: 1, green: 0xB3 / 255, blue: 0x40 / 255))
                }
                // a torrent: how many people share it, when the addon says
                if let p = s.packed {
                    Text(p.kind == "nzb" ? L("Usenet") : p.kind.uppercased())
                        .font(Theme.text(20 * u, .semibold)).foregroundStyle(lit ? Theme.fg : Theme.fg2)
                } else if s.url == nil {
                    Text(s.seeders.map { L("%1 sharing", "\($0)") } ?? L("Torrent"))
                        .font(Theme.text(20 * u, .semibold)).foregroundStyle(lit ? Theme.fg : Theme.fg2)
                }
                if let svc = s.service {
                    Text(svc).font(Theme.text(20 * u, .bold)).foregroundStyle(lit ? Theme.fg : Theme.fg2)
                }
                if let c = s.cached {
                    Image(systemName: c ? "bolt.fill" : "hourglass")
                        .font(.system(size: 22 * u, weight: .semibold))
                        .foregroundStyle(c ? Theme.cached : (lit ? Theme.fg2 : Theme.fg3))
                        .frame(width: 30 * u, height: 30 * u)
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
    /// a key went up to the back button
    var onBack = false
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
                Text(model.status).font(Theme.display(29 * u, .semibold)).foregroundStyle(Theme.fg)
                if !model.detail.isEmpty {
                    Text(model.detail).font(Theme.text(23 * u, .medium)).foregroundStyle(Theme.fg2).lineLimit(1)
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
                GlassButton(text: L("Play in %1", Quality.name(l)), primary: Theme.touch, focused: !model.onBack, u: u)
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
