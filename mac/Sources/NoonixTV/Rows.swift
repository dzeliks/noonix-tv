import SwiftUI

/// one tile (qml Card): poster 2:3 or landscape 16:9 with two lines under it. focus = the tvos
/// lift: a spring scale, a deeper shadow
struct Card: View {
    let media: Item
    let style: String
    let focused: Bool
    let u: CGFloat
    var label: String?
    var sublabel: String?
    var posterW: CGFloat?
    /// waiting out its undo time: the cover pulls in, a line round the border drains
    var removal: Removal?
    /// phones' episodes: the one whose story shows, a ring with no lift (CardStrip snaps)
    var outlined = false
    @State private var me = UUID()
    @Environment(\.pageLive) private var pageLive
    private var lifted: Bool { focused && (!PointerMode.shared.on || PointerMode.shared.onCard) }
    /// a finger resting on the cover: it sinks in a little, like a pressed button
    @State private var box = PressRect()
    private var pressed: Bool { Theme.touch && box.down }

    var wide: Bool { style != "poster" }
    var artW: CGFloat { wide ? 400 * u : posterW ?? 214 * u }
    var artH: CGFloat { wide ? artW * 9 / 16 : artW * 1.5 }

    private var title: String {
        label ?? (media.kind == "episode" ? media.showTitle ?? media.title ?? "" : media.title ?? "")
    }
    private var sub: String {
        if let sublabel { return sublabel }
        guard media.kind == "episode", let s = media.season, let e = media.episode else { return "" }
        return "S\(s) · E\(e)" + (media.episodeTitle.map { "  " + $0 } ?? "")
    }

    var body: some View {
        let removing = removal != nil
        let inset = removing ? 16 * u : 0
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottom) {
                Art(url: wide ? (media.still ?? media.backdrop) : media.poster, radius: 18 * u,
                    px: wide ? 900 : 700, placeholder: title, u: u)
                    // pulled in; the outline round it rounds out to stay concentric
                    .padding(inset)
                    .opacity(removing ? 0.55 : 1)
                if let removal {
                    UndoFace(removal: removal, radius: 18 * u, u: u, width: artW)
                        .transition(.opacity)
                }
                if !removing, let p = media.progress, p > 0.01, p < 0.97 {
                    Capsule().fill(Color.white.opacity(0.28))
                        .frame(height: 7 * u)
                        .overlay(alignment: .leading) {
                            GeometryReader { g in Capsule().fill(Theme.accent).frame(width: g.size.width * p) }
                        }
                        .padding(16 * u)
                }
            }
            // a thin white line with the lift, for the remote / pad / keyboard only (qml FocusRing)
            .overlay {
                let ring = (lifted && !PointerMode.shared.on && !Theme.touch || outlined) && !removing
                RoundedRectangle(cornerRadius: 18 * u).strokeBorder(.white, lineWidth: 2.5 * u)
                    .opacity(ring ? 1 : 0)
                    .animation(.easeOut(duration: 0.18), value: ring)
            }
            .frame(width: artW, height: artH)
            .animation(.easeInOut(duration: 0.42), value: removing)
            // where the focused card's art is, for the card menu (a page kept alive under another
            // one keeps its focus, it mustn't move the menu)
            .background {
                if focused && pageLive {
                    GeometryReader { g in
                        let f = g.frame(in: .named("root"))
                        Color.clear.onAppear { AppModel.current?.focusedArt = f }.onChange(of: f) { AppModel.current?.focusedArt = f }
                    }
                }
            }
            .shadow(color: .black.opacity(lifted ? 0.6 : 0.35), radius: (lifted ? 30 : 12) * u, y: (lifted ? 26 : 8) * u)
            #if !os(macOS)
            .pressBox(box)
            #endif
            .scaleEffect(lifted ? 1.1 : pressed ? 0.95 : 1)
            .animation(Theme.lift, value: lifted)
            .animation(.easeOut(duration: pressed ? 0.12 : 0.22), value: pressed)
            .zIndex(1)

