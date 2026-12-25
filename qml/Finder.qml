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
    property string detail: ""
    property bool active: false
    signal cancel()
    // held from the press on (keys, back), drawn only once the search takes a moment:
    // nothing found right away goes straight to the sources sheet without a flash
    visible: opacity > 0 || active
    opacity: 0
    Timer { id: grace; interval: 350; onTriggered: f.opacity = 1 }
    // cut, never fade, once the video is up (hdr under a fading window dips)
    Behavior on opacity { enabled: !win.videoUp; NumberAnimation { duration: 220; easing.type: Easing.OutQuad } }

    function open(t, from, quick) {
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
        status = qsTr("Starting the trailer")
    }
    // what was picked, while it opens
    // again: the one before it didn't play
    function starting(s, again) {
        grace.stop(); opacity = 1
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
    Keys.onPressed: function (e) { e.accepted = true }   // nothing else while it searches

    // the page behind, frosted
    Glass { anchors.fill: parent; kind: "panel"; radius: 0; refraction: 0; dim: Theme.veil }
    Shield { onOutside: f.cancel() }

    Glass {
        id: card
        anchors.centerIn: parent
        width: Theme.fit(760)
        height: col.height + 2 * 56 * f.u
        Resize on height {}
        radius: 56 * f.u
        kind: "panel"
        scale: f.opacity > 0.5 ? 1 : 0.94
        Behavior on scale { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
    }
    Column {
        id: col
        anchors { horizontalCenter: card.horizontalCenter; top: card.top; topMargin: 56 * f.u }
        width: card.width - 2 * 64 * f.u
        spacing: 18 * f.u
        scale: card.scale

        Logo {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 440 * f.u
            height: 120 * f.u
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
            Appear { target: statusLine; key: statusLine.text }
            text: f.status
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
    }
}
