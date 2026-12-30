import QtQuick

// what a card says, a line each with its icon: facts [{ s: symbol, t: text, warn }]
Rectangle {
    id: cf
    property var facts: []
    readonly property real u: Theme.u
    width: parent ? parent.width : 0
    height: col.height + 2 * 28 * u
    visible: facts.length > 0
    radius: 34 * u
    color: Qt.rgba(1, 1, 1, 0.06)
    Column {
        id: col
        x: 28 * cf.u; y: 28 * cf.u
        width: parent.width - 2 * x
        spacing: 20 * cf.u
        Repeater {
            model: cf.facts
            Item {
                required property var modelData
                width: col.width
                height: Math.max(words.height, 34 * cf.u)
                Symbol {
                    width: 34 * cf.u; height: width
                    name: modelData.s || "info"
                    color: modelData.warn ? "#FFB340" : Theme.fg2
                }
                Text {
                    id: words
                    x: 54 * cf.u
                    width: parent.width - x
                    // one line sits level with its icon
                    y: lineCount === 1 ? (34 * cf.u - height) / 2 : 0
                    wrapMode: Text.Wrap
                    maximumLineCount: 12
                    elide: Text.ElideRight
                    text: modelData.t
                    color: modelData.warn ? "#FFB340" : Theme.fg
                    lineHeight: 1.08
                    font { family: Theme.text; pixelSize: Theme.fs(25 * cf.u) }
                }
            }
        }
    }
}
