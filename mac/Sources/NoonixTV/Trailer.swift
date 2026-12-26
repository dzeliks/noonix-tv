#if !os(tvOS)
import SwiftUI
import WebKit

/// the trailer in the app (tv info.ts): youtube's or vimeo's own player in a web view, full screen over the
/// info page. apple tv has no web view: the trailer stays a picture there
enum TrailerEmbed {
    /// in the app on iphone, ipad and the mac (checked in the simulator; youtube's player through its iframe api)
    static let on = true
    /// the player's address for a watch link (core tmdb::trailer: youtube.com/watch?v=… or vimeo.com/…)
    static func url(_ link: String) -> URL? {
        guard let u = URLComponents(string: link) else { return nil }
        if u.host?.contains("vimeo") == true, let id = u.path.split(separator: "/").last {
            return URL(string: "https://player.vimeo.com/video/\(id)?autoplay=1")
        }
        guard let id = u.queryItems?.first(where: { $0.name == "v" })?.value else { return nil }
        return URL(string: "https://www.youtube.com/embed/\(id)?autoplay=1&playsinline=1&rel=0")
    }
    // youtube's player refuses a page with no address of its own (error 153): the page says it's the app's
    static let base = URL(string: "https://github.com/dzeliks/noonix-tv")
    /// youtube through its iframe api: the page says when the trailer ends (Play Trailer goes on to the first
    /// episode then). vimeo stays a plain frame
    static func html(_ embed: URL) -> String {
        let head = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe,#p{border:0;width:100%;height:100%}</style>
        </head><body>
        """
        guard embed.host?.contains("youtube") == true else {
            return head + """
            <iframe src="\(embed.absoluteString)" allow="autoplay; fullscreen; picture-in-picture; encrypted-media"
            allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>
            """
        }
        let id = embed.lastPathComponent.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        // tests stay silent
        let mute = ProcessInfo.processInfo.environment["NOONIX_MUTE"] == "1" ? "e.target.mute();" : ""
        return head + """
        <div id="p"></div><script>var nx=null;
        function onYouTubeIframeAPIReady(){nx=new YT.Player('p',{width:'100%',height:'100%',videoId:'\(id)',
        playerVars:{autoplay:1,playsinline:1,rel:0},events:{onReady:function(e){\(mute)e.target.playVideo()},
        onStateChange:function(e){if(e.data===0&&window.webkit)webkit.messageHandlers.noonix.postMessage('ended')}}})}
        function nxToggle(){if(!nx)return;if(nx.getPlayerState()===1)nx.pauseVideo();else nx.playVideo()}
        function nxSeek(d){if(nx)nx.seekTo(Math.max(0,nx.getCurrentTime()+d),true)}
        </script><script src="https://www.youtube.com/iframe_api"></script></body></html>
        """
    }
    /// hears the page's "ended"
    @MainActor final class Ended: NSObject, WKScriptMessageHandler {
        var then: () -> Void = {}
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            if m.body as? String == "ended" { then() }
        }
    }
    /// the one playing (a pad's or a remote's keys go to it)
    @MainActor static weak var live: WKWebView?
    /// ok pauses, left / right jump 10 s (back is the page's: it closes the trailer)
    @MainActor static func key(_ k: Key) {
        let js: String
        switch k {
        case .ok, .playPause: js = "nxToggle()"
        case .left, .rw: js = "nxSeek(-10)"
        case .right, .ff: js = "nxSeek(10)"
        default: return
        }
        live?.evaluateJavaScript(js, completionHandler: nil)
    }
    @MainActor static func webView(_ ended: Ended? = nil) -> WKWebView {
        let c = WKWebViewConfiguration()
        if let ended { c.userContentController.add(ended, name: "noonix") }
        c.mediaTypesRequiringUserActionForPlayback = []
        #if os(iOS)
        c.allowsInlineMediaPlayback = true
        #endif
        let w = WKWebView(frame: .zero, configuration: c)
        live = w
        #if os(iOS)
        w.isOpaque = false
        w.backgroundColor = .black
        w.scrollView.isScrollEnabled = false
        #endif
        return w
    }
}

#if os(macOS)
struct TrailerWeb: NSViewRepresentable {
    let embed: URL
    var ended: () -> Void = {}
    func makeCoordinator() -> TrailerEmbed.Ended { TrailerEmbed.Ended() }
    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.then = ended
        let w = TrailerEmbed.webView(context.coordinator)
        w.loadHTMLString(TrailerEmbed.html(embed), baseURL: TrailerEmbed.base)
        return w
    }
    func updateNSView(_ w: WKWebView, context: Context) { context.coordinator.then = ended }
    static func dismantleNSView(_ w: WKWebView, coordinator: TrailerEmbed.Ended) {
        w.configuration.userContentController.removeScriptMessageHandler(forName: "noonix")
        w.loadHTMLString("", baseURL: nil)
    }
}
#else
struct TrailerWeb: UIViewRepresentable {
    let embed: URL
    var ended: () -> Void = {}
    func makeCoordinator() -> TrailerEmbed.Ended { TrailerEmbed.Ended() }
    func makeUIView(context: Context) -> WKWebView {
        context.coordinator.then = ended
        let w = TrailerEmbed.webView(context.coordinator)
        w.loadHTMLString(TrailerEmbed.html(embed), baseURL: TrailerEmbed.base)
        return w
    }
    func updateUIView(_ w: WKWebView, context: Context) { context.coordinator.then = ended }
    static func dismantleUIView(_ w: WKWebView, coordinator: TrailerEmbed.Ended) {
        w.configuration.userContentController.removeScriptMessageHandler(forName: "noonix")
        w.loadHTMLString("", baseURL: nil)
    }
}
#endif

/// the trailer over the info page: black around it, the back button top left
struct TrailerLayer: View {
    let embed: URL
    let u: CGFloat
    let margin: CGFloat
    let close: () -> Void
    /// played to its end
    var ended: () -> Void = {}
    var body: some View {
        // upright the clock and the camera are over it
        let upright = AppModel.current?.upright == true
        let top = upright ? max(Theme.safeTop, 20) : WindowState.shared.belowLights(40 * u)
        ZStack(alignment: .topLeading) {
            Color.black
            TrailerWeb(embed: embed, ended: ended)
                .padding(.top, upright ? top + 56 : 140 * u)
                .padding(.bottom, upright ? max(Theme.safeBottom, 16) : 40 * u)
            RoundButton(icon: "chevron.left", u: u, size: upright ? 88 : 72, lit: false) { close() }
                .offset(x: margin, y: top)
        }
        .ignoresSafeArea()
    }
}
#endif
