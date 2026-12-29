import QtQuick

// the theme's backdrop. a piece of a larger one says where it is in it (skyY of skyH) and may fade
// down its height: the page's name over a scrolled page sits on exactly what's behind it
ShaderEffect {
    property bool wide: false            // landscape pages: a solid theme ends in near black there
    property bool rise: false            // a title page: the deep colour on top, the hues at the foot
    property real skyY: 0
    property real skyH: height
    property vector4d fade: Qt.vector4d(1, 0.5, 1, 1)
    property var of: null                // another theme's (its tile in settings)
    readonly property bool two: (of || Theme.look).two
    readonly property real angle: (of || Theme.look).angle * Math.PI / 180
    // a solid one rises into nothing: it's flat there
    readonly property real sink: two ? 0.82 : rise ? 0 : 1
    readonly property real lift: rise ? 1 : 0
    readonly property vector4d region: Qt.vector4d(0, skyY / Math.max(1, skyH), 1, height / Math.max(1, skyH))
    readonly property vector2d size: Qt.vector2d(width, skyH)
    readonly property color c1: of ? of.c1 : wide && !two ? Theme.wideTop : Theme.skyA
    readonly property color c2: of ? of.c2 : wide && !two ? Theme.wideTop : Theme.skyB
    readonly property color deep: of ? of.deep : wide && !two ? Theme.wideEnd : Theme.deep
    fragmentShader: "qrc:/shaders/sky.frag.qsb"
}
