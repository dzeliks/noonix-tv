// the frosted backdrop glass reads when it sits on a kwin window (the tv wallpaper):
// a half-size copy and a 1/16 copy blurred twice, exposed as backdropTex / frostTex /
// backdropOn on the root window
import QtQuick

Item {
    id: gb
    property string uuid: ""
    readonly property bool ready: stream.ready
    readonly property alias tex: bdTex
    readonly property alias frostTex: frostV
    // where the screen lies in our coordinates (empty: the picture fills us): a window shows the
    // part of the wallpaper behind it, like it was see-through
    property rect place: Qt.rect(0, 0, 0, 0)
    readonly property bool placed: place.width > 0 && place.height > 0

    Item {
        id: backdrop
        width: gb.width; height: gb.height
        Rectangle { anchors.fill: parent; color: "black" }
        // kde screencast modules: missing elsewhere (and in the appimage), then the
        // loader just fails and the glass shows the gradient under it
        Loader {
            id: stream
            x: gb.placed ? gb.place.x : 0; y: gb.placed ? gb.place.y : 0
            width: gb.placed ? gb.place.width : gb.width; height: gb.placed ? gb.place.height : gb.height
            source: "Stream.qml"
            readonly property bool ready: status === Loader.Ready && !!item && item.ready
            onLoaded: item.uuid = Qt.binding(function () { return gb.uuid })
        }
    }
    ShaderEffectSource {
        id: bdTex
        sourceItem: backdrop
        hideSource: true
        live: true
        mipmap: true
        smooth: true
        textureSize: Qt.size(Math.max(1, Math.round(gb.width * Theme.dpr / 2)), Math.max(1, Math.round(gb.height * Theme.dpr / 2)))
        visible: false
    }
    ShaderEffect {
        id: blurH
        width: Theme.frostSize.width; height: Theme.frostSize.height; visible: false
        property variant source: bdTex
        property vector2d dir: Qt.vector2d(1 / Theme.frostSize.width, 0)
        property real sigma: 2.8
        fragmentShader: "qrc:/shaders/blur.frag.qsb"
    }
    ShaderEffectSource { id: blurHTex; sourceItem: blurH; hideSource: true; live: true; smooth: true; textureSize: Theme.frostSize; visible: false }
    ShaderEffect {
        id: blurV
        width: Theme.frostSize.width; height: Theme.frostSize.height; visible: false
        property variant source: blurHTex
        property vector2d dir: Qt.vector2d(0, 1 / Theme.frostSize.height)
        property real sigma: 2.8
        fragmentShader: "qrc:/shaders/blur.frag.qsb"
    }
    ShaderEffectSource { id: frostV; sourceItem: blurV; hideSource: true; live: true; smooth: true; textureSize: Theme.frostSize; visible: false }
}
