#pragma once
// d-bus local.NoonixTV: the remote daemon sends Key(button) / InputKind(kind) here like it does for
// tv-terminal; buttons become ordinary key events so qml focus handles remote, pad and keyboard alike.
// the remote works while another app has the keyboard: keys go straight in, nothing is activated
#include <QKeyEvent>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QRectF>
#include <QTranslator>
#include <QVariant>
#include <QWindow>

class QQmlEngine;
class QScreen;

// on a posted key event: the mouse stands behind it (Remote::pointerKey)
inline constexpr quint32 pointerKeyMark = 0x4e58;

class Remote : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "local.NoonixTV")
    Q_PROPERTY(QString inputKind READ inputKind NOTIFY inputKindChanged)
public:
    explicit Remote(QObject *parent = nullptr);
    void setWindow(QWindow *w);
    // a normal window with its title bar, or fullscreen; shows the window that way
    Q_INVOKABLE void setTitleBar(bool on);
    // the pointer's fullscreen button / double click: fullscreen or a normal window, for now only
    // (the title bar setting stays what it is)
    Q_INVOKABLE void toggleFullScreen();
    // the "exit full screen" bar: a window from now on, like the title bar setting
    Q_INVOKABLE void exitFullScreen();
    // settings › playback › screen: the screens there are ({name, label, main}), and going to one
    // now ("" = the main screen); the choice itself is saved by the page
    Q_INVOKABLE QVariantList screens() const;
    Q_INVOKABLE void useScreen(const QString &name);
    Q_PROPERTY(bool fullScreen READ fullScreen NOTIFY fullScreenChanged)
    // the title bar setting is on: the window has its own buttons (no fullscreen button of ours)
    Q_PROPERTY(bool titleBar READ titleBar NOTIFY fullScreenChanged)
    bool titleBar() const { return m_titleBar; }
    bool fullScreen() const;
    bool registerService();
    QString inputKind() const { return m_kind; }
    // kwin id of the tv wallpaper window, from the remote daemon's state ("" until it answers).
    // asked without waiting: a blocking call froze the gui thread whenever the daemon was slow
    Q_PROPERTY(QString wallpaperId READ wallpaperId NOTIFY wallpaperIdChanged)
    QString wallpaperId() const { return m_wallId; }
    Q_INVOKABLE void askWallpaper();
    // tell the screensaver whether we hide its wallpaper (paused) or show it through glass
    Q_INVOKABLE void setCovered(bool covered);
    // tell it our glass shows the wallpaper (its clock fades away meanwhile)
    Q_INVOKABLE void setGlass(bool on);
    void release();
    // where the window's screen lies, in window coordinates (the wallpaper drawn there looks like
    // the window is see-through). empty: not known, fill the window
    Q_PROPERTY(QRectF wallRect READ wallRect NOTIFY wallRectChanged)
    QRectF wallRect() const { return m_wallRect; }

protected:
    bool eventFilter(QObject *obj, QEvent *ev) override;

private:
    // raise() on purpose (a second start, the quick menu): take the keyboard too. keys never do
    void activate();
    void windowOn(QScreen *to, QSize size);

