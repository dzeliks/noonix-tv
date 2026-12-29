import QtQuick

// upright, over a list: the page's name large in the middle, so the lines start where a thumb
// reaches. scrolling folds it away into the small one in the header
Item {
    id: big
    required property ListView view
    property string text: ""
    property real tall: 0
    width: view.width
    height: tall
    readonly property real at: view.contentY - view.originY + view.topMargin
    // how much of the small name shows instead
    readonly property real fold: tall < 1 ? 1 : Math.max(0, Math.min(1, (at / tall - 0.45) / 0.3))

    // the room over the lines comes and goes (the keyboard): a list at its top stays there
    property real last: 0
    onTallChanged: {
        var top = view.contentY + last + view.topMargin < last / 2 + 2
        last = tall
        if (top) Qt.callLater(toTop)
    }
    Component.onCompleted: { last = tall; Qt.callLater(toTop) }
    function toTop() { if (!view) return; settle.stop(); view.forceLayout(); view.contentY = view.originY - view.topMargin }
    // let go halfway: either all there or gone
    Connections {
        target: big.view
        function onMovementEnded() {
            if (big.tall < 1 || big.at <= 0 || big.at >= big.tall) return
            settle.to = big.view.originY - big.view.topMargin + (big.at < big.tall / 2 ? 0 : big.tall)
            settle.restart()
        }
        function onMovementStarted() { settle.stop() }
    }
    NumberAnimation { id: settle; target: big.view; property: "contentY"; duration: 260; easing.type: Easing.OutCubic }

    Text {
        x: 24 * Theme.pt
        width: parent.width - 2 * x
        // the middle of what's over the lines, the header counted in
        y: (parent.height - height) / 2 - 20 * Theme.pt
        opacity: big.tall < 1 ? 0 : Math.max(0, Math.min(1, (y + height / 2 - big.at - 12 * Theme.pt) / (big.tall * 0.25)))
        horizontalAlignment: Text.AlignHCenter
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 26 * Theme.pt
        text: big.text
        color: Theme.fg
        font { family: Theme.display; pixelSize: 42 * Theme.pt; weight: Font.Bold }
    }
}