            if wide {
                VStack(alignment: .leading, spacing: 4 * u) {
                    Text(title)
                        .font(Theme.display(25 * u, .semibold))
                        .foregroundStyle(lifted ? Theme.fg : Theme.fg2)
                    if !sub.isEmpty {
                        Text(sub).font(Theme.text(21 * u)).foregroundStyle(Theme.fg3)
                    }
                }
                .lineLimit(1)
                .frame(width: artW, alignment: .leading)
                .padding(.top, (lifted ? 30 : 16) * u)
                .animation(.easeOut(duration: 0.2), value: lifted)
            }
        }
        .frame(width: artW, height: artH + (wide ? 92 * u : 0), alignment: .top)
        .hover { PointerMode.shared.card(me, $0) }
        .onDisappear { PointerMode.shared.card(me, false) }
    }
}

/// the line runs clockwise from the top centre, so trimming its end drains it back counter clockwise
struct DrainLine: Shape {
    var radius: CGFloat

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: radius)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: radius)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: radius)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.midX, y: r.minY), radius: radius)
        p.addLine(to: CGPoint(x: r.midX, y: r.minY))
        return p
    }
}

/// what shows on a tile that's on its way out (qml Card's removal)
struct UndoFace: View {
    let removal: Removal
    let radius: CGFloat
    let u: CGFloat
    let width: CGFloat
    @State private var left: CGFloat = 1

    var body: some View {
        ZStack {
            // concentric with the cover (16u in): the outline rounds out, the line sits centred between
            RoundedRectangle(cornerRadius: radius + 16 * u).strokeBorder(.white.opacity(0.16), lineWidth: 2 * u)
            DrainLine(radius: radius + 7 * u)
                .trim(from: 0, to: left)
                .stroke(.white, style: StrokeStyle(lineWidth: 4 * u, lineCap: .round))
                .padding(9 * u)
            VStack(spacing: 10 * u) {
                Image(systemName: "arrow.uturn.backward").font(.system(size: 34 * u, weight: .semibold))
                Text(PointerMode.shared.on ? (Platform.ios ? L("Tap to undo") : L("Click to undo")) : L("Press OK to undo"))
                    .font(Theme.display(24 * u, .semibold))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.white)
            .frame(width: width - 56 * u)
            .shadow(color: .black.opacity(0.6), radius: 10 * u)
        }
        .onAppear {
            let rest = max(0, removal.until.timeIntervalSinceNow)
            left = rest / AppModel.removalSecs
            withAnimation(.linear(duration: rest)) { left = 0 }
        }
    }
}

/// a horizontal strip of cards that slides under the focus (qml MediaRow's list): the focus rests
/// on the row's rest slot, cards that scroll into the margin leave instead of peeking
/// the phone rail's room in the side margin: on (the pages under the rail), off on a title's page
private struct RailRoomKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var railRoom: Bool {
        get { self[RailRoomKey.self] }
        set { self[RailRoomKey.self] = newValue }
    }
}

struct CardStrip: View {
    let items: [Item]
    let style: String
    let index: Int
    let focused: Bool
    let u: CGFloat
    let width: CGFloat
    var restSlot: Int
    var spacing: CGFloat
    var labels: ((Item) -> (String?, String?))?
    var badge: ((Item) -> Bool)?
    /// the rows a removal is for: the same title elsewhere (library, search) isn't leaving
    var undoable = false
    /// pulled on past an end (+1 the last, -1 the first)
    var pastEnd: ((Int) -> Void)?
    /// a poster size of its own (search's rows share the height)
    var posterW: CGFloat? = nil
    /// a row that runs on past its end: the last stretch fades out
    var fadeEnd: CGFloat = 0
    /// a tile after the last card (the episodes: the next season), and what tapping it does
    var tail: String? = nil
    var tailTap: (() -> Void)? = nil
    /// a row that loads on: more to come (a spinner after the last card), and the ask for it
    var more = false
    var loadMore: (() -> Void)? = nil
    /// phones' episodes: a finger's scroll comes to rest on a card's edge and that leftmost card is the
    /// lit one (point), outlined once it stands still; the last one can come to the left edge too
    var snaps = false
    /// wide tiles under a finger: the first tap picks one (a ring, the page shows it), the next one opens it.
    /// nil: it isn't picked any more
    var pick: ((Int?) -> Void)?
    var pickedId: String?
    let point: (Int) -> Void
    let activate: (Int) -> Void

