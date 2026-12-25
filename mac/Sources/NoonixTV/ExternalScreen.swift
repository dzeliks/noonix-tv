#if os(iOS)
import AVKit
import UIKit

/// airplay mirroring (or a cable to a tv): the tv gets a screen of its own. the video goes there full
/// screen and the phone keeps the controls; it's the same mpv, so subtitles, tracks and their timing
/// change on the tv as they're picked. nothing playing: the logo on black, not the phone's pages
@MainActor @Observable
final class Cast {
    static let shared = Cast()
    /// a tv screen is connected
    private(set) var screen = false
    /// what it is (the airplay route's name), for "playing on …"
    private(set) var name = ""
    @ObservationIgnored weak var player: MPVPlayer?
    @ObservationIgnored fileprivate weak var phone: VideoHome?
    @ObservationIgnored fileprivate weak var tv: VideoHome?

    fileprivate func connected(_ h: VideoHome?) {
        tv = h
        screen = h != nil
        name = Self.routeName() ?? ""
        place()
    }

    /// the video's layer lives in one view at a time: the tv's while there is one
    fileprivate func place() {
        guard let player else { return }
        let home = tv ?? phone
        guard let home, player.layer.superlayer !== home.layer else { home?.setNeedsLayout(); return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // under the tv's logo line (hidden while something plays)
        home.layer.insertSublayer(player.layer, at: 0)
        CATransaction.commit()
        home.setNeedsLayout()
        phone?.setNeedsLayout()
    }

    /// the tv's logo line only while nothing plays
    func playing(_ on: Bool) {
        tv?.label?.isHidden = on
        isPlaying = on
        if on { watchRoute() }
    }
    @ObservationIgnored private var isPlaying = false
    @ObservationIgnored private var routeWatch: NSObjectProtocol?
    @ObservationIgnored private var told = ""
    /// airplay picked without screen mirroring: only the sound goes (the player isn't apple's), so say how
    /// the picture gets there too. once per device and run
    private func watchRoute() {
        guard routeWatch == nil else { return }
        routeWatch = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                // mirroring brings its screen a moment after the route
                try? await Task.sleep(for: .seconds(2))
                let c = Cast.shared
                guard c.isPlaying, !c.screen, let n = Self.airPlayName(), n != c.told else { return }
                c.told = n
                AppModel.current?.toast(L("Only the sound goes to %1. For the picture, turn on Screen Mirroring to it in Control Center", n), secs: 8)
            }
        }
    }
    private static func airPlayName() -> String? {
        AVAudioSession.sharedInstance().currentRoute.outputs.first { $0.portType == .airPlay }?.portName
    }

    private static func routeName() -> String? {
        AVAudioSession.sharedInstance().currentRoute.outputs.first { $0.portType == .airPlay || $0.portType == .HDMI }?.portName
    }

    /// the system's airplay list (the tv, speakers). the picture follows only with screen mirroring
    /// on (the player isn't apple's): a phone shows it under the list
    private let picker: AVRoutePickerView = {
        let p = AVRoutePickerView(frame: .zero)
        p.prioritizesVideoDevices = true
        return p
    }()
    func pick() {
        guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        if picker.superview !== w { picker.alpha = 0.01; picker.frame = CGRect(x: 0, y: 0, width: 2, height: 2); w.addSubview(picker) }
        picker.subviews.compactMap { $0 as? UIButton }.first?.sendActions(for: .touchUpInside)
    }
}

/// a view the video's layer can sit in: the phone's player or the tv's screen
final class VideoHome: UIView {
    weak var player: MPVPlayer?
    var label: UILabel?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let player, player.layer.superlayer === layer else { return }
        let scale = window?.screen.nativeScale ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        player.layer.frame = bounds
        player.layer.contentsScale = scale
        CATransaction.commit()
        player.surface(CGSize(width: bounds.width * scale, height: bounds.height * scale))
    }

    /// the phone's player view
    static func phone(_ p: MPVPlayer) -> VideoHome {
        let v = VideoHome()
        v.player = p
        v.backgroundColor = .black
        Cast.shared.player = p
        Cast.shared.phone = v
        PiP.shared.attach(v, p)
        Cast.shared.place()
        return v
    }
}

/// the tv's scene (the app delegate hands it out for the external display role)
final class TVScreenScene: NSObject, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        MainActor.assumeIsolated {
            let w = UIWindow(windowScene: ws)
            let home = VideoHome()
            home.backgroundColor = .black
            home.player = Cast.shared.player
            // under the video: what's on when nothing plays
            let l = UILabel()
            l.text = "Noonix TV"
            l.font = .systemFont(ofSize: 56, weight: .bold)
            l.textColor = UIColor(white: 1, alpha: 0.5)
            l.translatesAutoresizingMaskIntoConstraints = false
            home.addSubview(l)
            NSLayoutConstraint.activate([l.centerXAnchor.constraint(equalTo: home.centerXAnchor), l.centerYAnchor.constraint(equalTo: home.centerYAnchor)])
            home.label = l
            let vc = UIViewController()
            vc.view = home
            w.rootViewController = vc
            w.isHidden = false
            window = w
            Cast.shared.connected(home)
        }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        MainActor.assumeIsolated {
            window = nil
            Cast.shared.connected(nil)
        }
    }
}
#endif
