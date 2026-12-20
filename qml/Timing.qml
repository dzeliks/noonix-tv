import QtQuick

// subtitle timing: a glass box at the top while the video plays on under it (by ear needs the sound).
// home: other subtitles (the only fix for a drift), by ear, by hand. by ear shows the next line to
// listen for (the subtitles on screen go meanwhile); ok the moment it's spoken, then the video goes back
// to just before it with the new timing and asks: match? yes saves, no goes on to adjust by hand
// (left / right 0.1 s, held: faster; ok saves). back cancels a step. down goes to the playback row
FocusScope {
    id: tm
    readonly property real u: Theme.u
    visible: false
    property string note: ""             // the accent line on home: switched, nothing fits
    property string step: "pick"         // pick | ear | check | hand
    property int pickAt: 0               // pick: 0 other subtitles, 1 by ear, 2 by hand. check: 0 yes, 1 no
    property bool busy: false            // other subtitles asked for, no answer yet
    property var target: ({})            // by ear: the line to listen for {text, start}
    property real stepFrom: 0            // the timing a step started from (back puts it back)
    property real opened: 0              // the timing when it opened
    property string row: "time"          // the remote's row: time | play
    property int playAt: 1               // in the play row: 0 back, 1 play, 2 on, 3 other subtitles
    readonly property bool listening: visible && step === "ear"
    // the subtitle files to try instead: the same language as the one on, else any
    readonly property var others: {
        var all = Player.subtitleTracks, on = null
        for (var i = 0; i < all.length; ++i) if (all[i].selected) on = all[i]
        if (!on) return []
        var same = all.filter(function (t) { return t.lang === on.lang })
        return same.length > 1 ? same : all.length > 1 ? all : []
    }
    readonly property int otherAt: {
        for (var i = 0; i < others.length; ++i) if (others[i].selected) return i
        return -1
    }
    // the time it takes to press after hearing it
    readonly property real reaction: 0.3
    signal closed(bool saved)
    signal wantOther()                   // other subtitles: the window reports these and asks for the next

    function open(reason) {
        note = reason || ""
        step = "pick"
        pickAt = 0
        busy = false
        row = "time"
        playAt = 1
        opened = Player.subDelay
        visible = true
        Player.watchSubLine(true)
        // by ear needs the sound
        if (Player.paused) Player.setPaused(false)
        forceActiveFocus()
    }
    function choose(i) {
        if (i === 0) { if (!busy) { busy = true; note = qsTr("Finding other subtitles…"); wantOther() } }
        else if (i === 1) toEar()
        else toHand()
    }
    // the window's answer: switched (and how many are left), or nothing else fits
    function otherDone(ok, switched, left) {
        busy = false
        if (switched) {
            opened = Player.subDelay
            note = qsTr("Switched, see if these fit") + (left > 0 ? "  ·  " + qsTr("%n more to try", "", left) : "")
        } else {
            note = ok ? qsTr("No other subtitles fit, so set the timing by ear or by hand") : qsTr("Couldn't look for other subtitles")
            pickAt = 1
        }
    }
    function to(s) { note = ""; row = "time"; stepFrom = Player.subDelay; step = s }
    // the line a few seconds on, so there's time to read it before it's spoken
    function toEar() {
        var t = Player.peekSubLine(4)
        if (!t || !t.text) { toHand(); return }
        target = t
        to("ear")
        Player.setSubVisible(false)
    }
    // the new timing, then the video a little before that line so it shows how it fits now
    function heardIt() {
        var d = Math.max(-60, Math.min(60, Player.exactPosition() - reaction - target.start))
        Player.setSubDelay(d)
        Player.setSubVisible(true)
        step = "check"
        pickAt = 0
        Player.seekTo(Math.max(0, target.start + d - 2))
        if (Player.paused) Player.setPaused(false)
    }
    function toHand() { Player.setSubVisible(true); to("hand") }
    // back: the step's timing undone, home again
    function cancel() {
        holdEnd()
        Player.setSubVisible(true)
        Player.setSubDelay(stepFrom)
        var was = step
        step = "pick"
        row = "time"
        pickAt = was === "hand" ? 2 : 1
    }
    function finish(save) {
        leave()
        closed(save && Player.subDelay !== opened)
    }
    function nudge(d) {
        Player.setSubDelay(Math.max(-60, Math.min(60, Math.round((Player.subDelay + d) * 10) / 10)))
    }
    // held (a key, a finger on an arrow): after 0.4 s it runs on, slow at first (0.5 s a second), then
    // faster, 5 s a second from 3 s on
    function holdShift(t) { return t <= 0 ? 0 : t < 3 ? 0.5 * t + t * t * t / 6 : 6 + 5 * (t - 3) }
    property int holdDir: 0
    property real holdFrom: 0
    property real holdT0: 0
    property bool holdRan: false
    // stepped: a key steps at once (it runs on from there); a finger steps on lift, unless it ran
    function holdStart(dir, stepped) {
        holdDir = dir; holdFrom = stepped ? Player.subDelay : NaN; holdT0 = Date.now(); holdRan = false
    }
    function holdEnd() { holdDir = 0 }
    Timer {
        interval: 50; repeat: true; running: tm.holdDir !== 0 && tm.visible
        onTriggered: {
            var t = (Date.now() - tm.holdT0) / 1000 - 0.4
            if (t <= 0) return
            if (!tm.holdRan) {
                tm.holdRan = true
                if (isNaN(tm.holdFrom)) tm.holdFrom = Player.subDelay + tm.holdDir * 0.1
            }
            Player.setSubDelay(Math.max(-60, Math.min(60, Math.round((tm.holdFrom + tm.holdDir * tm.holdShift(t)) * 10) / 10)))
        }
    }
    // the line's foot a little above the playback row
    onVisibleChanged: Player.setSubtitleLift(visible, height > 0 ? (height - 200 * u) / height * 100 : 80)
    // playback ends with it open: what's set stays as it is (the core keeps a changed one at stop)
    function leave() {
        holdEnd()
        Player.setSubVisible(true)
        visible = false
        Player.watchSubLine(false)
    }
    // the next file of that language, timed as it came
    function nextFile() {
        if (others.length < 2) return
        var t = others[(otherAt + 1) % others.length]
        Player.setSubtitleTrack(t.id)
        // switched by hand: stays with this file at once (the core keeps the pair)
        Api.call("playback.trackPick", { kind: "sub", off: false, track: t }, function () {})
        Player.setSubDelay(0)
        opened = 0
        Player.setSubVisible(true)
        step = "pick"
        note = qsTr("Switched, see if these fit")
    }
    function press(i) {
        if (i === 0) Player.seek(-10)
        else if (i === 1) Player.togglePause()
        else if (i === 2) Player.seek(10)
        else nextFile()
    }

    Keys.onPressed: function (e) {
        var k = e.key
        e.accepted = true
        if (k === Qt.Key_MediaTogglePlayPause || k === Qt.Key_MediaPlay || k === Qt.Key_MediaPause || k === Qt.Key_Space) { Player.togglePause(); return }
        var ok = k === Qt.Key_Return || k === Qt.Key_Enter
        var back = k === Qt.Key_Escape || k === Qt.Key_Back
        var last = others.length > 1 ? 3 : 2
        if (row === "play") {
            if (k === Qt.Key_Left) playAt = Math.max(0, playAt - 1)
            else if (k === Qt.Key_Right) playAt = Math.min(last, playAt + 1)
            else if (ok) press(playAt)
            else if (k === Qt.Key_Up || back) row = "time"
            return
        }
        if (k === Qt.Key_Down) { row = "play"; playAt = Math.min(playAt, last); return }
        if (step === "pick") {
            if (k === Qt.Key_Left) pickAt = Math.max(0, pickAt - 1)
            else if (k === Qt.Key_Right) pickAt = Math.min(2, pickAt + 1)
            else if (ok) choose(pickAt)
            else if (back) finish(false)
            return
        }
        if (step === "ear") {
            if (ok) heardIt()
            // missed it: the same line again
            else if (k === Qt.Key_Left) Player.seek(-10)
            else if (back) cancel()
            return
        }
        if (step === "check") {
            if (k === Qt.Key_Left || k === Qt.Key_Right) pickAt = k === Qt.Key_Left ? 0 : 1
            else if (ok) { if (pickAt === 0) finish(true); else to("hand") }
            else if (back) cancel()
            return
        }
        // by hand. held: the timer runs it on (holdShift), the repeats themselves do nothing
        if (k === Qt.Key_Left || k === Qt.Key_Right) {
            var dir = k === Qt.Key_Left ? -1 : 1
            if (e.isAutoRepeat && holdDir === dir) return
            nudge(0.1 * dir)
            holdStart(dir, true)
        }
        else if (ok) finish(true)
        else if (back) cancel()
        else if (k !== Qt.Key_Up) e.accepted = false
    }
    Keys.onReleased: function (e) {
        if (!e.isAutoRepeat && (e.key === Qt.Key_Left || e.key === Qt.Key_Right)) holdEnd()
    }

    readonly property string timingText: {
        var secs = Math.abs(Player.subDelay).toFixed(1).replace(".", Qt.locale().decimalPoint)
        return Player.subDelay > 0 ? qsTr("Subtitles come %1 s later").arg(secs)
             : Player.subDelay < 0 ? qsTr("Subtitles come %1 s earlier").arg(secs) : qsTr("Subtitles as they came")
    }
    readonly property string title: step === "pick" ? qsTr("Subtitles out of sync")
                                  : step === "ear" ? qsTr("Listen for this line")
                                  : step === "check" ? qsTr("Do they match now?")
                                  : Theme.signedSecs(Player.subDelay)
    readonly property string detail: step === "ear" ? Theme.say(qsTr("Press OK the moment it starts"), qsTr("Tap Heard It the moment it starts"),
                                                                qsTr("Click Heard It the moment it starts"))
                                   : step === "pick" && Player.subDelay === 0 ? qsTr("Worse as it goes on: other subtitles. Off by the same amount all through: by ear or by hand.")
                                   : timingText
    readonly property string hint: row === "play" ? qsTr("◀ ▶  choose     OK  press     ▲  timing")
                                 : step === "pick" ? qsTr("◀ ▶  choose     OK  pick     ▼  playback     Back  close")
                                 : step === "ear" ? qsTr("OK  heard it     ◀  missed it, 10 s back     Back  cancel")
                                 : step === "check" ? qsTr("◀ ▶  choose     OK  pick     Back  cancel")
                                 : qsTr("◀ ▶  0.1 s (hold: faster)     OK  save     Back  cancel")

    // a click beside the box does nothing, nor reaches the player
    Shield { visible: tm.visible }
    Item {
        id: cap
        anchors.horizontalCenter: parent.horizontalCenter
        y: 64 * tm.u
        width: 900 * tm.u
        height: col.height + 2 * 36 * tm.u
        opacity: tm.visible ? 1 : 0
        Glass { anchors.fill: parent; kind: "panel"; radius: 44 * tm.u }
        Column {
            id: col
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 36 * tm.u }
            width: cap.width - 2 * 60 * tm.u
            spacing: 0
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                visible: tm.note !== "" && tm.step === "pick"
                bottomPadding: 6 * tm.u
                text: tm.note
                color: Theme.accent
                wrapMode: Text.WordWrap
                font { family: Theme.text; pixelSize: 23 * tm.u; weight: Font.DemiBold }
            }
            // by hand: the arrows either side of the value (a finger or the mouse holds them like a key)
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 28 * tm.u
                RoundButton {
                    visible: tm.step === "hand"
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "chevronleft"
                    onDownChanged: if (down) tm.holdStart(-1, false); else if (tm.holdDir === -1) tm.holdEnd()
                    onClicked: if (tm.holdRan) tm.holdRan = false; else tm.nudge(-0.1)
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: tm.title
                    color: Theme.fg
                    font { family: Theme.rounded; pixelSize: (tm.step === "hand" ? 54 : 42) * tm.u; weight: Font.Bold; features: { "tnum": 1 } }
                }
                RoundButton {
                    visible: tm.step === "hand"
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "chevronright"
                    onDownChanged: if (down) tm.holdStart(1, false); else if (tm.holdDir === 1) tm.holdEnd()
                    onClicked: if (tm.holdRan) tm.holdRan = false; else tm.nudge(0.1)
                }
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                topPadding: 6 * tm.u
                text: tm.detail
                color: Theme.fg2
                wrapMode: Text.WordWrap
                font { family: Theme.text; pixelSize: 25 * tm.u; weight: Font.Medium }
            }
            // the line on screen, live; by ear: the one to listen for
            Text {
                width: parent.width
                height: 2 * 38 * tm.u
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                readonly property string line: (tm.step === "ear" ? tm.target.text || "" : Player.subText).replace(/\s*\n\s*/g, " ")
                text: line !== "" ? "“" + line + "”" : "…"
                color: line !== "" ? Theme.fg : Theme.fg3
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                font { family: Theme.text; pixelSize: (tm.step === "ear" ? 32 : 27) * tm.u; weight: tm.step === "ear" ? Font.DemiBold : Font.Medium; italic: line !== "" }
            }
            Item { width: 1; height: 22 * tm.u }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 18 * tm.u
                readonly property bool lit: tm.row === "time" && !Theme.pointing
                GlassButton { visible: tm.step === "pick"; u: tm.u * 0.8; pointerFocus: false; focused: parent.lit && tm.pickAt === 0; icon: "sync"; text: qsTr("Other Subtitles"); onClicked: tm.choose(0) }
                GlassButton { visible: tm.step === "pick"; u: tm.u * 0.8; pointerFocus: false; focused: parent.lit && tm.pickAt === 1; text: qsTr("By Ear"); onClicked: tm.choose(1) }
                GlassButton { visible: tm.step === "pick"; u: tm.u * 0.8; pointerFocus: false; focused: parent.lit && tm.pickAt === 2; text: qsTr("By Hand"); onClicked: tm.choose(2) }
                GlassButton { visible: tm.step === "pick" && Theme.pointing; u: tm.u * 0.8; pointerFocus: false; text: qsTr("Close"); onClicked: tm.finish(false) }
                GlassButton { visible: tm.step === "ear"; u: tm.u * 0.8; pointerFocus: false; focused: parent.lit; primary: Theme.pointing; text: qsTr("Heard It"); onClicked: tm.heardIt() }
                GlassButton { visible: tm.step === "check"; u: tm.u * 0.8; pointerFocus: false; focused: parent.lit && tm.pickAt === 0; primary: Theme.pointing; text: qsTr("Yes, Save"); onClicked: tm.finish(true) }
                GlassButton { visible: tm.step === "check"; u: tm.u * 0.8; pointerFocus: false; focused: parent.lit && tm.pickAt === 1; text: qsTr("No, Adjust"); onClicked: tm.to("hand") }
                GlassButton { visible: tm.step === "hand"; u: tm.u * 0.8; pointerFocus: false; focused: parent.lit; primary: Theme.pointing; text: qsTr("Save"); onClicked: tm.finish(true) }
                GlassButton { visible: (tm.step === "ear" || tm.step === "check" || tm.step === "hand") && Theme.pointing; u: tm.u * 0.8; pointerFocus: false; text: qsTr("Cancel"); onClicked: tm.cancel() }
            }
            Text {
                visible: !Theme.pointing
                anchors.horizontalCenter: parent.horizontalCenter
                topPadding: 18 * tm.u
                text: tm.hint
                color: Theme.fg3
                font { family: Theme.text; pixelSize: 19 * tm.u; weight: Font.Medium }
            }
        }
    }

    // the playback under it: replay a line, pause, try another file while timing
    Item {
        id: bar
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - 56 * tm.u
        width: Math.min(parent.width - 96 * tm.u, 1240 * tm.u)
        height: 116 * tm.u
        opacity: tm.row === "play" || Theme.pointing ? 1 : 0.82
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Glass { anchors.fill: parent; kind: "panel"; radius: height / 2 }
        Row {
            id: btns
            anchors { left: parent.left; leftMargin: 22 * tm.u; verticalCenter: parent.verticalCenter }
            spacing: 14 * tm.u
            Repeater {
                model: ["back10", "play", "fwd10"]
                GlassButton {
                    required property string modelData
                    required property int index
                    u: tm.u * 0.9
                    pointerFocus: false
                    focused: tm.row === "play" && tm.playAt === index
                    icon: modelData === "play" ? (Player.paused ? "play" : "pause") : modelData
                    onClicked: tm.press(index)
                }
            }
        }
        Text {
            id: clock
            anchors { left: btns.right; leftMargin: 22 * tm.u; verticalCenter: parent.verticalCenter }
            text: Theme.time(Player.position) + " / " + Theme.time(Player.duration)
            color: Theme.fg2
            font { family: Theme.text; pixelSize: 22 * tm.u; weight: Font.Medium; features: { "tnum": 1 } }
        }
        // where it is; a click or drag seeks
        Item {
            id: track
            anchors { left: clock.right; leftMargin: 24 * tm.u; right: other.visible ? other.left : parent.right
                      rightMargin: other.visible ? 24 * tm.u : 40 * tm.u; verticalCenter: parent.verticalCenter }
            height: 40 * tm.u
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 8 * tm.u; radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.22)
                Rectangle {
                    width: Player.duration > 0 ? parent.width * Math.min(1, Player.position / Player.duration) : 0
                    height: parent.height; radius: parent.radius
                    color: Theme.fg
                }
            }
            MouseArea {
                anchors.fill: parent
                function to(x) { if (Player.duration > 0) Player.seekTo(Math.max(0, Math.min(1, x / width)) * Player.duration) }
                onPressed: function (m) { to(m.x) }
                onPositionChanged: function (m) { if (pressed) to(m.x) }
            }
        }
        GlassButton {
            id: other
            anchors { right: parent.right; rightMargin: 22 * tm.u; verticalCenter: parent.verticalCenter }
            visible: tm.others.length > 1
            u: tm.u * 0.9
            pointerFocus: false
            focused: tm.row === "play" && tm.playAt === 3
            icon: "subtitles"
            text: qsTr("Other Subtitles  %1/%2").arg(tm.otherAt + 1).arg(tm.others.length)
            onClicked: tm.nextFile()
        }
    }
}
