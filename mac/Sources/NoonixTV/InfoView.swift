import SwiftUI

/// more about a title (qml Info): the trailer, the whole story, who's in it and who made it. one column on
/// a narrow screen (the trailer first), two side by side when there's room
struct InfoView: View {
    @Environment(AppModel.self) private var app
    let model: DetailsModel
    @State private var overTrailer = false
    /// scrolled off its top: read only by the fade (TopFade), so a scroll doesn't lay the page out again
    @State private var scrolled = Scrolled()
    private static let ground = Color(red: 0.03, green: 0.03, blue: 0.05)

    private var d: Details? { model.details }

    private static func money(_ n: Double) -> String {
        if n >= 1e9 { return String(format: "$%.1f B", n / 1e9) }
        // (a short film's: thousands)
        return n >= 1e6 ? "$\(Int((n / 1e6).rounded())) M" : n >= 1e3 ? "$\(Int((n / 1e3).rounded())) K" : "$\(Int(n))"
    }

    private var facts: [(String, String)] { Self.facts(model) }
    /// who made it and the rest, label and value (an upright title page ends with them)
    static func facts(_ model: DetailsModel) -> [(String, String)] {
        guard let d = model.details else { return [] }
        var out: [(String, String)] = []
        func add(_ label: String, _ v: [String]?) { if let v, !v.isEmpty { out.append((label, v.joined(separator: ", "))) } }
        func add(_ label: String, _ v: String?) { if let v, !v.isEmpty { out.append((label, v)) } }
        if model.isMovie { add((d.directors ?? []).count > 1 ? L("Directors") : L("Director"), d.directors) } else { add(L("Created by"), d.creators) }
        add(L("Writing"), d.writers)
        if !model.isMovie { add(L("Network"), d.network) }
        add((d.studios ?? []).count > 1 ? L("Studios") : L("Studio"), d.studios)
        add((d.countries ?? []).count > 1 ? L("Countries") : L("Country"), d.countries)
        if let o = d.originalTitle, o != d.item.title { add(L("Original title"), o) }
        if !model.isMovie, let n = d.seasonCount, n > 0 {
            add(L("Seasons"), Ln("%n season(s)", n) + (d.episodeCount.map { "  ·  " + Ln("%n episode(s)", $0) } ?? ""))
        }
        if let b = d.budget, b > 0 { add(L("Budget"), money(b)) }
        if let r = d.revenue, r > 0 { add(L("Box office"), money(r)) }
        if let r = d.item.rating, r > 0 { add("TMDB", String(format: "★ %.1f", r) + (d.votes.map { "  ·  " + Ln("%n vote(s)", $0) } ?? "")) }
        return out
    }

