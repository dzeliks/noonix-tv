import QtQuick

// a progress bar's fill: the accent at rest, deep to light while it's live (held, pointed at,
// focused), faded in over it so nothing dips on the way
Rectangle {
    id: f
    property bool live: false
    radius: height / 2
    color: Theme.accent
    Rectangle {
        anchors.fill: parent
        radius: parent.radius
        opacity: f.live ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Theme.accentFill }
            GradientStop { position: 0.55; color: Theme.accent }
            GradientStop { position: 1; color: Theme.accentSoft }
        }
    }
}
