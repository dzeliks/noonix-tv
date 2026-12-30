import QtQuick

// one key, address or login typed in setup / settings: the glass keyboard (remote), a real
// keyboard, or ctrl+v. `check` runs on done; its answer stays on the sheet until it works
FocusScope {
    id: ke
    readonly property real u: Theme.u
    property string title: ""
    property string hint: ""           // where to get it, in plain words
    property string placeholder: ""
    property string symbol: ""         // over the title
    property bool secret: false        // passwords show as dots
    property bool allowEmpty: false    // an empty answer counts (clears a list)
    property string text: ""
    property string status: ""
    property bool busy: false
    property bool ok: false
    // function (value, reply): reply(ok, message)
    property var check: null
    signal done(string value)
    signal cancel()
    // the sheet slides up into place and drops away; closed and opened again at once (one sheet
    // after the other, like username then password) it just stays
    property bool isOpen: false
    property real reveal: 0
    onIsOpenChanged: {
        // the phone's keyboard first: it comes up once, over it (on its way it was pushed up again)
        if (isOpen && ime.on && !ime.docked && !(reveal > 0)) { slide.stop(); kbWait.restart() } else go()
        if (!isOpen && phoneSeq > 0) { phoneSeq++; phoneSvg = ""; Api.call("phone.stop", {}) }
    }
    function go() {
        kbWait.stop()
        slide.to = isOpen ? 1 : 0
        slide.duration = isOpen ? 440 : 230
        slide.easing.type = isOpen ? Easing.OutCubic : Easing.InCubic
        slide.restart()
    }
    Timer { id: kbWait; interval: 350; onTriggered: ke.go() }
    Connections { target: ime; function onDockedChanged() { if (kbWait.running && ime.docked) ke.go() } }
    NumberAnimation { id: slide; target: ke; property: "reveal" }
    visible: isOpen || reveal > 0

    // how it's typed, picked as it opens: "osk" the glass keyboard (a remote or pad), "keys" a real
    // keyboard and the mouse (the field, paste and done), "ime" the phone's own keyboard (a finger).
    // only a remote or pad taking over changes it: the glass keyboard comes up and stays
    property string mode: "osk"
    readonly property bool remoteNow: InputMode.remote
    onRemoteNowChanged: if (remoteNow && isOpen && mode !== "osk") toOsk()
    function toOsk() {
        if (mode === "ime") Qt.inputMethod.hide()
        mode = "osk"
        keys.forceActiveFocus()
        Input.swallowKey()
        if (phoneWant && !phoneSvg) phoneOpen(true)
    }

    function open(o) {
        title = o.title || ""; hint = o.hint || ""; placeholder = o.placeholder || ""
        secret = !!o.secret; text = o.text || ""
        symbol = o.symbol || (secret ? "key" : /^http/.test(placeholder) ? "globe" : "")
        check = o.check || null; allowEmpty = !!o.allowEmpty
        status = ""; busy = false; ok = false; kb.shift = false
        mode = InputMode.pick()
        isOpen = true; keys.forceActiveFocus()
        if (ime.on) Qt.callLater(ime.open)
        phoneOpen(o.phone !== false)
    }
    function close() { isOpen = false }

    // with a remote in hand a phone types faster: a page on the home network, its qr on the card.
    // it lives as long as the card (or 10 minutes, or one answer)
    property string phoneSvg: ""
    property string phoneAddress: ""
    property int phoneSeq: 0
    property bool phoneWant: false
    // beside the card where the screen is wide enough, else a smaller one inside it
    readonly property bool phoneOn: mode === "osk" && phoneSvg !== ""
    readonly property bool phoneSide: phoneOn && ke.width >= (Theme.keyboardW + 2 * 48 + 40 + 440 + 2 * 48) * ke.u
    function phoneOpen(want) {
        phoneWant = want
        var seq = ++phoneSeq
        phoneSvg = ""; phoneAddress = ""
        if (mode !== "osk" || !want) return
        Api.call("phone.start", {
            title: title || placeholder, secret: secret,
            send: qsTr("Send to the TV"),
            note: qsTr("Sent over your home network, not encrypted. This page works once."),
            sent: qsTr("Sent. Look at the TV.")
        }, function (ok, d) {
            // closed (or opened again) while it started: this page is not wanted
            if (seq !== ke.phoneSeq || !ke.isOpen) { if (ok && !ke.isOpen) Api.call("phone.stop", {}); return }
            if (ok) { ke.phoneSvg = d.svg; ke.phoneAddress = d.address }
        })
    }
    Connections {
        target: Api
        function onPushed(name, d) {
            if (name === "phone.closed") { ke.phoneSvg = "" }
            else if (name === "phone.typed" && ke.isOpen && ke.phoneSvg && d && typeof d.text === "string") {
                ke.phoneSvg = ""
                ke.text = d.text.slice(0, 4096); ke.status = ""
                ke.submit()
            }
        }
    }
    function submit() {
        var v = text.trim()
        if ((!v && !allowEmpty) || busy) return
        if (!check) { done(v); return }
        busy = true; status = qsTr("Checking…")
        check(v, function (good, message) {
            ke.busy = false; ke.ok = good
            ke.status = message || (good ? qsTr("Works") : qsTr("That didn't work"))
            if (good) closeLater.start()
        })
    }
    // the tick shows for a moment before the sheet goes
    Timer { id: closeLater; interval: 700; onTriggered: ke.done(ke.text.trim()) }
    Keys.onEscapePressed: cancel()

    Rectangle { anchors.fill: parent; color: "black"; opacity: 0.55 * ke.reveal }
    Shield { enabled: ke.isOpen; onOutside: ke.cancel() }

    Item {
        id: sheet
        anchors.fill: parent
        opacity: Math.min(1, ke.reveal * 1.6)
        // a docked phone keyboard: up above it, smaller when it doesn't fit there (never cut off under it)
        property real room: Math.min(ke.height, ke.mapFromItem(null, 0, ime.keyboardTop).y)
        Behavior on room { enabled: ke.reveal > 0; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        // right on top of it, the button under the thumb; without one in the middle
        readonly property bool up: room < ke.height - 1
        readonly property real gap: up ? 14 * Theme.pt : 24 * ke.u
        readonly property real fit: card.height > 0 ? Math.min(1, (room - gap - (up ? Math.max(gap, Theme.safeTop + 6 * Theme.pt) : gap)) / card.height) : 1
        readonly property real lift: up ? ke.height / 2 + card.height * fit / 2 + gap - room : 0
        transform: [
            Scale { origin.x: sheet.width / 2; origin.y: sheet.height / 2; xScale: sheet.fit; yScale: sheet.fit },
            Translate { y: (1 - ke.reveal) * 280 * ke.u - sheet.lift }
        ]
    Glass {
        id: card
        anchors.verticalCenter: parent.verticalCenter
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: ke.phoneSide ? -(40 + 440) * ke.u / 2 : 0
        Behavior on anchors.horizontalCenterOffset { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
        // the content as wide as the keyboard (the same size everywhere)
        width: (Theme.keyboardW + 2 * 48) * ke.u
        height: col.height + 2 * 48 * ke.u
        Resize on height {}
        radius: 56 * ke.u
        kind: "panel"
    }
    Column {
        id: col
        anchors { horizontalCenter: card.horizontalCenter; top: card.top; topMargin: 48 * ke.u }
        width: card.width - 2 * 48 * ke.u
        spacing: 22 * ke.u
        Rectangle {
            visible: ke.symbol !== "" && !(Theme.short && !Theme.upright)
            anchors.horizontalCenter: parent.horizontalCenter
            width: 88 * ke.u; height: width; radius: width / 2
            color: Qt.rgba(1, 1, 1, 0.12)
            Symbol { anchors.centerIn: parent; width: 46 * ke.u; height: width; name: ke.symbol; color: Theme.fg }
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: ke.title
            color: Theme.fg
            font { family: Theme.display; pixelSize: Theme.fs(40 * ke.u); weight: Font.Bold }
        }
        // where to get it; what came back when it didn't work takes its place, so the card doesn't jump
        Text {
            id: statusLine
            width: parent.width
            visible: text !== ""
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            // a phone's keyboard leaves little room: the hint gives up lines before everything shrinks
            maximumLineCount: ime.on ? 2 : 100
            elide: Text.ElideRight
            readonly property bool said: ke.status !== "" && !ke.busy
            Appear { target: statusLine; key: statusLine.text }
            text: said ? ke.status : ke.hint
            color: !said ? Theme.fg2 : ke.ok ? "#30D158" : "#FF9F0A"
            font { family: Theme.text; pixelSize: Theme.fs(24 * ke.u); weight: said ? Font.Medium : Font.Normal }
        }
        Rectangle {
            width: parent.width
            height: 64 * ke.u
            radius: height / 2
            color: Qt.rgba(1, 1, 1, 0.1)
            border.width: 1 * ke.u
            border.color: Qt.rgba(1, 1, 1, 0.14)
            FieldText {
                anchors { left: parent.left; right: tail.visible ? tail.left : parent.right; leftMargin: 28 * ke.u; rightMargin: (tail.visible ? 14 : 28) * ke.u; verticalCenter: parent.verticalCenter }
                placeholder: ke.placeholder
                secret: ke.secret
                text: ime.on ? ime.displayText : ke.text
                active: ke.isOpen && (!ime.on || ime.activeFocus)
                size: 26 * ke.u
            }
            ImeInput {
                id: ime
                on: ke.mode === "ime"
                value: ke.text
                maximumLength: 4096
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText | (ke.secret ? Qt.ImhSensitiveData : 0)
                onEdited: function (t) { ke.text = t; ke.status = "" }
                onDone: ke.submit()
            }
            // a finger on the field asks for the phone's keyboard, whatever was up
            Pointer { okKey: false; takesFocus: false; cursorShape: Qt.IBeamCursor; onTapped: { if (Theme.touch) ke.mode = "ime"; else if (InputMode.pcFinger) ke.mode = "osk"; if (ime.on) ime.open(); else keys.forceActiveFocus() } }
            // keys are long, pasting is how they arrive; something in it: this clears it
            Rectangle {
                id: tail
                readonly property bool empty: ke.text === ""
                visible: ke.mode !== "osk" && !ke.busy
                anchors { right: parent.right; rightMargin: 8 * ke.u; verticalCenter: parent.verticalCenter }
                height: 48 * ke.u; radius: height / 2
                width: empty ? pasteText.implicitWidth + 40 * ke.u : height
                color: Qt.rgba(1, 1, 1, tailPt.down || Theme.hover(tailPt) ? 0.32 : 0.18)
                Text {
                    id: pasteText
                    visible: tail.empty
                    anchors.centerIn: parent
                    text: qsTr("Paste")
                    color: Theme.fg
                    font { family: Theme.text; pixelSize: Theme.fs(22 * ke.u); weight: Font.DemiBold }
                }
                Symbol { visible: !tail.empty; anchors.centerIn: parent; width: 26 * ke.u; height: width; weight: 2.6; name: "xmark"; color: Theme.fg }
                Pointer { id: tailPt; okKey: false; takesFocus: false; onTapped: { ke.text = tail.empty ? Desktop.paste().trim() : ""; ke.status = "" } }
            }
        }
        FocusScope {
            id: keys
            // real keyboards type here: the input bindings leave it alone
            readonly property bool typing: true
            property bool typed: false
            width: parent.width
            height: ke.mode === "osk" ? kb.height : 0
            visible: !ime.on
            focus: true
            onActiveFocusChanged: if (!activeFocus) typed = false
            Keys.onPressed: function (e) {
                var map = {}
                map[Qt.Key_Up] = "UP"; map[Qt.Key_Down] = "DOWN"; map[Qt.Key_Left] = "LEFT"; map[Qt.Key_Right] = "RIGHT"
                if (map[e.key]) { if (ke.mode === "osk") kb.key(map[e.key]); e.accepted = true; return }
                // a real keyboard's enter submits once it typed or pasted here (always without the glass
                // keyboard); a remote's ok (posted, a d-pad centre, or a usb remote that never types) presses the focused key
                if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (ke.mode !== "osk" || Input.realKey() && typed)) { ke.submit(); e.accepted = true; return }
                if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { kb.key("OK"); e.accepted = true; return }
                if (e.key === Qt.Key_Backspace) { ke.text = ke.text.slice(0, -1); ke.status = ""; e.accepted = true; return }
                if (e.key === Qt.Key_V && (e.modifiers & Qt.ControlModifier)) { ke.text += Desktop.paste(); ke.status = ""; typed = true; e.accepted = true; return }
                if (e.text && e.text.length === 1 && e.text >= " " && !(e.modifiers & Qt.ControlModifier)) { ke.text += e.text; ke.status = ""; typed = true; e.accepted = true }
            }
            Keyboard {
                id: kb
                visible: ke.mode === "osk"
                width: parent.width
                u: ke.u / 2
                enterLabel: qsTr("done")
                active: keys.activeFocus
                onPointed: keys.forceActiveFocus()
                onTyped: function (t) { if (ke.text.length < 4096) { ke.text += t; ke.status = "" } }
                onSpecial: function (n) {
                    if (n === "backspace") ke.text = ke.text.slice(0, -1)
                    else if (n === "clear") ke.text = ""
                    else if (n === "enter") ke.submit()
                    ke.status = ke.busy ? ke.status : ""
                }
            }
        }
        // the phone's keyboard and the mouse have no done of ours
        GlassButton {
            visible: ke.mode !== "osk"
            width: parent.width
            swell: 0.02
            readonly property bool can: ke.allowEmpty || ke.text.trim() !== ""
            opacity: can ? 1 : 0.4
            Behavior on opacity { NumberAnimation { duration: 180 } }
            text: qsTr("Done")
            primary: true
            pointerFocus: false
            loading: ke.busy
            onClicked: ke.submit()
        }
        Row {
            id: phoneRow
            visible: ke.phoneOn && !ke.phoneSide
            width: parent.width
            spacing: 24 * ke.u
            Rectangle {
                width: 170 * ke.u; height: width
                radius: 14 * ke.u
                color: "white"
                Image {
                    anchors { fill: parent; margins: 6 * ke.u }
                    source: ke.phoneSvg ? "data:image/svg+xml;base64," + Qt.btoa(ke.phoneSvg) : ""
                    sourceSize { width: width; height: height }
                    smooth: false
                }
            }
            Text {
                width: parent.width - 170 * ke.u - phoneRow.spacing
                anchors.verticalCenter: parent.verticalCenter
                wrapMode: Text.Wrap
                text: qsTr("Or type it on your phone: scan the code, or open %1").arg(ke.phoneAddress.replace("/", "\u200B/"))
                color: Theme.fg2
                font { family: Theme.text; pixelSize: Theme.fs(22 * ke.u) }
            }
        }
        Text {
            visible: !ime.on
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: ke.mode === "osk" ? qsTr("A real keyboard works too, and Ctrl+V pastes. Back closes this.")
                                    : qsTr("Ctrl+V pastes, Enter is done, Esc closes this.")
            color: Theme.fg3
            font { family: Theme.text; pixelSize: Theme.fs(22 * ke.u) }
        }
    }
    // the phone's way in: a code big enough to read from the sofa (about a quarter of the screen's height)
    Glass {
        id: phonePanel
        anchors { left: card.right; leftMargin: 40 * ke.u; verticalCenter: card.verticalCenter }
        width: 440 * ke.u
        height: pcol.height + 2 * 40 * ke.u
        radius: 56 * ke.u
        kind: "panel"
        opacity: ke.phoneSide ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 260 } }
        Column {
            id: pcol
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 40 * ke.u }
            width: parent.width - 2 * 40 * ke.u
            spacing: 22 * ke.u
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: qsTr("Or type it on your phone")
                color: Theme.fg
                font { family: Theme.display; pixelSize: Theme.fs(30 * ke.u); weight: Font.Bold }
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 300 * ke.u; height: width
                radius: 22 * ke.u
                color: "white"
                Image {
                    anchors { fill: parent; margins: 8 * ke.u }
                    // keeps the last code while it fades out
                    property string svg: ""
                    readonly property string now: ke.phoneSvg
                    onNowChanged: if (now) svg = now
                    source: svg ? "data:image/svg+xml;base64," + Qt.btoa(svg) : ""
                    sourceSize { width: width; height: height }
                    smooth: false
                }
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: qsTr("Scan it with the camera, or open")
                color: Theme.fg2
                font { family: Theme.text; pixelSize: Theme.fs(22 * ke.u) }
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                // too long for a line (an ipv6 home): it breaks before the code, never inside it
                text: ke.phoneAddress.replace("/", "\u200B/")
                color: Theme.fg
                font { family: Theme.text; pixelSize: Theme.fs(24 * ke.u); weight: Font.DemiBold }
            }
        }
    }
    }
}
