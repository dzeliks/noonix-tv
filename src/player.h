#pragma once
// owns mpv; reports open -> loaded -> tick -> stop to the rust core (playback.*)
#include <QElapsedTimer>
#include <QHash>
#include <QJsonObject>
#include <QObject>
#include <QSet>
#include <QPointer>
#include <QProcess>
#include <QQuickWindow>
#include <QTimer>
#include <QVariantMap>
#include <functional>
#include <utility>

struct mpv_handle;
class Core;
class VideoSurface;

class Player : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    Q_PROPERTY(QString errorText READ errorText NOTIFY stateChanged)
    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(double duration READ duration NOTIFY durationChanged)
    Q_PROPERTY(bool paused READ paused NOTIFY pausedChanged)
    Q_PROPERTY(bool buffering READ buffering NOTIFY bufferingChanged)
    Q_PROPERTY(double cacheAhead READ cacheAhead NOTIFY positionChanged)
    Q_PROPERTY(QVariantMap item READ item NOTIFY itemChanged)
    Q_PROPERTY(QVariantMap source READ source NOTIFY itemChanged)
    Q_PROPERTY(QVariantList segments READ segments NOTIFY segmentsChanged)
    Q_PROPERTY(QVariantMap next READ next NOTIFY nextChanged)
    Q_PROPERTY(QVariantList chapters READ chapters NOTIFY tracksChanged)
    Q_PROPERTY(QVariantList audioTracks READ audioTracks NOTIFY tracksChanged)
    Q_PROPERTY(QVariantList subtitleTracks READ subtitleTracks NOTIFY tracksChanged)
    Q_PROPERTY(QVariantMap videoParams READ videoParams NOTIFY videoParamsChanged)
    // the tv follows the video's frame rate (setting, switchable while playing)
    Q_PROPERTY(bool refreshMatch READ refreshMatch NOTIFY refreshMatchChanged)
    // mpv's own volume (0..100) and mute, for the pointer's slider (a remote keeps the pc's)
    Q_PROPERTY(double volume READ volume NOTIFY volumeChanged)
    Q_PROPERTY(bool lowMemory READ lowMemory WRITE setLowMemory NOTIFY lowMemoryChanged)
    Q_PROPERTY(bool muted READ muted NOTIFY volumeChanged)
    // subtitle timing in seconds (+ = later); follows what was set for this release + subtitle
    Q_PROPERTY(double subDelay READ subDelay NOTIFY subDelayChanged)
    // the current subtitle as text, and whether it sits lifted over the controls: android hdr comes
    // straight from the decoder (no mpv drawing on it), qt draws the subtitles then (SubText.qml)
    Q_PROPERTY(QString subText READ subText NOTIFY subTextChanged)
    Q_PROPERTY(bool subLifted READ subLifted NOTIFY subTextChanged)
    Q_PROPERTY(double subLiftPos READ subLiftPos NOTIFY subTextChanged)
    // subtitle size in percent (80 / 100 / 125 / 150): the title's own, else the default from settings
    Q_PROPERTY(int subSize READ subSize NOTIFY subSizeChanged)
    // when the line on screen came up (seconds, timing included; -1 none): only while watchSubLine is on
    Q_PROPERTY(double subStart READ subStart NOTIFY subTextChanged)
    // android: the picture is in its small window (picture in picture), the controls stay away
    Q_PROPERTY(bool pip READ pip NOTIFY pipChanged)

