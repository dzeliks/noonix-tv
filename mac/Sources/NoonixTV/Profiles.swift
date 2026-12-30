#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// who's watching (qml Main's profile picker): the profiles in a line, then "add profile", and
/// "auto sign in" under them; menu on a profile edits it
@MainActor @Observable
final class PickerModel {
    var index = 0
    /// the focus is on "auto sign in"
    var onAuto = false

    init(app: AppModel) {
        index = app.profiles?.profiles.firstIndex { $0.id == app.profiles?.current } ?? 0
    }

    func key(_ k: Key, app: AppModel) {
        let count = (app.profiles?.profiles.count ?? 0) + 1
        if onAuto {
            switch k {
            case .up: onAuto = false
            case .ok: app.setAutoLogin(!app.autoLogin)
            case .back: app.closePicker()
            default: break
            }
            return
        }
        switch k {
        case .left: index = max(0, index - 1)
        case .right: index = min(count - 1, index + 1)
        case .down: onAuto = true
        case .ok: activate(index, app: app)
        case .menu: if let p = app.profiles?.profiles[safe: index] { app.editProfile(p) }
        case .back: app.closePicker()
        default: break
        }
    }

    func activate(_ i: Int, app: AppModel) {
        index = i
        guard let list = app.profiles?.profiles else { return }
        if i >= list.count { app.addProfile(); return }
        Task { await app.selectProfile(list[i]) }
    }
}

struct ProfilePicker: View {
    @Environment(AppModel.self) private var app
    let model: PickerModel
    /// the profile a finger is down on
    @GestureState private var downAt: Int?
    /// the profile under the mouse: only that one is lit for it
    @State private var overAt: Int?
    /// the one just picked: it stays ringed (pressed in, for a finger) until the picker goes
    @State private var chosen: Int?

