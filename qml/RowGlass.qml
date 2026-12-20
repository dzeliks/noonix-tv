import QtQuick

// a lit row's highlight: grey frosted glass over what's behind (low memory: a plain grey wash, no blur).
// rest: an optional faint fill. a row inside the scene passes `source` (its own copy would hold the row)
Item {
    id: rg
    property bool lit: false
    property bool dim: false
    property real radius: 24 * Theme.u
    property color rest: "transparent"
    property GlassSource source: null
    Rectangle {
        anchors.fill: parent
        radius: rg.radius
        color: rg.lit && Theme.lowMemory ? Qt.rgba(1, 1, 1, rg.dim ? 0.12 : 0.2) : rg.lit ? "transparent" : rg.rest
        Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
    }
    // low memory: no shader at all
    Loader {
        anchors.fill: parent
        active: !Theme.lowMemory
        sourceComponent: Glass {
            visible: opacity > 0
            opacity: rg.lit ? (rg.dim ? 0.6 : 1) : 0
            Behavior on opacity { NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
            kind: "chip"
            tint: 0.16
            radius: rg.radius
            backdrop: rg.source ? rg.source.tex : win.glassTex(rg)
            frostTex: rg.source ? rg.source.frost : win.glassFrost(rg)
            backdropOn: rg.source ? 1 : win.glassHold ? -1 : win.backdropOn ? 1 : win.videoThrough ? 0.25 : 0
        }
    }
}
