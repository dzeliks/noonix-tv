import SwiftUI

/// nothing in a page or a list (qml Empty): three blank covers with its sign on the middle one, a line of what
/// goes here and maybe the button that starts it. comes in softly
struct Empty: View {
    @Environment(AppModel.self) private var app
    let symbol: String
    let title: String
    var detail = ""
    var action = ""
    /// the keys are on its button
    var focused = false
    var width: CGFloat = .infinity
    var acted: () -> Void = {}
    @State private var shown = false

    static func scale(_ app: AppModel) -> CGFloat { app.upright ? 1 : max(1.5 * app.u, Platform.phone ? 0.8 : 0) }

    var body: some View {
        let u = app.u, s = Self.scale(app), up = app.upright
        VStack(spacing: 7 * s) {
            ZStack {
                ForEach([-1, 1], id: \.self) { side in
                    // fading out to the side
                    RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.09)], startPoint: side < 0 ? .leading : .trailing,
                                             endPoint: side < 0 ? .trailing : .leading))
                        .frame(width: 48 * s, height: 72 * s)
                        .offset(x: CGFloat(side) * 61 * s)
                }
                RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                    .fill(.white.opacity(0.11))
                    .strokeBorder(.white.opacity(0.16), lineWidth: max(1, s))
                    .frame(width: 58 * s, height: 87 * s)
                Image(systemName: symbol).font(.system(size: 23 * s, weight: .medium)).foregroundStyle(Theme.fg)
            }
            .frame(height: 96 * s)
            .accessibilityHidden(true)
            Text(title).font(up ? .system(size: 20, weight: .semibold) : Theme.display(34 * u, .semibold)).foregroundStyle(Theme.fg)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true).padding(.top, 5 * s)
            if !detail.isEmpty {
                Text(detail).font(up ? .system(size: 15) : Theme.text(25 * u)).foregroundStyle(Theme.fg2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !action.isEmpty {
                if up {
                    Button(action: acted) {
                        Text(action).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.fg).padding(.horizontal, 22).frame(height: 46)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .nxGlass(.tinted(.white.opacity(0.14)), in: .capsule, interactive: true)
                    .padding(.top, 9)
                } else {
                    GlassButton(text: action, focused: focused, u: u).onTap(perform: acted).padding(.top, 9 * s)
                }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: min(width, (up ? 330 : 430) * s))
        .opacity(shown ? 1 : 0)
        .offset(y: shown ? 0 : 10 * s)
        .onAppear { withAnimation(.easeOut(duration: 0.38)) { shown = true } }
    }
}
