#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// back at the top of the app: leave noonix tv? (qml ExitPrompt: stay is focused, so a stray
/// back is harmless). choice 0 = exit, 1 = stay
struct ExitPromptView: View {
    @Environment(AppModel.self) private var app
    let choice: Int
    @State private var shown = false

    var body: some View {
        let u = app.u
        ZStack {
            Rectangle().fill(.ultraThinMaterial).overlay { Color.black.opacity(0.74) }
                .ignoresSafeArea()
                .onTapGesture { app.exitChoice = nil }
            VStack(spacing: 56 * u) {
                Text(L("Exit Noonix TV?"))
                    .font(Theme.display(64 * u, .bold))
                    .foregroundStyle(Theme.fg)
                HStack(spacing: 28 * u) {
                    ForEach(Array([L("Exit"), L("Stay")].enumerated()), id: \.offset) { i, t in
                        GlassButton(text: t, focused: choice == i, u: u, flat: true, width: 300 * u)
                            .mouseMoves { phase in if case .active = phase, Input.hoverLive { if app.exitChoice != i { app.exitChoice = i } } }
                            .onTap { i == 0 ? Platform.quit() : (app.exitChoice = nil) }
                    }
                }
            }
            .scaleEffect(shown ? 1 : 0.96)
        }
        .onAppear { withAnimation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.22)) { shown = true } }
    }
}

extension AppModel {
    func exitKey(_ k: Key) {
        switch k {
        case .left: exitChoice = 0
        case .right: exitChoice = 1
        case .ok: if exitChoice == 0 { Platform.quit() } else { exitChoice = nil }
        case .back: exitChoice = nil
        default: break
        }
    }
}

/// the db file didn't open (qml DataError): the core runs on an empty one in memory and keeps
/// nothing, so this instead of everything else
struct DataErrorView: View {
    @Environment(AppModel.self) private var app
    let error: String

    var body: some View {
        let u = app.u
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                Text(L("Noonix TV can't open its data"))
                    .font(Theme.display(64 * u, .bold))
                    .foregroundStyle(Theme.fg)
                    .multilineTextAlignment(.center)
                Text(L("Your profiles and settings are still on this device, they just couldn't be read. Close Noonix TV and open it again. If this comes back, the storage may be full or the file damaged."))
                    .font(Theme.text(28 * u))
                    .foregroundStyle(Theme.fg2)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4 * u)
                    .frame(maxWidth: 900 * u)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 26 * u)
                Text(error)
                    .font(Theme.text(22 * u))
                    .foregroundStyle(Theme.fg3)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 900 * u)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 22 * u)
                // ios apps don't quit themselves
                if Platform.canQuit {
                    GlassButton(text: L("Close"), primary: true, focused: true, u: u, flat: true, width: 300 * u)
                        .onTap { Platform.quit() }
                        .padding(.top, 56 * u)
                }
            }
            .padding(.leading, Theme.plainMargin(u)).padding(.trailing, Theme.rightMargin(u))
        }
    }
}

/// a yes / no question over everything (qml Confirm): a card with its picture, the title, what happens, two buttons.
/// cancel has the focus, so a stray ok or back is harmless
@MainActor @Observable
final class ConfirmModel {
    let title: String
    let detail: String
    /// over the title (nil: none)
    let symbol: String?
    /// a finger sees that one white (the keys start on cancel either way)
    let suggestYes: Bool
    /// the buttons are one over the other: up and down go between them
    @ObservationIgnored var stacked = false
    let ok: String
    let cancel: String
    let yes: () -> Void
    /// cancel, back or a tap outside
    let no: (() -> Void)?
    var answered = false
    var choice = 1          // 0 yes, 1 cancel

    init(title: String, detail: String, symbol: String? = nil, suggestYes: Bool = false, ok: String, cancel: String = L("Cancel"), yes: @escaping () -> Void, no: (() -> Void)? = nil) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.suggestYes = suggestYes
        self.ok = ok
        self.cancel = cancel
        self.yes = yes
        self.no = no
    }
}

