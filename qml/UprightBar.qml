import QtQuick
import QtQuick.Effects

// a phone held upright: the page's name and the face at the top, the glass tab bar at the bottom
// with search as its own round button beside it
Item {
    id: bar
    property string page: "home"
    property string title: ""
    property bool canBack: false          // a step inside a page (a settings section)
    property real nameK: 1                // the page shows its name large itself: the small one fades in as that goes
    property var profile: null
    property real scrolled: 0             // how far the page under the header has gone, in points
    // a row open as a list: only the way back and its name up here
    readonly property bool bare: canBack && page !== "settings"
    property real sideK: bare ? 0 : 1
    Behavior on sideK { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
    signal chosen(string page)
    signal back()
    signal face()
    signal settings()
    readonly property real pt: Theme.pt

    // scrolled, the page blurs and sinks under the header (as at the top of the landscape home)
    ShaderEffect {
        width: parent.width
        height: Theme.headH + 28 * bar.pt
        visible: amount > 0.001
        property real band: height / Math.max(1, bar.height)
        property real amount: Math.min(1, Math.max(0, bar.scrolled) / 60)
        property variant tex: win.backdropTex
        property vector2d frostSize: Qt.vector2d(Theme.frostSize.width, Theme.frostSize.height)
        property variant frost: win.frostTex
        vertexShader: "qrc:/shaders/edge.vert.qsb"
        fragmentShader: "qrc:/shaders/edge.frag.qsb"
    }
    // and into the dusk: a row's name passing under the page's never reads through it
    Rectangle {
        width: parent.width
        height: Theme.headH + 22 * bar.pt
        opacity: Math.min(1, Math.max(0, bar.scrolled) / 40)
        visible: opacity > 0
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.duskTop }
            GradientStop { position: 0.72; color: Qt.alpha(Theme.duskTop, 0.93) }
            GradientStop { position: 1; color: Qt.alpha(Theme.duskTop, 0) }
        }
    }
    Item {
        id: head
        TurnMark { key: "head" }
        y: Theme.headH - 52 * bar.pt
        width: parent.width
        height: 52 * bar.pt
        UpButton {
            id: backBtn
            visible: bar.canBack
            x: 12 * bar.pt
            anchors.verticalCenter: parent.verticalCenter
            width: 40 * bar.pt; height: width
            icon: "chevronleft"
            onClicked: bar.back()
        }
        Text {
            anchors { left: bar.canBack ? backBtn.right : parent.left; leftMargin: (bar.canBack ? 12 : 20) * bar.pt; right: bar.bare ? parent.right : gearBtn.left; rightMargin: (bar.bare ? 20 : 12) * bar.pt; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: bar.title
            opacity: bar.nameK
            color: Theme.fg
            font { family: Theme.display; pixelSize: (bar.canBack ? 24 : 32) * bar.pt; weight: Font.Bold }
        }
        // settings, beside the face (who's watching)
        UpButton {
            id: gearBtn
            anchors { right: faceBtn.left; rightMargin: 8 * bar.pt; verticalCenter: parent.verticalCenter }
            width: 40 * bar.pt; height: width
            visible: bar.page !== "settings" && opacity > 0
            opacity: bar.sideK
            enabled: !bar.bare
            icon: "gear"
            onClicked: bar.settings()
        }
        Item {
            id: faceBtn
            anchors { right: parent.right; rightMargin: 17 * bar.pt; verticalCenter: parent.verticalCenter }
            width: 44 * bar.pt; height: width
            visible: !!bar.profile && opacity > 0
            opacity: bar.sideK
            enabled: !bar.bare
            Avatar {
                anchors.centerIn: parent
                size: 38 * bar.pt
                colour: bar.profile ? bar.profile.color || "green" : "green"
                image: bar.profile ? bar.profile.avatar || "" : ""
                letter: bar.profile ? (bar.profile.name || "").charAt(0).toUpperCase() : ""
            }
            Pointer { okKey: false; takesFocus: false; tick: "soft"; onTapped: bar.face() }
        }
    }

    // ---- the tabs
    readonly property var tabs: [{ id: "home", icon: "house", label: qsTr("Home") }, { id: "movies", icon: "film", label: qsTr("Movies") },
                                 { id: "shows", icon: "tv", label: qsTr("Shows") }, { id: "library", icon: "books", label: qsTr("Library") }]
    readonly property int at: tabs.findIndex(function (t) { return t.id === bar.page })
    // the page darkens a little under the bar: its words read over any cover
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.barH + 30 * bar.pt
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0) }
            GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.72) }
        }
    }
    Item {
        id: dock
        TurnMark { key: "bar"; side: Qt.point(0, 60 * Theme.pt) }
        x: 16 * bar.pt
        width: parent.width - 32 * bar.pt
        height: 56 * bar.pt
        anchors { bottom: parent.bottom; bottomMargin: Math.max(Theme.safeBottom, 12 * bar.pt) }
        MouseArea { anchors.fill: parent }       // nothing under it takes a near miss
        readonly property real inset: 4 * bar.pt
        readonly property real cell: (strip.width - 2 * inset) / bar.tabs.length
        function mid(i) { return inset + (i + 0.5) * cell }
        function tabAt(x) { return Math.max(0, Math.min(bar.tabs.length - 1, Math.floor((x - inset) / cell))) }
        // the tab that's on (on search: the one before)
        property int last: 0
        readonly property int at: bar.at
        onAtChanged: if (at >= 0) last = at
        Component.onCompleted: if (at >= 0) last = at
        // a finger holding or sliding along the tabs: the one it's on, and where it is
        property int lens: -1
        property real finger: 0
        // a new width (the first one, a turn) puts the capsule in its place, nothing slides
        property bool placed: false
        onCellChanged: { placed = false; Qt.callLater(function () { dock.placed = true }) }
        Item {
            id: strip
            width: parent.width - height - 10 * bar.pt
            height: parent.height
            Glass {
                id: capsule
                // the lens copies the bar into a texture of its own: the glass there still frosts what's behind it
                selfUv: {
                    var p = mapToItem(null, 0, 0), q = dock.x + dock.y + width + height
                    return Qt.vector4d(p.x / Math.max(1, win.width), p.y / Math.max(1, win.height), width / Math.max(1, win.width), height / Math.max(1, win.height))
                }
                anchors.fill: parent
                radius: height / 2
                kind: "panel"
            }
            // the pick's capsule: slides between the tabs, fades out on search. while a finger holds the bar the
            // drop is the capsule (it grows out of it and shrinks back into it)
            Rectangle {
                x: drop.cx - width / 2; y: dock.inset
                width: dock.cell; height: dock.height - 2 * dock.inset
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.16)
                visible: !drop.up
                opacity: bar.at >= 0 ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 160 } }
            }
            Repeater {
                model: bar.tabs
                Item {
                    id: tab
                    required property var modelData
                    required property int index
                    readonly property bool on: dock.lens >= 0 ? dock.lens === index : bar.at === index
                    x: dock.inset + index * dock.cell
                    width: dock.cell; height: dock.height
                    Column {
                        anchors.centerIn: parent
                        spacing: 2 * bar.pt
                        Symbol {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 23 * bar.pt; height: width
                            name: tab.modelData.icon; weight: tab.on ? 2.3 : 1.9
                            color: tab.on ? Theme.fg : Theme.fg2
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Math.min(implicitWidth, tab.width - 6 * bar.pt)
                            elide: Text.ElideRight
                            text: tab.modelData.label
                            color: tab.on ? Theme.fg : Theme.fg2
                            font { family: Theme.text; pixelSize: 11 * bar.pt; weight: Font.DemiBold }
                        }
                    }
                }
            }
        }
        // one hand for all of them, like the rail's (TopNav): a tap goes there, a finger held or sliding moves
        // the drop from tab to tab with a tick each and goes where it lifts
        MouseArea {
            anchors.fill: strip
            property real sx: 0
            pressAndHoldInterval: 260
            preventStealing: true
            function hold(x, tick) { dock.finger = x; dock.lens = dock.tabAt(x); Desktop.haptic(tick) }
            onPressed: function (m) { sx = m.x }
            onPressAndHold: function (m) { if (dock.lens < 0) hold(m.x, "pop") }
            onPositionChanged: function (m) {
                if (dock.lens < 0) { if (Math.abs(m.x - sx) > 10 * bar.pt) hold(m.x, "select"); return }
                dock.finger = m.x
                var i = dock.tabAt(m.x)
                if (i !== dock.lens) { dock.lens = i; Desktop.haptic("select") }
            }
            onReleased: function (m) {
                var held = dock.lens >= 0, i = held ? dock.lens : dock.tabAt(m.x)
                // slid off up or down: nothing's picked by a plain tap out there
                if (!held && !containsMouse) return
                if (!held) Desktop.haptic("select")
                dock.last = i
                dock.lens = -1
                if (!held || bar.at !== i) bar.chosen(bar.tabs[i].id)
            }
            onCanceled: dock.lens = -1
        }
        // the held drop (TopNav railDrop, lying down)
        ShaderEffectSource {
            id: stripTex
            sourceItem: strip
            live: drop.up
            recursive: false
            hideSource: false
            visible: false
            // finer than the screen: the lens shows it larger
            textureSize: Qt.size(Math.ceil(strip.width * Theme.dpr * 1.5), Math.ceil(strip.height * Theme.dpr * 1.5))
        }
        Item {
            id: drop
            readonly property bool held: dock.lens >= 0
            property real lift: 0            // 0 the capsule, 1 the drop
            readonly property real k: Math.max(0, Math.min(1, lift))
            property bool settling: false
            readonly property bool up: held || settling
            onHeldChanged: {
                if (held) { liftDown.stop(); liftUp.restart() }
                else { liftUp.stop(); settling = true; liftDown.restart() }
            }
            function rested() { if (!held && !liftDown.running && !cxSpring.running) settling = false }
            SpringAnimation { id: liftUp; target: drop; property: "lift"; to: 1; spring: 5.5; damping: 0.34; epsilon: 0.002 }
            NumberAnimation { id: liftDown; target: drop; property: "lift"; to: 0; duration: 340; easing.type: Easing.OutCubic; onRunningChanged: drop.rested() }
            visible: up
            readonly property real pillH: dock.height - 2 * dock.inset
            width: dock.cell + 18 * bar.pt * lift
            height: pillH + (dock.height + 14 * bar.pt - pillH) * lift
            readonly property real goal: held ? Math.max(dock.mid(0) - 6 * bar.pt, Math.min(dock.mid(bar.tabs.length - 1) + 6 * bar.pt, dock.finger)) : dock.mid(dock.last)
            property real cx: goal
            Behavior on cx { enabled: dock.placed; SpringAnimation { id: cxSpring; spring: 7; damping: drop.held ? 0.42 : 0.6; epsilon: 0.25; onRunningChanged: drop.rested() } }
            x: cx - width / 2
            y: (dock.height - height) / 2
            readonly property real lag: Math.min(1, Math.abs(goal - cx) / (80 * bar.pt))
            transform: Scale {
                origin.x: drop.width / 2; origin.y: drop.height / 2
                xScale: 1 + 0.12 * drop.lag
                yScale: 1 - 0.06 * drop.lag
            }
            RectangularShadow {
                anchors.fill: parent
                anchors.margins: 3 * bar.pt
                radius: height / 2
                offset.y: 4 * bar.pt
                blur: 12 * bar.pt
                color: Qt.rgba(0, 0, 0, 0.22)
                opacity: drop.k
            }
            ShaderEffect {
                anchors.fill: parent
                property variant src: stripTex
                property size size: Qt.size(width, height)
                property point center: Qt.point(drop.cx, strip.height / 2)
                property size srcSize: Qt.size(strip.width, strip.height)
                property real mag: 1 + 0.26 * drop.lift
                property real split: 0.014 * drop.k
                property real lift: drop.k
                property real fill: 0.16 * (1 - drop.k)
                property real px: 1 / Theme.dpr
                fragmentShader: "qrc:/shaders/lens.frag.qsb"
            }
        }
        Item {
            anchors.right: parent.right
            width: parent.height; height: width
            Glass { anchors.fill: parent; radius: height / 2; kind: "panel" }
            Rectangle {
                anchors { fill: parent; margins: dock.inset }
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.16)
                opacity: bar.page === "search" ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 160 } }
            }
            Symbol {
                anchors.centerIn: parent
                width: 24 * bar.pt; height: width
                name: "search"; weight: bar.page === "search" ? 2.4 : 2
                color: bar.page === "search" ? Theme.fg : Theme.fg2
            }
            Pointer { okKey: false; takesFocus: false; tick: "select"; onTapped: bar.chosen("search") }
        }
    }
}
