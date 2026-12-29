import QtQuick

// what's new in this version: the release notes in the app. once by itself after an update, and from
// settings › about any time
FocusScope {
    id: wn
    readonly property real u: Theme.u
    property string version: ""
    property var blocks: []
    property string error: ""
    property bool busy: false
    // they come up by themselves after an update
    property bool auto: true
    readonly property real pad: (Theme.upright ? 44 : 60) * u
    // open (visible: on its way out too)
    property bool up: false
    signal closed()
    signal autoSet()
    visible: opacity > 0
    opacity: 0
    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    function show(d) {
        version = d.version || ""; blocks = d.blocks || []; error = ""; busy = false
        flick.contentY = 0
        Api.call("settings.app", {}, function (ok, d) { if (ok) wn.auto = d.notes_auto !== false })
        up = true
        opacity = 1
        closeBtn.forceActiveFocus()
    }
    // from settings: fetched now (offline: what was kept, or a line saying why)
    function open() {
        blocks = []; error = ""; busy = true; version = ""
        flick.contentY = 0
        Api.call("settings.app", {}, function (ok, d) { if (ok) wn.auto = d.notes_auto !== false })
        up = true
        opacity = 1
        closeBtn.forceActiveFocus()
        Api.call("update.notes", {}, function (ok, d) {
            wn.busy = false
            if (ok) { wn.version = d.version; wn.blocks = d.blocks || [] }
            else wn.error = qsTranslate("core", String(d))
        })
    }
    function close() {
        if (!up) return
        up = false
        opacity = 0
        Api.call("update.notesSeen", {})
        closed()
    }
    // never after an update again, or do (settings › about has the same switch)
    function never() {
        auto = !auto
        Api.call("settings.setApp", { key: "notes_auto", value: auto }, function () { wn.autoSet() })
        close()
    }
    function scroll(d) { flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, flick.contentY + d)) }
    function wheelScroll(w) { glide.scroll(w) }
    PageWheel { id: glide; view: flick }
    Keys.onEscapePressed: close()
    Keys.onBackPressed: close()
    Keys.onUpPressed: scroll(-160 * u)
    Keys.onDownPressed: scroll(160 * u)

    Rectangle { anchors.fill: parent; color: "black"; opacity: 0.5 }
    Shield { onOutside: wn.close() }

    Item {
        id: card
        anchors.centerIn: parent
        width: Theme.upright ? wn.width - 40 * Theme.pt : Math.min(1000 * wn.u, wn.width - 2 * Theme.margin)
        height: Math.min(wn.height * (Theme.upright ? 0.74 : 0.86), head.height + wn.pad + 4 * wn.u + flick.contentHeight + 10 * wn.u + buttons.height + wn.pad)
        scale: wn.opacity > 0.5 ? 1 : 0.96
        Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Glass { anchors.fill: parent; kind: "panel"; radius: 52 * wn.u }
        // long text over whatever page is behind: more under it than a menu's glass
        Rectangle { anchors { fill: parent; margins: 1 } radius: 52 * wn.u; color: Theme.duskEnd; opacity: 0.84 }
        MouseArea { anchors.fill: parent }
        Text {
            id: head
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: wn.pad }
            text: wn.version ? qsTr("What's new in %1").arg(wn.version) : qsTr("What's new")
            color: Theme.fg
            elide: Text.ElideRight
            font { family: Theme.display; pixelSize: Theme.fs(46 * wn.u); weight: Font.Bold }
        }
        Flickable {
            id: flick
            // as wide as the card, its text in line with the title
            anchors { left: parent.left; right: parent.right; top: head.bottom; topMargin: 4 * wn.u; bottom: buttons.top; bottomMargin: 10 * wn.u }
            contentWidth: width
            contentHeight: notes.height + 40 * wn.u
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Behavior on contentY { enabled: !flick.moving && !glide.running; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Column {
                id: notes
                x: wn.pad; y: 20 * wn.u
                width: flick.width - 2 * wn.pad
                spacing: 14 * wn.u
                Spinner { visible: wn.busy; running: wn.busy && wn.visible; width: 44 * wn.u; height: width }
                Text {
                    visible: wn.error !== ""
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: wn.error
                    color: Theme.fg2
                    font { family: Theme.text; pixelSize: Theme.fs(26 * wn.u) }
                }
                Repeater {
                    model: wn.blocks
                    delegate: Text {
                        required property var modelData
                        required property int index
                        width: notes.width
                        wrapMode: Text.WordWrap
                        topPadding: modelData.k === "h" && index > 0 ? 18 * wn.u : 0
                        leftPadding: modelData.k === "li" ? 30 * wn.u : 0
                        textFormat: Text.StyledText
                        text: modelData.k === "li" ? (modelData.head ? "<b>" + Theme.escapeHtml(modelData.head) + "</b> " : "") + Theme.escapeHtml(modelData.t)
                                                   : Theme.escapeHtml(modelData.t)
                        color: modelData.k === "h" ? Theme.fg : modelData.k === "p" ? Theme.fg : Theme.fg2
                        lineHeight: 1.12
                        font { family: modelData.k === "h" ? Theme.display : Theme.text; pixelSize: Theme.fs((modelData.k === "h" ? 30 : 25) * wn.u)
                               weight: modelData.k === "h" ? Font.Bold : Font.Normal }
                        Text {
                            visible: modelData.k === "li"
                            text: "•"
                            x: 6 * wn.u
                            color: Theme.fg2
                            font: parent.font
                        }
                    }
                }
            }
        }
        MoreBelow { view: flick }
        MoreBelow { view: flick; above: true }
        Row {
            id: buttons
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: wn.pad }
            spacing: 20 * wn.u
            GlassButton {
                id: closeBtn
                u: wn.u
                primary: true
                text: qsTr("Close")
                Keys.onRightPressed: neverBtn.forceActiveFocus()
                onClicked: wn.close()
            }
            GlassButton {
                id: neverBtn
                u: wn.u
                text: wn.auto ? qsTr("Never show") : qsTr("Show after updates")
                Keys.onLeftPressed: closeBtn.forceActiveFocus()
                onClicked: wn.never()
            }
        }
    }
}
