import SwiftUI

/// one key, address or login typed in setup / settings (qml KeyEntry): the glass keyboard (pad,
/// remote), a real keyboard or cmd+v. `check` runs on done; its answer stays on the card until it works
@MainActor @Observable
final class KeyEntryModel {
    var title = ""
    var hint = ""
    var placeholder = ""
    var secret = false
    var text = ""
    var status = ""
    var busy = false
    var ok = false
    var isOpen = false
    /// done with nothing typed is an answer too (clears a list)
    var allowEmpty = false
    /// osk | keys | ime (InputMode) | tv (apple tv: the system's own keyboard)
    var mode = "osk"
    /// apple tv: the system keyboard comes up each time this changes
    var tvOpen = 0
    /// apple tv: the card's done button has the focus (else the field: ok opens the keyboard)
    var tvOnDone = false
    let kb = KeyboardModel()
    @ObservationIgnored private var check: ((String) async -> (Bool, String))?
    var checks = false
    /// what to do with the value once it's in (the next card, a refresh)
    @ObservationIgnored private var after: ((String) -> Void)?
    /// back or a click beside the card (set after open)
    @ObservationIgnored var cancelled: (() -> Void)?

    init() {
        kb.enterLabel = L("done")
        kb.typed = { [weak self] t in
            guard let self, text.count < 4096 else { return }
            text += t
            status = ""
        }
        kb.special = { [weak self] n in
            guard let self else { return }
            switch n {
            case "backspace": if !text.isEmpty { text.removeLast() }
            case "clear": text = ""
            case "enter": submit()
            default: break
            }
            if !busy { status = "" }
        }
    }

    func open(title: String, hint: String = "", placeholder: String = "", secret: Bool = false, text: String = "", allowEmpty: Bool = false,
              check: ((String) async -> (Bool, String))? = nil, after: ((String) -> Void)? = nil) {
        self.title = title; self.hint = hint; self.placeholder = placeholder; self.secret = secret
        self.check = check; self.after = after; self.allowEmpty = allowEmpty
        checks = check != nil
        self.text = text; status = ""; busy = false; ok = false
        cancelled = nil
        kb.shift = false
        // in the language picked since the model was made
        kb.enterLabel = L("done")
        mode = InputMode.pick()
        #if os(tvOS)
        // the system's keyboard: dictation, and the iphone's "type on your phone" notification
        mode = "tv"
        tvOnDone = false
        tvOpen += 1
        #endif
        isOpen = true
    }

    func cancel() {
        isOpen = false
        after = nil
        let c = cancelled
        cancelled = nil
        c?()
    }

    func submit() {
        let v = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty || allowEmpty, !busy else { return }
        guard let check else { done(v); return }
        busy = true
        status = L("Checking…")
        Task {
            let (good, message) = await check(v)
            busy = false
            ok = good
            status = message.isEmpty ? (good ? L("Works") : L("That didn't work")) : message
            // the tick shows for a moment before the card goes
            if good {
                try? await Task.sleep(for: .milliseconds(700))
                done(v)
            }
        }
    }

    private func done(_ v: String) {
        isOpen = false
        let f = after
        after = nil
        f?(v)
    }

    func key(_ k: Key) -> Bool {
        if mode == "tv" {
            // the system keyboard is up: every key (a pad's too) is its own
            if SystemKeyboard.up { return true }
            // the field (ok: the keyboard again) or done under it (ok: answer)
            switch k {
            case .back: cancel()
            case .up: tvOnDone = false
            case .down: tvOnDone = true
            case .ok: if tvOnDone { submit() } else { tvOpen += 1 }
            default: break
            }
            return true
        }
        if k == .back { cancel(); return true }
        if mode != "osk" {
            // a remote or a pad took over: its key only brings the glass keyboard up
            if InputMode.remote { mode = "osk"; return true }
            if k == .ok { submit() }
            return true
        }
        _ = kb.key(k)
        return true
    }

