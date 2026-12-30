import QtQuick

// "finding the best source": a glass dialog in the middle of the screen with apple's spinner,
// up from the search until the first video frame; back cancels
FocusScope {
    id: f
    readonly property real u: Theme.u
    property var target: null            // {kind, tmdb, season?, episode?}
    property var details: null
    property string episodeTitle: ""
    property string status: ""
    // the torrent it waits for (playback.waiting), null for anything else
    property var waiting: null
    // its button comes once it took a moment: an ok pressed twice mustn't skip it
    readonly property bool canSkip: waiting !== null && skipReady
    property bool skipReady: false
    Timer { id: skipLater; interval: 3000; onTriggered: f.skipReady = true }
    signal skip()
    readonly property string said: {
        var w = waiting
        if (!w) return status
        return w.phase === "looking" ? qsTr("Looking for people sharing this…")
             : w.phase === "stalled" ? qsTr("No data right now, waiting a little…")
             : w.speed >= 1000 ? qsTr("Downloading, %1").arg(Theme.rate(w.speed)) : qsTr("Connecting…")
    }
    property string detail: ""
    property bool active: false
    signal cancel()
    // it isn't starting (three timeouts, or half a minute gone): the card moves up for what might help
    property bool slow: false
    property int strikes: 0
    // the level under what's loading ("" none): one press plays in it
    property string lower: ""
    property var stream: null
    signal playLower(string level)
    onActiveChanged: { spot = 2; skipLater.stop(); skipReady = false; slow = false; strikes = 0; lower = ""; stream = null }
    Timer { interval: 35000; running: f.active && !f.slow && f.target !== null && !f.isTrailer && f.waiting === null; onTriggered: f.advise() }
    property bool isTrailer: false
    function timedOut() { if (++strikes > 2) advise() }
    function advise() {
        if (!active || slow || isTrailer) return
        slow = true
        askLower()
    }
    function askLower() {
        if (!stream) return
        var s = stream
        Api.call("quality.lower", { resolution: s.resolution || 0, remux: s.source === "Remux" }, function (ok, d) {
            if (f.stream === s) f.lower = ok && d && d.level ? d.level : ""
        })
    }
    // taken: the same title again from the top, the clock with it
    function takeLower() {
        var l = lower
        if (!slow || !l) return
        slow = false; strikes = 0; lower = ""; stream = null
        playLower(l)
    }
    // held from the press on (keys, back), drawn only once the search takes a moment:
    // nothing found right away goes straight to the sources sheet without a flash
    visible: opacity > 0 || active
    opacity: 0
    Timer { id: grace; interval: 350; onTriggered: f.opacity = 1 }
    // cut, never fade, once the video is up (hdr under a fading window dips)
    Behavior on opacity { enabled: !win.videoUp; NumberAnimation { duration: 220; easing.type: Easing.OutQuad } }

    function open(t, from, quick) {
        isTrailer = false
        target = t
        episodeTitle = from && from.episodeTitle ? from.episodeTitle : ""
        details = null
        status = qsTr("Finding the best source…")
        detail = ""
        active = true
        if (quick) grace.restart(); else opacity = 1
        forceActiveFocus()
        var want = t.tmdb
        Api.call("tmdb.details", { kind: t.kind === "movie" ? "movie" : "show", id: t.tmdb }, function (ok, d) {
            if (ok && f.target && f.target.tmdb === want) f.details = d
        })
    }
    // a trailer: the title's art while yt-dlp looks it up
    function trailer(t) {
        open(t, null, false)
        isTrailer = true
        status = qsTr("Starting the trailer")
    }
    // what was picked, while it opens
    // again: the one before it didn't play
    function starting(s, again) {
        grace.stop(); opacity = 1
        skipReady = false
        skipLater.restart()
        stream = s
        if (slow) askLower()
        status = again ? qsTr("Trying another source…") : qsTr("Starting")
        var bits = []
        if (s.resolution >= 2160) bits.push("4K")
        else if (s.resolution > 0) bits.push(s.resolution + "p")
        var hdr = s.hdr || []
        if (hdr.indexOf("DV") >= 0) bits.push("Dolby Vision")
        else if (hdr.length) bits.push(hdr[0])
        if (s.source) bits.push(s.source)
        if (s.group) bits.push(s.group)
        detail = bits.join("  ·  ")
    }
    function close() { grace.stop(); active = false; opacity = 0 }

    Keys.onEscapePressed: cancel()
    Keys.onBackPressed: cancel()
    // back, then the way on from a torrent, then the advice's: 0, 1, 2
    property int spot: 2
    readonly property bool onBack: spot === 0
    readonly property bool canLower: slow && lower !== ""
    readonly property bool onSkip: canSkip && (spot === 1 || spot === 2 && !canLower)
    function step(d) {
        if (d < 0) spot = onSkip || !canSkip ? 0 : spot === 0 ? 0 : 1
        else spot = spot === 0 && canSkip ? 1 : 2
    }
    function ok() { if (onBack) cancel(); else if (onSkip) skip(); else takeLower() }
    Keys.onUpPressed: step(-1)
    Keys.onLeftPressed: step(-1)
    Keys.onDownPressed: step(1)
    Keys.onRightPressed: step(1)
    Keys.onReturnPressed: ok()
    Keys.onEnterPressed: ok()
    Keys.onPressed: function (e) { e.accepted = true }   // nothing else while it searches

    // the page behind, frosted
    Glass { anchors.fill: parent; kind: "panel"; radius: 0; refraction: 0; dim: Theme.veil }
    Shield { onOutside: f.cancel() }

    Glass {
        id: card
        anchors { centerIn: parent; verticalCenterOffset: f.slow ? -(advice.height + advice.gap) / 2 : 0 }
        Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
        width: Theme.fit(760)
        height: col.height + 2 * f.pad(56, 28)
        Resize on height {}
        radius: 56 * f.u
        kind: "panel"
        scale: f.opacity > 0.5 ? 1 : 0.94
        Behavior on scale { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
    }
    Column {
        id: col
        anchors { horizontalCenter: card.horizontalCenter; top: card.top; topMargin: f.pad(56, 28) }
        width: card.width - 2 * 64 * f.u
        spacing: f.pad(18, 11)
        scale: card.scale

        Logo {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 440 * f.u
            height: f.pad(120, 84)
            titleSize: 52 * f.u
            source: f.details && f.details.logo ? f.details.logo : ""
            loading: !f.details
            title: f.details ? f.details.title || "" : ""
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            visible: text !== ""
            elide: Text.ElideRight
            text: !f.target || f.target.kind === "movie" || !f.target.season ? ""
                : "S" + f.target.season + " · E" + f.target.episode + (f.episodeTitle ? "  " + f.episodeTitle : "")
            color: Theme.fg2
            font { family: Theme.display; pixelSize: Theme.fs(26 * f.u); weight: Font.DemiBold }
        }
        Item { width: 1; height: 14 * f.u }
        Spinner {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 60 * f.u; height: width
            running: f.visible
        }
        Item { width: 1; height: 6 * f.u }
        Text {
            id: statusLine
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            // the speed changing in it isn't a new line
            Appear { target: statusLine; key: f.waiting ? f.waiting.phase : f.status }
            text: f.said
            color: Theme.fg
            font { family: Theme.display; pixelSize: Theme.fs(29 * f.u); weight: Font.DemiBold }
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            id: detailLine
            visible: text !== ""
            Appear { target: detailLine; key: detailLine.text }
            text: f.detail
            color: Theme.fg2
            font { family: Theme.text; pixelSize: Theme.fs(23 * f.u); weight: Font.Medium }
        }
        Item { visible: f.canSkip; width: 1; height: 8 * f.u }
        GlassButton {
            visible: f.canSkip
            anchors.horizontalCenter: parent.horizontalCenter
            u: f.u
            text: qsTr("Try another source")
            focused: f.activeFocus && f.onSkip
            pointerFocus: false
            onClicked: f.skip()
        }
    }

    // a phone on its side has no room for both as they are: less air in them
    property real tight: slow && Theme.short && !Theme.upright ? 1 : 0
    Behavior on tight { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
    function pad(wide, narrow) { return (wide + (narrow - wide) * tight) * f.u }
    // under it, once it's slow
    Glass {
        id: advice
        anchors { horizontalCenter: card.horizontalCenter; top: card.bottom; topMargin: gap }
        readonly property real gap: f.pad(24, 14)
        width: card.width
        height: tips.height + 2 * f.pad(40, 24)
        radius: 56 * f.u
        kind: "panel"
        visible: opacity > 0
        opacity: f.slow ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        transform: Translate { y: (1 - advice.opacity) * 30 * f.u }
        // beside the button isn't outside
        MouseArea { anchors.fill: parent }
        Column {
            id: tips
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: f.pad(40, 24) }
            width: parent.width - 2 * 48 * f.u
            spacing: 12 * f.u
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: qsTr("Your connection might be the issue")
                color: Theme.fg
                font { family: Theme.display; pixelSize: Theme.fs(27 * f.u); weight: Font.DemiBold }
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: f.lower ? qsTr("Try another network, or a lower quality for now.") : qsTr("Try another network if you have one.")
                color: Theme.fg2
                font { family: Theme.text; pixelSize: Theme.fs(23 * f.u) }
            }
            Item { visible: f.lower !== ""; width: 1; height: 8 * f.u }
            GlassButton {
                visible: f.lower !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                u: f.u
                text: qsTr("Play in %1").arg(Theme.qualityName(f.lower))
                primary: Theme.touch
                focused: f.activeFocus && !f.onBack && !f.onSkip
                pointerFocus: false
                onClicked: f.takeLower()
            }
        }
    }
    // played by accident, or it takes too long: the way back where every page has it
    RoundButton {
        x: Theme.upright ? 12 * Theme.pt : Theme.margin
        y: Theme.upright ? Theme.headH - 48 * Theme.pt : 56 * f.u
        size: Theme.upright ? 44 * Theme.pt / f.u : 76
        lit: f.onBack && !Theme.pointing
        onClicked: f.cancel()
    }
}
