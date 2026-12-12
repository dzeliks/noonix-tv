package io.github.dzeliks.noonixtv;

import android.app.Activity;
import android.app.Dialog;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowManager;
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
            String id = u.getLastPathSegment();
            return id == null ? null : "https://player.vimeo.com/video/" + id + "?autoplay=1";
        }
        String id = u.getQueryParameter("v");
        return id == null ? null : "https://www.youtube.com/embed/" + id + "?autoplay=1&playsinline=1&rel=0";
    }

    // off until it's seen playing on a phone (1.6.1): youtube's player may refuse the web view's page
    static final boolean ON = false;

    static boolean show(Activity a, String link) {
        if (!ON)
            return false;
        String src = embed(link);
        if (src == null)
            return false;
        a.runOnUiThread(() -> {
            try {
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

    private static void open(Activity a, String src) {
        Dialog d = new Dialog(a, android.R.style.Theme_Black_NoTitleBar_Fullscreen);
        WebView w = new WebView(a);
        w.setBackgroundColor(Color.BLACK);
        WebSettings s = w.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setMediaPlaybackRequiresUserGesture(false);
        w.setWebChromeClient(new WebChromeClient());
        String html = "<!doctype html><html><head><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">"
                + "<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{border:0;width:100%;height:100%}</style>"
                + "</head><body><iframe src=\"" + src + "\" allow=\"autoplay; fullscreen; encrypted-media\" allowfullscreen"
                + " referrerpolicy=\"strict-origin-when-cross-origin\"></iframe></body></html>";
        w.loadDataWithBaseURL(BASE, html, "text/html", "utf-8", null);
        d.setContentView(w, new ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        d.setOnDismissListener(x -> w.destroy());
        Window win = d.getWindow();
        if (win != null)
            win.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        d.show();
    }
}
