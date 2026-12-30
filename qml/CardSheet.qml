import QtQuick

// a sheet over everything, the look of a question (Confirm): the page dark and frosted behind it, a card with its
// picture, the title, a line about it, then what's in it
FocusScope {
    id: cs
    readonly property real u: Theme.u
    property string symbol: ""           // over the title ("" none)
    property string title: ""
    property string detail: ""
    property real wide: 880
    property real topGap: 30             // under the title (and the detail)
    property alias head: headSlot.data   // in the picture's place (a profile's face)
    default property alias content: inner.data
    signal outside()
    visible: opacity > 0
    opacity: 0
    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

    Glass { anchors.fill: parent; kind: "panel"; radius: 0; refraction: 0; dim: Theme.veil }
    Shield { onOutside: cs.outside() }

    Item {
        id: card
        anchors.centerIn: parent
        readonly property bool flat: Theme.short && !Theme.upright
        readonly property real pad: (Theme.short ? 40 : 56) * cs.u
        width: Theme.fit(flat ? Math.max(cs.wide, 1240) : cs.wide)
        height: col.height + 2 * pad
        // a long one on a small screen: smaller, never cut off
        readonly property real room: Math.min(1, (cs.height - Theme.safeTop - Theme.safeBottom - 40 * cs.u) / Math.max(1, height))
        property real grown: cs.opacity > 0.5 ? 1 : 0.96
        Behavior on grown { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        scale: grown * room
        Resize on height {}
        Glass { anchors.fill: parent; radius: 56 * cs.u; kind: "panel" }
        Column {
            id: col
            x: card.pad; y: card.pad
            width: card.width - 2 * card.pad
            Item {
                id: headSlot
                anchors.horizontalCenter: parent.horizontalCenter
                width: childrenRect.width; height: childrenRect.height
                visible: children.length > 0
            }
            Rectangle {
                visible: cs.symbol !== "" && !headSlot.visible
                anchors.horizontalCenter: parent.horizontalCenter
                width: 88 * cs.u; height: width; radius: width / 2
                color: Qt.rgba(1, 1, 1, 0.12)
                Symbol { anchors.centerIn: parent; width: 46 * cs.u; height: width; name: cs.symbol; color: Theme.fg }
            }
            Item { width: 1; height: 26 * cs.u; visible: cs.symbol !== "" || headSlot.visible }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                text: cs.title
                color: Theme.fg
                font { family: Theme.display; pixelSize: Theme.fs(40 * cs.u); weight: Font.Bold }
            }
            Item { width: 1; height: 14 * cs.u; visible: cs.detail !== "" }
            Text {
                visible: cs.detail !== ""
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 5
                elide: Text.ElideRight
                text: cs.detail
                color: Theme.fg2
                lineHeight: 1.12
                font { family: Theme.text; pixelSize: Theme.fs(26 * cs.u) }
            }
            Item { width: 1; height: cs.topGap * cs.u }
            Column { id: inner; width: parent.width; spacing: 24 * cs.u }
        }
    }
}
