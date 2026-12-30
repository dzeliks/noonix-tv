import SwiftUI
#if !os(macOS)
import UIKit
import AVFAudio
#endif

@main
struct NoonixApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(Quit.self) private var quit
    #else
    @UIApplicationDelegateAdaptor(Launch.self) private var launch
    @Environment(\.scenePhase) private var phase
    #endif
    @State private var app = AppModel()

    init() {
        // artwork is most of what the app downloads
        URLCache.shared = URLCache(memoryCapacity: 128 << 20, diskCapacity: 1 << 30)
        Platform.nameDevice()
        UILang.preload()
    }

    var body: some Scene {
        #if os(macOS)
        WindowGroup("Noonix TV") {
            RootView()
                .environment(app)
                .frame(minWidth: 960, minHeight: 540)
                .task { await app.start() }
        }
        // always a normal window with its title bar (user)
        .windowStyle(.titleBar)
        .defaultSize(width: 1440, height: 900)
        #else
        WindowGroup {
            RootView()
                .environment(app)
                .ignoresSafeArea()
                .persistentSystemOverlays(.hidden)
                #if os(iOS)
                // a phone held upright shows it, like any app
                .statusBarHidden(!app.upright)
                #endif
                .task { await app.start() }
        }
        // leaving the app: the phone and ipad play the sound on (the screen off too), the apple tv pauses
        .onChange(of: phase) { _, p in
            if p == .background { app.player.background() }
            // the system took the sockets of an app that slept: a torrent goes on behind the same address
            if p == .active { Task { _ = try? await Core.shared.raw("app.awake") } }
            if p == .active { app.player.foreground() }
            // back from the files app: videos may have been copied in
            if p == .active { Task { _ = try? await Core.shared.raw("library.scan") } }
        }
        #endif
    }
}

/// the window as the player's buttons see it: its own title bar (with the system's full screen
/// button) or not, full screen or not (qml Remote.titleBar / fullScreen)
@MainActor @Observable
final class WindowState {
    static let shared = WindowState()
    #if os(macOS)
    var titleBar = true
    #else
    var titleBar = false
    #endif
    var fullScreen = false
    /// the window's own buttons (close, minimise, zoom) over the page's top left corner
    var lights: Bool {
        #if os(macOS)
        !titleBar && !fullScreen
        #else
        false
        #endif
    }
    /// how far the top bar sits under its usual 44 to clear those buttons in a small window: what starts
    /// right under the bar (search's field) moves down as much
    func navDrop(_ u: CGFloat) -> CGFloat { lights ? max(0, 34 - 7 * u - 44 * u) : 0 }
    /// a top left control's y, below those buttons while they show
    func belowLights(_ y: CGFloat) -> CGFloat { lights ? max(y, 40) : y }
    #if os(macOS)
    /// full screen entered while something played in a window: back leaves it first, the player after
    @ObservationIgnored var enteredPlaying = false
    @ObservationIgnored private var watching = false
    func watch() {
        guard !watching else { return }
        watching = true
        fullScreen = NSApp.windows.contains { $0.styleMask.contains(.fullScreen) }
        for n in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    let s = WindowState.shared
                    let entered = note.name == NSWindow.didEnterFullScreenNotification
                    s.fullScreen = NSApp.keyWindow?.styleMask.contains(.fullScreen) ?? entered
                    s.enteredPlaying = entered && AppModel.current?.playing == true
                    // the next launch opens the same way (not what quitting or closing does to it)
                    if !s.leaving { UserDefaults.standard.set(entered, forKey: WindowState.fullScreenKey) }
                }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PlayerCursor.show() }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            // the app's window (a file panel closing is nothing)
            guard let w = note.object as? NSWindow, !(w is NSPanel), w.styleMask.contains(.titled) else { return }
            MainActor.assumeIsolated { WindowState.shared.leaving = true }
        }
    }
    static let fullScreenKey = "fullScreen"
    /// quitting or closing: the full screen it leaves isn't a choice to remember
    @ObservationIgnored var leaving = false
    /// full screen last time: full screen again (dev NOONIX_WINDOW sizes a window instead)
    func restoreFullScreen() {
        guard UserDefaults.standard.bool(forKey: Self.fullScreenKey), ProcessInfo.processInfo.environment["NOONIX_WINDOW"] == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard let w = NSApp.windows.first(where: { $0.styleMask.contains(.titled) && $0.isVisible }), !w.styleMask.contains(.fullScreen) else { return }
            w.toggleFullScreen(nil)
        }
    }
    func toggle() { (NSApp.keyWindow ?? NSApp.windows.first { $0.styleMask.contains(.titled) })?.toggleFullScreen(nil) }
    #endif
}

