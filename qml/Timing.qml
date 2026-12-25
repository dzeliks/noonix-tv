import QtQuick

// subtitle timing: one small box at the top while the video plays on and the subtitles stay where they
// are. left / right moves them 0.1 s (held: faster), ok saves, down goes to the buttons. by ear, when the
// core has a line to listen for: that line with the one before it, ok when it's said, and back to the box
// with the timing it gave
FocusScope {
    id: tm
    readonly property real u: Theme.u
    visible: false
    property bool ear: false             // listening for a line
    property bool canEar: false          // the core has lines to listen for
    property var target: null            // {line, start, before}; null while it's being looked up
    property string note: ""             // what by ear came to
    property real opened: 0              // the timing when it opened (cancel puts it back)
    property bool low: false             // the remote on the buttons under the value
    property int at: 0
    property int seq: 0
    // the time it takes to press after hearing it
    readonly property real reaction: 0.3
    signal closed(bool saved)

    function open() {
        note = ""
        ear = false
        canEar = false
        low = false
        opened = Player.subDelay
        visible = true
        forceActiveFocus()
        ask(true, function (d) { tm.canEar = d.ear === true })
    }
    function ask(probe, done) {
        var s = ++seq, on = (Player.audioTracks || []).filter(function (t) { return t.selected })[0]
        // where the subtitles are in their own time: what's said now
        Api.call("match.ear", { probe: probe, time: Player.exactPosition() - Player.subDelay, audio: on ? on.lang || "" : "" }, function (ok, d) {
            if (s === tm.seq && tm.visible) done(ok && d ? d : {})
        })
    }

    // ---- by ear
    function startEar() {
        note = ""
        ear = true
        Player.setSubVisible(false)
        if (Player.paused) Player.setPaused(false)
        nextLine()
    }
    function nextLine() {
        target = null
        ask(false, function (d) {
            if (!tm.ear) return
            if (d.line) { tm.target = d; return }
            tm.stopEar()
            tm.note = qsTr("Nobody speaks from here on")
        })
    }
    function heardIt() {
        if (!target) return
        set(Player.exactPosition() - reaction - target.start)
        stopEar()
        note = qsTr("Set by ear. Watch a line or two, then save")
    }
    function stopEar() {
        ++seq
        ear = false
        target = null
        low = false
        Player.setSubVisible(true)
    }
    // that line went by without a press: the next one
    Timer {
        interval: 500; repeat: true; running: tm.visible && tm.ear && !!tm.target
        onTriggered: if (Player.exactPosition() - Player.subDelay > tm.target.start + 12) tm.nextLine()
    }

    function finish(save) {
        var changed = Player.subDelay !== opened
        if (!save) Player.setSubDelay(opened)
        leave()
        closed(save && changed)
    }
    // playback ends with it open: what's set stays as it is (the core keeps a changed one at stop)
    function leave() {
        holdEnd()
        ++seq
        ear = false
        Player.setSubVisible(true)
        visible = false
    }

    function set(d) { Player.setSubDelay(Math.max(-60, Math.min(60, Math.round(d * 10) / 10))) }
    function nudge(d) { note = ""; set(Player.subDelay + d) }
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
                tm.note = ""
                if (isNaN(tm.holdFrom)) tm.holdFrom = Player.subDelay + tm.holdDir * 0.1
            }
            tm.set(tm.holdFrom + tm.holdDir * tm.holdShift(t))
        }
    }

    readonly property var buttons: ear ? [{ id: "heard", text: qsTr("Heard It") }, { id: "stop", text: qsTr("Cancel") }]
        : [{ id: "play", icon: Player.paused ? "play" : "pause" }].concat(canEar ? [{ id: "ear", text: qsTr("By Ear") }] : [])
          .concat([{ id: "cancel", text: qsTr("Cancel") }, { id: "save", text: qsTr("Save") }])
    onButtonsChanged: at = Math.min(at, buttons.length - 1)
    function press(id) {
        if (id === "play") Player.togglePause()
        else if (id === "ear") startEar()
        else if (id === "heard") heardIt()
        else if (id === "stop") stopEar()
        else finish(id === "save")
    }

    Keys.onPressed: function (e) {
        var k = e.key
        e.accepted = true
        if (k === Qt.Key_MediaTogglePlayPause || k === Qt.Key_MediaPlay || k === Qt.Key_MediaPause || k === Qt.Key_Space) { Player.togglePause(); return }
        var ok = k === Qt.Key_Return || k === Qt.Key_Enter
        var back = k === Qt.Key_Escape || k === Qt.Key_Back
        if (ear) {
            if (ok && !e.isAutoRepeat) heardIt()
            else if (back) stopEar()
            return
        }
        if (back) { finish(false); return }
        if (low) {
            if (k === Qt.Key_Left) at = Math.max(0, at - 1)
            else if (k === Qt.Key_Right) at = Math.min(buttons.length - 1, at + 1)
            else if (k === Qt.Key_Up) low = false
            else if (ok) press(buttons[at].id)
            return
        }
        // held: the timer runs it on (holdShift), the repeats themselves do nothing
        if (k === Qt.Key_Left || k === Qt.Key_Right) {
            var dir = k === Qt.Key_Left ? -1 : 1
            if (e.isAutoRepeat && holdDir === dir) return
            nudge(0.1 * dir)
            holdStart(dir, true)
        }
        else if (k === Qt.Key_Down) { at = 0; low = true }
        else if (ok) finish(true)
        else if (k !== Qt.Key_Up) e.accepted = false
    }
    Keys.onReleased: function (e) {
        if (!e.isAutoRepeat && (e.key === Qt.Key_Left || e.key === Qt.Key_Right)) holdEnd()
    }

    readonly property string detail: {
        if (note !== "") return note
        var secs = Math.abs(Player.subDelay).toFixed(1).replace(".", Qt.locale().decimalPoint)
        return Player.subDelay > 0 ? qsTr("Subtitles come %1 s later").arg(secs)
             : Player.subDelay < 0 ? qsTr("Subtitles come %1 s earlier").arg(secs) : qsTr("Subtitles as they came")
    }

    // a click beside the box does nothing, nor reaches the player
    Shield { visible: tm.visible }
    Item {
        id: cap
        anchors.horizontalCenter: parent.horizontalCenter
        y: 56 * tm.u
        width: Math.min(parent.width - 48 * tm.u, (tm.ear ? 1000 : 720) * tm.u)
        height: col.height + 2 * 30 * tm.u
        Glass { anchors.fill: parent; kind: "panel"; radius: 44 * tm.u }
        Column {
            id: col
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 30 * tm.u }
            width: cap.width - 2 * 44 * tm.u
            spacing: 0
            // the arrows either side of the value (a finger or the mouse holds them like a key)
            Row {
                visible: !tm.ear
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 30 * tm.u
                RoundButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "minus"
                    lit: !tm.low && !Theme.pointing && tm.holdDir === -1
                    onDownChanged: if (down) tm.holdStart(-1, false); else if (tm.holdDir === -1) tm.holdEnd()
                    onClicked: if (tm.holdRan) tm.holdRan = false; else tm.nudge(-0.1)
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    // the widest it gets: the arrows never move under a finger
                    width: 230 * tm.u
                    horizontalAlignment: Text.AlignHCenter
                    text: Theme.signedSecs(Player.subDelay)
                    color: tm.low && !Theme.pointing ? Theme.fg2 : Theme.fg
                    font { family: Theme.rounded; pixelSize: Theme.fs(54 * tm.u); weight: Font.Bold; features: { "tnum": 1 } }
                }
                RoundButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "plus"
                    lit: !tm.low && !Theme.pointing && tm.holdDir === 1
                    onDownChanged: if (down) tm.holdStart(1, false); else if (tm.holdDir === 1) tm.holdEnd()
                    onClicked: if (tm.holdRan) tm.holdRan = false; else tm.nudge(0.1)
                }
            }
            Text {
                visible: !tm.ear
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                topPadding: 4 * tm.u
                text: tm.detail
                color: tm.note !== "" ? Theme.accent : Theme.fg2
                wrapMode: Text.WordWrap
                font { family: Theme.text; pixelSize: Theme.fs(24 * tm.u); weight: Font.Medium }
            }
            // by ear: the line before, then the one to listen for
            Text {
                visible: tm.ear
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: tm.target && tm.target.before ? tm.target.before : " "
                color: Theme.fg3
                wrapMode: Text.WordWrap
                maximumLineCount: 1
                elide: Text.ElideRight
                font { family: Theme.text; pixelSize: Theme.fs(25 * tm.u); weight: Font.Medium }
            }
            Text {
                visible: tm.ear
                width: parent.width
                height: 2 * 50 * tm.u
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: tm.target ? tm.target.line : qsTr("Finding a line…")
                color: tm.target ? Theme.fg : Theme.fg3
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                font { family: Theme.rounded; pixelSize: Theme.fs(40 * tm.u); weight: Font.Bold }
            }
            Text {
                visible: tm.ear
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                topPadding: 6 * tm.u
                text: Theme.say(qsTr("When you hear them say the highlighted line, press OK"),
                                qsTr("When you hear them say the highlighted line, tap Heard It"),
                                qsTr("When you hear them say the highlighted line, click Heard It"))
                color: Theme.fg2
                wrapMode: Text.WordWrap
                font { family: Theme.text; pixelSize: Theme.fs(24 * tm.u); weight: Font.Medium }
            }
            Item { width: 1; height: 20 * tm.u }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 16 * tm.u
                Repeater {
                    model: tm.buttons
                    GlassButton {
                        required property var modelData
                        required property int index
                        u: tm.u * 0.8
                        pointerFocus: false
                        focused: !Theme.pointing && (tm.ear ? index === 0 : tm.low && tm.at === index)
                        primary: Theme.pointing && (modelData.id === "save" || modelData.id === "heard")
                        icon: modelData.icon || ""
                        text: modelData.text || ""
                        onClicked: tm.press(modelData.id)
                    }
                }
            }
            Text {
                visible: !Theme.pointing
                anchors.horizontalCenter: parent.horizontalCenter
                topPadding: 16 * tm.u
                text: tm.ear ? qsTr("OK  heard it     Back  cancel")
                    : tm.low ? qsTr("◀ ▶  choose     OK  press     ▲  timing")
                    : qsTr("◀ ▶  0.1 s (hold: faster)     OK  save     ▼  more")
                color: Theme.fg3
                font { family: Theme.text; pixelSize: Theme.fs(19 * tm.u); weight: Font.Medium }
            }
        }
    }
}
