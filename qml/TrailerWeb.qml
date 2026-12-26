import QtQuick
import QtWebEngine

// a trailer in youtube's (or vimeo's) own player inside the app: a pc without yt-dlp. only with qt
// webengine (Main loads it when WebTrailer.on). the keys stay here, never in the page: ok pauses, left / right jump 10 s, back closes
FocusScope {
    id: tw
    property string url: ""
    // ended: played to its end (Play Trailer then goes on to the first episode)
    signal done(bool ended)

    // youtube refuses a page with no address of its own (error 153): the page says it's the app's
    readonly property string base: "https://github.com/dzeliks/noonix-tv"
    function page(link) {
        var head = '<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">'
                 + '<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe,#p{border:0;width:100%;height:100%}</style></head><body>'
        var vm = /vimeo\.com\/(\d+)/.exec(link)
        if (vm) return head + '<iframe src="https://player.vimeo.com/video/' + vm[1] + '?autoplay=1" allow="autoplay; fullscreen"'
                          + ' referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>'
        var m = /[?&]v=([A-Za-z0-9_-]+)/.exec(link)
        var id = m ? m[1] : ""
        // the end comes back through the console (no web channel needed)
        return head + '<div id="p"></div><script>var nx=null;'
             + 'function onYouTubeIframeAPIReady(){nx=new YT.Player("p",{width:"100%",height:"100%",videoId:"' + id + '",'
             + 'playerVars:{autoplay:1,playsinline:1,rel:0,controls:1},events:{onReady:function(e){' + (WebTrailer.mute ? 'e.target.mute();' : '')
             + 'e.target.playVideo()},onStateChange:function(e){if(e.data===0)console.log("nx:ended")}}})}'
             + 'function nxToggle(){if(!nx)return;if(nx.getPlayerState()===1)nx.pauseVideo();else nx.playVideo()}'
             + 'function nxSeek(d){if(nx)nx.seekTo(Math.max(0,nx.getCurrentTime()+d),true)}'
             + '</script><script src="https://www.youtube.com/iframe_api"></script></body></html>'
    }
    function js(code) { view.runJavaScript(code) }
    // Main sets it right after loading this
    onUrlChanged: if (url) view.loadHtml(page(url), base)

    Rectangle { anchors.fill: parent; color: "black" }
    WebEngineView {
        id: view
        anchors.fill: parent
        // the remote's keys stay with the scope above
        activeFocusOnPress: false
        focus: false
        backgroundColor: "black"
        settings.playbackRequiresUserGesture: false
        settings.focusOnNavigationEnabled: false
        settings.showScrollBars: false
        onJavaScriptConsoleMessage: function (level, message) { if (message === "nx:ended") tw.done(true) }
        // a link inside the player (youtube's logo, "watch on youtube"): the browser, not here
        onNewWindowRequested: function (request) { Qt.openUrlExternally(request.requestedUrl) }
        onNavigationRequested: function (request) {
            if (request.isMainFrame && request.navigationType === WebEngineNavigationRequest.LinkClickedNavigation) {
                request.reject()
                Qt.openUrlExternally(request.url)
            }
        }
    }

    // the mouse's way out, gone while it rests
    HoverHandler { onPointChanged: if (Input.pointerLive()) rest.restart() }
    Timer { id: rest; interval: 3000; running: true }
    RoundButton {
        id: out
        x: Theme.margin
        y: 40 * Theme.u
        size: 72
        icon: "chevronleft"
        visible: opacity > 0
        opacity: Theme.mouse && (rest.running || out.hovered) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
        onClicked: tw.done(false)
    }

    Keys.onPressed: function (e) {
        var k = e.key
        if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Select || k === Qt.Key_Space
                || k === Qt.Key_MediaTogglePlayPause || k === Qt.Key_MediaPlay || k === Qt.Key_MediaPause) js("nxToggle()")
        else if (k === Qt.Key_Left || k === Qt.Key_MediaPrevious || k === Qt.Key_AudioRewind) js("nxSeek(-10)")
        else if (k === Qt.Key_Right || k === Qt.Key_MediaNext || k === Qt.Key_AudioForward) js("nxSeek(10)")
        else if (k === Qt.Key_Escape || k === Qt.Key_Back || k === Qt.Key_Backspace || k === Qt.Key_MediaStop) tw.done(false)
        e.accepted = true
    }
}