    func typed(_ t: Typed) {
        // apple tv: a real keyboard types into the system's field
        if mode == "tv" { return }
        switch t {
        case .text(let s): if text.count < 4096 { text += s; status = "" }
        case .erase: if !text.isEmpty { text.removeLast(); status = "" }
        case .submit: submit()
        }
    }
}

extension AppModel {
    /// a service key: typed, checked with its service, kept (qml Setup / Settings enter())
    func enterCredential(_ key: String, then: @escaping () -> Void) {
        let t: [String: (String, String, String)] = [
            "TORBOX_API_KEY": (L("TorBox API key"), L("torbox.app › Settings › API key"), "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"),
            "REALDEBRID_API_KEY": (L("Real-Debrid API token"), L("real-debrid.com/apitoken, signed in"), L("API token")),
            "ALLDEBRID_API_KEY": (L("AllDebrid API key"), L("alldebrid.com › Account › API keys › Create"), L("API key")),
            "TMDB_API_KEY": (L("TMDB API key"), L("themoviedb.org › Settings › API › API Key (the short one)"), L("API key")),
            "OPENSUBTITLES_API_KEY": (L("OpenSubtitles API key"), L("opensubtitles.com › Consumers › New consumer › API key"), L("API key")),
        ]
        let (title, hint, placeholder) = t[key] ?? (key, "", "")
        entry.open(title: title, hint: hint, placeholder: placeholder,
                   check: { v in await AppModel.credential(key, v) }, after: { _ in then() })
    }

    /// the opensubtitles login: the username, then the password on a second card
    func enterOpenSubtitlesLogin(then: @escaping () -> Void) {
        entry.open(title: L("OpenSubtitles username"), placeholder: L("Username"), after: { [weak self] user in
            self?.entry.open(title: L("OpenSubtitles password"), placeholder: L("Password"), secret: true,
                             check: { v in await AppModel.credential("OPENSUBTITLES_LOGIN", ["username": user, "password": v]) },
                             after: { _ in then() })
        })
    }

    func enterTitloviLogin(then: @escaping () -> Void) {
        entry.open(title: L("Titlovi.com username"), placeholder: L("Username"), after: { [weak self] user in
            self?.entry.open(title: L("Titlovi.com password"), placeholder: L("Password"), secret: true,
                             check: { v in await AppModel.credential("TITLOVI_LOGIN", ["username": user, "password": v]) },
                             after: { _ in then() })
        })
    }

    static func credential(_ key: String, _ value: Any) async -> (Bool, String) {
        guard let d = try? await Core.shared.raw("setup.credential", ["key": key, "value": value]),
              let r = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return (false, L("Couldn't save it")) }
        var msg = r["message"] as? String ?? ""
        if let n = r["count"] { msg = msg.replacingOccurrences(of: "%1", with: "\(n)") }
        return (r["ok"] as? Bool == true, msg)
    }
}

struct KeyEntryView: View {
    @Environment(AppModel.self) private var app
    let model: KeyEntryModel
    /// the phone's keyboard: up each time this changes
    @State private var open = 0
    @State private var cardH: CGFloat = 0
    /// the room it has: the screen, or what's above a docked keyboard (never cut off under it)
    private func fit(_ u: CGFloat) -> CGFloat { cardH > 0 ? min(1, (min(app.size.height, app.keyboardTop) - 48 * u) / cardH) : 1 }