public:
    // nativeVideo (windows hdr): mpv draws in its own d3d11 window instead of the qt scene
    explicit Player(bool nativeVideo = false, QObject *parent = nullptr);
    ~Player() override;

    mpv_handle *handle() const { return m_mpv; }
    bool pip() const { return m_pip; }
    void setPip(bool on)
    {
        if (std::exchange(m_pip, on) != on)
            emit pipChanged();
    }
    QString subText() const { return m_subText; }
    bool subLifted() const { return m_subLifted; }
    double subLiftPos() const { return m_subLiftPos; }
    int subSize() const { return m_subSize; }
    double subStart() const { return m_subStart; }
    void setVideo(VideoSurface *v) { m_video = v; }
    void setWindow(QQuickWindow *w) { m_window = w; }
    // what the screen can show, for the source ranking
    void reportDisplay();
    void setCore(Core *core);
    void setRenderReady();
    void shutdown();

    QString state() const { return m_state; }
    QString errorText() const { return m_error; }
    double position() const { return m_pos; }
    double duration() const { return m_dur; }
    bool paused() const { return m_paused; }
    bool buffering() const { return m_buffering; }
    double cacheAhead() const { return m_cache; }
    QVariantMap item() const { return m_item; }
    QVariantMap source() const { return m_source; }
    QVariantList segments() const { return m_segments; }
    QVariantMap next() const { return m_next; }
    QVariantList chapters() const { return m_chapters; }
    QVariantList audioTracks() const { return m_audio; }
    QVariantList subtitleTracks() const { return m_subs; }
    QVariantMap videoParams() const { return m_vp; }
    bool refreshMatch() const { return m_refresh; }
    double subDelay() const { return m_subDelay; }
    double volume() const { return m_volume; }
    bool muted() const { return m_muted; }
    Q_INVOKABLE void setSubDelay(double secs);
    // the timing bar: the subtitle line on screen, live (off again when it closes)
    Q_INVOKABLE void watchSubLine(bool on);
    // where the picture is right now (position is only sent a few times a second)
    Q_INVOKABLE double exactPosition() const;
    // timing by ear: the first line at least `ahead` s from now as it shows now, {text, start} (start in
    // the file's own time), empty when there's none. steps mpv's timing to it and puts it back
    Q_INVOKABLE QVariantMap peekSubLine(double ahead);
    // the subtitles on screen off and on again (by ear shows the line to listen for in its own box)
    Q_INVOKABLE void setSubVisible(bool on);
    Q_INVOKABLE void setRefreshMatch(bool on);
    Q_INVOKABLE void setVolume(double v);
    bool lowMemory() const { return m_lowMemory; }
    void setLowMemory(bool on);
    // freed memory back to the system (glibc, bionic, windows heaps); after a video and on a page change
    static void giveBackMemory();
    Q_INVOKABLE void trimMemory() { giveBackMemory(); }
    Q_INVOKABLE void setMuted(bool on);
    // 0 = the whole picture (fit), 1 = the screen filled (cropped); in between while a pinch or the switch runs
    Q_INVOKABLE void setFill(double t);

    // {kind, tmdb, season?, episode?, stream, start?}
    Q_INVOKABLE void play(const QVariantMap &request);
    // a local file or url without bookkeeping (tests, trailers)
    Q_INVOKABLE void playUrl(const QString &url);
    // a youtube trailer in this player: yt-dlp (the system's own, never shipped) finds the streams.
    // false = no yt-dlp here (the browser then)
    Q_INVOKABLE bool canTrailer();
    Q_INVOKABLE void playTrailer(const QString &url, const QString &title, int maxHeight);
    // the commands that install yt-dlp here (this system's package manager); empty = its own page says how
    Q_INVOKABLE QStringList ytdlpHow() const;
    Q_INVOKABLE void playNext();
    Q_INVOKABLE void togglePause();
    Q_INVOKABLE void setPaused(bool p);
    Q_INVOKABLE void seek(double secs);
    Q_INVOKABLE void seekTo(double secs);
    // quick keyframe seek for scrub previews
    Q_INVOKABLE void seekPreview(double secs);
    Q_INVOKABLE void setAudioTrack(int id);
    Q_INVOKABLE void setSubtitleTrack(int id); // 0 = off
    Q_INVOKABLE void addSubtitle(const QString &url, const QString &title, const QString &lang, bool select = true);
    // subtitles move above the controls while they're up
    // pos: where the lifted line's foot goes, in % of the height (just above the controls)
    Q_INVOKABLE void setSubtitleLift(bool on, double pos = 77);
    // the player's size line: on at once, kept for this title (a show: all its episodes)
    Q_INVOKABLE void setSubSize(int percent);
    Q_INVOKABLE void stop();
    // the speed check: decodes the clip the way playback does (hardware decoding, copied back) on
    // a second, silent mpv and counts frames. benchDecoded(fps, done) along the way, fps 0 = failed
    Q_INVOKABLE void benchDecode(const QString &path);

