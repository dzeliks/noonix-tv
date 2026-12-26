import SwiftUI

/// what's new in this version (qml WhatsNew): the release notes, once by itself after an update and from
/// settings › about any time
@MainActor @Observable
final class WhatsNewModel {
    struct Block: Identifiable {
        let id: Int
        let k: String
        let t: String
        let head: String
    }
    var version = ""
    var blocks: [Block] = []
    var error = ""
    var busy = false
    /// the block the keys scrolled to
    var at = 0
    /// 0 close, 1 never show (or show again)
    var button = 0
    /// they come up by themselves after an update
    var auto = true

    init(_ d: [String: Any]) { take(d) }
    init() { busy = true }

    func take(_ d: [String: Any]) {
        version = d["version"] as? String ?? ""
        auto = AppModel.current?.settings.appSettings["notes_auto"] as? Bool != false
        blocks = ((d["blocks"] as? [[String: Any]]) ?? []).enumerated().map { i, b in
            Block(id: i, k: b["k"] as? String ?? "p", t: b["t"] as? String ?? "", head: b["head"] as? String ?? "")
        }
        busy = false
    }

    /// from settings: fetched now (offline: what was kept, or why not)
    static func fetch() async -> [String: Any]? {
        guard let d = try? await Core.shared.raw("update.notes", [:]) else { return nil }
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }

    func key(_ k: Key, app: AppModel) {
        switch k {
        case .up: at = max(0, at - 1)
        case .down: at = min(max(0, blocks.count - 1), at + 1)
        case .left: button = 0
        case .right: button = 1
        case .ok where button == 1: never(app)
        case .ok, .back: close(app)
        default: break
        }
    }

    /// never show them after an update, or do again (settings › about has the same switch)
    func never(_ app: AppModel) {
        auto.toggle()
        let v = auto
        app.settings.appSettings["notes_auto"] = v
        Task { _ = try? await Core.shared.raw("settings.setApp", ["key": "notes_auto", "value": v]) }
        close(app)
    }

    func close(_ app: AppModel) {
        app.whatsNew = nil
        Task { _ = try? await Core.shared.raw("update.notesSeen", [:]) }
    }
}

struct WhatsNewView: View {
    @Environment(AppModel.self) private var app
    let model: WhatsNewModel