    var body: some View {
        let u = app.u
        // the content as wide as the keyboard (the same size everywhere)
        let inner = Theme.keyboardW * u
        let ime = model.mode == "ime", osk = model.mode == "osk", tvkb = model.mode == "tv"
        // a docked phone keyboard: up above it
        let lift = max(0, app.size.height / 2 + cardH * fit(u) / 2 + 24 * u - app.keyboardTop)
        // a phone's keyboard leaves little room: the hint gives up lines before everything shrinks
        let short = Platform.phone && app.keyboardTop.isFinite
        VStack(spacing: 22 * u) {
            Text(model.title).font(Theme.display(40 * u, .bold)).foregroundStyle(Theme.fg)
            if !model.hint.isEmpty {
                Text(model.hint).font(Theme.text(24 * u)).foregroundStyle(Theme.fg2)
                    .multilineTextAlignment(.center).lineLimit(short ? 2 : nil).fixedSize(horizontal: false, vertical: true)
            }
            // a finger: the phone's own field in the capsule (select, copy, paste from its menu)
            EntryField(text: model.text, placeholder: model.placeholder, secret: model.secret, active: model.isOpen && !(tvkb && model.tvOnDone), size: 26 * u, u: u,
                       ime: ime ? ImeField(text: model.text, secret: model.secret, open: open, shown: true, size: 26 * u, placeholder: model.placeholder,
                                             edited: { model.text = $0; model.status = "" }, done: { model.submit() }) : nil)
                .contentShape(.rect)
                // a finger on the field: the system's keyboard types (never both)
                .onTapGesture { if Theme.touch, !ime { model.mode = "ime"; open += 1 } }
                #if os(tvOS)
                .background {
                    if tvkb {
                        TVKeyField(text: model.text, secret: model.secret, prompt: model.placeholder.isEmpty ? model.title : model.placeholder,
                                   open: model.tvOpen, edited: { model.text = $0; model.status = "" },
                                   closed: { if !model.text.isEmpty { model.tvOnDone = true } },
                                   done: { model.submit() },
                                   // it wouldn't come up: the app's own keyboard instead
                                   failed: { model.mode = "osk" })
                    }
                }
                #endif
            // a fixed row where a check answers (else the card jumps); none without one
            if model.checks {
                Text(model.status).font(Theme.text(24 * u, .medium))
                    .foregroundStyle(model.ok ? Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255) : model.busy ? Theme.fg2 : Color(red: 1, green: 0x9F / 255, blue: 0x0A / 255))
                    .frame(height: 30 * u)
                    // a new line fades in rather than popping (qml Appear)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.18), value: model.status)
            }
            if tvkb {
                GlassButton(text: L("Done"), primary: true, focused: model.tvOnDone, u: u, loading: model.busy)
                Text(L("OK opens the keyboard, here or on your iPhone. Back closes this."))
                    .font(Theme.text(22 * u)).foregroundStyle(Theme.fg3)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            } else if !osk {
                // the phone's or a real keyboard: no done of ours on it; keys are long, pasting is how they arrive
                HStack(spacing: 20 * u) {
                    // the system's paste button: no "allow paste" prompt each time (a mac has cmd+v)
                    #if !os(macOS)
                    PasteKey(u: u) { model.text += $0.trimmingCharacters(in: .whitespacesAndNewlines); model.status = "" }
                    #endif
                    GlassButton(text: L("Done"), primary: true, focused: false, u: u, loading: model.busy)
                        .onTap { model.submit() }
                }
                if !ime {
                    Text(L("⌘V pastes, Return is done, Esc closes this."))
                        .font(Theme.text(22 * u)).foregroundStyle(Theme.fg3)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                KeyboardView(model: model.kb, u: u / 2, width: inner, active: true)
                // apple tv: no clipboard
                Text(Platform.tv ? L("A real keyboard works too. Back closes this.") : L("A real keyboard works too, and ⌘V pastes. Back closes this."))
                    .font(Theme.text(22 * u)).foregroundStyle(Theme.fg3)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: inner)
        .padding(48 * u)
        .panelGlass(56 * u, u: u)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardH = $0 }
        // a phone with the glass keyboard (a pad): the whole card in view
        .fixedSize()
        .scaleEffect(fit(u))
        .frame(width: (inner + 96 * u) * fit(u), height: cardH > 0 ? cardH * fit(u) : nil)
        .offset(y: -lift)
        // in the middle of the app, part of it (not a window of its own in the corner)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { if ime { open += 1 } }
    }
}

/// the system's own keyboard is up (apple tv): its keys go to it, not to the app
@MainActor
enum SystemKeyboard {
    static var up = false
}

#if os(tvOS)
import UIKit