public slots:
    Q_SCRIPTABLE void Key(const QString &button);
    // a key the mouse stands for (a click is ok, right click is back): the mouse stays in charge
    Q_INVOKABLE void pointerKey(const QString &button);
    Q_SCRIPTABLE void InputKind(const QString &kind);
    // the remote daemon: ok is down / up (key() alone says nothing about a hold)
    Q_SCRIPTABLE void OkHeld(bool down) { emit okHeld(down); }
    Q_SCRIPTABLE void Raise();
    // test runs only (NOONIX_TEST=1): the mouse moves to x, y in the window, a left click there
    Q_SCRIPTABLE void Pointer(double x, double y);
    Q_SCRIPTABLE void Click(double x, double y);
    Q_SCRIPTABLE void Button(double x, double y, int button);
    Q_SCRIPTABLE void Wheel(double x, double y, int dx, int dy);
    Q_SCRIPTABLE void Press(int key, const QString &text);
    Q_SCRIPTABLE void Grab(const QString &path);
    Q_SCRIPTABLE void Hold(double x, double y, int ms);
    // a finger: down at x1, y1, along to x2, y2 over ms, up there (rest: ms still before it lifts)
    Q_SCRIPTABLE void Swipe(double x1, double y1, double x2, double y2, int ms, int rest);
    // the mouse: pressed at x1, y1, dragged to x2, y2 over ms, released after rest
    Q_SCRIPTABLE void Drag(double x1, double y1, double x2, double y2, int ms, int rest);
    // the overlay: its launch card has dissolved over our splash, the splash can play
    Q_SCRIPTABLE void Revealed() { emit revealed(); }
    // kwin (wayland keeps a window's place from it): "x,y,w,h,screen x,y,w,h", logical px
    Q_SCRIPTABLE void Placed(const QString &g);

signals:
    void inputKindChanged();
    void wallpaperIdChanged();
    void fullScreenChanged();
    void revealed();
    void padKey(const QString &button);
    void okHeld(bool down);
    void wallRectChanged();

private:
    bool m_covered = false;
    bool m_glass = false;
    bool m_alt = false;
    bool m_refull = false;
    bool m_titleBar = false;
    bool m_keyFromPointer = false;
    bool m_asking = false;
    QString m_wallId;
    QRectF m_wallRect;
    bool m_placeScript = false;
    void setWallRect(const QRectF &r);
    void followPlace();
    QPointer<QWindow> m_window;
    QString m_kind = QStringLiteral("remote");
};

class Desktop : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool debug READ debug CONSTANT)
    // dev: NOONIX_PLAY='{"kind":"show","tmdb":85552,"season":1,"episode":3}' plays it at start
    // (with "stream": {...} that exact source)
    Q_PROPERTY(QString devPlay READ devPlay CONSTANT)
    // NOONIX_WALLPAPER_OUTPUT: the screen whose animated wallpaper we pause while we cover it
    Q_PROPERTY(QString wallpaperOutput READ wallpaperOutput CONSTANT)
    // dev: NOONIX_SPLASH=0 starts without the launch splash
    Q_PROPERTY(bool splash READ splash CONSTANT)
    Q_PROPERTY(double splashSlow READ splashSlow CONSTANT)
    // NOONIX_SPLASH_FAST=1: no intro, the splash starts on the pink with the name in place
    Q_PROPERTY(bool splashFast READ splashFast CONSTANT)
    // ui language: "en" | "sr" (serbian, latin). systemLanguage = what the pc's locale suggests
    Q_PROPERTY(QString language READ language NOTIFY languageChanged)
    Q_PROPERTY(QString systemLanguage READ systemLanguage CONSTANT)
    // a phone (android, smallest width under 600dp): the ui is drawn larger. NOONIX_PHONE=1|0 forces it
    Q_PROPERTY(bool phone READ phone CONSTANT)
    // a phone held upright gets its own layouts (cmake NOONIX_UPRIGHT). NOONIX_UPRIGHT=1|0 forces it
    Q_PROPERTY(bool upright READ upright CONSTANT)
    // android tv (leanback): the tv's own modes can be switched
    Q_PROPERTY(bool tv READ tv CONSTANT)
    // android: the phone has a real haptic engine (settings › system › haptics shows then)
    Q_PROPERTY(bool canHaptic READ canHaptic CONSTANT)
    // android phones and tablets: the system's cast screen (mirroring to a chromecast or a tv), the
    // player's cast button opens it
    Q_PROPERTY(bool canCast READ canCast CONSTANT)
    // android phones and tablets: the launcher's icon can change (settings › appearance)
    Q_PROPERTY(bool canIcon READ canIcon CONSTANT)
    // how much larger than the 1920x1080 grid (phones, android tablets; dev: NOONIX_SCALE)
    Q_PROPERTY(double boost READ boost CONSTANT)
    // dev: NOONIX_GRIDW=1000, the narrowest grid before the ui shrinks (0 = the layouts' own)
    Q_PROPERTY(double gridW READ gridW CONSTANT)
    // the device's memory in mb, and whether low memory mode's "automatic" turns it on here: an
    // android phone with under ~2.5 gb, or one android itself calls low on ram. NOONIX_LOWRAM=1|0 forces it
    Q_PROPERTY(int totalRamMb READ totalRamMb CONSTANT)
    Q_PROPERTY(bool lowRam READ lowRam CONSTANT)
