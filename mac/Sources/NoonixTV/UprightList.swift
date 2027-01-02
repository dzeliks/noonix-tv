import SwiftUI

/// a row of home, movies or shows opened as a list (upright)
@MainActor @Observable
final class ListedModel {
    let row: RowModel
    /// the covers in view and the name, where the row had them
    @ObservationIgnored let from: [String: CGRect]
    @ObservationIgnored let title: CGRect
    /// 0 in the row, 1 the list
    var out: CGFloat = 0
    /// they go back to the row (the list at its top). scrolled on, it slides out to the right like a page
    var flies = true
    var closing = false
    static let spring = Animation.spring(response: 0.46, dampingFraction: 0.88)

    init(_ r: RowModel) { row = r; from = r.places; title = r.titlePlace }

    func close(app: AppModel) {
        guard !closing else { return }
        closing = true
        Frames.shared.boost()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.95), completionCriteria: .logicallyComplete) { out = 0; app.layerDrag = 0 } completion: {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { if app.listed === self { app.listed = nil } }
        }
    }
}

#if os(iOS)
/// the list: a cover on the left, its lines beside it, like the episodes of a show. it grows out of the row:
/// the covers that were in view go to their places in the list, the rest comes in under them
struct UprightList: View {
    @Environment(AppModel.self) private var app
    let model: ListedModel

    var body: some View {
        let W = app.size.width
        let k = model.out * (1 - min(1, app.layerDrag / max(1, W)))
        let flies = model.flies
        ZStack {
            Wallpaper().ignoresSafeArea().opacity(flies ? min(1, k * 1.25) : 1)
            Lines(model: model, k: flies ? k : 1, flies: flies)
        }
        .offset(x: flies ? 0 : (1 - k) * W)
        .allowsHitTesting(!model.closing)
    }

    private struct Lines: View {
        @Environment(AppModel.self) private var app
        let model: ListedModel
        let k: CGFloat
        let flies: Bool
        var body: some View {
            let row = model.row, top = max(Theme.safeTop, 20)
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(row.items.enumerated()), id: \.element.id) { i, it in
                        UprightListRow(item: it, row: row, from: flies ? model.from[it.id] : nil, k: k)
                            // the ones that were in the row over the others
                            .zIndex(model.from[it.id] == nil ? 0 : Double(100 - i))
                            .onAppear { if i >= row.items.count - 6 { row.loadMore() } }
                    }
                }
                .padding(.horizontal, Upright.margin)
                .padding(.vertical, 12)
                .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < -40 } action: { on in
                    // where it is decides how it leaves, not while it's on its way
                    if !model.closing, model.out == 1, app.layerDrag == 0 { model.flies = !on }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .safeAreaPadding(.top, top + 52)
            .safeAreaPadding(.bottom, 64 + max(Theme.safeBottom, 12))
        }
    }
}

struct UprightListRow: View {
    @Environment(AppModel.self) private var app
    let item: Item
    let row: RowModel
    /// where its cover was in the row (nil: it wasn't in view)
    let from: CGRect?
    let k: CGFloat
    @State private var place = PressRect()
    @State private var down = false

    var body: some View {
        let episode = item.kind == "episode"
        let title = (episode ? item.showTitle ?? item.title : item.title) ?? ""
        let facts = [item.year.map(String.init), item.runtime.flatMap { $0 > 0 ? Theme.runtime($0) : nil },
                     item.rating.flatMap { $0 > 0 ? "★ " + String(format: "%.1f", $0) : nil }].compactMap { $0 }
        let removal = Rails.undoable.contains(row.id) ? app.removal(item) : nil
        HStack(alignment: .top, spacing: 14) {
            ZStack(alignment: .bottom) {
                // the row's own size: nothing decodes again on the way
                Art(url: item.poster, radius: 10, px: 700, placeholder: title, u: 0.4)
                    .padding(removal == nil ? 0 : 7)
                    .opacity(removal == nil ? 1 : 0.55)
                    .frame(width: 88, height: 132)
                if let removal {
                    UndoFace(removal: removal, radius: 10, u: 0.44, width: 88)
                        .frame(width: 88, height: 132)
                        .transition(.opacity)
                }
                if removal == nil, let p = item.progress, p > 0.01, p < 0.97 {
                    Capsule().fill(.white.opacity(0.28)).frame(height: 3)
                        .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(.white).frame(width: g.size.width * p) } }
                        .padding(7)
                }
            }
            .frame(width: 88, height: 132)
            .animation(.easeInOut(duration: 0.42), value: removal == nil)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("root")) } action: { place.r = $0 }
            .visualEffect { [from, k] c, g in
                let f = g.frame(in: .global), t = from == nil ? 0 : 1 - k
                let r = from ?? f
                return c.scaleEffect(1 + (r.width / max(1, f.width) - 1) * t)
                    .offset(x: (r.midX - f.midX) * t, y: (r.midY - f.midY) * t)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.fg).lineLimit(2)
                if episode, let code = item.episodeCode {
                    Text(code + (item.episodeTitle.map { "  " + $0 } ?? "")).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.fg).lineLimit(1)
                }
                if !facts.isEmpty { Text(facts.joined(separator: "  ·  ")).font(.system(size: 13)).foregroundStyle(Theme.fg3).lineLimit(1) }
                if let o = item.overview, !o.isEmpty {
                    Text(o).font(.system(size: 13)).foregroundStyle(Theme.fg2).lineLimit(3)
                }
            }
            .padding(.top, 2)
            .opacity(from == nil ? 1 : max(0, k * 1.6 - 0.6))
            .offset(x: from == nil ? 0 : (1 - k) * 30)
            Spacer(minLength: 0)
        }
        .opacity(from == nil ? k : 1)
        .offset(y: from == nil ? (1 - k) * 80 : 0)
        .scaleEffect(down ? 0.98 : 1)
        .animation(.easeOut(duration: 0.14), value: down)
        .contentShape(.rect)
        .onTapGesture { Haptics.soft(0.5); app.activate(row, item) }
        .onLongPressGesture(minimumDuration: 0.45) {
            if removal != nil { Haptics.soft(0.5); app.undoRemoval(item) } else { app.menu = CardMenu(item: item, row: row, at: place.r) }
        } onPressingChanged: { down = $0 }
        .accessibilityAddTraits(.isButton)
    }
}
#endif
