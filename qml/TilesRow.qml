import QtQuick

// a line of pictures to pick from, side by side (settings › appearance, setup's theme step)
Row {
    id: tl
    property var line: ({})              // {cells, across}
    property int lit: -1                 // the one the keys are on
    signal pointed(int n)
    readonly property var cells: line.cells || []
    spacing: Theme.upright ? 12 * Theme.pt : 24 * Theme.u
    topPadding: 6 * Theme.u; bottomPadding: 10 * Theme.u
    Repeater {
        model: tl.cells.length
        LookTile {
            required property int modelData
            width: (tl.width - tl.leftPadding - tl.rightPadding - tl.spacing * (tl.line.across - 1)) / tl.line.across
            cell: tl.cells[modelData] || ({})
            lit: tl.lit === modelData
            onPointed: tl.pointed(modelData)
        }
    }
}
