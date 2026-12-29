import QtQuick

// a segmented control across the page (upright): a white capsule slides to the pick
Item {
    id: seg
    property var options: []              // [{ id, label }]
    property string value: ""
    // set: the capsule is there (a page swiped by a finger pulls it along), nothing slides by itself
    property real place: -1
    signal picked(string id)
    readonly property int at: Math.max(0, options.findIndex(function (o) { return o.id === seg.value }))
    readonly property real inset: 4 * Theme.pt
    readonly property real cell: (width - 2 * inset) / Math.max(1, options.length)
    height: 42 * Theme.pt
    Rectangle { anchors.fill: parent; radius: height / 2; color: Qt.rgba(1, 1, 1, 0.1) }
    Rectangle {
        x: seg.inset + Math.max(0, Math.min(seg.options.length - 1, seg.place >= 0 ? seg.place : seg.place > -1 ? 0 : seg.at)) * seg.cell; y: seg.inset
        width: seg.cell; height: seg.height - 2 * seg.inset
        radius: height / 2
        color: "white"
        Behavior on x { enabled: seg.place <= -1; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
    }
    Repeater {
        model: seg.options.length
        Item {
            required property int index
            readonly property var o: seg.options[index] || ({})
            x: seg.inset + index * seg.cell
            width: seg.cell; height: seg.height
            Text {
                anchors { fill: parent; leftMargin: 6 * Theme.pt; rightMargin: 6 * Theme.pt }
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 11 * Theme.pt
                elide: Text.ElideRight
                text: parent.o.label || ""
                color: (seg.place > -1 ? Math.round(seg.place) : seg.at) === parent.index ? Theme.focusFg : Theme.fg
                Behavior on color { ColorAnimation { duration: 180 } }
                font { family: Theme.display; pixelSize: 14 * Theme.pt; weight: Font.DemiBold }
            }
            Pointer { okKey: false; takesFocus: false; sinks: false; tick: "select"; onTapped: seg.picked(parent.o.id) }
        }
    }
}
