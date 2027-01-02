#pragma once
// keyboard, mouse and game controllers. pads go through sdl, but only when no remote daemon is on
// the bus (that one feeds us the pads, as PAD:<button> keys) and only while noonix tv is the active
// window. pad buttons and keyboard keys become the remote's actions through bindings settings can change
#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QVariantMap>
#include <QWindow>
#include <QtNumeric>

class QKeyEvent;

class Remote;

class Input : public QObject
{
    Q_OBJECT
    // the pad used last: playstation | xbox | nintendo | generic (its glyphs)
    Q_PROPERTY(QString padKind READ padKind NOTIFY padKindChanged)
    // {pad: {action: [button]}, keys: {action: [key]}}: what is in use now
    Q_PROPERTY(QVariantMap bindings READ bindings NOTIFY bindingsChanged)
    // the mouse moved the focus last (no key since): lists don't scroll for it, the wheel and keys do
    Q_PROPERTY(bool pointing READ pointing NOTIFY pointingChanged)
    Q_PROPERTY(bool okHeld READ okHeld NOTIFY okHeldChanged)
    // a mouse is in use (it moved, and no remote or pad key came since; a keyboard beside it keeps
    // it): the pointer's own controls show (back, fullscreen, volume), the remote's layout otherwise
    Q_PROPERTY(bool mouseMode READ mouseMode NOTIFY mouseModeChanged)
    // the system says there's no network at all (no way to tell = online)
    Q_PROPERTY(bool online READ online NOTIFY onlineChanged)
    // android: how much of the window's bottom the phone's docked keyboard covers, device pixels (0: none)
    Q_PROPERTY(int keyboardHeight READ keyboardHeight NOTIFY keyboardHeightChanged)
public:
    explicit Input(Remote *remote, QObject *parent = nullptr);
    ~Input() override;
    void setWindow(QWindow *w);
    // the mouse really moved just now (qt quick also sends hover when things move under a resting cursor)
    Q_INVOKABLE bool pointerLive() const { return m_moved.isValid() && m_moved.elapsed() < 200; }
    // how long no finger has been on the screen, ms (0: one is)
    Q_INVOKABLE double rested() const { return m_touching ? 0 : m_touched.isValid() ? double(m_touched.elapsed()) : qInf(); }
    // from pointingChanged: this first key after the mouse only brought the selection back
    Q_INVOKABLE void holdKey() { m_holdKey = true; }
    // how long no key was pressed, ms
    Q_INVOKABLE double keyRested() const { return m_keyed.isValid() ? double(m_keyed.elapsed()) : qInf(); }
    // on: the next key only says woke()
    Q_INVOKABLE void sleep(bool on) { m_asleep = on; }
    // a remote's or pad's key that only brought the glass keyboard up: the arrow or ok on its way is dropped
    Q_INVOKABLE void swallowKey() { m_swallow.start(); }
    // the key being handled came from a real keyboard (not a remote's or pad's ok): its enter submits
    Q_INVOKABLE bool realKey() const { return m_realKey; }

