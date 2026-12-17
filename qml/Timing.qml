import QtQuick

// subtitles out of sync: a glass capsule at the top while the subtitles stay where they are, the line on
// screen shown live in it, and the playback under it (it plays on: timing by ear needs sound). it opens
// on three ways, the cheapest first: other subtitles (the only fix for a drift; it stays open to judge
// them), by ear, by hand. by ear: ok the moment a line starts being spoken, and if a line is up already, say
// whether it was that one or one still to come. by hand: left / right 0.1 s (held: faster). down
// goes to the playback row (10 s back, play, 10 s on, another subtitle file). ok keeps it for this
// release + subtitle, back puts it back (a right click keeps it). the mouse or a finger get buttons for all of it
FocusScope {
    id: tm
    readonly property real u: Theme.u
    visible: false
    property real before: 0
    property string why: ""              // a line over the title: what the last try did ("no other subtitles fit")
    property string step: "pick"         // pick | ear | which | wait | set
    property int pickAt: 0               // pick: 0 other subtitles, 1 by ear, 2 by hand
    property bool busy: false            // other subtitles asked for, no answer yet
    property int choice: 0               // which: 0 the line on screen, 1 one still to come
    property real heard: 0               // when the viewer heard a line start (picture time)
    property string heardLine: ""        // the line that was up then
    property real heardLineAt: -1        // that line's start, in the subtitle file's own time
    property real lineAt: -1             // the line on screen's start, in the file's own time (mpv's sub-start
                                         // has no delay in it: 2.0 with a 1.5 s delay showing it at 3.5)
    property string row: "time"          // the remote's row: time | play
    property int playAt: 1               // in the play row: 0 back, 1 play, 2 on, 3 other subtitles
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
    // the time it takes to press after hearing it (a hand is a little slower than an ear)
    readonly property real reaction: 0.3
    // while listening the lines come this much early, so the one heard is already up (one choice, not a
    // wait). the answer doesn't depend on it: a line is matched by its own time in the file
    readonly property real advance: 1.0
    property bool early: false
    function setEarly(on) {
        if (on === early) return
        early = on
        Player.setSubDelay(Math.max(-60, Math.min(60, Player.subDelay + (on ? -advance : advance))))
    }
    signal closed(bool saved)
    signal wantOther()                   // other subtitles: the window reports these and asks for the next

    function open(reason) {
        before = Player.subDelay
        why = reason || ""
        step = "pick"
        pickAt = 0
        busy = false
        choice = 0
        row = "time"
        playAt = 1
        visible = true
        early = false
        Player.watchSubLine(true)
        // by ear needs the sound
        if (Player.paused) Player.setPaused(false)
        forceActiveFocus()
    }
    function toEar() { why = ""; step = "ear"; setEarly(true) }
    function choose(i) {
        if (i === 0) { if (!busy) { busy = true; why = qsTr("Finding other subtitles…"); wantOther() } }
        else if (i === 1) toEar()
        else { why = ""; setEarly(false); step = "set" }
    }
    // the window's answer: switched (and how many are left), or nothing else fits
    function otherDone(ok, switched, left) {
        busy = false
        if (switched) {
            // undo goes back to these as they came, not to the old file's timing
            before = Player.subDelay
            why = qsTr("Switched, see if these fit") + (left > 0 ? "  ·  " + qsTr("%n more to try", "", left) : "")
        } else {
            why = ok ? qsTr("No other subtitles fit, so set the timing by ear or by hand") : qsTr("Couldn't look for other subtitles")
            pickAt = 1
        }
    }
    function nudge(d) {
        setEarly(false)
        step = "set"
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
                if (isNaN(tm.holdFrom)) { tm.setEarly(false); tm.step = "set"; tm.holdFrom = Player.subDelay + tm.holdDir * 0.1 }
            }
            Player.setSubDelay(Math.max(-60, Math.min(60, Math.round((tm.holdFrom + tm.holdDir * tm.holdShift(t)) * 10) / 10)))
        }
    }
    // the line's foot a little above the playback row
    onVisibleChanged: Player.setSubtitleLift(visible, height > 0 ? (height - 200 * u) / height * 100 : 80)
    // playback ends with it open: what's set stays as it is (the core keeps a changed one at stop)
    function leave() {
        holdEnd()
        setEarly(false)
        visible = false
        waitTimer.stop()
        Player.watchSubLine(false)
    }
    function finish(save) {
        holdEnd()
        setEarly(false)
        visible = false
        waitTimer.stop()
        Player.watchSubLine(false)
        if (!save) Player.setSubDelay(before)
        closed(save && Player.subDelay !== before)
    }
    // the line that starts at `at` in the file should show when it was heard: delay = heard - at, whatever
    // the delay is now (the listening lead included)
    function match(at) {
        step = "set"
        if (at >= 0) { early = false; Player.setSubDelay(Math.max(-60, Math.min(60, Math.round((heard - at) * 100) / 100))) }
        else setEarly(false)
    }
    function heardIt() {
        heard = Player.exactPosition() - reaction
        heardLine = Player.subText
        heardLineAt = lineAt
        choice = 0
        // nothing up: it can only be the next one
        if (heardLine === "") { step = "wait"; waitTimer.restart() }
        else step = "which"
    }
    // the next file of that language, timed as it came (undo still puts the old timing back)
    function nextFile() {
        if (others.length < 2) return
        var t = others[(otherAt + 1) % others.length]
        Player.setSubtitleTrack(t.id)
        // switched by hand: stays with this file at once (the core keeps the pair)
        Api.call("playback.trackPick", { kind: "sub", off: false, track: t }, function () {})
        early = false
        Player.setSubDelay(0)
        setEarly(true)
        step = "ear"
    }
    function press(i) {
        if (i === 0) Player.seek(-10)
        else if (i === 1) Player.togglePause()
        else if (i === 2) Player.seek(10)
        else nextFile()
    }
    function pick(c) {
        if (c === 0) match(heardLineAt)
        else { step = "wait"; waitTimer.restart() }
    }

    Connections {
        target: Player
        enabled: tm.visible
        function onSubTextChanged() {
            if (Player.subText === "") return
            tm.lineAt = Player.subStart >= 0 ? Player.subStart : Player.exactPosition() - Player.subDelay
            if (tm.step === "wait") { waitTimer.stop(); tm.match(tm.lineAt) }
        }
    }
    // no line came up in a long while: start over
    Timer { id: waitTimer; interval: 25000; onTriggered: if (tm.step === "wait") tm.step = "ear" }

    Keys.onPressed: function (e) {
        var k = e.key
        e.accepted = true
        if (k === Qt.Key_MediaTogglePlayPause || k === Qt.Key_MediaPlay || k === Qt.Key_MediaPause || k === Qt.Key_Space) { Player.togglePause(); return }
        var ok = k === Qt.Key_Return || k === Qt.Key_Enter
        var back = k === Qt.Key_Escape || k === Qt.Key_Back
        if (step === "pick" && row === "time") {
            if (k === Qt.Key_Left) pickAt = Math.max(0, pickAt - 1)
            else if (k === Qt.Key_Right) pickAt = Math.min(2, pickAt + 1)
            else if (ok) choose(pickAt)
            else if (k === Qt.Key_Down) { row = "play"; playAt = Math.min(playAt, others.length > 1 ? 3 : 2) }
            else if (back) finish(false)
            return
        }
        if (step === "which") {
            if (k === Qt.Key_Left || k === Qt.Key_Right) choice = k === Qt.Key_Left ? 0 : 1
            else if (ok) pick(choice)
            else if (back) step = "ear"
            return
        }
        if (step === "wait") {
            if (back) { waitTimer.stop(); step = "ear" }
            return
        }
        var last = others.length > 1 ? 3 : 2
        if (row === "play") {
            if (k === Qt.Key_Left) playAt = Math.max(0, playAt - 1)
            else if (k === Qt.Key_Right) playAt = Math.min(last, playAt + 1)
            else if (ok) press(playAt)
            else if (k === Qt.Key_Up || back) row = "time"
            return
        }
        // held: the timer runs it on (holdShift), the repeats themselves do nothing
        if (k === Qt.Key_Left || k === Qt.Key_Right) {
            var dir = k === Qt.Key_Left ? -1 : 1
            if (e.isAutoRepeat && holdDir === dir) return
            nudge(0.1 * dir)
            holdStart(dir, true)
        }
        else if (k === Qt.Key_Down) { row = "play"; playAt = Math.min(playAt, last) }
        else if (k === Qt.Key_Up) {}
        else if (ok) { if (step === "ear") heardIt(); else finish(true) }
        else if (back && step === "ear") { setEarly(false); step = "pick" }
        // the mouse's right click (a phone's back) leaves with what's on screen; a key's back is undo (its hint)
        else if (back) finish(Input.pointing)
        else e.accepted = false
    }

    Keys.onReleased: function (e) {
        if (!e.isAutoRepeat && (e.key === Qt.Key_Left || e.key === Qt.Key_Right)) holdEnd()
    }

    readonly property string title: step === "pick" ? qsTr("Subtitles out of sync")
                                  : step === "ear" ? qsTr("Sync by Ear")
                                  : step === "which" ? qsTr("Which line was it?")
                                  : step === "wait" ? qsTr("Waiting for the line…")
                                  : Theme.signedSecs(Player.subDelay)
    readonly property string detail: {
        var secs = Math.abs(Player.subDelay).toFixed(1).replace(".", Qt.locale().decimalPoint)
        if (step === "pick") return qsTr("Worse as it goes on: other subtitles. Off by the same amount all through: by ear or by hand.")
        if (step === "ear") return Theme.say(qsTr("Press OK the moment you hear a line start"), qsTr("Tap Heard It the moment you hear a line start"),
                                             qsTr("Click Heard It the moment you hear a line start"))
        if (step === "which") return qsTr("The one on screen, or one that isn't up yet?")
        if (step === "wait") return qsTr("It's matched the moment it shows")
        return Player.subDelay > 0 ? qsTr("Subtitles come %1 s later").arg(secs)
             : Player.subDelay < 0 ? qsTr("Subtitles come %1 s earlier").arg(secs) : qsTr("Subtitles as they came")
    }
    readonly property string hint: row === "play" && (step === "pick" || step === "ear" || step === "set") ? qsTr("◀ ▶  choose     OK  press     ▲  timing")
                                 : step === "pick" ? qsTr("◀ ▶  choose     OK  pick     ▼  playback     Back  close")
                                 : step === "ear" ? qsTr("OK  heard it     ◀ ▶  0.1 s     ▼  playback     Back  back")
                                 : step === "which" ? qsTr("◀ ▶  choose     OK  pick     Back  back")
                                 : step === "wait" ? qsTr("Back  back")
                                 : qsTr("◀ ▶  0.1 s (hold: faster)     ▼  playback     OK  keep     Back  undo")

    // a click beside the box does nothing (it closes by Close, Undo or Keep only), nor reaches the player
    Shield { visible: tm.visible }
    Item {
        id: cap
        anchors.horizontalCenter: parent.horizontalCenter
        y: 64 * tm.u
        width: 760 * tm.u
        height: col.height + (Theme.pointing ? 150 : tm.step === "which" || tm.step === "pick" ? 164 : 84) * tm.u
        opacity: tm.visible ? 1 : 0
        Glass { anchors.fill: parent; kind: "panel"; radius: 44 * tm.u }
        // by hand with a pointer: the arrows either side of the value
        Repeater {
            model: Theme.pointing && (tm.step === "set" || tm.step === "ear") ? [-1, 1] : []
            Item {
                required property int modelData
                x: modelData < 0 ? 28 * tm.u : cap.width - width - 28 * tm.u
                y: 28 * tm.u
                width: 64 * tm.u; height: width
                RoundButton {
                    id: arrow
                    icon: parent.modelData < 0 ? "chevronleft" : "chevronright"
                    // held: runs on like a held key; a tap is one step
                    onDownChanged: if (down) tm.holdStart(parent.modelData, false); else if (tm.holdDir === parent.modelData) tm.holdEnd()
                    onClicked: if (tm.holdRan) tm.holdRan = false; else tm.nudge(parent.modelData * 0.1)
                }
            }
        }
        Column {
            id: col
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 22 * tm.u }
            width: cap.width - 2 * 110 * tm.u
            spacing: 2 * tm.u
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                visible: tm.why !== "" && (tm.step === "pick" || tm.step === "ear")
                text: tm.why
                color: Theme.accent
                font { family: Theme.text; pixelSize: 21 * tm.u; weight: Font.DemiBold }
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: tm.title
                color: Theme.fg
                elide: Text.ElideRight
                font { family: Theme.rounded; pixelSize: (tm.step === "set" ? 50 : 40) * tm.u; weight: Font.Bold; features: { "tnum": 1 } }
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: tm.detail
                topPadding: 6 * tm.u
                color: Theme.fg2
                wrapMode: Text.WordWrap
                font { family: Theme.text; pixelSize: 23 * tm.u; weight: Font.Medium }
            }
            Item { width: 1; height: 14 * tm.u }
            // the line on screen, live (the one that was up when it was heard while choosing)
            Text {
                width: parent.width
                height: 2 * 34 * tm.u
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                readonly property string line: (tm.step === "which" ? tm.heardLine : Player.subText).replace(/\s*\n\s*/g, " ")
                text: line !== "" ? "“" + line + "”" : "…"
                color: line !== "" ? Theme.fg : Theme.fg3
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                font { family: Theme.text; pixelSize: 27 * tm.u; weight: Font.Medium; italic: line !== "" }
            }
        }
        // the remote: the three ways, or two choices to move between, else the keys' hints
        Row {
            visible: tm.step === "pick" && !Theme.pointing
            anchors { horizontalCenter: parent.horizontalCenter; bottom: hintText.top; bottomMargin: 12 * tm.u }
            spacing: 20 * tm.u
            GlassButton { u: tm.u * 0.8; pointerFocus: false; focused: tm.row === "time" && tm.pickAt === 0; icon: "sync"; text: qsTr("Other Subtitles") }
            GlassButton { u: tm.u * 0.8; pointerFocus: false; focused: tm.row === "time" && tm.pickAt === 1; text: qsTr("By Ear") }
            GlassButton { u: tm.u * 0.8; pointerFocus: false; focused: tm.row === "time" && tm.pickAt === 2; text: qsTr("By Hand") }
        }
        Row {
            visible: tm.step === "which" && !Theme.pointing
            anchors { horizontalCenter: parent.horizontalCenter; bottom: hintText.top; bottomMargin: 12 * tm.u }
            spacing: 20 * tm.u
            GlassButton { u: tm.u * 0.8; pointerFocus: false; focused: tm.choice === 0; text: qsTr("On Screen") }
            GlassButton { u: tm.u * 0.8; pointerFocus: false; focused: tm.choice === 1; text: qsTr("Not Up Yet") }
        }
        Text {
            id: hintText
            visible: !Theme.pointing
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 22 * tm.u }
            text: tm.hint
            color: Theme.fg3
            font { family: Theme.text; pixelSize: 19 * tm.u; weight: Font.Medium }
        }
        Row {
            visible: Theme.pointing
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 28 * tm.u }
            spacing: 20 * tm.u
            GlassButton { visible: tm.step === "pick"; u: tm.u * 0.85; pointerFocus: false; primary: true; icon: "sync"; text: qsTr("Other Subtitles"); onClicked: tm.choose(0) }
            GlassButton { visible: tm.step === "pick"; u: tm.u * 0.85; pointerFocus: false; text: qsTr("By Ear"); onClicked: tm.choose(1) }
            GlassButton { visible: tm.step === "pick"; u: tm.u * 0.85; pointerFocus: false; text: qsTr("By Hand"); onClicked: tm.choose(2) }
            GlassButton { visible: tm.step === "pick"; u: tm.u * 0.85; pointerFocus: false; text: qsTr("Close"); onClicked: tm.finish(false) }
            GlassButton { visible: tm.step === "ear"; u: tm.u * 0.85; pointerFocus: false; primary: true; text: qsTr("Heard It"); onClicked: tm.heardIt() }
            GlassButton { visible: tm.step === "which"; u: tm.u * 0.85; pointerFocus: false; text: qsTr("On Screen"); onClicked: tm.pick(0) }
            GlassButton { visible: tm.step === "which"; u: tm.u * 0.85; pointerFocus: false; text: qsTr("Not Up Yet"); onClicked: tm.pick(1) }
            GlassButton { visible: tm.step === "wait"; u: tm.u * 0.85; pointerFocus: false; text: qsTr("Back"); onClicked: { waitTimer.stop(); tm.step = "ear" } }
            GlassButton { visible: tm.step === "set"; u: tm.u * 0.85; pointerFocus: false; text: qsTr("By Ear"); onClicked: tm.toEar() }
            GlassButton { visible: tm.step === "ear"; u: tm.u * 0.85; pointerFocus: false; text: qsTr("Back"); onClicked: { tm.setEarly(false); tm.step = "pick" } }
            GlassButton { visible: tm.step === "set"; u: tm.u * 0.85; pointerFocus: false; text: qsTr("Undo"); onClicked: tm.finish(false) }
            GlassButton { visible: tm.step === "set"; u: tm.u * 0.85; pointerFocus: false; primary: true; text: qsTr("Keep"); onClicked: tm.finish(true) }
        }
    }

    // the playback under it: replay a line, pause, try another file while timing
    Item {
        id: bar
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - 56 * tm.u
        width: Math.min(parent.width - 96 * tm.u, 1240 * tm.u)
        height: 116 * tm.u
        visible: tm.step !== "which"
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