    var body: some View {
        let u = app.u
        let list = app.profiles?.profiles ?? []
        let editing = app.profileEdit != nil
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            // a click in the empty space beside the profiles goes back
            Color.black.opacity(0.74).contentShape(.rect).onTapGesture { if !editing { app.closePicker() } }
            // the line of profiles sits in the middle, the title above it, the switch below. upright: two across
            let line = app.upright ? AnyLayout(PairsLayout(gap: 60 * u, down: 44 * u)) : AnyLayout(HStackLayout(alignment: .top, spacing: 60 * u))
            line {
                ForEach(0...list.count, id: \.self) { i in
                    let p = list[safe: i]
                    // a finger sees no focus, only the press (held in until it acts)
                    let pressed = Theme.touch && (downAt == i || chosen == i)
                    let foc = chosen == i || (Theme.touch ? downAt == i : Theme.lit(model.index == i && !model.onAuto && !editing, overAt == i))
                    VStack(spacing: 24 * u) {
                        ZStack {
                            if let p {
                                Avatar(colour: p.color, letter: String(p.name.prefix(1)).uppercased(), size: 200 * u, image: p.avatar)
                            } else {
                                Circle().fill(Color.white.opacity(foc ? 0.22 : 0.1))
                                    .overlay { Image(systemName: "plus").font(.system(size: 60 * u, weight: .semibold)).foregroundStyle(Theme.fg) }
                                    .frame(width: 200 * u, height: 200 * u)
                            }
                            Circle().stroke(.white, lineWidth: 6 * u).opacity(foc ? 1 : 0)
                                .animation(.easeOut(duration: 0.14), value: foc)
                            if let p, p.id == app.profiles?.current {
                                Circle().fill(Theme.accent).frame(width: 52 * u, height: 52 * u)
                                    .overlay { Image(systemName: "checkmark").font(.system(size: 24 * u, weight: .bold)).foregroundStyle(Theme.focusFg) }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                                    .padding(4 * u)
                            }
                        }
                        .frame(width: 200 * u, height: 200 * u)
                        .scaleEffect(pressed ? 0.94 : foc ? 1.12 : 1)
                        .animation(pressed ? .easeOut(duration: 0.12) : Theme.lift, value: foc)
                        .animation(.easeOut(duration: 0.12), value: pressed)
                        Text(p?.name ?? L("Add Profile"))
                            .font(Theme.display(32 * u, .semibold))
                            .foregroundStyle(foc || Theme.touch ? Theme.fg : Theme.fg2)
                            .lineLimit(1)
                    }
                    .frame(width: 240 * u)
                    .contentShape(.rect)
                    .mouseMoves { phase in if case .active = phase, Input.hoverLive, !editing { if model.onAuto { model.onAuto = false }; if model.index != i { model.index = i } } }
                    .hover { inside in overAt = inside ? i : overAt == i ? nil : overAt }
                    .onTapGesture {
                        guard chosen == nil else { return }
                        chosen = i
                        if Theme.touch { Haptics.soft(0.9) }
                        // the press shows before the picker moves on
                        Task {
                            try? await Task.sleep(for: .milliseconds(Theme.touch ? 130 : 60))
                            model.activate(i, app: app)
                            // still up (a switch that failed): let it go
                            try? await Task.sleep(for: .seconds(1.5))
                            if !editing { chosen = nil }
                        }
                    }
                    #if os(iOS)
                    .simultaneousGesture(DragGesture(minimumDistance: 0).updating($downAt) { _, d, _ in d = i })
                    #endif
                }
            }
            // back from adding or editing one: nothing stays picked
            .onChange(of: editing) { if !editing { chosen = nil } }
            // short screens: no slack under the names, so the gaps above and below match
            .frame(height: app.upright ? nil : (app.short ? 270 : 320) * u, alignment: .top)
            .overlay(alignment: .top) {
                Text(L("Who's watching?")).font(Theme.display(56 * u, .bold)).foregroundStyle(Theme.fg)
                    .fixedSize()
                    .alignmentGuide(.top) { $0[.bottom] + (app.short ? 72 : 96) * u }
            }
            .overlay(alignment: .bottom) {
                SettingsRow(line: .init(label: L("Auto sign in"), checkable: true, checked: app.autoLogin),
                            focused: model.onAuto && !editing, u: u * 1.15, small: true)
                    .fixedSize()
                    .alignmentGuide(.bottom) { $0[.top] - (app.short ? 24 : 64) * u }
                    .mouseMoves { phase in if case .active = phase, Input.hoverLive, !editing { if !model.onAuto { model.onAuto = true } } }
                    .onTap(.select) { app.setAutoLogin(!app.autoLogin) }
            }
        }
    }
}

/// two across, down the page; one alone at the end sits in the middle
private struct PairsLayout: Layout {
    let gap: CGFloat
    let down: CGFloat

    private func cell(_ s: Subviews) -> CGSize {
        s.reduce(CGSize.zero) { let z = $1.sizeThatFits(.unspecified); return CGSize(width: max($0.width, z.width), height: max($0.height, z.height)) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let c = cell(subviews), rows = CGFloat((subviews.count + 1) / 2)
        return CGSize(width: 2 * c.width + gap, height: rows * c.height + max(0, rows - 1) * down)
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let c = cell(subviews)
        for (i, v) in subviews.enumerated() {
            let alone = i % 2 == 0 && i == subviews.count - 1
            v.place(at: CGPoint(x: b.minX + (alone ? 0.5 : CGFloat(i % 2)) * (c.width + gap), y: b.minY + CGFloat(i / 2) * (c.height + down)), proposal: ProposedViewSize(c))
        }
    }
}

/// a new profile or an edit of one (qml ProfileAdd): a name on the glass keyboard (or a real one)
/// and a look: one of the colours or a picture from the avatars folder
@MainActor @Observable
final class ProfileEditModel {
    static let colours = ["green", "pink", "blue", "orange", "purple"]
    var name = "" { didSet { kb.shift = name.isEmpty } }
    var editId = 0
    var files: [String] = []
    var dir = ""
    @ObservationIgnored private var fullDir = ""
    var choice = 0 { didSet { if choice < Self.colours.count { lastColour = Self.colours[choice] } } }
    /// a phone or an ipad: the last look is "+", a picture from its photos
    static let canPick = Platform.ios && !Platform.tv
    var lastColour = "green"
    /// the focus is on the looks (else the keyboard)
    var onLooks = false
    /// osk | keys | ime (InputMode)
    var mode = "osk"
    let kb = KeyboardModel()
    @ObservationIgnored var done: (Profile, Bool) -> Void = { _, _ in }
    @ObservationIgnored var cancel: () -> Void = {}