    bool pointing() const { return m_pointing; }
    bool okHeld() const { return m_okHeld; }
    bool mouseMode() const { return m_mouseMode; }
    bool online() const { return m_online; }
    int keyboardHeight() const { return m_keyboardHeight; }
    void setKeyboardHeight(int px)
    {
        if (px == m_keyboardHeight)
            return;
        m_keyboardHeight = px;
        emit keyboardHeightChanged();
    }
    void setMouseMode(bool on) { if (m_mouseMode != on) { m_mouseMode = on; emit mouseModeChanged(); } }
    // the wheel moves a page: from now on the mouse is in charge, even if it hasn't moved yet
    Q_INVOKABLE void setPointing(bool on);
    QString padKind() const { return m_padKind; }
    QVariantMap bindings() const;
    // what the user changed ({pad: {...}, keys: {...}}, missing actions keep their defaults)
    Q_INVOKABLE void setBindings(const QVariantMap &custom);
    Q_INVOKABLE QVariantMap defaults() const;
    // "pad" | "key": the next button / key is reported by captured() instead of acting; "" stops
    Q_INVOKABLE void capture(const QString &what);
    // a picture from the phone's gallery into dir (android; picturePicked answers, "" = none)
    Q_INVOKABLE bool canPickPicture() const;
    // android: the app to the background (the system's back at the top)
    Q_INVOKABLE void toBackground();
    Q_INVOKABLE void pickPicture(const QString &dir);
    // a file through the system's picker, copied into the cache (android; filePicked answers with the
    // tag: "" = none, "!big" = over maxBytes, "!fail" = unreadable)
    Q_INVOKABLE bool canPickFile() const;
    Q_INVOKABLE void pickFile(const QString &tag, qint64 maxBytes);
    // a library folder the same way (filePicked with the tag "folder"). downloads: that one, the picker refuses it
    Q_INVOKABLE bool canPickFolder() const;
    Q_INVOKABLE void pickFolder(bool downloads);
    // a pad button that the remote daemon forwarded (PAD:<button>): pressed through the bindings
    void padKey(const QString &button);
#ifdef Q_OS_ANDROID
    // a pad button from the activity (android/src/.../NoonixActivity.java)
    void androidPad(const QString &name, bool down, const QString &kind);
#endif

signals:
    // back held for a moment: leave the app
    void holdBack();
    // the first key after sleep(true)
    void woke();
    void padKindChanged();
    void bindingsChanged();
    void pointingChanged();
    void okHeldChanged();
    void mouseModeChanged();
    void onlineChanged();
    void keyboardHeightChanged();
    void captured(const QString &what, const QString &name);
    void picturePicked(const QString &path);
    void filePicked(const QString &tag, const QString &path);
    // the in-app trailer played to its end (android)
    void trailerEnded();

protected:
    bool eventFilter(QObject *obj, QEvent *ev) override;
    bool swallowed(const QKeyEvent *k);

private:
    void startPads();
    void stopPads();
    void poll();
    void press(const QString &button, int source);
    void release(int source);
    void padButton(const QString &name, int source, bool down);
    QString padAction(const QString &name) const;
    QString keyAction(const QKeyEvent *k) const;
    void setPadKind(const QString &kind);

    Remote *m_remote;
    bool m_realKey = false;
    QPointer<QWindow> m_window;
    QElapsedTimer m_escDown;
    QElapsedTimer m_moved;
    QElapsedTimer m_swallow;
    QElapsedTimer m_touched;
    bool m_touching = false;
    QPointF m_lastPos{-1, -1};
    bool m_escFired = false;
    bool m_pointing = false;
    bool m_mouseMode = false;
    bool m_online = true;
    int m_keyboardHeight = 0;
    int m_keyboardPosted = 0;         // keys a keyboard's binding posted (they keep the mouse's mode)
    bool m_holdKey = false;
    QElapsedTimer m_keyed;
    bool m_asleep = false;

    bool m_padsOn = false;
    QTimer m_poll;
    // held direction (source id -> button) repeating like the remote does
    QHash<int, QString> m_held;
    QTimer m_repeat;
    QTimer m_hold;
    int m_holdSource = -1;
    bool m_okHeld = false;
    int m_okSource = -1;
    void setOkHeld(bool on) { if (m_okHeld != on) { m_okHeld = on; emit okHeldChanged(); } }
    QTimer m_okLost;
    QHash<int, int> m_stick;          // pad * 2 + axis -> -1 / 0 / 1
    QHash<int, bool> m_trigger;       // pad * 2 + side -> pressed

    QString m_padKind = QStringLiteral("generic");   // until a pad shows up
    QVariantMap m_custom;
    QString m_capture;
    QString m_keyBack;                // the key bound to back that is down (its hold leaves the app)
};