    private var cardW: CGFloat { style == "poster" ? posterW ?? 214 * u : 400 * u }
    private var cardH: CGFloat { style == "poster" ? cardW * 1.5 : 400 * u * 9 / 16 + 92 * u }
    private var step: CGFloat { cardW + spacing }
    @Environment(\.pageLive) private var pageLive
    @Environment(\.railRoom) private var railRoom
    private var margin: CGFloat { railRoom ? Theme.margin(u) : Theme.plainMargin(u) }
    /// the right side: the rail's room is on the left only (the row ends in line with the page's text)
    private var rightMargin: CGFloat { Theme.rightMargin(u) }

    /// where the pointer left the row: it doesn't scroll for the mouse
    @State private var held: Int?
    /// the wheel sideways, in pixels
    @State private var side = PageScroll()
    /// the pointer is over the row: its page arrows show (mouse only, gone with the first key)
    @State private var over = false
    /// a page arrow's way: every card between the two pages stays built while it slides (only the new
    /// page's cards appearing in place read as cards sliding over each other)
    @State private var trail: Range<Int>?
    /// a finger on it or the row still gliding (snaps): no ring until it rests
    @State private var moving = false
    private var pointer: PointerMode { .shared }

    private var tailW: CGFloat { tail != nil ? 240 * u + spacing : more ? 120 * u + spacing : 0 }

    private var endPx: CGFloat {
        let fit = max(0, CGFloat(items.count) * step - spacing + tailW + margin + rightMargin - width)
        return snaps ? max(fit, CGFloat(max(0, items.count - 1)) * step) : fit
    }
    #if os(iOS)
    /// a finger down on the row: it's this row's, and a row that rests on a card gets ready to
    private func fingerDown() {
        if Touch.claimed !== side { side.past = pastEnd; Touch.claimed = side }
        if snaps, !moving {
            moving = true
            side.snap = step
            side.landed = { y in
                moving = false
                Dev.mark("landed")
                point(max(0, min(items.count - 1, Int((y / max(1, step)).rounded()))))
            }
        }
    }
    #endif
    private var lastFirst: Int { Int((endPx / step - 0.01).rounded(.up)) }
    /// how far the row slides for a first card: whole cards, but a row ending in the next season's
    /// tile stops with the tile flush at the right edge (in line with the story), not a card short of it
    private func slide(_ first: Int) -> CGFloat { tail != nil ? min(CGFloat(first) * step, endPx) : CGFloat(first) * step }

    /// first card left in view: the rest slot, or less once the row has hit its end
    private func firstShown(_ i: Int) -> Int { max(0, min(i - restSlot, lastFirst)) }

    /// whole cards in view: what a page arrow moves
    private var page: Int { max(1, Int(((width - margin - cardW) / step).rounded(.down)) + 1) }
    private var visible: Int { Int((width / step).rounded(.up)) + 1 }

    /// picked half out at an edge: it comes in whole
    private func bringIn(_ i: Int, from: CGFloat) {
        let x = CGFloat(i) * step
        if x < from { side.go(to: x) }
        else if margin + x + cardW - from > width - rightMargin { side.go(to: min(endPx, margin + x + cardW + rightMargin - width)) }
    }