    var choices: [String] { Self.colours + files + (Self.canPick ? ["+"] : []) }
    var picking: Bool { choices[safe: choice] == "+" }
    var pictured: Bool { choice >= Self.colours.count && !picking }
    var colour: String { pictured ? lastColour : Self.colours[choice] }
    var avatar: String { pictured ? choices[choice] : "" }

    init() {
        kb.enterLabel = L("done")
        kb.shift = true
        kb.typed = { [weak self] t in if let self, name.count < 20 { name += t } }
        kb.special = { [weak self] n in
            guard let self else { return }
            switch n {
            case "backspace": if !name.isEmpty { name.removeLast() }
            case "clear": name = ""
            case "enter": create()
            default: break
            }
        }
        kb.leave = { [weak self] d in if d == "up" { self?.onLooks = true } }
    }

    private func loadFiles(_ then: (() -> Void)? = nil) {
        Task {
            if let d = try? await Core.shared.raw("profiles.avatars"),
               let r = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                files = r["files"] as? [String] ?? []
                fullDir = r["dir"] as? String ?? ""
                dir = fullDir.replacingOccurrences(of: NSHomeDirectory(), with: "~")
            }
            then?()
        }
    }

    func pickPhoto() {
        #if os(iOS)
        guard !fullDir.isEmpty else { return }
        PhotoPick.open(into: fullDir) { [weak self] path in
            guard let self, let path else { return }
            guard !path.isEmpty else { AppModel.current?.toast(L("Couldn't read that file")); return }
            loadFiles { [weak self] in
                guard let self, let i = files.firstIndex(of: path) else { return }
                withAnimation(.snappy(duration: 0.3)) { self.choice = Self.colours.count + i }
            }
        }
        #endif
    }
    static func picked(_ file: String) -> Bool { (file as NSString).lastPathComponent.hasPrefix("picture-") }
    /// held: a picture picked here goes again
    func unpick(_ i: Int) {
        guard let f = choices[safe: i], i >= Self.colours.count, Self.picked(f) else { return }
        Haptics.pop()
        let was = choice
        Task {
            guard let d = try? await Core.shared.raw("profiles.removeAvatar", ["file": f]),
                  let r = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
            withAnimation(.snappy(duration: 0.3)) {
                choice = was == i ? max(0, Self.colours.firstIndex(of: lastColour) ?? 0) : was > i ? was - 1 : was
                files = r["files"] as? [String] ?? []
            }
        }
    }

    func open(taken: [String]) {
        name = ""; editId = 0; onLooks = false
        mode = InputMode.pick()
        let free = Self.colours.firstIndex { !taken.contains($0) }
        choice = free ?? taken.count % Self.colours.count
        loadFiles()
    }

    func openEdit(_ p: Profile) {
        name = p.name; editId = p.id; onLooks = false
        mode = InputMode.pick()
        choice = max(0, Self.colours.firstIndex(of: p.color) ?? 0)
        loadFiles { [weak self] in
            guard let self, let a = p.avatar, let i = files.firstIndex(of: a) else { return }
            choice = Self.colours.count + i
        }
    }

