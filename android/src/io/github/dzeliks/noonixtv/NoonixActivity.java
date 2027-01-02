package io.github.dzeliks.noonixtv;

import android.Manifest;
import android.app.PictureInPictureParams;
import android.content.res.Configuration;
import android.content.ComponentName;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ActivityInfo;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Matrix;
import android.graphics.PixelFormat;
import android.media.ExifInterface;
import android.media.MediaCodecInfo;
import android.media.MediaCodecList;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.os.PowerManager;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.provider.DocumentsContract;
import android.provider.OpenableColumns;
import android.util.Rational;
import android.system.Os;
import android.view.Display;
import android.view.WindowManager;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.OrientationEventListener;
import android.view.Surface;
import android.view.InputDevice;
import android.view.KeyCharacterMap;
import android.view.KeyEvent;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.widget.FrameLayout;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.util.Arrays;

import org.qtproject.qt.android.bindings.QtActivity;

// qt hands gamepad buttons over as unknown keys: they go to the app's own pad handling instead
// (src/input.cpp), by position like sdl names them on the desktop
public class NoonixActivity extends QtActivity {
    private static native void padButton(String name, boolean down, String kind);

    // the video: its own surface view under qt's (qt's is a media overlay above it, see main.cpp),
    // drawn by src/videosurface_android.cpp. 10 bits per colour, pq / bt.2020 while hdr plays
    private native void videoSurface(Surface surface, int w, int h);
    private SurfaceView video;
    private volatile Surface videoNow;

    // the surface for the decoder (hdr straight to the panel), null while there is none
    public Surface videoSurfaceObject() {
        return videoNow;
    }

