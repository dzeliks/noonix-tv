import SwiftUI

/// the phone turning between its two layouts (upright builds only): where every piece on screen was, then
/// each one moves from there to its place in the new layout (qml Turn, TurnMark). transforms only,
/// nothing is laid out while it moves
@MainActor
final class Turn {
    static let shared = Turn()
    private var at: [UUID: (key: String, rect: CGRect)] = [:]
    /// centres as shares of the old screen (its shape changes), sizes in points
    private var was: [String: [(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat)]] = [:]
    private var until = Date.distantPast

    /// the screen's shape is about to change
    func begin(_ old: CGSize) {
        guard old.width > 0, old.height > 0 else { return }
        was = [:]
        let screen = CGRect(origin: .zero, size: old)
        for m in at.values where m.rect.width > 0 && m.rect.intersects(screen) {
            was[m.key, default: []].append((m.rect.midX / old.width, m.rect.midY / old.height, m.rect.width, m.rect.height))
        }
        at = [:]
        until = .now + 0.6
    }

    func seen(_ id: UUID, _ key: String, _ r: CGRect) { at[id] = (key, r) }
    func gone(_ id: UUID) { at[id] = nil }

    /// where a piece new on screen comes from: its offset and scale. nil: it was in neither, or nothing turns
    func from(_ key: String, _ r: CGRect, _ size: CGSize) -> (CGSize, CGFloat)? {
        guard until > .now, r.width > 0, size.width > 0, let olds = was[key] else { return nil }
        let x = r.midX / size.width, y = r.midY / size.height
        guard let o = olds.min(by: { hypot($0.x - x, $0.y - y) < hypot($1.x - x, $1.y - y) }) else { return nil }
        let s = max(0.3, min(3, (o.w * o.h / (r.width * r.height)).squareRoot()))
        return (CGSize(width: (o.x - x) * size.width, height: (o.y - y) * size.height), s)
    }
}

private struct TurnMark: ViewModifier {
    let key: String
    @Environment(AppModel.self) private var app
    @State private var id = UUID()
    @State private var shift = CGSize.zero
    @State private var grow: CGFloat = 1
    @State private var placed = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(grow)
            .offset(shift)
            .background {
                // the place it's laid out at, not the one it's drawn at
                Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { r in
                    Turn.shared.seen(id, key, r)
                    guard !placed else { return }
                    placed = true
                    guard let (d, s) = Turn.shared.from(key, r, app.size) else { return }
                    var t = Transaction()
                    t.disablesAnimations = true
                    withTransaction(t) { shift = d; grow = s }
                    DispatchQueue.main.async { withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.45)) { shift = .zero; grow = 1 } }
                }
            }
            .onDisappear { Turn.shared.gone(id) }
    }
}

extension View {
    /// a piece both layouts have. nothing at all outside an upright build
    @ViewBuilder func turnMark(_ key: String?) -> some View {
        if Upright.on, let key { modifier(TurnMark(key: key)) } else { self }
    }
}