    func create() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        let fields: [String: Any] = ["name": n, "color": colour, "avatar": avatar]
        Task {
            if editId != 0 {
                guard (try? await Core.shared.raw("profiles.update", fields.merging(["id": editId]) { a, _ in a })) != nil else { return }
                done(Profile(id: editId, name: n, color: colour, trakt: "", avatar: avatar), true)
            } else {
                guard let d = try? await Core.shared.raw("profiles.add", fields),
                      let r = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                      let id = (r["id"] as? NSNumber)?.intValue else { return }
                done(Profile(id: id, name: n, color: colour, trakt: "", avatar: avatar), false)
            }
        }
    }

    /// a click beside the card keeps what's typed (back still cancels)
    func outside() {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { cancel() } else { create() }
    }

    func key(_ k: Key) -> Bool {
        if k == .back { cancel(); return true }
        // a remote or a pad took over: its key only brings the glass keyboard up
        if mode != "osk", InputMode.remote { mode = "osk"; return true }
        if onLooks {
            switch k {
            case .left: choice = max(0, choice - 1)
            case .right: choice = min(choices.count - 1, choice + 1)
            case .ok where picking: pickPhoto()
            case .down, .ok: onLooks = false
            default: break
            }
            return true
        }
        if mode != "osk" {
            if k == .up { onLooks = true } else if k == .ok { create() }
            return true
        }
        _ = kb.key(k)
        return true
    }

    func typed(_ t: Typed) {
        switch t {
        case .text(let s): if name.count < 20 { name += s }
        case .erase: if !name.isEmpty { name.removeLast() }
        case .submit: create()
        }
    }
}

struct ProfileEditView: View {
    @Environment(AppModel.self) private var app
    let model: ProfileEditModel
    /// under the mouse: a click picks it, hovering only shows it
    @State private var pointedLook: Int?
    @State private var open = 0
    @State private var cardH: CGFloat = 0
    @State private var shown = false
    /// the phone's keyboard is on its way: the card goes where it'll fit over it at once (as high as it was last
    /// time), not to the middle and up again
    @State private var coming = false
    @Namespace private var ring

    /// where the keyboard's top is, or is about to be
    private var floor: CGFloat {
        if app.keyboardTop.isFinite { return min(app.size.height, app.keyboardTop) }
        return coming ? app.size.height - Self.keyboard(app.size) : app.size.height
    }
    /// how high the phone's keyboard was the last time, held this way
    private static func key(_ s: CGSize) -> String { s.height > s.width ? "keyboard_h_up" : "keyboard_h_side" }
    private static func keyboard(_ s: CGSize) -> CGFloat {
        let k = UserDefaults.standard.double(forKey: key(s))
        return k > 0 ? k : s.height > s.width ? (Platform.phone ? 336 : 400) : (Platform.phone ? 210 : 470)
    }