    var body: some View {
        let u = app.u
        let W = app.size.width, H = app.size.height
        let pad = (app.upright ? 44 : 60) * u
        ZStack {
            Color.black.opacity(0.5).contentShape(.rect).onTapGesture { model.close(app) }
            VStack(alignment: .leading, spacing: 0) {
                Text(model.version.isEmpty ? L("What's new") : L("What's new in %1", model.version))
                    .font(Theme.display(46 * u, .bold)).foregroundStyle(Theme.fg).lineLimit(1)
                    .padding(.horizontal, pad)
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 14 * u) {
                            if model.busy { ProgressView().tint(.white) }
                            if !model.error.isEmpty {
                                Text(model.error).font(Theme.text(26 * u)).foregroundStyle(Theme.fg2)
                            }
                            ForEach(model.blocks) { b in
                                block(b, u: u).id(b.id)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        // the list is as wide as the card, its text in line with the title
                        .padding(.horizontal, pad)
                        .padding(.vertical, 20 * u)
                        .endMark()
                    }
                    .scrollIndicators(.never)
                    .fadeEnds(u: u)
                    .onChange(of: model.at) { withAnimation(.easeOut(duration: 0.22)) { proxy.scrollTo(model.at, anchor: .top) } }
                }
                .padding(.top, 4 * u)
                HStack(spacing: 20 * u) {
                    GlassButton(text: L("Close"), primary: true, focused: model.button == 0, u: u)
                        .onTap { model.close(app) }
                    GlassButton(text: model.auto ? L("Never show") : L("Show after updates"), primary: false, focused: model.button == 1, u: u)
                        .onTap { model.never(app) }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 10 * u)
            }
            .padding(.vertical, pad)
            .frame(width: app.upright ? W - 40 : min(1000 * u, W - 2 * Theme.plainMargin(u)))
            .frame(maxHeight: H * (app.upright ? 0.74 : 0.86))
            .fixedSize(horizontal: false, vertical: true)
            // long text over whatever page is behind: more under it than a menu's glass
            .background { RoundedRectangle(cornerRadius: 52 * u, style: .continuous).fill(Dusk.deep.opacity(0.84)) }
            .panelGlass(52 * u, u: u)
            .contentShape(.rect)
            .onTapGesture {}
        }
    }

    @ViewBuilder private func block(_ b: WhatsNewModel.Block, u: CGFloat) -> some View {
        switch b.k {
        case "h":
            Text(b.t).font(Theme.display(30 * u, .bold)).foregroundStyle(Theme.fg)
                .padding(.top, b.id > 0 ? 18 * u : 0)
        case "li":
            HStack(alignment: .firstTextBaseline, spacing: 12 * u) {
                Text("•").font(Theme.text(25 * u)).foregroundStyle(Theme.fg2)
                (Text(b.head.isEmpty ? "" : b.head + " ").fontWeight(.semibold).foregroundStyle(Theme.fg) + Text(b.t).foregroundStyle(Theme.fg2))
                    .font(Theme.text(25 * u))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 6 * u)
        default:
            Text(b.t).font(Theme.text(26 * u)).foregroundStyle(Theme.fg).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// text that scrolls (qml MoreBelow): while there's more below, its last lines sink into the ground.
/// endMark() on what's inside the scroll view, moreBelow() on the scroll view
@MainActor @Observable private final class MoreMark { var end: CGFloat = 0; var room: CGFloat = 0; var on: Bool { end > room + 12 } }
extension EnvironmentValues { @Entry fileprivate var moreMark: MoreMark? = nil }
private struct EndMark: ViewModifier {
    @Environment(\.moreMark) private var mark
    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("more")).maxY.rounded() } action: { mark?.end = $0 }
    }
}
private struct MoreBelow: ViewModifier {
    let ground: Color
    let u: CGFloat
    @State private var mark = MoreMark()
    func body(content: Content) -> some View {
        content
            .coordinateSpace(name: "more")
            .environment(\.moreMark, mark)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { mark.room = $0 }
            .overlay(alignment: .bottom) { Shade(mark: mark, ground: ground).frame(height: min(110 * u, mark.room * 0.3)) }
    }
    /// its own view: a scroll moves the mark every frame, only this looks at it
    struct Shade: View {
        let mark: MoreMark
        let ground: Color
        var body: some View {
            LinearGradient(stops: [.init(color: ground.opacity(0), location: 0), .init(color: ground.opacity(0.66), location: 0.6),
                                   .init(color: ground.opacity(0.94), location: 1)], startPoint: .top, endPoint: .bottom)
                .opacity(mark.on ? 1 : 0)
                .animation(.easeOut(duration: 0.18), value: mark.on)
                .allowsHitTesting(false)
        }
    }
}
/// a list as wide as what holds it: the lines at its ends fade out instead of being cut (no box of its own)
private struct FadeEnds: ViewModifier {
    let u: CGFloat
    @State private var mark = MoreMark()
    func body(content: Content) -> some View {
        content
            .coordinateSpace(name: "more")
            .environment(\.moreMark, mark)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { mark.room = $0 }
            .mask { Ends(mark: mark, u: u) }
    }
    /// its own view: a scroll moves the mark every frame, only this looks at it
    struct Ends: View {
        let mark: MoreMark
        let u: CGFloat
        var body: some View {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 20 * u)
                Rectangle()
                LinearGradient(colors: [.black, .black.opacity(mark.on ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: min(120 * u, mark.room * 0.3))
            }
            .animation(.easeOut(duration: 0.18), value: mark.on)
        }
    }
}
extension View {
    func fadeEnds(u: CGFloat) -> some View { modifier(FadeEnds(u: u)) }
    func endMark() -> some View { modifier(EndMark()) }
    func moreBelow(_ ground: Color, u: CGFloat) -> some View { modifier(MoreBelow(ground: ground, u: u)) }
}
