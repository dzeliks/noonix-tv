import QtQuick

// more about a title (the title page's Info button): the trailer, the whole story, who's in it and who
// made it. one column on a narrow screen (the trailer first), two side by side when there's room
FocusScope {
    id: info
    readonly property real u: Theme.u
    property var d: null
    readonly property bool isMovie: !!d && d.kind === "movie"
    signal closed()
    visible: opacity > 0
    opacity: 0
    Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    function open(details) {
        d = details
        flick.contentY = 0
        opacity = 1
        zone = trailerTile.enabled ? "trailer" : castList.count ? "cast" : "back"
        forceActiveFocus()
    }
    function close() {
        opacity = 0
        closed()
    }
    // the wheel / a touchpad over it (Details hands it on while this is open)
    PageWheel { id: iwheel; view: flick }
    function wheelScroll(w) { iwheel.scroll(w) }
    function playTrailer() {
        // in the app when it can (Main.playTrailer), else the browser
        if (d && d.trailer && d.trailer.url && !win.playTrailer(d)) Qt.openUrlExternally(d.trailer.url)
    }

    // where a key is: back | trailer | cast
    property string zone: "trailer"
    readonly property real gap: 22 * u
    readonly property bool wide: width - Theme.margin - Theme.sideMargin >= 1300 * u
    readonly property real colW: width - Theme.margin - Theme.sideMargin

    function money(n) {
        if (n >= 1e9) return "$" + (n / 1e9).toFixed(1) + " B"
        // (a short film's: thousands)
        return n >= 1e6 ? "$" + Math.round(n / 1e6) + " M" : n >= 1e3 ? "$" + Math.round(n / 1e3) + " K" : "$" + n
    }
    readonly property var facts: factsOf(d)
    // who made it and the rest, label and value (an upright title page ends with them)
    function factsOf(x) {
        var out = []
        if (!x) return out
        var isMovie = x.kind === "movie"
        var add = function (label, v) {
            if (Array.isArray(v) ? v.length : !!v) out.push({ label: label, value: Array.isArray(v) ? v.join(", ") : String(v) })
        }
        if (isMovie) add((x.directors || []).length > 1 ? qsTr("Directors") : qsTr("Director"), x.directors)
        else add(qsTr("Created by"), x.creators)
        add(qsTr("Writing"), x.writers)
        if (!isMovie) add(qsTr("Network"), x.network)
        add((x.studios || []).length > 1 ? qsTr("Studios") : qsTr("Studio"), x.studios)
        add((x.countries || []).length > 1 ? qsTr("Countries") : qsTr("Country"), x.countries)
        if (x.originalTitle && x.originalTitle !== x.title) add(qsTr("Original title"), x.originalTitle)
        if (!isMovie && x.seasonCount) add(qsTr("Seasons"), Theme.counted(qsTr("%n season(s)", "", x.seasonCount), x.seasonCount)
                                                 + (x.episodeCount ? "  ·  " + Theme.counted(qsTr("%n episode(s)", "", x.episodeCount), x.episodeCount) : ""))
        if (x.budget) add(qsTr("Budget"), money(x.budget))
        if (x.revenue) add(qsTr("Box office"), money(x.revenue))
        if (x.rating > 0) add("TMDB", "★ " + Number(x.rating).toFixed(1) + (x.votes ? "  ·  " + Theme.counted(qsTr("%n vote(s)", "", x.votes), x.votes) : ""))
        return out
    }

    // its own ground: the title's picture faint at the top, dark under the text
    Item {
        id: ground
        anchors.fill: parent
        Rectangle { anchors.fill: parent; color: Theme.deep }
        Art {
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: parent.height * 0.7
            radius: 0
            opacity: 0.22
            source: info.d ? (info.d.backdrop || "") : ""
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.alpha(Theme.deep, 0.55) }
                GradientStop { position: 0.6; color: Theme.deep }
            }
        }
    }
    // the back button's glass: the window's copy carries the button itself and blurred it into itself
    GlassSource { id: groundGlass; sourceItem: ground; live: info.visible }
    // nothing under it takes a press
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: function (w) { w.accepted = false } }

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: body.y + body.height + Math.max(64 * info.u, Theme.safeBottom + 32 * info.u)
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        Behavior on contentY { enabled: !flick.moving && !iwheel.running; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

        Column {
            id: body
            x: Theme.margin
            y: 160 * info.u
            width: info.colW
            spacing: 56 * info.u

            // the story beside the trailer (or under it on a narrow screen)
            Grid {
                id: head
                columns: info.wide ? 2 : 1
                columnSpacing: 64 * info.u
                rowSpacing: 40 * info.u
                width: parent.width
                // narrow: the trailer leads
                layoutDirection: Qt.LeftToRight
                Item {
                    id: tileBox
                    width: info.wide ? info.colW * 0.46 : info.colW
                    height: width * 9 / 16
                    Item {
                        id: trailerTile
                        anchors.fill: parent
                        enabled: !!(info.d && info.d.trailer)
                        // the mouse lights it wherever the keys are (after a trailer they can be on the page under this)
                        readonly property bool lit: enabled && (Theme.pointing ? Theme.lit(true, tPt) : info.zone === "trailer" && info.activeFocus)
                        scale: lit && !tPt.down ? 1.03 : 1
                        Behavior on scale { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
                        Art {
                            anchors.fill: parent
                            radius: 30 * info.u
                            source: info.d ? (info.d.backdrop || "") : ""
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 30 * info.u
                            color: "black"
                            opacity: trailerTile.enabled ? 0.28 : 0
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 30 * info.u
                            color: "transparent"
                            border.width: 4 * info.u
                            border.color: "white"
                            visible: trailerTile.lit
                        }
                        Column {
                            anchors.centerIn: parent
                            spacing: 14 * info.u
                            visible: trailerTile.enabled
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 104 * info.u; height: width; radius: width / 2
                                color: trailerTile.lit ? "white" : Qt.rgba(1, 1, 1, 0.22)
                                Symbol {
                                    anchors.centerIn: parent
                                    anchors.horizontalCenterOffset: 4 * info.u
                                    width: 46 * info.u; height: width
                                    name: "play"
                                    color: trailerTile.lit ? Theme.focusFg : "white"
                                }
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: qsTr("Trailer")
                                color: "white"
                                font { family: Theme.display; pixelSize: Theme.fs(28 * info.u); weight: Font.DemiBold }
                            }
                        }
                        Pointer {
                            id: tPt
                            onPointed: info.zone = "trailer"
                            onTapped: info.playTrailer()
                        }
                    }
                }
                Column {
                    width: info.wide ? info.colW - tileBox.width - head.columnSpacing : info.colW
                    spacing: 16 * info.u
                    Text {
                        width: parent.width
                        text: info.d ? info.d.title || "" : ""
                        color: Theme.fg
                        wrapMode: Text.WordWrap
                        font { family: Theme.display; pixelSize: Theme.fs(56 * info.u); weight: Font.Bold }
                    }
                    MetaLine {
                        item: info.d
                        details: info.d
                        maxWidth: parent.width
                    }
                    Text {
                        width: parent.width
                        visible: text !== ""
                        text: info.d && info.d.tagline ? info.d.tagline : ""
                        color: Theme.fg2
                        wrapMode: Text.WordWrap
                        font { family: Theme.text; pixelSize: Theme.fs(26 * info.u); italic: true }
                    }
                    Text {
                        width: parent.width
                        topPadding: 8 * info.u
                        text: info.d ? info.d.overview || "" : ""
                        color: Theme.fg
                        wrapMode: Text.WordWrap
                        lineHeight: 1.15
                        font { family: Theme.text; pixelSize: Theme.fs(27 * info.u) }
                    }
                }
            }

            // who's in it: round photos, the name and the part under each
            Column {
                width: parent.width
                spacing: 24 * info.u
                visible: castList.count > 0
                Text {
                    text: qsTr("Cast")
                    color: Theme.fg
                    font { family: Theme.display; pixelSize: Theme.fs(34 * info.u); weight: Font.Bold }
                }
                ListView {
                    id: castList
                    width: info.width - Theme.margin
                    height: 300 * info.u
                    orientation: ListView.Horizontal
                    spacing: 26 * info.u
                    clip: false
                    model: info.d ? info.d.cast || [] : []
                    boundsBehavior: Flickable.StopAtBounds
                    highlightMoveDuration: 220
                    preferredHighlightBegin: 0
                    preferredHighlightEnd: width - 360 * info.u
                    highlightRangeMode: ListView.ApplyRange
                    delegate: Item {
                        id: person
                        required property var modelData
                        required property int index
                        readonly property bool lit: Theme.pointing ? Theme.lit(true, pPt) : info.zone === "cast" && info.activeFocus && castList.currentIndex === index
                        width: 176 * info.u
                        height: castList.height
                        Rectangle {
                            id: face
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 150 * info.u; height: width; radius: width / 2
                            color: Qt.rgba(1, 1, 1, 0.1)
                            border.width: person.lit ? 4 * info.u : 0
                            border.color: "white"
                            scale: person.lit ? 1.06 : 1
                            Behavior on scale { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
                            Text {
                                anchors.centerIn: parent
                                visible: !photo.ready
                                text: (person.modelData.name || "").split(" ").map(function (w) { return w.charAt(0) }).slice(0, 2).join("")
                                color: Theme.fg2
                                font { family: Theme.display; pixelSize: Theme.fs(44 * info.u); weight: Font.DemiBold }
                            }
                            Art {
                                id: photo
                                anchors.fill: parent
                                // inset, not smaller: another size loads the photo again (the initials showed)
                                inset: person.lit ? 6 * info.u : 0
                                radius: width / 2
                                source: person.modelData.photo || ""
                                visible: !!person.modelData.photo
                            }
                        }
                        Text {
                            id: pname
                            anchors { top: face.bottom; topMargin: 16 * info.u; horizontalCenter: parent.horizontalCenter }
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: person.modelData.name || ""
                            color: Theme.fg
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            font { family: Theme.text; pixelSize: Theme.fs(22 * info.u); weight: Font.Medium }
                        }
                        Text {
                            anchors { top: pname.bottom; topMargin: 4 * info.u; horizontalCenter: parent.horizontalCenter }
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: person.modelData.role || ""
                            color: Theme.fg3
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            font { family: Theme.text; pixelSize: Theme.fs(19 * info.u) }
                        }
                        Pointer {
                            id: pPt
                            tick: ""
                            onPointed: { info.zone = "cast"; castList.currentIndex = person.index }
                        }
                    }
                }
            }

            // who made it, where, for how much
            Column {
                width: parent.width
                spacing: 24 * info.u
                visible: info.facts.length > 0
                Text {
                    text: qsTr("Details")
                    color: Theme.fg
                    font { family: Theme.display; pixelSize: Theme.fs(34 * info.u); weight: Font.Bold }
                }
                Grid {
                    id: factGrid
                    width: parent.width
                    columns: Math.max(1, Math.floor((width + columnSpacing) / (420 * info.u + columnSpacing)))
                    columnSpacing: 48 * info.u
                    rowSpacing: 30 * info.u
                    Repeater {
                        model: info.facts
                        Column {
                            required property var modelData
                            width: (factGrid.width - (factGrid.columns - 1) * factGrid.columnSpacing) / factGrid.columns
                            spacing: 6 * info.u
                            Text {
                                text: modelData.label
                                color: Theme.fg3
                                font { family: Theme.text; pixelSize: Theme.fs(20 * info.u); weight: Font.Medium }
                            }
                            Text {
                                width: parent.width
                                text: modelData.value
                                color: Theme.fg
                                wrapMode: Text.WordWrap
                                font { family: Theme.text; pixelSize: Theme.fs(25 * info.u) }
                            }
                        }
                    }
                }
            }
        }
    }

    MoreBelow { view: flick; ground: Theme.deep }
    // scrolled: the page fades out under the back button
    Rectangle {
        width: parent.width
        height: 200 * info.u
        opacity: Math.min(1, flick.contentY / (60 * info.u))
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.alpha(Theme.deep, 0.85) }
            GradientStop { position: 0.3; color: Qt.alpha(Theme.deep, 0.6) }
            GradientStop { position: 0.62; color: Qt.alpha(Theme.deep, 0.25) }
            GradientStop { position: 1; color: Qt.alpha(Theme.deep, 0) }
        }
    }

    // the way back: the title page's own size and spot, so back stays put
    RoundButton {
        x: Theme.margin
        y: 40 * info.u
        size: 72
        icon: "chevronleft"
        source: groundGlass
        lit: info.zone === "back" && info.activeFocus && !Theme.pointing
        onClicked: info.close()
    }

    // keys: back, the trailer, the cast; down from the cast shows the details under it
    function show(item) {
        if (!item) return
        var p = item.mapToItem(body, 0, 0)
        var top = body.y + p.y - 160 * u, bottom = body.y + p.y + item.height + 80 * u - flick.height
        if (flick.contentY > top) flick.contentY = Math.max(0, top)
        else if (flick.contentY < bottom) flick.contentY = Math.min(bottom, Math.max(0, flick.contentHeight - flick.height))
    }
    Keys.onPressed: function (e) {
        var k = e.key
        if (k === Qt.Key_Escape || k === Qt.Key_Back || k === Qt.Key_Backspace) { close(); e.accepted = true; return }
        e.accepted = true
        if (zone === "back") {
            if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Select) close()
            else if (k === Qt.Key_Down || k === Qt.Key_Right) {
                zone = trailerTile.enabled ? "trailer" : castList.count ? "cast" : "back"
                // nothing to light below: down still shows the details
                if (zone === "back" && k === Qt.Key_Down) flick.contentY = Math.max(0, flick.contentHeight - flick.height)
                else if (zone === "cast") show(castList)
            }
        } else if (zone === "trailer") {
            if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Select) playTrailer()
            else if (k === Qt.Key_Up || k === Qt.Key_Left) { zone = "back"; flick.contentY = 0 }
            else if (k === Qt.Key_Down && castList.count) { zone = "cast"; show(castList) }
            else if (k === Qt.Key_Down) flick.contentY = Math.max(0, flick.contentHeight - flick.height)
        } else if (zone === "cast") {
            if (k === Qt.Key_Left) { if (castList.currentIndex > 0) castList.decrementCurrentIndex(); else zone = "back" }
            else if (k === Qt.Key_Right) castList.incrementCurrentIndex()
            else if (k === Qt.Key_Up) { zone = trailerTile.enabled ? "trailer" : "back"; flick.contentY = 0 }
            else if (k === Qt.Key_Down) flick.contentY = Math.max(0, flick.contentHeight - flick.height)
        } else e.accepted = false
    }
}