    // the decoder's picture fills the view: the view takes the video's shape then (w, h: display
    // size), 0 = the whole screen (mpv letterboxes itself). again when the window changes size
    // (picture in picture)
    private int fitW, fitH;
    public void videoFit(final int w, final int h) {
        runOnUiThread(() -> {
            fitW = w;
            fitH = h;
            if (video == null)
                return;
            View content = findViewById(android.R.id.content);
            int cw = content.getWidth(), ch = content.getHeight();
            FrameLayout.LayoutParams lp;
            if (w <= 0 || h <= 0 || cw <= 0 || ch <= 0) {
                lp = new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT);
            } else {
                double s = Math.min((double) cw / w, (double) ch / h);
                lp = new FrameLayout.LayoutParams((int) Math.round(w * s), (int) Math.round(h * s), Gravity.CENTER);
            }
            video.setLayoutParams(lp);
        });
    }

    public void videoShown(final boolean on) {
        runOnUiThread(() -> {
            if (video == null) {
                if (!on)
                    return;
                video = new SurfaceView(this);
                video.getHolder().setFormat(PixelFormat.RGBA_1010102);
                video.getHolder().addCallback(new SurfaceHolder.Callback() {
                    @Override public void surfaceCreated(SurfaceHolder h) {}
                    @Override public void surfaceChanged(SurfaceHolder h, int format, int w, int ht) {
                        videoNow = h.getSurface();
                        videoSurface(h.getSurface(), w, ht);
                    }
                    @Override public void surfaceDestroyed(SurfaceHolder h) {
                        videoNow = null;
                        videoSurface(null, 0, 0);
                    }
                });
                ViewGroup content = findViewById(android.R.id.content);
                content.addView(video, 0, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            }
            video.setVisibility(on ? View.VISIBLE : View.GONE);
            videoUp = on;
            applyBars();
            // and once more when the turn is over
            if (on && Build.VERSION.SDK_INT == 30)
                getWindow().getDecorView().postDelayed(hideAgain, 1500);
            // off the player page: home leaves the app as usual
            if (playingNow != null)
                pipParams();
        });
    }

    // the panel's hdr10 peak in nits, 0 without hdr10
    public float hdrPeak() {
        try {
            Display d = getWindowManager().getDefaultDisplay();
            Display.HdrCapabilities caps = d.getHdrCapabilities();
            if (caps == null)
                return 0;
            for (int t : caps.getSupportedHdrTypes())
                if (t == Display.HdrCapabilities.HDR_TYPE_HDR10) {
                    float peak = caps.getDesiredMaxLuminance();
                    // some panels report nothing: a common phone peak then
                    return peak > 50 ? peak : 500;
                }
        } catch (Exception ignored) {
        }
        return 0;
    }

    // the hardware decodes 4k of this kind: 1 yes, 0 no, -1 not known
    public int decodes4k(String mime) {
        try {
            for (MediaCodecInfo c : new MediaCodecList(MediaCodecList.REGULAR_CODECS).getCodecInfos()) {
                if (c.isEncoder())
                    continue;
                String n = c.getName().toLowerCase();
                boolean soft = Build.VERSION.SDK_INT >= 29 ? !c.isHardwareAccelerated()
                    : n.startsWith("omx.google.") || n.startsWith("c2.android.");
                if (soft)
                    continue;
                for (String t : c.getSupportedTypes()) {
                    if (!t.equalsIgnoreCase(mime))
                        continue;
                    MediaCodecInfo.VideoCapabilities v = c.getCapabilitiesForType(t).getVideoCapabilities();
                    if (v != null && v.isSizeSupported(3840, 2160))
                        return 1;
                }
            }
            return 0;
        } catch (Exception ignored) {
            return -1;
        }
    }

    // refresh rate matching (android tv): "current,id:hz,id:hz" for the modes at the current size
    public String displayModes() {
        try {
            Display d = getWindowManager().getDefaultDisplay();
            Display.Mode cur = d.getMode();
            StringBuilder b = new StringBuilder().append(cur.getModeId());
            for (Display.Mode m : d.getSupportedModes())
                if (m.getPhysicalWidth() == cur.getPhysicalWidth() && m.getPhysicalHeight() == cur.getPhysicalHeight())
                    b.append(',').append(m.getModeId()).append(':').append(m.getRefreshRate());
            return b.toString();
        } catch (Exception e) {
            return "";
        }
    }

    // the window asks for that mode (0: the system's own again); the tv switches by itself
    public void displayMode(final int id) {
        runOnUiThread(() -> {
            WindowManager.LayoutParams p = getWindow().getAttributes();
            if (p.preferredDisplayModeId == id)
                return;
            p.preferredDisplayModeId = id;
            getWindow().setAttributes(p);
        });
    }

    // the library's folders: videos on shared storage (android 13 asks per media type)
    public void askMedia() {
        if (!seesMedia())
            runOnUiThread(() -> requestPermissions(new String[] { MEDIA }, 1));
    }
    private static final String MEDIA = Build.VERSION.SDK_INT >= 33 ? Manifest.permission.READ_MEDIA_VIDEO : Manifest.permission.READ_EXTERNAL_STORAGE;
    private boolean seesMedia() { return checkSelfPermission(MEDIA) == PackageManager.PERMISSION_GRANTED; }

    // a profile picture from the phone's gallery: shrunk, turned upright and saved into the
    // avatars folder (the app's own, nothing else can put files there). "" when none came back
    private static native void picturePicked(String path);
    private static final int PICK_PICTURE = 7;
    private String pickDir;

    private Intent pictureIntent() {
        return new Intent(Intent.ACTION_GET_CONTENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE);
    }

    // back at the top on a phone: away like any app, nothing lost
    public void toBackground() {
        runOnUiThread(() -> moveTaskToBack(true));
    }

    public boolean canPickPicture() {
        return pictureIntent().resolveActivity(getPackageManager()) != null;
    }

    public void pickPicture(final String dir) {
        runOnUiThread(() -> {
            pickDir = dir;
            try {
                startActivityForResult(pictureIntent(), PICK_PICTURE);
            } catch (Exception e) {
                picturePicked("");
            }
        });
    }

    // a file from the phone (an extension, subtitles): android hands out only a stream, so it's copied
    // into the app's cache. "" = none picked, "!big" = over max bytes, "!fail" = couldn't be read
    private static native void filePicked(String tag, String path);
    // a trailer played to its end (Trailer: Play Trailer goes on to the first episode)
    static native void trailerEnded();
    private static native void keyboardUp(int px);
    private int keyboard = 0;
    private static final int PICK_FILE = 8;
    private String pickTag = "";
    private long pickMax;

    private Intent fileIntent() {
        return new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE);
    }

    public boolean canPickFile() {
        return fileIntent().resolveActivity(getPackageManager()) != null;
    }

    public void pickFile(final String tag, final long max) {
        runOnUiThread(() -> {
            pickTag = tag;
            pickMax = max;
            try {
                startActivityForResult(fileIntent(), PICK_FILE);
            } catch (Exception e) {
                filePicked(tag, "");
            }
        });
    }

    // a library folder through the system's picker: filePicked("folder", its path), what the library reads. the
    // videos are asked for first, or a scan finds none. the picker doesn't give out the downloads folder, that
    // one is taken without it
    private static final int PICK_FOLDER = 9, ASK_FOLDER = 2;
    private boolean pickDownloads;

    private Intent folderIntent() {
        return new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
    }

    public boolean canPickFolder() {
        return !leanback() && folderIntent().resolveActivity(getPackageManager()) != null;
    }

    public void pickFolder(final boolean downloads) {
        runOnUiThread(() -> {
            pickDownloads = downloads;
            if (seesMedia()) askFolder(); else requestPermissions(new String[] { MEDIA }, ASK_FOLDER);
        });
    }

    private void askFolder() {
        if (pickDownloads) {
            filePicked("folder", Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS).getPath());
            return;
        }
        try {
            startActivityForResult(folderIntent(), PICK_FOLDER);
        } catch (Exception e) {
            filePicked("folder", "");
        }
    }

    @Override
    public void onRequestPermissionsResult(int request, String[] what, int[] got) {
        if (request == ASK_FOLDER) askFolder(); else super.onRequestPermissionsResult(request, what, got);
    }

    // "primary:Movies/Kids", "1A2B-3C4D:Shows" (a card or a drive), "raw:/storage/...": a cloud's has no path
    private String folderPath(Uri tree) {
        String id = DocumentsContract.getTreeDocumentId(tree);
        int at = id.indexOf(':');
        String root = id.substring(0, Math.max(0, at)), rest = id.substring(at + 1);
        File dir = root.equals("raw") ? new File(rest) : !"com.android.externalstorage.documents".equals(tree.getAuthority()) ? null
            : new File(root.equals("primary") ? Environment.getExternalStorageDirectory()
                     : root.equals("home") ? Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS) : new File("/storage", root), rest);
        return dir != null && dir.isDirectory() ? dir.getPath() : "!fail";
    }

    private String copyPicked(Uri uri, String tag, long max) {
        String name = null;
        try (Cursor c = getContentResolver().query(uri, new String[] { OpenableColumns.DISPLAY_NAME }, null, null, null)) {
            if (c != null && c.moveToFirst())
                name = c.getString(0);
        } catch (Exception ignored) {
        }
        // the name is kept for its extension and the subtitle list: no folders, no hidden files
        name = name == null ? "" : name.replaceAll("[/\\\\:\\x00-\\x1f]", "_").replaceAll("^\\.+", "");
        if (name.isEmpty())
            name = "file";
        if (name.length() > 120)
            name = name.substring(name.length() - 120);
        // one folder per kind, only its latest pick kept
        File dir = new File(new File(getCacheDir(), "picked"), tag.replaceAll("[^a-z]", ""));
        File[] old = dir.listFiles();
        if (old != null)
            for (File f : old)
                f.delete();
        dir.mkdirs();
        File out = new File(dir, name);
        String err = null;
        try (InputStream in = getContentResolver().openInputStream(uri); FileOutputStream f = new FileOutputStream(out)) {
            if (in == null)
                err = "!fail";
            byte[] b = new byte[65536];
            long n = 0;
            for (int r; err == null && (r = in.read(b)) > 0; ) {
                n += r;
                if (n > max)
                    err = "!big";
                else
                    f.write(b, 0, r);
            }
        } catch (Exception e) {
            err = "!fail";
        }
        if (err == null)
            return out.getAbsolutePath();
        out.delete();
        return err;
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        if (request == PICK_FILE) {
            final String tag = pickTag;
            final long max = pickMax;
            final Uri uri = result == RESULT_OK && data != null ? data.getData() : null;
            if (uri == null)
                filePicked(tag, "");
            else
                new Thread(() -> filePicked(tag, copyPicked(uri, tag, max))).start();
            return;
        }
        if (request == PICK_FOLDER) {
            final Uri tree = result == RESULT_OK && data != null ? data.getData() : null;
            filePicked("folder", tree == null ? "" : folderPath(tree));
            return;
        }
        if (request != PICK_PICTURE) {
            super.onActivityResult(request, result, data);
            return;
        }
        final Uri uri = result == RESULT_OK && data != null ? data.getData() : null;
        if (uri == null) {
            picturePicked("");
            return;
        }
        new Thread(() -> picturePicked(savePicture(uri))).start();
    }

    private String savePicture(Uri uri) {
        try {
            BitmapFactory.Options o = new BitmapFactory.Options();
            o.inJustDecodeBounds = true;
            try (InputStream in = getContentResolver().openInputStream(uri)) {
                BitmapFactory.decodeStream(in, null, o);
            }
            if (o.outWidth <= 0 || o.outHeight <= 0)
                return "";
            // about 512 px on the short side is plenty for a round avatar
            int sample = 1;
            while (Math.min(o.outWidth, o.outHeight) / (sample * 2) >= 512)
                sample *= 2;
            BitmapFactory.Options d = new BitmapFactory.Options();
            d.inSampleSize = sample;
            Bitmap b;
            try (InputStream in = getContentResolver().openInputStream(uri)) {
                b = BitmapFactory.decodeStream(in, null, d);
            }
            if (b == null)
                return "";
            int turn = 0;
            try (InputStream in = getContentResolver().openInputStream(uri)) {
                switch (new ExifInterface(in).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                    case ExifInterface.ORIENTATION_ROTATE_90: turn = 90; break;
                    case ExifInterface.ORIENTATION_ROTATE_180: turn = 180; break;
                    case ExifInterface.ORIENTATION_ROTATE_270: turn = 270; break;
                }
            } catch (Exception ignored) {
            }
            if (turn != 0) {
                Matrix m = new Matrix();
                m.postRotate(turn);
                b = Bitmap.createBitmap(b, 0, 0, b.getWidth(), b.getHeight(), m, true);
            }
            File dir = new File(pickDir);
            dir.mkdirs();
            boolean alpha = b.hasAlpha();
            File out = new File(dir, "picture-" + System.currentTimeMillis() + (alpha ? ".png" : ".jpg"));
            try (FileOutputStream f = new FileOutputStream(out)) {
                b.compress(alpha ? Bitmap.CompressFormat.PNG : Bitmap.CompressFormat.JPEG, 90, f);
            }
            return out.getAbsolutePath();
        } catch (Exception e) {
            return "";
        }
    }

    private static String name(int code) {
        switch (code) {
            case KeyEvent.KEYCODE_BUTTON_A: return "south";
            case KeyEvent.KEYCODE_BUTTON_B: return "east";
            case KeyEvent.KEYCODE_BUTTON_X: return "west";
            case KeyEvent.KEYCODE_BUTTON_Y: return "north";
            case KeyEvent.KEYCODE_BUTTON_L1: return "lb";
            case KeyEvent.KEYCODE_BUTTON_R1: return "rb";
            case KeyEvent.KEYCODE_BUTTON_L2: return "lt";
            case KeyEvent.KEYCODE_BUTTON_R2: return "rt";
            case KeyEvent.KEYCODE_BUTTON_THUMBL: return "ls";
            case KeyEvent.KEYCODE_BUTTON_THUMBR: return "rs";
            case KeyEvent.KEYCODE_BUTTON_START: return "start";
            case KeyEvent.KEYCODE_BUTTON_SELECT: return "back";
            case KeyEvent.KEYCODE_BUTTON_MODE: return "guide";
            default: return null;
        }
    }

    private static String kind(InputDevice d) {
        if (d == null)
            return "generic";
        switch (d.getVendorId()) {
            case 0x054c: return d.getProductId() == 0x05c4 || d.getProductId() == 0x09cc ? "playstation4" : "playstation";
            case 0x045e: return "xbox";
            case 0x057e: return "nintendo";
            case 0x28de: return "steam";
            // xbox letters on them: razer, logitech, nvidia, google, amazon, backbone, gamesir
            case 0x1532: case 0x046d: case 0x0955: case 0x18d1: case 0x1949: case 0x358a: case 0x3537: return "letters";
            default: return "generic";
        }
    }

    // what plays (src/media_android.cpp): the media notification, picture in picture. its buttons
    // reach mpv straight (static: the notification's service calls them too)
    static native void mediaAction(String what, long ms);
    private static native void appAway(boolean away);
    private static native void pipMode(boolean on);
    private static NoonixActivity self;
    private PlayingNow playingNow;
    private int picW, picH;

    static void mediaPressed(String what) {
        NoonixActivity a = self;
        if (a != null)
            a.runOnUiThread(() -> a.playingNow.pressed(what));
    }

    public void mediaState(final String line1, final String line2, final String art, final boolean on, final boolean playing,
                           final long pos, final long dur, final int w, final int h) {
        runOnUiThread(() -> {
            picW = w;
            picH = h;
            playingNow.update(line1, line2, art, on, playing, pos, dur);
            pipParams();
        });
    }

    private Boolean leanback;
    boolean leanback() {
        if (leanback == null)
            leanback = getPackageManager().hasSystemFeature(PackageManager.FEATURE_LEANBACK);
        return leanback;
    }

    // the player's cast button: the system's own cast screen (screen mirroring), where the phone has one
    private static final String CAST_SETTINGS = "android.settings.CAST_SETTINGS";
    public boolean canCast() {
        return !leanback() && new Intent(CAST_SETTINGS).resolveActivity(getPackageManager()) != null;
    }

    // the info page's trailer, in the app (Trailer.java)
    public boolean playTrailer(String url) {
        return Trailer.show(this, url);
    }

    public void castSettings() {
        runOnUiThread(() -> {
            try {
                startActivity(new Intent(CAST_SETTINGS));
            } catch (Exception ignored) {
            }
        });
    }

    // swiped up or home pressed while a video plays: it goes on in a small window (not on a tv)
    private boolean pipOk() {
        return Build.VERSION.SDK_INT >= 26 && !leanback() && getPackageManager().hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE);
    }

    private PictureInPictureParams pipBuild() {
        PictureInPictureParams.Builder b = new PictureInPictureParams.Builder();
        if (picW > 0 && picH > 0) {
            // the system takes 1:2.39 to 2.39:1
            double r = Math.max(1 / 2.39, Math.min(2.39, (double) picW / picH));
            b.setAspectRatio(new Rational((int) Math.round(r * 1000), 1000));
        }
        if (Build.VERSION.SDK_INT >= 31)
            b.setAutoEnterEnabled(videoUp && playingNow.playing()).setSeamlessResizeEnabled(false);
        return b.build();
    }

    private void pipParams() {
        if (pipOk())
            setPictureInPictureParams(pipBuild());
    }

    @Override
    protected void onUserLeaveHint() {
        super.onUserLeaveHint();
        // android 12+ goes in on its own (auto enter)
        if (Build.VERSION.SDK_INT < 31 && pipOk() && videoUp && playingNow.playing()) {
            try {
                enterPictureInPictureMode(pipBuild());
            } catch (Exception ignored) {
            }
        }
    }

    private boolean inPip, pipLeft;
    @Override
    public void onPictureInPictureModeChanged(boolean on, Configuration c) {
        super.onPictureInPictureModeChanged(on, c);
        // out of the small window: back to full screen (resumed next) or closed (stopped next)
        pipLeft = inPip && !on;
        inPip = on;
        try {
            pipMode(on);
        } catch (UnsatisfiedLinkError notYet) {
        }
    }

    // out of sight, not in a small window: the sound goes on without the picture. a tv stops
    private boolean away;
    @Override
    protected void onStop() {
        super.onStop();
        leftFor();
        if (!playingNow.playing())
            return;
        try {
            // the small window closed: the video stops with it. still in the small window = the
            // screen went off: only the sound goes on, the picture comes back in onStart
            if (!inPip && (leanback() || pipLeft)) {
                mediaAction("pause", 0);
            } else {
                appAway(true);
                away = true;
            }
        } catch (UnsatisfiedLinkError notYet) {
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        pipLeft = false;
        opening = false;
    }

    @Override
    protected void onStart() {
        super.onStart();
        if (away) {
            away = false;
            try {
                appAway(false);
            } catch (UnsatisfiedLinkError notYet) {
            }
        }
    }

    @Override
    protected void onDestroy() {
        playingNow.stop();
        if (self == this)
            self = null;
        super.onDestroy();
    }

    // tests: am start ... --es noonixEnv "NOONIX_HIDE=1,2 NOONIX_MUTE=1". qt takes no launch arguments
    // in a release build, and there only these harmless few are let in (a debuggable build takes any).
    // any app can send this extra: nothing here may reach mpv's options or write a file
    private static final String[] TEST_ENV = {"NOONIX_HIDE", "NOONIX_MUTE", "NOONIX_KEYLOG", "NOONIX_PHONE", "NOONIX_SCALE", "NOONIX_GRIDW", "NOONIX_UPRIGHT", "QT_LOGGING_RULES"};

    @Override
    public void onCreate(Bundle state) {
        String env = getIntent() != null ? getIntent().getStringExtra("noonixEnv") : null;
        if (env != null) {
            boolean debuggable = (getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0;
            for (String pair : env.trim().split("\\s+")) {
                int eq = pair.indexOf('=');
                if (eq <= 0)
                    continue;
                String name = pair.substring(0, eq);
                if (!debuggable && !Arrays.asList(TEST_ENV).contains(name))
                    continue;
                try {
                    Os.setenv(name, pair.substring(eq + 1), true);
                } catch (Exception ignored) {
                }
            }
        }
        orient();
        super.onCreate(state);
        self = this;
        playingNow = new PlayingNow(this);
        // picture in picture: the window shrinks, the video's view follows
        findViewById(android.R.id.content).addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> {
            if (r - l != or - ol || b - t != ob - ot)
                videoFit(fitW, fitH);
        });
        // where the keyboard starts: qt can't tell on its own upright (the window never resizes for it)
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().getDecorView().setOnApplyWindowInsetsListener((v, in) -> {
                int h = in.isVisible(WindowInsets.Type.ime()) ? in.getInsets(WindowInsets.Type.ime()).bottom : 0;
                // a floating one leaves only a strip
                if (h < 120 * getResources().getDisplayMetrics().density)
                    h = 0;
                if (h != keyboard) {
                    keyboard = h;
                    try {
                        keyboardUp(h);
                    } catch (UnsatisfiedLinkError ignored) {
                        // the app's own code isn't in yet
                    }
                }
                // android 11: bars swiped out over a video go away again on their own
                if (Build.VERSION.SDK_INT == 30) {
                    v.removeCallbacks(hideAgain);
                    if (videoUp && in.isVisible(WindowInsets.Type.navigationBars()))
                        v.postDelayed(hideAgain, 3000);
                }
                return v.onApplyWindowInsets(in);
            });
        }
        // qt hides the bars again on its own (full screen): put the gesture line back after it
        getWindow().getDecorView().getViewTreeObserver().addOnGlobalLayoutListener(() -> {
            if (!videoUp || Build.VERSION.SDK_INT == 30 && barsTaken())
                applyBars();
        });
    }

    // a phone opens and turns the way it's held (the manifest says so already, nothing
    // turns at launch), a tablet stays on its side. NOONIX_UPRIGHT=1|0 says otherwise (tests)
    static boolean upright = false;
    private void orient() {
        int asked = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE;
        try {
            asked = getPackageManager().getActivityInfo(getComponentName(), 0).screenOrientation;
        } catch (PackageManager.NameNotFoundException ignored) {
        }
        String e = Os.getenv("NOONIX_UPRIGHT");
        boolean on = e != null && !e.isEmpty() ? !e.equals("0") : asked == ActivityInfo.SCREEN_ORIENTATION_FULL_USER;
        upright = on && getResources().getConfiguration().smallestScreenWidthDp < 600
                && !getPackageManager().hasSystemFeature(PackageManager.FEATURE_LEANBACK);
        int want = upright ? ActivityInfo.SCREEN_ORIENTATION_FULL_USER : ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE;
        if (want != asked)
            setRequestedOrientation(want);
        if (upright) {
            // the pages move their own pieces as it turns: the old screen fades off them, no spinning picture
            WindowManager.LayoutParams lp = getWindow().getAttributes();
            lp.rotationAnimation = WindowManager.LayoutParams.ROTATION_ANIMATION_CROSSFADE;
            getWindow().setAttributes(lp);
        }
    }

    // a phone: landscape while a video is up, then the way the phone is held again. lying flat it says
    // neither and the system would leave it sideways: upright then, if that's how the video found it
    private OrientationEventListener tiltWatch;
    private int tilt = OrientationEventListener.ORIENTATION_UNKNOWN;
    private boolean cameUp = false, sideways = false;
    private final Runnable letTurn = () -> {
        sideways = false;
        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_FULL_USER);
    };
    public void turnLandscape(boolean on) {
        if (!upright)
            return;
        runOnUiThread(() -> {
            View v = getWindow().getDecorView();
            v.removeCallbacks(letTurn);
            if (tiltWatch == null)
                tiltWatch = new OrientationEventListener(this) {
                    @Override public void onOrientationChanged(int deg) { tilt = deg; }
                };
            if (on) {
                if (!sideways)      // the next video before it stood up: still on its side because of us
                    cameUp = getResources().getConfiguration().orientation == Configuration.ORIENTATION_PORTRAIT;
                sideways = true;
                tilt = OrientationEventListener.ORIENTATION_UNKNOWN;
                if (tiltWatch.canDetectOrientation())
                    tiltWatch.enable();
                setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
                return;
            }
            tiltWatch.disable();
            boolean auto = android.provider.Settings.System.getInt(getContentResolver(), "accelerometer_rotation", 0) == 1;
            boolean side = tilt > 45 && tilt < 135 || tilt > 225 && tilt < 315;
            boolean up = tilt >= 0 && (tilt <= 45 || tilt >= 315);
            if (auto && (up || !side && cameUp)) {
                setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_PORTRAIT);
                v.postDelayed(letTurn, 1000);
            } else {
                letTurn.run();
            }
        });
    }

    // qt's full screen hides every bar: with gesture navigation the first edge swipe then only
    // brings them out and back needs a second one. outside the player the gesture line stays
    // (drawn over, see-through) so one swipe goes back
    private volatile boolean videoUp = false;
    boolean playingVideo() { return videoUp; }
    private boolean gestureNav() {
        return android.provider.Settings.Secure.getInt(getContentResolver(), "navigation_mode", 0) == 2;
    }
    // a phone held upright shows the status bar (over the page, light on dark), sideways and videos don't
    @SuppressWarnings("deprecation")
    private void statusBar() {
        if (!upright)
            return;
        boolean show = !videoUp && getResources().getConfiguration().orientation == Configuration.ORIENTATION_PORTRAIT;
        Window w = getWindow();
        View v = w.getDecorView();
        if (show && (w.getAttributes().flags & WindowManager.LayoutParams.FLAG_FULLSCREEN) != 0)
            w.clearFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN);
        if (show && w.getStatusBarColor() != 0)
            w.setStatusBarColor(0);
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController c = w.getInsetsController();
            WindowInsets in = v.getRootWindowInsets();
            if (c == null || in == null || in.isVisible(WindowInsets.Type.statusBars()) == show)
                return;
            if (show) {
                c.setSystemBarsAppearance(0, WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS);
                c.show(WindowInsets.Type.statusBars());
            } else {
                c.hide(WindowInsets.Type.statusBars());
            }
            return;
        }
        int was = v.getSystemUiVisibility();
        int now = show ? was & ~(View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR)
                           | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                       : was | View.SYSTEM_UI_FLAG_FULLSCREEN;
        if (now != was)
            v.setSystemUiVisibility(now);
    }
    // qt asks for its own way with the bars
    private boolean barsTaken() {
        WindowInsetsController c = getWindow().getInsetsController();
        return c != null && c.getSystemBarsBehavior() != WindowInsetsController.BEHAVIOR_SHOW_BARS_BY_SWIPE;
    }
    private final Runnable hideAgain = () -> { if (videoUp) applyBars(); };
    private void applyBars() {
        WindowInsetsController c = Build.VERSION.SDK_INT < 30 ? null : getWindow().getInsetsController();
        // android 11 alone: hidden bars come back with any touch otherwise (the transient ones there
        // swallow the back swipe)
        if (c != null && Build.VERSION.SDK_INT == 30 && c.getSystemBarsBehavior() != WindowInsetsController.BEHAVIOR_SHOW_BARS_BY_SWIPE)
            c.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_BARS_BY_SWIPE);
        statusBar();
        if (Build.VERSION.SDK_INT < 30 || !gestureNav())
            return;
        WindowInsets in = getWindow().getDecorView().getRootWindowInsets();
        if (c == null || in == null)
            return;
        getWindow().setNavigationBarColor(0);
        getWindow().setNavigationBarContrastEnforced(false);
        if (videoUp) {
            if (in.isVisible(WindowInsets.Type.navigationBars()))
                c.hide(WindowInsets.Type.systemBars());
        } else if (!in.isVisible(WindowInsets.Type.navigationBars())) {
            c.show(WindowInsets.Type.navigationBars());
        }
    }

    @Override
    public void onWindowFocusChanged(boolean focus) {
        super.onWindowFocusChanged(focus);
        if (focus)
            applyBars();
    }

    // a real haptic engine (android 11+ with the system's click and tick): older phones only buzz, so
    // they get none
    private Boolean hapticOk;
    public boolean canHaptic() {
        if (hapticOk == null) {
            boolean ok = false;
            if (Build.VERSION.SDK_INT >= 30) {
                Vibrator v = getSystemService(Vibrator.class);
                ok = v != null && v.hasVibrator() && v.areAllPrimitivesSupported(
                        VibrationEffect.Composition.PRIMITIVE_CLICK, VibrationEffect.Composition.PRIMITIVE_TICK);
            }
            hapticOk = ok;
        }
        return hapticOk;
    }

    // the launcher's icon: the manifest has an entry for each (tools/icons.py), only the picked one is on.
    // the new one first, or the app would be gone from the launcher in between
    public boolean canIcon() { return !leanback(); }
    // android closes an app whose icon goes, so it waits until you've left: not for a page of ours in
    // another app (a sign in, a file picker), a video that plays on or the screen going off
    private volatile String nextIcon;
    private boolean opening;
    public void setIcon(final String id) { nextIcon = id; }
    @Override
    public void startActivityForResult(Intent intent, int code, Bundle options) {
        opening = true;
        super.startActivityForResult(intent, code, options);
    }
    private void leftFor() {
        if (opening || inPip || isChangingConfigurations() || playingNow.playing()) return;
        if (!((PowerManager) getSystemService(POWER_SERVICE)).isInteractive()) return;
        String id = nextIcon;
        nextIcon = null;
        if (id != null) putIcon(id);
        nightIcon();
    }
    // launchers keep the picture they drew once: when day has turned to night (or back) they hear that the
    // app changed and draw a dynamic icon again. an entry that's off goes from one kind of off to the other
    private void nightIcon() {
        int night = getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK;
        SharedPreferences prefs = getPreferences(MODE_PRIVATE);
        if (prefs.getInt("icon_night", 0) == night) return;
        prefs.edit().putInt("icon_night", night).apply();
        PackageManager pm = getPackageManager();
        try {
            boolean dynamic = false;
            for (ActivityInfo a : pm.getPackageInfo(getPackageName(), PackageManager.GET_ACTIVITIES).activities) dynamic |= a.name.contains(".icon.dyn_");
            if (!dynamic) return;
            ComponentName off = new ComponentName(getPackageName(), getPackageName() + ".icon.white");
            pm.setComponentEnabledSetting(off, pm.getComponentEnabledSetting(off) == PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                ? PackageManager.COMPONENT_ENABLED_STATE_DEFAULT : PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP);
        } catch (PackageManager.NameNotFoundException e) { /* it's this app */ }
    }
    private void putIcon(String id) {
        PackageManager pm = getPackageManager();
        String own = getPackageName();
        ComponentName to = new ComponentName(own, id.isEmpty() ? own + ".NoonixActivity" : own + ".icon." + id);
        try {
            ActivityInfo[] all = pm.getPackageInfo(own, PackageManager.GET_ACTIVITIES | PackageManager.MATCH_DISABLED_COMPONENTS).activities;
            boolean known = false;
            for (ActivityInfo a : all) known |= a.name.equals(to.getClassName());
            // one that's gone since: the app's own
            if (!known) to = new ComponentName(own, own + ".NoonixActivity");
            iconOn(pm, to, true);
            for (ActivityInfo a : all)
                if (a.targetActivity != null && !a.name.equals(to.getClassName())) iconOn(pm, new ComponentName(own, a.name), false);
        } catch (PackageManager.NameNotFoundException e) { /* it's this app */ }
    }
    private void iconOn(PackageManager pm, ComponentName c, boolean on) {
        int now = pm.getComponentEnabledSetting(c);
        boolean was = now == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT ? c.getClassName().endsWith(".NoonixActivity") : now == PackageManager.COMPONENT_ENABLED_STATE_ENABLED;
        if (was != on)
            pm.setComponentEnabledSetting(c, on ? PackageManager.COMPONENT_ENABLED_STATE_ENABLED : PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP);
    }

    // a light touch under the finger (src/remote.cpp Desktop::haptic), the view's own: it follows the
    // phone's touch feedback setting. soft a button, select a switch or tab, pop a held card's menu,
    // done something added
    // grab and step: a line dragged into its place, felt on every phone
    public void haptic(final String kind) {
        if (!canHaptic() && !kind.equals("grab") && !kind.equals("step")) return;
        runOnUiThread(() -> {
            View v = getWindow().getDecorView();
            int c;
            switch (kind) {
                case "select": case "step": c = Build.VERSION.SDK_INT >= 34 ? HapticFeedbackConstants.SEGMENT_TICK : HapticFeedbackConstants.CLOCK_TICK; break;
                case "pop": case "grab": c = HapticFeedbackConstants.LONG_PRESS; break;
                case "done": c = Build.VERSION.SDK_INT >= 30 ? HapticFeedbackConstants.CONFIRM : HapticFeedbackConstants.VIRTUAL_KEY; break;
                default: c = Build.VERSION.SDK_INT >= 27 ? HapticFeedbackConstants.KEYBOARD_TAP : HapticFeedbackConstants.VIRTUAL_KEY;
            }
            v.performHapticFeedback(c);
        });
    }

    // the last key came from no real device: the gesture or nav bar back, the on-screen keyboard.
    // those leave touch mode alone (src/input.cpp)
    private static volatile boolean lastKeyVirtual = false;
    public static boolean lastKeyVirtual() { return lastKeyVirtual; }

    @Override
    public boolean dispatchKeyEvent(KeyEvent e) {
        lastKeyVirtual = e.getDeviceId() == KeyCharacterMap.VIRTUAL_KEYBOARD;
        String n = name(e.getKeyCode());
        if (n == null)
            return super.dispatchKeyEvent(e);
        if (e.getRepeatCount() == 0 && e.getAction() != KeyEvent.ACTION_MULTIPLE) {
            try {
                padButton(n, e.getAction() == KeyEvent.ACTION_DOWN, kind(e.getDevice()));
            } catch (UnsatisfiedLinkError notYet) {
                // the app's library isn't up yet
            }
        }
        return true;
    }
}
