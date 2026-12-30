import QtQuick

// a yes / no question over everything: a card with its picture, the title, what happens, and the two
// buttons under it as wide as it is. cancel has the focus, so a stray ok or back is harmless
FocusScope {
    id: cf
    readonly property real u: Theme.u
    property string title: ""
    property string detail: ""
    property string symbol: ""           // over the title ("" none)
    property string okText: ""
    property string noText: ""
    property bool suggestYes: false      // a finger sees that one white (the keys start on cancel either way)
    property var onYes: null
    property var onNo: null              // cancel, back or a click outside
    property int choice: 1               // 0 yes, 1 cancel
    signal closed()
    property bool up: false              // open (visible: on its way out too)
    visible: opacity > 0
    opacity: 0
    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    function open(o) {
        title = o.title || ""; detail = o.detail || ""; symbol = o.symbol || ""; suggestYes = !!o.suggestYes; okText = o.ok || ""; noText = o.cancel || qsTr("Cancel"); onYes = o.yes || null; onNo = o.no || null
        choice = 1
        up = true
        opacity = 1
        forceActiveFocus()
    }
    function close() { var n = onNo; onNo = null; up = false; opacity = 0; closed(); if (n) n() }
    function yes() { var f = onYes; onYes = null; onNo = null; close(); if (f) f() }

    Glass { anchors.fill: parent; kind: "panel"; radius: 0; refraction: 0; dim: Theme.veil }
    Shield { onOutside: cf.close() }

    Glass {
        id: card
        anchors.centerIn: parent
        width: Theme.fit(820)
        height: col.height + 2 * pad
        readonly property real pad: (Theme.short ? 40 : 56) * cf.u
        radius: 56 * cf.u
        kind: "panel"
        scale: cf.opacity > 0.5 ? 1 : 0.96
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    }
    Column {
        id: col
        anchors { horizontalCenter: card.horizontalCenter; top: card.top; topMargin: card.pad }
        width: card.width - 2 * card.pad
        scale: card.scale
        Rectangle {
            visible: cf.symbol !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            width: 88 * cf.u; height: width; radius: width / 2
            color: Qt.rgba(1, 1, 1, 0.12)
            Symbol { anchors.centerIn: parent; width: 46 * cf.u; height: width; name: cf.symbol; color: Theme.fg }
        }
        Item { width: 1; height: 26 * cf.u; visible: cf.symbol !== "" }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: cf.title
            color: Theme.fg
            font { family: Theme.display; pixelSize: Theme.fs(40 * cf.u); weight: Font.Bold }
        }
        Item { width: 1; height: 16 * cf.u; visible: cf.detail !== "" }
        Text {
            visible: cf.detail !== ""
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: cf.detail
            color: Theme.fg2
            lineHeight: 1.15
            font { family: Theme.text; pixelSize: Theme.fs(26 * cf.u) }
        }
        Item { width: 1; height: 44 * cf.u }
        // side by side, or one over the other where they don't fit (the one that's suggested on top)
        Item {
            id: buttons
            readonly property real gap: (cf.stacked ? 16 : 20) * cf.u
            readonly property bool one: cf.okText === ""
            readonly property real bw: cf.stacked || one ? width : (width - gap) / 2
            width: parent.width
            height: cf.stacked && !one ? 2 * okBtn.height + gap : okBtn.height
            TextMetrics { id: okM; text: cf.okText; font { family: Theme.display; pixelSize: Theme.fs(27 * cf.u); weight: Font.DemiBold } }
            TextMetrics { id: noM; text: cf.noText; font: okM.font }
            GlassButton {
                id: okBtn
                // no ok text: a notice with one button
                visible: !buttons.one
                y: cf.stacked && !cf.suggestYes ? height + buttons.gap : 0
                width: buttons.bw
                swell: 0.03
                primary: cf.suggestYes
                text: cf.okText
                focused: cf.activeFocus && cf.choice === 0
                pointerFocus: false
                onPointed: cf.choice = 0
                onClicked: cf.yes()
            }
            GlassButton {
                x: cf.stacked || buttons.one ? 0 : buttons.bw + buttons.gap
                y: cf.stacked && !buttons.one && cf.suggestYes ? height + buttons.gap : 0
                width: buttons.bw
                swell: 0.03
                primary: !cf.suggestYes
                text: cf.noText
                focused: cf.activeFocus && cf.choice === 1
                pointerFocus: false
                onPointed: cf.choice = 1
                onClicked: cf.close()
            }
        }
    }
    readonly property bool stacked: Math.max(okM.advanceWidth, noM.advanceWidth) + 56 * u > (col.width - 20 * u) / 2

    Keys.onLeftPressed: if (okText !== "") choice = 0
    Keys.onRightPressed: choice = 1
    Keys.onDownPressed: if (stacked && okText !== "") choice = suggestYes ? 1 : 0
    Keys.onUpPressed: if (stacked && okText !== "") choice = suggestYes ? 0 : 1
    Keys.onReturnPressed: choice === 0 ? yes() : close()
    Keys.onEnterPressed: choice === 0 ? yes() : close()
    Keys.onEscapePressed: close()
    Keys.onBackPressed: close()
    Keys.onPressed: function (e) { e.accepted = true }
}
