import QtQuick

// subtitle timing: a glass capsule at the top while the subtitles stay where they are, the line on
// screen shown live in it. the quick way is by ear: ok the moment a line starts being spoken, and if
// a line is up already, say whether it was that one or one still to come. by hand: left / right
// 0.1 s, up / down 1 s. ok keeps it for this release + subtitle, back puts it back.
// the mouse or a finger get buttons for all of it, a tap outside keeps it
FocusScope {
    id: tm
    readonly property real u: Theme.u
    visible: false
    property real before: 0
    property string why: ""              // why it opened by itself ("no other subtitles fit")
    property string step: "ear"          // ear | which | wait | set
    property int choice: 0               // which: 0 the line on screen, 1 one still to come
    property real heard: 0               // when the viewer heard a line start (picture time)
    property string heardLine: ""        // the line that was up then
    property real heardLineAt: -1        // when that line came up
    property real lineAt: -1             // when the line on screen came up
    // the time it takes to press after hearing it
    readonly property real reaction: 0.25
    signal closed(bool saved)

    function open(reason) {
        before = Player.subDelay
        why = reason || ""
        step = "ear"
        choice = 0
        visible = true
        Player.watchSubLine(true)
        forceActiveFocus()
    }
    function nudge(d) {
        step = "set"
        Player.setSubDelay(Math.max(-60, Math.min(60, Math.round((Player.subDelay + d) * 10) / 10)))
    }
    function finish(save) {
        visible = false
        waitTimer.stop()
        Player.watchSubLine(false)
        if (!save) Player.setSubDelay(before)
        closed(save && Player.subDelay !== before)
    }
    // the line that came up at `at` should have come up when it was heard
    function match(at) {
        step = "set"
        if (at >= 0) Player.setSubDelay(Math.max(-60, Math.min(60, Player.subDelay + heard - at)))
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
    function pick(c) {
        if (c === 0) match(heardLineAt)
        else { step = "wait"; waitTimer.restart() }
    }

    Connections {
        target: Player
        enabled: tm.visible
        function onSubTextChanged() {
            if (Player.subText === "") return
            tm.lineAt = Player.subStart >= 0 ? Player.subStart : Player.exactPosition()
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
        if (k === Qt.Key_Left) nudge(-0.1)
        else if (k === Qt.Key_Right) nudge(0.1)
        else if (k === Qt.Key_Up) nudge(1)
        else if (k === Qt.Key_Down) nudge(-1)
        else if (ok) { if (step === "ear") heardIt(); else finish(true) }
        else if (back) finish(false)
        else e.accepted = false
    }

    readonly property string title: step === "ear" ? qsTr("Sync by Ear")
                                  : step === "which" ? qsTr("Which line was it?")
                                  : step === "wait" ? qsTr("Waiting for the line…")
                                  : Theme.signedSecs(Player.subDelay)
    readonly property string detail: {
        var secs = Math.abs(Player.subDelay).toFixed(1).replace(".", Qt.locale().decimalPoint)
        if (step === "ear") return Theme.say(qsTr("Press OK the moment you hear a line start"), qsTr("Tap Heard It the moment you hear a line start"),
                                             qsTr("Click Heard It the moment you hear a line start"))
        if (step === "which") return qsTr("The one on screen, or one that isn't up yet?")
        if (step === "wait") return qsTr("It's matched the moment it shows")
        return Player.subDelay > 0 ? qsTr("Subtitles come %1 s later").arg(secs)
             : Player.subDelay < 0 ? qsTr("Subtitles come %1 s earlier").arg(secs) : qsTr("Subtitles as they came")
    }
    readonly property string hint: step === "ear" ? qsTr("OK  heard it     ◀ ▶  0.1 s     ▲ ▼  1 s     Back  close")
                                 : step === "which" ? qsTr("◀ ▶  choose     OK  pick     Back  back")
                                 : step === "wait" ? qsTr("Back  back")
                                 : qsTr("◀ ▶  0.1 s     ▲ ▼  1 s     OK  keep     Back  undo")

    Shield { visible: tm.visible; onOutside: tm.finish(true) }
    Item {
        id: cap
        anchors.horizontalCenter: parent.horizontalCenter
        y: 64 * tm.u
        width: 760 * tm.u
        height: col.height + (Theme.pointing ? 150 : tm.step === "which" ? 164 : 84) * tm.u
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
                    icon: parent.modelData < 0 ? "chevronleft" : "chevronright"
                    onClicked: tm.nudge(parent.modelData * 0.1)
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
                visible: tm.why !== "" && tm.step === "ear"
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
        // the remote: two choices to move between, else the keys' hints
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
            GlassButton { visible: tm.step === "ear"; u: tm.u * 0.85; pointerFocus: false; primary: true; text: qsTr("Heard It"); onClicked: tm.heardIt() }
            GlassButton { visible: tm.step === "which"; u: tm.u * 0.85; pointerFocus: false; text: qsTr("On Screen"); onClicked: tm.pick(0) }
            GlassButton { visible: tm.step === "which"; u: tm.u * 0.85; pointerFocus: false; text: qsTr("Not Up Yet"); onClicked: tm.pick(1) }
            GlassButton { visible: tm.step === "wait"; u: tm.u * 0.85; pointerFocus: false; text: qsTr("Back"); onClicked: { waitTimer.stop(); tm.step = "ear" } }
            GlassButton { visible: tm.step === "set"; u: tm.u * 0.85; pointerFocus: false; text: qsTr("By Ear"); onClicked: tm.step = "ear" }
            GlassButton { visible: tm.step === "set" || tm.step === "ear"; u: tm.u * 0.85; pointerFocus: false; text: tm.step === "ear" ? qsTr("Close") : qsTr("Undo"); onClicked: tm.finish(false) }
            GlassButton { visible: tm.step === "set"; u: tm.u * 0.85; pointerFocus: false; primary: true; text: qsTr("Keep"); onClicked: tm.finish(true) }
        }
    }
}