signals:
    void benchDecoded(double fps, bool done);
    void lowMemoryChanged();
    void stateChanged();
    void positionChanged();
    void durationChanged();
    void pausedChanged();
    void bufferingChanged();
    void itemChanged();
    void segmentsChanged();
    void nextChanged();
    void tracksChanged();
    void videoParamsChanged();
    void refreshMatchChanged();
    void volumeChanged();
    void subDelayChanged();
    void subTextChanged();
    void subSizeChanged();
    void pipChanged();
    void notice(const QString &text);
    void ended(bool completed);
    // yt-dlp found nothing playable (the browser then)
    void trailerFailed(const QString &url);

private:
    void drain();
    void onFileLoaded();
    void startWhenReady(qint64 session, int waited);
    void onEnd(const QString &reason, const QString &error);
    void tick(const QString &reason, double stall = -1);
    void setState(const QString &s, const QString &error = {});
    void refreshTracks();
    void subChanged();
    void call(const QString &method, const QJsonObject &args, std::function<void(bool, const QJsonObject &)> done = {});
    void onCoreResult(quint64 id, bool ok, const QString &json);
    void onCorePush(const QString &name, const QString &json);
    void setOpt(const char *name, const QString &value);
    void loadFile(const QString &url, double start);
    QVariant getNode(const char *name);

    mpv_handle *m_mpv = nullptr;
    VideoSurface *m_video = nullptr;
    QPointer<QQuickWindow> m_window;
    Core *m_core = nullptr;
    QHash<quint64, std::function<void(bool, const QJsonObject &)>> m_pending;

    QString m_state = QStringLiteral("idle");
    QString m_error;
    qint64 m_session = 0;     // rust session id, 0 = no bookkeeping
    bool m_ending = false;
    bool m_native = false;
    QString m_subText;
    bool m_watchLine = false;   // sub-text observed for the timing bar
    double m_subStart = -1;
    double m_subLiftPos = 77;
    int m_subSize = 100;
    bool m_subLifted = false;   // the video has its own surface (windows hdr, android)
    bool m_renderReady = false;
    std::function<void()> m_pendingLoad;
    double m_pos = 0, m_dur = 0, m_cache = 0;
    bool m_paused = false, m_buffering = false, m_pip = false;
    QElapsedTimer m_posEmit;
    QElapsedTimer m_stall;    // waiting for data while playing (the core counts them: "not smooth")
    QElapsedTimer m_restart;  // since the picture last (re)started: a wait right after a seek is the seek's
    QTimer m_tickTimer;
#ifdef Q_OS_ANDROID
    QTimer m_firstFrame;
#endif
    QVariantMap m_item, m_source, m_next, m_vp;
    QPointer<QProcess> m_ytdl;
    QString m_ytdlPath;
    void dropYtdl();
    // what opened this playback: after the end, seeking or play opens it again there
    QVariantMap m_request;
    bool reopenAt(double pos);
    QVariantList m_segments, m_chapters, m_audio, m_subs;
    bool m_markFrame = false;
    bool m_firstReady = false;
    bool m_refresh = false;
    QSet<QString> m_addedSubs;
    QString m_subSig;             // the subtitle on screen as last told to the core
    double m_subDelay = 0;
    double m_volume = 95;
    bool m_muted = false;
    bool m_lowMemory = false;
};
