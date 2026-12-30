import QtQuick
import QtQuick.Effects

// glass tab pill (tvos 26) with the profile on the left and the clock on the right. phones (Theme.rail):
// a slim glass rail at the left edge instead, icons only, the profile face on top (like the iphone's)
FocusScope {
    id: nav
    property string page: "home"
    property var profile: null
    readonly property real u: Theme.u
    readonly property var tabs: [
        { id: "search", icon: "search", label: "", glyph: "search" },
        { id: "home", label: qsTr("Home"), glyph: "house" },
        { id: "movies", label: qsTr("Movies"), glyph: "film" },
        { id: "shows", label: qsTr("Shows"), glyph: "tv" },
        { id: "library", label: qsTr("Library"), glyph: "books" },
        { id: "settings", icon: "gear", label: "", glyph: "gear" }
    ]
    property int index: 1
    signal chosen(string page)
    signal again(string page)           // a finger on the rail's tab that's on
    signal profileRequested()
    height: 150 * u

    function sync() { for (var i = 0; i < tabs.length; ++i) if (tabs[i].id === page) index = i }
    onPageChanged: sync()
    Component.onCompleted: sync()

    // left of the tabs is the avatar (-1): ok there asks who's watching
    readonly property bool onAvatar: index < 0 && Theme.lit(activeFocus, avatarPt)
    // white capsule: the remote's focus, or the mouse on the selected tab itself (on another, or beside them, it
    // stays grey); a finger just sees where it is
    readonly property bool lit: activeFocus && !Theme.touch && (!Theme.pointing || !!capsule.target && capsule.target.hovered)
    // the rail runs up and down; right goes into the page
    function step(d) {
        if (d < 0) { if (index > 0) { index--; chosen(tabs[index].id) } else if (profile) index = -1 }
        else if (index < tabs.length - 1) { index++; chosen(tabs[index].id) }
    }
    Keys.onLeftPressed: if (!Theme.rail) step(-1)
    Keys.onRightPressed: if (Theme.rail) { if (index < 0) sync(); entered() } else step(1)
    Keys.onUpPressed: function (e) { if (Theme.rail) step(-1); else e.accepted = false }
    // ok on a tab goes into its page, like down
    signal entered()
    Keys.onReturnPressed: if (index < 0) profileRequested(); else entered()
    Keys.onEnterPressed: if (index < 0) profileRequested(); else entered()
    onActiveFocusChanged: if (!activeFocus && index < 0) sync()

    // avatar: the profile's colour, like the pads
    Avatar {
        id: avatar
        x: Theme.margin - Theme.railRoom
        anchors.verticalCenter: pill.verticalCenter
        // the top bar's parts fade out as the rail comes in (a window resized phone-shaped), and back
        visible: !!nav.profile && Theme.railK < 1
        opacity: 1 - Theme.railK
        size: 64 * nav.u
        colour: nav.profile ? nav.profile.color || "green" : "green"
        image: nav.profile ? nav.profile.avatar || "" : ""
        letter: nav.profile ? nav.profile.name.charAt(0).toUpperCase() : ""
        scale: nav.onAvatar ? 1.16 : avatarPt.hovered ? 1.08 : 1
        Behavior on scale { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
        Rectangle {
            anchors { fill: parent; margins: -7 * nav.u }
            radius: width / 2
            color: "transparent"
            border.width: 4 * nav.u
            border.color: "white"
            opacity: nav.onAvatar ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
        }
        // the mouse only points at it; a click opens the profiles
        Pointer {
            id: avatarPt
            readonly property bool hovered: Theme.hover(avatarPt)
            okKey: false
            tick: "soft"
            onTapped: nav.profileRequested()
        }
    }

    Glass {
        id: pill
        kind: "panel"
        visible: Theme.railK < 1
        anchors.horizontalCenter: parent.horizontalCenter
        y: (44 - 24 * Theme.railK) * nav.u
        // the capsule sits 7 in on every side: the end ones follow the pill's own curve
        width: tabRow.width + 2 * tabRow.x
        height: 78 * nav.u
        radius: height / 2
        // and fades out as the rail comes in (a window resized phone-shaped)
        opacity: (1 - Theme.railK) * (nav.activeFocus ? 1 : 0.86)

        // the focus capsule glides between tabs
        Rectangle {
            id: capsule
            // rep.built: itemAt() isn't a binding source, re-read once the tabs exist
            readonly property Item target: (tabRow.rep.built, tabRow.rep.itemAt(Math.max(0, nav.index)))
            // glides only between tabs, never in from the edge at start
            property bool placed: false
            onTargetChanged: if (target && !placed) Qt.callLater(function () { capsule.placed = true })
            x: target ? tabRow.x + target.x : 0
            y: (pill.height - height) / 2
            width: target ? target.width : 0
            height: pill.height - 14 * nav.u
            radius: height / 2
            opacity: nav.index < 0 ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 140 } }
            color: nav.lit ? "white" : Qt.rgba(1, 1, 1, 0.16)
            // a light bounce as it lands on the tab (~2 % past it)
            Behavior on x { enabled: capsule.placed; SpringAnimation { spring: 4.2; damping: 0.45; epsilon: 0.25 } }
            Behavior on width { enabled: capsule.placed; SpringAnimation { spring: 4.2; damping: 0.45; epsilon: 0.25 } }
            Behavior on color { ColorAnimation { duration: 160 } }
        }
        Tabs {
            id: tabRow; x: 7 * nav.u
        }
        // a black copy of the tabs seen only through the capsule, so letters ink as it passes
        Item {
            x: capsule.x; y: capsule.y
            width: capsule.width; height: capsule.height
            clip: true
            opacity: nav.lit && nav.index >= 0 ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
            Tabs { x: tabRow.x - parent.x; y: -parent.y; ink: true }
        }
    }

    // the shoulder buttons go through the tabs
    KeyHint {
        key: "RW"; u: nav.u * 0.9
        anchors { right: pill.left; rightMargin: 20 * nav.u; verticalCenter: pill.verticalCenter }
        visible: nav.tabHints
    }
    KeyHint {
        key: "FF"; u: nav.u * 0.9
        anchors { left: pill.right; leftMargin: 20 * nav.u; verticalCenter: pill.verticalCenter }
        visible: nav.tabHints
    }
    readonly property bool tabHints: Theme.padHints && Theme.railK === 0 && pill.x - 110 * u > avatar.x + avatar.width

    component Tabs: Row {
        property bool ink: false
        height: pill.height
        Repeater {
            id: rep
            property int built: 0
            onItemAdded: built++
            model: nav.tabs
            Item {
                required property var modelData
                required property int index
                readonly property bool on: nav.index === index
                readonly property bool hovered: !ink && Theme.hover(tabPt)
                readonly property color tint: ink ? Theme.focusFg : on || hovered ? Theme.fg : Theme.fg2
                // the mouse lights a tab up; only a click switches to it
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width; height: 64 * nav.u
                    radius: height / 2
                    color: "white"
                    opacity: parent.hovered && !parent.on ? 0.1 : 0
                    Behavior on opacity { NumberAnimation { duration: 140 } }
                }
                Pointer {
                    id: tabPt
                    enabled: !ink
                    okKey: false
                    tick: "select"
                    onTapped: {
                        nav.forceActiveFocus()
                        if (nav.index !== index) { nav.index = index; nav.chosen(nav.tabs[index].id) }
                    }
                }
                height: parent.height
                width: modelData.icon ? 76 * nav.u : label.implicitWidth + 56 * nav.u
                Text {
                    id: label
                    anchors.centerIn: parent
                    visible: !modelData.icon
                    text: modelData.label
                    color: parent.tint
                    font { family: Theme.display; pixelSize: Theme.fs(28 * nav.u); weight: Font.Medium }
                }
                Symbol {
                    anchors.centerIn: parent
                    visible: !!modelData.icon
                    width: 34 * nav.u; height: width
                    name: modelData.icon || ""
                    weight: 2.2
                    color: parent.tint
                }
            }
        }
        readonly property alias rep: rep
    }

    TextShade {
        anchors.fill: parent
        strength: 0.17
        softness: 50
        // close round the line, like a description's rows: a wide blur spreads a lone line to nothing
        reachX: 16
        reachY: 6
        texts: [navClock]
        visible: navClock.visible
    }
    Text {
        id: navClock
        anchors { right: parent.right; rightMargin: Theme.sideMargin; verticalCenter: pill.verticalCenter }
        // only with real air from the pill (a narrow window): never stuck to it
        visible: Theme.railK < 1 && pill.x + pill.width + 48 * nav.u <= x
        opacity: 1 - Theme.railK
        text: Clock.hhmm
        color: Theme.fg
        font { family: Theme.rounded; pixelSize: Theme.fs(40 * nav.u); weight: Font.Bold }
    }

    // ---- phones: the rail. its own height (it doesn't take the top bar's), centred on the screen's
    // the rail's words: out a moment after a tap or while a finger holds it, folded by a finger on the
    // page (Main's catcher) or by themselves. keys show them while the rail has the focus
    property bool railOpen: false
    property int railLens: -1
    readonly property bool railWords: railOpen || railLens >= 0 || (activeFocus && !Theme.pointing)
    Timer { id: railFold; interval: 2400; onTriggered: if (nav.railLens < 0) nav.railOpen = false }
    function railShow(ms) { railOpen = true; railFold.interval = ms || 2400; railFold.restart() }
    function railClose() { railFold.stop(); railOpen = false }
    // the profile's face (its row as tall as the rail is wide less the padding: the face sits in the
    // rail's round top, same centre), then the tabs
    readonly property real railTop: nav.profile ? (Theme.railW - 24) * u + 4 * u : 0
    // the tab at y in the column: on it (a tap) or the nearest (a finger sliding past the ends)
    function railTabAt(y, near) {
        var i = Math.floor((y - railTop) / (92 * u))
        if (near) return Math.max(0, Math.min(tabs.length - 1, i))
        return y >= railTop && i >= 0 && i < tabs.length ? i : -1
    }
    // a tab's middle in the column, and the finger's y there while it holds the rail
    function railTabMid(i) { return railTop + i * 92 * u + 44 * u }
    property real lensFinger: 0
    function railGo(i) {
        if (index === i) return
        index = i
        chosen(tabs[i].id)
    }

    // the time (a phone shows no status bar here) above the rail: smaller and softer than the top bar's
    // clock, same face and shade; the two are centred on the screen together (same room above and below)
    TextShade {
        anchors.fill: parent
        strength: 0.13
        softness: 50
        reachX: 12
        reachY: 5
        texts: [railClock]
        visible: railClock.visible
        opacity: Theme.railK
    }
    Text {
        id: railClock
        visible: Theme.railK > 0
        opacity: Theme.railK
        text: Clock.hhmm
        color: Qt.rgba(1, 1, 1, 0.86)
        font { family: Theme.rounded; pixelSize: Theme.fs(30 * nav.u); weight: Font.DemiBold }
        x: rail.x + (Theme.railW * nav.u - implicitWidth) / 2
        y: rail.y - implicitHeight - nav.railGap
    }
    readonly property real railGap: 12 * u

    Glass {
        id: rail
        TurnMark { key: "bar"; side: Qt.point(-60 * Theme.pt, 0) }
        visible: Theme.railK > 0
        kind: "panel"
        // the lens copies the rail into a texture of its own: the glass there still frosts what's behind it
        selfUv: {
            var p = mapToItem(null, 0, 0), q = x + y + width + height
            return Qt.vector4d(p.x / Math.max(1, win.width), p.y / Math.max(1, win.height), width / Math.max(1, win.width), height / Math.max(1, win.height))
        }
        // in from a little to the left as it fades in
        x: Theme.safeLeft + 24 * nav.u - (1 - Theme.railK) * 48 * nav.u
        y: ((nav.parent ? nav.parent.height : 1080 * nav.u) - height + railClock.implicitHeight + nav.railGap) / 2
        width: (nav.railWords ? 352 : Theme.railW) * nav.u
        Behavior on width { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
        height: railCol.height + 2 * 12 * nav.u
        radius: Theme.railW * nav.u / 2
        opacity: Theme.railK * (nav.activeFocus ? 1 : 0.92)
        clip: true
        // the selected tab's pill: one capsule that slides from tab to tab. while a finger holds the rail
        // the drop is the pill (it grows out of it and shrinks back into it), so this one steps aside at once
        Rectangle {
            id: railPill
            // the drop's own spring (hidden it sits right here): the two are always in the same place
            x: 8 * nav.u
            y: railDrop.cy - rail.y - height / 2
            width: rail.width - 16 * nav.u; height: 84 * nav.u
            radius: height / 2
            visible: !railDrop.up
            color: nav.lit ? "white" : Qt.rgba(1, 1, 1, 0.16)
            Behavior on color { ColorAnimation { duration: 160 } }
        }
        Column {
            id: railCol
            x: 0; y: 12 * nav.u
            width: parent.width
            spacing: 4 * nav.u
            Item {
                visible: !!nav.profile
                width: parent.width; height: (Theme.railW - 24) * nav.u
                Avatar {
                    id: railFace
                    x: (Theme.railW * nav.u - width) / 2
                    anchors.verticalCenter: parent.verticalCenter
                    size: 78 * nav.u
                    colour: nav.profile ? nav.profile.color || "green" : "green"
                    image: nav.profile ? nav.profile.avatar || "" : ""
                    letter: nav.profile ? nav.profile.name.charAt(0).toUpperCase() : ""
                    scale: nav.onAvatar ? 1.1 : 1
                    Behavior on scale { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
                    Rectangle {
                        anchors { fill: parent; margins: -6 * nav.u }
                        radius: width / 2
                        color: "transparent"
                        border.width: 4 * nav.u
                        border.color: "white"
                        opacity: nav.onAvatar ? 1 : 0
                    }
                }
                Text {
                    x: Theme.railW * nav.u + 4 * nav.u
                    anchors.verticalCenter: parent.verticalCenter
                    width: rail.width - x - 24 * nav.u
                    text: nav.profile ? nav.profile.name : ""
                    elide: Text.ElideRight
                    font.family: Theme.display; font.pixelSize: Theme.fs(32 * nav.u); font.weight: Font.DemiBold
                    color: Theme.fg
                    opacity: nav.railWords ? 1 : 0
                    // out quicker than the glass folds over them (never cut mid-word)
                    Behavior on opacity { NumberAnimation { duration: nav.railWords ? 180 : 110 } }
                }
            }
            Repeater {
                model: nav.tabs
                Item {
                    id: railTab
                    required property var modelData
                    required property int index
                    readonly property bool on: nav.railLens >= 0 ? nav.railLens === index : nav.index === index
                    readonly property bool focusLit: on && nav.lit
                    width: railCol.width; height: 88 * nav.u
                    Symbol {
                        x: (Theme.railW * nav.u - width) / 2
                        anchors.verticalCenter: parent.verticalCenter
                        width: 40 * nav.u; height: width
                        name: railTab.modelData.glyph
                        weight: railTab.on ? 2.6 : 2.1
                        color: railTab.focusLit ? Theme.focusFg : railTab.on ? Theme.fg : Theme.fg2
                    }
                    Text {
                        x: Theme.railW * nav.u + 4 * nav.u
                        anchors.verticalCenter: parent.verticalCenter
                        text: railTab.modelData.label || (railTab.modelData.id === "search" ? qsTr("Search") : qsTr("Settings"))
                        font.family: Theme.display; font.pixelSize: Theme.fs(32 * nav.u); font.weight: railTab.on ? Font.DemiBold : Font.Medium
                        color: railTab.focusLit ? Theme.focusFg : railTab.on ? Theme.fg : Theme.fg2
                        opacity: nav.railWords ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: nav.railWords ? 180 : 110 } }
                    }
                }
            }
        }
        // one hand for the whole column: a tap goes there (the words out a moment), a finger held or
        // sliding moves a lens from tab to tab with a tick each and goes where it lifts
        MouseArea {
            anchors.fill: railCol
            anchors.topMargin: 0
            property real sy: 0
            pressAndHoldInterval: 260
            // a finger sliding along it stays the rail's (the page's swipes would take it otherwise)
            preventStealing: true
            onPressed: function (m) { sy = m.y; railFold.stop() }
            onPressAndHold: function (m) {
                var i = nav.railTabAt(m.y, false)
                if (i < 0) return
                nav.lensFinger = m.y
                nav.railLens = i
                nav.railOpen = true
                Desktop.haptic("pop")
            }
            onPositionChanged: function (m) {
                if (nav.railLens < 0) {
                    if (Math.abs(m.y - sy) <= 10 * nav.u || sy < nav.railTop) return
                    nav.railOpen = true
                    nav.lensFinger = m.y
                    nav.railLens = nav.railTabAt(m.y, true)
                    Desktop.haptic("select")
                } else {
                    nav.lensFinger = m.y
                    var i = nav.railTabAt(m.y, true)
                    if (i !== nav.railLens) { nav.railLens = i; Desktop.haptic("select") }
                }
            }
            onReleased: function (m) {
                if (nav.railLens >= 0) {
                    var i = nav.railLens
                    // the drop springs onto the tab as it fades
                    nav.lensFinger = nav.railTabMid(i)
                    nav.railLens = -1
                    nav.railGo(i)
                    nav.railShow(1400)
                    return
                }
                if (Math.abs(m.y - sy) > 10 * nav.u) { nav.railShow(); return }
                if (nav.profile && m.y < nav.railTop) { Desktop.haptic("soft"); nav.railClose(); nav.profileRequested(); return }
                var t = nav.railTabAt(m.y, false)
                if (t < 0) return
                if (t === nav.index) { Desktop.haptic("soft"); if (nav.tabs[t].id === "search") { nav.railClose(); nav.again("search") } else if (nav.railOpen) nav.railClose(); else nav.railShow() }
                // search: the field and the keyboard come up, the words stay in (they'd cover it)
                else { Desktop.haptic("select"); nav.railGo(t); if (nav.tabs[t].id === "search") nav.railClose(); else nav.railShow() }
            }
            onCanceled: { nav.railLens = -1; nav.railShow(1400) }
        }
    }

    // the held lens: a drop of clear glass of our own (no system material, nothing blurred live). one
    // thing with the pill: a finger down, the pill lifts into the drop (larger, clear, what's under it
    // larger and bent in at its rim: shaders/lens.frag over a copy of the rail); it follows the finger up
    // and down, springs a little behind it and stretches with the speed; let go, it shrinks back into the
    // pill on the tab it went to and hands over once it rests (the same pixels: nothing fades)
    ShaderEffectSource {
        id: railTex
        sourceItem: rail
        live: railDrop.up
        recursive: false
        hideSource: false
        visible: false
        // one size for the rail's whole widening (no new texture per frame of it)
        textureSize: Qt.size(Math.ceil(352 * nav.u * Theme.dpr * 1.25), Math.ceil(rail.height * Theme.dpr * 1.25))
    }
    Item {
        id: railDrop
        readonly property bool held: nav.railLens >= 0
        // 0 the pill, 1 the drop
        property real lift: 0
        readonly property real k: Math.max(0, Math.min(1, lift))
        // out while held, then while it shrinks back, until it rests on the tab
        property bool settling: false
        readonly property bool up: held || settling
        onHeldChanged: {
            if (held) { liftDown.stop(); liftUp.restart() }
            else { liftUp.stop(); settling = true; liftDown.restart() }
        }
        function rested() { if (!held && !liftDown.running && !cySpring.running) settling = false }
        SpringAnimation { id: liftUp; target: railDrop; property: "lift"; to: 1; spring: 5.5; damping: 0.34; epsilon: 0.002 }
        NumberAnimation { id: liftDown; target: railDrop; property: "lift"; to: 0; duration: 340; easing.type: Easing.OutCubic; onRunningChanged: railDrop.rested() }
        visible: Theme.railK > 0 && up
        readonly property real over: 12 * nav.u
        readonly property real pillW: rail.width - 16 * nav.u
        readonly property real pillH: 84 * nav.u
        width: pillW + (rail.width + 2 * over - pillW) * lift
        height: pillH + (108 * nav.u - pillH) * lift
        x: rail.x + (rail.width - width) / 2
        readonly property real lo: nav.railTabMid(0)
        readonly property real hi: nav.railTabMid(Math.max(0, nav.tabs.length - 1))
        // held: the finger (a little past the ends); else the selected tab, where the pill is
        readonly property real goal: rail.y + railCol.y + (held ? Math.max(lo - 14 * nav.u, Math.min(hi + 14 * nav.u, nav.lensFinger)) : nav.railTabMid(nav.index))
        property real cy: goal
        // (it moves along with the pill when hidden too: a finger down starts it where the pill is)
        Behavior on cy { enabled: Theme.railK > 0; SpringAnimation { id: cySpring; spring: 7; damping: railDrop.held ? 0.42 : 0.6; epsilon: 0.25; onRunningChanged: railDrop.rested() } }
        y: cy - height / 2
        // how far it trails the finger: a liquid stretch along the way it goes
        readonly property real lag: Math.min(1, Math.abs(goal - cy) / (110 * nav.u))
        transform: Scale {
            origin.x: railDrop.width / 2; origin.y: railDrop.height / 2
            xScale: 1 - 0.06 * railDrop.lag
            yScale: 1 + 0.12 * railDrop.lag
        }
        // the glass gets thicker as it grows: its shadow comes with it
        RectangularShadow {
            anchors.fill: parent
            anchors.margins: 6 * nav.u
            radius: height / 2
            offset.y: 8 * nav.u
            blur: 26 * nav.u
            color: Qt.rgba(0, 0, 0, 0.22)
            opacity: railDrop.k
        }
        ShaderEffect {
            anchors.fill: parent
            property variant src: railTex
            property size size: Qt.size(width, height)
            property point center: Qt.point(railDrop.x + width / 2 - rail.x, railDrop.cy - rail.y)
            property size srcSize: Qt.size(rail.width, rail.height)
            // larger and bent late in the lift: early on the copy over the rail is still coming in
            property real mag: 1 + 0.15 * railDrop.lift
            property real split: 0.014 * railDrop.k
            property real lift: railDrop.k
            // the pill's own white (as the rail draws it), gone as it lifts
            property real fill: 0.16 * rail.opacity * (1 - railDrop.k)
            property real px: 1 / Theme.dpr
            fragmentShader: "qrc:/shaders/lens.frag.qsb"
        }
    }
}
