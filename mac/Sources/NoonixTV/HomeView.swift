import SwiftUI

/// home / movies / shows (qml Home): the hero of the focused card over the rows in the lower 47 %;
/// the focused row sits at the top of that band, the rows above it fade behind the hero
struct RailsPage: View {
    @Environment(AppModel.self) private var app
    let rails: Rails
    /// the row at the top while the pointer moves the focus (the page doesn't scroll for the mouse)
    @State private var held: Int?

    var body: some View {
        let u = app.u, size = app.size
        let shown = rails.shown
        // short (a phone): one whole row of either kind (posters are the taller, their own room under
        // the cards included), clear of the home bar; the next row doesn't peek in
        // (the home bar sits in the room under the cards, not under that room)
        let rowsH = max(size.height * 0.47, app.short ? (31 * 1.2 + 18 + 214 * 1.5) * u + max(30 * u, Theme.safeBottom + 6 * u) : 0)
        let rowsTop = size.height - rowsH
        let gap = 8 * u
        let heights = shown.map { MediaRowView.height($0.row.style, u: u) + gap }
        let cur = min(rails.current, max(0, shown.count - 1))
        let top = min(held ?? cur, cur)
        let keyed = heights.prefix(top).reduce(0, +)
        // the wheel: hero and rows are one page. its y is read only by the ScrollShifts and the shade, so a
        // frame of scrolling doesn't lay the rows out again; free flips only when it starts and ends
        let free = rails.scroll.free
        let current = rails.focusedRow?.current
        let pageActive = !app.navFocused && !rails.onInfo && !(rails.resting && rails.roaming) && app.detailStack.isEmpty
        let infoH = (app.short ? 50 : 56) * u

        ZStack(alignment: .topLeading) {
            ScrollShift(scroll: rails.scroll, base: 0, slides: false) {
                VStack(spacing: 0) {
                    Hero(item: rails.hero, slow: rails.roaming && !rails.byHand, foot: infoH + (app.short ? 12 : 22) * u, u: u, size: size, band: max(size.height * 0.475, rowsH))
                        // the big picture opens its title (or plays on), between the bar and the rows
                        .overlay(alignment: .bottom) {
                            let top = Theme.top(app.short ? 135 : 165, u)
                            Color.clear.contentShape(.rect)
                                .frame(height: max(0, rowsTop - top))
                                .padding(.leading, Theme.margin(u))
                                .onTapGesture { openHero() }
                                .padding(.bottom, rowsH)
                                .allowsHitTesting(PointerMode.shared.on)
                        }
                        .overlay(alignment: .bottomLeading) {
                            // the shown title's page, and the dots. further down the rows the keys can't reach it
                            HStack(spacing: 26 * u) {
                                InfoButton(rails: rails, u: u, height: infoH)
                                RoamDots(clock: rails.clock, count: rails.mix.count, at: rails.mixAt, dot: max(4, 8 * u))
                                    .opacity(rails.roaming && rails.mix.count > 1 ? 1 : 0)
                                    .animation(.easeOut(duration: 0.26), value: rails.roaming)
                            }
                            .padding(.leading, Theme.margin(u))
                            .padding(.bottom, rowsH + (app.short ? 14 : 30) * u)
                            .opacity(rails.hero != nil && top == 0 ? 1 : 0)
                            .animation(.easeOut(duration: 0.2), value: top == 0)
                            .allowsHitTesting(top == 0)
                        }
                    // scrolled up, the hero's purple foot eases into the page under it instead of ending on a line
                    LinearGradient(stops: [.init(color: Dusk.deep, location: 0), .init(color: Dusk.deep.opacity(0.55), location: 0.35),
                                           .init(color: Dusk.deep.opacity(0), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(width: size.width, height: size.height * 0.6)
                        .allowsHitTesting(false)
                }
                .frame(width: size.width, height: size.height, alignment: .top)
            }

            ScrollShift(scroll: rails.scroll, base: keyed, slides: false) {
            ZStack(alignment: .topLeading) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, row in
                let y = rowsTop + heights.prefix(i).reduce(0, +)
                MediaRowView(model: row, active: pageActive && i == cur, u: u, width: size.width,
                             pick: { idx in
                                 rails.picked = idx.flatMap { row.items.indices.contains($0) ? Rails.Pick(row: row.id, item: row.items[$0].id) : nil }
                             },
                             pickedId: rails.picked.flatMap { $0.row == row.id ? $0.item : nil },
                             point: { idx in
                                 // a row behind the hero or fading out under the bar doesn't take the pointer
                                 let wheelY = rails.scroll.y
                                 guard wheelY != nil || i >= top, y - (wheelY ?? keyed) + heights[i] / 2 >= Theme.top(210, u) else { return }
                                 if app.navFocused { app.navFocused = false }
                                 rails.point(row, idx)
                             },
                             activate: { idx in
                                 if row.items.indices.contains(idx) { app.activate(row, row.items[idx]) }
                             })
                    // rows above the focus hide behind the hero: gone at once, back with a fade
                    // (only the fade: the move stays on the page's slide like every other row)
                    // (a phone: the next one starts under the home bar, it doesn't peek in)
                    .animation(i < top ? .easeOut(duration: 0.1) : .easeIn(duration: 0.45)) {
                        $0.opacity(!free && (i < top || (app.short && y - keyed >= size.height - Theme.safeBottom - 1)) ? 0 : 1)
                    }
                    // one piece: its cards don't trail its title on the way
                    .geometryGroup()
                    .offset(y: y)
            }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            }
            // scrolled: the page goes blurrier and darker all the way up, the screen's top row is black
            ScrollFade(scroll: rails.scroll, u: u, width: size.width)
            // the rows before the page has them: placeholders where they'll be
            if !rails.known {
                ForEach(Array(Rails.placeholders.enumerated()), id: \.offset) { i, row in
                    MediaRowView(model: row, active: false, u: u, width: size.width, point: { _ in }, activate: { _ in })
                        .offset(y: rowsTop + Rails.placeholders.prefix(i).map { MediaRowView.height($0.row.style, u: u) + gap }.reduce(0, +))
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        .background { Roamer(rails: rails) }
        .animation(Theme.slide, value: top)
        .onChange(of: rails.current) { old, new in
            held = Input.pointerHolds ? min(held ?? old, new) : nil
            // keys on the scrolled page: it follows, at the top row it's the tv's page again
            if !Input.pointing { rails.scroll.reveal(new) }
        }
        .onChange(of: PointerMode.shared.on) { _, on in if !on { held = nil } }
        .onChange(of: current?.id) { aheadOfFocus() }
        // back online: the rows that didn't come
        .onChange(of: Net.shared.online) { _, on in
            if on { Task { await rails.loadMix() } }
            if on { for r in rails.rows where !r.loaded { Task { await r.load(); rails.keepFocus() } } }
        }
        .onAppear { aheadOfFocus() }
        .onChange(of: heights, initial: true) { _, hs in
            var tops: [CGFloat] = [], y: CGFloat = 0
            for h in hs { tops.append(y); y += h }
            rails.scroll.tops = tops
            // a phone: the last row ends well clear of the home indicator
            rails.scroll.end = max(0, y + (app.short ? 56 * u + Theme.safeBottom : 0) - (size.height - rowsTop))
            rails.scroll.rowsTop = rowsTop
            rails.scroll.clearY = Theme.top(210, u)
            rails.scroll.height = size.height
        }
        .onChange(of: keyed, initial: true) { _, k in rails.scroll.start = k }
    }

    private func openHero() {
        guard !PageScroll.caught, (rails.scroll.y ?? 0) < 4, let it = rails.onScreen else { return }
        Haptics.soft()
        if let s = rails.started(it) { app.playOn(s) } else { app.open(it) }
    }

    /// details of the next 3 cards each way and of the rows around, so the hero is instant
    private func aheadOfFocus() {
        let shown = rails.shown
        guard let row = rails.focusedRow else { return }
        app.prefetch(row.current)
        for d in 1...3 {
            if row.index + d < row.items.count { app.prefetch(row.items[row.index + d]) }
            if row.index - d >= 0 { app.prefetch(row.items[row.index - d]) }
            for side in [-1, 1] {
                let r = rails.current + side * d
                if shown.indices.contains(r) { app.prefetch(shown[r].current) }
            }
        }
    }
}

/// runs the hero while nothing is selected (qml Home's roam): its own view, so what it watches (the mouse
/// on and off the cards) doesn't lay the page out again
private struct Roamer: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    let rails: Rails

    var body: some View {
        let here = app.page == rails.page && app.detailStack.isEmpty
        let canRest = here && app.turns && app.menu == nil && !PointerMode.shared.on && !app.navFocused && !rails.onInfo && rails.current == 0
            && !rails.scroll.free && rails.mix.count > 1 && app.pageOnTop && phase == .active
        let idle = here && app.turns && app.menu == nil
            && (!PointerMode.shared.on ? (rails.onInfo || rails.resting) && !app.navFocused : Theme.touch ? rails.picked == nil : !PointerMode.shared.onCard)
        let runs = idle && rails.roaming && rails.mix.count > 1 && !(Theme.mouse && rails.holds) && app.pageOnTop && phase == .active
        Color.clear
            .task(id: [here, idle]) {
                guard idle else { if here { rails.roaming = false }; return }
                // from one card to the next, or past the button to the bar, is no pause
                if !rails.roaming, !Theme.touch { try? await Task.sleep(for: .milliseconds(1200)) }
                if !Task.isCancelled { rails.roam() }
            }
            .task(id: runs) { if runs { await run() } }
            .task(id: [canRest ? 1 : 0, rails.keyed]) {
                guard canRest else { rails.resting = false; return }
                try? await Task.sleep(for: .seconds(30))
                if !Task.isCancelled { rails.resting = true }
            }
            // a pick ends by itself, with the page moving on, or with a key
            .task(id: rails.picked) {
                guard rails.picked != nil else { return }
                try? await Task.sleep(for: .seconds(30))
                if !Task.isCancelled { rails.picked = nil }
            }
            .onChange(of: rails.scroll.free) { _, free in if free { rails.picked = nil } }
            .onChange(of: here) { _, on in if !on { rails.picked = nil } }
            .onChange(of: PointerMode.shared.on) { _, on in if on { rails.onInfo = false } else { rails.picked = nil } }
    }

    /// the clock behind the dots. it steps: an animation would keep the screen at its full rate for as long
    /// as nobody touches anything
    private func run() async {
        let since = Date()
        var last = since, waited = 0.0, wanted: String?, asked: String?
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
            let d = min(0.25, Date().timeIntervalSince(last))
            last = Date()
            // the page is scrolled on: the hero is out of sight
            if (rails.scroll.y ?? 0) > 4 || RoamClock.paused(since: since) { continue }
            // the next one whole before its turn, at the hero's own sizes
            let next = rails.mixNext, key = AppModel.key(next)
            if let next, let key, asked != key {
                // once: a line that's down isn't asked again on every step
                if wanted != key { wanted = key; app.prefetch(next) }
                if let got = app.heroCache[key] {
                    asked = key
                    let urls = [(got.item.backdrop ?? next.backdrop, 1920), (got.item.logo, 1200)]
                    Task {
                        for (s, px) in urls { if let s, let u = URL(string: s) { _ = await ImageStore.shared.load(u, px: px) } }
                        rails.clock.ready = key
                    }
                }
            }
            if rails.clock.t < 1 { rails.clock.t = min(1, rails.clock.t + d / RoamClock.secs); continue }
            // not all here yet: a slow line gets a few seconds more
            waited += d
            if rails.clock.ready == key || waited > 5 { waited = 0; rails.go(rails.mixAt + 1) }
        }
    }
}

/// where the big picture is among the others, the current dot filling up until the next one comes
struct RoamDots: View {
    let clock: RoamClock
    let count: Int
    let at: Int
    let dot: CGFloat

    var body: some View {
        HStack(spacing: dot) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(.white.opacity(0.3))
                    .frame(width: dot * (i == at ? 7 : 1), height: dot)
                    .overlay(alignment: .leading) { if i == at { RoamFill(clock: clock, dot: dot).frame(width: dot * 7, height: dot) } }
            }
        }
        .animation(.easeOut(duration: 0.38), value: at)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#if os(macOS)
private typealias RoamHost = NSViewRepresentable
typealias RoamBase = NSView
#else
private typealias RoamHost = UIViewRepresentable
typealias RoamBase = UIView
#endif

/// the fill: a plain layer the clock moves by whole pixels
final class RoamBar: RoamBase {
    private let bar = CALayer()
    private var dot: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        #if os(macOS)
        wantsLayer = true
        layer?.addSublayer(bar)
        #else
        isUserInteractionEnabled = false
        layer.addSublayer(bar)
        #endif
    }
    required init?(coder: NSCoder) { nil }

    func set(_ color: Color, dot: CGFloat, t: Double) {
        self.dot = dot
        #if os(macOS)
        bar.backgroundColor = NSColor(color).cgColor
        #else
        bar.backgroundColor = UIColor(color).cgColor
        #endif
        place(t)
    }
    func place(_ t: Double) {
        #if os(macOS)
        let scale = window?.backingScaleFactor ?? 2
        #else
        let scale = max(1, traitCollection.displayScale)
        #endif
        let to = CGRect(x: 0, y: 0, width: (max(dot, 7 * dot * t) * scale).rounded() / scale, height: dot)
        guard bar.frame != to else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bar.frame = to
        bar.cornerRadius = dot / 2
        CATransaction.commit()
    }
    #if os(macOS)
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    #endif
}

private struct RoamFill: RoamHost {
    let clock: RoamClock
    let dot: CGFloat

    private func fresh(_ v: RoamBar) {
        clock.fills.add(v)
        v.set(Theme.accent, dot: dot, t: clock.t)
    }
    #if os(macOS)
    func makeNSView(context: Context) -> RoamBar { RoamBar(frame: .zero) }
    func updateNSView(_ v: RoamBar, context: Context) { fresh(v) }
    #else
    func makeUIView(context: Context) -> RoamBar { RoamBar(frame: .zero) }
    func updateUIView(_ v: RoamBar, context: Context) { fresh(v) }
    #endif
}

/// the page of what the hero shows (qml Home infoButton)
private struct InfoButton: View {
    @Environment(AppModel.self) private var app
    let rails: Rails
    let u: CGFloat
    let height: CGFloat

    var body: some View {
        GlassButton(text: L("Details"), icon: "info.circle", primary: true, focused: rails.onInfo && !app.navFocused, u: u * 0.8, height: height)
            .hover { rails.holds = $0 }
            // (under the title's page the mouse leaving it goes unseen)
            .onTap { rails.holds = false; if let it = rails.onScreen { app.open(it) } }
    }
}

/// scrolled: the page goes blurrier and darker all the way up, the screen's top row is black (reads y on its own)
private struct ScrollFade: View {
    let scroll: PageScroll
    let u: CGFloat
    let width: CGFloat

    var body: some View {
        let amount = min(1, max(0, (scroll.y ?? 0) / (560 * u)))
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
                .mask(LinearGradient(stops: [.init(color: .black.opacity(0.85), location: 0), .init(color: .black.opacity(0.5), location: 0.4),
                                             .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            // soft: lighter at the top, eased out (no line where it ends)
            LinearGradient(stops: [.init(color: .black.opacity(0.7), location: 0), .init(color: .black.opacity(0.45), location: 0.25),
                                   .init(color: .black.opacity(0.22), location: 0.5), .init(color: .black.opacity(0.07), location: 0.75),
                                   .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
        }
        // a phone's screen is short: the band ends higher, so a row of covers mid screen stays sharp
        .frame(width: width, height: (Platform.phone ? 220 : 340) * u)
        .opacity(amount * amount * (3 - 2 * amount))
        // nothing to draw (the material samples the page every frame otherwise)
        .opacity(amount > 0 ? 1 : 0)
        .allowsHitTesting(false)
    }
}

/// the spotlight of the focused item (qml Hero): textless backdrop, logo, meta line with "ends
/// at", the story on the right
struct Hero: View {
    @Environment(AppModel.self) private var app
    let item: Item?
    /// nobody is choosing: one title goes over into the next slowly
    var slow = false
    /// room kept under it (home's button)
    var foot: CGFloat = 0
    let u: CGFloat
    let size: CGSize
    /// the rows' share of the page (home makes it larger on a short screen)
    var band: CGFloat?

    @State private var cur: Item?
    @State private var textOpacity: Double = 1
    @State private var swap: Task<Void, Never>?

    private var details: Details? { AppModel.key(cur).flatMap { app.heroCache[$0] } }
    /// the title whose details haven't come for a while: the list's own picture then
    @State private var late: String?
    /// one picture: the list's and the details' are often two, the first gave way to the second at once
    private var wanted: String? {
        let d = AppModel.key(item).flatMap { app.heroCache[$0] }
        return d == nil && late != item?.id && item?.detailsTarget != nil ? nil : d?.item.backdrop ?? item?.backdrop
    }

    var body: some View {
        let margin = Theme.margin(u)
        let infoBottom = (band ?? size.height * 0.475) + (app.short ? 16 : 34) * u + foot
        // grid units between the top bar (with air under it) and the info's bottom: a short screen
        // gets a smaller logo and fewer lines of story instead of text running into the bar
        // (a phone's top bar is smaller than the tv's)
        let room = (size.height - infoBottom) / u - (Theme.rail ? 44 : app.short ? 135 : 165)
        // a very short screen takes a smaller logo rather than one under the bar
        let logoH = max(app.short ? 40 : 96, min(190, room - 95 - (cur?.kind == "episode" ? 45 : 0))) * u
        // the info left, the story right: each 42 %, or half the room between the margins on a narrow
        // screen (iphone duo's outer one, its island at a side) so they never run into each other
        let col = min(size.width * 0.42, (size.width - margin - Theme.rightMargin(u) - 40 * u) / 2)
        ZStack(alignment: .bottomLeading) {
            Backdrop(url: wanted, fade: slow ? 1.1 : 0.52, of: item?.id)
                .frame(width: size.width, height: size.height)

            // legibility: dark from the left and towards the rows
            LinearGradient(stops: [.init(color: .black.opacity(0.85), location: 0),
                                   .init(color: .black.opacity(0.54), location: 0.45),
                                   .init(color: .black.opacity(0.36), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [.init(color: Dusk.deep.opacity(0), location: 0),
                                   .init(color: Dusk.deep.opacity(0.55), location: 0.45),
                                   .init(color: Dusk.deep.opacity(0.9), location: 0.75),
                                   .init(color: Dusk.deep, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: size.height * 0.72)

            if cur == nil {
                skeleton(margin: margin, infoBottom: infoBottom)
            }

            if let cur {
                let episode = cur.kind == "episode"
                VStack(alignment: .leading, spacing: 16 * u) {
                    LogoBox(url: details?.item.logo, title: (episode ? cur.showTitle : cur.title) ?? "",
                            loading: details == nil, titleSize: 64 * u)
                        .frame(width: min(560 * u, col), height: logoH)
                        .turnMark("herologo")
                        // room under the logo: a tall one doesn't sit on the line below
                        .padding(.bottom, 16 * u)
                    if episode, let s = cur.season, let e = cur.episode {
                        Text("S\(s) · E\(e)" + (cur.episodeTitle.map { "  " + $0 } ?? ""))
                            .font(Theme.display(31 * u, .semibold))
                            .foregroundStyle(Theme.fg)
                            .padding(.top, 4 * u)
                    }
                    MetaLine(item: cur, details: details, u: u, maxWidth: col)
                }
                .frame(width: col, alignment: .leading)
                .padding(.leading, margin)
                .padding(.bottom, infoBottom)
                .opacity(textOpacity)

                story(cur, col: col, margin: margin, infoBottom: infoBottom, height: (room - 16) * u)
            }
        }
        .frame(width: size.width, height: size.height)
        .onChange(of: item?.id, initial: true) { follow() }
        .task(id: item?.id) {
            guard let item else { return }
            try? await Task.sleep(for: .milliseconds(650))
            if !Task.isCancelled { late = item.id }
        }
    }

    @ViewBuilder
    /// the story fits between the top bar and the rows (`height`): the text gives up lines, the
    /// starring and facts lines go first on a very short screen
    private func story(_ cur: Item, col: CGFloat, margin: CGFloat, infoBottom: CGFloat, height: CGFloat) -> some View {
        let overview = cur.overview ?? cur.showOverview ?? ""
        let cast = (details?.cast ?? []).prefix(3).compactMap(\.name)
        let facts: String = {
            guard let d = details else { return "" }
            var f: [String] = []
            if let n = d.network { f.append(n) }
            if let a = d.nextAir?.airDate { f.append(L("New episode %1", Theme.day(a))) }
            else if let s = d.status, s != "Released", s != "Returning Series" { f.append(Lc(s)) }
            return f.joined(separator: "  ·  ")
        }()
        // a line of the story and of the small lines under it (font height, the story's extra spacing)
        let step = Theme.lineHeight(24 * u) + 24 * u * 0.19, small = Theme.lineHeight(21 * u) + 14 * u
        let extraH = (cast.isEmpty ? 0 : small) + (facts.isEmpty ? 0 : small)
        let extras = height - extraH >= 2 * step
        let lines = min(7, Int(((height - (extras ? extraH : 0) + 24 * u * 0.19) / step).rounded(.down)))
        VStack(alignment: .leading, spacing: 14 * u) {
            Text(overview)
                .font(Theme.text(24 * u, Theme.story))
                .foregroundStyle(Theme.fg)
                .lineSpacing(24 * u * 0.19)
                .lineLimit(max(1, lines))
                .shadow(color: .black.opacity(0.45), radius: 0, y: 1)
            if !cast.isEmpty && extras {
                Text(L("Starring %1", cast.joined(separator: ", ")))
                    .font(Theme.text(21 * u)).foregroundStyle(Theme.meta).lineLimit(1)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !facts.isEmpty && extras {
                Text(facts).font(Theme.text(21 * u, .medium)).foregroundStyle(Theme.meta).lineLimit(1)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: col, alignment: .leading)
        // whatever the estimate says, never past the top bar: the text truncates to fit
        .frame(maxHeight: max(0, height), alignment: .bottom)
        .textShade(TextShade(u: u))
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.trailing, Theme.rightMargin(u))
        .padding(.bottom, infoBottom)
        .opacity(overview.isEmpty || lines < 1 ? 0 : textOpacity)
    }

    private func skeleton(margin: CGFloat, infoBottom: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 26 * u) {
                RoundedRectangle(cornerRadius: 26 * u).fill(Theme.skeleton).frame(width: 460 * u, height: 120 * u).skeletonWait()
                Capsule().fill(Theme.skeleton).frame(width: 380 * u, height: 26 * u).skeletonWait()
            }
            .padding(.leading, margin)
            VStack(alignment: .leading, spacing: 18 * u) {
                ForEach([1, 0.96, 0.98, 0.9, 0.6], id: \.self) { f in
                    Capsule().fill(Theme.skeleton).frame(width: size.width * 0.42 * f, height: 22 * u).skeletonWait()
                }
            }
            .frame(width: size.width * 0.42, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, Theme.rightMargin(u))
        }
        .padding(.bottom, infoBottom)
        .transition(.opacity)
    }

    /// the text fades out, swaps, fades back in; moving fast keeps it down until the focus rests
    private func follow() {
        guard let item else { cur = nil; return }
        if cur == nil { cur = item; return }
        if item.id == cur?.id { return }
        swap?.cancel()
        swap = Task {
            withAnimation(.easeIn(duration: slow ? 0.42 : 0.12)) { textOpacity = 0 }
            try? await Task.sleep(for: .milliseconds(slow ? 580 : 180))
            if Task.isCancelled { return }
            cur = item
            withAnimation(.easeOut(duration: slow ? 0.62 : 0.26)) { textOpacity = 1 }
        }
        // details after the focus rests a moment
        let it = item
        Task {
            try? await Task.sleep(for: .milliseconds(240))
            if it.id == self.item?.id { app.prefetch(it) }
        }
    }
}

/// two layers take turns so a new backdrop fades over the old one (520 ms)
struct Backdrop: View {
    let url: String?
    var fade = 0.52
    /// the title it's for, known before its picture is
    var of: String?
    private struct Want: Equatable { var url: String?; var of: String? }
    @State private var shown: NSImage?
    /// the one before, whole under the new one while it fades in (qml's two layers): no dip to black
    @State private var under: NSImage?
    @State private var last: Date = .distantPast
    /// the words are the new title's at once: a picture that isn't here yet leaves a breathing blank, never the last title's
    @State private var waiting = false

    private func picture(_ img: NSImage) -> some View {
        Color.clear
            .overlay { Image(nsImage: img).resizable().interpolation(.high).scaledToFill() }
            .clipped()
            .id(ObjectIdentifier(img))
    }

    var body: some View {
        ZStack {
            Dusk()
            if waiting { Rectangle().fill(Theme.skeleton).skeletonWait().transition(.opacity) }
            if let under, !waiting { picture(under).transition(.opacity) }
            if let shown, !waiting {
                picture(shown).transition(.asymmetric(insertion: .opacity, removal: waiting ? .opacity : .identity))
            }
        }
        .task(id: Want(url: url, of: of)) {
            guard let s = url, let u = URL(string: s) else {
                guard of != nil else { return }
                try? await Task.sleep(for: .milliseconds(140))
                if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.3)) { waiting = true } }
                return
            }
            let late = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(140))
                if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.3)) { waiting = true } }
            }
            let img = await ImageStore.shared.load(u, px: 1920)
            late.cancel()
            guard !Task.isCancelled else { return }
            guard let img else {
                // it won't come: plain dark, nothing breathes on
                if waiting { shown = nil; under = nil; withAnimation(.easeInOut(duration: 0.3)) { waiting = false } }
                return
            }
            if waiting {
                withTransaction(Transaction(animation: nil)) { under = nil; if img !== shown { shown = nil } }
                last = Date()
                withAnimation(.easeInOut(duration: 0.4)) { shown = img; waiting = false }
                return
            }
            guard img !== shown else { return }
            // a new picture before the last fade finished: snap to it
            let snap = Date().timeIntervalSince(last) < 0.52
            last = Date()
            withTransaction(Transaction(animation: nil)) { under = shown }
            // nothing before it (another profile, the start): no slow turn from one title to the next
            withAnimation(snap ? nil : under == nil ? .easeOut(duration: 0.2) : .easeInOut(duration: fade)) { shown = img }
        }
    }
}

/// "2024 · Drama, Crime · 2h 46m · 16+  ★ 8.4  Ends at 23:41"
struct MetaLine: View {
    let item: Item?
    let details: Details?
    let u: CGFloat
    /// the room it has (0: any). short of it the genres go first, then the rating (qml: maxWidth)
    var maxWidth: CGFloat = 0

