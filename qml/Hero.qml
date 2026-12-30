import QtQuick

// spotlight of the focused item (kodi skin style): textless backdrop, logo, a meta line
// with "ends at", the plot. details load after the focus rests for a moment
Item {
    id: hero
    property var item: null
    property var details: null
    property var known: ({})              // details home fetched ahead of the focus
    property int knownVersion: 0
    // nobody is choosing: one title goes over into the next slowly
    property bool slow: false
    // room kept under it (home's button)
    property real foot: 0
    readonly property real u: Theme.u
    // grid units between the top bar (with air under it) and the info's bottom: a short screen
    // gets a smaller logo and fewer lines of story instead of text running into the bar
    // (a phone's top bar is smaller than the tv's)
    readonly property real room: (height - infoBottom) / u - ((Theme.short ? 135 : 165) - Theme.railK * ((Theme.short ? 135 : 165) - 44))
    // a very short screen takes a smaller logo rather than one under the bar
    readonly property real logoHeight: Math.max(Theme.short ? 40 : 96, Math.min(190, room - 95 - (curEpisode ? 45 : 0))) * u
    readonly property bool episode: item && item.kind === "episode"
    readonly property string kind: !item ? "" : (item.kind === "movie" ? "movie" : "show")
    readonly property int tmdbId: !item ? 0 : (episode ? item.show : item.id) || 0
    property int shown: 0

    readonly property string key: tmdbId ? kind + ":" + tmdbId : ""
    onKeyChanged: {
        var d = known[key]
        if (d) { details = d; settle.stop() } else { details = null; settle.restart() }
    }
    onKnownVersionChanged: if (!details && known[key]) { details = known[key]; settle.stop() }

    // what the text shows: the logo, meta and story fade out, swap, fade back in.
    // moving fast keeps them down until the focus rests
    property var cur: null
    property var curDetails: null
    property string curKey: ""
    // the title before this one, and since when this one reads
    property var before: null
    property double since: 0
    function keyOf(it) { return !it ? "" : (it.kind === "movie" ? "movie:" + it.id : "show:" + (it.kind === "episode" ? it.show : it.id)) }
    onItemChanged: {
        if (!cur || !item) { swapIn(); return }
        if (item === cur) return
        swap.restart()
    }
    onDetailsChanged: if (details && key === curKey) curDetails = details
    function swapIn() {
        before = cur
        since = Date.now()
        cur = item
        curKey = keyOf(item)
        curDetails = details && key === curKey ? details : (known[curKey] || null)
    }
    property real textOpacity: 1
    SequentialAnimation {
        id: swap
        NumberAnimation { target: hero; property: "textOpacity"; to: 0; duration: hero.slow ? 420 : 120; easing.type: Easing.InQuad }
        PauseAnimation { duration: hero.slow ? 160 : 60 }
        ScriptAction { script: hero.swapIn() }
        NumberAnimation { target: hero; property: "textOpacity"; to: 1; duration: hero.slow ? 620 : 260; easing.type: Easing.OutCubic }
    }
    readonly property bool curEpisode: cur && cur.kind === "episode"
    Timer {
        id: settle
        interval: 240
        onTriggered: {
            if (!hero.tmdbId) return
            var want = hero.tmdbId
            Api.call("tmdb.details", { kind: hero.kind, id: want }, function (ok, d) {
                if (ok && want === hero.tmdbId) hero.details = d
            })
        }
    }

    // two layers take turns so a new backdrop fades over the old one
    // one picture: the list's and the details' are often two, the first gave way to the second at once. the
    // list's own only for details that haven't come for a while
    property string gaveUp: ""
    readonly property bool pending: !!item && key !== "" && !details && gaveUp !== key
    Timer { id: patience; interval: 650; running: hero.pending; onTriggered: hero.gaveUp = hero.key }
    readonly property url wanted: details && details.backdrop ? details.backdrop : (item && !pending ? item.backdrop || "" : "")
    onWantedChanged: follow()
    onPendingChanged: follow()
    // the layers register as they're built: a picture asked for before that waits for them
    onB1Changed: follow()
    function follow() {
        if (!b0 || !b1) return
        if (pending) { if (!late.running) late.restart(); return }
        var front = shown === 0 ? b0 : b1, next = shown === 0 ? b1 : b0
        if (front.source == wanted) { late.stop(); waiting = false; return }
        // back to the picture the other layer still holds: no load, so no status change to wait for
        if (next.source == wanted && next.status === Image.Ready) { show(shown === 0 ? 1 : 0); return }
        next.source = wanted
        if (next.status !== Image.Ready) late.restart()
    }
    // the words are the new title's at once: a picture that isn't here yet leaves a breathing blank, never the last title's
    property bool waiting: false
    Timer { id: late; interval: 140; onTriggered: hero.waiting = true }
    // a new picture before the last fade finished: snap to it, no pile of half fades
    property bool snap: false
    property double lastSwap: 0
    function show(i) {
        var now = Date.now()
        snap = now - lastSwap < 520
        lastSwap = now
        late.stop()
        waiting = false
        shown = i
    }
    property Image b0
    property Image b1
    // the picture and its shade: also what glass on the page refracts
    readonly property alias picture: art
    Item {
        id: art
        anchors.fill: parent
        Loader {
            anchors.fill: parent
            active: hero.waiting && (hero.pending || String(hero.wanted) !== "")
            sourceComponent: Rectangle {
                color: Qt.rgba(1, 1, 1, 0.16 * blank.k)
                Breath { id: blank; on: hero.visible }
            }
        }
        Repeater {
            model: 2
            Image {
                id: layer
                readonly property bool front: hero.shown === index
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: Math.round(hero.width * Theme.dpr * Theme.backdropScale)
                opacity: front && !hero.waiting ? 1 : 0
                Behavior on opacity { enabled: !hero.snap || hero.waiting; NumberAnimation { duration: hero.slow ? 1100 : 520; easing.type: Easing.InOutQuad } }
                onStatusChanged: if (status === Image.Ready && !front && source == hero.wanted) hero.show(index)
                Component.onCompleted: index === 0 ? hero.b0 = layer : hero.b1 = layer
            }
        }
        // legibility: dark from the left and towards the rows
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.85) }
                GradientStop { position: 0.45; color: Qt.rgba(0, 0, 0, 0.54) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.36) }
            }
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: parent.height * 0.72
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0) }
                GradientStop { position: 0.45; color: Theme.shade(0.55) }
                GradientStop { position: 0.75; color: Theme.shade(0.9) }
                GradientStop { position: 1.0; color: Theme.deep }
            }
        }
    }
    // scrolled up, the purple foot eases into the page under it instead of ending on a line
    Rectangle {
        anchors { left: parent.left; right: parent.right; top: parent.bottom }
        height: parent.height * 0.6
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.deep }
            GradientStop { position: 0.35; color: Theme.shade(0.55) }
            GradientStop { position: 1.0; color: Theme.shade(0) }
        }
    }

    // left: who/what (logo, episode, meta). right: the story and a little more, room for it all
    readonly property string overview: cur ? (cur.overview || cur.showOverview || "") : ""
    readonly property string cast: {
        var c = curDetails && curDetails.cast ? curDetails.cast.slice(0, 3).map(function (p) { return p.name }) : []
        return c.length ? qsTr("Starring %1").arg(c.join(", ")) : ""
    }
    readonly property string facts: {
        var d = curDetails
        if (!d) return ""
        var f = []
        if (d.network) f.push(d.network)
        if (d.nextAir && d.nextAir.airDate)
            f.push(qsTr("New episode %1").arg(Theme.day(d.nextAir.airDate)))
        else if (d.status && d.status !== "Released" && d.status !== "Returning Series") f.push(qsTranslate("core", d.status))
        return f.join("  ·  ")
    }
    // the rows' share of the page (home makes it larger on a short screen)
    property real band: height * 0.475
    readonly property real infoBottom: parent ? band + (Theme.short ? 16 : 34) * u + foot : 0
    // the info left, the story right: each 42 %, or half the room between the margins on a narrow
    // screen, so they never run into each other
    readonly property real col: Math.min(width * 0.42, (width - Theme.marginL - Theme.sideMarginL - 40 * u) / 2)
    // the story fits between the top bar and the rows: as many lines as there's height for, the
    // starring and facts lines first give way on a very short screen
    FontMetrics { id: storyFm; font: overviewText.font }
    FontMetrics { id: smallFm; font: castText.font }
    readonly property real storyStep: storyFm.height * overviewText.lineHeight
    readonly property real smallH: smallFm.height + story.spacing
    readonly property real storyRoom: (room - 16) * u
    readonly property bool storyExtras: storyRoom - (cast ? smallH : 0) - (facts ? smallH : 0) >= 2 * storyStep
    readonly property int storyLines: Math.max(0, Math.min(7, Math.floor((storyRoom - (storyExtras ? (cast ? smallH : 0) + (facts ? smallH : 0) : 0)) / storyStep)))

    // nothing to show yet (no profile, no keys, still loading): the layout in grey
    Item {
        anchors.fill: parent
        visible: opacity > 0
        opacity: hero.cur ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 140 } }
        Column {
            x: Theme.marginL
            anchors { bottom: parent.bottom; bottomMargin: hero.infoBottom }
            spacing: 26 * hero.u
            SkeletonBar { width: 460 * hero.u; height: 120 * hero.u; radius: 26 * hero.u }
            SkeletonBar { width: 380 * hero.u; height: 26 * hero.u; radius: height / 2 }
        }
        Column {
            anchors { right: parent.right; rightMargin: Theme.sideMarginL; bottom: parent.bottom; bottomMargin: hero.infoBottom }
            width: hero.col
            spacing: 18 * hero.u
            Repeater {
                model: [1, 0.96, 0.98, 0.9, 0.6]
                SkeletonBar { required property real modelData; width: parent.width * modelData; height: 22 * hero.u; radius: height / 2 }
            }
        }
    }

    Column {
        id: info
        x: Theme.marginL
        anchors { bottom: parent.bottom; bottomMargin: hero.infoBottom }
        width: hero.col
        spacing: 16 * hero.u
        opacity: hero.cur ? hero.textOpacity : 0

        // every logo gets the same box (wide ones and tall ones read alike), centred in it
        // room under the logo: a tall one doesn't sit on the line below
        Logo {
            width: Math.min(560 * hero.u, hero.col)
            height: hero.logoHeight + 16 * hero.u
            bottomPad: 16 * hero.u
            source: hero.curDetails && hero.curDetails.logo ? hero.curDetails.logo : ""
            loading: !hero.curDetails
            holdsPlace: true
            title: hero.cur ? (hero.curEpisode ? hero.cur.showTitle : hero.cur.title) || "" : ""
        }
        Text {
            visible: hero.curEpisode
            topPadding: 4 * hero.u
            text: hero.curEpisode ? "S" + hero.cur.season + " · E" + hero.cur.episode + (hero.cur.episodeTitle ? "  " + hero.cur.episodeTitle : "") : ""
            color: Theme.fg
            font { family: Theme.display; pixelSize: Theme.fs(31 * hero.u); weight: Font.DemiBold }
        }
        MetaLine {
            item: hero.cur
            details: hero.curDetails
            maxWidth: info.width
        }
    }

    // the story always reads, whatever the artwork is doing behind it
    TextShade {
        id: storyShade
        anchors.fill: parent
        texts: [overviewText, castText, factsText]
        opacity: story.opacity
    }
    Column {
        id: story
        anchors { right: parent.right; rightMargin: Theme.sideMarginL; bottom: parent.bottom; bottomMargin: hero.infoBottom }
        width: hero.col
        spacing: 14 * hero.u
        opacity: hero.cur && hero.overview && hero.storyLines > 0 ? hero.textOpacity : 0
        Text {
            id: overviewText
            property var shadeRows: []
            onLineLaidOut: function (line) { storyShade.row(shadeRows, line) }
            width: parent.width
            text: hero.overview
            color: Theme.fg
            font { family: Theme.text; pixelSize: Theme.fs(24 * hero.u) }
            lineHeight: 1.16
            wrapMode: Text.WordWrap
            maximumLineCount: Math.max(1, hero.storyLines)
            elide: Text.ElideRight
            style: Text.Raised
            styleColor: Qt.rgba(0, 0, 0, 0.45)
        }
        Text {
            id: castText
            width: parent.width
            visible: text !== "" && hero.storyExtras
            text: hero.cast
            color: Theme.meta
            elide: Text.ElideRight
            font { family: Theme.text; pixelSize: Theme.fs(21 * hero.u) }
        }
        Text {
            id: factsText
            width: parent.width
            visible: text !== "" && hero.storyExtras
            text: hero.facts
            color: Theme.meta
            elide: Text.ElideRight
            font { family: Theme.text; pixelSize: Theme.fs(21 * hero.u); weight: Font.Medium }
        }
    }
}