/// the window's own title bar (settings), or the page right up to the window's edge
@MainActor
func showTitleBar(_ on: Bool) {
    WindowState.shared.titleBar = on
    #if os(macOS)
    WindowState.shared.watch()
    for w in NSApp.windows where w.styleMask.contains(.titled) {
        // the restored frame stays as it was (the bar coming back grew the window by its height each start)
        let frame = w.frame
        w.titleVisibility = on ? .visible : .hidden
        w.titlebarAppearsTransparent = !on
        if on { w.styleMask.remove(.fullSizeContentView) } else { w.styleMask.insert(.fullSizeContentView) }
        if w.frame != frame, !w.styleMask.contains(.fullScreen) { w.setFrame(frame, display: true) }
    }
    #endif
}

#if !os(macOS)
/// the video's sound plays with the silent switch on, like any video app
final class Launch: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        #if os(tvOS)
        // every press and swipe of the remote comes to the app first (TVRemote.swift)
        TVApp.take(application)
        // the database back when tvos cleared the caches, and kept from now on (TVStore.swift)
        TVStore.restore()
        TVStore.install()
        #endif
        return true
    }

    #if os(iOS)
    /// a tv screen (airplay mirroring, a cable) gets a scene of its own: the video full screen there
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowExternalDisplayNonInteractive { c.delegateClass = TVScreenScene.self }
        return c
    }

    /// landscape, but for the player on a big phone screen (iphone duo open): turned upright, half
    /// folded like a laptop, the video sits above the fold and the controls below it (PlayerView).
    /// with the upright pages (Upright.on) a phone turns freely and the player turns it to landscape
    /// a tablet-sized screen (an ipad, iphone duo opened) turns freely: held upright it's the tablet's
    /// pages, stretched to the height (AppModel.u)
    static var mask: UIInterfaceOrientationMask = Launch.big(UIScreen.main.bounds.size) || Upright.on ? Launch.free : .landscape
    static let free: UIInterfaceOrientationMask = Platform.phone ? .allButUpsideDown : .all
    static func big(_ s: CGSize) -> Bool { min(s.width, s.height) >= 600 }
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask { Launch.mask }
    /// turned: playing, or on the way to it (finding a source, the sources list: landscape panels)
    static func turn(playing: Bool, turned: Bool, big: Bool) {
        let free = big || Platform.phone && Upright.on && !turned
        let m: UIInterfaceOrientationMask = free ? Launch.free : .landscape
        guard m != mask else { return }
        mask = m
        for s in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) where s.session.role == .windowApplication {
            s.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            if !free {
                if !standing { cameUp = s.effectiveGeometry.interfaceOrientation.isPortrait }
                standing = false
                s.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape))
            } else if !big, !turned { stand(s) }
        }
    }
    /// the phone was upright when the video turned it
    private static var cameUp = false
    /// on its way back up (another video before it's there: still on its side because of us)
    private static var standing = false
    /// after a video: upright again when the phone is (lying flat it says neither: the way it was before).
    /// the wider mask alone doesn't turn it back, and a turn asked for while another is still going is
    /// dropped by the system: asked again until it stands
    private static func stand(_ s: UIWindowScene, tries: Int = 8) {
        let d = UIDevice.current.orientation
        guard mask == free, Upright.start || (d.isPortrait || !d.isLandscape && cameUp), !s.effectiveGeometry.interfaceOrientation.isPortrait || tries == 8 else { if mask == free { standing = false }; return }
        s.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
        standing = tries > 0
        guard standing else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { stand(s, tries: tries - 1) }
    }
    #endif
}
#else

/// on quit: the last playback point and anything the build started shut down before the process goes
/// (a mac has no parent-death signal: they'd outlive the app)
final class Quit: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// dev: NOONIX_WINDOW=1280x720 sizes the window's content, top left (parity shots at 16:9)
    func applicationDidFinishLaunching(_ notification: Notification) {
        let spec = ProcessInfo.processInfo.environment["NOONIX_WINDOW"]?.split(separator: "x").compactMap { Double($0) } ?? []
        guard spec.count == 2 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard let w = NSApp.windows.first(where: { $0.isVisible }), let screen = w.screen else { return }
            w.setContentSize(NSSize(width: spec[0], height: spec[1]))
            w.setFrameTopLeftPoint(NSPoint(x: screen.visibleFrame.minX, y: screen.visibleFrame.maxY))
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { WindowState.shared.leaving = true }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppModel.current?.player.stop(reason: "quit") }
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            _ = try? await Core.shared.raw("local.stop")
            done.signal()
        }
        _ = done.wait(timeout: .now() + 4)
    }
}
#endif