struct ConfirmView: View {
    @Environment(AppModel.self) private var app
    let model: ConfirmModel
    @State private var shown = false

    var body: some View {
        let u = app.u
        let W = app.fit(820), pad = (app.short && !app.upright ? 40 : 56) * u, inner = W - 2 * pad
        let one = model.ok.isEmpty, gap = 20 * u
        // side by side, or one over the other where they don't fit (the one that's suggested on top)
        let long = Self.width(model.ok, model.cancel, 27 * u) + 56 * u
        let stacked = !one && long > (inner - gap) / 2
        let _ = model.stacked = stacked
        ZStack {
            Rectangle().fill(.ultraThinMaterial).overlay { Color.black.opacity(0.5) }
                .ignoresSafeArea()
                .onTapGesture { app.confirm = nil }
            VStack(spacing: 0) {
                if let sym = model.symbol {
                    Image(systemName: sym).font(.system(size: 38 * u, weight: .medium)).foregroundStyle(Theme.fg)
                        .frame(width: 88 * u, height: 88 * u)
                        .background { Circle().fill(.white.opacity(0.12)) }
                        .padding(.bottom, 26 * u)
                }
                Text(model.title)
                    .font(Theme.display(40 * u, .bold)).foregroundStyle(Theme.fg)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.detail.isEmpty {
                    Text(model.detail)
                        .font(Theme.text(26 * u)).foregroundStyle(Theme.fg2)
                        .lineSpacing(4 * u)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 16 * u)
                }
                let row = stacked ? AnyLayout(VStackLayout(spacing: 16 * u)) : AnyLayout(HStackLayout(spacing: gap))
                row {
                    if stacked { button(model.suggestYes ? 0 : 1, inner, u); button(model.suggestYes ? 1 : 0, inner, u) } else {
                        // no ok text: a notice with one button
                        if !one { button(0, (inner - gap) / 2, u) }
                        button(1, one ? inner : (inner - gap) / 2, u)
                    }
                }
                .padding(.top, 44 * u)
            }
            .multilineTextAlignment(.center)
            .padding(pad)
            .frame(width: W)
            .panelGlass(56 * u, u: u)
            .contentShape(.rect(cornerRadius: 56 * u))
            // beside a button isn't outside
            .onTapGesture {}
            .scaleEffect(shown ? 1 : 0.96)
        }
        .onAppear { withAnimation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.22)) { shown = true } }
    }

    private func button(_ i: Int, _ w: CGFloat, _ u: CGFloat) -> some View {
        GlassButton(text: i == 0 ? model.ok : model.cancel, primary: (i == 0) == model.suggestYes, focused: model.choice == i, u: u, flat: true, width: w)
            .mouseMoves { phase in if case .active = phase, Input.hoverLive { if model.choice != i { model.choice = i } } }
            .onTap { i == 0 ? app.confirmYes() : (app.confirm = nil) }
    }

    /// the longer label as the button draws it
    private static func width(_ a: String, _ b: String, _ size: CGFloat) -> CGFloat {
        #if os(macOS)
        let font = NSFont.systemFont(ofSize: Theme.fs(size), weight: .semibold)
        #else
        let font = UIFont.systemFont(ofSize: Theme.fs(size), weight: .semibold)
        #endif
        return [a, b].map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
    }
}

extension AppModel {
    func confirmKey(_ k: Key) {
        guard let c = confirm else { return }
        switch k {
        case .left: if !c.ok.isEmpty { c.choice = 0 }
        case .right: c.choice = 1
        case .down: if c.stacked { c.choice = c.suggestYes ? 1 : 0 }
        case .up: if c.stacked { c.choice = c.suggestYes ? 0 : 1 }
        case .ok: if c.choice == 0 { confirmYes() } else { confirm = nil }
        case .back: confirm = nil
        default: break
        }
    }

    func confirmYes() {
        let f = confirm?.yes
        confirm?.answered = true
        confirm = nil
        f?()
    }
}
