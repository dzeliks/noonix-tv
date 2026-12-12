package io.github.dzeliks.noonixtv;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.media.MediaMetadata;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.os.Build;
import android.os.SystemClock;

import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;

// what plays, for the system: a media session (the notification, the lock screen, headphones,
// picture in picture's buttons) and the service that keeps it going with the screen off
// (src/media_android.cpp tells it, its buttons go back through NoonixActivity.mediaAction)
final class PlayingNow {
    static final String CHANNEL = "playing";
    private final NoonixActivity a;
    private MediaSession session;
    private String artUrl = "";
    private Bitmap art;
    private boolean on, playing;
    private String line1 = "", line2 = "";
    private long pos, posAt, dur;

    PlayingNow(NoonixActivity a) {
        this.a = a;
    }

    boolean playing() {
        return on && playing;
    }

    // ui thread
    void update(String l1, String l2, String url, boolean on, boolean playing, long pos, long dur) {
        if (!on) {
            stop();
            return;
        }
        boolean starting = !this.on;
        this.on = on;
        this.playing = playing;
        this.line1 = l1;
        this.line2 = l2;
        this.pos = pos;
        this.posAt = SystemClock.elapsedRealtime();
        this.dur = dur;
        if (session == null) {
            session = new MediaSession(a, "noonix");
            session.setCallback(new MediaSession.Callback() {
                @Override public void onPlay() { act("play", 0); }
                @Override public void onPause() { act("pause", 0); }
                @Override public void onFastForward() { act("fwd", 0); }
                @Override public void onRewind() { act("rew", 0); }
                @Override public void onSkipToNext() { act("fwd", 0); }
                @Override public void onSkipToPrevious() { act("rew", 0); }
                @Override public void onSeekTo(long ms) { act("seek", ms); }
                @Override public void onStop() { act("pause", 0); }
            });
            session.setSessionActivity(PendingIntent.getActivity(a, 0,
                    new Intent(a, NoonixActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE));
        }
        if (!url.equals(artUrl)) {
            artUrl = url;
            art = null;
            loadArt(url);
        }
        session.setActive(true);
        publish();
        if (starting && !a.leanback())
            PlaybackService.start(a);
    }

    // the system's clock runs from here: a button pressed answers at once, the app's word follows
    // (it may be slow to come while the app is away)
    private void act(String what, long ms) {
        NoonixActivity.mediaAction(what, ms);
        pressed(what);
    }

    void pressed(String what) {
        if (on && (what.equals("play") || what.equals("pause"))) {
            long now = SystemClock.elapsedRealtime();
            if (playing)
                pos += now - posAt;
            posAt = now;
            playing = what.equals("play");
            publish();
        }
    }

    private void publish() {
        if (session == null)
            return;
        MediaMetadata.Builder m = new MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, line1)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, line2)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, dur > 0 ? dur : -1);
        if (art != null)
            m.putBitmap(MediaMetadata.METADATA_KEY_ART, art);
        session.setMetadata(m.build());
        session.setPlaybackState(new PlaybackState.Builder()
                .setActions(PlaybackState.ACTION_PLAY | PlaybackState.ACTION_PAUSE | PlaybackState.ACTION_PLAY_PAUSE
                        | PlaybackState.ACTION_SEEK_TO | PlaybackState.ACTION_FAST_FORWARD | PlaybackState.ACTION_REWIND
                        | PlaybackState.ACTION_SKIP_TO_NEXT | PlaybackState.ACTION_SKIP_TO_PREVIOUS)
                .setState(playing ? PlaybackState.STATE_PLAYING : PlaybackState.STATE_PAUSED, pos, playing ? 1f : 0f, posAt)
                .build());
        PlaybackService.show(a, notification());
        PlaybackService.playing(playing);
    }

    void stop() {
        if (!on)
            return;
        on = false;
        playing = false;
        PlaybackService.stop(a);
        if (session != null) {
            session.setActive(false);
            session.release();
            session = null;
        }
        artUrl = "";
        art = null;
    }

    private PendingIntent button(String what, int code) {
        Intent i = new Intent(a, PlaybackService.class).setAction(what);
        return PendingIntent.getService(a, code, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }

    Notification notification() {
        NotificationManager nm = a.getSystemService(NotificationManager.class);
        if (nm.getNotificationChannel(CHANNEL) == null) {
            NotificationChannel c = new NotificationChannel(CHANNEL, a.getString(R.string.playing_channel), NotificationManager.IMPORTANCE_LOW);
            c.setShowBadge(false);
            nm.createNotificationChannel(c);
        }
        Notification.Builder b = new Notification.Builder(a, CHANNEL)
                .setSmallIcon(R.drawable.ic_playing)
                .setContentTitle(line1)
                .setContentText(line2)
                .setLargeIcon(art)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setOngoing(playing)
                .setShowWhen(false)
                .setContentIntent(session.getController().getSessionActivity())
                .addAction(new Notification.Action.Builder(android.R.drawable.ic_media_rew, "-10", button("rew", 1)).build())
                .addAction(new Notification.Action.Builder(playing ? android.R.drawable.ic_media_pause : android.R.drawable.ic_media_play,
                        playing ? "Pause" : "Play", button(playing ? "pause" : "play", 2)).build())
                .addAction(new Notification.Action.Builder(android.R.drawable.ic_media_ff, "+10", button("fwd", 3)).build())
                .setStyle(new Notification.MediaStyle().setMediaSession(session.getSessionToken()).setShowActionsInCompactView(0, 1, 2));
        if (Build.VERSION.SDK_INT >= 31)
            b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE);
        return b.build();
    }

    private void loadArt(final String url) {
        if (url.isEmpty())
            return;
        new Thread(() -> {
            Bitmap bm = null;
            try {
                HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
                c.setConnectTimeout(8000);
                c.setReadTimeout(8000);
                try (InputStream in = c.getInputStream()) {
                    BitmapFactory.Options o = new BitmapFactory.Options();
                    o.inSampleSize = 2;
                    bm = BitmapFactory.decodeStream(in, null, o);
                } finally {
                    c.disconnect();
                }
            } catch (Exception ignored) {
            }
            final Bitmap got = bm;
            a.runOnUiThread(() -> {
                if (got != null && url.equals(artUrl) && on) {
                    art = got;
                    publish();
                }
            });
        }, "noonix-art").start();
    }
}
