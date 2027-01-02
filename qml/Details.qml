import QtQuick
import QtQuick.Effects

// a movie or a show: backdrop, logo, meta, actions, seasons + episodes, more like this
FocusScope {
    id: page
    property var item: null              // row item (movie, show or episode)
    property var details: null
    property var season: null
    property int seasonNo: 1
    readonly property real u: Theme.u
    // a phone in landscape: the episode cards and their two lines still fit the first screen,
    // the logo gives up the room, the plot runs down beside the buttons
    readonly property bool tight: Theme.short
    // under the episode row's lines: the focused card's lift pushes them down
    readonly property real edge: (tight ? 36 : 44) * u
    // tight: smaller buttons and pills rather than the story moving up; one even gap between the rows
    readonly property real bu: u * (tight ? 0.85 : 1)
    readonly property real cardW: 400 * u
    readonly property bool isMovie: item && item.kind === "movie"
    readonly property int tmdbId: !item ? 0 : (item.kind === "episode" ? item.show : item.id)
    property bool inLibrary: false
    property bool libraryReady: false
    property bool libraryBusy: false
    property bool ready: false
    property int revision: 0
    property int libraryRequest: 0
    property bool libraryWanted: false   // pressed before its state was known: done once it is
    // ---- a button pressed before the details are here waits for them (its spinner): a show's play and sources
    // need its next episode
    property string waits: ""
    property bool failed: false          // the details didn't come
    property bool seasonFailed: false
    function press(what) {
        if (details || what !== "info" && (isMovie || !!item && item.kind === "episode")) { waits = ""; run(what); return }
        waits = what
        if (failed) refresh()
    }
    function run(what) {
        if (what === "info") openInfo()
        else if (what === "sources") sources(playTarget())
        else if (trailerFirst) playTrailer()
        else play(playTarget(), null)
    }
    onDetailsChanged: {
        if (!details || !waits) return
        var what = waits
        waits = ""
        // once what's bound to the details caught up
        Qt.callLater(function () { if (page.visible && page.details) page.run(what) })
    }
    onVisibleChanged: if (!visible) { waits = ""; libraryWanted = false }
    Keys.onPressed: function (e) { if (Theme.playKey(e) && !infoOpen) { press("play"); e.accepted = true } }
    function missing() {
        failed = !details
        if (!waits) return
        waits = ""
        notice(qsTr("Couldn't load it. Check the connection and try again."))
    }
    function loadLibrary() {
        libraryReady = false
        var request = ++libraryRequest, want = tmdbId
        if (!want) return
        Api.call("library.state", { kind: isMovie ? "movie" : "show", tmdb: want }, function (ok, d) {
            if (request !== page.libraryRequest) return
            page.libraryReady = ok
            if (ok) page.inLibrary = d.inLibrary
            if (!page.libraryWanted) return
            page.libraryWanted = false
            if (ok) page.toggleLibrary(); else page.notice(qsTr("Couldn't update Library. Try again."))
        })
    }
    function toggleLibrary() {
        if (libraryBusy) return
        if (!libraryReady) { if (!libraryWanted) { libraryWanted = true; loadLibrary() } return }
        var on = !inLibrary, request = ++libraryRequest
        libraryBusy = true
        Api.call("library.set", { kind: isMovie ? "movie" : "show", tmdb: tmdbId, on: on }, function (ok) {
            if (request !== page.libraryRequest) return
            page.libraryBusy = false
            if (ok) page.inLibrary = on
            else page.notice(qsTr("Couldn't update Library. Try again."))
        })
    }
    // once the bindings on item (tmdbId, isMovie) caught up: a handler runs before them
    onItemChanged: if (ready) Qt.callLater(reload)
    readonly property var next: details && details.next ? details.next : null
    // the episode the story talks about: the one in focus in the row, else the one continue plays
    readonly property var episodeShown: {
        var eps = season ? season.episodes || [] : []
        if ((episodes.activeFocus || episodes.snaps) && eps[episodes.currentIndex]) return eps[episodes.currentIndex]
        if (!item || item.kind !== "episode") return null
        var t = playTarget()
        for (var i = 0; i < eps.length; ++i)
            if (eps[i].season === t.season && eps[i].episode === t.episode) return eps[i]
        return null
    }
    signal play(var target, var stream)
    signal sources(var target)
    signal open(var item)
    signal menu(var item, rect at)
    signal back()
    signal notice(string message)
    property var menuItem: null

    // the wheel moves the page in pixels, the focus stays. a key brings what has the focus back
    property bool wheeled: false
    PageWheel { id: wheel; view: scroller }
    function wheelScroll(w) {
        if (infoOpen) { infoPage.wheelScroll(w); return }
        if (page.up) { upright.item.wheelScroll(w); return }
        wheeled = true
        snap = true
        wheel.scroll(w)
        snap = false
    }
    Connections {
        target: Input
        function onPointingChanged() {
            if (Input.pointing || !page.wheeled) return
            wheel.stop()
            page.wheeled = false
            // what has the focus if it's still in view, else the first thing in view
            var all = [actions, seasonsRow, episodes, more].filter(function (s) { return s.visible })
            var seen = all.filter(function (s) {
                var mid = s.y + s.height / 2
                return mid >= scroller.contentY && mid <= scroller.contentY + page.height
            })
            var to = all.filter(function (s) { return s.activeFocus })[0] || null
            if (seen.length && seen.indexOf(to) < 0) {
                to = seen[0]
                to.forceActiveFocus()
                Input.holdKey()
            }
            scroller.contentY = page.restY(to)
        }
    }

    // a show nobody here started yet: the trailer leads (the episodes below still play)
    readonly property bool trailerFirst: !isMovie && !!item && item.kind !== "episode" && !!details && details.started === false
                                         && !!(details.trailer && details.trailer.url)
    // the same as the info page's trailer tile
    function playTrailer() {
        var url = details && details.trailer ? details.trailer.url : ""
        if (!url) return
        // in the app: when it plays to its end, the first episode follows
        if (win.playTrailer(details)) thenFirst = page.trailerFirst ? details.id || true : null
        else Qt.openUrlExternally(url)
    }
    property var thenFirst: null
    Connections {
        target: win
        function onTrailerEnded(done) {
            if (page.thenFirst === null) return
            var go = done && page.visible && !!page.details && page.thenFirst === (page.details.id || true)
            page.thenFirst = null
            if (go) page.play(page.playTarget(), null)
        }
    }
    function playTarget() {
        // !item: the page going away (its bindings run once more)
        if (isMovie || !item) return { kind: "movie", tmdb: tmdbId }
        var n = item.kind === "episode" ? item : next
        // the episode we came for got watched meanwhile: go on from it
        var eps = season ? season.episodes || [] : []
        if (item.kind === "episode") {
            for (var i = 0; i < eps.length; ++i) {
                if (eps[i].season !== item.season || eps[i].episode !== item.episode || eps[i].watched !== true) continue
                if (next && (next.season > item.season || (next.season === item.season && next.episode > item.episode))) n = next
                else if (eps[i + 1]) n = eps[i + 1]
                break
            }
        }
        return { kind: "show", tmdb: tmdbId, season: n ? n.season : 1, episode: n ? n.episode : 1 }
    }
    // back online: what didn't come while it was off
    Connections {
        target: Input
        function onOnlineChanged() { if (Input.online && page.tmdbId && (!page.details || !page.isMovie && !page.season)) page.refresh() }
    }
    // back from playback: progress, watched marks and the next episode, without blanking the page
    function refresh() {
        var request = revision
        loadLibrary()
        if (!tmdbId) return
        failed = false
        Api.call("tmdb.details", { kind: isMovie ? "movie" : "show", id: tmdbId }, function (ok, d) {
            if (request !== page.revision) return
            if (!ok) { page.missing(); return }
            page.details = d
            if (!page.isMovie) page.loadSeason(page.seasonNo)
        })
    }
    function reload() {
        var request = ++revision
        details = null; season = null; libraryBusy = false
        waits = ""; libraryWanted = false; failed = false; seasonFailed = false
        loadLibrary()
        if (!tmdbId) return
        Api.call("tmdb.details", { kind: isMovie ? "movie" : "show", id: tmdbId }, function (ok, d) {
            if (request !== page.revision) return
            if (!ok) { page.missing(); return }
            var back = page.comeBack
            if (back) { more.keepKey = back.key; more.keepIndex = back.index }
            page.details = d
            if (!page.isMovie)
                page.loadSeason(back && (back.zone === "episodes" || back.zone === "seasons") ? back.season : page.playTarget().season)
            // the rows that don't wait for a season
            if (back && (page.isMovie || back.zone === "more" || back.zone === "actions")) page.landBack()
        })
    }
    // land: the card to rest on ("first" or "last"), only for the press that asked for it
    function loadSeason(n, land) {
        seasonNo = n
        var request = revision, fresh = !page.season || page.season.number !== n
        // another season: the row fades out and comes back at its start, no cards sliding across
        var swap = page.season && page.season.number !== n
        if (swap) { epIn.stop(); epOut.restart() }
        Api.call("tmdb.season", { show: tmdbId, season: n }, function (ok, d) {
            if (request !== page.revision || n !== page.seasonNo) return
            page.seasonFailed = !ok
            if (!ok) return
            if (swap) { epOut.stop(); episodes.opacity = 0 }
            page.season = d
            var t = page.playTarget()
            var eps = d.episodes || []
            // another season starts at its first episode: the place in the one before says nothing here
            var at = fresh ? 0 : -1
            for (var i = 0; i < eps.length; ++i)
                if (eps[i].season === t.season && eps[i].episode === t.episode) { at = i; break }
            if (at >= 0) episodes.currentIndex = at
            // stepped over from the season next to it: its first episode (or the last, going back)
            if (land) {
                var last = land === "last"
                episodes.currentIndex = last ? eps.length - 1 : 0
                // once the new cards are laid out, margins kept (positionViewAt* drops them)
                Qt.callLater(function () {
                    episodes.contentX = last ? episodes.originX + episodes.contentWidth - episodes.width + episodes.rightMargin
                                             : episodes.originX - episodes.leftMargin
                })
            }
            if (page.comeBack && page.comeBack.zone === "episodes") episodes.currentIndex = Math.min(page.comeBack.episode, eps.length - 1)
            // a phone: the lit one rests at the left edge
            if (episodes.snaps) Qt.callLater(function () { episodes.restOn(episodes.currentIndex) })
            if (page.comeBack) page.landBack()
            if (swap) Qt.callLater(function () {
                // where the keys would rest it, at once, then the fade
                var step = page.cardW + episodes.spacing
                var end = episodes.originX + episodes.contentWidth - episodes.width + episodes.rightMargin
                episodes.contentX = Math.min(end, episodes.originX - episodes.leftMargin + Math.max(0, episodes.currentIndex - (episodes.snaps ? 0 : 1)) * step)
                epIn.restart()
            })
        })
    }
    NumberAnimation { id: epOut; target: episodes; property: "opacity"; to: 0; duration: 120; easing.type: Easing.InQuad }
    NumberAnimation { id: epIn; target: episodes; property: "opacity"; to: 1; duration: 220; easing.type: Easing.OutCubic }
    // the season after the one shown (the episodes' end tile)
    readonly property var nextSeason: {
        var all = seasonsRow.seasons || []
        for (var i = 0; i < all.length; ++i) if (season && all[i].number === season.number) return all[i + 1] || null
        return null
    }
    // past a season's last episode (or before its first): the season next to it
    // upright builds: the other layout is built too once this one stands, so turning only swaps them
    property bool twin: false
    readonly property bool up: visible ? Theme.pagesUp : Theme.lateUp
    Timer { interval: 1500; running: Desktop.upright && !page.twin && page.visible && !Theme.lowMemory; onTriggered: page.twin = true }
    Connections { target: Theme; function onPagesUpChanged() { if (page.infoOpen) page.closeInfo() } }
    function stepSeason(dir, land) {
        var all = seasonsRow.seasons
        for (var i = 0; i < all.length; ++i) {
            if (all[i].number !== seasonNo) continue
            var to = all[i + dir]
            if (!to) return false
            seasonsRow.currentIndex = i + dir
            loadSeason(to.number, land || (dir > 0 ? "first" : "last"))
            return true
        }
        return false
    }
    // where the page rests for a row with the focus: the buttons, seasons and episodes keep the page as it
    // opened (episodes the bottom row, the whole story above them), only the row below them scrolls it
    function restY(to) { return to === more ? Math.max(0, more.y - page.height * 0.3) : 0 }
    // a title opened from this one: where the focus was, so back lands on it again
    property var comeBack: null
    function mark() {
        return { zone: more.activeFocus ? "more" : episodes.activeFocus ? "episodes" : seasonsRow.activeFocus ? "seasons" : "actions",
                 key: more.keyOf(more.current), index: more.currentIndex, episode: episodes.currentIndex, season: seasonNo }
    }
    function landBack() {
        var back = comeBack
        comeBack = null
        if (!back) return
        var to = back.zone === "more" ? more : back.zone === "episodes" ? episodes : back.zone === "seasons" ? seasonsRow : actions
        if (!to.visible) return
        snap = true
        to.forceActiveFocus()
        snap = false
        Qt.callLater(function () {
            body.forceLayout()
            snap = true
            scroller.contentY = page.restY(to)
            snap = false
        })
    }
    Component.onCompleted: { ready = true; reload() }
    // the page is built once and kept: a new visit starts at the top, on the first button
    property bool snap: false
    function opened() {
        // a new title's rows start at their first card
        more.keepKey = ""
        more.keepIndex = 0
        snap = true
        scroller.contentY = 0
        snap = false
        playBtn.focus = true
        actions.focus = true
    }

    readonly property string playLabel: {
        if (trailerFirst) return qsTr("Play Trailer")
        if (!details) return qsTr("Play")
        if (isMovie) return details.position > 60 ? qsTr("Resume") : qsTr("Play")
        var t = playTarget()
        return (t.season === 1 && t.episode === 1 ? qsTr("Play") : qsTr("Continue")) + "  S" + t.season + " E" + t.episode
    }
    // "HBO · 5 seasons · New episode Sat 5 Dec"
    readonly property string aboutLine: {
        var d = details, f = []
        if (!d) return ""
        if (d.network) f.push(d.network)
        if (d.seasons && d.seasons.length) f.push(Theme.counted(qsTr("%n season(s)", "", d.seasons.length), d.seasons.length))
        if (d.nextAir && d.nextAir.airDate) f.push(qsTr("New episode %1").arg(Theme.day(d.nextAir.airDate)))
        else if (d.status && d.status !== "Released" && d.status !== "Returning Series") f.push(qsTranslate("core", d.status))
        return f.join("  ·  ")
    }

    // the artwork and its shading: also what the buttons' glass refracts
    Item {
        id: art
        visible: !page.up
        anchors.fill: parent
        Image {
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: Math.round(width * Theme.dpr * Theme.backdropScale)
            source: page.up && !page.twin ? "" : page.details && page.details.backdrop ? page.details.backdrop : (page.item ? page.item.backdrop || "" : "")
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 400 } }
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.9) }
                GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0.6) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.42) }
            }
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: parent.height * 0.55
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0) }
                GradientStop { position: 0.6; color: Theme.shade(0.9) }
                GradientStop { position: 1.0; color: Theme.deep }
            }
        }
    }
    GlassSource { id: artGlass; sourceItem: art; live: page.visible && !page.up }

    Flickable {
        id: scroller
        visible: !page.up
        anchors.fill: parent
        contentHeight: body.height
        // a finger drags the page (the rows in it still swipe sideways); keys and the wheel move it themselves
        interactive: Theme.touch
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        onMovementStarted: page.wheeled = true
        Behavior on contentY { enabled: !page.snap && !wheel.running && !scroller.moving; NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }

        Column {
            id: body
            width: parent.width
            spacing: (page.tight ? 22 : 34) * page.u
            // shows: the episode row's two text lines end a margin above the screen edge, whatever
            // the plot's length (never a sliver of the second line peeking in)
            readonly property real underInfo: actions.height + seasonsRow.height + page.cardW * 9 / 16 + 92 * page.u + 4 * body.spacing
            readonly property real headroom: (page.tight ? 36 : 60) * page.u
            Item {
                id: topRoom
                width: 1
                // a movie: a story taller than the logo side takes its extra from up here, so the rows
                // below stay where they are
                height: !seasonsRow.visible ? Math.max(body.headroom, page.height * 0.2 - Math.max(0, info.height - identity.height))
                        : Math.max(body.headroom, page.height - page.edge - (info.height + body.underInfo))
            }

            // identity on the left, the story on the right (room for the whole plot)
            Item {
                id: info
                width: page.width
                // tight: the story's end sits beside the buttons when they leave it the room
                readonly property real lend: page.tight && Theme.marginL + actionsRow.width + 40 * page.u < story.x
                                             ? actions.height + body.spacing : 0
                height: Math.max(identity.height, story.height - lend)
                Column {
                    id: identity
                    x: Theme.marginL
                    anchors.bottom: parent.bottom
                    // ends 40 before the story's column (a narrow window)
                    width: Math.min(page.width * 0.44, page.width - Theme.marginL - Theme.sideMarginL - story.width - 40 * page.u)
                    spacing: (page.tight ? 14 : 20) * page.u
                    // room under the logo: a tall one doesn't sit on the line below.
                    // tight: as tall as what's left over the episode row (never under 90)
                    Logo {
                        TurnMark { key: Desktop.upright ? "logo:" + page.tmdbId : "" }
                        // the back button top left would sit on it: it steps right of the button
                        x: topRoom.height + info.height - identity.height < backButton.y + backButton.height
                           ? backButton.width + 20 * page.u : 0
                        width: Math.min((page.tight ? 460 : 600) * page.u, identity.width - x)
                        height: !page.tight ? 226 * page.u : !seasonsRow.visible ? 170 * page.u
                                : Math.max(90 * page.u, Math.min(200 * page.u, page.height - page.edge - body.headroom - body.underInfo
                                                                 - identity.spacing - metaLine.height))
                        bottomPad: (page.tight ? 8 : 16) * page.u
                        source: page.details && page.details.logo ? page.details.logo : ""
                        loading: !page.details && !page.failed
                        holdsPlace: true
                        title: page.details ? page.details.title : (page.item ? page.item.showTitle || page.item.title || "" : "")
                        titleSize: (page.tight ? 56 : 72) * page.u
                    }
                    MetaLine {
                        id: metaLine
                        item: page.details ? Object.assign({}, page.details, page.isMovie && page.details.position ? { position: page.details.position, duration: page.details.duration } : {}) : null
                        details: page.details
                        // up to the story
                        maxWidth: story.x - identity.x - 24 * page.u
                        SkeletonBar {
                            visible: !page.details && !page.failed
                            anchors.verticalCenter: parent.verticalCenter
                            width: 380 * page.u; height: 24 * page.u; radius: height / 2
                        }
                    }
                }

                TextShade {
                    id: storyShade
                    anchors.fill: parent
                    texts: [tagLine, plotText, starLine, netLine]
                }
                Column {
                    id: story
                    anchors { right: parent.right; rightMargin: Theme.sideMarginL; bottom: parent.bottom; bottomMargin: -info.lend }
                    width: page.width * 0.36
                    spacing: 14 * page.u
                    // the lines round the plot (tight: the plot gets what they leave)
                    readonly property real fixedH: (tagLine.visible ? tagLine.height + spacing : 0)
                                                   + (starLine.visible ? starLine.height + spacing : 0)
                                                   + (netLine.visible ? netLine.height + spacing : 0)
                    // a show keeps this line's place whether an episode is on or not
                    Text {
                        id: tagLine
                        property var shadeRows: []
                        onLineLaidOut: function (line) { storyShade.row(shadeRows, line) }
                        visible: seasonsRow.visible || text !== ""
                        width: parent.width
                        height: seasonsRow.visible ? 34 * page.u : implicitHeight
                        elide: Text.ElideRight
                        wrapMode: seasonsRow.visible ? Text.NoWrap : Text.WordWrap
                        readonly property string epHead: page.episodeShown ? qsTr("Season %1, Episode %2").arg(page.episodeShown.season).arg(page.episodeShown.episode) : ""
                        readonly property string epTitle: page.episodeShown ? page.episodeShown.episodeTitle || "" : ""
                        // a long episode name goes whole into the story's first line instead of being cut
                        readonly property bool titleFits: !epTitle || seasonsRow.visible === false || tagFit.advanceWidth <= width
                        TextMetrics { id: tagFit; font: tagLine.font; text: tagLine.epHead + "  ·  " + tagLine.epTitle }
                        text: page.episodeShown ? epHead + (epTitle && titleFits ? "  ·  " + epTitle : "")
                                                : page.details ? page.details.tagline || "" : ""
                        color: Theme.fg
                        font { family: Theme.display; pixelSize: Theme.fs(26 * page.u); weight: Font.DemiBold }
                    }
                    // the plot sits on the starring line and grows up; past seven lines (fewer on a phone with episodes) it
                    // scrolls slowly inside its box and comes back
                    Item {
                        id: plot
                        width: parent.width
                        // whole lines, measured: the font's line is taller than its pixel size
                        readonly property real line: plotText.lineCount ? plotText.implicitHeight / plotText.lineCount : 32 * page.u
                        readonly property real pad: 14 * page.u
                        // with episodes: as many lines as fit above them (two at least)
                        readonly property real room: page.height - page.edge - body.headroom - body.underInfo + info.lend - story.fixedH
                        // tight movie: four lines and as many more as the room over the page gives (seven at most)
                        // with episodes always what fits: a line more would push the episode row down for that story only
                        readonly property real full: !page.tight && !seasonsRow.visible ? 7 * line + 2 * pad
                                                     : !seasonsRow.visible ? Math.min(7, 4 + Math.max(0, Math.floor((page.height * 0.2 - body.headroom) / line))) * line + 2 * pad
                                                     : Math.max(2 * line, Math.min(7 * line, Math.floor((room - 2 * pad) / line) * line)) + 2 * pad
                        readonly property real tall: plotText.implicitHeight + 2 * pad
                        height: Math.min(tall, full)
                        clip: true
                        readonly property real over: Math.max(0, tall - height)
                        layer.enabled: over > 1
                        // at rest only whole lines show (no sliver of the next one), soft edges while it moves
                        property real open: rollAnim.running || (hand && plotRoll.y < -0.5) ? 1 : 0
                        Behavior on open { NumberAnimation { duration: 220; easing.type: Easing.OutQuad } }
                        layer.effect: ShaderEffect {
                            readonly property real edge: plot.pad / plot.height
                            readonly property real open: plot.open
                            fragmentShader: "qrc:/shaders/fade.frag.qsb"
                        }
                        Item {
                            id: plotRoll
                            width: parent.width
                            height: plotText.implicitHeight + 2 * plot.pad
                            Text {
                                id: plotText
                                property var shadeRows: []
                                onLineLaidOut: function (line) { storyShade.row(shadeRows, line) }
                                y: plot.pad
                                width: parent.width
                                readonly property string plain: page.episodeShown && page.episodeShown.overview ? page.episodeShown.overview : page.details ? page.details.overview || "" : ""
                                readonly property bool titled: !tagLine.titleFits
                                textFormat: titled ? Text.StyledText : Text.PlainText
                                text: !titled ? plain : "<b>" + Theme.escapeHtml(tagLine.epTitle) + "</b>" + (plain ? "<br>" + Theme.escapeHtml(plain) : "")
                                color: Theme.fg
                                font { family: Theme.text; pixelSize: Theme.fs(24 * page.u) }
                                lineHeight: 1.16
                                wrapMode: Text.WordWrap
                            }
                        }
                        // read, roll down, wait, come back, twice: then the screen rests (a page left open drew for ever)
                        property int rolls: 0
                        readonly property bool rolling: on && over > 1 && page.visible && !page.up && !hand
                        // the wheel or a finger moves the story itself (not the page); it stays where it was put
                        property bool hand: false
                        function take() { if (!hand) { hand = true; rollAnim.stop(); rollWait.stop() } }
                        function moveTo(y) { plotRoll.y = Math.max(-over, Math.min(0, y)) }
                        WheelHandler {
                            enabled: plot.over > 1
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: function (e) {
                                plot.take()
                                plot.moveTo(plotRoll.y + (e.pixelDelta.y !== 0 ? e.pixelDelta.y : e.angleDelta.y / 120 * 60 * page.u))
                                e.accepted = true
                            }
                        }
                        DragHandler {
                            enabled: plot.over > 1
                            target: null
                            xAxis.enabled: false
                            acceptedDevices: PointerDevice.TouchScreen
                            grabPermissions: PointerHandler.CanTakeOverFromAnything
                            property real from: 0
                            property real speed: 0
                            onActiveChanged: if (active) { plotCoast.stop(); plot.take(); from = plotRoll.y } else { plotCoast.vel = speed; plotCoast.start() }
                            onTranslationChanged: if (active) plot.moveTo(from + translation.y)
                            onCentroidChanged: if (active) speed = centroid.velocity.y
                        }
                        // the lifted finger's throw coasts on, like the page
                        FrameAnimation {
                            id: plotCoast
                            property real vel: 0
                            onTriggered: {
                                var dt = Math.min(frameTime, 0.05)
                                plot.moveTo(plotRoll.y + vel * dt)
                                vel *= Math.pow(0.998, dt * 1000)
                                if (Math.abs(vel) < 12 || plotRoll.y >= 0 || plotRoll.y <= -plot.over) stop()
                            }
                        }
                        property bool atEnd: false
                        YAnimator {
                            id: rollAnim
                            target: plotRoll
                            easing.type: Easing.InOutSine
                            onFinished: if (plot.rolling && ++plot.rolls < 4) rollWait.restart()
                        }
                        Timer {
                            id: rollWait
                            interval: plot.atEnd ? 3000 : 4500
                            onTriggered: {
                                rollAnim.to = plot.atEnd ? 0 : -plot.over
                                rollAnim.duration = plot.atEnd ? 800 : plot.over / page.u * 55
                                plot.atEnd = !plot.atEnd
                                rollAnim.start()
                            }
                        }
                        onRollingChanged: {
                            if (hand) return
                            rollAnim.stop()
                            rollWait.stop()
                            atEnd = false
                            rolls = 0
                            plotRoll.y = 0
                            if (rolling) rollWait.start()
                        }
                        property bool on: true
                        function reset() { hand = false; on = false; Qt.callLater(function () { plot.on = true }) }
                        onOverChanged: reset()
                        Connections { target: plotText; function onTextChanged() { plot.reset() } }
                    }
                    Text {
                        id: starLine
                        width: parent.width
                        visible: text !== ""
                        elide: Text.ElideRight
                        color: Theme.meta
                        font { family: Theme.text; pixelSize: Theme.fs(21 * page.u) }
                        text: {
                            var c = page.details && page.details.cast ? page.details.cast.slice(0, 4).map(function (p) { return p.name }) : []
                            return c.length ? qsTr("Starring %1").arg(c.join(", ")) : ""
                        }
                    }
                    // the details still coming: the story's lines
                    Column {
                        visible: !page.details && !page.failed
                        width: parent.width
                        spacing: 14 * page.u
                        Repeater {
                            model: [0.92, 1, 0.96, 0.6]
                            SkeletonBar { required property real modelData; width: parent.width * modelData; height: 22 * page.u; radius: height / 2 }
                        }
                    }
                    Text {
                        id: netLine
                        width: parent.width
                        visible: text !== ""
                        elide: Text.ElideRight
                        color: Theme.meta
                        font { family: Theme.text; pixelSize: Theme.fs(21 * page.u); weight: Font.Medium }
                        text: page.aboutLine
                    }
                }
            }

            // actions
            FocusScope {
                id: actions
                x: Theme.marginL
                width: page.width - Theme.marginL - Theme.sideMarginL
                height: (page.tight ? 66 : 90) * page.u
                focus: true
                // back up on the buttons: the page's top (title and all) in view again
                onActiveFocusChanged: if (activeFocus && !Input.pointing) scroller.contentY = 0
                Row {
                    id: actionsRow
                    spacing: 26 * page.bu
                    anchors.verticalCenter: parent.verticalCenter
                    GlassButton {
                        id: playBtn
                        TurnMark { key: "play"; fades: true }
                        primary: true
                        u: page.bu
                        focus: true
                        icon: "play"
                        text: page.playLabel
                        KeyNavigation.right: overBtn.visible ? overBtn : srcBtn
                        loading: page.waits === "play"
                        onClicked: page.press("play")
                    }
                    GlassButton {
                        id: overBtn
                        glass: true
                        source: artGlass
                        u: page.bu
                        visible: !!(page.isMovie && page.details && page.details.position > 60)
                        icon: "back10"
                        text: qsTr("Start Over")
                        KeyNavigation.left: playBtn
                        KeyNavigation.right: srcBtn
                        onClicked: page.play({ kind: "movie", tmdb: page.tmdbId, start: 0 }, null)
                    }
                    GlassButton {
                        id: srcBtn
                        glass: true
                        source: artGlass
                        u: page.bu
                        icon: "list"
                        text: qsTr("Sources")
                        KeyNavigation.left: overBtn.visible ? overBtn : playBtn
                        KeyNavigation.right: wlBtn
                        loading: page.waits === "sources"
                        onClicked: page.press("sources")
                    }
                    GlassButton {
                        id: wlBtn
                        glass: true
                        source: artGlass
                        u: page.bu
                        icon: page.inLibrary ? "check" : "plus"
                        text: qsTr("Library")
                        loading: page.libraryBusy || page.libraryWanted
                        KeyNavigation.left: srcBtn
                        KeyNavigation.right: infoBtn
                        onClicked: page.toggleLibrary()
                    }
                    // more about it: the trailer, the whole story, the cast (Info.qml). a phone: the icon alone
                    GlassButton {
                        id: infoBtn
                        glass: true
                        source: artGlass
                        u: page.bu
                        icon: "info"
                        // short of room too (a tablet held upright): the icon alone
                        text: Desktop.phone || others() + infoWord.advanceWidth + 108 * page.bu > actions.width ? "" : qsTr("Info")
                        // the row without this button (its own width would loop)
                        function others() {
                            var w = 0
                            for (var i = 0; i < actionsRow.children.length; i++) {
                                var c = actionsRow.children[i]
                                if (c !== infoBtn && c.visible) w += c.width + actionsRow.spacing
                            }
                            return w
                        }
                        TextMetrics {
                            id: infoWord
                            text: qsTr("Info")
                            font { family: Theme.display; pixelSize: Theme.fs(27 * page.bu); weight: Font.DemiBold }
                        }
                        loading: page.waits === "info"
                        KeyNavigation.left: wlBtn
                        onClicked: page.press("info")
                    }
                }
                Keys.onDownPressed: (seasonsRow.visible ? seasonsRow : more).forceActiveFocus()
                Keys.onUpPressed: backButton.forceActiveFocus()
            }

            // seasons: text pills
            ListView {
                id: seasonsRow
                // a show's details still coming: the row already holds its place (skeleton pills), nothing jumps
                visible: !page.isMovie && !!page.item && (!page.details && !page.failed || !!page.details && (page.details.seasons || []).length > 0)
                x: Theme.marginL
                width: page.width - Theme.marginL
                height: visible ? (page.tight ? 46 : 60) * page.u : 0
                orientation: ListView.Horizontal
                spacing: 16 * page.bu
                readonly property var seasons: page.details ? page.details.seasons || [] : []
                model: seasons.length
                keyNavigationEnabled: true
                onActiveFocusChanged: {
                    if (!activeFocus) return
                    if (!Input.pointing) scroller.contentY = 0
                    // land on the season that's open, not the first one
                    if (!Input.pointing) for (var i = 0; i < seasons.length; ++i)
                        if (seasons[i].number === page.seasonNo) { currentIndex = i; break }
                }
                delegate: Rectangle {
                    required property int index
                    readonly property var modelData: seasonsRow.seasons[index] || ({})
                    readonly property bool sel: modelData.number === page.seasonNo
                    readonly property bool foc: ListView.isCurrentItem && seasonsRow.activeFocus
                    readonly property bool lit: Theme.lit(foc, sp)
                    height: (page.tight ? 44 : 56) * page.u
                    width: sLabel.implicitWidth + 44 * page.bu
                    radius: height / 2
                    color: lit ? "white" : sel ? Theme.accent : "transparent"
                    Pointer { id: sp }
                    Text {
                        id: sLabel
                        anchors.centerIn: parent
                        text: !modelData.name || /^Season \d+$/.test(modelData.name) ? qsTr("Season %1").arg(modelData.number) : modelData.name
                        color: parent.lit || parent.sel ? Theme.focusFg : Theme.fg2
                        font { family: Theme.display; pixelSize: Theme.fs(25 * page.bu); weight: Font.DemiBold }
                    }
                }
                // the shoulder buttons go through them
                Row {
                    x: seasonsRow.contentWidth + 24 * page.u
                    height: (page.tight ? 44 : 56) * page.u
                    spacing: 10 * page.u
                    visible: Theme.padHints && seasonsRow.count > 1 && Theme.marginL + x + width < page.width - Theme.sideMarginL
                    KeyHint { key: "RW"; u: page.bu * 0.82; anchors.verticalCenter: parent.verticalCenter }
                    KeyHint { key: "FF"; u: page.bu * 0.82; anchors.verticalCenter: parent.verticalCenter }
                }
                Row {
                    visible: seasonsRow.count === 0
                    spacing: seasonsRow.spacing
                    Repeater {
                        model: [190, 190, 190]
                        SkeletonBar {
                            required property real modelData
                            width: modelData * page.bu
                            height: (page.tight ? 44 : 56) * page.u
                            radius: height / 2
                        }
                    }
                }
                Keys.onReturnPressed: if (seasons.length) page.loadSeason(seasons[currentIndex].number)
                Keys.onUpPressed: { actions.forceActiveFocus(); scroller.contentY = 0 }
                Keys.onDownPressed: episodes.forceActiveFocus()
            }

            ListWheel { view: seasonsRow; across: true }
            ListWheel { id: epWheel; view: episodes; across: true; cards: true; restX: Theme.marginL + page.cardW + 44 * page.u; cardW: page.cardW }
            ListView {
                id: episodes
                visible: seasonsRow.visible
                width: page.width
                height: visible ? page.cardW * 9 / 16 + 150 * page.u : 0
                orientation: ListView.Horizontal
                leftMargin: Theme.marginL
                // a phone: the last card can come to the left edge too (it's the lit one there)
                rightMargin: snaps ? Math.max(Theme.sideMarginL, width - Theme.marginL - page.cardW) : Theme.sideMarginL
                spacing: 44 * page.u
                // phones: the leftmost episode is always the lit one (its story above). a finger's scroll comes to
                // rest on a card's edge, then it's lit (ring, story) once it stands still
                readonly property bool snaps: Desktop.phone
                property bool resting: true
                readonly property real stepX: page.cardW + spacing
                function xFor(i) { return originX - leftMargin + i * stepX }
                function restOn(i) { snapAnim.stop(); contentX = Math.min(xFor(i), originX + contentWidth + rightMargin - width); resting = true }
                function settle() {
                    var i = Math.max(0, Math.min(count - 1, Math.round((contentX - originX + leftMargin) / stepX)))
                    snapAnim.to = xFor(i)
                    snapAnim.lit = i
                    snapAnim.duration = 220
                    snapAnim.easing.type = Easing.OutCubic
                    snapAnim.restart()
                }
                // a tap on another card brings it to the left, lit
                function goTo(i) {
                    forceActiveFocus()
                    resting = false
                    snapAnim.stop()
                    snapAnim.to = Math.min(xFor(i), originX + contentWidth + rightMargin - width)
                    snapAnim.lit = i
                    snapAnim.duration = 340
                    snapAnim.easing.type = Easing.OutCubic
                    snapAnim.restart()
                }
                function playAt(i) {
                    var e = eps[i]
                    if (e) page.play({ kind: "show", tmdb: page.tmdbId, season: e.season, episode: e.episode }, null)
                }
                function sourcesAt(i) {
                    var e = eps[i]
                    if (e) page.sources({ kind: "show", tmdb: page.tmdbId, season: e.season, episode: e.episode })
                }
                NumberAnimation {
                    id: snapAnim
                    property int lit: 0
                    target: episodes; property: "contentX"; duration: 220; easing.type: Easing.OutCubic
                    onFinished: {
                        // the list scrolls to its current item at once: kept where it is
                        var x = episodes.contentX
                        episodes.currentIndex = lit
                        episodes.contentX = x
                        episodes.resting = true
                    }
                }
                onMovementStarted: if (snaps) { snapAnim.stop(); resting = false }
                // a throw: where it would come to rest, the card nearest it, and straight there with its
                // speed (no slow coast first, then the snap)
                onFlickStarted: {
                    if (!snaps) return
                    var v = horizontalVelocity
                    var far = contentX + v * Math.abs(v) / (2 * Math.max(1, flickDeceleration))
                    var i = Math.max(0, Math.min(count - 1, Math.round((far - originX + leftMargin) / stepX)))
                    var to = xFor(i)
                    cancelFlick()
                    snapAnim.stop()
                    snapAnim.to = to
                    snapAnim.lit = i
                    // out-quad starts at 2 d / t: the throw's own speed
                    snapAnim.duration = Math.max(160, Math.min(360, 2000 * Math.abs(to - contentX) / Math.max(1, Math.abs(v))))
                    snapAnim.easing.type = Easing.OutQuad
                    snapAnim.restart()
                }
                onMovementEnded: if (snaps && !snapAnim.running) settle()
                readonly property var eps: page.season ? page.season.episodes || [] : []
                model: page.up && !page.twin ? 0 : eps.length
                cacheBuffer: (Theme.lowMemory ? 500 : 1200) * page.u
                keyNavigationEnabled: true
                // the focus rests on the second card, so the one before stays in view
                highlightRangeMode: Input.pointing ? ListView.NoHighlightRange : ListView.ApplyRange
                preferredHighlightBegin: epWheel.heldAt >= 0 ? epWheel.heldAt : epWheel.restX
                preferredHighlightEnd: preferredHighlightBegin + page.cardW
                highlightMoveDuration: 380
                highlightMoveVelocity: -1
                onActiveFocusChanged: if (activeFocus && !Input.pointing) scroller.contentY = 0
                // the season still coming (first open): its cards' places, the same size
                Row {
                    // on the view itself (an empty list's content isn't moved by its margin)
                    parent: episodes
                    x: episodes.leftMargin
                    visible: episodes.count === 0 && !page.seasonFailed
                    spacing: episodes.spacing
                    Repeater {
                        model: Math.max(0, Math.ceil(episodes.width / (page.cardW + episodes.spacing)))
                        Skeleton { style: "wide"; cardW: page.cardW }
                    }
                }
                delegate: Item {
                    required property int index
                    readonly property var modelData: episodes.eps[index] || ({})
                    width: page.cardW
                    height: episodes.height
                    Card {
                        id: epCard
                        turnKey: "ep:" + modelData.season + ":" + modelData.episode
                        style: "episode"
                        wideW: page.cardW
                        media: Object.assign({ kind: "episode" }, modelData, {
                            label: modelData.episode + ".  " + (modelData.episodeTitle || qsTr("Episode %1").arg(modelData.episode)),
                            sublabel: [modelData.runtime ? Theme.runtime(modelData.runtime) : "", modelData.airDate ? Qt.formatDate(new Date(modelData.airDate), "d MMM yyyy") : ""].filter(function (x) { return x }).join("  ·  ")
                        })
                        focused: parent.ListView.isCurrentItem && episodes.activeFocus
                        outlined: episodes.snaps && episodes.resting && parent.ListView.isCurrentItem
                        // phones: only the lit one plays, any other is picked first
                        ownTap: episodes.snaps && Theme.touch
                        onTapped: if (parent.index === episodes.currentIndex) { Desktop.haptic("soft"); episodes.playAt(parent.index) } else { Desktop.haptic("select"); episodes.goTo(parent.index) }
                        onHeld: if (!toast.trigger()) episodes.sourcesAt(parent.index)
                    }
                    Rectangle {
                        visible: modelData.watched === true
                        anchors { right: parent.right; top: parent.top; margins: 14 * page.u }
                        width: 40 * page.u; height: width; radius: width / 2
                        color: Qt.rgba(0, 0, 0, 0.55)
                        scale: epCard.lifted ? 1.1 : 1
                        Symbol { anchors.centerIn: parent; width: 26 * page.u; height: width; name: "check"; weight: 2.6; color: "white" }
                    }
                }
                Keys.onReturnPressed: playAt(currentIndex)
                Keys.onPressed: function (e) {
                    if (Theme.skip(e, episodes, Math.max(1, Math.floor((width - Theme.marginL) / (page.cardW + spacing)) - 1))) return
                    if (Theme.playKey(e)) { playAt(currentIndex); e.accepted = true }
                }
                Keys.onMenuPressed: if (!toast.trigger()) sourcesAt(currentIndex)     // menu = the toast's undo first
                Keys.onUpPressed: seasonsRow.forceActiveFocus()
                Keys.onDownPressed: more.forceActiveFocus()
                Keys.onRightPressed: function (e) { e.accepted = currentIndex === count - 1 && page.stepSeason(1) }
                Keys.onLeftPressed: function (e) { e.accepted = currentIndex === 0 && page.stepSeason(-1) }
                // scrolled to the end: the next season, a tap away
                footer: Item {
                    // a short season: the tile at the right edge of the safe area, not right after the last card
                    // (the right edge in line with the story: the rail's room is on the left only)
                    readonly property real room: episodes.width - Theme.marginL - Theme.sideMarginL - episodes.count * (page.cardW + episodes.spacing) + episodes.spacing
                    width: page.nextSeason ? Math.max(240 * page.u + episodes.spacing, room) : 0
                    height: episodes.height
                    visible: page.nextSeason !== null
                    // a flat fill like the buttons at rest (glass in the scene would blur itself back in); the
                    // mouse lights it white like a button (GlassButton's one eased step), a finger sinks it
                    Item {
                        id: nextTile
                        x: parent.width - width
                        width: 240 * page.u
                        height: page.cardW * 9 / 16
                        readonly property bool lit: Theme.touch ? nextPt.down : Theme.hover(nextPt)
                        property real k: lit ? 1 : 0
                        Behavior on k { NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                        readonly property color ink: Qt.tint(Theme.fg, Qt.rgba(Theme.focusFg.r, Theme.focusFg.g, Theme.focusFg.b, k))
                        scale: 1 + (Theme.touch ? 0.04 : 0.06) * k
                        RectangularShadow {
                            anchors.fill: parent
                            radius: 28 * page.u
                            offset.y: 14 * page.u
                            blur: 36 * page.u
                            color: Qt.rgba(0, 0, 0, 0.5)
                            opacity: nextTile.k
                            visible: nextTile.k > 0 && !Theme.touch
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 28 * page.u
                            color: Qt.rgba(1, 1, 1, 0.14)
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 28 * page.u
                            color: "white"
                            opacity: Theme.touch ? 0.1 * nextTile.k : nextTile.k
                            visible: nextTile.k > 0
                        }
                        Column {
                            anchors.centerIn: parent
                            spacing: 14 * page.u
                            Symbol { anchors.horizontalCenter: parent.horizontalCenter; width: 34 * page.u; height: width; name: "chevronright"; weight: 2.4; color: Theme.touch ? Theme.fg : nextTile.ink }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: qsTr("Next Season")
                                color: Theme.touch ? Theme.fg : nextTile.ink
                                font { family: Theme.text; pixelSize: Theme.fs(26 * page.u); weight: Font.DemiBold }
                            }
                        }
                        Pointer { id: nextPt; okKey: false; takesFocus: false; sinks: !Theme.touch; tick: "soft"; onTapped: page.stepSeason(1) }
                    }
                }
                // a finger pulling on past either end
                onDragEnded: {
                    if (horizontalOvershoot > 90 * page.u) page.stepSeason(1)
                    else if (horizontalOvershoot < -90 * page.u) page.stepSeason(-1)
                }
            }

            MediaRow {
                id: more
                width: page.width
                title: qsTr("More Like This")
                style: "poster"
                optionsEnabled: true
                menuItem: page.menuItem
                onMenu: function (it, index, at) { page.menu(it, at) }
                items: page.details && !(page.up && !page.twin) ? page.details.more || [] : []
                visible: items.length > 0
                onActiveFocusChanged: if (activeFocus && !Input.pointing) scroller.contentY = Math.max(0, y - page.height * 0.3)
                onActivated: function (it) { page.open(it) }
                Keys.onUpPressed: (episodes.visible ? episodes : actions).forceActiveFocus()
            }
            Item { width: 1; height: 80 * page.u }
        }
        // over the column (not in it): the episodes' page arrows
        RowArrows {
            view: episodes
            visible: episodes.visible
            restSlot: 1
            cardW: page.cardW
            artH: page.cardW * 9 / 16
        }
        // and its scroll bar under the cards' lines (the mouse, a finger moving the row; never the keys)
        ScrollBarX {
            view: episodes
            x: Theme.marginL
            width: episodes.width - Theme.marginL - Theme.sideMarginL
            y: episodes.y + page.cardW * 9 / 16 + 112 * page.u
        }
    }
    // the way back: top left, wherever the page is scrolled (keys reach it going up from the buttons, like
    // the player's). scrolled, the page slides under a shade like under a toolbar
    Rectangle {
        width: page.width
        // soft: lighter at the top and eased out over a longer way (no line where it ends)
        height: 240 * page.u
        visible: opacity > 0
        opacity: scroller.contentY > 20 * page.u && !page.up ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.62) }
            GradientStop { position: 0.25; color: Qt.rgba(0, 0, 0, 0.46) }
            GradientStop { position: 0.5; color: Qt.rgba(0, 0, 0, 0.26) }
            GradientStop { position: 0.75; color: Qt.rgba(0, 0, 0, 0.09) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0) }
        }
    }
    // over the whole page; back closes it first (Main.back)
    Info {
        id: infoPage
        anchors.fill: parent
        z: 10
        onClosed: infoBtn.forceActiveFocus()
    }
    readonly property bool infoOpen: infoPage.visible && infoPage.opacity > 0.5
    function factsOf(x) { return infoPage.factsOf(x) }
    function openInfo() { thenFirst = null; if (details) infoPage.open(details) }
    function closeInfo() { infoPage.close() }
    RoundButton {
        id: backButton
        visible: !page.up
        // in line with play under it
        x: Theme.marginL
        y: 40 * page.u
        size: 72
        icon: "chevronleft"
        source: artGlass
        lit: activeFocus && !Theme.pointing
        onClicked: page.back()
        Keys.onReturnPressed: page.back()
        Keys.onEnterPressed: page.back()
        Keys.onDownPressed: actions.forceActiveFocus()
        Keys.onRightPressed: actions.forceActiveFocus()
    }
    // a phone held upright: the same title drawn its own way
    Loader {
        id: upright
        width: Theme.landH; height: Theme.landW
        active: page.up || page.twin
        visible: page.up
        sourceComponent: UprightDetails { host: page }
    }
}
