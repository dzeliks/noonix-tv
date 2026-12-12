package io.github.dzeliks.noonixtv;

import android.app.Notification;
import android.app.NotificationManager;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.IBinder;
import android.os.PowerManager;

// keeps the app going while a video plays out of sight (the screen off, another app in front):
// the media notification is its foreground notification. its buttons land here too
public class PlaybackService extends Service {
    static final int ID = 1;
    private static Notification current;
    private static boolean running, playing;
    private static PlaybackService self;
    private PowerManager.WakeLock cpu;
    private WifiManager.WifiLock wifi;

    // a stream over wifi with the screen off: neither the cpu nor the radio may nap. paused they may
    static void playing(boolean on) {
        playing = on;
        if (self != null)
            self.hold();
    }

    private void hold() {
        if (cpu == null) {
            cpu = getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "noonix:playing");
            cpu.setReferenceCounted(false);
            wifi = getSystemService(WifiManager.class).createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "noonix:playing");
            wifi.setReferenceCounted(false);
        }
        if (playing) {
            cpu.acquire(6 * 60 * 60 * 1000L);
            wifi.acquire();
        } else {
            cpu.release();
            wifi.release();
        }
    }

    // the app is in front when playback starts: a foreground service may start then
    static void start(Context c) {
        if (running || current == null)
            return;
        try {
            c.startForegroundService(new Intent(c, PlaybackService.class));
            running = true;
        } catch (Exception e) {
            // not allowed from the background (android 12+): the notification still shows
        }
    }

    static void show(Context c, Notification n) {
        current = n;
        c.getSystemService(NotificationManager.class).notify(ID, n);
    }

    static void stop(Context c) {
        current = null;
        if (running)
            c.stopService(new Intent(c, PlaybackService.class));
        running = false;
        c.getSystemService(NotificationManager.class).cancel(ID);
    }

    @Override
    public int onStartCommand(Intent i, int flags, int startId) {
        String what = i != null ? i.getAction() : null;
        if (what != null) {
            NoonixActivity.mediaAction(what, 0);
            NoonixActivity.mediaPressed(what);
            return START_NOT_STICKY;
        }
        if (current == null) {
            stopSelf();
            return START_NOT_STICKY;
        }
        if (Build.VERSION.SDK_INT >= 29)
            startForeground(ID, current, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK);
        else
            startForeground(ID, current);
        self = this;
        hold();
        return START_NOT_STICKY;
    }

    // swiped away from recents: the video goes with it
    @Override
    public void onTaskRemoved(Intent root) {
        NoonixActivity.mediaAction("pause", 0);
        stopSelf();
    }

    @Override
    public void onDestroy() {
        running = false;
        self = null;
        if (cpu != null) {
            cpu.release();
            wifi.release();
        }
        stopForeground(STOP_FOREGROUND_REMOVE);
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent i) {
        return null;
    }
}
