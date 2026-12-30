import SwiftUI

/// a profile as a .noonix file (qml ProfileSheet): export shows what goes in (watch history, keys
/// and the app's look and settings are choices) and saves it to the downloads folder; import shows what
/// the file adds before the new profile is made
@MainActor @Observable
final class ProfileSheetModel {
    /// export | import
    let mode: String
    /// profiles.exportSummary / profiles.importPreview
    let info: [String: Any]
    let profile: Int
    var watch = true
    var keys = false
    var look = true
    var busy = false
    /// the options, then the buttons' row
    var index = 0
    let place = CardPlace()
    @ObservationIgnored var imported: () -> Void = {}

    init(mode: String, info: [String: Any], profile: Int = -1) {
        self.mode = mode
        self.info = info
        self.profile = profile
        // adding one: the focus is on the button
        if mode == "import" { index = options.count }
    }

    var name: String { info["name"] as? String ?? "" }

    /// the picture: a file here (export) or the file's own (import, a data url)
    var picture: NSImage? {
        guard let s = info["image"] as? String, !s.isEmpty else { return nil }
        if s.hasPrefix("data:"), let comma = s.firstIndex(of: ",") {
            return Data(base64Encoded: String(s[s.index(after: comma)...])).flatMap(NSImage.init(data:))
        }
        return NSImage(contentsOfFile: s)
    }

    private func names(_ k: String) -> [String] { info[k] as? [String] ?? [] }
    private func count(_ f: String, _ list: [String]) -> String {
        Ln(f, list.count).replacingOccurrences(of: "%1", with: list.joined(separator: ", "))
    }

    var facts: [CardFact] {
        var out: [CardFact] = []
        let langs = names("languages").map(Lc), subs = names("subtitles").map(Lc)
        var l = langs.isEmpty ? "" : L("Audio: %1", langs.joined(separator: ", "))
        if !subs.isEmpty { l += (l.isEmpty ? "" : "  ·  ") + L("Subtitles: %1", subs.joined(separator: ", ")) }
        if !l.isEmpty { out.append(.init("speaker.wave.2", l)) }
        let ext = names("extensions"), ad = names("addons")
        if mode == "export" {
            if !ext.isEmpty { out.append(.init("puzzlepiece.extension", count("%n extension(s): %1", ext))) }
            if !ad.isEmpty { out.append(.init("globe", count("%n addon(s): %1", ad))) }
            if ext.isEmpty && ad.isEmpty { out.append(.init("puzzlepiece.extension", L("No addons or extensions"))) }
        } else {
            if !ext.isEmpty { out.append(.init("puzzlepiece.extension", count("Adds %n extension(s): %1", ext))) }
            if !ad.isEmpty { out.append(.init("globe", count("Adds %n addon(s): %1", ad))) }
            if info["torrents"] as? Bool == true { out.append(.init("arrow.triangle.2.circlepath", L("Its sources are torrents: they play only once you allow torrents"))) }
        }
        let patterns = (info["patterns"] as? NSNumber)?.intValue ?? 0
        if patterns > 0 { out.append(.init("checkmark", Ln(mode == "export" ? "%n release pattern(s)" : "Adds %n release pattern(s) to yours", patterns))) }
        if mode == "import" {
            if !names("keys").isEmpty { out.append(.init("key", L("Brings keys for %1", names("keys").joined(separator: ", ")))) }
            if !names("keptKeys").isEmpty { out.append(.init("key", L("Keeps the keys here for %1", names("keptKeys").joined(separator: ", ")))) }
            if let w = info["watch"] as? [String: Any] {
                out.append(.init("clock", Ln("With its watch history: %n title(s)", (w["titles"] as? NSNumber)?.intValue ?? 0)))
            } else {
                out.append(.init("clock", L("Without watch history")))
            }
        } else if !keys, !names("keyedAddons").isEmpty {
            out.append(.init("key", count("Leaves out %n address(es) that may hold a key: %1", names("keyedAddons"))))
        }
        if info["trakt"] as? Bool == true {
            out.append(.init("arrow.triangle.2.circlepath", mode == "export" ? L("Trakt stays here: sign in again on the other one") : L("Sign in to Trakt again after adding it")))
        }
        return out
    }

    /// the choices: toggles above the buttons
    var options: [SettingsModel.Line] {
        let has = info["settings"] as? Bool == true
        let set = SettingsModel.Line(label: L("Theme and settings"),
                                     detail: mode == "export" ? L("Theme, app icon, language, player and controls")
                                         : L("Its theme, app icon, language, player and controls replace the ones here"),
                                     checkable: true, checked: look, act: "look")
        guard mode == "export" else { return has ? [set] : [] }
        let n = ((info["watch"] as? [String: Any])?["titles"] as? NSNumber)?.intValue ?? 0
        var out = [SettingsModel.Line(label: L("Watch history"),
                                      detail: n > 0 ? Ln("Progress, history, watchlist and rated sources: %n title(s)", n) : L("Progress, history, watchlist and rated sources"),
                                      checkable: true, checked: watch, act: "watch")]
        if has { out.append(set) }
        let k = names("keys")
        if !k.isEmpty || !names("keyedAddons").isEmpty {
            out.append(.init(label: L("Keys"),
                             detail: (k.isEmpty ? L("Addresses with a key in them") : L("Your keys for %1, and addresses with a key in them", k.joined(separator: ", ")))
                                + ". " + L("Anyone with the file can use them"),
                             checkable: true, checked: keys, act: "keys"))
        }
        return out
    }

