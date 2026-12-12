// android: what plays, for the system (NoonixActivity.mediaState: the media notification, the lock
// screen, picture in picture's buttons) and its buttons back. they reach mpv straight from java's
// thread: qt's loop may be stopped while the app is away, mpv is not
#include "player.h"

#include <QCoreApplication>
#include <QJniEnvironment>
#include <QJniObject>
#include <QPointer>

#include <mpv/client.h>

#include <cmath>
#include <cstring>
#include <memory>
#include <string>

namespace {

QPointer<Player> g_player;
mpv_handle *g_mpv = nullptr;
// away without picture in picture: no picture to draw, the sound goes on. the track it had
std::string g_vid;

QJniObject activity()
{
    return QJniObject(QNativeInterface::QAndroidApplication::context());
}

void mediaAction(JNIEnv *env, jclass, jstring jaction, jlong ms)
{
    if (!g_mpv)
        return;
    const char *a = env->GetStringUTFChars(jaction, nullptr);
    const std::string action(a);
    env->ReleaseStringUTFChars(jaction, a);
    if (action == "play")
        mpv_set_property_string(g_mpv, "pause", "no");
    else if (action == "pause")
        mpv_set_property_string(g_mpv, "pause", "yes");
    else if (action == "toggle")
        mpv_command_string(g_mpv, "cycle pause");
    else if (action == "fwd")
        mpv_command_string(g_mpv, "seek 10");
    else if (action == "rew")
        mpv_command_string(g_mpv, "seek -10");
    else if (action == "seek")
        mpv_command_string(g_mpv, ("seek " + std::to_string(ms / 1000.0) + " absolute").c_str());
}

// the activity is out of sight (away without a small window, or the screen off): mpv stops decoding the picture
void appAway(JNIEnv *, jclass, jboolean away)
{
    if (!g_mpv)
        return;
    if (away) {
        char *v = mpv_get_property_string(g_mpv, "vid");
        if (v && strcmp(v, "no") != 0) {
            g_vid = v;
            mpv_set_property_string(g_mpv, "vid", "no");
        }
        mpv_free(v);
    } else if (!g_vid.empty()) {
        mpv_set_property_string(g_mpv, "vid", g_vid.c_str());
        g_vid.clear();
    }
}

void pipMode(JNIEnv *, jclass, jboolean on)
{
    const bool pip = on;
    if (g_player)
        QMetaObject::invokeMethod(g_player, [pip] { if (g_player) g_player->setPip(pip); }, Qt::QueuedConnection);
}

} // namespace

void androidMediaSetup(Player *p)
{
    g_player = p;
    g_mpv = p->handle();
    static const JNINativeMethod methods[] = {
        {"mediaAction", "(Ljava/lang/String;J)V", reinterpret_cast<void *>(mediaAction)},
        {"appAway", "(Z)V", reinterpret_cast<void *>(appAway)},
        {"pipMode", "(Z)V", reinterpret_cast<void *>(pipMode)}};
    QJniEnvironment().registerNativeMethods("io/github/dzeliks/noonixtv/NoonixActivity", methods, std::size(methods));

    // told on a change only: the system runs the clock from the position and when it was said
    auto lastPos = std::make_shared<double>(-10);
    auto tell = [p, lastPos] {
        const bool on = p->state() == QLatin1String("playing") || p->state() == QLatin1String("loading")
                        || p->state() == QLatin1String("opening");
        const QVariantMap item = p->item();
        const QString title = item.value(QStringLiteral("title")).toString();
        // "S1 · E2  Pilot": the episode's name, the show under it
        const QString sub = item.value(QStringLiteral("subtitle")).toString();
        const qsizetype gap = sub.indexOf(QStringLiteral("  "));
        const QString line1 = gap > 0 ? sub.mid(gap + 2) : title;
        const QString line2 = gap > 0 ? title + QStringLiteral(" · ") + sub.left(gap) : sub;
        QString art = item.value(QStringLiteral("still")).toString();
        if (art.isEmpty())
            art = item.value(QStringLiteral("backdrop")).toString();
        *lastPos = p->position();
        // the picture's shape, for picture in picture's window
        const QVariantMap vp = p->videoParams();
        activity().callMethod<void>("mediaState", "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;ZZJJII)V",
                                    QJniObject::fromString(line1).object<jstring>(), QJniObject::fromString(line2).object<jstring>(),
                                    QJniObject::fromString(art).object<jstring>(), jboolean(on), jboolean(on && !p->paused()),
                                    jlong(p->position() * 1000), jlong(p->duration() * 1000),
                                    jint(vp.value(QStringLiteral("dw")).toInt()), jint(vp.value(QStringLiteral("dh")).toInt()));
    };
    QObject::connect(p, &Player::stateChanged, p, tell);
    QObject::connect(p, &Player::pausedChanged, p, tell);
    QObject::connect(p, &Player::itemChanged, p, tell);
    QObject::connect(p, &Player::durationChanged, p, tell);
    QObject::connect(p, &Player::videoParamsChanged, p, tell);
    // a jump (a seek, the next episode), not the clock running
    QObject::connect(p, &Player::positionChanged, p, [p, lastPos, tell] {
        if (std::abs(p->position() - *lastPos) > 3)
            tell();
        else if (!p->paused())
            *lastPos = p->position();
    });
}
