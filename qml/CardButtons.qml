import QtQuick

// a card's buttons, as wide as it is: two in a row (one alone takes it all), or one under the other where the
// words don't fit. buttons [{ text, act, primary }]; the card moves `at` with move() from its keys
Item {
    id: cb
    readonly property real u: Theme.u
    property var buttons: []
    property int at: 0
    property bool lit: false             // the card's focus is on them
    property string busy: ""             // the act that's on its way
    signal picked(string act)
    signal pointed()
    width: parent ? parent.width : 0
    readonly property real gap: 18 * u
    readonly property bool stacked: {
        var w = 0
        for (var i = 0; i < rep.count; ++i) { var b = rep.itemAt(i); if (b) w = Math.max(w, b.implicitWidth) }
        return buttons.length > 1 && w > (width - gap) / 2
    }
    readonly property int rows: stacked ? buttons.length : Math.ceil(buttons.length / 2)
    height: rows * 76 * u + (rows - 1) * gap
    // the keys start on the one that stands out
    function start() { at = Math.max(0, buttons.findIndex(function (b) { return !!b.primary })) }
    function move(dir) {
        var n = at + (dir === "left" ? -1 : dir === "right" ? 1 : dir === "up" ? (stacked ? -1 : -2) : stacked ? 1 : 2)
        // down onto one alone in the last row
        if (dir === "down" && !stacked && n === buttons.length && Math.floor(at / 2) < rows - 1) n = buttons.length - 1
        if (n < 0 || n >= buttons.length) return false
        at = n
        return true
    }
    function press() { var b = buttons[at]; if (b) picked(b.act) }
    Repeater {
        id: rep
        model: cb.buttons
        GlassButton {
            required property var modelData
            required property int index
            readonly property bool alone: cb.stacked || index % 2 === 0 && index === cb.buttons.length - 1
            x: alone || index % 2 === 0 ? 0 : (cb.width + cb.gap) / 2
            y: (cb.stacked ? index : Math.floor(index / 2)) * (76 * cb.u + cb.gap)
            width: alone ? cb.width : (cb.width - cb.gap) / 2
            swell: 0.03
            primary: !!modelData.primary
            text: modelData.text
            focused: cb.lit && cb.at === index
            pointerFocus: false
            loading: cb.busy !== "" && cb.busy === modelData.act
            onPointed: { cb.at = index; cb.pointed() }
            onClicked: cb.picked(modelData.act)
        }
    }
}