public:
    using QObject::QObject;
    void setEngine(QQmlEngine *e) { m_engine = e; }
    QString language() const { return m_language; }
    QString systemLanguage() const;
    bool phone() const;
    bool upright() const;
    // android: the player turns to landscape, the pages follow the phone again after it
    Q_INVOKABLE void turnLandscape(bool on);
    bool tv() const;
    int totalRamMb() const;
    bool lowRam() const;
    double gridW() const { return qEnvironmentVariable("NOONIX_GRIDW").toDouble(); }
    double boost() const
    {
        const double env = qEnvironmentVariable("NOONIX_SCALE").toDouble();
        if (env > 0)
            return env;
#ifdef Q_OS_ANDROID
        // a tablet is held closer than a tv: larger, fewer titles across (dp already evens out density)
        if (!phone() && !tv())
            return 1.15;
#endif
        return phone() ? 1.4 : 1.0;
    }
    // swaps the translation and re-reads every qsTr() on screen
    Q_INVOKABLE void setLanguage(const QString &code);
    bool debug() const { return qEnvironmentVariableIsSet("NOONIX_DEBUG"); }
    QString devPlay() const { return qEnvironmentVariable("NOONIX_PLAY"); }
    QString wallpaperOutput() const { return qEnvironmentVariable("NOONIX_WALLPAPER_OUTPUT"); }
    bool splash() const { return qEnvironmentVariable("NOONIX_SPLASH") != QLatin1String("0"); }
    bool splashFast() const { return qEnvironmentVariable("NOONIX_SPLASH_FAST") == QLatin1String("1"); }
    double splashSlow() const { return qEnvironmentVariableIsSet("NOONIX_SPLASH_SLOW") ? qEnvironmentVariable("NOONIX_SPLASH_SLOW").toDouble() : 1.0; }
    Q_INVOKABLE void copy(const QString &text);
    Q_INVOKABLE QString paste() const;
    // android: asks once for the videos on shared storage (the library's folders); elsewhere nothing
    Q_INVOKABLE void askMedia();
    // android: a light touch under the finger, the system's own (it follows the phone's touch feedback
    // setting): soft | select | pop | done. elsewhere nothing
    Q_INVOKABLE void haptic(const QString &kind);
    // settings › system › haptics (the app flag haptics_off)
    Q_INVOKABLE void setHaptics(bool on) { m_haptics = on; }
    bool canHaptic() const;
    bool canCast() const;
    Q_INVOKABLE void castSettings();
    bool canIcon() const;
    Q_INVOKABLE void setIcon(const QString &id);     // tools/icons.py's names, "" = the app's own
    // android: the trailer in the app (the system's web view, full screen); false = open it elsewhere
    Q_INVOKABLE bool playTrailer(const QString &url);
    // the desktop's wallpaper picture as a url, "" when there's none (windows only for now)
    Q_INVOKABLE QString wallpaper() const;
    // dev (NOONIX_FPS): "mark <name> at <ms since the process started>" on stderr
    Q_INVOKABLE void mark(const QString &name) { devMark(name); }
    static void devMark(const QString &name);
    // the monotonic clock in ms (CLOCK_MONOTONIC on linux), what driver scripts line shots up with
    static qint64 monoMs();
signals:
    void languageChanged();
private:
    bool m_haptics = true;
    QQmlEngine *m_engine = nullptr;
    QTranslator m_translator;
    QString m_language = QStringLiteral("en");
};