    var body: some View {
        let u = app.u
        let ime = model.mode == "ime", osk = model.mode == "osk"
        // the content as wide as the keyboard (the same size everywhere)
        let inner = Theme.keyboardW * u
        // a phone on its side with its keyboard up: the face beside the rest, there's no height for both
        let side = Platform.phone && !app.upright && ime
        let face = (side ? 190 : ime && app.upright ? 200 : 150) * u
        let W = side ? inner + face + 56 * u : inner
        // right on top of the phone's keyboard, the button under the thumb; without one in the middle
        let up = ime && floor < app.size.height - 1, gap: CGFloat = 14
        let room = up ? floor - gap - max(gap, Theme.safeTop + 6) : floor - 24 * u - max(24 * u, Theme.safeTop)
        let k = cardH > 0 ? min(1, room / cardH) : 1
        let rest = up ? floor - gap - cardH * k / 2 - app.size.height / 2 : (floor - app.size.height) / 2
        ZStack {
            // beside it: keeps what's typed
            Color.black.opacity(shown ? 0.5 : 0.001).contentShape(.rect).onTapGesture { model.outside() }
                .animation(.easeOut(duration: 0.25), value: shown)
            Group {
                if side {
                    HStack(spacing: 56 * u) {
                        VStack(spacing: 22 * u) { title(u); avatar(face, u) }.frame(width: face)
                        VStack(spacing: 22 * u) { looks(inner, u); hints(osk: osk, ime: ime, u); field(ime, u); actions(inner, osk: osk, ime: ime, u) }.frame(width: inner)
                    }
                } else {
                    VStack(spacing: 26 * u) {
                        title(u)
                        avatar(face, u)
                        looks(inner, u)
                        hints(osk: osk, ime: ime, u)
                        field(ime, u)
                        actions(inner, osk: osk, ime: ime, u)
                    }
                }
            }
            .frame(width: W)
            .padding(48 * u)
            .panelGlass(56 * u, u: u, lift: -0.22)
            .contentShape(.rect(cornerRadius: 56 * u))
            .onTapGesture {}
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardH = $0 }
            .fixedSize()
            // one piece: it comes up, and moves with the keyboard, whole
            .geometryGroup()
            .scaleEffect(k * (shown ? 1 : 0.9))
            .opacity(shown ? 1 : 0)
            .offset(y: rest + (shown ? 0 : 46 * u))
            .animation(.smooth(duration: 0.32), value: floor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            coming = ime
            Task {
                // laid out first: built during its own animation it lost half the frames
                await calm()
                withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { shown = true }
                guard ime else { return }
                open += 1
                // a real keyboard is connected: none comes up
                try? await Task.sleep(for: .milliseconds(1200))
                coming = false
            }
        }
        .onChange(of: app.keyboardTop) { _, t in
            guard t.isFinite, t < app.size.height else { return }
            coming = false
            UserDefaults.standard.set(Double(app.size.height - t), forKey: Self.key(app.size))
        }
    }

    private func title(_ u: CGFloat) -> some View {
        Text(model.editId != 0 ? L("Edit Profile") : L("New Profile")).font(Theme.display(40 * u, .bold)).foregroundStyle(Theme.fg)
            .lineLimit(1).fixedSize()
    }

    /// how it'll look; on a phone a tap on it picks a photo
    private func avatar(_ size: CGFloat, _ u: CGFloat) -> some View {
        ZStack {
            Avatar(colour: model.colour, letter: String(model.name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased(),
                   size: size, image: model.avatar)
                .id(model.colour + model.avatar)
                .transition(.scale(scale: 0.86).combined(with: .opacity))
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.34, dampingFraction: 0.7), value: model.colour + model.avatar)
        .shadow(color: .black.opacity(0.35), radius: 22 * u, y: 12 * u)
        .overlay(alignment: .bottomTrailing) {
            if ProfileEditModel.canPick {
                Image(systemName: "camera.fill").font(.system(size: 21 * u, weight: .semibold)).foregroundStyle(Theme.focusFg)
                    .frame(width: 50 * u, height: 50 * u)
                    .background { Circle().fill(.white) }
                    .shadow(color: .black.opacity(0.3), radius: 8 * u, y: 3 * u)
                    .offset(x: 4 * u, y: 4 * u)
            }
        }
        .contentShape(.circle)
        .modifier(RowPress())
        .onTapGesture { if ProfileEditModel.canPick { Haptics.soft(0.6); model.pickPhoto() } }
        .accessibilityLabel(ProfileEditModel.canPick ? L("Choose a photo") : "")
        .accessibilityHidden(!ProfileEditModel.canPick)
    }