    var body: some View {
        if maxWidth > 0 {
            ViewThatFits(in: .horizontal) {
                line(genres: true, rating: true)
                line(genres: false, rating: true)
                line(genres: false, rating: false)
                line(genres: false, rating: false, cert: false)
                // a very narrow column (iphone duo's outer screen): the end time goes last, never over the story
                line(genres: false, rating: false, cert: false, ends: false)
            }
            .frame(width: maxWidth, alignment: .leading)
        } else {
            line(genres: true, rating: true)
        }
    }

    private func line(genres: Bool, rating: Bool, cert: Bool = true, ends: Bool = true) -> some View {
        let episode = (item?.kind ?? details?.item.kind) == "episode"
        let runtime = episode ? (item?.runtime ?? details?.item.runtime ?? 0) : (details?.item.runtime ?? item?.runtime ?? 0)
        let remaining: Double = {
            guard let item, item.kind == "movie" || item.kind == "episode" else { return 0 }
            if let d = item.duration, let p = item.position, d > 0, p > 0 { return d - p }
            return Double(runtime * 60)
        }()
        var parts: [String] = []
        if let y = item?.year { parts.append(String(y)) }
        if genres, let g = item?.genres, !g.isEmpty { parts.append(g.prefix(2).map { Lc($0) }.joined(separator: ", ")) }
        if runtime > 0 { parts.append(Theme.runtime(runtime)) }
        if cert, let c = details?.certification, !c.isEmpty { parts.append(c) }

        return HStack(spacing: 14 * u) {
            Text(parts.joined(separator: "  ·  ")).foregroundStyle(Theme.fg2)
            if rating, let r = item?.rating, r > 0 {
                Text("★ " + (r.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(r)) : String(format: "%.1f", r)))
                    .foregroundStyle(Theme.fg2)
            }
            if ends, remaining > 0 {
                TimelineView(.everyMinute) { _ in
                    Text(L("Ends at %1", Theme.endsAt(remaining))).fontWeight(.semibold).foregroundStyle(Theme.fg)
                }
            }
        }
        .font(Theme.text(24 * u, .medium))
        .lineLimit(1)
        // whole, like the tv's row of texts: it may run past its column, never cut
        .fixedSize()
    }
}

