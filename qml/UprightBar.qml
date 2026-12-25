import QtQuick

// a phone held upright: the page's name and the face at the top, the glass tab bar at the bottom
// with search as its own round button beside it
Item {
    id: bar
    property string page: "home"
    property string title: ""
    property bool canBack: false          // a step inside a page (a settings section)
    property var profile: null
    property real scrolled: 0             // how far the page under the header has gone, in points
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
            anchors { left: bar.canBack ? backBtn.right : parent.left; leftMargin: (bar.canBack ? 12 : 20) * bar.pt; right: gearBtn.left; rightMargin: 12 * bar.pt; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: bar.title
            color: Theme.fg
            font { family: Theme.display; pixelSize: (bar.canBack ? 24 : 32) * bar.pt; weight: Font.Bold }
        }
        // settings, beside the face (who's watching)
        UpButton {
            id: gearBtn
            anchors { right: faceBtn.left; rightMargin: 8 * bar.pt; verticalCenter: parent.verticalCenter }
            width: 40 * bar.pt; height: width
            visible: bar.page !== "settings"
            icon: "gear"
            onClicked: bar.settings()
        }
        Item {
            id: faceBtn
            anchors { right: parent.right; rightMargin: 17 * bar.pt; verticalCenter: parent.verticalCenter }
            width: 44 * bar.pt; height: width
            visible: !!bar.profile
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
        Glass {
            id: capsule
            width: parent.width - height - 10 * bar.pt
            height: parent.height
            radius: height / 2
            kind: "panel"
        }
        readonly property real inset: 4 * bar.pt
        readonly property real cell: (capsule.width - 2 * inset) / bar.tabs.length
        // the pick's capsule: slides between the tabs, fades out on search
        Rectangle {
            property int last: 0
            readonly property int at: bar.at
            onAtChanged: if (at >= 0) last = at
            Component.onCompleted: if (at >= 0) last = at
            x: dock.inset + last * dock.cell; y: dock.inset
            width: dock.cell; height: dock.height - 2 * dock.inset
            radius: height / 2
            color: Qt.rgba(1, 1, 1, 0.16)
            opacity: bar.at >= 0 ? 1 : 0
            Behavior on x { SpringAnimation { spring: 5; damping: 0.5; epsilon: 0.25 } }
            Behavior on opacity { NumberAnimation { duration: 160 } }
        }
        Repeater {
            model: bar.tabs
            Item {
                id: tab
                required property var modelData
                required property int index
                readonly property bool on: bar.at === index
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
                Pointer { okKey: false; takesFocus: false; tick: "select"; onTapped: bar.chosen(tab.modelData.id) }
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