    /// a page arrow: the cards on the way are built off screen first, then the row slides
    private func jump(_ from: Int, _ to: Int) {
        trail = max(0, min(from, to) - 3)..<min(items.count, max(from, to) + visible + 3)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            held = to
            point(min(items.count - 1, to + restSlot))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { trail = nil }
        }
    }

    /// the pointer's way along the row: a page at a time, the focus on the new page's rest slot (where
    /// the keys would have it, so they go on from there without a jump)
    @ViewBuilder private func arrows(_ first: Int) -> some View {
        let size = 64 * u, y = (style == "poster" ? cardH : 400 * u * 9 / 16) / 2 - size / 2
        let show = over && Theme.mouse
        ZStack(alignment: .topLeading) {
            if show && first > 0 {
                RoundButton(icon: "chevron.left", u: u) { jump(first, max(0, first - page)) }
                .offset(x: (margin - size) / 2, y: y)
                .transition(.opacity)
            }
            if show && first < lastFirst {
                RoundButton(icon: "chevron.right", u: u) { jump(first, min(lastFirst, first + page)) }
                .offset(x: width - rightMargin / 2 - size / 2, y: y)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: show)
    }

    /// the next season: a glass tile as tall as a still, reached by scrolling to the end
    private func tailTile(_ text: String) -> some View {
        TailTile(text: text, u: u) { if !PageScroll.caught { tailTap?() } }
    }

    var body: some View {
        let keyed = held.map { min($0, lastFirst) } ?? firstShown(index)
        // moved by a finger or the wheel: free, every card in view stays (out to the screen's edge,
        // like a native row); keys keep the tv's look, the cards past the margin gone
        // the finger's own px is read only by ScrollShift: a frame of a drag moves one offset, the cards are
        // built again only when the first one in view changes (side.bucket, a card apart)
        let free = side.free
        let first = free ? side.bucket : keyed
        let base = max(0, first - 3)..<min(items.count, first + visible + 3)
        let range = trail.map { min($0.lowerBound, base.lowerBound)..<min(items.count, max($0.upperBound, base.upperBound)) } ?? base
        // keys: the cards past the left margin go. a row stopped short at its end (the next season's tile
        // flush right) has cards before `first` in view: they stay
        let shownFrom = free ? 0 : Int((slide(first) / max(1, step) - 0.01).rounded(.up))
        ScrollShift(scroll: side, base: slide(keyed), slides: false, sideways: true) {
        ZStack(alignment: .topLeading) {
            ForEach(range.map { ($0, items[$0]) }, id: \.1.id) { i, it in
                let l = labels?(it)
                Card(media: it, style: style, focused: focused && i == index, u: u, label: l?.0, sublabel: l?.1,
                     posterW: posterW, removal: undoable ? AppModel.current?.removal(it) : nil,
                     outlined: snaps && !moving && i == index || pick != nil && Theme.touch && it.id == pickedId)
                    .turnMark("card:" + it.id)
                    .overlay(alignment: .topTrailing) {
                        if badge?(it) == true {
                            Circle().fill(Color.black.opacity(0.55))
                                .frame(width: 40 * u, height: 40 * u)
                                .overlay { Image(systemName: "checkmark").font(.system(size: 18 * u, weight: .bold)) }
                                .padding(14 * u)
                                .scaleEffect(focused && i == index ? 1.1 : 1)
                        }
                    }
                    .contentShape(.rect)
                    // one faded out at the edge doesn't take the pointer
                    .mouseMoves { phase in
                        if case .active = phase, Input.hoverLive, i >= shownFrom { point(i) }
                    }
                    .onTapGesture {
                        if PageScroll.caught { return }
                        Dev.mark("tap")
                        // a phone's episodes: a tap brings one to the left (the lit one), that one plays
                        if snaps, Theme.touch, i != index { Haptics.select(); side.go(to: CGFloat(i) * step); return }
                        if let pick, Theme.touch {
                            if it.id != pickedId, !(undoable && AppModel.current?.removal(it) != nil) {
                                Haptics.select()
                                point(i)
                                pick(i)
                                bringIn(i, from: side.y ?? slide(keyed))
                                return
                            }
                            Haptics.soft()
                        }
                        point(i)
                        activate(i)
                    }
                    #if os(iOS)
                    // held: its options (android's long press)
                    .onLongPressGesture(minimumDuration: 0.45) {
                        let moved = !(focused && i == index)
                        point(i)
                        AppModel.current?.menuOnHeld(moved: moved)
                    }
                    #endif
                    .opacity(i < shownFrom ? 0 : 1)
                    // a page arrow's slide: the cards leaving fade with it, not before it
                    .animation(trail == nil ? .easeInOut(duration: 0.22) : .easeIn(duration: 0.55), value: first)
                    .zIndex(focused && i == index ? 1 : 0)
                    .geometryGroup()
                    .offset(x: margin + CGFloat(i) * step)
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .offset(x: -36 * u))))
            }
            if let tail, range.upperBound == items.count, !items.isEmpty {
                // a short season: at the right edge of the safe area, not right after the last card
                tailTile(tail)
                    .offset(x: max(margin + CGFloat(items.count) * step, width - rightMargin - 240 * u))
                    .transition(.opacity)
            } else if more, range.upperBound == items.count, !items.isEmpty {
                // the next page on its way: a spinner where the next card comes
                Spinner(size: 44 * u, color: Theme.fg2)
                    .frame(width: 120 * u, height: style == "poster" ? cardH : 400 * u * 9 / 16)
                    .offset(x: margin + CGFloat(items.count) * step)
                    .transition(.opacity)
            }
        }
        .frame(width: width, height: cardH + 30 * u, alignment: .topLeading)
        }
        // swiped out of sight: it isn't picked any more
        .onChange(of: first) { _, f in
            guard let pick, let pickedId, let i = items.firstIndex(where: { $0.id == pickedId }) else { return }
            if i < f || i > f + page { pick(nil) }
        }
        // the end coming into view asks for the next page before it gets there
        .onChange(of: more && range.upperBound >= items.count - 2, initial: true) { _, near in if near { loadMore?() } }
        .frame(width: width, height: cardH + 30 * u, alignment: .topLeading)
        .mask {
            // the end in view: no fade
            let on = fadeEnd > 0 && first < lastFirst
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .black.opacity(on ? 0 : 1)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: fadeEnd)
            }
            // room for a lifted card's growth and shadow
            .padding(.vertical, -200 * u)
            .padding(.leading, -200 * u)
            .animation(.easeOut(duration: 0.25), value: on)
        }
        .overlay(alignment: .topLeading) { arrows(first) }
        #if !os(tvOS)
        // the episodes: a scroll bar under the cards' lines for the mouse (qml ScrollBarX)
        .overlay(alignment: .topLeading) {
            if tail != nil || pastEnd != nil, endPx > 0 {
                StripBar(side: side, shown: over && Theme.mouse, viewW: width, u: u)
                    .frame(width: width - margin - rightMargin, height: 28 * u)
                    .offset(x: margin, y: cardH + 4 * u)
            }
        }
        #endif
        .hover { inside in
            over = inside
            side.past = pastEnd
            if inside { Input.row = side } else if Input.row === side { Input.row = nil }
        }
        .onDisappear { if Input.row === side { Input.row = nil } }
        #if os(iOS)
        // a finger down here: a sideways drag moves this row (Touch)
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in fingerDown() }.onEnded { _ in
            guard snaps else { return }
            // the pan's own end throws it (Touch): a moment later it's gliding, or it needs the nudge
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                guard !side.gliding else { return }
                if side.y != nil { side.settle() } else { moving = false }
            }
        })
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midY } action: { y in
            if Touch.testing {
                Touch.testRows[ObjectIdentifier(side)] = pageLive ? (y, side) : nil
                // the dev verbs' drag/fling: what a finger down does first
                side.touchDown = { fingerDown() }
            }
        }
        // a page kept under another one: its rows aren't the dev verbs' (hdrag/hfling)
        .onChange(of: pageLive) { _, live in if Touch.testing, !live { Touch.testRows[ObjectIdentifier(side)] = nil } }
        .onDisappear { if Touch.testing { Touch.testRows[ObjectIdentifier(side)] = nil; side.touchDown = nil } }
        #endif
        .animation(!side.free ? Theme.slide : nil, value: first)
        // cards of another size (the keys took over from a finger, the window): scrolled as far as before in cards,
        // not in pixels, or the first one in view sits outside the left edge
        .onChange(of: step) { old, new in
            if let y = side.y, old > 0 { side.bucketH = new; side.y = y / old * new }
        }
        // the end follows the cards: a row that fills in after it's built (more like this) scrolls all the way
        .onChange(of: [CGFloat(first), CGFloat(lastFirst), width, step], initial: true) {
            side.bucketH = step
            side.start = slide(first)
            side.end = slide(lastFirst)
        }
        // one gone left of the view: the view stays on its cards, nothing moves. one handler for both: a new
        // list and its new index come in one go
        .onChange(of: StripState(ids: items.map(\.id), index: index)) { old, new in
            if old.ids != new.ids {
                // a whole new list (another season): the keys' place again
                if !old.ids.isEmpty, !new.ids.contains(where: old.ids.contains) { side.y = nil; held = nil; return }
                let gone = old.ids.prefix(first).filter { !new.ids.contains($0) }.count
                if gone > 0 {
                    if let y = side.y { side.y = max(0, y - CGFloat(gone) * step) }
                    if let h = held { held = max(0, h - gone) }
                }
            }
            if old.index != new.index {
                held = Input.pointerHolds ? (side.y == nil ? held.map { min($0, lastFirst) } ?? firstShown(old.index) : held) : nil
            }
        }
        // a key: the selection if it's still in view, else the first card in view
        .onChange(of: PointerMode.shared.on) { _, on in
            guard !on, side.y != nil else { return }
            let f = max(0, min(lastFirst, first))
            side.y = nil
            held = f
            if focused, index < f || index >= f + page { point(min(items.count - 1, f)) }
        }
    }
}