/// apple tv: an unseen field whose keyboard is the system's full-screen one (dictation, a paired
/// keyboard, and the iphone's "type on your phone" notification). `open` changing brings it up; its
/// done answers, back (menu) only closes it and the card stays with what was typed
struct TVKeyField: UIViewRepresentable {
    let text: String
    let secret: Bool
    let prompt: String
    let open: Int
    let edited: (String) -> Void
    /// the keyboard went away (done or back)
    let closed: () -> Void
    let done: () -> Void
    let failed: () -> Void

    func makeUIView(context: Context) -> UITextField {
        let f = UITextField()
        f.alpha = 0.02
        f.autocorrectionType = .no
        f.spellCheckingType = .no
        f.autocapitalizationType = .none
        f.returnKeyType = .done
        f.keyboardAppearance = .dark
        f.delegate = context.coordinator
        f.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return f
    }

    func updateUIView(_ f: UITextField, context: Context) {
        context.coordinator.owner = self
        f.isSecureTextEntry = secret
        f.placeholder = prompt
        if f.text != text { f.text = text }
        if context.coordinator.opened != open {
            context.coordinator.opened = open
            DispatchQueue.main.async {
                // the remote's presses go to the system while it's up (TVApp)
                SystemKeyboard.up = true
                if !f.becomeFirstResponder() {
                    SystemKeyboard.up = false
                    failed()
                }
            }
        }
    }

    static func dismantleUIView(_ f: UITextField, coordinator: Coordinator) {
        f.resignFirstResponder()
        SystemKeyboard.up = false
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var owner: TVKeyField
        var opened = 0
        private var returned = false
        init(_ o: TVKeyField) { owner = o }
        @objc func changed(_ f: UITextField) {
            let t = String((f.text ?? "").prefix(4096))
            MainActor.assumeIsolated { owner.edited(t) }
        }
        func textFieldShouldReturn(_ f: UITextField) -> Bool {
            returned = true
            return true
        }
        func textFieldDidEndEditing(_ f: UITextField) {
            let t = String((f.text ?? "").prefix(4096))
            let answer = returned
            returned = false
            MainActor.assumeIsolated {
                SystemKeyboard.up = false
                owner.edited(t)
                owner.closed()
                if answer { owner.done() }
            }
        }
    }
}
#endif

/// paste without the system asking each time (a read from code does): the system's button,
/// in the card's capsule look
struct PasteKey: View {
    let u: CGFloat
    let got: (String) -> Void
    var body: some View {
        #if os(tvOS)
        EmptyView()
        #else
        PasteButton(payloadType: String.self) { s in
            guard let t = s.first else { return }
            Task { @MainActor in got(t) }
        }
        .labelStyle(.titleOnly)
        .buttonBorderShape(.capsule)
        .controlSize(.extraLarge)
        .tint(Color(white: 0.26))
        .font(Theme.display(27 * u, .semibold))
        #endif
    }
}

/// a typed value on a card (qml KeyEntry / ProfileAdd): a capsule, the end of a long one shown
/// a field's line (qml FieldText): what's typed (or a dim placeholder) and a blinking caret where
/// typing goes on. solid while keys come in, blinking once they stop
struct FieldLine: View {
    let text: String
    let placeholder: String
    var secret = false
    let active: Bool
    let size: CGFloat
    let u: CGFloat
    @State private var typedAt = Date()

    var body: some View {
        let shown = text.isEmpty ? placeholder : secret ? String(repeating: "•", count: text.count) : text
        HStack(spacing: 3 * u) {
            // empty: the caret first, where the first letter will go
            if text.isEmpty { caret.padding(.trailing, 6 * u) }
            Text(shown).font(Theme.display(size, .medium)).foregroundStyle(text.isEmpty ? Theme.fg3 : Theme.fg)
                .lineLimit(1).truncationMode(.head)
            if !text.isEmpty { caret }
        }
        .onChange(of: text) { typedAt = Date() }
        .onChange(of: active) { typedAt = Date() }
    }

