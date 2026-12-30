import QtQuick

// a settings line: label, detail, on/off switch or a value on the right
Item {
    id: t
    property string label: ""
    property string detail: ""
    property string value: ""
    property bool checkable: true
    property bool checked: false
    property bool dot: false             // the one that's on, in a list to pick from
    property string badge: ""            // a rank number for ordered choices
    // the mouse or a finger drags it into another place by a grip where the number stands (Reorder)
    property bool grip: false
    property bool lifted: false
    signal gripped()
    signal dragged(real dy)
    signal dropped(bool ok)
    property url icon: ""                // a wide logo before the label (credits)
    property string symbol: ""           // a line icon before the label: what the line does at a glance
    property string mark: ""             // on the icon's corner: "plus" adds one, "on" is one in use
    property bool focused: false
    property bool dim: false             // nothing to do here right now: greyed out
    property bool selected: false        // the one picked (a section): a faint capsule while it isn't lit
    property GlassSource source: null    // a row inside the scene: what its lit glass frosts (never the row itself)
    // a finger lights a row only while it's down: no remote highlight left behind on a phone
    // nothing to do on it: lit for keys only, never under a finger or the mouse
    property bool inert: false
    readonly property bool lit: !(inert && Theme.pointing) && (pressed || Theme.lit(focused, tPt))
    // an option of a popup a finger slides over (Slide): it has the finger, not the row, and says which one is lit
    property bool slides: false
    property bool pressed: false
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
    // phones and tablets: the track gets the row's width, under the words, the value beside the name
    readonly property bool wideSlider: slider && Theme.android && !Desktop.tv
    // as wide as its own words and switch, for a line that stands alone
    readonly property real hug: words.implicitWidth + 100 * u + side.width
    signal toggled()
    signal slid(real v)
    // a slider's track: fill, a tick at zero, the knob; it takes the mouse or a finger itself (no ok, no list flick)
    component Track: Item {
        id: tr
        property Item row
        readonly property real u: row ? row.u : 1
        height: 40 * u
        readonly property real f: row && row.to > row.from ? (row.num - row.from) / (row.to - row.from) : 0
        readonly property real knobX: kn.width / 2 + f * (width - kn.width)
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 8 * tr.u; radius: height / 2
            color: Qt.rgba(1, 1, 1, 0.2)
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: tr.knobX; height: 8 * tr.u; radius: height / 2
            color: Theme.accent
        }
        // where zero is, when the range goes both ways
        Rectangle {
            visible: !!tr.row && tr.row.from < 0 && tr.row.to > 0
            x: visible ? kn.width / 2 + (-tr.row.from / (tr.row.to - tr.row.from)) * (tr.width - kn.width) - width / 2 : 0
            anchors.verticalCenter: parent.verticalCenter
            width: 3 * tr.u; height: 22 * tr.u; radius: width / 2
            color: Qt.rgba(1, 1, 1, 0.4)
        }
        Rectangle {
            id: kn
            x: tr.knobX - width / 2
            anchors.verticalCenter: parent.verticalCenter
            width: 32 * tr.u; height: width; radius: width / 2
            color: "white"
            Behavior on x { enabled: !tr.held; SmoothedAnimation { velocity: 900 * tr.u; maximumEasingTime: 120 } }
        }
        property bool held: false
    }
    function slideTo(f) {
        var v = from + Math.max(0, Math.min(1, f)) * (to - from)
        v = Math.round(v / stepBy) * stepBy
        if (v !== num) slid(v)
    }
    property bool gone: false             // takes no room (its place in the list is kept)
    height: gone ? 0 : Math.max((detail ? 108 : 84) * u, texts.implicitHeight + 40 * u)
    // a long detail opens up while the row has the focus. never on the way in: a new row only
    // gets its width after it exists, and would grow into place
    property bool settled: false
    Component.onCompleted: Qt.callLater(function () { if (t) t.settled = true })
    Behavior on height { enabled: t.settled; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    // lit: grey frosted glass over what's behind (low memory: a plain grey wash, no blur)
    Item {
        anchors.fill: parent
        scale: t.lifted ? 1.015 : t.lit && !(Theme.android && tPt.down) ? t.grow : 1
        Behavior on scale { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
        RowGlass {
            anchors.fill: parent
            lit: t.lit || t.lifted
            dim: t.dim
            radius: t.radius
            rest: Qt.rgba(1, 1, 1, t.selected ? 0.14 : 0)
            source: t.source
        }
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
        color: t.lit || t.selected ? Theme.fg : Theme.fg2
        opacity: t.dim && !t.lit ? 0.45 : 1
        // a plus in a disc for a line that adds, a green dot for one that's in use
        Rectangle {
            visible: t.mark !== ""
            x: parent.width - width * 0.7; y: parent.height - height * 0.75
            width: (t.mark === "plus" ? 19 : 15) * t.u; height: width; radius: width / 2
            color: t.mark === "on" ? Theme.accent : Theme.fg
            border { width: 2.5 * t.u; color: Theme.bg }
            Symbol {
                visible: t.mark === "plus"
                anchors.centerIn: parent
                width: parent.width * 0.78; height: width
                name: "plus"; weight: 3.6
                color: Theme.bg
            }
        }
    }
    Column {
        id: texts
        anchors { left: ic.visible ? ic.right : sy.visible ? sy.right : parent.left; leftMargin: (ic.visible ? 26 : sy.visible ? 22 : 30) * t.u; right: t.wideSlider ? parent.right : side.left; rightMargin: (t.wideSlider ? 30 : 20) * t.u; verticalCenter: parent.verticalCenter }
        spacing: 4 * t.u
        opacity: t.dim && !t.lit ? 0.45 : 1
        Text {
            id: words
            width: parent.width - (t.wideSlider ? val.implicitWidth + 24 * t.u : 0)
            text: t.label
            // a finger lights nothing: on a touch screen a long name gets a second line instead of an end cut
            wrapMode: t.wrapLabel || Theme.touch ? Text.WordWrap : Text.NoWrap
            maximumLineCount: t.wrapLabel ? 99 : Theme.touch ? 2 : 1
            elide: t.wrapLabel ? Text.ElideNone : Text.ElideRight
            color: Theme.fg
            font { family: Theme.text; pixelSize: Theme.fs(26 * t.u); weight: t.badge === "1" ? Font.Bold : Font.Medium }
        }
        Text {
            visible: t.detail !== ""
            width: parent.width
            text: t.detail
            // release names have no spaces: break them anywhere rather than run under the value
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            maximumLineCount: t.lit || Theme.touch ? 8 : 2
            elide: Text.ElideRight
            color: t.lit ? Theme.fg2 : Theme.fg3
            font { family: Theme.text; pixelSize: Theme.fs(20 * t.u) }
        }
        Track {
            id: wideTrack
            row: t
            visible: t.slider && t.wideSlider
            width: parent.width
        }
    }
    Item {
        id: side
        anchors { right: parent.right; rightMargin: 30 * t.u; verticalCenter: parent.verticalCenter }
        // a short value keeps some room: copy turning into copied can't push the detail onto a new line
        width: t.slider && !t.wideSlider ? track.width + 24 * t.u + Math.max(val.implicitWidth, 150 * t.u)
                        : Math.max(sw.visible ? sw.width + (rank.visible ? rank.width + 18 * t.u : 0) : 0, dt.visible && !val.visible ? dt.width + 4 * t.u : 0, val.visible ? Math.max(val.implicitWidth, 100 * t.u) + (dt.visible ? 28 * t.u : 0) : 0, rank.visible ? rank.width : 0)
        height: parent.height
        opacity: t.dim && !t.lit ? 0.45 : 1
        Text {
            id: val
            visible: !t.checkable && t.value !== ""
            Appear { target: val; key: val.text }
            anchors { right: track.visible ? track.left : parent.right; rightMargin: track.visible ? 24 * t.u : 0 }
            y: t.wideSlider ? texts.y + 1.5 * t.u : (parent.height - height) / 2
            text: t.value
            color: t.lit ? Theme.fg : Theme.fg2
            font { family: Theme.text; pixelSize: Theme.fs(24 * t.u) }
        }
        Rectangle {
            id: dt
            visible: t.dot
            anchors { right: parent.right; rightMargin: val.visible ? val.implicitWidth + 14 * t.u : 4 * t.u; verticalCenter: parent.verticalCenter }
            width: 14 * t.u; height: width; radius: width / 2
            color: Theme.accent
        }
        Track {
            id: track
            row: t
            visible: t.slider && !t.wideSlider
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: visible ? 300 * t.u : 0
        }
        Rectangle {
            id: rank
            visible: t.badge !== ""
            anchors { right: sw.visible ? sw.left : parent.right; rightMargin: sw.visible ? 18 * t.u : 0; verticalCenter: parent.verticalCenter }
            width: 40 * t.u; height: width; radius: width / 2
            color: Theme.accent
            opacity: t.grip && Input.pointing ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 140 } }
            Text { anchors.centerIn: parent; text: t.badge; color: Theme.focusFg; font { family: Theme.rounded; pixelSize: Theme.fs(22 * t.u); weight: Font.Bold } }
        }
        Symbol {
            visible: opacity > 0
            anchors.centerIn: rank
            width: 40 * t.u; height: width
            name: "grip"
            weight: 2.1
            color: t.lit || t.lifted ? Theme.fg : Theme.fg2
            opacity: t.grip ? 1 - rank.opacity : 0
        }
        Rectangle {
            id: sw
            visible: t.checkable
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: 84 * t.u; height: 48 * t.u; radius: height / 2
            color: t.checked ? Theme.accentFill : Qt.rgba(1, 1, 1, t.lit ? 0.28 : 0.2)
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

    Pointer { id: tPt; enabled: !t.slides; tick: t.inert ? "" : t.checkable ? "select" : "soft" }
    MouseArea {
        id: handle
        property real from: 0
        enabled: t.grip && Input.pointing
        visible: t.grip
        width: Math.max(76 * t.u, 48 * Theme.pt)
        height: t.height
        x: side.x + rank.x + rank.width / 2 - width / 2
        preventStealing: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        onPressed: function (e) { from = mapToItem(null, e.x, e.y).y; t.gripped() }
        onPositionChanged: function (e) { if (pressed) t.dragged(mapToItem(null, e.x, e.y).y - from) }
        onReleased: t.dropped(true)
        onCanceled: t.dropped(false)
        Component.onDestruction: if (pressed) t.dropped(false)
    }
    // the track takes the mouse or a finger itself, over the row's pointer: no ok. a finger has to move
    // sideways first (or tap): passing over it on the way down the list changes nothing
    MouseArea {
        id: drag
        readonly property Item tk: wideTrack.visible ? wideTrack : track
        visible: t.slider
        x: (tk === wideTrack ? texts.x : side.x) + tk.x - 16 * t.u
        y: tk === wideTrack ? texts.y + tk.y - 24 * t.u : 0
        width: tk.width + 32 * t.u
        height: tk === wideTrack ? tk.height + 48 * t.u : t.height
        property bool live: false
        property real x0: 0
        preventStealing: live
        cursorShape: Qt.PointingHandCursor
        function at(mx) { t.slideTo((mx - 16 * t.u - 16 * t.u) / (tk.width - 32 * t.u)) }
        onPressed: function (e) { x0 = e.x; live = !Theme.touch; if (live) at(e.x) }
        onPositionChanged: function (e) {
            if (!live && Math.abs(e.x - x0) > 8 * Theme.pt) live = true
            if (live) at(e.x)
        }
        onClicked: function (e) { at(e.x) }
        onPressedChanged: { if (!pressed) live = false; tk.held = pressed }
    }
}
