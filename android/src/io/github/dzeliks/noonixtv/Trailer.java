package io.github.dzeliks.noonixtv;

import android.app.Activity;
import android.app.Dialog;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.view.KeyEvent;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;

// the info page's trailer in the app: youtube's or vimeo's own player in the system's web view, full
// screen; back closes it (the swift Trailer.swift, the tv's info.ts)
final class Trailer {
    // youtube's player refuses a page with no address of its own (error 153): the page says it's the app's
    private static final String BASE = "https://github.com/dzeliks/noonix-tv";

    // the player's address for a watch link (core tmdb::trailer: youtube.com/watch?v=… or vimeo.com/…)
    static String embed(String link) {
        Uri u = Uri.parse(link);
        String host = u.getHost() == null ? "" : u.getHost();
        if (host.contains("vimeo")) {
            String id = String.valueOf(u.getLastPathSegment()).replaceAll("[^A-Za-z0-9_-]", "");
            return id == null ? null : "https://player.vimeo.com/video/" + id + "?autoplay=1";
        }
        String id = u.getQueryParameter("v");
        return id == null ? null : "https://www.youtube.com/embed/" + id + "?autoplay=1&playsinline=1&rel=0";
    }

    // seen playing on a phone (oneplus 6, 1.6.1); off sends the link out instead
    static final boolean ON = true;

    static boolean show(Activity a, String link) {
        if (!ON)
            return false;
        String src = embed(link);
        if (src == null)
            return false;
        a.runOnUiThread(() -> {
            try {
                if (youtubeApp(a, link))
                    return;
                open(a, src);
            } catch (Exception e) {
                // no web view (missing, or updating: some tv boxes): the link opens elsewhere
                try {
                    a.startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(link)));
                } catch (Exception e2) { /* nothing opens links */ }
            }
        });
        return true;
    }

    // a phone or tablet: the youtube app itself, where it's installed (a tv keeps the player in here)
    private static boolean youtubeApp(Activity a, String link) {
        if (!link.contains("youtube.com") || (a instanceof NoonixActivity && ((NoonixActivity) a).leanback()))
            return false;
        try {
            a.startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(link)).setPackage("com.google.android.youtube"));
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    // youtube through its iframe api: the page hears when the trailer ends (Play Trailer goes on to the
    // first episode then). vimeo stays a plain frame
    static String page(String src) {
        Uri u = Uri.parse(src);
        String host = u.getHost() == null ? "" : u.getHost();
        String head = "<!doctype html><html><head><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">"
                + "<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe,#p{border:0;width:100%;height:100%}</style></head><body>";
        if (!host.contains("youtube"))
            return head + "<iframe src=\"" + src + "\" allow=\"autoplay; fullscreen; encrypted-media\" allowfullscreen"
                    + " referrerpolicy=\"strict-origin-when-cross-origin\"></iframe></body></html>";
        String id = String.valueOf(u.getLastPathSegment()).replaceAll("[^A-Za-z0-9_-]", "");
        return head + "<div id=\"p\"></div><script>var nx=null;"
                + "function onYouTubeIframeAPIReady(){nx=new YT.Player('p',{width:'100%',height:'100%',videoId:'" + id + "',"
                + "playerVars:{autoplay:1,playsinline:1,rel:0},events:{onReady:function(e){e.target.playVideo()},"
                + "onStateChange:function(e){if(e.data===0&&window.Noonix)Noonix.ended()}}})}"
                + "function nxToggle(){if(!nx)return;if(nx.getPlayerState()===1)nx.pauseVideo();else nx.playVideo()}"
                + "function nxSeek(d){if(nx)nx.seekTo(Math.max(0,nx.getCurrentTime()+d),true)}"
                + "</script><script src=\"https://www.youtube.com/iframe_api\"></script></body></html>";
    }

    private static void open(Activity a, String src) {
        Dialog d = new Dialog(a, android.R.style.Theme_Black_NoTitleBar_Fullscreen);
        WebView w = new WebView(a);
        w.setBackgroundColor(Color.BLACK);
        WebSettings s = w.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setMediaPlaybackRequiresUserGesture(false);
        w.setWebChromeClient(new WebChromeClient());
        w.addJavascriptInterface(new Object() {
            @JavascriptInterface
            public void ended() {
                a.runOnUiThread(() -> {
                    d.dismiss();
                    NoonixActivity.trailerEnded();
                });
            }
        }, "Noonix");
        w.loadDataWithBaseURL(BASE, page(src), "text/html", "utf-8", null);
        d.setContentView(w, new ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        // on its side like any video, then the way the phone is held again
        NoonixActivity n = a instanceof NoonixActivity ? (NoonixActivity) a : null;
        if (n != null)
            n.turnLandscape(true);
        d.setOnDismissListener(x -> {
            w.destroy();
            if (n != null && !n.playingVideo())
                n.turnLandscape(false);
        });
        // a tv box's remote or a pad: ok pauses, left / right jump 10 s (back closes, the dialog's own)
        d.setOnKeyListener((x, code, e) -> {
            String js = null;
            switch (code) {
                case KeyEvent.KEYCODE_DPAD_CENTER: case KeyEvent.KEYCODE_ENTER: case KeyEvent.KEYCODE_NUMPAD_ENTER:
                case KeyEvent.KEYCODE_BUTTON_A: case KeyEvent.KEYCODE_SPACE: case KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE:
                case KeyEvent.KEYCODE_MEDIA_PLAY: case KeyEvent.KEYCODE_MEDIA_PAUSE:
                    js = "nxToggle()"; break;
                case KeyEvent.KEYCODE_DPAD_LEFT: case KeyEvent.KEYCODE_MEDIA_REWIND:
                    js = "nxSeek(-10)"; break;
                case KeyEvent.KEYCODE_DPAD_RIGHT: case KeyEvent.KEYCODE_MEDIA_FAST_FORWARD:
                    js = "nxSeek(10)"; break;
                case KeyEvent.KEYCODE_MEDIA_STOP: case KeyEvent.KEYCODE_BUTTON_B:
                    if (e.getAction() == KeyEvent.ACTION_UP) d.dismiss();
                    return true;
                default:
                    return false;
            }
            if (e.getAction() == KeyEvent.ACTION_DOWN && e.getRepeatCount() == 0)
                w.evaluateJavascript(js, null);
            return true;
        });
        Window win = d.getWindow();
        if (win != null)
            win.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        d.show();
    }
}
