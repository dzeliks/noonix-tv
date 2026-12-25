#if os(macOS)
import AppKit
#else
import UIKit
#endif
import CoreImage.CIFilterBuiltins
import SwiftUI

/// a website from settings (qml SiteCard): a qr code for the phone, or the browser on this mac
@MainActor @Observable
final class SiteCardModel {
    let url: String
    let title: String
    /// the buttons, left to right
    enum Button { case copy, open, close }
    let buttons: [Button]
    var index = 0
    /// yt-dlp's card (settings › playback › trailers): what it's for and the command, no qr code.
    /// the app never installs it
    let ytdlp: Bool
    let cmds: [String]
    var copied = false

    init(url: String, title: String) {
        self.url = url
        self.title = title
        ytdlp = false
        cmds = []
        // apple tv has no browser: the phone only
        buttons = Platform.tv ? [.close] : [.open, .close]
    }

    #if os(macOS)
    /// homebrew's command when it's there, else yt-dlp's own page says how
    static func ytdlp() -> SiteCardModel { SiteCardModel(ytdlpWith: ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        .contains { FileManager.default.isExecutableFile(atPath: $0) } ? ["brew install yt-dlp"] : []) }
    private init(ytdlpWith cmds: [String]) {
        url = "https://github.com/yt-dlp/yt-dlp/wiki/Installation"
        title = L("Get yt-dlp")
        ytdlp = true
        self.cmds = cmds
        buttons = (cmds.isEmpty ? [] : [.copy]) + [.open, .close]
        // close first: nothing happens by accident
        index = buttons.count - 1
    }
    #endif

    func key(_ k: Key, app: AppModel) {
        switch k {
        case .left: index = max(0, index - 1)
        case .right: index = min(buttons.count - 1, index + 1)
        case .ok: activate(index, app: app)
        case .back: app.site = nil
        default: break
        }
    }

    func activate(_ i: Int, app: AppModel) {
        switch buttons[i] {
        case .copy:
            #if os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(cmds.joined(separator: " && "), forType: .string)
            #endif
            copied = true
            return
        case .open: if let u = URL(string: url) { Platform.open(u) }
        case .close: break
        }
        app.site = nil
    }

    /// the code as sharp pixels: one per module, scaled up without smoothing
    static func qr(_ text: String) -> NSImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage,
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}

struct SiteCardView: View {
    @Environment(AppModel.self) private var app
    let model: SiteCardModel

    private func label(_ b: SiteCardModel.Button) -> String {
        switch b {
        case .copy: model.copied ? L("Copied") : L("Copy")
        case .open: model.ytdlp ? L("yt-dlp's Page") : L("Open in Browser")
        case .close: L("Close")
        }
    }

    var body: some View {
        let u = app.u
        ZStack {
            Color.black.opacity(0.4).contentShape(.rect).onTapGesture { app.site = nil }
            VStack(spacing: 0) {
                if model.ytdlp {
                    Text(model.title).font(Theme.display(46 * u, .bold)).foregroundStyle(Theme.fg)
                    Text(L("A free tool that lets Noonix TV play trailers here, in its own player like an episode, instead of in your browser."))
                        .font(Theme.text(27 * u, .medium)).foregroundStyle(Theme.fg2).multilineTextAlignment(.center)
                        .padding(.top, 14 * u)
                    Text(model.cmds.isEmpty ? L("Its page shows how to install it on this computer.") : L("Open Terminal, type this and press Enter:"))
                        .font(Theme.text(27 * u, .medium)).foregroundStyle(Theme.fg).multilineTextAlignment(.center)
                        .padding(.top, 36 * u)
                    ForEach(model.cmds, id: \.self) { c in
                        Text(c).font(.system(size: 27 * u, design: .monospaced)).foregroundStyle(Theme.fg)
                            #if !os(tvOS)
                            .textSelection(.enabled)
                            #endif
                            .padding(.horizontal, 28 * u).frame(height: 62 * u)
                            .background(.white.opacity(0.08), in: .rect(cornerRadius: 18 * u))
                            .padding(.top, 16 * u)
                    }
                    if !model.cmds.isEmpty {
                        Text(L("Then play a trailer again: no restart needed."))
                            .font(Theme.text(24 * u, .medium)).foregroundStyle(Theme.fg2).multilineTextAlignment(.center)
                            .padding(.top, 26 * u)
                    }
                } else {
                    // the code on its own white tile, like a phone's own qr sheets
                    RoundedRectangle(cornerRadius: 36 * u).fill(.white)
                        .frame(width: 340 * u, height: 340 * u)
                        .overlay {
                            if let img = SiteCardModel.qr(model.url) {
                                Image(nsImage: img).resizable().interpolation(.none).padding(18 * u)
                            }
                        }
                    Text(model.title).font(Theme.display(46 * u, .bold)).foregroundStyle(Theme.fg)
                        .padding(.top, 34 * u)
                    Text(L("Scan it with your phone's camera")).font(Theme.text(27 * u, .medium)).foregroundStyle(Theme.fg2)
                        .padding(.top, 10 * u)
                }
                HStack(spacing: 20 * u) {
                    ForEach(Array(model.buttons.enumerated()), id: \.offset) { i, b in
                        GlassButton(text: label(b), primary: i == 0, focused: model.index == i, u: u)
                            .onContinuousHover { phase in if case .active = phase, Input.hoverLive { if model.index != i { model.index = i } } }
                            .onTap { model.activate(i, app: app) }
                    }
                }
                .padding(.top, 38 * u)
            }
            .padding(.horizontal, model.ytdlp ? 60 * u : 0)
            .padding(.vertical, 60 * u)
            .frame(width: app.fit(model.ytdlp ? 900 : 760))
            .panelGlass(52 * u, u: u)
            .contentShape(.rect)
            .onTapGesture {}
        }
    }
}