private struct StripState: Equatable { var ids: [String]; var index: Int }

/// the next season: a glass tile as tall as a still; under the mouse it turns white and grows like a button
private struct TailTile: View {
    let text: String
    let u: CGFloat
    let tap: () -> Void
    @State private var over = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28 * u, style: .continuous)
        let lit = over && Theme.mouse
        VStack(spacing: 14 * u) {
            Image(systemName: "chevron.right").font(.system(size: 34 * u, weight: .semibold))
            Text(text).font(Theme.text(26 * u, .semibold)).multilineTextAlignment(.center)
        }
        .foregroundStyle(lit ? Theme.focusFg : Theme.fg)
        .frame(width: 240 * u, height: 400 * u * 9 / 16)
        .background { shape.fill(Color.white).opacity(lit ? 1 : 0) }
        .nxGlass(.regular, in: shape, interactive: Theme.touch)
        .contentShape(shape)
        .scaleEffect(lit ? 1.06 : 1)
        .shadow(color: .black.opacity(lit ? 0.45 : 0), radius: 18 * u, y: 12 * u)
        .animation(Theme.hoverEase, value: lit)
        .hover { over = $0 }
        .onTapGesture(perform: tap)
    }
}

#if !os(tvOS)
/// a row's scroll bar (qml ScrollBarX): a slim capsule, its thumb dragged (or the track clicked) moves the
/// row. its own view: it reads the row's pixels, nothing else lays out again while it moves
private struct StripBar: View {
    let side: PageScroll
    let shown: Bool
    /// the row's width: the thumb is the share of the row in view
    let viewW: CGFloat
    let u: CGFloat
    @State private var drag = false
    @State private var grab: CGFloat = 0
    @State private var overThumb = false

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let end = max(1, side.end)
            let at = side.y ?? side.start
            // the thumb is the share of the row in view, never too small to grab
            let thumbW = max(90 * u, w * min(1, viewW / (viewW + end)))
            let x = max(0, min(1, at / end)) * (w - thumbW)
            let h = (drag || overThumb ? 10 : 6) * u
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12)).frame(height: h)
                Capsule().fill(Color.white.opacity(drag || overThumb ? 0.82 : 0.5))
                    .frame(width: thumbW, height: h)
                    .offset(x: x)
            }
            .frame(height: g.size.height)
            .contentShape(.rect)
            .mouseMoves { phase in
                if case .active(let p) = phase { overThumb = p.x >= x && p.x <= x + thumbW } else { overThumb = false }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if !drag {
                        drag = true
                        // on the thumb: it keeps its place under the pointer; beside it: its middle jumps there
                        let sx = v.startLocation.x
                        grab = sx >= x && sx <= x + thumbW ? sx - x : thumbW / 2
                    }
                    let room = w - thumbW
                    if room > 0 { side.set((v.location.x - grab) / room * end) }
                }
                .onEnded { _ in drag = false })
            .animation(.easeOut(duration: 0.14), value: drag || overThumb)
        }
        .opacity(shown || drag ? 1 : 0)
        .allowsHitTesting(shown || drag)
        .animation(.easeOut(duration: shown ? 0.16 : 0.42), value: shown || drag)
    }
}
#endif