    var body: some View {
        let u = app.u, W = app.size.width, H = app.size.height
        let margin = Theme.plainMargin(u), colW = W - margin - Theme.rightMargin(u)
        let wide = colW >= 1300 * u
        let tileW = wide ? colW * 0.46 : colW
        ZStack(alignment: .topLeading) {
            // its own ground: the title's picture faint at the top, dark under the text
            Self.ground
            Backdrop(url: d?.item.backdrop ?? model.item.backdrop)
                .frame(width: W, height: H * 0.7)
                .clipped()
                .opacity(0.22)
            LinearGradient(stops: [.init(color: Self.ground.opacity(0.55), location: 0),
                                   .init(color: Self.ground, location: 0.6)],
                           startPoint: .top, endPoint: .bottom)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 56 * u) {
                        Color.clear.frame(height: 100 * u)
                            .onGeometryChange(for: Bool.self) { $0.frame(in: .named("info")).minY < -20 * u } action: { if scrolled.on != $0 { scrolled.on = $0 } }
                        if wide {
                            HStack(alignment: .top, spacing: 64 * u) {
                                trailer(u: u, w: tileW)
                                story(u: u)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 40 * u) {
                                trailer(u: u, w: tileW)
                                story(u: u)
                            }
                        }
                        if let cast = d?.cast, !cast.isEmpty { castRow(cast, u: u, W: W, margin: margin).id("cast") }
                        if !facts.isEmpty { details(u: u, w: colW).id("facts") }
                        Color.clear.frame(height: 40 * u)
                    }
                    // the column itself is colW (the frame used to add the margin to it: past the edge on phones)
                    .frame(width: colW, alignment: .leading)
                    .padding(.leading, margin)
                    .frame(width: W, alignment: .leading)
                    .endMark()
                }
                .scrollIndicators(.hidden)
                .coordinateSpace(name: "info")
                .moreBelow(Self.ground, u: u)
                .onChange(of: model.infoZone) { _, z in
                    withAnimation(.easeOut(duration: 0.26)) {
                        switch z {
                        case .cast: proxy.scrollTo("cast", anchor: .center)
                        case .facts: proxy.scrollTo("facts", anchor: .bottom)
                        default: proxy.scrollTo("top", anchor: .top)
                        }
                    }
                }
            }
            // scrolled: the page fades out under the back button
            TopFade(scrolled: scrolled, ground: Self.ground, u: u)
            // where the title page has its own: the same size and spot, so back stays put
            RoundButton(icon: "chevron.left", u: u, size: 72,
                        lit: model.infoZone == .back && !PointerMode.shared.on) { model.closeInfo() }
                .offset(x: margin, y: WindowState.shared.belowLights(40 * u))
            #if !os(tvOS)
            if model.trailerOn, let s = d?.trailer?.url, let embed = TrailerEmbed.url(s) {
                TrailerLayer(embed: embed, u: u, margin: margin, close: { model.closeTrailer() }, ended: { model.trailerEnded() })
                    .transition(.opacity)
            }
            #endif
        }
        .frame(width: W, height: H)
        .contentShape(.rect)
    }

    private func trailer(u: CGFloat, w: CGFloat) -> some View {
        let can = model.canTrailer
        let lit = can && Theme.lit(model.infoZone == .trailer, overTrailer)
        return ZStack {
            Art(url: d?.item.backdrop ?? model.item.backdrop, radius: 30 * u, px: 1280, u: u)
            if can {
                RoundedRectangle(cornerRadius: 30 * u).fill(Color.black.opacity(0.28))
                VStack(spacing: 14 * u) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 40 * u, weight: .semibold))
                        .foregroundStyle(lit ? Theme.focusFg : .white)
                        .frame(width: 104 * u, height: 104 * u)
                        .background { Circle().fill(lit ? Color.white : Color.white.opacity(0.22)) }
                    Text(L("Trailer")).font(Theme.display(28 * u, .semibold)).foregroundStyle(.white)
                }
                if lit { RoundedRectangle(cornerRadius: 30 * u).strokeBorder(Color.white, lineWidth: 4 * u) }
            }
        }
        .frame(width: w, height: w * 9 / 16)
        .scaleEffect(lit ? 1.03 : 1)
        .animation(Theme.lift, value: lit)
        .contentShape(.rect)
        .onContinuousHover { phase in
            if case .active = phase { overTrailer = true; if can, Input.hoverLive { model.infoZone = .trailer } } else { overTrailer = false }
        }
        .onTap { if can { model.infoZone = .trailer; model.playTrailer() } }
        .id("top")
    }

    private func story(u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16 * u) {
            Text(d?.item.title ?? model.item.title ?? "")
                .font(Theme.display(56 * u, .bold)).foregroundStyle(Theme.fg)
                .fixedSize(horizontal: false, vertical: true)
            MetaLine(item: d?.item, details: d, u: u)
            if let t = d?.tagline, !t.isEmpty {
                Text(t).font(Theme.text(26 * u).italic()).foregroundStyle(Theme.fg2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(d?.item.overview ?? "")
                .font(Theme.text(27 * u)).foregroundStyle(Theme.fg)
                .lineSpacing(5 * u)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8 * u)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func castRow(_ cast: [Details.Person], u: CGFloat, W: CGFloat, margin: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 24 * u) {
            Text(L("Cast")).font(Theme.display(34 * u, .bold)).foregroundStyle(Theme.fg)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 26 * u) {
                        ForEach(Array(cast.enumerated()), id: \.offset) { i, p in
                            person(p, lit: model.infoZone == .cast && model.infoCast == i, u: u).id(i)
                        }
                    }
                    .padding(.vertical, 10 * u)
                    .padding(.trailing, margin)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .onChange(of: model.infoCast) { _, i in withAnimation(.easeOut(duration: 0.22)) { proxy.scrollTo(i, anchor: .center) } }
            }
        }
    }

    private func person(_ p: Details.Person, lit: Bool, u: CGFloat) -> some View {
        let initials = (p.name ?? "").split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined()
        return VStack(spacing: 6 * u) {
            ZStack {
                Circle().fill(Color.white.opacity(0.1))
                Text(initials).font(Theme.display(44 * u, .semibold)).foregroundStyle(Theme.fg2)
                if let photo = p.photo { Art(url: photo, radius: 75 * u, px: 300, u: u).clipShape(.circle) }
            }
            .frame(width: 150 * u, height: 150 * u)
            .overlay { if lit { Circle().strokeBorder(Color.white, lineWidth: 4 * u) } }
            .scaleEffect(lit ? 1.06 : 1)
            .animation(Theme.lift, value: lit)
            .padding(.bottom, 10 * u)
            Text(p.name ?? "").font(Theme.text(22 * u, .medium)).foregroundStyle(Theme.fg)
                .multilineTextAlignment(.center).lineLimit(2)
            Text(p.role ?? "").font(Theme.text(19 * u)).foregroundStyle(Theme.fg3)
                .multilineTextAlignment(.center).lineLimit(2)
        }
        .frame(width: 176 * u)
    }

    private func details(u: CGFloat, w: CGFloat) -> some View {
        let cols = max(1, Int((w + 48 * u) / (420 * u + 48 * u)))
        let cw = (w - CGFloat(cols - 1) * 48 * u) / CGFloat(cols)
        return VStack(alignment: .leading, spacing: 24 * u) {
            Text(L("Details")).font(Theme.display(34 * u, .bold)).foregroundStyle(Theme.fg)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(cw), spacing: 48 * u, alignment: .topLeading), count: cols),
                      alignment: .leading, spacing: 30 * u) {
                ForEach(Array(facts.enumerated()), id: \.offset) { _, f in
                    VStack(alignment: .leading, spacing: 6 * u) {
                        Text(f.0).font(Theme.text(20 * u, .medium)).foregroundStyle(Theme.fg3)
                        Text(f.1).font(Theme.text(25 * u)).foregroundStyle(Theme.fg)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: cw, alignment: .leading)
                }
            }
        }
    }
}

@MainActor @Observable final class Scrolled { var on = false }

/// the info page's top once it's scrolled: it fades out under the back button
private struct TopFade: View {
    let scrolled: Scrolled
    let ground: Color
    let u: CGFloat
    var body: some View {
        LinearGradient(stops: [.init(color: ground.opacity(0.85), location: 0), .init(color: ground.opacity(0.6), location: 0.3),
                               .init(color: ground.opacity(0.25), location: 0.62), .init(color: ground.opacity(0), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: 200 * u)
            .opacity(scrolled.on ? 1 : 0)
            .animation(.easeOut(duration: 0.2), value: scrolled.on)
            .allowsHitTesting(false)
    }
}
