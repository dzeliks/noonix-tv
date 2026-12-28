// the window around the installer: starts the bundled python and shows its page
import Cocoa
import WebKit

final class App: NSObject, NSApplicationDelegate, WKUIDelegate {
    var window: NSWindow!
    let web = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
    let engine = Process()

    func applicationDidFinishLaunching(_ note: Notification) {
        menu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 700), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Noonix TV Installer"
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(red: 0.114, green: 0.031, blue: 0.09, alpha: 1)
        window.appearance = NSAppearance(named: .darkAqua)
        window.minSize = NSSize(width: 400, height: 560)
        window.contentView = web
        web.uiDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        start()
    }

    func start() {
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif
        let res = Bundle.main.resourceURL!, pipe = Pipe()
        engine.executableURL = res.appendingPathComponent("python-\(arch)/bin/python3.13")
        engine.arguments = ["-I", "-B", res.appendingPathComponent("installer.pyz").path, "--serve"]
        var env = ProcessInfo.processInfo.environment
        env["LANG"] = Locale.preferredLanguages.first ?? "en"
        engine.environment = env
        engine.standardOutput = pipe
        var text = ""
        pipe.fileHandleForReading.readabilityHandler = { h in
            text += String(data: h.availableData, encoding: .utf8) ?? ""
            guard let end = text.firstIndex(of: "\n"), let url = URL(string: String(text[..<end])) else { return }
            h.readabilityHandler = nil
            DispatchQueue.main.async { self.web.load(URLRequest(url: url)) }
        }
        do { try engine.run() } catch {
            let a = NSAlert(error: error)
            a.runModal()
            NSApp.terminate(nil)
        }
    }

    // copy and paste only work with an edit menu
    func menu() {
        let bar = NSMenu(), app = NSMenu(), edit = NSMenu(title: "Edit")
        app.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for (t, a, k) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: t, action: Selector((a)), keyEquivalent: k)
        }
        for m in [app, edit] {
            let i = NSMenuItem()
            i.submenu = m
            bar.addItem(i)
        }
        NSApp.mainMenu = bar
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ note: Notification) { if engine.isRunning { engine.terminate() } }
}

let app = NSApplication.shared, delegate = App()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
