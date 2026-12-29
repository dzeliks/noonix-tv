import SwiftUI

/// a key hint ("M  Options") in whatever was used last (qml KeyHint): the keyboard's key as a cap, or the
/// controller's own button (playstation shapes, letters, a position for one we don't know, a name for the rest)
struct KeyHint: View {
    @Environment(AppModel.self) private var app
    /// an action (Bindings.actions)
    let key: String
    /// (empty: the button alone)
    let label: String
    let u: CGFloat
    var labelSize: CGFloat = 33
    var labelColor = Color.white.opacity(0.62)
    /// touch or a phone (ios): no key to show, this says it instead (empty: no hint at all)
    var pointLabel = ""
    private var pointed: Bool { Platform.ios && (PointerMode.shared.on || Platform.phone && app.inputKind != "pad") }

    private static let remote = ["MENU": "HOLD OK", "OK": "OK", "BACK": "BACK"]

    var body: some View {
        if pointed {
            if !pointLabel.isEmpty { Text(pointLabel).font(Theme.display(labelSize * u)).foregroundStyle(labelColor) }
        } else if let b = bound {
            HStack(spacing: 14 * u) {
                if app.inputKind == "pad" { button(Bindings.shared.look(b)) } else { cap(b) }
                if !label.isEmpty { Text(label).font(Theme.display(labelSize * u)).foregroundStyle(labelColor) }
            }
        }
    }

    /// what the action is on right now (settings can move it, or leave it on nothing)
    private var bound: String? {
        if app.inputKind == "pad" { return Bindings.shared.all["pad"]?[key]?.first }
        // the siri remote has no menu key: the ok click held
        if app.inputKind == "remote" { return Self.remote[key] ?? key }
        return Bindings.shared.all["keys"]?[key]?.first
    }

    private func cap(_ t: String, line: CGFloat = 1.6, radius: CGFloat = 11) -> some View {
        Text(t)
            .font(Theme.display(24 * u, .bold)).tracking(0.8 * u)
            .foregroundStyle(Color.white.opacity(0.85))
            .lineLimit(1).fixedSize()
            // tracking also trails the last letter: the same in front keeps it in the middle
            .padding(.leading, 0.8 * u)
            .padding(.horizontal, 14 * u)
            .frame(minWidth: 46 * u)
            .frame(height: 46 * u)
            .overlay { RoundedRectangle(cornerRadius: radius * u).stroke(Color.white.opacity(0.45), lineWidth: line * u) }
    }

    @ViewBuilder private func button(_ look: Bindings.Look) -> some View {
        if case .pill(let t) = look {
            cap(t, line: 1.8, radius: 23)
        } else {
            Circle().stroke(Color.white.opacity(0.45), lineWidth: 1.8 * u)
                .frame(width: 50 * u, height: 50 * u)
                .overlay { face(look) }
                .frame(height: 46 * u)
        }
    }

    @ViewBuilder private func face(_ look: Bindings.Look) -> some View {
        switch look {
        case .shape(let s):
            Image(systemName: s).font(.system(size: 22 * u, weight: .semibold)).foregroundStyle(Color.white.opacity(0.9))
        case .letter(let t), .pill(let t):
            Text(t).font(Theme.rounded(26 * u, .bold)).foregroundStyle(Color.white.opacity(0.9))
        case .dots(let pos):
            ZStack {
                ForEach([("north", 0.5, 0.17), ("east", 0.83, 0.5), ("south", 0.5, 0.83), ("west", 0.17, 0.5)], id: \.0) { p, x, y in
                    let on = p == pos
                    Circle()
                        .fill(on ? Color.white.opacity(0.95) : .clear)
                        .overlay { Circle().stroke(Color.white.opacity(on ? 0 : 0.55), lineWidth: 1.4 * u) }
                        .frame(width: 9 * u, height: 9 * u)
                        .position(x: x * 30 * u, y: y * 30 * u)
                }
            }
            .frame(width: 30 * u, height: 30 * u)
        }
    }
}
