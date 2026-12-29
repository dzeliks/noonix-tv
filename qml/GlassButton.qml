import QtQuick
import QtQuick.Effects

// a tvos button: glass at rest, white and lifted when focused
Item {
    id: b
    property string text: ""
    property string icon: ""
    property bool focused: activeFocus
    property bool primary: false
    property bool picked: false          // one of a few that's on: flat in the accent, never glass
    // a finger: the main button is always the white one, the rest light while pressed (no remote focus look)
    readonly property bool touch: Theme.touch
    // the mouse lights what it's on, focus or not (a button that leaves the focus where it is too)
    readonly property bool lit: touch ? primary || gbPt.down : Theme.pointing ? Theme.hover(gbPt) : focused
    property bool glass: false           // real liquid glass at rest (over video), flat fill otherwise
    property GlassSource source: null    // glass inside the scene: what it refracts (never the scene itself)
    property real iconSize: 34 * u
    // what it asked for is on its way: the player's spinner in the label's place, once it takes a moment
    property bool loading: false
    property bool spins: false
    onLoadingChanged: if (!loading) spins = false
    Timer { interval: 120; running: b.loading && !b.spins; onTriggered: b.spins = true }
    property real u: Theme.u             // smaller where room is short
    signal clicked()
    signal pointed()
    property real swell: 0.08            // how much bigger lit (a button as wide as the screen: hardly)
    property bool pointerFocus: true     // the mouse focuses it; false: the owner keeps the focus (pointed())
    implicitHeight: 76 * u
    implicitWidth: (text ? label.implicitWidth + 64 * u : 76 * u) + (icon && text ? 44 * u : 0)
    function go() { if (!loading) clicked() }
    Keys.onReturnPressed: go()
    Keys.onEnterPressed: go()

    // 0 at rest .. 1 lit, eased: the white, its shadow and the ink all ride this one value. the lift
    // springs for keys (tvos' bounce), the mouse and a finger get the same eased step as the white
    property real k: lit ? 1 : 0
    Behavior on k { NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
    property real lift: lit ? 1 : 0
    Behavior on lift { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
    // a finger down swells it a little
    property real press: touch && gbPt.down ? 0.75 : 0
    Behavior on press { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

    Item {
        id: body
        anchors.fill: parent
        scale: 1 + b.swell * (b.touch ? b.press : Theme.pointing ? b.k : b.lift)
        RectangularShadow {
            anchors.fill: bg
            radius: bg.radius
            offset.y: 14 * b.u
            blur: 36 * b.u
            color: Qt.rgba(0, 0, 0, 0.5)
            opacity: b.k
            visible: b.k > 0
        }
        Glass {
            anchors.fill: parent
            visible: b.glass && !b.picked && b.k < 1
            kind: "chip"
            tint: b.primary ? 0.2 : 0.12
            backdrop: b.source ? b.source.tex : win.glassTex(b)
            frostTex: b.source ? b.source.frost : win.glassFrost(b)
            backdropOn: b.source ? 1 : win.glassHold ? -1 : win.backdropOn ? 1 : win.videoThrough ? 0.25 : 0
            radius: height / 2
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            visible: !b.glass || b.picked
            color: b.picked ? Theme.accent : Qt.rgba(1, 1, 1, b.primary ? 0.24 : 0.14)
        }
        Rectangle {
            id: bg
            anchors.fill: parent
            radius: height / 2
            color: "white"
            opacity: b.k
            visible: b.k > 0
        }
        Loader {
            anchors.centerIn: parent
            active: b.spins
            sourceComponent: Spinner { width: Math.min(b.height * 0.46, 36 * b.u); height: width; color: b.ink }
        }
        Row {
            anchors.centerIn: parent
            spacing: 14 * b.u
            opacity: b.spins ? 0 : 1
            Symbol {
                visible: b.icon !== ""
                anchors.verticalCenter: parent.verticalCenter
                width: b.iconSize; height: width
                name: b.icon
                weight: 2.2
                color: b.ink
            }
            Text {
                id: label
                visible: b.text !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: b.text
                color: b.ink
                font { family: Theme.display; pixelSize: Theme.fs(27 * b.u); weight: Font.DemiBold }
            }
        }
    }
    readonly property color ink: picked ? Theme.focusFg : Qt.tint(Theme.fg, Qt.rgba(Theme.focusFg.r, Theme.focusFg.g, Theme.focusFg.b, k))

    Pointer {
        id: gbPt
        okKey: false
        tick: "soft"
        sinks: !Theme.touch
        onPointed: { if (b.pointerFocus) b.forceActiveFocus(); b.pointed() }
        onTapped: b.go()
    }
}
