import QtQuick

// rounded, cropped artwork; a quiet placeholder until the image is in
Item {
    id: art
    property url source
    property real radius: 18 * Theme.u
    property real shade: 0
    property real low: 1                     // dark for words from here down (1: none)
    property real inset: 0                   // drawn this far inside, the corners stay the same
    property string placeholder: ""          // title shown while there's no image
    readonly property bool ready: img.status === Image.Ready

    // the grey box (and its title) only when the picture takes a moment: a cached one is in
    // before this, and a card skips laying out a title nobody sees
    property bool slow: false
    onSourceChanged: slow = false   // a reused card starts over
    Timer { interval: 120; running: !art.ready && !art.slow; onTriggered: art.slow = true }
    Rectangle {
        anchors.fill: parent
        anchors.margins: art.inset
        radius: art.radius
        color: Qt.rgba(1, 1, 1, 0.08)
        visible: !art.ready
    }
    // on its way: the box breathes
    Loader {
        anchors { fill: parent; margins: art.inset }
        active: art.slow && img.status === Image.Loading
        sourceComponent: Rectangle {
            radius: art.radius
            color: Qt.rgba(1, 1, 1, 0.07 * (breath.k - 0.45) / 0.55)
            Breath { id: breath; on: art.visible }
        }
    }
    Loader {
        anchors.fill: parent
        active: art.slow && !art.ready && art.placeholder !== ""
        sourceComponent: Text {
            anchors.fill: parent
            anchors.margins: 16 * Theme.u
            text: art.placeholder
            color: Theme.fg3
            font.family: Theme.display
            font.pixelSize: Theme.fs(22 * Theme.u)
            font.weight: Font.Medium
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
    }
    // hidden (another page, a pooled card) for 2 minutes or more: the decoded picture goes, it loads
    // again when it's back (a whole page of them is a lot of memory)
    property int hiddenAt: -1
    onVisibleChanged: hiddenAt = visible ? -1 : Theme.nap
    Component.onCompleted: if (!visible) hiddenAt = Theme.nap
    readonly property bool asleep: hiddenAt >= 0 && Theme.nap - hiddenAt >= (Theme.lowMemory ? 1 : 4)
    Image {
        id: img
        source: art.asleep ? "" : art.source
        visible: false
        asynchronous: true
        cache: true
        // decode at the size it is shown, never the full original
        sourceSize.width: Math.ceil(art.width * Theme.artDpr)
        sourceSize.height: Math.ceil(art.height * Theme.artDpr)
        fillMode: Image.PreserveAspectCrop
    }
    ShaderEffect {
        anchors.fill: parent
        visible: art.ready
        opacity: art.ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        property variant source: img
        // in screen pixels: the edge is one of them soft
        property real w: width * Theme.dpr
        property real h: height * Theme.dpr
        property real radius: art.radius * Theme.dpr
        readonly property real imgAr: img.implicitHeight > 0 ? img.implicitWidth / img.implicitHeight : 1
        readonly property real boxAr: height > 2 * art.inset ? (width - 2 * art.inset) / (height - 2 * art.inset) : 1
        property real sx: imgAr > boxAr ? boxAr / imgAr : 1
        property real sy: imgAr > boxAr ? 1 : imgAr / boxAr
        property real shade: art.shade
        property real inset: art.inset * Theme.dpr
        property real low: art.low
        fragmentShader: "qrc:/shaders/art.frag.qsb"
    }
}