    private var caret: some View {
        // ten seconds without a key: it stays lit, so the screen can rest
        TimelineView(.explicit((0...20).map { typedAt.addingTimeInterval(0.53 * Double($0)) })) { ctx in
            let on = Int((ctx.date.timeIntervalSince(typedAt) / 0.53).rounded()) % 2 == 0
            Capsule().fill(Theme.fg)
                .frame(width: 3 * u, height: size * 1.15)
                .opacity(active && on ? 1 : 0)
        }
        .frame(width: 3 * u)
    }
}

struct EntryField: View {
    let text: String
    let placeholder: String
    var secret = false
    let active: Bool
    let size: CGFloat
    let u: CGFloat
    /// the phone's own field in place of the drawn line
    var ime: ImeField?

    var body: some View {
        Group {
            if let ime { ime.frame(maxWidth: .infinity) } else {
                FieldLine(text: text, placeholder: placeholder, secret: secret, active: active, size: size, u: u)
            }
        }
            .padding(.horizontal, 28 * u)
            .frame(maxWidth: .infinity, minHeight: 64 * u, maxHeight: 64 * u, alignment: .leading)
            .background {
                Capsule().fill(Color.white.opacity(0.1))
                    .overlay { Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1 * u) }
            }
    }
}

#if os(macOS)
import AppKit

/// a real field for a mouse or a keyboard (qml EditLine): select with the mouse, copy, cut, paste,
/// undo. focus bumped = take the keys with the caret at the end; holds false = let them go
struct EditLine: NSViewRepresentable {
    let text: String
    let placeholder: String
    let size: CGFloat
    let focus: Int
    let holds: Bool
    let edited: (String) -> Void
    let done: () -> Void
    let focused: (Bool) -> Void

    final class Field: NSTextField {
        var took: (() -> Void)?
        override func becomeFirstResponder() -> Bool {
            let ok = super.becomeFirstResponder()
            if ok {
                (currentEditor() as? NSTextView)?.insertionPointColor = .white
                took?()
            }
            return ok
        }
    }

    func makeNSView(context: Context) -> NSTextField {
        let f = Field()
        f.took = { [weak c = context.coordinator] in MainActor.assumeIsolated { c?.owner.focused(true) } }
        f.isBordered = false
        f.isBezeled = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.textColor = .white
        f.font = .systemFont(ofSize: size, weight: .medium)
        f.usesSingleLineMode = true
        f.lineBreakMode = .byClipping
        f.cell?.isScrollable = true
        f.cell?.wraps = false
        f.delegate = context.coordinator
        context.coordinator.focus = focus
        return f
    }

    func updateNSView(_ f: NSTextField, context: Context) {
        context.coordinator.owner = self
        f.font = .systemFont(ofSize: size, weight: .medium)
        f.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .foregroundColor: NSColor.white.withAlphaComponent(0.42), .font: NSFont.systemFont(ofSize: size, weight: .medium)])
        if f.stringValue != text { f.stringValue = text }
        // bumped, or the focus came back to it (down from the bar, back from a title)
        let back = holds && !context.coordinator.held
        context.coordinator.held = holds
        if context.coordinator.focus != focus || back {
            context.coordinator.focus = focus
            DispatchQueue.main.async {
                guard let w = f.window else { return }
                if f.currentEditor() == nil { w.makeFirstResponder(f) }
                // the field selects everything as it takes the focus: the caret goes to the end instead
                f.currentEditor()?.selectedRange = NSRange(location: (f.stringValue as NSString).length, length: 0)
            }
        }
        if !holds, f.currentEditor() != nil {
            DispatchQueue.main.async { if f.currentEditor() != nil { f.window?.makeFirstResponder(nil) } }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var owner: EditLine
        var focus = 0
        var held = false
        init(_ o: EditLine) { owner = o }

        func controlTextDidChange(_ n: Notification) {
            guard let f = n.object as? NSTextField else { return }
            MainActor.assumeIsolated { owner.edited(f.stringValue) }
        }
        func controlTextDidEndEditing(_ n: Notification) {
            MainActor.assumeIsolated { owner.focused(false) }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            if sel == #selector(NSResponder.insertNewline(_:)) {
                MainActor.assumeIsolated { owner.done() }
                return true
            }
            return false
        }
    }
}
#endif