    var buttons: [(text: String, act: String, primary: Bool)] {
        mode == "export" ? [(Platform.ios ? L("Save to Files") : L("Save to Downloads"), "save", true), (L("Cancel"), "close", false)]
                         : [(L("Add Profile"), "import", true), (L("Cancel"), "close", false)]
    }

    func toggle(_ id: String) { if id == "watch" { watch.toggle() } else if id == "keys" { keys.toggle() } else { look.toggle() } }

    private func call(_ m: String, _ a: [String: Any]) async -> ([String: Any]?, String?) {
        do {
            let d = try await Core.shared.raw(m, a)
            return (try? JSONSerialization.jsonObject(with: d) as? [String: Any], nil)
        } catch let e as CoreError {
            return (nil, Lc(e.message))
        } catch {
            return (nil, nil)
        }
    }

    func act(_ a: String, app: AppModel) {
        guard !busy else { return }
        if a == "close" { app.profileSheet = nil; return }
        busy = true
        Task {
            if a == "save" {
                var a: [String: Any] = ["id": profile, "watch": watch, "keys": keys, "settings": look]
                // the app's own folder in files: the core's downloads folder can't be seen on an iphone
                if Platform.ios, let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first { a["folder"] = d.path }
                let (r, err) = await call("profiles.export", a)
                busy = false
                guard let r else { app.toast(err ?? L("Couldn't save it")); return }
                app.toast(L(Platform.ios ? "Saved in Files › Noonix TV as %1" : "Saved to Downloads as %1", r["file"] as? String ?? ""))
                app.profileSheet = nil
            } else {
                let (r, err) = await call("profiles.import", ["token": info["token"] as? String ?? "", "settings": look])
                busy = false
                guard let r else { app.toast(err ?? L("Couldn't add it")); return }
                let name = r["name"] as? String ?? "", failed = r["failed"] as? [String] ?? []
                app.toast(failed.isEmpty ? L("Added %1", name) : L("Added %1, without %2", name, failed.joined(separator: ", ")))
                app.profileSheet = nil
                imported()
            }
        }
    }

    func key(_ k: Key, app: AppModel) {
        let n = options.count, b = buttons
        switch k {
        case .up: if index < n || !place.move(.up, b.count) { index = max(0, index - 1) }
        case .down: if index < n { index += 1 } else { _ = place.move(.down, b.count) }
        case .left, .right: if index == n { _ = place.move(k, b.count) }
        case .ok:
            if index < n { toggle(options[index].act) } else if let x = b[safe: place.at] { act(x.act, app: app) }
        case .back: app.profileSheet = nil
        default: break
        }
    }
}

struct ProfileSheetView: View {
    @Environment(AppModel.self) private var app
    let model: ProfileSheetModel

    var body: some View {
        let u = app.u
        let info = model.info, opts = model.options
        CardSheet(title: model.mode == "export" ? L("Export %1", model.name) : L("Add %1?", model.name), outside: { app.profileSheet = nil }) {
            Avatar(colour: info["color"] as? String ?? "green",
                   letter: String(model.name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased(),
                   size: 120 * u, picture: model.picture)
        } content: { w in
            CardFacts(facts: model.facts, u: u)
            if !opts.isEmpty {
                VStack(spacing: 4 * u) {
                    ForEach(Array(opts.enumerated()), id: \.offset) { i, l in
                        SettingsRow(line: l, focused: model.index == i, u: u, grow: 1)
                            .opacity(model.busy ? 0.5 : 1)
                            .mouseMoves { phase in if case .active = phase, Input.hoverLive { if model.index != i { model.index = i } } }
                            .onTap(.select) { model.index = i; model.toggle(l.act) }
                    }
                }
                .multilineTextAlignment(.leading)
            }
            if model.mode == "import", !((info["extensions"] as? [Any] ?? []) + (info["addons"] as? [Any] ?? [])).isEmpty {
                CardNote(text: L("Noonix TV doesn't check what an addon or extension offers. Only add ones you trust, for videos you have the right to watch."), u: u)
            }
            CardButtons(buttons: model.buttons, place: model.place, lit: model.index == opts.count, busy: model.busy ? model.buttons[0].act : nil,
                        width: w, u: u, pointed: { if model.index != opts.count { model.index = opts.count } }) { model.act($0, app: app) }
        }
    }
}