    /// the looks: the colours, then the pictures
    private func looks(_ inner: CGFloat, _ u: CGFloat) -> some View {
        let count = CGFloat(model.choices.count), colours = ProfileEditModel.colours.count
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 18 * u) {
                    ForEach(Array(model.choices.enumerated()), id: \.element) { i, c in
                        let on = i == model.choice, foc = on && model.onLooks
                        let pointed = pointedLook == i
                        ZStack {
                            if c == "+" {
                                Circle().fill(.white.opacity(0.12)).frame(width: 64 * u, height: 64 * u)
                                    .overlay { Image(systemName: "photo.badge.plus").font(.system(size: 25 * u, weight: .medium)).foregroundStyle(Theme.fg) }
                            } else {
                                Avatar(colour: i < colours ? c : model.lastColour, letter: "", size: 64 * u, image: i < colours ? nil : c)
                                    .scaleEffect(foc || pointed ? 1.14 : on ? 0.92 : 1)
                            }
                            // it goes from one to the next
                            if on {
                                Circle().stroke(.white.opacity(foc || Theme.touch ? 1 : 0.6), lineWidth: 4 * u).frame(width: 80 * u, height: 80 * u)
                                    .matchedGeometryEffect(id: "ring", in: ring)
                            } else if pointed {
                                Circle().stroke(.white.opacity(0.3), lineWidth: 4 * u).frame(width: 80 * u, height: 80 * u)
                            }
                        }
                        .frame(width: 72 * u, height: 92 * u)
                        .id(i)
                        .contentShape(.rect)
                        .hover { inside in pointedLook = inside ? i : pointedLook == i ? nil : pointedLook }
                        .modifier(RowPress())
                        .onTapGesture {
                            if c == "+" { Haptics.soft(0.6); model.pickPhoto(); return }
                            if model.choice != i { Haptics.select() }
                            model.choice = i; model.onLooks = false
                        }
                        #if !os(tvOS)
                        .onLongPressGesture(minimumDuration: 0.45) { if Theme.touch { model.unpick(i) } }
                        #endif
                    }
                }
                .padding(.horizontal, 10 * u)
                .animation(.spring(response: 0.32, dampingFraction: 0.78), value: model.choice)
            }
            .scrollIndicators(.never)
            .frame(width: min(inner, count * 90 * u - 18 * u + 20 * u), height: 92 * u)
            .onChange(of: model.choice) { if !Input.pointerHolds { withAnimation(.easeOut(duration: 0.22)) { proxy.scrollTo(model.choice, anchor: .center) } } }
        }
    }

    private func field(_ ime: Bool, _ u: CGFloat) -> some View {
        EntryField(text: model.name, placeholder: L("Name"), active: true, size: 28 * u, u: u,
                   ime: ime ? ImeField(text: model.name, limit: 20, open: open, words: true, shown: true, size: 28 * u, placeholder: L("Name"),
                                         edited: { model.name = $0 }, done: { model.create() }) : nil)
            .contentShape(.rect)
            .onTapGesture {
                model.onLooks = false
                // a finger on the field: the system's keyboard types (never both)
                if Theme.touch, !ime { model.mode = "ime"; open += 1 }
            }
    }

    @ViewBuilder private func actions(_ inner: CGFloat, osk: Bool, ime: Bool, _ u: CGFloat) -> some View {
        let empty = model.name.trimmingCharacters(in: .whitespaces).isEmpty
        if !osk {
            // the phone's or a real keyboard: no done of ours on it (does what a click beside the card does)
            GlassButton(text: model.editId != 0 ? L("Save") : L("Create"), primary: true, focused: false, u: u, width: Theme.touch ? inner : nil)
                .opacity(empty ? 0.4 : 1)
                .animation(.easeOut(duration: 0.18), value: empty)
                .onTap { model.create() }
        } else {
            KeyboardView(model: model.kb, u: u / 2, width: inner, active: !model.onLooks)
        }
    }

    /// under the looks: the button or the keyboard is the card's last line
    @ViewBuilder private func hints(osk: Bool, ime: Bool, _ u: CGFloat) -> some View {
        if osk {
            hint(Platform.tv ? L("Up to pick a colour.") : L("Up to pick a colour or a picture. Pictures: PNG or JPG files in %1", Platform.ios ? "Files › Noonix TV › Avatars" : model.dir), u)
        } else if !ime {
            hint(Platform.ios ? L("Click a colour above.") : L("Click a colour or a picture above. Pictures: PNG or JPG files in %1", model.dir), u)
        } else if model.files.contains(where: ProfileEditModel.picked), app.upright {
            hint(L("Hold a picture to remove it"), u)
        }
    }

    private func hint(_ t: String, _ u: CGFloat) -> some View {
        Text(t).font(Theme.text(22 * u)).foregroundStyle(Theme.fg3)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
}