/// a titled row (qml MediaRow): title, then the strip; skeleton cards while it loads
struct MediaRowView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.railRoom) private var railRoom
    let model: RowModel
    let active: Bool
    let u: CGFloat
    let width: CGFloat
    /// search's rows: their own poster size, title and end fade
    var posterW: CGFloat? = nil
    var title: String? = nil
    var fadeEnd: CGFloat = 0
    /// a tile after the last card (the episodes: the next season), and what tapping it does
    var tail: String? = nil
    var tailTap: (() -> Void)? = nil
    /// home's rows of stills: CardStrip.pick
    var pick: ((Int?) -> Void)? = nil
    var pickedId: String? = nil
    let point: (Int) -> Void
    let activate: (Int) -> Void

    static func height(_ style: String, u: CGFloat, posterW: CGFloat? = nil) -> CGFloat {
        let cardH = style == "poster" ? (posterW ?? 214 * u) * 1.5 : 400 * u * 9 / 16 + 92 * u
        return 31 * u * 1.2 + gap(u, style, posterW: posterW) + cardH + 30 * u
    }
    /// room under the title for the focused card's growth (less on a short screen: the cards come first,
    /// but the grown art still never touches the title)
    static func gap(_ u: CGFloat, _ style: String = "poster", posterW: CGFloat? = nil) -> CGFloat {
        guard AppModel.current?.short == true else { return 40 * u }
        let artH = style == "poster" ? (posterW ?? 214 * u) * 1.5 : 400 * u * 9 / 16
        return artH * 0.05 + 14 * u
    }

    var body: some View {
        let style = model.row.style
        let cardW = style == "poster" ? posterW ?? 214 * u : 400 * u
        let spacing = (style == "poster" ? 34 : 44) * u
        VStack(alignment: .leading, spacing: Self.gap(u, style, posterW: posterW)) {
            HStack {
                // a placeholder row (no title yet) has a placeholder title
                if (title ?? model.row.title).isEmpty {
                    Capsule().fill(Theme.skeleton).frame(width: 260 * u, height: 24 * u).skeletonWait()
                } else {
                    Text(title ?? Lc(model.row.title))
                        .font(Theme.display(31 * u, .semibold))
                        .foregroundStyle(active ? Theme.fg : Theme.fg2)
                        .animation(.easeInOut(duration: 0.18), value: active)
                }
                Spacer()
                // the options are one key away: say so on the focused row
                HStack(spacing: 36 * u) {
                    // (where ok opens the title)
                    if app.padHints, !["upnext", "continue", "continue-movie"].contains(model.row.id) {
                        KeyHint(key: "PLAYPAUSE", label: L("Play"), u: u * 0.82, labelColor: Theme.fg3)
                    }
                    KeyHint(key: "MENU", label: L("Options"), u: u * 0.82, labelColor: Theme.fg3, pointLabel: Platform.ios && !Platform.phone ? L("Hold an item for options") : "")
                }
                    .opacity(active && !model.items.isEmpty ? 1 : 0)
                    .animation(.easeOut(duration: 0.22), value: active)
            }
            .frame(height: 31 * u * 1.2)
            .padding(.horizontal, (railRoom ? Theme.margin(u) : Theme.plainMargin(u)))
            ZStack(alignment: .topLeading) {
                if !model.loaded {
                    HStack(alignment: .top, spacing: spacing) {
                        ForEach(0..<Int(((width - (railRoom ? Theme.margin(u) : Theme.plainMargin(u))) / (cardW + spacing)).rounded(.up)), id: \.self) { _ in
                            SkeletonCard(style: style, cardW: cardW, u: u)
                        }
                    }
                    .padding(.leading, (railRoom ? Theme.margin(u) : Theme.plainMargin(u)))
                    .transition(.opacity)
                } else if model.items.isEmpty {
                    Text(L("Nothing here yet"))
                        .font(Theme.text(24 * u))
                        .foregroundStyle(Theme.fg3)
                        .padding(.leading, (railRoom ? Theme.margin(u) : Theme.plainMargin(u)))
                        .padding(.top, 40 * u)
                } else {
                    CardStrip(items: model.items, style: style, index: model.index, focused: active, u: u, width: width,
                              restSlot: model.restSlot, spacing: spacing, undoable: Rails.undoable.contains(model.id),
                              posterW: posterW, fadeEnd: fadeEnd, more: model.more, loadMore: { model.loadMore() },
                              pick: style == "poster" ? nil : pick, pickedId: pickedId, point: point, activate: activate)
                }
            }
            .frame(width: width, height: MediaRowView.height(style, u: u, posterW: posterW) - 31 * u * 1.2 - Self.gap(u, style, posterW: posterW), alignment: .topLeading)
            .animation(.easeOut(duration: 0.14), value: model.loaded)
        }
        .frame(width: width, alignment: .leading)
    }
}

