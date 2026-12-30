#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// a sheet over everything, the look of a question (qml CardSheet, ConfirmView): the app dark and frosted behind it,
/// a card with its picture, the title, a line about it, then what's in it
struct CardSheet<Head: View, Content: View>: View {
    @Environment(AppModel.self) private var app
    var symbol: String?
    let title: String
    var detail = ""
    let outside: () -> Void
    /// in the picture's place (a profile's face)
    @ViewBuilder var head: Head
    /// given the card's inner width
    @ViewBuilder let content: (CGFloat) -> Content
    @State private var shown = false
    @State private var cardH: CGFloat = 0

    var body: some View {
        let u = app.u
        let flat = app.short && !app.upright
        let W = app.fit(flat ? 1240 : 880), pad = (app.short ? 40 : 56) * u, inner = W - 2 * pad
        // a long one on a small screen: smaller, never cut off
        let k = cardH > 0 ? min(1, (app.size.height - Theme.safeTop - 40 * u) / cardH) : 1
        ZStack {
            Rectangle().fill(.ultraThinMaterial).overlay { Color.black.opacity(0.5) }
                .ignoresSafeArea()
                .onTapGesture(perform: outside)
            VStack(spacing: 0) {
                if Head.self != EmptyView.self {
                    head.padding(.bottom, 26 * u)
                } else if let symbol {
                    CardSymbol(name: symbol, u: u).padding(.bottom, 26 * u)
                }
                Text(title)
                    .font(Theme.display(40 * u, .bold)).foregroundStyle(Theme.fg)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if !detail.isEmpty {
                    Text(detail)
                        .font(Theme.text(26 * u)).foregroundStyle(Theme.fg2)
                        .lineSpacing(3 * u).lineLimit(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14 * u)
                }
                VStack(spacing: 24 * u) { content(inner) }
                    .padding(.top, 30 * u)
            }
            .multilineTextAlignment(.center)
            .frame(width: inner)
            .padding(pad)
            .panelGlass(56 * u, u: u)
            .contentShape(.rect(cornerRadius: 56 * u))
            // beside a button isn't outside
            .onTapGesture {}
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardH = $0 }
            .fixedSize()
            .scaleEffect(k * (shown ? 1 : 0.96))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { withAnimation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.22)) { shown = true } }
    }
}

extension CardSheet where Head == EmptyView {
    init(symbol: String?, title: String, detail: String = "", outside: @escaping () -> Void, @ViewBuilder content: @escaping (CGFloat) -> Content) {
        self.init(symbol: symbol, title: title, detail: detail, outside: outside, head: { EmptyView() }, content: content)
    }
}

/// a card's icon in its circle
struct CardSymbol: View {
    let name: String
    let u: CGFloat
    var body: some View {
        Image(systemName: name).font(.system(size: 38 * u, weight: .medium)).foregroundStyle(Theme.fg)
            .frame(width: 88 * u, height: 88 * u)
            .background { Circle().fill(.white.opacity(0.12)) }
    }
}

/// a line a card says, with its icon
struct CardFact {
    let symbol: String
    let text: String
    var warn = false
    init(_ symbol: String, _ text: String, warn: Bool = false) { self.symbol = symbol; self.text = text; self.warn = warn }
}

struct CardFacts: View {
    let facts: [CardFact]
    let u: CGFloat
    private let amber = Color(red: 1, green: 0xB3 / 255, blue: 0x40 / 255)

    var body: some View {
        if !facts.isEmpty {
            VStack(alignment: .leading, spacing: 20 * u) {
                ForEach(Array(facts.enumerated()), id: \.offset) { _, f in
                    HStack(alignment: .firstTextBaseline, spacing: 20 * u) {
                        Image(systemName: f.symbol).font(.system(size: 25 * u, weight: .medium))
                            .foregroundStyle(f.warn ? amber : Theme.fg2)
                            .frame(width: 34 * u)
                        Text(f.text).font(Theme.text(25 * u)).foregroundStyle(f.warn ? amber : Theme.fg)
                            .lineLimit(12)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(28 * u)
            .background { RoundedRectangle(cornerRadius: 34 * u, style: .continuous).fill(.white.opacity(0.06)) }
        }
    }
}

/// a small line under what a card says
struct CardNote: View {
    let text: String
    let u: CGFloat
    var body: some View {
        Text(text).font(Theme.text(22 * u)).foregroundStyle(Theme.fg3).fixedSize(horizontal: false, vertical: true)
    }
}

/// where the keys are on a card's buttons: two in a row, or one under the other
@MainActor @Observable
final class CardPlace {
    var at = 0
    @ObservationIgnored var stacked = false

    /// the keys start on the one that stands out
    func start(_ buttons: [(text: String, act: String, primary: Bool)]) { at = buttons.firstIndex { $0.primary } ?? 0 }

    /// false: nothing there that way
    func move(_ k: Key, _ count: Int) -> Bool {
        var n = at
        switch k {
        case .left: n -= 1
        case .right: n += 1
        case .up: n -= stacked ? 1 : 2
        case .down:
            n += stacked ? 1 : 2
            // down onto one alone in the last row
            if !stacked, n == count, at / 2 < (count + 1) / 2 - 1 { n = count - 1 }
        default: return false
        }
        guard n >= 0, n < count else { return false }
        at = n
        return true
    }
}

/// a card's buttons, as wide as it is: two in a row (one alone takes it all), or one under the other where the words
/// don't fit
struct CardButtons: View {
    let buttons: [(text: String, act: String, primary: Bool)]
    let place: CardPlace
    /// the card's focus is on them
    var lit = true
    /// the act that's on its way
    var busy: String?
    let width: CGFloat
    let u: CGFloat
    var pointed: () -> Void = {}
    let picked: (String) -> Void

    var body: some View {
        let gap = 18 * u
        let stacked = buttons.count > 1 && Self.widest(buttons.map(\.text), 27 * u) + 64 * u > (width - gap) / 2
        let _ = place.stacked = stacked
        let per = stacked ? 1 : 2
        VStack(spacing: gap) {
            ForEach(0..<(buttons.count + per - 1) / per, id: \.self) { r in
                let row = Array(buttons.indices.dropFirst(r * per).prefix(per))
                HStack(spacing: gap) {
                    ForEach(row, id: \.self) { i in
                        let b = buttons[i]
                        GlassButton(text: b.text, primary: b.primary, focused: lit && place.at == i, u: u, flat: true,
                                    width: row.count == 1 ? width : (width - gap) / 2, loading: busy == b.act)
                            .opacity(busy != nil && busy != b.act ? 0.5 : 1)
                            .mouseMoves { phase in if case .active = phase, Input.hoverLive { if place.at != i { place.at = i }; pointed() } }
                            .onTap { picked(b.act) }
                    }
                }
            }
        }
    }

    /// the longest label as the button draws it
    static func widest(_ words: [String], _ size: CGFloat) -> CGFloat {
        #if os(macOS)
        let font = NSFont.systemFont(ofSize: Theme.fs(size), weight: .semibold)
        #else
        let font = UIFont.systemFont(ofSize: Theme.fs(size), weight: .semibold)
        #endif
        return words.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
    }
}
