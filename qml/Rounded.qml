import QtQuick

// anything drawn elsewhere (source), here with rounded corners
ShaderEffect {
    id: rd
    property Item from: null
    property real round: 0
    readonly property var source: ShaderEffectSource { sourceItem: rd.from; hideSource: true; smooth: true }
    readonly property real w: width * Theme.dpr
    readonly property real h: height * Theme.dpr
    readonly property real radius: round * Theme.dpr
    readonly property real sx: 1
    readonly property real sy: 1
    readonly property real shade: 0
    readonly property real inset: 0
    readonly property real low: 1
    fragmentShader: "qrc:/shaders/art.frag.qsb"
}