/// a card's placeholder while its row or grid loads (qml Skeleton)
struct SkeletonCard: View {
    let style: String
    let cardW: CGFloat
    let u: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 16 * u) {
            RoundedRectangle(cornerRadius: 18 * u).fill(Theme.skeleton)
                .frame(width: cardW, height: style == "poster" ? cardW * 1.5 : cardW * 9 / 16)
            if style != "poster" {
                Capsule().fill(Theme.skeleton).frame(width: cardW * 0.6, height: 20 * u)
                Capsule().fill(Theme.skeleton).frame(width: cardW * 0.4, height: 16 * u)
            }
        }
        .skeletonWait()
    }
}

/// a placeholder only for a real wait: it comes in once the wait has gone on a moment, so an answer
/// from memory or the cache (a tab switched back, a title opened again) never flashes it (qml SkeletonBar)
private struct SkeletonWait: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var shown = false
    /// what still isn't here after that isn't coming soon: breathing draws every frame
    @State private var late = false
    func body(content: Content) -> some View {
        // it breathes while something is on its way: offline nothing is
        // (under a phone's setup nobody sees it)
        let on = shown && !late && !still && Net.shared.online && (!Platform.ios || Platform.tv || AppModel.current?.setup == nil)
        content
            .animation(on ? .easeInOut(duration: 0.8).repeatForever(autoreverses: true) : .easeOut(duration: 0.2)) { $0.opacity(on ? 0.45 : 1) }
            .opacity(shown ? 1 : 0)
            .task {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.16)) { shown = true }
                try? await Task.sleep(for: .seconds(20))
                if !Task.isCancelled { late = true }
            }
    }
}

