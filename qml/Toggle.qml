import QtQuick

// a settings line: label, detail, on/off switch or a value on the right
Item {
    id: t
    property string label: ""
    property string detail: ""
    property string value: ""
    property bool checkable: true
    property bool checked: false
    property string badge: ""            // a rank number for ordered choices
    property url icon: ""                // a wide logo before the label (credits)
    property string symbol: ""           // a line icon before the label: what the line does at a glance
    property string mark: ""             // on the icon's corner: "plus" adds one, "on" is one in use
    property bool focused: false
    property bool dim: false             // nothing to do here right now: greyed out
    property bool selected: false        // the one picked (a section): a faint capsule while it isn't lit
    // a finger lights a row only while it's down: no remote highlight left behind on a phone
    // nothing to do on it: lit for keys only, never under a finger or the mouse
    property bool inert: false
    readonly property bool lit: !(inert && Theme.pointing) && Theme.lit(focused, tPt)
    property bool wrapLabel: false
    property real radius: 24 * u
    property real grow: 1.02             // focus lift; 1 inside tight popovers
    // the scale: a line on its own (who's watching) draws larger
    property real u: Theme.u
    // a slider on the right (from..to in steps): left/right or a drag moves it, slid() says where to
    property bool slider: false
    property real from: 0
    property real to: 1
    property real num: 0
    property real stepBy: 1
    signal toggled()
    signal slid(real v)
    function slideTo(f) {
        var v = from + Math.max(0, Math.min(1, f)) * (to - from)
        v = Math.round(v / stepBy) * stepBy
        if (v !== num) slid(v)
    }
    height: Math.max((detail ? 108 : 84) * u, texts.implicitHeight + 40 * u)
    // a long detail opens up while the row has the focus. never on the way in: a new row only
    // gets its width after it exists, and would grow into place
    property bool settled: false
    Component.onCompleted: Qt.callLater(function () { if (t) t.settled = true })
    Behavior on height { enabled: t.settled; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    Rectangle {
        anchors.fill: parent
        radius: t.radius
        color: t.lit ? (t.dim ? Qt.rgba(1, 1, 1, 0.42) : "white") : Qt.rgba(1, 1, 1, t.selected ? 0.14 : 0)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
        scale: t.lit && !(Theme.android && tPt.down) ? t.grow : 1
        Behavior on scale { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
    }
    Image {
        id: ic
        visible: t.icon != ""
        source: t.icon
        anchors { left: parent.left; leftMargin: 30 * t.u; verticalCenter: parent.verticalCenter }
        height: 30 * t.u
        width: visible ? Math.round(height * (implicitWidth > 0 && implicitHeight > 0 ? implicitWidth / implicitHeight : 1)) : 0
        sourceSize.height: Math.round(height * Theme.dpr)
        fillMode: Image.PreserveAspectFit
        smooth: true
    }
    Symbol {
        id: sy
        visible: t.symbol !== ""
        name: t.symbol
        anchors { left: parent.left; leftMargin: 28 * t.u; verticalCenter: parent.verticalCenter }
        width: visible ? 36 * t.u : 0; height: 36 * t.u
        weight: 1.9
        color: t.lit ? Theme.focusFg : Theme.fg2
        opacity: t.dim && !t.lit ? 0.45 : 1
        // a plus in a disc for a line that adds, a green dot for one that's in use
        Rectangle {
            visible: t.mark !== ""
            x: parent.width - width * 0.7; y: parent.height - height * 0.75
            width: (t.mark === "plus" ? 19 : 15) * t.u; height: width; radius: width / 2
            color: t.mark === "on" ? "#34c759" : t.lit ? Theme.focusFg : Theme.fg
            border { width: 2.5 * t.u; color: t.lit ? "white" : Theme.bg }
            Symbol {
                visible: t.mark === "plus"
                anchors.centerIn: parent
                width: parent.width * 0.78; height: width
                name: "plus"; weight: 3.6
                color: t.lit ? "white" : Theme.bg
            }
        }
    }
    Column {
        id: texts
        anchors { left: ic.visible ? ic.right : sy.visible ? sy.right : parent.left; leftMargin: (ic.visible ? 26 : sy.visible ? 22 : 30) * t.u; right: side.left; rightMargin: 20 * t.u; verticalCenter: parent.verticalCenter }
        spacing: 4 * t.u
        opacity: t.dim && !t.lit ? 0.45 : 1
        Text {
            width: parent.width
            text: t.label
            // a finger lights nothing: on a touch screen a long name gets a second line instead of an end cut
            wrapMode: t.wrapLabel || Theme.touch ? Text.WordWrap : Text.NoWrap
            maximumLineCount: t.wrapLabel ? 99 : Theme.touch ? 2 : 1
            elide: t.wrapLabel ? Text.ElideNone : Text.ElideRight
            color: t.lit ? Theme.focusFg : Theme.fg
            font { family: Theme.text; pixelSize: 26 * t.u; weight: Font.Medium }
        }
        Text {
            visible: t.detail !== ""
            width: parent.width
            text: t.detail
            // release names have no spaces: break them anywhere rather than run under the value
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            maximumLineCount: t.lit || Theme.touch ? 8 : 2
            elide: Text.ElideRight
            color: t.lit ? Qt.rgba(0.1, 0.1, 0.12, 0.6) : Theme.fg3
            font { family: Theme.text; pixelSize: 20 * t.u }
        }
    }
    Item {
        id: side
        anchors { right: parent.right; rightMargin: 30 * t.u; verticalCenter: parent.verticalCenter }
        // a short value keeps some room: copy turning into copied can't push the detail onto a new line
        width: t.slider ? track.width + 24 * t.u + Math.max(val.implicitWidth, 150 * t.u)
                        : Math.max(sw.visible ? sw.width : 0, val.visible ? Math.max(val.implicitWidth, 100 * t.u) : 0, rank.visible ? rank.width : 0)
        height: parent.height
        opacity: t.dim && !t.lit ? 0.45 : 1
        Text {
            id: val
            visible: !t.checkable && t.value !== ""
            Appear { target: val; key: val.text }
            anchors { right: t.slider ? track.left : parent.right; rightMargin: t.slider ? 24 * t.u : 0; verticalCenter: parent.verticalCenter }
            text: t.value
            color: t.lit ? Theme.focusFg : Theme.fg2
            font { family: Theme.text; pixelSize: 24 * t.u }
        }
        Item {
            id: track
            visible: t.slider
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: visible ? 300 * t.u : 0; height: 40 * t.u
            readonly property real f: t.to > t.from ? (t.num - t.from) / (t.to - t.from) : 0
            readonly property real knobX: knob.width / 2 + f * (width - knob.width)
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 8 * t.u; radius: height / 2
                color: t.lit ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.2)
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: track.knobX; height: 8 * t.u; radius: height / 2
                color: Theme.accent
            }
            // where zero is, when the range goes both ways
            Rectangle {
                visible: t.from < 0 && t.to > 0
                x: knob.width / 2 + (-t.from / (t.to - t.from)) * (track.width - knob.width) - width / 2
                anchors.verticalCenter: parent.verticalCenter
                width: 3 * t.u; height: 22 * t.u; radius: width / 2
                color: t.lit ? Qt.rgba(0, 0, 0, 0.3) : Qt.rgba(1, 1, 1, 0.4)
            }
            Rectangle {
                id: knob
                x: track.knobX - width / 2
                anchors.verticalCenter: parent.verticalCenter
                width: 32 * t.u; height: width; radius: width / 2
                color: t.lit ? Theme.focusFg : "white"
                Behavior on x { enabled: !drag.pressed; SmoothedAnimation { velocity: 900 * t.u; maximumEasingTime: 120 } }
            }
        }
        Rectangle {
            id: rank
            visible: t.badge !== ""
            anchors { right: sw.visible ? sw.left : parent.right; rightMargin: sw.visible ? 18 * t.u : 0; verticalCenter: parent.verticalCenter }
            width: 40 * t.u; height: width; radius: width / 2
            color: Theme.accent
            Text { anchors.centerIn: parent; text: t.badge; color: "white"; font { family: Theme.rounded; pixelSize: 22 * t.u; weight: Font.Bold } }
        }
        Rectangle {
            id: sw
            visible: t.checkable
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: 84 * t.u; height: 48 * t.u; radius: height / 2
            color: t.checked ? "#30D158" : (t.lit ? Qt.rgba(0, 0, 0, 0.18) : Qt.rgba(1, 1, 1, 0.2))
            Behavior on color { ColorAnimation { duration: 160 } }
            Rectangle {
                width: parent.height - 8 * t.u; height: width; radius: width / 2
                y: 4 * t.u
                x: t.checked ? parent.width - width - 4 * t.u : 4 * t.u
                color: "white"
                Behavior on x { SpringAnimation { spring: 5; damping: 0.66; epsilon: 0.25 } }
            }
        }
    }

    Pointer { id: tPt; tick: t.inert ? "" : t.checkable ? "select" : "soft" }
    // the track takes the mouse or a finger itself (over the row's pointer: no ok, no list flick)
    MouseArea {
        id: drag
        visible: t.slider
        x: side.x + track.x - 16 * t.u; y: 0
        width: track.width + 32 * t.u; height: t.height
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        function at(mx) { t.slideTo((mx - 16 * t.u - knob.width / 2) / (track.width - knob.width)) }
        onPressed: function (e) { at(e.x) }
        onPositionChanged: function (e) { if (pressed) at(e.x) }
    }
}
