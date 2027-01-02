import QtQuick
import QtQuick.Effects

// every source for one title, ranked, filling in while the addons answer
FocusScope {
    id: sheet
    property var target: null          // {kind, tmdb, season?, episode?}
    property string title: ""
    property var streams: []
    property var addons: []
    property int total: 0
    property int hidden: 0
    property int torrents: 0                // torrents left out: not allowed (yet)
    property var torrentsAllowed: null
    property bool done: false
    property string req: ""
    property bool showTemplate: false
    property var template: null
    // found but not in the list: past the best ones, or left out by the rules (cam, 3D, too big, hidden words)
    readonly property int filteredOut: Math.max(0, total - streams.length) + Math.max(0, hidden - torrents)
    readonly property real u: Theme.u
    // upright: a sheet from the bottom, a bit over half the screen; pulled up it's the whole screen, pulled down
    // half again, then it goes. else a panel on the right
    readonly property bool tall: Theme.upright
    readonly property real e: tall ? Theme.pt * 0.62 : u          // its lines and gaps
    property bool up: false                 // open (visible: on its way out too)
    property real k: 0                      // 0 off the screen, 1 in its place
    visible: up || k > 0
    enabled: up
    onUpChanged: { way.stop(); way.to = up ? 1 : 0; way.duration = up ? 460 : 280; way.easing.type = up ? Easing.OutQuint : letAt > 0 ? Easing.OutCubic : Easing.InOutQuad; way.start() }
    // upright: how far a finger has it pulled down. the whole sheet moves as one, and let go it leaves from there
    readonly property real pull: !tall ? 0 : up ? Math.max(grip.over, -2 * list.verticalOvershoot) : letAt
    property real letAt: 0
    function letGo(speed) {
        if (pull < 90 * Theme.pt && !(speed > 700 * Theme.pt && pull > 12 * Theme.pt)) return false
        letAt = pull
        Desktop.haptic("soft")
        close()
        return true
    }
    NumberAnimation { id: way; target: sheet; property: "k" }
    // let go between half and full: on to one of them. grew: it was full as the finger came down
    property bool grew: false
    function rest(speed) {
        var g = list.gone, gap = body.gap
        if (g <= 0.5 || g >= gap - 0.5) return
        list.cancelFlick()
        stop.to = list.originY + (g - speed * 0.14 > gap * (grew ? 0.75 : 0.25) ? gap : 0)
        stop.restart()
    }
    NumberAnimation { id: stop; target: list; property: "contentY"; duration: 300; easing.type: Easing.OutCubic }
    readonly property var unsupported: addons.filter(function (a) { return a.formatting === "unsupported" })
    // up from the list: the addon chips; ok on one shows only its sources (ok again: all)
    property string only: ""
    readonly property var shown: only ? streams.filter(function (x) { return x.addon === only }) : streams
    // the list holds keys: what arrives fades in, what moves in the ranking slides, the selection stays
    ListModel { id: rowsModel }
    property var byKey: ({})
    function keyOf(x) { return [x.addon, x.url || "", x.infoHash || (x.packed ? x.packed.kind : ""), x.fileIdx === undefined ? "" : x.fileIdx, x.filename || x.title || ""].join("|") }
    onShownChanged: syncRows()
    function syncRows() {
        var m = byKey, want = [], used = {}, count = {}, i, list0 = list.currentIndex === 0, rests = list.gone < 2
        for (i = 0; i < shown.length; ++i) {
            var k = keyOf(shown[i]), n = count[k] || 0
            count[k] = n + 1
            var id = n ? k + "#" + n : k
            m[id] = shown[i]
            want.push(id)
            used[id] = true
        }
        byKey = m
        for (i = rowsModel.count - 1; i >= 0; --i) if (!used[rowsModel.get(i).rowKey]) rowsModel.remove(i)
        for (i = 0; i < want.length; ++i) {
            if (i < rowsModel.count && rowsModel.get(i).rowKey === want[i]) continue
            var from = -1
            for (var j = i + 1; j < rowsModel.count && from < 0; ++j) if (rowsModel.get(j).rowKey === want[i]) from = j
            if (from >= 0) rowsModel.move(from, i, 1)
            else rowsModel.insert(i, { rowKey: want[i] })
        }
        // nobody moved yet: the top stays the top as better ones come in
        if (list0) list.currentIndex = 0
        if (rests) Qt.callLater(list.toTop)
    }
    property int chip: 0
    property int hoverChip: -1
    // several addons: an All tab first, and it's the one on
    readonly property var tabs: addons.length > 1 ? [{ name: "", all: true, state: "done", count: streams.length }].concat(addons) : addons
    // what the list holds, not what the addon sent: the same number you can scroll through
    function countOf(tab) { return tab.all ? streams.length : streams.filter(function (x) { return x.addon === tab.name }).length }
    function pickChip() {
        var a = tabs[chip]
        if (!a) return
        if (addons.length > 1) only = a.all ? "" : a.name
        list.currentIndex = 0
        list.toTop()
    }
    // a pad's shoulder buttons go through the addons, the focus stays in the list
    Keys.onPressed: function (e) {
        var d = e.key === Qt.Key_AudioForward ? 1 : e.key === Qt.Key_AudioRewind ? -1 : 0
        if (!d || Remote.inputKind !== "pad") return
        e.accepted = true
        var at = tabs.findIndex(function (t) { return only ? t.name === only : t.all }) + d
        if (addons.length < 2 || at < 0 || at >= tabs.length) return
        chip = at
        pickChip()
    }
    readonly property real rowH: (tall ? 134 : 104) * e
    signal pick(var stream)
    signal closed()

    // known: the answer the player already has, shown as is (no second load)
    function start(t, label, known) {
        target = t; title = label || ""
        letAt = 0; grip.over = 0
        rowsModel.clear(); byKey = ({})
        streams = []; addons = []; total = 0; hidden = 0; torrents = 0; done = false; showTemplate = false; only = ""; chip = 0
        req = "src-" + Date.now()
        list.forceActiveFocus()
        list.toTop()
        if (known) { req = known.req || req; apply(known); return }
        Api.call("streams.list", Object.assign({ req: req }, t), function (ok, d) {
            if (!ok) { sheet.done = true; return }
            if (d.req !== sheet.req) return
            sheet.apply(d)
        })
    }
    function apply(d) {
        streams = d.streams || []
        addons = d.addons || []
        total = d.total || streams.length
        hidden = d.hidden || 0
        torrents = d.torrents || 0
        torrentsAllowed = d.torrentsAllowed === undefined ? null : d.torrentsAllowed
        done = !!d.done
    }
    Connections {
        target: Api
        function onPushed(name, d) { if (name === "streams" && d && d.req === sheet.req) sheet.apply(d) }
    }
    // a source of the user's answered with torrents and they were never asked: ask once
    readonly property bool askTorrents: torrents > 0 && torrentsAllowed === null
    function warnText(w) { return w === "level" || w === "codec" ? qsTr("May not play smoothly here") : w === "seeders" ? qsTr("Few people sharing") : "" }
    function resLabel(r) { return r >= 2160 ? "4K" : r >= 1440 ? "1440p" : r > 0 ? r + "p" : "?" }
    function gb(b) { return !b ? "" : b < 1e9 ? Math.max(1, Math.round(b / 1e6)) + " MB" : (b / 1e9).toFixed(b >= 1e10 ? 0 : 1) + " GB" }

    // beside it: closes it, nothing behind it reacts
    Rectangle { anchors.fill: parent; color: "black"; opacity: sheet.k * (sheet.tall ? 0.4 * (1 - Math.min(1, sheet.pull / Math.max(1, body.height - panel.y))) : 0.16) }
    Shield { onOutside: sheet.close() }

    Item {
        id: body
        anchors.fill: parent
        transform: Translate {
            x: sheet.tall ? 0 : (1 - sheet.k) * (panel.width + 40 * sheet.u)
            y: sheet.tall ? (1 - sheet.k) * (body.height - panel.y) + sheet.k * sheet.pull : 0
        }
        opacity: sheet.tall ? 1 : Math.min(1, sheet.k * 1.6)

        // upright: where it stands grown and at rest
        readonly property real full: Math.max(Theme.safeTop, 20 * Theme.pt) + 10 * Theme.pt
        readonly property real gap: sheet.tall ? Math.max(0, height * 0.4 - full) : 0
        readonly property real pad: sheet.tall ? 24 * Theme.pt : 44 * sheet.u
        readonly property real side: sheet.tall ? 12 * Theme.pt : 24 * sheet.u     // the rows' own
        readonly property real headH: head.y - panel.y + head.height + 6 * sheet.e

        Glass {
            id: panel
            kind: "panel"
            dim: sheet.tall ? 0.66 : 0.46
            // upright its round bottom is past the screen's edge
            x: sheet.tall ? 0 : parent.width - width - 40 * sheet.u
            y: sheet.tall ? Math.max(body.full, body.full + body.gap - list.gone) : 40 * sheet.u
            width: sheet.tall ? parent.width : parent.width * 0.5
            height: parent.height - y + (sheet.tall ? radius : -40 * sheet.u)
            radius: sheet.tall ? 34 * Theme.pt : 56 * sheet.u
        }
        MouseArea { anchors.fill: panel; hoverEnabled: true; acceptedButtons: Qt.AllButtons }
        Rectangle {
            visible: sheet.tall
            x: (parent.width - width) / 2; y: panel.y + 7 * Theme.pt
            width: 36 * Theme.pt; height: 5 * Theme.pt; radius: height / 2
            color: Qt.rgba(1, 1, 1, 0.3)
        }

        ListWheel { view: list }
        // the rows sink away under the head and keep inside the panel's round corners
        Item {
            id: sinkCorners
            anchors.fill: list
            visible: false
            layer.enabled: true
            clip: true
            // the straight part, then the round corners at the bottom
            Rectangle {
                width: parent.width; height: parent.height - (sheet.tall ? 0 : panel.radius)
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: Math.min(0.5, 20 * sheet.e / Math.max(1, list.height)); color: "white" }
                }
            }
            Item {
                visible: !sheet.tall
                y: parent.height - panel.radius
                width: parent.width; height: panel.radius
                clip: true
                Rectangle { y: -height / 2; width: parent.width; height: 2 * panel.radius; radius: panel.radius }
            }
        }
        ListView {
            id: list
            // how far it's scrolled from its rest
            readonly property real gone: contentY - originY
            function toTop() { cancelFlick(); contentY = originY }
            x: panel.x
            y: (sheet.tall ? body.full : panel.y) + body.headH
            width: panel.width
            height: (sheet.tall ? body.height : panel.y + panel.height) - y
            clip: true
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true; maskSource: sinkCorners; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0
            }
            focus: true
            model: rowsModel
            boundsBehavior: sheet.tall ? Flickable.DragOverBounds : Flickable.StopAtBounds
            // past its top the sheet follows, not the rows (verticalOvershoot is half the finger's way)
            boundsMovement: Flickable.StopAtBounds
            // a short list still lets the sheet grow
            bottomMargin: sheet.tall ? Math.max(0, height + body.gap - contentHeight) : 0
            onDraggingChanged: {
                if (!sheet.tall) return
                if (dragging) { stop.stop(); sheet.grew = gone >= body.gap - 1; return }
                if (!sheet.letGo(-verticalVelocity)) sheet.rest(-verticalVelocity)
            }
            // thrown back up it stops at full, half is the next pull
            onContentYChanged: if (flicking && !dragging && sheet.tall && sheet.grew && gone < body.gap) { cancelFlick(); contentY = originY + body.gap }
            add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 320; easing.type: Easing.OutCubic } }
            remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 160 } }
            displaced: Transition { NumberAnimation { property: "y"; duration: 280; easing.type: Easing.OutCubic } }
            move: Transition { NumberAnimation { property: "y"; duration: 280; easing.type: Easing.OutCubic } }
            spacing: 8 * sheet.e
            keyNavigationEnabled: true
            highlightRangeMode: Input.pointing ? ListView.NoHighlightRange : ListView.ApplyRange
            preferredHighlightBegin: 130 * sheet.e
            preferredHighlightEnd: height - 160 * sheet.e
            highlightMoveDuration: 260
            highlightMoveVelocity: -1
            cacheBuffer: 600 * sheet.u
            Keys.onUpPressed: function (e) {
                if (currentIndex > 0) { decrementCurrentIndex(); return }
                if (sheet.unsupported.length) (sheet.showTemplate ? copyBtn : advanced).forceActiveFocus()
                else if (sheet.askTorrents) torrentBtn.forceActiveFocus()
                else if (sheet.addons.length > 1) chips.forceActiveFocus()
                else backBtn.forceActiveFocus()
            }
            Keys.onReturnPressed: if (sheet.shown.length) sheet.pick(sheet.shown[currentIndex])
            Keys.onPressed: function (e) { Theme.skip(e, list, 5) }
            // the first row's own air; upright also what the sheet has yet to grow (a tap up there is beside it)
            header: Item {
                width: list.width
                height: body.gap + 20 * sheet.e
                MouseArea {
                    visible: sheet.tall
                    width: parent.width
                    height: body.gap - body.headH
                    onClicked: sheet.close()
                }
            }
            delegate: Item {
                id: rowItem
                required property int index
                required property string rowKey
                readonly property bool foc: ListView.isCurrentItem && Theme.lit(list.activeFocus, rowPt)
                readonly property var s: sheet.byKey[rowKey] || ({})
                readonly property var hdr: (s.hdr || []).filter(function (h) { return h !== "SDR" })
                readonly property string addon: s.local ? (s.addon === "Network share" ? qsTranslate("core", "Network share") : Theme.android ? Theme.dev(qsTr("This device")) : qsTranslate("core", "This PC")) : s.addon || ""
                // a torrent: how many people share it, when the addon says
                readonly property string kind: s.url || s.local || s.addon === undefined ? "" : s.packed ? (s.packed.kind === "nzb" ? qsTr("Usenet") : s.packed.kind.toUpperCase())
                    : s.seeders !== null && s.seeders !== undefined ? qsTr("%1 sharing").arg(s.seeders) : qsTr("Torrent")
                readonly property color soft: foc ? Theme.fg2 : Theme.fg3
                width: list.width
                height: sheet.rowH
                Pointer { id: rowPt; okKey: false; onTapped: if (rowItem.s.addon !== undefined) sheet.pick(rowItem.s) }
                Item {
                    anchors { fill: parent; leftMargin: body.side; rightMargin: body.side }
                    scale: rowItem.foc ? 1.012 : 1
                    Rectangle {
                        anchors.fill: parent
                        radius: panel.radius - body.side
                        color: Qt.rgba(1, 1, 1, rowItem.foc ? 0.2 : 0.045)
                        Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                    }
                    Behavior on scale { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
                    Column {
                        anchors { left: parent.left; right: parent.right; leftMargin: body.pad - body.side; rightMargin: body.pad - body.side; verticalCenter: parent.verticalCenter }
                        spacing: 8 * sheet.e
                        // what it is, and how large
                        Item {
                            width: parent.width
                            height: 32 * sheet.e
                            Row {
                                id: marks
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 7 * sheet.e
                                Badge { text: sheet.resLabel(rowItem.s.resolution); strong: true; tint: "white"; u: sheet.e * 0.94 }
                                Repeater {
                                    model: rowItem.hdr
                                    Badge { required property var modelData; text: modelData; u: sheet.e * 0.94 }
                                }
                            }
                            Text {
                                anchors { left: marks.right; leftMargin: 14 * sheet.e; right: size.left; rightMargin: 14 * sheet.e; verticalCenter: parent.verticalCenter }
                                text: [sheet.tall ? "" : rowItem.s.codec, (rowItem.s.audio || []).slice(0, 2).join(" "), rowItem.s.channels].filter(function (x) { return x }).join("  ·  ")
                                elide: Text.ElideRight
                                color: Theme.fg
                                font { family: Theme.text; pixelSize: Theme.fs(23 * sheet.e); weight: Font.DemiBold }
                            }
                            Text {
                                id: size
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                text: sheet.gb(rowItem.s.size)
                                color: Theme.fg
                                font { family: Theme.text; pixelSize: Theme.fs(23 * sheet.e); weight: Font.DemiBold }
                            }
                        }
                        // the file's own name. upright it has the line to itself
                        Item {
                            width: parent.width
                            height: 28 * sheet.e
                            // too long for the row: reads through once it's the selected one
                            Marquee {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - (sheet.tall ? 0 : from.width + 20 * sheet.e)
                                active: rowItem.foc
                                color: rowItem.foc ? Theme.fg : Theme.fg2
                                font { family: Theme.text; pixelSize: Theme.fs(20 * sheet.e) }
                                text: rowItem.s.filename || rowItem.s.title || ""
                            }
                        }
                        Item { visible: sheet.tall; width: 1; height: 24 * sheet.e }
                    }
                    // where it's from
                    Row {
                        id: from
                        x: sheet.tall ? body.pad - body.side : parent.width - width - (body.pad - body.side)
                        y: parent.height / 2 + (sheet.tall ? 24 : 7) * sheet.e
                        height: 28 * sheet.e
                        spacing: 9 * sheet.e
                        // may stutter here (above the picture quality level, few people sharing)
                        Text {
                            id: warned
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !!rowItem.s.warn
                            text: sheet.warnText(rowItem.s.warn)
                            color: "#FFB340"
                            font { family: Theme.text; pixelSize: Theme.fs(19 * sheet.e); weight: Font.DemiBold }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, sheet.tall ? from.parent.width - 2 * from.x - (warned.visible ? warned.width + from.spacing : 0) - (kept.visible ? kept.width + from.spacing : 0)
                                                                            : panel.width * 0.34)
                            elide: Text.ElideRight
                            text: [sheet.tall ? rowItem.s.codec : "", rowItem.addon, rowItem.s.service, rowItem.kind].filter(function (x) { return x }).join("  ·  ")
                            color: rowItem.soft
                            font { family: Theme.text; pixelSize: Theme.fs(20 * sheet.e); weight: Font.Medium }
                        }
                        Symbol {
                            id: kept
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24 * sheet.e; height: width
                            visible: rowItem.s.cached !== null && rowItem.s.cached !== undefined
                            name: rowItem.s.cached ? "bolt" : "hourglass"
                            color: rowItem.s.cached ? Theme.cached : rowItem.soft
                        }
                    }
                }
            }
            footer: Item {
                id: listFoot
                width: list.width
                // a long line wraps in a small window: the footer grows with it
                height: Math.max(80 * sheet.e, footRow.height + 40 * sheet.e) + (sheet.tall ? Theme.safeBottom : 0)
                Row {
                    id: footRow
                    anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 24 * sheet.e }
                    spacing: 14 * sheet.e
                    Spinner {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !sheet.done && sheet.shown.length > 0
                        running: visible && sheet.visible
                        color: Theme.fg3
                        width: 24 * sheet.e; height: width
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        // never wider than the sheet: wraps, centred
                        width: Math.min(implicitWidth, listFoot.width - 2 * body.pad)
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                        color: Theme.fg3
                        font { family: Theme.text; pixelSize: Theme.fs(20 * sheet.e) }
                        text: !sheet.shown.length ? "" : !sheet.done ? qsTr("Looking for more sources")
                            : qsTr("%1 shown").arg(sheet.shown.length)
                              + (sheet.filteredOut > 0 && !sheet.only ? "  ·  " + qsTr("%1 filtered out (lower ranked, cam, 3D, too big or your hidden patterns)").arg(sheet.filteredOut) : "")
                              + (sheet.torrents && sheet.torrentsAllowed === false ? "  ·  " + qsTr("%1 torrents (off in Settings › Sources)").arg(sheet.torrents) : "")
                    }
                }
            }
        }

        // nothing in yet: the rows' places (the first ones fade in over them)
        Column {
            x: panel.x + body.side
            y: panel.y + body.headH + 20 * sheet.e
            width: panel.width - 2 * body.side
            spacing: list.spacing
            opacity: !sheet.done && sheet.shown.length === 0 ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 200 } }
            Repeater {
                model: Math.max(1, Math.min(6, Math.floor((panel.height - body.headH - 30 * sheet.e) / (sheet.rowH + list.spacing))))
                Rectangle {
                    id: ghost
                    required property int index
                    width: parent.width; height: sheet.rowH
                    radius: panel.radius - body.side
                    color: Qt.rgba(1, 1, 1, 0.045)
                    opacity: 1 - index * 0.15
                    Column {
                        x: body.pad - body.side
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 14 * sheet.e
                        Row {
                            spacing: 12 * sheet.e
                            SkeletonBar { width: 62 * sheet.e; height: 30 * sheet.e; radius: 8 * sheet.e }
                            SkeletonBar { anchors.verticalCenter: parent.verticalCenter; width: 180 * sheet.e; height: 20 * sheet.e; radius: height / 2 }
                        }
                        SkeletonBar { width: (ghost.width - 2 * parent.x) * (0.72 - ghost.index % 3 * 0.1); height: 17 * sheet.e; radius: height / 2 }
                        SkeletonBar { visible: sheet.tall; width: ghost.width * 0.3; height: 15 * sheet.e; radius: height / 2 }
                    }
                }
            }
        }
        Empty {
            visible: sheet.done && sheet.shown.length === 0
            x: panel.x + (panel.width - width) / 2
            y: panel.y + body.headH + Math.max(0, (body.height - panel.y - body.headH - height) * 0.4)
            symbol: sheet.addons.length ? "search" : "folder"
            maxWidth: Math.min(330 * s, panel.width - 2 * body.pad)
            title: sheet.addons.length ? qsTr("No sources found") : qsTr("No sources set up yet")
            detail: !sheet.addons.length ? qsTr("Add a video folder or a source in Settings › Sources.")
                  : sheet.torrents && sheet.torrentsAllowed === false ? qsTr("%1 torrents (off in Settings › Sources)").arg(sheet.torrents)
                  : sheet.torrents ? "" : qsTr("Nothing you've added has this one.")
        }

    // the handle and the title: pulled down the list goes back to its rest first, then the sheet follows
    Item {
        id: grip
        property real over: 0
        visible: sheet.tall
        x: panel.x; y: panel.y
        width: panel.width; height: body.headH
        MouseArea { anchors.fill: parent }       // not the list under it
        NumberAnimation { id: settle; target: grip; property: "over"; to: 0; duration: 260; easing.type: Easing.OutCubic }
        DragHandler {
            id: hold
            property real from: 0
            target: null
            xAxis.enabled: false
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            onActiveChanged: {
                if (active) { settle.stop(); stop.stop(); list.cancelFlick(); from = list.gone; sheet.grew = from >= body.gap - 1; return }
                if (!sheet.letGo(centroid.velocity.y)) { settle.restart(); sheet.rest(centroid.velocity.y) }
            }
            onActiveTranslationChanged: {
                if (!active) return
                var at = from - activeTranslation.y
                list.contentY = list.originY + Math.max(0, Math.min(at, sheet.grew ? list.contentHeight + list.bottomMargin - list.height : body.gap))
                grip.over = Math.max(0, -at)
            }
        }
    }

    Column {
        id: head
        x: panel.x + body.pad
        y: panel.y + (sheet.tall ? 20 * Theme.pt : 40 * sheet.u)
        width: panel.width - 2 * body.pad
        spacing: 16 * sheet.e
        Item {
            width: parent.width
            height: Math.max(backBtn.height, names.height)
            FocusScope {
                id: backBtn
                anchors.verticalCenter: parent.verticalCenter
                width: backFace.width; height: width
                // level with the rows' edge
                x: body.side - body.pad + (sheet.tall ? 4 * Theme.pt : 8 * sheet.u)
                RoundButton { id: backFace; size: (sheet.tall ? 40 * Theme.pt : 60 * sheet.u) / Theme.u; lit: parent.activeFocus && !Input.pointing; onClicked: sheet.close() }
                Keys.onReturnPressed: sheet.close()
                Keys.onDownPressed: (sheet.addons.length > 1 ? chips : sheet.askTorrents ? torrentBtn : sheet.unsupported.length ? advanced : list).forceActiveFocus()
            }
            Column {
                id: names
                anchors { left: backBtn.right; leftMargin: 18 * sheet.e; right: turnHint.visible ? turnHint.left : parent.right; rightMargin: turnHint.visible ? 20 * sheet.e : 0; verticalCenter: parent.verticalCenter }
                spacing: 2 * sheet.e
                Text {
                    width: parent.width
                    text: qsTr("Sources")
                    color: Theme.fg
                    elide: Text.ElideRight
                    font { family: Theme.display; pixelSize: Theme.fs(36 * sheet.e); weight: Font.Bold }
                }
                Text {
                    width: parent.width
                    text: sheet.title
                    color: Theme.fg2
                    elide: Text.ElideRight
                    font { family: Theme.text; pixelSize: Theme.fs(22 * sheet.e) }
                }
            }
            Row {
                id: turnHint
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 10 * sheet.u
                visible: Theme.padHints && sheet.addons.length > 1
                KeyHint { key: "RW"; u: sheet.u * 0.82 }
                KeyHint { key: "FF"; u: sheet.u * 0.82 }
            }
        }
        // one chip per addon: answering / count / error. one line, more of them slide under the panel's edge
        ListView {
            id: chips
            // (its place is kept while nothing has answered: the rows don't move when it comes)
            visible: sheet.addons.length > 1 || (!sheet.done && !sheet.addons.length)
            Row {
                parent: chips
                visible: !sheet.addons.length
                x: body.pad
                anchors.verticalCenter: parent.verticalCenter
                spacing: chips.spacing
                Repeater {
                    model: [92, 150, 128]
                    SkeletonBar { required property int modelData; width: modelData * sheet.e; height: 48 * sheet.e; radius: height / 2 }
                }
            }
            x: -body.pad
            width: panel.width
            height: 56 * sheet.e
            orientation: ListView.Horizontal
            clip: true
            leftMargin: body.pad; rightMargin: body.pad
            spacing: 14 * sheet.e
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: false
            model: sheet.tabs.length
            currentIndex: sheet.chip
            highlightRangeMode: Input.pointing ? ListView.NoHighlightRange : ListView.ApplyRange
            preferredHighlightBegin: body.pad
            preferredHighlightEnd: width - body.pad
            highlightMoveDuration: 220
            highlightMoveVelocity: -1
            Keys.onLeftPressed: sheet.chip = Math.max(0, sheet.chip - 1)
            Keys.onRightPressed: sheet.chip = Math.min(sheet.tabs.length - 1, sheet.chip + 1)
            Keys.onUpPressed: backBtn.forceActiveFocus()
            Keys.onDownPressed: (sheet.askTorrents ? torrentBtn : sheet.unsupported.length ? advanced : list).forceActiveFocus()
            // picking a tab leaves the focus on the tabs: the first source lights up when you go down to it
            Keys.onReturnPressed: sheet.pickChip()
            delegate: Item {
                id: chipItem
                required property int index
                readonly property var modelData: sheet.tabs[index] || ({})
                // with the mouse about only the tab under it is lit
                readonly property bool foc: chips.activeFocus && sheet.chip === index && (!Input.pointing || sheet.hoverChip === index) && !Theme.touch
                readonly property bool on: modelData.all ? sheet.only === "" : sheet.only === modelData.name
                // the pick in the accent, white under the remote
                readonly property bool ink: foc || on
                width: chipRow.implicitWidth + 36 * sheet.e
                height: chips.height
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width; height: 48 * sheet.e
                    radius: height / 2
                    color: chipItem.foc ? "white" : chipItem.on ? Theme.accent : Qt.rgba(1, 1, 1, 0.1)
                    Behavior on color { ColorAnimation { duration: 140 } }
                    scale: chipItem.foc ? 1.05 : 1
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Row {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: 9 * sheet.e
                        Text {
                            // a very long addon name stays inside the sheet
                            width: Math.min(implicitWidth, panel.width * 0.6)
                            elide: Text.ElideRight
                            text: chipItem.modelData.all ? qsTr("All") : chipItem.modelData.name || ""
                            color: chipItem.ink ? Theme.focusFg : Theme.fg
                            font { family: Theme.text; pixelSize: Theme.fs(21 * sheet.e); weight: Font.DemiBold }
                        }
                        Text {
                            visible: chipItem.modelData.state !== "loading"
                            text: chipItem.modelData.state === "error" ? qsTr("no answer") : sheet.countOf(chipItem.modelData)
                            color: chipItem.ink ? Qt.alpha(Theme.focusFg, 0.6) : chipItem.modelData.state === "error" ? "#FF8A8A" : Theme.fg3
                            font { family: Theme.text; pixelSize: Theme.fs(21 * sheet.e); weight: Font.Medium }
                        }
                        Spinner {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: chipItem.modelData.state === "loading"
                            running: visible && sheet.visible
                            color: chipItem.ink ? Theme.focusFg : Theme.fg2
                            width: 20 * sheet.e; height: width
                        }
                    }
                }
                Pointer {
                    okKey: false
                    tick: "select"
                    onContainsMouseChanged: {
                        if (containsMouse) sheet.hoverChip = chipItem.index
                        else if (sheet.hoverChip === chipItem.index) sheet.hoverChip = -1
                    }
                    onPointed: { sheet.chip = chipItem.index; chips.forceActiveFocus() }
                    onTapped: { sheet.chip = chipItem.index; chips.forceActiveFocus(); sheet.pickChip() }
                }
            }
        }
        // torrents found, never decided: what they are, then yes or no
        Item {
            visible: sheet.askTorrents
            width: parent.width
            height: visible ? 64 * sheet.e : 0
            Text {
                anchors { left: parent.left; right: torrentBtn.left; rightMargin: 16 * sheet.e; verticalCenter: parent.verticalCenter }
                text: Theme.counted(qsTr("%n torrent source(s) hidden", "", sheet.torrents), sheet.torrents)
                elide: Text.ElideRight
                color: Theme.fg2
                font { family: Theme.text; pixelSize: Theme.fs(23 * sheet.e); weight: Font.DemiBold }
            }
            GlassButton {
                id: torrentBtn
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                height: 60 * sheet.e
                text: qsTr("Torrents?")
                onClicked: torrentHelp.ask()
                Keys.onDownPressed: (sheet.unsupported.length ? advanced : list).forceActiveFocus()
                Keys.onUpPressed: (sheet.addons.length > 1 ? chips : backBtn).forceActiveFocus()
            }
        }
        // a custom manifest whose stream text noonix tv can't read
        Item {
            visible: sheet.unsupported.length > 0
            width: parent.width
            height: visible ? 64 * sheet.e : 0
            Text {
                anchors { left: parent.left; right: advanced.left; rightMargin: 24 * sheet.e; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: qsTr("Unsupported formatting") + (sheet.unsupported.length ? "  ·  " + sheet.unsupported.map(function (a) { return a.name }).join(", ") : "")
                color: Theme.cached
                font { family: Theme.text; pixelSize: Theme.fs(23 * sheet.e); weight: Font.DemiBold }
            }
            GlassButton {
                id: advanced
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                height: 60 * sheet.e
                text: qsTr("Advanced")
                onClicked: {
                    sheet.showTemplate = !sheet.showTemplate
                    if (sheet.showTemplate && !sheet.template)
                        Api.call("addons.formatter", {}, function (ok, d) { if (ok) sheet.template = d })
                }
                Keys.onDownPressed: (sheet.showTemplate ? copyBtn : list).forceActiveFocus()
                Keys.onUpPressed: (sheet.askTorrents ? torrentBtn : sheet.addons.length > 1 ? chips : backBtn).forceActiveFocus()
            }
        }
        // the template to paste into aiostreams > formatter > custom
        Rectangle {
            visible: sheet.showTemplate
            width: parent.width
            height: visible ? tpl.height + 120 * sheet.e : 0
            radius: 24 * sheet.e
            color: Qt.rgba(0, 0, 0, 0.35)
            Column {
                id: tpl
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 24 * sheet.e }
                spacing: 10 * sheet.e
                Text {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    color: Theme.fg2
                    font { family: Theme.text; pixelSize: Theme.fs(20 * sheet.e) }
                    text: qsTr("In AIOStreams open Formatter, choose Custom and paste these as Name and Description. Noonix TV then reads every detail exactly.")
                }
                Text {
                    width: parent.width
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 6
                    elide: Text.ElideRight
                    color: Theme.fg
                    font { family: "monospace"; pixelSize: Theme.fs(17 * sheet.e) }
                    text: sheet.template ? sheet.template.name + "\n" + sheet.template.description : "…"
                }
            }
            GlassButton {
                id: copyBtn
                anchors { right: parent.right; bottom: parent.bottom; margins: 18 * sheet.e }
                height: 56 * sheet.e
                icon: "copy"
                text: qsTr("Copy")
                onClicked: if (sheet.template) {
                    Desktop.copy(JSON.stringify(sheet.template, null, 2))
                    text = qsTr("Copied")
                }
                Keys.onUpPressed: advanced.forceActiveFocus()
                Keys.onDownPressed: list.forceActiveFocus()
            }
        }
    }

    }

    SourcesHelp {
        id: torrentHelp
        // over this sheet: the pages' own layer is under it
        parent: sheet.parent
        z: 9
        anchors.fill: parent
        onAnswered: function (yes) {
            Api.call("setup.torrents", { on: yes }, function () { if (sheet.target) sheet.start(sheet.target, sheet.title) })
        }
        onClosed: list.forceActiveFocus()
    }
}