extension View {
    func skeletonWait() -> some View { modifier(SkeletonWait()) }
}

/// a text's place until it's here: a bar per line, each a share of the width
struct WaitLines: View {
    let widths: [CGFloat]
    let width: CGFloat
    let height: CGFloat
    let gap: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: gap) {
            ForEach(widths, id: \.self) { w in Capsule().fill(Theme.skeleton).frame(width: width * w, height: height) }
        }
        .skeletonWait()
    }
}

/// placeholder cards in a grid's cells (library, search) while it loads, laid out like PosterGrid
struct SkeletonGrid: View {
    let style: String
    let cols: Int
    let cellW: CGFloat
    let cellH: CGFloat
    let height: CGFloat
    let cardW: CGFloat
    let u: CGFloat

    var body: some View {
        let lines = max(1, Int((height / cellH).rounded(.up)))
        ZStack(alignment: .topLeading) {
            ForEach(0..<cols * lines, id: \.self) { i in
                SkeletonCard(style: style, cardW: cardW, u: u)
                    .offset(x: CGFloat(i % cols) * cellW + 20 * u, y: CGFloat(i / cols) * cellH + 20 * u)
            }
        }
        .frame(width: CGFloat(cols) * cellW, height: height, alignment: .topLeading)
        .clipped()
    }
}
