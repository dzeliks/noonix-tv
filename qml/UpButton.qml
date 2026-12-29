import QtQuick

// the upright layouts' buttons: a capsule or a circle in points. the main one in the accent, glass over a picture (source:
// what it refracts), or a quiet fill
Item {
    id: b
    property string icon: ""
    property string text: ""
    property bool primary: false
    property GlassSource source: null
    property bool glass: false            // glass over the page itself (never inside the scene)
    property real iconSize: 20 * Theme.pt
    // what it asked for is on its way (GlassButton)
    property bool loading: false
    property bool spins: false
    onLoadingChanged: if (!loading) spins = false
    Timer { interval: 120; running: b.loading && !b.spins; onTriggered: b.spins = true }
    signal clicked()
    readonly property color ink: primary ? Theme.focusFg : Theme.fg
    implicitHeight: 48 * Theme.pt
    implicitWidth: text ? row.implicitWidth + 36 * Theme.pt : implicitHeight
    opacity: enabled ? 1 : 0.5
    Glass {
        anchors.fill: parent
        visible: !b.primary && (b.source !== null || b.glass)
        kind: "chip"
        radius: height / 2
        backdrop: b.source ? b.source.tex : win.glassTex(b)
        frostTex: b.source ? b.source.frost : win.glassFrost(b)
        backdropOn: b.source ? 1 : win.backdropOn ? 1 : 0
    }
    Rectangle {
        anchors.fill: parent
        visible: b.primary || !(b.source !== null || b.glass)
        radius: height / 2
        color: b.primary ? Theme.accent : Qt.rgba(1, 1, 1, 0.13)
    }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: b.primary ? "black" : "white"
        opacity: pt.down ? 0.14 : 0
        Behavior on opacity { NumberAnimation { duration: pt.down ? 80 : 240 } }
    }
    Loader {
        anchors.centerIn: parent
        active: b.spins
        sourceComponent: Spinner { width: 22 * Theme.pt; height: width; color: b.ink }
    }
    Row {
        id: row
        anchors.centerIn: parent
        opacity: b.spins ? 0 : 1
        spacing: 8 * Theme.pt
        Symbol {
            visible: b.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: b.iconSize; height: width
            name: b.icon; weight: 2.2; color: b.ink
        }
        Text {
            visible: b.text !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, b.width - (b.icon ? b.iconSize + row.spacing : 0) - 16 * Theme.pt)
            elide: Text.ElideRight
            text: b.text
            color: b.ink
            font { family: Theme.display; pixelSize: 16 * Theme.pt; weight: Font.DemiBold }
        }
    }
    Pointer { id: pt; okKey: false; takesFocus: false; tick: "soft"; onTapped: if (!b.loading) b.clicked() }
}