/// apple's activity indicator (qml Spinner): eight rounded spokes, the lit one steps round
struct Spinner: View {
    let size: CGFloat
    var color = Color.white

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { ctx in
            let step = Int(ctx.date.timeIntervalSinceReferenceDate * 10) % 8
            ZStack {
                ForEach(0..<8, id: \.self) { i in
                    let age = (step - i + 8) % 8
                    Capsule().fill(color)
                        .frame(width: size * 0.09, height: size * 0.28)
                        .opacity(1 - Double(age) * 0.11)
                        .offset(y: -size * 0.36)
                        .rotationEffect(.degrees(Double(i) * 45))
                }
            }
            .frame(width: size, height: size)
        }
    }
}

/// trakt sign-in (qml TraktCode): the code big, polled until trakt says yes; back cancels
@MainActor @Observable
final class TraktCodeModel {
    let profile: Int
    let name: String
    var code: [String: Any]?
    /// signed in on a profile with a history here: what it has
    var local: [String: Any]?
    @ObservationIgnored private var poll: Task<Void, Never>?

    var userCode: String? { code?["user_code"] as? String }
    var url: String { code?["verification_url"] as? String ?? "trakt.tv/activate" }

    init(profile: Int, name: String) {
        self.profile = profile
        self.name = name
    }

    /// done(ok, the toast to show)
    func start(done: @escaping (Bool, String?) -> Void) {
        poll = Task {
            guard let data = try? await Core.shared.raw("trakt.deviceCode"),
                  let c = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let device = c["device_code"] as? String else {
                done(false, L("Trakt isn't answering"))
                return
            }
            code = c
            let every = (c["interval"] as? NSNumber)?.doubleValue ?? 5
            var left = Int(((c["expires_in"] as? NSNumber)?.doubleValue ?? 600) / every)
            while left > 0, !Task.isCancelled {
                left -= 1
                try? await Task.sleep(for: .seconds(every))
                if Task.isCancelled { return }
                do {
                    let r = try await Core.shared.raw("trakt.devicePoll", ["code": device, "profile": profile])
                    let o = try? JSONSerialization.jsonObject(with: r) as? [String: Any]
                    if o?["done"] as? Bool == true {
                        local = o?["local"] as? [String: Any]
                        done(true, L("Signed in to Trakt"))
                        return
                    }
                } catch {
                    done(false, L("That code didn't work"))
                    return
                }
            }
            if !Task.isCancelled { done(false, nil) }
        }
    }

    func cancel() { poll?.cancel() }
}

/// first trakt sign-in on a profile that already has a history here (qml TraktChoice).
/// back leaves both as they are
@MainActor @Observable
final class TraktChoiceModel {
    let profile: Int
    let local: [String: Any]
    var index = 1
    var busy = false

    init(profile: Int, local: [String: Any]) {
        self.profile = profile
        self.local = local
    }

    var summary: String {
        let n = { (k: String) in (self.local[k] as? NSNumber)?.intValue ?? 0 }
        return [("watched", "%1 watched"), ("progress", "%1 in progress"), ("library", "%1 in Library")]
            .filter { n($0.0) > 0 }.map { L($0.1, String(n($0.0))) }.joined(separator: "  ·  ")
    }
    let lines = [SettingsModel.Line(label: L("Overwrite with Trakt"), detail: L("Delete what's here and use Trakt's history"), act: "trakt"),
                 SettingsModel.Line(label: L("Merge"), detail: L("Add what's here to Trakt and keep both"), act: "merge"),
                 SettingsModel.Line(label: L("Use Local"), detail: L("Keep what's here, only new watches go to Trakt"), act: "local")]

