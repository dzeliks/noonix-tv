import QtQuick

// one-time tip on the first play: what "how's this one?" is and how to open it.
// ok = again next launch, don't show again = never
FocusScope {
    id: tip
    readonly property real u: Theme.u
    // a short screen (a phone turned): the same card, closer together, so the buttons stay inside it
    readonly property bool tight: Theme.short
    property int choice: 0               // 0 ok, 1 don't show again
    signal done(bool forever)
    visible: opacity > 0
    opacity: 0
    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    function open() { choice = 0; opacity = 1; forceActiveFocus() }
    function close() { opacity = 0 }
    function pick(forever) { close(); done(forever) }

    Rectangle { anchors.fill: parent; color: "black"; opacity: 0.32 }
    Shield { onOutside: tip.pick(false) }

    Item {
        id: card
        anchors.centerIn: parent
        width: 1040 * tip.u
        height: body.height + (tip.tight ? 76 : 112) * tip.u
        Resize on height {}
        scale: tip.opacity > 0.5 ? 1 : 0.96
        Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Glass { anchors.fill: parent; kind: "panel"; radius: 52 * tip.u }

        Column {
            id: body
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: (tip.tight ? 38 : 56) * tip.u }
            width: parent.width - 120 * tip.u
            spacing: 0

            // the button it's about, as it looks when focused
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: (tip.tight ? 76 : 104) * tip.u; height: width; radius: width / 2
                color: "white"
                Symbol {
                    anchors.centerIn: parent
                    width: parent.width * 0.48; height: width
                    name: "feedback"; weight: 1.8
                    color: Theme.focusFg
                }
            }
            Item { width: 1; height: (tip.tight ? 18 : 30) * tip.u }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("How's this one?")
                color: Theme.fg
                font { family: Theme.display; pixelSize: Theme.fs(46 * tip.u); weight: Font.Bold }
            }
            Item { width: 1; height: (tip.tight ? 14 : 26) * tip.u }
            // the pointer: where to tap or click. keys: the key itself, as the remote, keyboard or pad has it
            TextMetrics { id: hintM; font: hintText.font; text: hintText.text }
            Text {
                id: hintText
                visible: hint.pointed
                anchors.horizontalCenter: parent.horizontalCenter
                // two even lines, not a long one and a stub
                width: hintM.advanceWidth > parent.width && hintM.advanceWidth < 2 * parent.width
                       ? Math.ceil(hintM.advanceWidth / 2) + 40 * tip.u : parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                lineHeight: 1.12
                text: Theme.mouse ? qsTr("Click the ? button while watching to say if the source and subtitles fit.")
                                  : qsTr("Tap the screen while watching, then the ? button, to say if the source and subtitles fit.")
                color: Theme.fg2
                font { family: Theme.text; pixelSize: Theme.fs(27 * tip.u); weight: Font.Medium }
            }
            KeyHint {
                id: hint
                visible: !pointed
                anchors.horizontalCenter: parent.horizontalCenter
                u: tip.u
                key: "MENU"
                label: qsTr("While watching: say if the source and subtitles fit")
                labelSize: 27 * tip.u
                labelColor: Theme.fg2
            }
            Item { width: 1; height: (tip.tight ? 26 : 46) * tip.u }
            // one line in every language: longer words make all four a little smaller, never one of them
            Item {
                width: parent.width; height: chips.implicitHeight * chips.scale
                Row {
                    id: chips
                    anchors.horizontalCenter: parent.horizontalCenter
                    transformOrigin: Item.Top
                    scale: Math.min(1, parent.width / implicitWidth)
                    spacing: 12 * tip.u
                    Repeater {
                        model: [
                            { icon: "checkcircle", label: qsTr("Good match") },
                            { icon: "sync", label: qsTr("Out of sync") },
                            { icon: "subtitles", label: qsTr("Wrong subtitles") },
                            { icon: "film", label: qsTr("Picture or sound") }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            height: 58 * tip.u
                            width: chip.implicitWidth + 40 * tip.u
                            radius: height / 2
                            color: Qt.rgba(1, 1, 1, 0.08)
                            border { width: 1; color: Qt.rgba(1, 1, 1, 0.10) }
                            Row {
                                id: chip
                                anchors.centerIn: parent
                                spacing: 10 * tip.u
                                Symbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 26 * tip.u; height: width
                                    name: modelData.icon; weight: 1.8
                                    color: Theme.fg
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.label
                                    color: Theme.fg
                                    font { family: Theme.text; pixelSize: Theme.fs(21 * tip.u); weight: Font.Medium }
                                }
                            }
                        }
                    }
                }
            }
            Item { width: 1; height: (tip.tight ? 16 : 26) * tip.u }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: qsTr("What works is remembered for the next episodes.\nWhat doesn't gets fixed where you are.")
                color: Theme.fg3
                font { family: Theme.text; pixelSize: Theme.fs(22 * tip.u) }
            }
            // the buttons last, inside the card (beside it, they read as part of the video)
            Item { width: 1; height: (tip.tight ? 28 : 44) * tip.u }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 24 * tip.u
                GlassButton {
                    u: tip.tight ? tip.u * 0.85 : tip.u
                    width: 360 * tip.u
                    text: qsTr("OK")
                    primary: Theme.touch
                    focused: tip.activeFocus && tip.choice === 0
                    pointerFocus: false
                    onPointed: tip.choice = 0
                    onClicked: tip.pick(false)
                }
                GlassButton {
                    u: tip.tight ? tip.u * 0.85 : tip.u
                    width: 360 * tip.u
                    text: qsTr("Don't show again")
                    focused: tip.activeFocus && tip.choice === 1
                    pointerFocus: false
                    onPointed: tip.choice = 1
                    onClicked: tip.pick(true)
                }
            }
        }
    }

    Keys.onLeftPressed: choice = 0
    Keys.onRightPressed: choice = 1
    Keys.onReturnPressed: pick(choice === 1)
    Keys.onEnterPressed: pick(choice === 1)
    Keys.onEscapePressed: pick(false)
    Keys.onBackPressed: pick(false)
    Keys.onPressed: function (e) { e.accepted = true }
}
