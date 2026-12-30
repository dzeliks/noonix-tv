import QtQuick
import QtQuick.Effects

// a new profile (or an edit of one): a name on the search keyboard and a look: one of the
// colours or a picture from the avatars folder (~/.local/share/noonix-tv/avatars; android: + picks
// one from the phone's gallery into it)
FocusScope {
    id: pa
    readonly property real u: Theme.u
    // real keyboards type here wherever the focus is: the input bindings leave it alone
    readonly property bool typing: true
    property string name: ""
    property int editId: 0
    property var taken: []
    property var files: []
    property string dir: ""
    property string fullDir: ""
    // android: the last look is "+", a picture from the gallery
    readonly property bool canPick: Theme.android && Input.canPickPicture()
    property int choice: 0
    property int pointedLook: -1           // under the mouse: a click picks it, hovering only shows it
    readonly property var colours: ["green", "pink", "blue", "orange", "purple"]
    readonly property var choices: colours.concat(files).concat(canPick ? ["+"] : [])
    readonly property bool picking: choices[choice] === "+"
    readonly property bool pictured: choice >= colours.length && !picking
    readonly property string colour: choice < colours.length ? colours[choice] : lastColour
    readonly property string avatar: pictured ? choices[choice] : ""
    property string lastColour: "green"
    onChoiceChanged: if (choice < colours.length) lastColour = colours[choice]
    readonly property bool hasPicked: files.some(function (f) { return /[\/]picture-[^\/]+$/.test(f) })
    function pick() { Input.pickPicture(fullDir) }
    // held: a picture picked on this phone goes again
    function unpick(i) {
        var f = choices[i]
        if (i < colours.length || !/[\/]picture-[^\/]+$/.test(f)) return
        var was = pa.choice
        Api.call("profiles.removeAvatar", { file: f }, function (ok, d) {
            if (!ok) return
            pa.pointedLook = -1
            pa.files = d.files || []
            pa.choice = was === i ? Math.max(0, pa.colours.indexOf(pa.lastColour)) : was > i ? was - 1 : was
        })
    }
    Connections {
        target: Input
        enabled: pa.visible
        function onPicturePicked(path) {
            if (path) pa.loadFiles(function () { var i = pa.files.indexOf(path); if (i >= 0) pa.choice = pa.colours.length + i })
        }
    }
    signal done(var profile)
    signal cancel()
    // what the card's glass shows through (the picker when it's open over it)
    property variant backdrop: win.glassTex(pa)
    property variant frost: win.glassFrost(pa)
    visible: false
    function loadFiles(then) {
        Api.call("profiles.avatars", {}, function (ok, d) {
            pa.files = ok ? d.files || [] : []
            pa.fullDir = ok ? d.dir || "" : ""
            pa.dir = ok ? (d.dir || "").replace(/^\/home\/[^\/]+/, "~") : ""
            if (then) then()
        })
    }
    // how the name is typed, picked as it opens (InputMode): the glass keyboard, a real keyboard with
    // the mouse (a create button), or the phone's keyboard. a remote or pad taking over brings the glass one
    property string mode: "osk"
    readonly property bool remoteNow: InputMode.remote
    onRemoteNowChanged: if (remoteNow && visible && mode !== "osk") {
        if (mode === "ime") Qt.inputMethod.hide()
        mode = "osk"
        keys.forceActiveFocus()
        Input.swallowKey()
    }
    // names start with a capital, like on a phone
    onNameChanged: kb.shift = name === ""
    // it springs up as one, already at its place: with the phone's keyboard that's over where it'll be
    // (as high as it was last time), both come up together. a height that turns out other only eases it there
    property real shownK: 0
    property bool settled: false
    property bool coming: false
    readonly property bool upright: height > width
    readonly property bool side: Desktop.phone && !upright && mode === "ime"
    readonly property real floorY: {
        var y = pa.mapFromItem(null, 0, ime.keyboardTop).y
        return ime.docked ? Math.min(height, y) : coming ? height * (1 - (upright ? Theme.keysUp : Theme.keysSide)) : height
    }
    onFloorYChanged: if (visible && ime.docked && height > 0 && !docked.running) docked.restart()
    Timer {
        id: docked
        interval: 300
        onTriggered: {
            if (!ime.docked) return
            pa.coming = false
            var k = 1 - pa.floorY / pa.height
            if (pa.upright) Theme.keysUp = k; else Theme.keysSide = k
        }
    }
    // a real keyboard is connected: none comes up
    Timer { id: noKeys; interval: 1200; onTriggered: pa.coming = false }
    function appear() {
        rise.stop(); shownK = 0; settled = false
        coming = ime.on && Theme.touch
        visible = true; keys.forceActiveFocus()
        // laid out first: its first frame is the long one
        firstFrame.restart()
    }
    Timer {
        id: firstFrame
        interval: 34
        onTriggered: { pa.settled = true; rise.start(); if (ime.on) { ime.open(); noKeys.restart() } }
    }
    NumberAnimation { id: rise; target: pa; property: "shownK"; to: 1; duration: 380; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
    function open(used) {
        taken = used || []; name = ""; editId = 0; kb.shift = true
        var free = 0
        while (free < colours.length && taken.indexOf(colours[free]) >= 0) ++free
        choice = free < colours.length ? free : taken.length % colours.length
        loadFiles()
        mode = InputMode.pick()
        appear()
    }
    function openEdit(p) {
        taken = []; name = p.name; editId = p.id
        choice = Math.max(0, colours.indexOf(p.color))
        loadFiles(function () { var i = pa.files.indexOf(p.avatar || ""); if (i >= 0) pa.choice = pa.colours.length + i })
        mode = InputMode.pick()
        appear()
    }
    function create() {
        var n = name.trim()
        if (!n) return
        var p = { name: n, color: colour, avatar: avatar }
        if (editId) {
            Api.call("profiles.update", Object.assign({ id: editId }, p), function (ok) {
                if (ok) pa.done(Object.assign({ id: pa.editId }, p))
            })
            return
        }
        Api.call("profiles.add", p, function (ok, d) {
            if (ok) pa.done(Object.assign({ id: d.id }, p))
        })
    }
    Keys.onEscapePressed: cancel()
    function add(t) { if (name.length < 20) name += t }

    // what's under it steps back: names and words stuck out sharp beside the card
    Rectangle { anchors.fill: parent; color: "black"; opacity: 0.55 * Math.min(1, pa.shownK) }
    // a click beside the card keeps what's typed (back still cancels)
    Shield { onOutside: pa.name.trim() ? pa.create() : pa.cancel() }
    component Face: Item {
        id: face
        property real size: 150 * pa.u
        width: size; height: size
        readonly property string look: pa.colour + pa.avatar
        onLookChanged: if (pa.shownK === 1) pop.restart()
        SequentialAnimation {
            id: pop
            NumberAnimation { target: circle; property: "scale"; from: 0.88; to: 1; duration: 300; easing.type: Easing.OutBack; easing.overshoot: 2.2 }
        }
        RectangularShadow { anchors.fill: circle; radius: circle.radius; offset.y: 12 * pa.u; blur: 40 * pa.u; color: Qt.rgba(0, 0, 0, 0.35) }
        Avatar {
            id: circle
            size: face.size
            colour: pa.colour
            image: pa.avatar
            letter: pa.name.trim().charAt(0).toUpperCase()
            scale: facePt.down ? 0.95 : 1
        }
        // a tap on it: a picture from the gallery
        Rectangle {
            visible: pa.canPick && Theme.touch
            anchors { right: parent.right; bottom: parent.bottom; margins: -4 * pa.u }
            width: 50 * pa.u; height: width; radius: width / 2
            color: "white"
            Symbol { anchors.centerIn: parent; width: 28 * pa.u; height: width; name: "camera"; color: Theme.focusFg }
        }
        Pointer { id: facePt; enabled: pa.canPick; okKey: false; takesFocus: false; onTapped: pa.pick() }
    }
    Item {
    id: body
    width: card.width; height: card.height
    x: (pa.width - width) / 2
    // over a phone's keyboard, as small as it has to be there
    readonly property bool up: pa.floorY < pa.height - 1
    readonly property real gap: 14 * Theme.pt
    readonly property real room: up ? pa.floorY - gap - Math.max(gap, Theme.safeTop + 6 * Theme.pt) : pa.floorY - 48 * pa.u
    readonly property real fit: Math.min(1, room / Math.max(1, height))
    // right on top of the keyboard, the button under the thumb; without one in the middle
    readonly property real restY: up ? pa.floorY - gap - height * (1 + fit) / 2 : (pa.floorY - height) / 2
    y: restY + (1 - pa.shownK) * 46 * pa.u
    Behavior on y { enabled: pa.settled && pa.shownK === 1; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    scale: fit * (0.9 + 0.1 * pa.shownK)
    opacity: Math.min(1, pa.shownK * 1.6)
    Glass {
        id: card
        // the content as wide as the keyboard (the same size everywhere)
        width: (Theme.keyboardW + 2 * 48 + (pa.side ? 190 + 56 : 0)) * pa.u
        height: Math.max(col.height, pa.side ? faceCol.height : 0) + 2 * 48 * pa.u
        Resize on height {}
        radius: 56 * pa.u
        kind: "panel"
        dim: Theme.veil
        backdrop: pa.backdrop
        frostTex: pa.frost
    }
    // a phone on its side with its keyboard up: the face beside the rest, there's no height for both
    Column {
        id: faceCol
        visible: pa.side
        anchors { left: card.left; leftMargin: 48 * pa.u; verticalCenter: card.verticalCenter }
        width: 190 * pa.u
        spacing: 22 * pa.u
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: pa.editId ? qsTr("Edit Profile") : qsTr("New Profile")
            color: Theme.fg
            font { family: Theme.display; pixelSize: Theme.fs(34 * pa.u); weight: Font.Bold }
        }
        Face { size: 190 * pa.u }
    }
    Column {
        id: col
        anchors { right: card.right; rightMargin: 48 * pa.u; top: card.top; topMargin: 48 * pa.u }
        width: Theme.keyboardW * pa.u
        spacing: (pa.side ? 22 : 26) * pa.u
        Text {
            visible: !pa.side
            anchors.horizontalCenter: parent.horizontalCenter
            text: pa.editId ? qsTr("Edit Profile") : qsTr("New Profile")
            color: Theme.fg
            font { family: Theme.display; pixelSize: Theme.fs(40 * pa.u); weight: Font.Bold }
        }
        Face { visible: !pa.side; size: (Theme.touch && pa.upright ? 200 : 150) * pa.u; anchors.horizontalCenter: parent.horizontalCenter }
        // the looks: colours, then the pictures
        ListWheel { view: looks; across: true }
        ListView {
            id: looks
            width: Math.min(parent.width, count * (72 + 18) * pa.u - 18 * pa.u + 2 * 10 * pa.u)
            leftMargin: 10 * pa.u
            rightMargin: 10 * pa.u
            anchors.horizontalCenter: parent.horizontalCenter
            height: 92 * pa.u
            orientation: ListView.Horizontal
            spacing: 18 * pa.u
            clip: true
            model: pa.choices
            currentIndex: pa.choice
            // the pictures loading start the list over at its first
            onModelChanged: currentIndex = Qt.binding(function () { return pa.choice })
            highlightRangeMode: Input.pointing ? ListView.NoHighlightRange : ListView.ApplyRange
            preferredHighlightBegin: width / 2 - 36 * pa.u
            preferredHighlightEnd: width / 2 + 36 * pa.u
            highlightMoveDuration: 220
            highlightMoveVelocity: -1
            // the ring goes from one look to the next
            Rectangle {
                parent: looks.contentItem
                readonly property Item on: looks.currentItem
                visible: !!on
                x: on ? on.x + (on.width - width) / 2 : 0
                y: (looks.height - height) / 2
                width: 80 * pa.u; height: width; radius: width / 2
                color: "transparent"
                border { width: 4 * pa.u; color: "white" }
                opacity: looks.activeFocus || Theme.touch ? 1 : 0.6
                Behavior on x { enabled: pa.shownK === 1; NumberAnimation { duration: 260; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
            }
            delegate: Item {
                required property var modelData
                required property int index
                readonly property bool foc: index === pa.choice && looks.activeFocus
                readonly property bool pointed: index === pa.pointedLook
                width: 72 * pa.u; height: looks.height
                Avatar {
                    visible: modelData !== "+"
                    // no pixel snapping: the ring round it is centred the same way (windows' sizes are fractional)
                    anchors.centerIn: parent
                    anchors.alignWhenCentered: false
                    size: 64 * pa.u
                    colour: index < pa.colours.length ? modelData : pa.lastColour
                    image: index < pa.colours.length || modelData === "+" ? "" : modelData
                    letter: ""
                    scale: parent.foc || parent.pointed ? 1.14 : index === pa.choice ? 0.92 : 1
                    Behavior on scale { NumberAnimation { duration: 140 } }
                }
                // a picture from the gallery
                Rectangle {
                    visible: modelData === "+"
                    anchors.centerIn: parent
                    anchors.alignWhenCentered: false
                    width: 64 * pa.u; height: width; radius: width / 2
                    color: Qt.rgba(1, 1, 1, 0.12)
                    scale: parent.foc || parent.pointed ? 1.14 : 1
                    Behavior on scale { NumberAnimation { duration: 140 } }
                    Text {
                        anchors.centerIn: parent
                        text: "+"
                        color: Theme.fg
                        font { family: Theme.text; pixelSize: Theme.fs(40 * pa.u); weight: Font.Medium }
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    anchors.alignWhenCentered: false
                    width: 80 * pa.u; height: width; radius: width / 2
                    color: "transparent"
                    border.width: 4 * pa.u
                    border.color: "white"
                    visible: parent.pointed && index !== pa.choice
                    opacity: 0.3
                }
                Pointer {
                    okKey: false
                    takesFocus: false
                    menuOnHold: pa.canPick && /[\/]picture-[^\/]+$/.test(modelData)
                    holdMenuKey: false
                    onHeld: pa.unpick(index)
                    onContainsMouseChanged: pa.pointedLook = containsMouse ? index : pa.pointedLook === index ? -1 : pa.pointedLook
                    onTapped: {
                        if (modelData === "+") { pa.pick(); return }
                        pa.choice = index; keys.forceActiveFocus()
                    }
                }
            }
            Keys.onMenuPressed: pa.unpick(pa.choice)
            Keys.onLeftPressed: pa.choice = Math.max(0, pa.choice - 1)
            Keys.onRightPressed: pa.choice = Math.min(pa.choices.length - 1, pa.choice + 1)
            Keys.onDownPressed: keys.forceActiveFocus()
            Keys.onReturnPressed: pa.picking ? pa.pick() : keys.forceActiveFocus()
            Keys.onEnterPressed: pa.picking ? pa.pick() : keys.forceActiveFocus()
            // letters on the way: back to the name
            Keys.onPressed: function (e) {
                if (e.key === Qt.Key_Backspace) { pa.name = pa.name.slice(0, -1); e.accepted = true; return }
                if (e.text && e.text.length === 1 && e.text >= " " && !(e.modifiers & Qt.ControlModifier)) {
                    pa.add(e.text); keys.typed = true; keys.forceActiveFocus(); e.accepted = true
                }
            }
        }
        Text {
            visible: !pa.side && text !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            // android: the folder is the app's own, nothing else can put files there
            text: Theme.android ? (pa.canPick ? Theme.say(qsTr("Up to pick a colour, or + for a picture."), pa.hasPicked ? qsTr("Hold a picture to remove it") : "", qsTr("Click a colour above, or + for a picture."))
                                              : Theme.say(qsTr("Up to pick a colour."), "", qsTr("Click a colour above.")))
                : Theme.say(qsTr("Up to pick a colour or a picture. Pictures: PNG or JPG files in %1"), "", qsTr("Click a colour or a picture above. Pictures: PNG or JPG files in %1")).arg(pa.dir)
            color: Theme.fg3
            font { family: Theme.text; pixelSize: Theme.fs(22 * pa.u) }
        }
        Rectangle {
            width: parent.width
            height: 64 * pa.u
            radius: height / 2
            color: Qt.rgba(1, 1, 1, 0.1)
            border.width: 1 * pa.u
            border.color: Qt.rgba(1, 1, 1, 0.14)
            FieldText {
                anchors { left: parent.left; right: parent.right; margins: 28 * pa.u; verticalCenter: parent.verticalCenter }
                text: ime.on ? ime.displayText : pa.name
                placeholder: qsTr("Name")
                active: pa.visible && (!ime.on || ime.activeFocus)
                size: 28 * pa.u
            }
            ImeInput {
                id: ime
                on: pa.mode === "ime"
                value: pa.name
                maximumLength: 20
                inputMethodHints: Qt.ImhNone
                onEdited: function (t) { pa.name = t }
                onDone: pa.create()
            }
            // a finger on the field asks for the phone's keyboard, whatever was up
            Pointer { okKey: false; takesFocus: false; cursorShape: Qt.IBeamCursor; onTapped: { if (Theme.touch) pa.mode = "ime"; else if (InputMode.pcFinger) pa.mode = "osk"; if (ime.on) ime.open(); else keys.forceActiveFocus() } }
        }
        // the phone's keyboard and the mouse have no done of ours (a click beside the card does the same)
        GlassButton {
            visible: pa.mode !== "osk"
            anchors.horizontalCenter: parent.horizontalCenter
            width: Theme.touch ? parent.width : implicitWidth
            swell: Theme.touch ? 0.02 : 0.08
            opacity: pa.name.trim() ? 1 : 0.4
            Behavior on opacity { NumberAnimation { duration: 180 } }
            text: pa.editId ? qsTr("Save") : qsTr("Create")
            primary: true
            pointerFocus: false
            onClicked: pa.create()
        }
        FocusScope {
            id: keys
            // letters came from a real keyboard: its enter is done (a remote's ok presses the focused key)
            property bool typed: false
            width: parent.width
            height: pa.mode === "osk" ? kb.height : 0
            visible: !ime.on
            focus: true
            onActiveFocusChanged: if (!activeFocus) typed = false
            Keys.onPressed: function (e) {
                var map = {}
                map[Qt.Key_Up] = "UP"; map[Qt.Key_Down] = "DOWN"; map[Qt.Key_Left] = "LEFT"; map[Qt.Key_Right] = "RIGHT"
                if (map[e.key] && pa.mode !== "osk") { if (e.key === Qt.Key_Up) looks.forceActiveFocus(); e.accepted = true; return }
                if (map[e.key]) { kb.key(map[e.key]); e.accepted = true; return }
                if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                    if (pa.mode !== "osk" || typed && Input.realKey()) pa.create(); else kb.key("OK")
                    e.accepted = true; return
                }
                if (e.key === Qt.Key_Backspace) { pa.name = pa.name.slice(0, -1); e.accepted = true; return }
                if (e.text && e.text.length === 1 && e.text >= " " && !(e.modifiers & Qt.ControlModifier)) { pa.add(e.text); typed = true; e.accepted = true }
            }
            Keyboard {
                id: kb
                visible: pa.mode === "osk"
                width: parent.width
                u: pa.u / 2
                enterLabel: qsTr("done")
                active: keys.activeFocus
                onPointed: keys.forceActiveFocus()
                onLeave: function (dir) { if (dir === "up") looks.forceActiveFocus() }
                onTyped: function (t) { pa.add(t) }
                onSpecial: function (n) {
                    if (n === "backspace") pa.name = pa.name.slice(0, -1)
                    else if (n === "clear") pa.name = ""
                    else if (n === "enter") pa.create()
                }
            }
        }
    }
    }
}
