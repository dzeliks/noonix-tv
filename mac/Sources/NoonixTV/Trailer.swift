#if !os(tvOS)
import SwiftUI
import WebKit

/// the trailer in the app (tv info.ts): youtube's or vimeo's own player in a web view, full screen over the
/// info page. apple tv has no web view: the trailer stays a picture there
enum TrailerEmbed {
    /// off until it's seen playing on an iphone (1.6.1): youtube's player may refuse the web view's page
    static let on = false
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
    static func html(_ embed: URL) -> String {
        """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{border:0;width:100%;height:100%}</style>
        </head><body><iframe src="\(embed.absoluteString)" allow="autoplay; fullscreen; picture-in-picture; encrypted-media"
        allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>
        """
    }
    static func webView() -> WKWebView {
        let c = WKWebViewConfiguration()
        c.mediaTypesRequiringUserActionForPlayback = []
        #if os(iOS)
        c.allowsInlineMediaPlayback = true
        #endif
        let w = WKWebView(frame: .zero, configuration: c)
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
    func makeNSView(context: Context) -> WKWebView {
        let w = TrailerEmbed.webView()
        w.loadHTMLString(TrailerEmbed.html(embed), baseURL: TrailerEmbed.base)
        return w
    }
    func updateNSView(_ w: WKWebView, context: Context) {}
    static func dismantleNSView(_ w: WKWebView, coordinator: ()) { w.loadHTMLString("", baseURL: nil) }
}
#else
struct TrailerWeb: UIViewRepresentable {
    let embed: URL
    func makeUIView(context: Context) -> WKWebView {
        let w = TrailerEmbed.webView()
        w.loadHTMLString(TrailerEmbed.html(embed), baseURL: TrailerEmbed.base)
        return w
    }
    func updateUIView(_ w: WKWebView, context: Context) {}
    static func dismantleUIView(_ w: WKWebView, coordinator: ()) { w.loadHTMLString("", baseURL: nil) }
}
#endif

/// the trailer over the info page: black around it, the back button top left
struct TrailerLayer: View {
    let embed: URL
    let u: CGFloat
    let margin: CGFloat
    let close: () -> Void
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            TrailerWeb(embed: embed)
                .padding(.top, 140 * u)
                .padding(.bottom, 40 * u)
            RoundButton(icon: "chevron.left", u: u, size: 76, lit: false) { close() }
                .padding(.leading, margin)
                .padding(.top, 40 * u)
        }
        .ignoresSafeArea()
    }
}
#endif
