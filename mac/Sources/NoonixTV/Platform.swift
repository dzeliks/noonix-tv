import SwiftUI
import Network
#if !os(macOS)
import UIKit
#else
import AppKit
#endif

/// what differs between the mac and iphone / ipad: the shared views use these names
#if !os(macOS)
typealias NSImage = UIImage
typealias NSSize = CGSize

extension UIImage {
    convenience init(cgImage: CGImage, size: CGSize) { self.init(cgImage: cgImage) }
    convenience init?(contentsOf url: URL) { self.init(contentsOfFile: url.path) }
}

extension Image {
    init(nsImage: UIImage) { self.init(uiImage: nsImage) }
}
#endif

@MainActor
enum Platform {
    #if os(iOS)
    /// uikit: iphone, ipad and apple tv
    static let ios = true
    static let tv = false
    /// a phone (not an ipad): touch first, its own hints (dev: NOONIX_PHONE=1|0 forces it, like qml)
    /// worked out once: views read it all the time and the environment is a fresh dictionary per read
    static let phone: Bool = {
        switch ProcessInfo.processInfo.environment["NOONIX_PHONE"] {
        case "1": return true
        case "0": return false
        default: return UIDevice.current.userInterfaceIdiom == .phone
        }
    }()
    /// the lines' word for this device
    static func nameDevice() { UILang.deviceWord = phone ? "iPhone" : "iPad" }
    #elseif os(tvOS)
    static let ios = true
    /// apple tv: the remote only, no files of its own, nothing to paste
    static let tv = true
    static let phone = false
    static func nameDevice() { UILang.deviceWord = "Apple TV" }
    #else
    static let ios = false
    static let tv = false
    static let phone = false
    static func nameDevice() {}
    #endif

    /// how much larger than the 1920x1080 grid (qml Desktop.boost; dev: NOONIX_SCALE). a phone-sized
    /// screen only (under 600 pt across, android's rule): iphone duo's inner one is an ipad mini's
    /// size and is drawn like an ipad, more titles across. folding swaps it with the screen
    private static let scaleOverride = ProcessInfo.processInfo.environment["NOONIX_SCALE"].flatMap(Double.init) ?? 0
    static func boost(_ size: CGSize) -> CGFloat {
        if scaleOverride > 0 { return scaleOverride }
        if phone && min(size.width, size.height) < 600 { return 1.4 }
        #if os(iOS)
        return tablet
        #else
        return 1
        #endif
    }
    #if os(iOS)
    /// a tablet is held closer than a tv: larger, fewer titles across. a denser screen (ipad mini,
    /// iphone duo opened: ~163 pt an inch, a big ipad's ~132) a little more, so things keep their size in the hand
    static let tablet: CGFloat = phone || min(UIScreen.main.bounds.width, UIScreen.main.bounds.height) < 800 ? 1.27 : 1.15
    #endif

    static func open(_ url: URL) {
        #if !os(macOS)
        UIApplication.shared.open(url)
        #else
        NSWorkspace.shared.open(url)
        #endif
    }

    static func copy(_ text: String) {
        #if os(tvOS)
        _ = text
        #elseif os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    /// the system keyboard goes away (ios)
    /// the phone's keyboard loads the first time it's asked for (0.2 s on the way into search): done ahead, once
    /// the hands have rested on a page for a while
    static func warmKeyboardSoon() {
        #if os(iOS)
        guard !Dev.exp.contains("nokeys") else { return }
        Task { @MainActor in
            while true {
                try? await Task.sleep(for: .milliseconds(700))
                guard let app = AppModel.current else { return }
                // it came up by itself
                if app.keyboardTop.isFinite { return }
                let f = FingerDown.shared
                if app.splash == nil, app.setup.map({ !$0.turning && app.topLayer == 5.5 }) ?? !app.pageCovered, !app.entry.isOpen, app.page != .search, !f.held,
                   Date().timeIntervalSince(f.last) > 2 { break }
            }
            warmKeyboard()
        }
        #endif
    }

    /// a field that takes the keys and lets them go in one turn: the keyboard loads without showing
    private static func warmKeyboard() {
        #if os(iOS)
        guard let w = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        let f = UITextField(frame: CGRect(x: -100, y: -100, width: 10, height: 10))
        f.autocorrectionType = .no
        w.addSubview(f)
        f.becomeFirstResponder()
        f.resignFirstResponder()
        f.removeFromSuperview()
        #endif
    }

    static func hideKeyboard() {
        #if os(iOS)
        for w in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows) { w.endEditing(true) }
        #endif
    }

    /// leaving the app: ios apps don't quit themselves (the home gesture does it)
    static var canQuit: Bool { !ios || tv }
    static func quit() {
        #if os(macOS)
        NSApp.terminate(nil)
        #elseif os(tvOS)
        TVRemote.home()
        #endif
    }

    /// a picture shipped with the app: a file in the mac's resources, the asset catalog on ios (it
    /// can't read svg or pdf files itself)
    static func bundled(_ name: String, _ ext: String, in dir: String? = nil) -> NSImage? {
        #if !os(macOS)
        UIImage(named: name)
        #else
        Bundle.main.url(forResource: name, withExtension: ext, subdirectory: dir).flatMap(NSImage.init(contentsOf:))
        #endif
    }

    /// the app's own icon, for the about page
    static var icon: NSImage? {
        #if os(tvOS)
        // the layered icon flattened into a square: its back, the kitty on top
        guard let back = UIImage(named: "TVIconBack"), let front = UIImage(named: "TVIconFront") else { return nil }
        let side: CGFloat = 480
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: side, height: side), cornerRadius: side * 0.225).addClip()
            for img in [back, front] {
                let scale = side / min(img.size.width, img.size.height)
                let w = img.size.width * scale, h = img.size.height * scale
                img.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
            }
        }
        #elseif !os(macOS)
        let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any]
        let names = (icons?["CFBundlePrimaryIcon"] as? [String: Any])?["CFBundleIconFiles"] as? [String]
        return names?.last.flatMap { UIImage(named: $0) } ?? UIImage(named: "AppIcon")
        #else
        NSApp.applicationIconImage
        #endif
    }
}

#if os(macOS)
import ServiceManagement
#endif

/// opening at login (the mac only)
enum LoginItem {
    static var on: Bool {
        #if os(macOS)
        SMAppService.mainApp.status == .enabled
        #else
        false
        #endif
    }
    static func toggle() async throws {
        #if os(macOS)
        if on { try await SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        #endif
    }
}

extension View {
    /// text a mouse or a finger can select and copy (apple tv has neither)
    @ViewBuilder func selectable() -> some View {
        #if os(tvOS)
        self
        #else
        textSelection(.enabled)
        #endif
    }
}

extension View {
    /// the mouse over it (the mac's)
    @ViewBuilder func hover(_ f: @escaping (Bool) -> Void) -> some View {
        #if os(macOS)
        onHover(perform: f)
        #else
        self
        #endif
    }
    /// the mouse moving over it (the mac's)
    @ViewBuilder func mouseMoves(_ f: @escaping (HoverPhase) -> Void) -> some View {
        #if os(macOS)
        onContinuousHover(perform: f)
        #else
        self
        #endif
    }
}

/// the system's word on the network (qml Input.online): only "no path at all" counts as offline
@MainActor @Observable
final class Net {
    static let shared = Net()
    private(set) var online = true
    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { path in
            let on = path.status != .unsatisfied
            Task { @MainActor in if Net.shared.online != on { Net.shared.online = on } }
        }
        monitor.start(queue: DispatchQueue(label: "net"))
    }
}