    func pick(_ i: Int, app: AppModel) {
        guard !busy, let l = lines[safe: i] else { return }
        busy = true
        Task {
            let ok = (try? await Core.shared.raw("trakt.choose", ["profile": profile, "choice": l.act])) != nil
            busy = false
            guard ok else {
                app.toast(l.act == "merge" ? L("Trakt isn't answering") : L("Couldn't save it"))
                return
            }
            app.traktChoice = nil
            app.refreshLists()
        }
    }

    func key(_ k: Key, app: AppModel) {
        switch k {
        case .up: index = max(0, index - 1)
        case .down: index = min(lines.count - 1, index + 1)
        case .ok: pick(index, app: app)
        case .back: if !busy { app.traktChoice = nil; app.refreshLists() }
        default: break
        }
    }
}

struct TraktChoiceView: View {
    @Environment(AppModel.self) private var app
    let model: TraktChoiceModel

    var body: some View {
        let u = app.u
        ZStack {
            Color.black.opacity(0.4).contentShape(.rect).onTapGesture { model.key(.back, app: app) }
            VStack(alignment: .leading, spacing: 14 * u) {
                Text(L("This profile already has a history")).font(Theme.display(42 * u, .bold)).foregroundStyle(Theme.fg)
                Text(model.summary).font(Theme.text(27 * u, .medium)).foregroundStyle(Theme.fg2).padding(.bottom, 10 * u)
                VStack(spacing: 4 * u) {
                    ForEach(Array(model.lines.enumerated()), id: \.offset) { i, l in
                        SettingsRow(line: l, focused: model.index == i, u: u, grow: 1)
                            .opacity(model.busy ? 0.5 : 1)
                            .mouseMoves { phase in if case .active = phase, Input.hoverLive { if model.index != i { model.index = i } } }
                            .onTap { model.index = i; model.pick(i, app: app) }
                    }
                }
                Text(model.busy ? L("Sending it to Trakt…") : L("Back changes nothing"))
                    .font(Theme.text(22 * u)).foregroundStyle(Theme.fg3)
                    .frame(maxWidth: .infinity).padding(.top, 8 * u)
            }
            .padding(52 * u)
            .frame(width: app.fit(1040))
            .panelGlass(52 * u, u: u)
        }
    }
}

struct TraktCodeView: View {
    @Environment(AppModel.self) private var app
    let model: TraktCodeModel

    var body: some View {
        let u = app.u
        ZStack {
            Color.black.opacity(0.4).contentShape(.rect).onTapGesture { app.closeTrakt(false) }
            VStack(spacing: 14 * u) {
                Text(model.name.isEmpty ? L("Trakt") : L("Trakt for %1", model.name)).font(Theme.display(46 * u, .bold)).foregroundStyle(Theme.fg)
                TraktCodeLine(code: model.userCode, url: model.url, u: u, weight: .medium)
                    .padding(.bottom, 6 * u)
                Text(model.userCode ?? "· · · ·")
                    .font(Theme.rounded(96 * u, .bold)).tracking(10 * u)
                    // tracking trails the last letter too: the same in front keeps it centred
                    .padding(.leading, 10 * u)
                    .foregroundStyle(Theme.fg)
                    .selectable()
                Spinner(size: 44 * u)
                Text(L("Back cancels")).font(Theme.text(22 * u)).foregroundStyle(Theme.fg3)
            }
            .padding(.vertical, 60 * u)
            .frame(width: app.fit(980) - 120 * u)
            .padding(.horizontal, 60 * u)
            .panelGlass(52 * u, u: u)
        }
    }
}
