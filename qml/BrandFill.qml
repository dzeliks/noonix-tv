import QtQuick

// a progress bar's fill: white at rest, the logo's pink (its plate's gradient) while it's live (held,
// pointed at, focused). the pink fades in over the white, so nothing dips on the way
Rectangle {
    id: f
    property bool live: false
    radius: height / 2
    color: "white"
    Rectangle {
        anchors.fill: parent
        radius: parent.radius
        opacity: f.live ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Theme.brandA }
            GradientStop { position: 0.55; color: Theme.brandB }
            GradientStop { position: 1; color: Theme.brandC }
        }
    }
}
