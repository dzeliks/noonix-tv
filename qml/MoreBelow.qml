import QtQuick

// text that scrolls: while there's more below, its last lines sink into the ground
Rectangle {
    id: more
    required property Flickable view
    property color ground: Theme.duskEnd
    anchors { left: view.left; right: view.right; bottom: view.bottom }
    height: Math.min(view.height * 0.3, 110 * Theme.u)
    opacity: view.contentY + view.height < view.contentHeight + view.originY - 12 * Theme.u ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 180 } }
    gradient: Gradient {
        GradientStop { position: 0; color: Qt.alpha(more.ground, 0) }
        GradientStop { position: 0.6; color: Qt.alpha(more.ground, 0.66) }
        GradientStop { position: 1; color: Qt.alpha(more.ground, 0.94) }
    }
}
