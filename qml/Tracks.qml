import QtQuick
import QtQuick.Effects

// subtitle or audio picker during playback: a small glass popover above the button that opened it
FocusScope {
    id: tr
    readonly property real u: Theme.u
    visible: false
    property string kind: "sub"          // sub | audio | all (every subtitle found, by language)
    property real anchorX: Theme.margin  // left edge of the subtitles + audio buttons
    property real anchorW: 470 * u       // their width together
    signal closed()
    signal addFile()
    signal timing()
    property var all: null                // the "all subtitles" answer (null while it's asked)
    property bool allFailed: false
    function openAll() {
        all = null
        allFailed = false
        kind = "all"
        list.currentIndex = 1
        list.keep = null
        Api.call("playback.allSubs", { tracks: Player.subtitleTracks }, function (ok, d) {
            if (tr.kind !== "all") return
            tr.allFailed = !ok
            tr.all = ok ? d : { groups: [] }
            list.currentIndex = tr.firstSelected()
            list.remember()
        })
    }
    function pickAll(l) {
        var info = (Player.subtitleTracks || []).filter(function (t) { return t.id === l.track })[0]
        Api.call("playback.pickSub", { key: l.key, track: l.track, trackInfo: info }, function (ok, d) {
            if (!ok) { toast.show(qsTr("Those subtitles didn't load")); return }
            if (d.select) Player.setSubtitleTrack(d.select)
            toast.show(qsTr("Subtitles: %1").arg(Theme.langName(l.lang) || qsTr("On")))
        })
        close()
    }
    property string search: ""            // "" | searching | none | added | failed
    Connections {
        target: Player
        function onItemChanged() { tr.search = "" }
    }
    function sayNone() { toast.show(qsTr("No subtitles in your languages for this one"), "", null, 5) }
    function searchSubs() {
        if (search === "searching") return
        // already asked: nothing new until the next title
        if (search === "none") { sayNone(); return }
        search = "searching"
        win.holdForSubs()
        Api.call("playback.searchSubs", {}, function (ok, d) {
            win.releaseSubs()
            tr.search = !ok ? "failed" : d.count > 0 ? "added" : "none"
            if (tr.search === "none") tr.sayNone()
            else if (tr.search === "failed") toast.show(qsTr("OpenSubtitles isn't answering, try again in a bit"), "", null, 5)
        })
    }
    function open(k, x, w) {
        kind = k || "sub"
        if (x !== undefined) anchorX = x
        if (w !== undefined && w > 0) anchorW = w
        visible = true
        list.currentIndex = firstSelected()
        list.remember()
        list.forceActiveFocus()
    }
    function close() { visible = false; closed() }
    function subKind(codec) {
        return codec === "hdmv_pgs_subtitle" || codec === "dvd_subtitle" || codec === "dvb_subtitle" ? qsTr("Image") : ""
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
        if (kind === "all") {
            out.push({ header: true, label: qsTr("All Subtitles") })
            if (!all) { out.push({ kind: "wait", id: -5, label: qsTr("Looking for subtitles…"), dim: true }); return out }
            if (!all.groups.length) { out.push({ kind: "wait", id: -5, label: allFailed ? qsTr("Couldn't look for subtitles") : qsTr("No subtitles found for this one"), dim: true }); return out }
            all.groups.forEach(function (g) {
                out.push({ header: true, label: g.lang ? Theme.langName(g.lang) : qsTr("Other") })
                g.items.forEach(function (x, i) {
                    var bits = [qsTranslate("core", x.provider)]
                    if (x.fit) bits.push(qsTr("Fits this video"))
                    else if (x.made) bits.push(qsTr("made for %1").arg(x.made))
                    if (x.hi) bits.push("SDH")
                    if (x.translated) bits.push(qsTr("Machine translated"))
                    if (x.downloads > 0) bits.push(qsTr("%n downloads", "", x.downloads))
                    if (x.auto) bits.push(qsTr("Picked for you"))
                    out.push({ kind: "pick", id: g.lang + ":" + i, key: x.key, track: x.track, lang: x.lang,
                               label: x.title || Theme.langName(x.lang) || qsTr("Subtitles"), detail: bits.join("  ·  "), selected: !!x.on })
                })
            })
            return out
        }
        if (kind === "audio") {
            out.push({ header: true, label: qsTr("Audio") })
            Player.audioTracks.forEach(function (t) {
                var label = Theme.langName(t.lang)
                seen[label] = (seen[label] || 0) + 1
                out.push({ kind: "audio", id: t.id, label: seen[label] > 1 && !t.title ? label + " " + seen[label] : label,
                           detail: [t.title, tr.audioFormat(t)].filter(function (x) { return x }).join("  ·  "), selected: t.selected })
            })
            return out
        }
        out.push({ header: true, label: qsTr("Subtitles") })
        out.push({ kind: "sub", id: 0, label: qsTr("Off"), selected: !Player.subtitleTracks.some(function (t) { return t.selected }) })
        Player.subtitleTracks.forEach(function (t) {
            var known = t.lang && t.lang !== "und"
            var label = (known ? Theme.langName(t.lang) : qsTr("Subtitles")) + (t.forced ? " · " + qsTr("Forced") : t.sdh ? " · SDH" : "")
            // the same language twice without a title: number them
            seen[label] = (seen[label] || 0) + 1
            // an added one: where it's from and the release it was made for, not its file name
            var mine = t.external && /[\\/]import-[^\\/]+$/.test(t.file || "")
            // opensubtitles downloads live in the cache's subs folder, anything else sits next to the video
            var os = t.external && !mine && /[\\/]subs[\\/][^\\/]+$/.test(t.file || "")
            var made = os ? tr.groupOf(t.title) : ""
            var detail = (mine ? [t.title] : os ? ["OpenSubtitles", made ? qsTr("made for %1").arg(made) : ""]
                          : t.external ? [qsTr("Next to the video")]
                          : [t.title, tr.subKind(t.codec)]).filter(function (x) { return x }).join("  ·  ")
            out.push({ kind: "sub", id: t.id, label: seen[label] > 1 && !t.title ? label + " " + seen[label] : label, detail: detail, selected: t.selected })
        })
        if (out.some(function (l) { return l.kind === "sub" && l.id > 0 && l.selected }))
            out.push({ kind: "timing", id: -3, label: qsTr("Subtitle Timing"),
                       detail: Player.subDelay ? Theme.signedSecs(Player.subDelay) : qsTr("Earlier or later, by ear or by hand") })
        out.push({ kind: "search", id: -1, label: qsTr("Search Subtitles"),
                   detail: { searching: qsTr("Looking on OpenSubtitles…"), none: qsTr("Nothing new for your languages"),
                             added: qsTr("Added to the list"), failed: qsTr("OpenSubtitles isn't answering") }[tr.search]
                           || qsTr("Your languages, from OpenSubtitles"), dim: tr.search === "none" })
        out.push({ kind: "file", id: -2, label: qsTr("Add Subtitle File"), detail: qsTr("An .srt or .ass file of your own") })
        out.push({ kind: "all", id: -4, label: qsTr("All Subtitles"), detail: qsTr("Everything found, by language") })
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

    // back from the long list goes to the short one
    function back() { if (kind === "all") { kind = "sub"; list.currentIndex = lines.length - 1; list.remember() } else close() }
    Keys.onEscapePressed: back()
    Keys.onBackPressed: back()

    MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton; onClicked: tr.close() }
    Glass {
        id: panel
        kind: "panel"
        // as wide as the buttons under it, never so narrow the lines get cut (one short button on a phone)
        width: Math.min(tr.width - 2 * Theme.margin, Math.max(tr.anchorW, (tr.kind === "all" ? 860 : 560) * tr.u))
        x: tr.anchorX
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
        // tracks arriving rebuild the list: stay on the same line
        property var keep: null
        function remember() { var l = tr.lines[currentIndex]; keep = l && !l.header ? l.kind + ":" + l.id : null }
        onModelChanged: {
            var k = keep
            for (var i = 0; i < tr.lines.length; ++i)
                if (!tr.lines[i].header && tr.lines[i].kind + ":" + tr.lines[i].id === k) {
                    currentIndex = i
                    Qt.callLater(function () { list.positionViewAtIndex(list.currentIndex, ListView.Contain) })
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
            if (l.kind === "search") { tr.searchSubs(); return }
            if (l.kind === "file") { tr.close(); tr.addFile(); return }
            if (l.kind === "timing") { tr.close(); tr.timing(); return }
            if (l.kind === "all") { tr.openAll(); return }
            if (l.kind === "wait") return
            if (l.kind === "pick") { tr.pickAll(l); return }
            if (l.kind === "sub") Player.setSubtitleTrack(l.id); else Player.setAudioTrack(l.id)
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
                    font { family: Theme.display; pixelSize: 28 * tr.u; weight: Font.Bold }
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
                    value: modelData.kind === "search" ? (tr.search === "searching" ? "…" : tr.search === "none" ? "" : "›")
                           : modelData.kind === "file" || modelData.kind === "timing" || modelData.kind === "all" ? "›" : modelData.selected ? "✓" : ""
                    focused: list.currentIndex === index && list.activeFocus
                }
            }
        }
    }
}
