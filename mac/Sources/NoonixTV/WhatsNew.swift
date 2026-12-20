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

    init(_ d: [String: Any]) { take(d) }
    init() { busy = true }

    func take(_ d: [String: Any]) {
        version = d["version"] as? String ?? ""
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
        case .ok, .back: close(app)
        default: break
        }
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
        ZStack {
            Color.black.opacity(0.4).contentShape(.rect).onTapGesture { model.close(app) }
            VStack(alignment: .leading, spacing: 0) {
                Text(model.version.isEmpty ? L("What's new") : L("What's new in %1", model.version))
                    .font(Theme.display(46 * u, .bold)).foregroundStyle(Theme.fg).lineLimit(1)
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
                    }
                    .scrollIndicators(.never)
                    .onChange(of: model.at) { withAnimation(.easeOut(duration: 0.22)) { proxy.scrollTo(model.at, anchor: .top) } }
                }
                .padding(.top, 24 * u)
                HStack {
                    Spacer()
                    GlassButton(text: L("Close"), primary: true, focused: true, u: u)
                        .onTap { model.close(app) }
                    Spacer()
                }
                .padding(.top, 30 * u)
            }
            .padding(60 * u)
            .frame(width: min(1100 * u, W - 2 * Theme.plainMargin(u)))
            .frame(maxHeight: H - max(120 * u, Theme.safeTop + Theme.safeBottom + 40))
            .fixedSize(horizontal: false, vertical: true)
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
