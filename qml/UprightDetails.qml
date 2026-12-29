import QtQuick

// a title on a phone held upright: its picture on top (it stretches as the page is pulled), logo, one line
// about it, play with round buttons beside it, the story, seasons over a list of episodes, the cast and
// more like this. everything it knows and does is Details'
Item {
    id: up
    property var host
    readonly property real pt: Theme.pt
    readonly property var d: host.details
    readonly property bool loading: !d && !host.failed
    readonly property var it: host.item
    readonly property var eps: host.season && host.season.number === host.seasonNo ? host.season.episodes || [] : []
    readonly property real side: 20 * pt
    property bool storyOpen: false
    property bool storyMoves: false
    PageWheel { id: wheel; view: flick }
    function wheelScroll(w) { wheel.scroll(w) }

    // a title opened from this one starts at the top, back finds the one before where it was
    property var ys: ({})
    property string shownKey: ""
    function keyOf() { return it ? (host.isMovie ? "m" : "s") + host.tmdbId : "" }
    function arrive() {
        var k = keyOf()
        if (k === shownKey) return
        if (shownKey) ys[shownKey] = flick.contentY
        shownKey = k
        storyMoves = false
        storyOpen = false
        backTo = win.detailStack.length < depth ? ys[k] || 0 : 0
        depth = win.detailStack.length
        flick.contentY = 0
    }
    property int depth: 0
    property real backTo: 0
    Connections {
        target: up.host
        function onItemChanged() { up.arrive() }
        function onDetailsChanged() {
            if (up.host.details && up.backTo > 0) Qt.callLater(function () { flick.contentY = Math.min(up.backTo, Math.max(0, flick.contentHeight - flick.height)); up.backTo = 0 })
        }
    }
    Component.onCompleted: arrive()

    Rectangle {
        id: dusk
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.deep }
            GradientStop { position: 1; color: Theme.duskEnd }
        }
    }
    readonly property real artH: width * 9 / 16 + Theme.safeTop * 0.6 + 40 * pt
    readonly property real pull: Math.max(0, -flick.contentY)
    // the picture and its shade: also what the back button's glass refracts
    Item {
        id: art
        width: parent.width
        height: parent.height
        clip: true
        Image {
            y: -Math.max(0, flick.contentY)
            width: parent.width
            height: up.artH + up.pull
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.height: Math.round(up.artH * Theme.dpr * Theme.backdropScale)
            source: up.d && up.d.backdrop ? up.d.backdrop : up.it ? up.it.backdrop || "" : ""
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 300 } }
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    // the clock and the phone's icons stay readable on a bright picture
                    GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.55) }
                    GradientStop { position: 0.12; color: Qt.rgba(0, 0, 0, 0.36) }
                    GradientStop { position: 0.34; color: Qt.rgba(0, 0, 0, 0) }
                    GradientStop { position: 0.45; color: Qt.rgba(0.07, 0.059, 0.129, 0) }
                    GradientStop { position: 1; color: Theme.deep }
                }
            }
        }
    }
    GlassSource { id: artGlass; sourceItem: art; live: up.visible && up.host.visible }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: body.height
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.DragOverBounds
        Column {
            id: body
            width: up.width
            topPadding: up.artH - 70 * up.pt
            bottomPadding: Math.max(Theme.safeBottom, 16 * up.pt) + 20 * up.pt
            spacing: 22 * up.pt

            Column {
                x: up.side
                width: parent.width - 2 * up.side
                spacing: 12 * up.pt
                Logo {
                    width: parent.width * 0.78; height: 84 * up.pt
                    align: Qt.AlignLeft
                    bottomAligned: true
                    TurnMark { key: "logo:" + up.host.tmdbId }
                    source: up.d && up.d.logo ? up.d.logo : ""
                    loading: up.loading
                    holdsPlace: true
                    title: up.d ? up.d.title : up.it ? up.it.showTitle || up.it.title || "" : ""
                    titleSize: 30 * up.pt
                }
                MetaLine {
                    item: up.d ? Object.assign({}, up.d, up.host.isMovie && up.d.position ? { position: up.d.position, duration: up.d.duration } : {}) : null
                    details: up.d
                    maxWidth: parent.width
                    height: 16 * up.pt
                    SkeletonBar { visible: up.loading; width: up.width * 0.52; height: 14 * up.pt; radius: height / 2 }
                }
                Row {
                    width: parent.width
                    spacing: 8 * up.pt
                    UpButton {
                        id: play
                        TurnMark { key: "play"; fades: true }
                        // what the round ones beside it leave
                        width: {
                            var n = 0
                            for (var i = 0; i < parent.children.length; ++i) if (parent.children[i] !== play && parent.children[i].visible) ++n
                            return parent.width - n * (height + parent.spacing)
                        }
                        white: true
                        icon: "play"
                        text: up.host.playLabel
                        loading: up.host.waits === "play"
                        onClicked: up.host.press("play")
                    }
                    UpButton {
                        visible: up.host.isMovie && !!up.d && up.d.position > 60
                        icon: "undo"
                        onClicked: up.host.play({ kind: "movie", tmdb: up.host.tmdbId, start: 0 }, null)
                    }
                    UpButton {
                        // the trailer (play already is it for a show nobody started)
                        visible: !up.host.trailerFirst && !!(up.d && up.d.trailer && up.d.trailer.url)
                        icon: "film"
                        onClicked: up.host.playTrailer()
                    }
                    UpButton { icon: "list"; loading: up.host.waits === "sources"; onClicked: up.host.press("sources") }
                    UpButton {
                        loading: up.host.libraryBusy || up.host.libraryWanted
                        icon: up.host.inLibrary ? "check" : "plus"
                        onClicked: up.host.toggleLibrary()
                    }
                }
                // three lines of the story, a tap opens the rest where it is
                Item {
                    id: storyBox
                    visible: story.text !== ""
                    width: parent.width
                    property real shut: 0
                    height: up.storyOpen ? story.implicitHeight : shut
                    clip: true
                    Behavior on height { enabled: up.storyMoves; NumberAnimation { id: grow; duration: 240; easing.type: Easing.OutCubic; onRunningChanged: if (!running) up.storyMoves = false } }
                    Text {
                        id: story
                        width: parent.width - 26 * up.pt
                        text: up.d ? up.d.overview || "" : ""
                        color: Theme.fg2
                        font { family: Theme.text; pixelSize: 15 * up.pt }
                        lineHeight: 1.12
                        wrapMode: Text.WordWrap
                        maximumLineCount: up.storyOpen || up.storyMoves ? 1000 : 3
                        elide: Text.ElideRight
                        onImplicitHeightChanged: if (!up.storyOpen && !up.storyMoves) storyBox.shut = implicitHeight
                    }
                    Symbol {
                        visible: story.truncated || up.storyOpen || up.storyMoves
                        anchors { right: parent.right; bottom: parent.bottom; bottomMargin: 3 * up.pt }
                        width: 14 * up.pt; height: width
                        name: "chevronright"; weight: 2.4; color: Theme.fg3
                        rotation: up.storyOpen ? -90 : 90
                        Behavior on rotation { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    }
                    TapHandler {
                        enabled: story.truncated || up.storyOpen
                        onTapped: { up.storyMoves = true; up.storyOpen = !up.storyOpen }
                    }
                }
                Column {
                    visible: up.loading
                    width: parent.width
                    spacing: 8 * up.pt
                    Repeater {
                        model: [1, 0.96, 0.6]
                        SkeletonBar { required property real modelData; width: parent.width * modelData; height: 12 * up.pt; radius: height / 2 }
                    }
                }
                Text {
                    visible: text !== ""
                    width: parent.width
                    elide: Text.ElideRight
                    color: Theme.fg2
                    font { family: Theme.text; pixelSize: 13 * up.pt; weight: Font.Medium }
                    text: up.host.aboutLine
                }
            }

            ListView {
                id: seasons
                visible: !up.host.isMovie && (all.length > 0 || up.loading)
                width: parent.width
                height: 36 * up.pt
                orientation: ListView.Horizontal
                spacing: 8 * up.pt
                leftMargin: up.side; rightMargin: up.side
                readonly property var all: up.d ? up.d.seasons || [] : []
                model: all.length
                // the season that's open is in view
                function find() { for (var i = 0; i < all.length; ++i) if (all[i].number === up.host.seasonNo) { positionViewAtIndex(i, ListView.Contain); return } }
                onCountChanged: Qt.callLater(find)
                Connections { target: up.host; function onSeasonNoChanged() { seasons.find() } }
                Row {
                    x: up.side
                    parent: seasons
                    visible: up.loading
                    spacing: seasons.spacing
                    Repeater { model: 3; SkeletonBar { width: 96 * up.pt; height: seasons.height; radius: height / 2 } }
                }
                delegate: Rectangle {
                    required property int index
                    readonly property var s: seasons.all[index] || ({})
                    readonly property bool on: s.number === up.host.seasonNo
                    height: seasons.height
                    width: sName.implicitWidth + 32 * up.pt
                    radius: height / 2
                    color: on ? "white" : Qt.rgba(1, 1, 1, 0.12)
                    Text {
                        id: sName
                        anchors.centerIn: parent
                        text: !s.name || /^Season \d+$/.test(s.name) ? qsTr("Season %1").arg(s.number) : s.name
                        color: parent.on ? Theme.focusFg : Theme.fg
                        font { family: Theme.display; pixelSize: 14 * up.pt; weight: Font.DemiBold }
                    }
                    Pointer { okKey: false; takesFocus: false; tick: "select"; onTapped: up.host.loadSeason(s.number) }
                }
            }

            Column {
                id: episodes
                visible: seasons.visible
                x: up.side
                width: parent.width - 2 * up.side
                spacing: 14 * up.pt
                readonly property real artW: Math.round(up.width * 0.36)
                Repeater {
                    model: up.eps.length || up.host.seasonFailed ? 0 : 4
                    SkeletonBar { width: episodes.width; height: episodes.artW * 9 / 16; radius: 12 * up.pt }
                }
                Repeater {
                    model: up.eps.length
                    Item {
                        id: ep
                        required property int index
                        readonly property var e: up.eps[index] || ({})
                        // only what's near the screen loads its picture (a season can be a hundred long)
                        readonly property real at: body.y + episodes.y + y - flick.contentY
                        readonly property bool near: at < up.height * 2 && at > -up.height
                        property bool seen: false
                        onNearChanged: if (near) seen = true
                        Component.onCompleted: if (near) seen = true
                        width: episodes.width
                        // every one the same height, whatever its words
                        height: episodes.artW * 9 / 16
                        TurnMark { key: "ep:" + ep.e.season + ":" + ep.e.episode }
                        Art {
                            id: still
                            width: episodes.artW; height: parent.height
                            radius: 10 * up.pt
                            source: ep.seen ? ep.e.still || "" : ""
                            readonly property real progress: ep.e.progress || 0
                            Rectangle {
                                visible: still.progress > 0.01 && still.progress < 0.97
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 7 * up.pt }
                                height: 3 * up.pt; radius: height / 2
                                color: Qt.rgba(1, 1, 1, 0.28)
                                Rectangle { width: parent.width * still.progress; height: parent.height; radius: parent.radius; color: "white" }
                            }
                            Rectangle {
                                visible: ep.e.watched === true
                                anchors { right: parent.right; top: parent.top; margins: 5 * up.pt }
                                width: 20 * up.pt; height: width; radius: width / 2
                                color: Qt.rgba(0, 0, 0, 0.55)
                                Symbol { anchors.centerIn: parent; width: 13 * up.pt; height: width; name: "check"; weight: 2.8; color: "white" }
                            }
                        }
                        Column {
                            anchors { left: still.right; leftMargin: 12 * up.pt; right: parent.right; verticalCenter: parent.verticalCenter }
                            spacing: 3 * up.pt
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: ep.e.episode + ". " + (ep.e.episodeTitle || qsTr("Episode %1").arg(ep.e.episode))
                                color: Theme.fg
                                font { family: Theme.display; pixelSize: 15 * up.pt; weight: Font.DemiBold }
                            }
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                visible: text !== ""
                                text: [ep.e.runtime ? Theme.runtime(ep.e.runtime) : "", ep.e.airDate ? Qt.formatDate(new Date(ep.e.airDate), "d MMM yyyy") : ""].filter(function (x) { return x }).join("  ·  ")
                                color: Theme.fg3
                                font { family: Theme.text; pixelSize: 13 * up.pt }
                            }
                            Text {
                                width: parent.width
                                visible: text !== ""
                                text: ep.e.overview || ""
                                color: Theme.fg2
                                wrapMode: Text.WordWrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                font { family: Theme.text; pixelSize: 13 * up.pt }
                            }
                        }
                        // a tap plays it, holding it shows its sources
                        Pointer {
                            okKey: false; takesFocus: false; tick: "soft"; menuOnHold: true; holdMenuKey: false
                            onTapped: up.host.play({ kind: "show", tmdb: up.host.tmdbId, season: ep.e.season, episode: ep.e.episode }, null)
                            onHeld: up.host.sources({ kind: "show", tmdb: up.host.tmdbId, season: ep.e.season, episode: ep.e.episode })
                        }
                    }
                }
            }

            Column {
                visible: cast.count > 0
                width: parent.width
                spacing: 12 * up.pt
                Text {
                    x: up.side
                    text: qsTr("Cast")
                    color: Theme.fg
                    font { family: Theme.display; pixelSize: 20 * up.pt; weight: Font.Bold }
                }
                ListView {
                    id: cast
                    width: parent.width
                    height: 112 * up.pt
                    orientation: ListView.Horizontal
                    leftMargin: up.side; rightMargin: up.side
                    spacing: 14 * up.pt
                    readonly property var people: up.d ? (up.d.cast || []).slice(0, 15) : []
                    model: people.length
                    delegate: Column {
                        required property int index
                        readonly property var p: cast.people[index] || ({})
                        width: 80 * up.pt
                        spacing: 3 * up.pt
                        Art {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 72 * up.pt; height: width
                            radius: width / 2
                            source: p.photo || ""
                            Text {
                                anchors.centerIn: parent
                                visible: !p.photo
                                text: (p.name || "").split(" ").map(function (w) { return w.charAt(0) }).slice(0, 2).join("")
                                color: Theme.fg3
                                font { family: Theme.display; pixelSize: 22 * up.pt; weight: Font.DemiBold }
                            }
                        }
                        Item { width: 1; height: 3 * up.pt }
                        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: p.name || ""; color: Theme.fg; font { family: Theme.text; pixelSize: 13 * up.pt; weight: Font.DemiBold } }
                        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: p.role || ""; color: Theme.fg3; font { family: Theme.text; pixelSize: 12 * up.pt } }
                    }
                }
            }

            MediaRow {
                up: true
                width: parent.width
                title: qsTr("More Like This")
                optionsEnabled: true
                menuItem: up.host.menuItem
                items: up.d ? up.d.more || [] : []
                visible: items.length > 0
                onActivated: function (m) { up.host.open(m) }
                onMenu: function (m, index, at) { up.host.menu(m, at) }
            }

            // the info page's own part, where the page ends
            Column {
                visible: facts.count > 0
                x: up.side
                width: parent.width - 2 * up.side
                spacing: 14 * up.pt
                Text {
                    text: qsTr("Details")
                    color: Theme.fg
                    font { family: Theme.display; pixelSize: 20 * up.pt; weight: Font.Bold }
                }
                Text {
                    visible: text !== ""
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: up.d ? up.d.tagline || "" : ""
                    color: Theme.fg2
                    font { family: Theme.text; pixelSize: 15 * up.pt; italic: true }
                }
                Grid {
                    id: factGrid
                    width: parent.width
                    columns: 2
                    columnSpacing: 20 * up.pt
                    rowSpacing: 16 * up.pt
                    Repeater {
                        id: facts
                        model: up.host.factsOf(up.d)
                        Column {
                            required property var modelData
                            width: (factGrid.width - factGrid.columnSpacing) / 2
                            spacing: 3 * up.pt
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: modelData.label
                                color: Theme.fg3
                                font { family: Theme.text; pixelSize: 13 * up.pt; weight: Font.Medium }
                            }
                            Text {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: modelData.value
                                color: Theme.fg
                                font { family: Theme.text; pixelSize: 15 * up.pt }
                            }
                        }
                    }
                }
            }
        }
    }
    // the page slides under a shade at the top
    Rectangle {
        width: parent.width
        height: Theme.headH + 24 * up.pt
        opacity: Math.min(1, Math.max(0, (flick.contentY - up.artH * 0.35) / (60 * up.pt)))
        visible: opacity > 0
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.deep }
            GradientStop { position: 0.6; color: Qt.rgba(0.07, 0.059, 0.129, 0.8) }
            GradientStop { position: 1; color: Qt.rgba(0.07, 0.059, 0.129, 0) }
        }
    }
    UpButton {
        x: 16 * up.pt
        y: Theme.headH - 48 * up.pt
        width: 44 * up.pt; height: width
        icon: "chevronleft"
        source: artGlass
        onClicked: up.host.back()
    }
}
