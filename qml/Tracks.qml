import QtQuick
import QtQuick.Effects

// subtitle or audio picker during playback: a small glass popover above the button that opened it
FocusScope {
    id: tr
    readonly property real u: Theme.u
    visible: false
    property string kind: "sub"          // sub | audio
    property real anchorX: Theme.margin  // left edge of the subtitles + audio buttons
    property real anchorW: 470 * u       // their width together
    signal closed()
    signal addFile()
    signal timing()
    // every subtitle for this video by language, the viewer's first ("mine"): the core's list, asked in the
    // background as the video starts and kept for it, so the menu opens full. asked again as it opens and when
    // the player's tracks change; the lines only move when the answer differs. null until the first answer
    property var all: null
    property string allJson: ""
    property int allSeq: 0
    property bool allFailed: false
    property bool expanded: false        // the "All Subtitles" line opened under the main list
    function refreshAll(quiet) {
        var seq = ++allSeq
        Api.call("playback.allSubs", { tracks: Player.subtitleTracks }, function (ok, d) {
            if (seq !== tr.allSeq) return
            // a failed look keeps what's there (and says nothing before the menu was ever opened)
            if (!ok && (tr.all || quiet)) return
            var v = ok ? d : { groups: [] }
            var j = JSON.stringify(v)
            if (j === tr.allJson) return
            tr.allJson = j
            tr.allFailed = !ok
            tr.all = v
        })
    }
    Connections {
        target: Player
        function onItemChanged() { tr.allSeq++; tr.all = null; tr.allJson = ""; tr.allFailed = false; prefetch.restart() }
        function onTracksChanged() { if (tr.visible && tr.kind === "sub") Qt.callLater(tr.refreshAll); else prefetch.restart() }
    }
    // the tracks settle a moment after the video starts: then it's asked, out of sight
    Timer { id: prefetch; interval: 2500; onTriggered: tr.refreshAll(true) }
    function pickAll(l) {
        var info = (Player.subtitleTracks || []).filter(function (t) { return t.id === l.track })[0]
        Api.call("playback.pickSub", { key: l.key, track: l.track, trackInfo: info }, function (ok, d) {
            if (!ok) { toast.show(qsTr("Those subtitles didn't load")); return }
            if (d.select) Player.setSubtitleTrack(d.select)
            Api.call("playback.trackPick", { kind: "sub", off: false }, function () {})
            toast.show(qsTr("Subtitles: %1").arg(Theme.langName(l.lang) || qsTr("On")))
        })
        close()
    }
    readonly property var sizes: [80, 100, 125, 150]
    function sizeName(n) {
        return n <= 80 ? qsTr("Small") : n <= 100 ? qsTr("Normal") : n <= 125 ? qsTr("Large") : qsTr("Larger")
    }
    function open(k, x, w) {
        kind = k || "sub"
        expanded = false
        if (x !== undefined) anchorX = x
        if (w !== undefined && w > 0) anchorW = w
        visible = true
        // the one on is under All Subtitles: open at it
        if (kind === "sub" && lines.some(function (l) { return l.kind === "more" && l.on })) expanded = true
        list.was = -1
        list.currentIndex = firstSelected()
        list.remember()
        list.forceActiveFocus()
        if (kind === "sub") refreshAll()
    }
    function close() { visible = false; closed() }
    function subKind(codec) {
        return codec === "hdmv_pgs_subtitle" || codec === "dvd_subtitle" || codec === "dvb_subtitle" ? qsTr("Image") : ""
    }
    // where a downloaded one came from, by the name the core saved it under
    function siteOf(file) {
        var f = String(file || "").replace(/^.*[\\/]/, "")
        return /^org-/.test(f) ? "OpenSubtitles.org" : /^titlovi-/.test(f) ? "Titlovi.com" : /^sa-/.test(f) ? qsTr("Subtitle addon") : "OpenSubtitles"
    }
    function groupOf(name) {
        var m = /-([A-Za-z0-9]{2,})(\.[a-z]{2,4})?$/.exec(name || "")
        return m ? m[1] : ""
    }
    function audioFormat(t) {
        var c = { eac3: "Dolby Digital+", ac3: "Dolby Digital", truehd: "Dolby TrueHD", dts: "DTS", aac: "AAC", opus: "Opus", flac: "FLAC", mp3: "MP3" }[t.codec] || (t.codec || "").toUpperCase()
        var ch = t.channels === 8 ? "7.1" : t.channels === 6 ? "5.1" : t.channels === 2 ? qsTr("Stereo") : t.channels === 1 ? qsTr("Mono") : ""
        return [c, ch].filter(function (x) { return x }).join(" ")
    }
    readonly property var lines: {
        var out = [], seen = {}
        if (kind === "audio") {
            out.push({ header: true, label: qsTr("Audio") })
            Player.audioTracks.forEach(function (t) {
                var label = Theme.langName(t.lang)
                seen[label] = (seen[label] || 0) + 1
                out.push({ kind: "audio", id: t.id, lang: t.lang || "", label: seen[label] > 1 && !t.title ? label + " " + seen[label] : label,
                           detail: [t.title, tr.audioFormat(t)].filter(function (x) { return x }).join("  ·  "), selected: t.selected })
            })
            return out
        }
        out.push({ header: true, label: qsTr("Subtitles") })
        var tracks = Player.subtitleTracks || []
        out.push({ kind: "sub", id: 0, label: qsTr("Off"), selected: !tracks.some(function (t) { return t.selected }) })
        var byId = {}, numbered = {}
        tracks.forEach(function (t) { byId[t.id] = t })
        // timed: the core held it against the video's own subtitle times
        function trackLine(t, timed) {
            var known = t.lang && t.lang !== "und"
            var label = (known ? Theme.langName(t.lang) : qsTr("Subtitles")) + (t.forced ? " · " + qsTr("Forced") : t.sdh ? " · SDH" : "")
            // the same language twice without a title: number them
            numbered[label] = (numbered[label] || 0) + 1
            // an added one: where it's from and the release it was made for, not its file name
            var mine = t.external && /[\\/]import-[^\\/]+$/.test(t.file || "")
            // downloads live in the cache's subs folder, anything else sits next to the video
            var os = t.external && !mine && /[\\/]subs[\\/][^\\/]+$/.test(t.file || "")
            var made = os ? tr.groupOf(t.title) : ""
            var detail = (mine ? [t.title] : os ? [tr.siteOf(t.file), timed ? qsTr("Fits this video") : made ? qsTr("made for %1").arg(made) : ""]
                          : t.external ? [qsTr("Next to the video")]
                          : [t.title, tr.subKind(t.codec), qsTr("In the video")]).filter(function (x) { return x }).join("  ·  ")
            return { kind: "sub", id: t.id, label: numbered[label] > 1 && !t.title ? label + " " + numbered[label] : label, detail: detail, selected: t.selected }
        }
        function foundLine(x, i) {
            var bits = [qsTranslate("core", x.provider)]
            if (x.fit) bits.push(qsTr("Fits this video"))
            else if (x.made) bits.push(qsTr("made for %1").arg(x.made))
            if (x.hi) bits.push("SDH")
            if (x.translated) bits.push(qsTr("Machine translated"))
            if (x.downloads > 0) bits.push(qsTr("%n downloads", "", x.downloads))
            return { kind: "pick", id: x.key, key: x.key, track: x.track, lang: x.lang,
                     label: Theme.langName(x.lang) || qsTr("Subtitles"), detail: bits.join("  ·  ") }
        }
        var rest = []                     // [{lang, lines}] for the expand
        if (!all) {
            // still asking: the player's own tracks as they are
            tracks.forEach(function (t) { out.push(trackLine(t)) })
            out.push({ kind: "wait", id: -5, label: qsTr("Looking for subtitles…"), dim: true })
        } else {
            // your languages first: the video's own tracks in them, what the app put on, and the best two
            // found online each. a pick from the rest stays there, so no line ever moves
            var shown = {}
            all.groups.forEach(function (g) {
                var more = []
                var online = 0
                g.items.forEach(function (x, i) {
                    var t = x.track !== undefined && x.track !== null ? byId[x.track] : null
                    if (t) shown["sub:" + t.id] = true    // listed here, in the main list or under All Subtitles
                    var line = t ? trackLine(t, x.timed) : foundLine(x, i)
                    if (g.mine && (x.own || x.auto || online++ < 2)) out.push(line)
                    else more.push(line)
                })
                if (more.length) rest.push({ lang: g.lang, lines: more })
            })
            // a track the list didn't cover (a file without a language, say)
            tracks.forEach(function (t) { if (!shown["sub:" + t.id] && !t.external) rest.push({ lang: "", lines: [trackLine(t)] }) })
            if (!all.groups.some(function (g) { return g.mine }) && !tracks.length)
                out.push({ kind: "wait", id: -5, label: tr.allFailed ? qsTr("Couldn't look for subtitles") : qsTr("No subtitles in your languages"), dim: true })
        }
        if (tracks.some(function (t) { return t.selected }))
            out.push({ kind: "timing", id: -3, label: qsTr("Subtitle Timing"),
                       detail: Player.subDelay ? Theme.signedSecs(Player.subDelay) : qsTr("Move them earlier or later") })
        out.push({ kind: "size", id: -6, label: qsTr("Subtitle Size"), detail: qsTr("For this title"), valueText: tr.sizeName(Player.subSize) })
        out.push({ kind: "file", id: -2, label: qsTr("Add Subtitle File"), detail: qsTr("An .srt or .ass file of your own") })
        var n = rest.reduce(function (a, g) { return a + g.lines.length }, 0)
        if (n > 0) {
            // the one on is in there: the dot says so from outside too
            var on = null
            rest.forEach(function (g) { g.lines.forEach(function (l) { if (l.selected) on = l }) })
            out.push({ kind: "more", id: -4, label: qsTr("All Subtitles"), on: !!on,
                       detail: on ? [on.label, on.detail].filter(function (x) { return x }).join("  ·  ") : qsTr("%n more, by language", "", n) })
            if (expanded) rest.forEach(function (g) {
                out.push({ header: true, label: g.lang ? Theme.langName(g.lang) : qsTr("Other") })
                g.lines.forEach(function (l) { out.push(l) })
            })
        }
        return out
    }
    // the panel fits its lines (toggle 84 / 108 with a detail, headers 84)
    readonly property real linesHeight: {
        var h = 0
        for (var i = 0; i < lines.length; ++i) h += lines[i].header ? 84 : lines[i].detail ? 108 : 84
        return h * u
    }
    function firstSelected() {
        for (var i = 0; i < lines.length; ++i) if (!lines[i].header && lines[i].selected) return i
        for (i = 0; i < lines.length; ++i) if (!lines[i].header) return i
        return 1
    }

    function focusList() { list.forceActiveFocus() }
    function back() { close() }
    Keys.onEscapePressed: back()
    Keys.onBackPressed: back()

    MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton; onClicked: tr.close() }
    Glass {
        id: panel
        kind: "panel"
        // as wide as the buttons under it, never so narrow the lines get cut (one short button on a phone)
        width: Math.min(tr.width - Theme.margin - Theme.sideMargin, Math.max(tr.anchorW, (tr.kind === "sub" ? 760 : 560) * tr.u))
        // from its pills, never past the right margin (a phone: the subtitle pill sits far right)
        x: Math.max(Theme.margin, Math.min(tr.anchorX, tr.width - Theme.sideMargin - width))
        // bottom sits just above the osd's button row
        y: tr.height - 140 * tr.u - height
        height: Math.min(tr.height - 200 * tr.u, tr.linesHeight + 32 * tr.u)
        radius: 40 * tr.u
    }
    MouseArea { anchors.fill: panel; hoverEnabled: true; acceptedButtons: Qt.AllButtons }
    ListWheel { view: list }
    Rectangle { id: listMask; anchors.fill: list; radius: 24 * tr.u; visible: false; layer.enabled: true }
    ListView {
        id: list
        // 16 all round: the rows' 24 radius + 16 = the panel's 40, corners stay concentric
        anchors { fill: panel; margins: 16 * tr.u }
        clip: true
        // the clip follows the panel's round corners (a flat one cut a lit row square); a layer only while cut
        layer.enabled: contentHeight > height + 1
        layer.effect: MultiEffect { maskEnabled: true; maskSource: listMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
        model: tr.lines
        // tracks arriving rebuild the list: stay on the same line (a finger or mouse: where it was scrolled to)
        property var keep: null
        property real was: -1
        onContentYChanged: if (contentY > 0) was = contentY
        function remember() { var l = tr.lines[currentIndex]; keep = l && !l.header ? l.kind + ":" + l.id : null }
        onModelChanged: {
            var k = keep, at = Input.pointing ? was : -1
            for (var i = 0; i < tr.lines.length; ++i)
                if (!tr.lines[i].header && tr.lines[i].kind + ":" + tr.lines[i].id === k) {
                    currentIndex = i
                    Qt.callLater(function () {
                        if (at < 0) { list.positionViewAtIndex(list.currentIndex, ListView.Contain); return }
                        list.contentY = at
                        list.returnToBounds()
                    })
                    keep = k
                    return
                }
        }
        keyNavigationEnabled: true
        highlightRangeMode: Input.pointing ? ListView.NoHighlightRange : ListView.ApplyRange
        preferredHighlightBegin: 100 * tr.u
        preferredHighlightEnd: height - 120 * tr.u
        highlightMoveDuration: 160
        highlightMoveVelocity: -1
        Keys.onReturnPressed: {
            var l = tr.lines[currentIndex]
            if (!l || l.header) return
            if (l.kind === "file") { tr.close(); tr.addFile(); return }
            if (l.kind === "timing") { tr.close(); tr.timing(); return }
            if (l.kind === "more") { tr.expanded = !tr.expanded; return }
            if (l.kind === "size") {
                subSizes.open({ title: qsTr("Subtitle Size"), detail: qsTr("For this title"), current: String(Player.subSize),
                                options: tr.sizes.map(function (n) { return { id: String(n), label: tr.sizeName(n) } }),
                                pick: function (id) { Player.setSubSize(parseInt(id)) } })
                return
            }
            if (l.kind === "wait") return
            if (l.kind === "pick") { tr.pickAll(l); return }
            if (l.kind === "sub") Player.setSubtitleTrack(l.id); else Player.setAudioTrack(l.id)
            // kept for the show's next episodes (the core ignores movies); a subtitle with this file at once
            var info = l.kind === "sub" && l.id !== 0 ? (Player.subtitleTracks || []).filter(function (t) { return t.id === l.id })[0] : null
            Api.call("playback.trackPick", l.kind === "sub" ? { kind: "sub", off: l.id === 0, track: info || null } : { kind: "audio", lang: l.lang }, function () {})
            tr.close()
        }
        Keys.onUpPressed: function (e) { var i = currentIndex - 1; while (i >= 0 && tr.lines[i].header) i--; if (i >= 0) { currentIndex = i; remember() } }
        Keys.onDownPressed: function (e) { var i = currentIndex + 1; while (i < count && tr.lines[i].header) i++; if (i < count) { currentIndex = i; remember() } }
        delegate: Loader {
            required property var modelData
            required property int index
            width: list.width
            sourceComponent: modelData.header ? head : line
            Component {
                id: head
                Text {
                    height: 84 * tr.u
                    leftPadding: 30 * tr.u
                    bottomPadding: 22 * tr.u
                    verticalAlignment: Text.AlignBottom
                    text: modelData.label
                    color: Theme.fg2
                    font { family: Theme.display; pixelSize: Theme.fs(28 * tr.u); weight: Font.Bold }
                }
            }
            Component {
                id: line
                Toggle {
                    label: modelData.label
                    detail: modelData.detail || ""
                    checkable: false
                    grow: 1                     // a lift would eat the inset and crowd the corners
                    dim: !!modelData.dim
                    value: modelData.kind === "more" ? (tr.expanded ? "⌃" : "⌄") : modelData.kind === "size" ? modelData.valueText
                           : modelData.kind === "file" || modelData.kind === "timing" ? "›" : ""
                    dot: modelData.selected === true || (modelData.kind === "more" && modelData.on && !tr.expanded)
                    focused: list.currentIndex === index && list.activeFocus
                    slides: slide.enabled
                    pressed: slide.at === index
                }
            }
        }
    }
    Slide { id: slide; view: list; skips: function (i) { return !tr.lines[i] || !!tr.lines[i].header } }
}
