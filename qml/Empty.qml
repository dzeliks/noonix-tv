import QtQuick

// nothing in a page or a list: three blank covers with its sign on the middle one, a line of what goes
// here and maybe the button that starts it. comes in softly
Column {
    id: em
    property string symbol: "film"
    property string title: ""
    property string detail: ""
    property string action: ""
    readonly property alias button: act
    signal acted()
    readonly property real s: Theme.upright ? Theme.pt : Math.max(1.5 * Theme.u, 0.8 * Theme.pt)
    property real maxWidth: 330 * s
    spacing: 7 * s
    opacity: 0
    transform: Translate { id: rise }
    function comeIn() { if (visible) come.restart(); else { come.stop(); opacity = 0 } }
    onVisibleChanged: comeIn()
    Component.onCompleted: comeIn()
    ParallelAnimation {
        id: come
        NumberAnimation { target: em; property: "opacity"; from: 0; to: 1; duration: 320; easing.type: Easing.OutCubic }
        NumberAnimation { target: rise; property: "y"; from: 10 * em.s; to: 0; duration: 420; easing.type: Easing.OutCubic }
    }
    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 176 * em.s; height: 96 * em.s
        Repeater {
            model: [-1, 1]
            Rectangle {
                required property int modelData
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: modelData * 61 * em.s
                width: 48 * em.s; height: 72 * em.s
                radius: 9 * em.s
                // fading out to the side
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, modelData < 0 ? 0 : 0.09) }
                    GradientStop { position: 1; color: Qt.rgba(1, 1, 1, modelData < 0 ? 0.09 : 0) }
                }
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: 58 * em.s; height: 87 * em.s
            radius: 11 * em.s
            color: Qt.rgba(1, 1, 1, 0.11)
            border.width: Math.max(1, em.s)
            border.color: Qt.rgba(1, 1, 1, 0.16)
            Symbol {
                anchors.centerIn: parent
                width: 27 * em.s; height: width
                name: em.symbol; weight: 1.7
                color: Theme.fg
            }
        }
    }
    Item { width: 1; height: 5 * em.s }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(implicitWidth, em.maxWidth)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        maximumLineCount: 2; elide: Text.ElideRight
        text: em.title
        color: Theme.fg
        font { family: Theme.display; pixelSize: Theme.upright ? 20 * em.s : Theme.fs(34 * Theme.u); weight: Font.DemiBold }
    }
    Text {
        visible: text !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(implicitWidth, em.maxWidth)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: em.detail
        color: Theme.fg2
        font { family: Theme.text; pixelSize: Theme.upright ? 15 * em.s : Theme.fs(25 * Theme.u) }
    }
    Item { visible: act.visible; width: 1; height: 7 * em.s }
    GlassButton {
        id: act
        visible: em.action !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        text: em.action
        onClicked: em.acted()
    }
}
