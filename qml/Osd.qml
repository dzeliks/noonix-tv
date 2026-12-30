import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

// playback controls, tv osc layout on the 1080 grid: logo/title + episode line bottom
// left, seek bar, times, then a liquid glass row: subtitles + audio left, -10 / play / +10
// in the middle, volume + fullscreen right; clock + "ends at" top right; skip pill and the
// next episode card (no countdown, house rule)
FocusScope {
    id: osd
    readonly property real u: Theme.u
    readonly property var item: Player.item
    readonly property real pos: scrubLevel > 0 ? scrubT : Player.position
    // the bar held by the mouse or a finger: where (seconds, -1 = not held). the dot and the fill follow
    // the pointer; a finger's times follow it too, the mouse's stay on the play position (its label
    // above the bar says where). after the release the bar waits at the spot until the seek lands
    property real dragT: -1
    readonly property bool dragging: dragT >= 0
    property bool dragMouse: false
    property real dragFrom: 0
    property real landT: -1
    readonly property real barPos: dragging ? dragT : landT >= 0 ? landT : pos
    readonly property real timePos: dragging ? (dragMouse ? dragFrom : dragT) : landT >= 0 ? landT : pos
    readonly property real dur: Player.duration
    property bool shown: false
    property string zone: "bar"          // bar | row | skip | tracks
    property int rowIndex: 3
    property string exitArmed: ""        // back once more exits
    // the way out is the back button top left for everyone (a remote reaches it going up, its back
    // key arms it). the mouse also gets volume bottom right (refresh matching lives in settings)
    readonly property bool mouse: Theme.mouse
    // fullscreen bottom right wherever the window can be something else (any input, title bar or not)
    readonly property bool fullButton: !Theme.android
    // fit or fill: a button next to full screen; phones pinch the picture instead (tablets have both)
    readonly property bool fillButton: !phone
    // android: the system's cast screen (mirroring); a phone keeps it with the track buttons
    readonly property bool castButton: Desktop.canCast
    // phones: play and the jumps lead the row on the left, the rest follow
    readonly property bool phone: Desktop.phone
    // the row by its room: labels on and play centred; else feedback moves next to fit on the right;
    // else the languages go short (EN); else the labels go; else play and the jumps lead on the left (a phone always)
    readonly property int rowStep: phone ? 0 : rowFits(2, false) ? 0 : rowFits(2, true) ? 1 : rowFits(1, true) ? 2 : rowFits(0, true) ? 3 : 4
    readonly property bool matchRight: rowStep >= 1 && !phone
    // a trailer: nothing to rate
    readonly property bool trailer: !!(item && item.trailer)
    readonly property bool transportLeft: phone || rowStep === 4
    // labels: 2 the whole name, 1 the short code, 0 none
    function labelsW(labels) {
        return labels === 2 ? subM.advanceWidth + audioM.advanceWidth + 2 * (64 + 44) * u
             : labels === 1 ? subC.advanceWidth + audioC.advanceWidth + 2 * (64 + 44) * u : 2 * 76 * u
    }
    function rowFits(labels, right) {
        var g = 18 * u, tw = transport.width
        var l = labelsW(labels) + g + (right ? 0 : 76 * u + g)
        var r = chrome.rightFull + (right ? 76 * u + g : 0) + (castButton ? 76 * u + g : 0)
        return Theme.margin + l + g <= (width - tw) / 2 && (width + tw) / 2 + g <= width - Theme.sideMargin - r
    }
    readonly property var buttons: (transportLeft ? ["rew", "play", "fwd", "subs", "audio"] : ["subs", "audio"])
        .concat(matchRight || trailer ? [] : ["match"], phone && castButton ? ["cast"] : [], transportLeft ? [] : ["rew", "play", "fwd"])
        .concat(mouse ? ["vol"] : [], matchRight && !trailer ? ["match"] : [], fillButton ? ["fill"] : [], !phone && castButton ? ["cast"] : [],
                fullButton ? ["full"] : [])
    // fullscreen entered here from a window: back leaves that first, the player after
    property bool fullFromWindow: false
    function toggleFull() { fullFromWindow = !Remote.fullScreen; Remote.toggleFullScreen() }
    property bool pickerOpen: false          // a track picker covers the left side
    // the mouse's time label over the logo's side of the bar: the logo and the episode line step aside
    readonly property bool tipLeft: hoverTip.on && hoverTip.x < 560 * u
    readonly property bool chromeShown: shown || Player.state === "ended"
    // lifted, the line's foot sits a little above the seek bar (77 % on a tv, higher on a phone)
    readonly property real subLift: height > 0 ? (height - 254 * u) / height * 100 : 77
    onChromeShownChanged: Player.setSubtitleLift(chromeShown, subLift)
    onSubLiftChanged: if (chromeShown) Player.setSubtitleLift(true, subLift)
    // the glass over video runs while any of this is on screen
    readonly property bool glassUp: chrome.visible || pill.visible
    readonly property string subLabel: {
        var t = (Player.subtitleTracks || []).filter(function (x) { return x.selected })[0]
        // a file without a language in its name: on, not "unknown"
        return !t ? qsTr("Off") : t.lang && t.lang !== "und" ? Theme.langName(t.lang) : qsTr("On")
    }
    readonly property string subCode: {
        var t = (Player.subtitleTracks || []).filter(function (x) { return x.selected })[0]
        return !t ? qsTr("Off") : t.lang && t.lang !== "und" ? Theme.langCode(t.lang) : qsTr("On")
    }
    readonly property string audioCode: {
        var t = (Player.audioTracks || []).filter(function (x) { return x.selected })[0]
        return t && t.lang && t.lang !== "und" ? Theme.langCode(t.lang) : ""
    }
    readonly property string audioLabel: {
        var t = (Player.audioTracks || []).filter(function (x) { return x.selected })[0]
        if (!t) return qsTr("Audio")
        var ch = t.channels === 6 ? "5.1" : t.channels === 8 ? "7.1" : t.channels === 2 ? qsTr("Stereo") : ""
        // a track without a language says what it is, not "unknown"
        var known = t.lang && t.lang !== "und"
        return (known ? Theme.langName(t.lang) : qsTr("Audio")) + (ch ? "  ·  " + ch : "")
    }
    // the segment we're in (intro / recap / outro), from chapters, introdb or the guess
    readonly property var segment: {
        var segs = Player.segments || []
        for (var i = 0; i < segs.length; ++i)
            if (pos >= segs[i].start && pos < segs[i].end - 1) return segs[i]
        return null
    }
    readonly property bool nextReady: !!(Player.next && Player.next.stream)
    // the next episode card: Settings › Playback › Next episode from the marked outro's start (can be before it),
    // else the other setting's time before the end. never later than 5 s before the end
    readonly property real nextAt: {
        var d = Player.duration, t = Infinity
        // no length yet (the next file starting): the last file's credits don't count
        if (!(d > 0)) return Infinity
        var segs = Player.segments || []
        for (var i = 0; i < segs.length; ++i) if (segs[i].kind === "outro" && segs[i].source !== "guess") t = Math.min(t, segs[i].start)
        if (isFinite(t)) return Math.max(0, Math.min(t + win.nextSecs, d - 5))
        return d > 300 ? d - Math.max(5, win.nextEndSecs) : Infinity
    }
    readonly property bool nextUp: nextReady && (Player.state === "ended" || pos >= nextAt)
    // the pill's own segment (or the next card): used once, it fades and stays away until another one
    readonly property string pillKey: nextUp ? "next" : segment ? segment.kind + segment.start : ""
    property string pillUsed: ""
    onPillKeyChanged: {
        if (pillKey !== pillUsed) pillUsed = ""
        // a new part: its whole time again (the setting, or less when the part ends sooner)
        pillTimer.stop()
        pillAway = ""
        var rel = pillRelevant()
        pillTotal = !!segment && !nextUp ? (win.skipSecs > 0 ? Math.min(win.skipSecs * 1000, rel) : rel) : 0
        pillLeft = pillTotal
        Qt.callLater(syncPill)
    }
    // a skip button goes by itself, unpressed: after Settings › Playback › Skip buttons or when its part ends,
    // whichever is first, while a line round it drains to then. it counts while playing (a pause holds it);
    // once it went, the controls still show it (no line) until the part ends
    // ms until the part ends (read now: a binding on pos could still hold the last segment's)
    function pillRelevant() {
        var segs = Player.segments || [], p = Player.position
        for (var i = 0; i < segs.length; ++i)
            if (p >= segs[i].start && p < segs[i].end - 1) return (segs[i].end - 1 - p) * 1000
        return 0
    }
    property string pillAway: ""
    property real pillTotal: 0
    property real pillLeft: 0
    property real pillFrom: 0
    readonly property bool pillTiming: pillShown && !nextUp && !!segment && pillLeft > 0
    onPillTimingChanged: Qt.callLater(syncPill)
    function syncPill() {
        if (pillTimer.running) { pillLeft = Math.max(0, pillLeft - (Date.now() - pillFrom)); pillTimer.stop() }
        pillDrain.stop()
        if (pillTotal > 0) pillRing.drain = pillLeft / pillTotal
        if (!pillTiming) return
        // a seek inside the part leaves less of it
        pillLeft = Math.min(pillLeft, Math.max(1, pillRelevant()))
        pillFrom = Date.now()
        pillTimer.interval = Math.max(1, pillLeft)
        pillTimer.restart()
        pillDrain.from = pillLeft / pillTotal
        pillDrain.duration = Math.max(1, pillLeft)
        pillDrain.start()
    }
    Timer { id: pillTimer; onTriggered: { osd.pillLeft = 0; pillRing.drain = 0; osd.pillAway = osd.pillKey } }
    readonly property bool pillShown: ((!!segment && Player.state === "playing") || nextUp) && pillKey !== pillUsed
                                      && (nextUp || shown || pillKey !== pillAway)
    signal exit()
    signal pickTracks(string kind, real x, real w)
    // the match sheet, above the row like the track picker
    signal rateMatch(real x, real w)

    component RowButton: GlassButton {
        id: rb
        required property string key
        glass: true
        pointerFocus: false
        onPointed: { osd.zone = "row"; osd.rowIndex = osd.buttons.indexOf(rb.key); osd.show(osd.mouseSecs) }
        onClicked: osd.act(rb.key)
        focused: osd.zone === "row" && osd.buttons[osd.rowIndex] === key
        height: 76 * osd.u
        iconSize: 34 * osd.u
    }

    // the mouse resting brings them down sooner than a key does
    readonly property int mouseSecs: 3
    // the controls always come up on play / pause; seeking keeps the bar
    // timing by ear has its own capsule and bar: the controls stay down under it
    property bool quiet: false
    onQuietChanged: if (quiet) hide()
    function show(secs, z) {
        if (quiet) return
        if (!shown) {
            zone = z || "row"
            rowIndex = buttons.indexOf("play")
        }
        shown = true
        hideTimer.interval = (secs || 5) * 1000
        if (!Player.paused && !pickerOpen) hideTimer.restart(); else hideTimer.stop()
    }
    function hide() { shown = false; zone = "bar"; exitArmed = "" }
    // left alone while playing: the controls go down, wherever the focus is
    Timer { id: hideTimer; onTriggered: if (!Player.paused && !osd.pickerOpen && !osd.dragging) osd.hide() }
    onPickerOpenChanged: if (!pickerOpen && shown) show()
    Connections {
        target: Player
        function onPausedChanged() { if (Player.paused) osd.show(); else osd.show(2) }
        function onStateChanged() {
            if (Player.state === "playing") osd.show(5)
            // the end: the next episode card takes the focus, ok plays it
            else if (Player.state === "ended") { osd.show(); osd.zone = osd.nextReady ? "skip" : "row" }
            else if (Player.state === "idle") osd.fullFromWindow = false
        }
        // the real end of an episode (the core has put it down as watched): the next one plays. a stream
        // that broke off early waits on the card
        function onEnded(completed) {
            if (completed && osd.nextReady && Player.state === "ended" && Player.duration - Player.position < 30) win.nextEpisode()
        }
    }

    // ---- fast-forward / rewind scrubbing (like remote.lua): x8 doubling to x1024, the other
    // button slows down then turns round; paused while the thumb moves, previews from the cache;
    // ok / play / an arrow jumps there, back cancels
    readonly property var scrubRates: [8, 16, 32, 64, 128, 256, 512, 1024]
    property int scrubLevel: 0
    property int scrubDir: 0
    property real scrubT: 0
    property real scrubStart: 0
    property real scrubCacheEnd: 0
    property real scrubShown: -1
    property bool scrubWasPaused: false
    readonly property int scrubRate: scrubLevel > 0 ? scrubRates[scrubLevel - 1] : 0
    function scrubPress(dir) {
        if (scrubLevel === 0) {
            scrubDir = dir; scrubLevel = 1
            scrubT = Player.position; scrubStart = scrubT; scrubShown = -1
            scrubCacheEnd = Player.position + Player.cacheAhead
            scrubWasPaused = Player.paused
            Player.setPaused(true)
            show(0, "bar")
            zone = "bar"
        } else if (scrubDir === dir) {
            scrubLevel = Math.min(scrubRates.length, scrubLevel + 1)
        } else {
            scrubLevel--
            if (scrubLevel === 0) { scrubDir = dir; scrubLevel = 1 }
        }
        show()
    }
    function scrubStop(commit) {
        if (scrubLevel === 0) return false
        scrubLevel = 0
        if (commit) Player.seekTo(scrubT)
        else if (scrubShown >= 0) Player.seekTo(scrubStart)
        Player.setPaused(scrubWasPaused)
        show(2)
        return true
    }
    Timer {
        interval: 250
        repeat: true
        running: osd.scrubLevel > 0
        onTriggered: {
            var t = osd.scrubT + osd.scrubDir * osd.scrubRate * 0.25
            osd.scrubT = Math.max(0, osd.dur > 0 ? Math.min(t, osd.dur - 1) : t)
            // the picture follows only where it's already in memory
            var cached = osd.scrubT >= osd.scrubStart - 20 && osd.scrubT <= osd.scrubCacheEnd
            if (cached && (osd.scrubShown < 0 || Math.abs(osd.scrubT - osd.scrubShown) >= 1)) {
                Player.seekPreview(osd.scrubT)
                osd.scrubShown = osd.scrubT
            }
        }
    }
    Connections {
        target: Player
        function onItemChanged() { osd.scrubLevel = 0 }
    }

    // ---- left / right: 10 s a tap, held = faster and faster (gamepad.lua's curve)
    property int holdDir: 0
    property real holdStart: 0
    property real holdLast: 0
    property real holdTotal: 0
    property string bubble: ""
    function heldSeek(dir) {
        var now = Date.now()
        if (dir !== holdDir || now - holdLast > 450) {
            holdDir = dir; holdStart = now; holdLast = now; holdTotal = 10
            Player.seek(dir * 10)
        } else {
            if (now - holdLast < 180) return
            holdLast = now
            var held = (now - holdStart) / 1000
            var amount = Math.min(Math.max(10, 3 + held * held * 14), 60)
            holdTotal += amount
            Player.seek(dir * amount)
        }
        bubble = (dir > 0 ? "+" : "−") + Theme.time(holdTotal)
        bubbleTimer.restart()
        show(2, "bar")
    }
    Timer { id: bubbleTimer; interval: 1200; onTriggered: { osd.bubble = ""; osd.holdDir = 0 } }

    function skipAction() {
        pillUsed = pillKey
        if (zone === "skip") zone = "bar"
        if (nextUp) { win.nextEpisode(); return }
        if (segment) Player.seekTo(segment.kind === "outro" ? Math.max(0, dur - 1) : segment.end)
    }
    // the sheet spans the left group (subtitles, audio, this button), like the track picker
    // on the right, it ends at this button
    function openMatch() {
        var l = subsBtn.mapToItem(osd, 0, 0).x, r = (matchRight ? rightMatch : matchBtn).mapToItem(osd, matchBtn.width, 0).x
        if (matchRight) l = r - Math.min(640 * u, width - Theme.margin - Theme.sideMargin)
        osd.rateMatch(l, r - l)
    }
    function act(b) {
        // the open picker goes down with anything else; the buttons that open one swap or close it
        if (pickerOpen && b !== "subs" && b !== "audio" && b !== "match") win.closePickers()
        if (b === "play") Player.togglePause()
        else if (b === "rew") Player.seek(-10)
        else if (b === "fwd") Player.seek(10)
        else if (b === "subs" || b === "audio") {
            // the picker spans both buttons, whichever opened it
            var l = subsBtn.mapToItem(osd, 0, 0).x, r = audioBtn.mapToItem(osd, audioBtn.width, 0).x
            osd.pickTracks(b === "subs" ? "sub" : "audio", l, r - l)
        }
        else if (b === "match") openMatch()
        else if (b === "full") toggleFull()
        else if (b === "fill") Theme.videoFill = !Theme.videoFill
        else if (b === "cast") Desktop.castSettings()
        else if (b === "vol") Player.setMuted(!Player.muted)
        else if (b === "exit") osd.exit()
        show()
    }

    Keys.onPressed: function (e) {
        var k = e.key
        if (Desktop.debug) console.log("osd key", k, "shown", shown, "zone", zone, "scrub", scrubLevel)
        // a modifier alone (alt-tab, a shortcut on its way) isn't a press
        if (k === Qt.Key_Alt || k === Qt.Key_Control || k === Qt.Key_Shift || k === Qt.Key_Meta || k === Qt.Key_AltGr) { e.accepted = false; return }
        e.accepted = true
        var playKey = k === Qt.Key_MediaTogglePlayPause || k === Qt.Key_MediaPlay || k === Qt.Key_MediaPause || k === Qt.Key_Space
        if (k === Qt.Key_AudioForward) { scrubPress(1); return }
        if (k === Qt.Key_AudioRewind) { scrubPress(-1); return }
        if (scrubLevel > 0) {
            if (k === Qt.Key_Escape || k === Qt.Key_Back) scrubStop(false)
            else if (playKey || k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Left || k === Qt.Key_Right) scrubStop(true)
            return
        }
        if (playKey) { Player.togglePause(); return }
        if (k === Qt.Key_MediaStop) { osd.exit(); return }
        if (k === Qt.Key_PageUp) { Player.seek(30); show(); return }
        if (k === Qt.Key_PageDown) { Player.seek(-30); show(); return }
        if (k === Qt.Key_MediaNext) { if (nextReady) win.nextEpisode(); return }
        // the menu key: the match sheet, like a card's options while browsing
        if (k === Qt.Key_Menu) { show(); zone = "row"; rowIndex = buttons.indexOf("match"); openMatch(); return }
        if (k === Qt.Key_Escape || k === Qt.Key_Back) {
            if (fullFromWindow && Remote.fullScreen) { toggleFull(); return }
            if (exitArmed === "exit" || Player.state === "ended") { osd.exit(); return }
            if (shown) { hide(); return }
            // first back with the controls down: land on the back button, a second one leaves
            show(); zone = "back"; exitArmed = "exit"
            return
        }
        exitArmed = ""
        if (!shown) {
            if (k === Qt.Key_Left) { heldSeek(-1); return }
            if (k === Qt.Key_Right) { heldSeek(1); return }
            if ((k === Qt.Key_Return || k === Qt.Key_Enter) && pillShown) { skipAction(); return }
            show()
            return
        }
        if (zone === "bar") {
            if (k === Qt.Key_Left) { heldSeek(-1); return }
            else if (k === Qt.Key_Right) { heldSeek(1); return }
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) Player.togglePause()
            else if (k === Qt.Key_Down) { zone = "row"; rowIndex = buttons.indexOf("play") }
            else if (k === Qt.Key_Up) zone = pillShown ? "skip" : "back"
        } else if (zone === "row") {
            if (k === Qt.Key_Left) rowIndex = Math.max(0, rowIndex - 1)
            else if (k === Qt.Key_Right) rowIndex = Math.min(buttons.length - 1, rowIndex + 1)
            else if (k === Qt.Key_Up) zone = "bar"
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) act(buttons[rowIndex])
        } else if (zone === "skip") {
            if (k === Qt.Key_Down) zone = "bar"
            else if (k === Qt.Key_Up) zone = "back"
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) skipAction()
        } else if (zone === "back") {
            if (k === Qt.Key_Down) zone = pillShown ? "skip" : "bar"
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) { osd.exit(); return }
        }
        show()
    }

    // the mouse: moving shows the controls, a click on the picture plays / pauses. a finger: a tap
    // shows or hides them (like phone players), a double tap on a side jumps 10 s
    MouseArea {
        id: pic
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        cursorShape: osd.chromeShown ? Qt.ArrowCursor : Qt.BlankCursor
        onPositionChanged: if (Input.pointerLive()) osd.show(osd.mouseSecs)
        // a handler: mouse areas skip presses qt tags as a touchpad's
        TapHandler {
            acceptedButtons: Qt.LeftButton
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onTapped: {
                // the second click of a double click: fullscreen, and the first one's pause undone
                if (tapCount === 2 && !osd.pickerOpen && !Theme.android) {
                    if (pauseFlip) Player.togglePause()
                    pauseFlip = false
                    osd.toggleFull()
                    osd.show()
                    return
                }
                pauseFlip = false
                if (osd.pickerOpen) win.closePickers()
                else if (osd.shown) { Player.togglePause(); pauseFlip = true }
                else osd.show()
            }
            property bool pauseFlip: false
        }
        TapHandler {
            acceptedDevices: PointerDevice.TouchScreen
            onTapped: function (point) {
                if (osd.pickerOpen) { win.closePickers(); return }
                const side = point.position.x < pic.width / 3 ? -1 : point.position.x > pic.width * 2 / 3 ? 1 : 0
                if (tapCount >= 2 && side !== 0) {
                    // the first tap of the pair toggled the controls: keep them up while jumping
                    Player.seek(side * 10)
                    osd.show()
                    jumpFlash.hit(side)
                    return
                }
                if (osd.shown) osd.hide()
                else osd.show()
            }
        }
    }

    // fit or fill: the picture eases between them; a pinch follows the fingers (apart fills, together fits)
    property real fillT: Theme.videoFill ? 1 : 0
    Behavior on fillT { enabled: !fillPinch.active; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
    onFillTChanged: Player.setFill(fillT)
    Component.onCompleted: Player.setFill(fillT)
    PinchHandler {
        id: fillPinch
        target: null
        acceptedDevices: PointerDevice.TouchScreen
        enabled: Theme.touch && !osd.pickerOpen
        property real from: 0
        onActiveChanged: {
            if (active) { from = Theme.videoFill ? 1 : 0; return }
            var on = osd.fillT > 0.5
            if (on !== Theme.videoFill) Desktop.haptic("soft")
            Theme.videoFill = on
            // the binding was broken by the pinch: back on it, the behavior eases the rest
            osd.fillT = Qt.binding(function () { return Theme.videoFill ? 1 : 0 })
        }
        onActiveScaleChanged: if (active) osd.fillT = Math.max(0, Math.min(1, from + (activeScale - 1) * 2.5))
    }

    // a double tap's jump: a soft glow from that edge, the arrow and how far (taps in a row add up)
    Item {
        id: jumpFlash
        property int side: 1
        property int secs: 10
        property int n: 0
        width: osd.width * 0.36
        height: osd.height
        x: side < 0 ? 0 : osd.width - width
        clip: true
        opacity: 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        function hit(s) {
            secs = opacity > 0.01 && side === s ? secs + 10 : 10
            side = s
            n++
            opacity = 1
            pop.restart()
            fade.restart()
        }
        Timer { id: fade; interval: 800; onTriggered: jumpFlash.opacity = 0 }
        Shape {
            width: 900 * osd.u; height: 1100 * osd.u
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: jumpFlash.side * 260 * osd.u
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                fillGradient: RadialGradient {
                    centerX: 450 * osd.u; centerY: 550 * osd.u; centerRadius: 420 * osd.u
                    focalX: centerX; focalY: centerY
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.16) }
                    GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0) }
                }
                startX: 0; startY: 0
                PathLine { x: 900 * osd.u; y: 0 }
                PathLine { x: 900 * osd.u; y: 1100 * osd.u }
                PathLine { x: 0; y: 1100 * osd.u }
                PathLine { x: 0; y: 0 }
            }
        }
        Column {
            anchors.centerIn: parent
            spacing: 10 * osd.u
            Symbol {
                id: jumpIcon
                anchors.horizontalCenter: parent.horizontalCenter
                width: 64 * osd.u; height: width
                weight: 2.2
                color: Theme.fg
                name: jumpFlash.side < 0 ? "back10" : "fwd10"
                SequentialAnimation on scale {
                    id: pop
                    running: false
                    NumberAnimation { to: 1.18; duration: 110; easing.type: Easing.OutCubic }
                    NumberAnimation { to: 1; duration: 220; easing.type: Easing.OutBack }
                }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: jumpFlash.side < 0 ? qsTr("%1 s back").arg(jumpFlash.secs) : qsTr("%1 s ahead").arg(jumpFlash.secs)
                color: Theme.fg
                font { family: Theme.text; pixelSize: Theme.fs(28 * osd.u); weight: Font.DemiBold; features: { "tnum": 1 } }
                layer.enabled: true
                layer.effect: MultiEffect { shadowEnabled: true; shadowColor: Qt.rgba(0, 0, 0, 0.5); shadowBlur: 0.6 }
            }
        }
    }

    // ---- the controls (fade as one)
    Item {
        id: chrome
        anchors.fill: parent
        opacity: osd.chromeShown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutQuad } }

        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 560 * osd.u
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0) }
                GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0.42) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.7) }
            }
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: 220 * osd.u
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.55) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0) }
            }
        }

        // clock + ends at (top right, like an mpv osc)
        TextShade {
            anchors.fill: parent
            strength: 0.17
            softness: 50
            // close round the line, like a description's rows: a wide blur spreads a lone line to nothing
            reachX: 16
            reachY: 6
            texts: [osdClock, osdEnds]
        }
        Column {
            anchors { right: parent.right; rightMargin: Theme.sideMargin; top: parent.top; topMargin: 56 * osd.u }
            spacing: 2 * osd.u
            Text {
                id: osdClock
                anchors.right: parent.right
                text: Clock.hhmm
                color: Theme.fg
                font { family: Theme.rounded; pixelSize: Theme.fs(46 * osd.u); weight: Font.Bold }
            }
            Text {
                id: osdEnds
                anchors.right: parent.right
                visible: osd.dur - osd.pos > 1
                // follows seeks (position) and the clock: paused, the end moves on every minute
                text: (Clock.minute, qsTr("Ends at %1").arg(Theme.endsAt(osd.dur - osd.pos)))
                color: Theme.fg2
                font { family: Theme.text; pixelSize: Theme.fs(25 * osd.u); weight: Font.Medium }
            }
        }

        // a soft shade behind the logo (its own shape) and the line under it
        TextShade {
            anchors.fill: parent
            strength: 0.4
            images: [osdLogo]
            texts: [osdSub]
            opacity: osdLogo.opacity
        }
        // logo / title in a fixed box, bottom edge at H-336
        Logo {
            id: osdLogo
            opacity: chipBox.on || osd.tipLeft || osd.pickerOpen ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 160 } }
            x: Theme.margin
            // on the episode line, or down in its place when there's none (a movie): never floating over a gap
            y: parent.height - (osd.item && osd.item.subtitle ? 336 : 282) * osd.u - height
            width: 520 * osd.u
            height: 150 * osd.u
            align: Qt.AlignLeft
            bottomAligned: true
            titleSize: 54 * osd.u
            source: osd.item && osd.item.logo ? osd.item.logo : ""
            title: osd.item ? osd.item.title || "" : ""
        }
        Text {
            id: osdSub
            x: Theme.margin
            y: parent.height - 298 * osd.u
            opacity: chipBox.on || osd.tipLeft || osd.pickerOpen ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 160 } }
            text: osd.item && osd.item.subtitle ? osd.item.subtitle : ""
            color: Theme.fg
            font { family: Theme.display; pixelSize: Theme.fs(30 * osd.u); weight: Font.DemiBold }
        }

        // seek bar at H-224, the times at H-180: air between them and the buttons
        Item {
            id: bar
            x: Theme.margin
            width: parent.width - Theme.margin - Theme.sideMargin
            y: parent.height - 224 * osd.u
            height: 8 * osd.u
            readonly property real frac: osd.dur > 0 ? Math.min(1, osd.barPos / osd.dur) : 0
            readonly property bool foc: Theme.pointing ? Theme.hover(barMa) || barMa.pressed : osd.zone === "bar"
            // the mouse resting on the bar (a finger never hovers)
            readonly property bool hovered: Theme.mouse && barMa.containsMouse && osd.dur > 0
            Rectangle { anchors.fill: parent; radius: height / 2; color: Qt.rgba(1, 1, 1, 0.25) }
            // click or drag along the bar to go there: the picture follows on keyframes while it's in the
            // cache (like the scrub), the exact spot on release
            MouseArea {
                id: barMa
                anchors { fill: parent; topMargin: -24 * osd.u; bottomMargin: -24 * osd.u }
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.PointingHandCursor
                property real cacheLo: 0
                property real cacheHi: 0
                property real shown: -1
                function at(x) { return Math.max(0, Math.min(1, x / width)) * osd.dur }
                onPressed: function (m) {
                    if (osd.pickerOpen) win.closePickers()
                    if (osd.dur <= 0) return
                    osd.dragMouse = Theme.mouse
                    osd.dragFrom = Player.position
                    cacheLo = Player.position - 20
                    cacheHi = Player.position + Player.cacheAhead
                    shown = -1
                    osd.landT = -1
                    osd.dragT = at(m.x)
                    osd.show(0, "bar")
                    preview.restart()
                }
                onPositionChanged: function (m) {
                    if (pressed && osd.dragging) { osd.dragT = at(m.x); if (!preview.running) preview.restart() }
                    else if (Input.pointerLive()) osd.show(osd.mouseSecs)
                }
                function finish() {
                    if (!osd.dragging) return
                    preview.stop()
                    osd.landT = osd.dragT
                    Player.seekTo(osd.dragT)
                    osd.dragT = -1
                    landing.restart()
                    osd.show(osd.dragMouse ? osd.mouseSecs : 5, "bar")
                }
                onReleased: finish()
                onCanceled: finish()
                Timer {
                    id: preview
                    interval: 120
                    onTriggered: {
                        var t = osd.dragT
                        if (t >= barMa.cacheLo && t <= barMa.cacheHi && Math.abs(t - barMa.shown) >= 1) {
                            Player.seekPreview(t)
                            barMa.shown = t
                        }
                    }
                }
                // the seek landed (or never will): back to the play position
                Timer { id: landing; interval: 3000; onTriggered: osd.landT = -1 }
                Connections {
                    target: Player
                    enabled: osd.landT >= 0
                    function onPositionChanged() { if (Math.abs(Player.position - osd.landT) < 1.5) osd.landT = -1 }
                }
            }
            // buffered ahead
            Rectangle {
                height: parent.height; radius: height / 2
                width: osd.dur > 0 ? Math.min(1, (osd.pos + Player.cacheAhead) / osd.dur) * parent.width : 0
                color: Qt.rgba(1, 1, 1, 0.22)
            }
            BrandFill {
                height: parent.height
                width: bar.frac * parent.width
                live: bar.foc
                // only while it shows: a running animation makes the window draw every vsync. never behind a
                // pointer that holds the bar
                Behavior on width { enabled: !Player.buffering && osd.chromeShown && !osd.dragging && osd.landT < 0; NumberAnimation { duration: 250 } }
            }
            // segment marks (intro / recap / credits)
            Repeater {
                model: Player.segments || []
                Rectangle {
                    required property var modelData
                    visible: osd.dur > 0
                    x: modelData.start / osd.dur * bar.width
                    width: Math.max(2, (modelData.end - modelData.start) / osd.dur * bar.width)
                    height: bar.height
                    color: Qt.rgba(1, 1, 1, 0.12)
                }
            }
            Rectangle {
                width: 26 * osd.u; height: width; radius: width / 2
                x: bar.frac * bar.width - width / 2
                anchors.verticalCenter: parent.verticalCenter
                color: "white"
                // only while the bar has focus: the fill says where it is otherwise
                scale: bar.foc ? 1 : 0.2
                opacity: bar.foc ? 1 : 0
                Behavior on scale { NumberAnimation { duration: 160 } }
                Behavior on opacity { NumberAnimation { duration: 160 } }
            }
            // the mouse on the bar: a dot where it points (the play dot stays), and the time there above it
            Rectangle {
                readonly property bool on: bar.hovered && !barMa.pressed
                width: 30 * osd.u; height: width; radius: width / 2
                x: Math.max(0, Math.min(bar.width, barMa.mouseX)) - width / 2
                anchors.verticalCenter: parent.verticalCenter
                color: Qt.rgba(1, 1, 1, 0.5)
                opacity: on ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: 120 } }
            }
            Item {
                id: hoverTip
                readonly property bool on: !chipBox.on && (bar.hovered || (osd.dragging && osd.dragMouse))
                readonly property real at: osd.dragging ? osd.dragT / osd.dur * bar.width : Math.max(0, Math.min(bar.width, barMa.mouseX))
                width: tipText.width + 36 * osd.u
                height: 48 * osd.u
                x: Math.max(-Theme.margin + 24 * osd.u, Math.min(bar.width - width + Theme.sideMargin - 24 * osd.u, at - width / 2))
                y: -height - 26 * osd.u
                opacity: on ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: 120 } }
                Glass { anchors.fill: parent; kind: "chip"; radius: height / 2 }
                Text {
                    id: tipText
                    anchors.centerIn: parent
                    text: osd.dur > 0 ? Theme.time(osd.dragging ? osd.dragT : barMa.mouseX / bar.width * osd.dur) : ""
                    color: Theme.fg
                    font { family: Theme.text; pixelSize: Theme.fs(22 * osd.u); weight: Font.DemiBold; features: { "tnum": 1 } }
                }
            }
            // scrub speed / held-seek jump, riding above the thumb
            Item {
                id: chipBox
                readonly property bool on: osd.scrubLevel > 0 || osd.bubble !== ""
                width: chipRow.width + 40 * osd.u
                height: 56 * osd.u
                x: Math.max(-Theme.margin + 24 * osd.u, Math.min(bar.width - width + Theme.sideMargin - 24 * osd.u, bar.frac * bar.width - width / 2))
                y: -height - 26 * osd.u
                opacity: on ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: 160 } }
                Glass { anchors.fill: parent; kind: "chip"; radius: height / 2 }
                Row {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: 10 * osd.u
                    Symbol {
                        visible: osd.scrubLevel > 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: 26 * osd.u; height: width
                        name: osd.scrubDir > 0 ? "forward" : "rewind"
                        weight: 1
                        color: Theme.fg
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: osd.scrubLevel > 0 ? "×" + osd.scrubRate + "   " + Theme.time(osd.scrubT) : osd.bubble
                        color: Theme.fg
                        font { family: Theme.text; pixelSize: Theme.fs(24 * osd.u); weight: Font.DemiBold; features: { "tnum": 1 } }
                    }
                }
            }
        }
        Text {
            x: Theme.margin
            y: parent.height - 180 * osd.u
            opacity: osd.pickerOpen ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 160 } }
            text: Theme.time(osd.timePos)
            color: Theme.fg2
            font { family: Theme.text; pixelSize: Theme.fs(25 * osd.u); weight: Font.Medium; features: { "tnum": 1 } }
        }
        Text {
            anchors { right: parent.right; rightMargin: Theme.sideMargin }
            y: parent.height - 180 * osd.u
            text: "-" + Theme.time(osd.dur - osd.timePos)
            color: Theme.fg2
            font { family: Theme.text; pixelSize: Theme.fs(25 * osd.u); weight: Font.Medium; features: { "tnum": 1 } }
        }

        // a narrow screen (phones): the capsule moves next to the left buttons, and where the row still
        // runs out of room the languages go short (EN), then every button goes without its label
        TextMetrics { id: subM; font: Qt.font({ family: Theme.display, pixelSize: Theme.fs(27 * osd.u), weight: Font.DemiBold }); text: osd.subLabel }
        TextMetrics { id: audioM; font: subM.font; text: osd.audioLabel }
        TextMetrics { id: subC; font: subM.font; text: osd.subCode }
        TextMetrics { id: audioC; font: subM.font; text: osd.audioCode }
        // the right row with its labels (not rightRow itself: its width follows the labels)
        readonly property real rightFull: (osd.mouse ? (300 + 18) * osd.u : 0) + (osd.fullButton ? (76 + 18) * osd.u : 0) + (osd.fillButton ? (76 + 18) * osd.u : 0)
        function phoneFits(labels) {
            return Theme.margin + osd.labelsW(labels) + (osd.castButton ? 2 : 1) * 76 * osd.u + (osd.castButton ? 4 : 3) * 18 * osd.u
                   + transport.width + 18 * osd.u <= width - Theme.sideMargin - rightFull
        }
        readonly property int labels: osd.phone ? (phoneFits(2) ? 2 : phoneFits(1) ? 1 : 0) : osd.rowStep <= 1 ? 2 : osd.rowStep === 2 ? 1 : 0
        // the row at H-86: glass at rest, white when focused
        Row {
            id: leftRow
            // a phone with nothing on the right (no volume, no full screen): the track buttons take that
            // side, the transport stays under the left thumb
            readonly property bool toRight: osd.phone && !osd.mouse && !osd.fullButton && !osd.fillButton
            x: toRight ? parent.width - Theme.sideMargin - width : osd.transportLeft ? transport.x + transport.width + 18 * osd.u : Theme.margin
            y: parent.height - 86 * osd.u - height / 2
            spacing: 18 * osd.u
            RowButton { id: subsBtn; key: "subs"; icon: "subtitles"; text: chrome.labels === 2 ? osd.subLabel : chrome.labels === 1 ? osd.subCode : "" }
            RowButton { id: audioBtn; key: "audio"; icon: "audio"; text: chrome.labels === 2 ? osd.audioLabel : chrome.labels === 1 ? osd.audioCode : "" }
            RowButton { id: matchBtn; key: "match"; icon: "feedback"; visible: !osd.matchRight && !osd.trailer }
            RowButton { key: "cast"; icon: "cast"; visible: osd.phone && osd.castButton }
        }
        // transport in one glass capsule
        Item {
            id: transport
            x: osd.transportLeft ? Theme.margin : (parent.width - width) / 2
            y: parent.height - 86 * osd.u - height / 2
            // 14 round the 76 circles and 10 round play: the end circles sit concentric in the capsule.
            // android: as tall as the other buttons (76), 6 round its 64 play
            readonly property bool small: Theme.android
            width: tRow.width + (small ? 12 : 28) * osd.u
            height: (small ? 76 : 104) * osd.u
            Glass { anchors.fill: parent; kind: "chip"; radius: height / 2 }
            Row {
                id: tRow
                anchors.centerIn: parent
                spacing: (transport.small ? 4 : 10) * osd.u
                Repeater {
                    model: ["rew", "play", "fwd"]
                    Item {
                        required property var modelData
                        // touch: play is the white one, the others light while pressed
                        readonly property bool foc: Theme.touch ? modelData === "play" || tp.down
                                                                : Theme.lit(osd.zone === "row" && osd.buttons[osd.rowIndex] === modelData, tp)
                        width: (transport.small ? (modelData === "play" ? 64 : 58) : (modelData === "play" ? 84 : 76)) * osd.u
                        height: width
                        anchors.verticalCenter: parent.verticalCenter
                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: parent.foc ? "white" : Qt.rgba(1, 1, 1, 0)
                            scale: parent.foc ? 1.1 : 1
                            Behavior on scale { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
                            Behavior on color { ColorAnimation { duration: 140 } }
                        }
                        Symbol {
                            anchors.centerIn: parent
                            width: (modelData === "play" ? 46 : 38) * (transport.small ? 0.76 : 1) * osd.u; height: width
                            weight: 2.2
                            color: parent.foc ? Theme.focusFg : Theme.fg
                            Behavior on color { ColorAnimation { duration: 140 } }
                            name: modelData === "play" ? (Player.paused ? "play" : "pause") : modelData === "rew" ? "back10" : "fwd10"
                        }
                        Pointer {
                            id: tp
                            okKey: false
                            onPointed: { osd.zone = "row"; osd.rowIndex = osd.buttons.indexOf(modelData); osd.show(osd.mouseSecs) }
                            onTapped: osd.act(modelData)
                        }
                    }
                }
            }
        }
        Row {
            id: rightRow
            anchors { right: parent.right; rightMargin: Theme.sideMargin }
            y: parent.height - 86 * osd.u - height / 2
            spacing: 18 * osd.u
            Volume { visible: osd.mouse; anchors.verticalCenter: parent.verticalCenter }
            RowButton { id: rightMatch; key: "match"; icon: "feedback"; visible: osd.matchRight && !osd.trailer }
            RowButton { key: "fill"; icon: Theme.videoFill ? "fit" : "fill"; visible: osd.fillButton }
            RowButton { key: "cast"; icon: "cast"; visible: !osd.phone && osd.castButton }
            RowButton { key: "full"; icon: Remote.fullScreen ? "unfullscreen" : "fullscreen"; visible: osd.fullButton }
        }

        // the way out, top left like every page's back
        RoundButton {
            x: Theme.margin
            y: 56 * osd.u
            size: 76
            icon: "chevronleft"
            lit: osd.exitArmed === "exit" || (osd.zone === "back" && !Theme.pointing)
            onClicked: osd.exit()
        }
    }

    // the mouse: a speaker (mute) and a slider, the wheel on either turns it
    component Volume: Item {
        id: vol
        readonly property bool foc: Theme.lit(osd.zone === "row" && osd.buttons[osd.rowIndex] === "vol", volPt) || volMa.pressed
        width: 300 * osd.u
        height: 76 * osd.u
        Glass { anchors.fill: parent; kind: "chip"; radius: height / 2; tint: 0.12 }
        Item {
            id: spk
            width: vol.height; height: width
            Rectangle {
                anchors.fill: parent; anchors.margins: 4 * osd.u
                radius: width / 2
                color: volPt.containsMouse ? "white" : Qt.rgba(1, 1, 1, 0)
                Behavior on color { ColorAnimation { duration: 140 } }
            }
            Symbol {
                anchors.centerIn: parent
                width: 34 * osd.u; height: width
                name: Player.muted || Player.volume <= 0 ? "speakermute" : "audio"
                weight: 2.2
                color: volPt.containsMouse ? Theme.focusFg : Theme.fg
                Behavior on color { ColorAnimation { duration: 140 } }
            }
            Pointer {
                id: volPt
                okKey: false
                onPointed: { osd.zone = "row"; osd.rowIndex = osd.buttons.indexOf("vol"); osd.show(osd.mouseSecs) }
                onTapped: osd.act("vol")
            }
        }
        Item {
            id: track
            // its right end on the centre of the capsule's round end
            anchors { left: spk.right; leftMargin: -2 * osd.u; right: parent.right; rightMargin: 38 * osd.u; verticalCenter: parent.verticalCenter }
            height: 8 * osd.u
            readonly property real frac: Player.muted ? 0 : Math.max(0, Math.min(1, Player.volume / 100))
            Rectangle { anchors.fill: parent; radius: height / 2; color: Qt.rgba(1, 1, 1, 0.25) }
            BrandFill { height: parent.height; width: track.frac * parent.width; live: vol.foc || volMa.containsMouse }
            Rectangle {
                width: 22 * osd.u; height: width; radius: width / 2
                x: track.frac * track.width - width / 2
                anchors.verticalCenter: parent.verticalCenter
                color: "white"
                scale: volMa.containsMouse || volMa.pressed ? 1 : 0.5
                Behavior on scale { NumberAnimation { duration: 140 } }
            }
            MouseArea {
                id: volMa
                // no further left than the speaker's circle: its click is mute
                anchors { fill: parent; topMargin: -30 * osd.u; bottomMargin: -30 * osd.u; leftMargin: -2 * osd.u; rightMargin: -10 * osd.u }
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                function set(x) { Player.setVolume(Math.round(Math.max(0, Math.min(1, (x - 2 * osd.u) / track.width)) * 100)); osd.show() }
                onPressed: function (m) { set(m.x) }
                onPositionChanged: function (m) { if (pressed) set(m.x); else if (Input.pointerLive()) osd.show(osd.mouseSecs) }
            }
        }
        WheelHandler {
            onWheel: function (e) {
                var step = e.angleDelta.y > 0 ? 5 : e.angleDelta.y < 0 ? -5 : 0
                if (step) Player.setVolume((Player.muted ? 0 : Player.volume) + step)
                osd.show()
            }
        }
    }

    // ---- skip pill / next episode (shown without the controls too)
    Item {
        id: pill
        // what it shows stays while it fades out (the seek ends the segment at once)
        property bool next: false
        property string label: ""
        Binding on next { when: osd.pillShown; value: osd.nextUp; restoreMode: Binding.RestoreNone }
        Binding on label {
            when: osd.pillShown && !!osd.segment; restoreMode: Binding.RestoreNone
            value: !osd.segment ? "" : osd.segment.kind === "intro" ? qsTr("Skip Intro") : osd.segment.kind === "recap" ? qsTr("Skip Recap") : qsTr("Skip Credits")
        }
        // alone on screen it's the white one; with the controls up, the mouse lights it by being on it
        property bool foc: true
        Binding on foc { when: osd.pillShown; value: !osd.shown || (Theme.pointing ? Theme.hover(pillPt) : osd.zone === "skip"); restoreMode: Binding.RestoreNone }
        anchors { right: parent.right; rightMargin: Theme.sideMargin }
        y: parent.height - (osd.shown ? 300 : 150) * osd.u - height
        Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        width: next ? 340 * osd.u : pillText.implicitWidth + 80 * osd.u
        height: next ? (340 - 24) * osd.u * 9 / 16 + 88 * osd.u : 84 * osd.u
        // on screen, a new label or the next card grows into place; coming in, it's already its size
        Behavior on width { enabled: pill.visible; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Behavior on height { enabled: pill.visible; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        // not over an open track picker (a phone's list reaches the pill's corner)
        opacity: osd.pillShown && !osd.pickerOpen && !osd.quiet ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 300 } }

        RectangularShadow {
            anchors.fill: pillBg
            radius: pillBg.radius
            offset.y: 16 * osd.u
            blur: 44 * osd.u
            color: Qt.rgba(0, 0, 0, 0.55)
            opacity: pill.foc ? 1 : 0.5
        }
        Glass {
            anchors.fill: parent
            kind: pill.next ? "panel" : "chip"
            radius: pillBg.radius
            // stays under the white (a cross-fade of the two dipped see-through)
            visible: pillBg.opacity < 1
        }
        Rectangle {
            id: pillBg
            anchors.fill: parent
            radius: pill.next ? 30 * osd.u : height / 2
            color: "white"
            opacity: pill.foc ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
        }
        Art {
            visible: pill.next
            x: 12 * osd.u; y: 12 * osd.u
            width: parent.width - 24 * osd.u
            height: width * 9 / 16
            radius: 18 * osd.u
            source: Player.next && Player.next.still ? Player.next.still : ""
        }
        Column {
            visible: pill.next
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20 * osd.u; bottomMargin: 18 * osd.u }
            Text {
                text: qsTr("Next Episode")
                color: pill.foc ? Qt.rgba(0.1, 0.1, 0.12, 0.6) : Theme.fg2
                font { family: Theme.text; pixelSize: Theme.fs(16 * osd.u); weight: Font.DemiBold }
            }
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: Player.next ? "S" + Player.next.season + " · E" + Player.next.episode + (Player.next.title ? "  " + Player.next.title : "") : ""
                color: pill.foc ? Theme.focusFg : Theme.fg
                font { family: Theme.display; pixelSize: Theme.fs(21 * osd.u); weight: Font.DemiBold }
            }
        }
        Text {
            id: pillText
            visible: !pill.next
            anchors.centerIn: parent
            text: pill.label
            color: pill.foc ? Theme.focusFg : Theme.fg
            Behavior on color { ColorAnimation { duration: 140 } }
            font { family: Theme.display; pixelSize: Theme.fs(29 * osd.u); weight: Font.DemiBold }
        }
        // its time, draining round the inside of the edge (like a card's undo)
        ShaderEffect {
            id: pillRing
            anchors.fill: parent
            visible: !pill.next && osd.pillTotal > 0 && osd.pillKey !== osd.pillAway
            property size size: Qt.size(width, height)
            property real inset: 7 * osd.u
            property real radius: height / 2 - inset
            property real stroke: 3.5 * osd.u
            property real drain: 1
            property color color: pill.foc ? Qt.rgba(0.1, 0.1, 0.12, 0.38) : Qt.rgba(1, 1, 1, 0.65)
            fragmentShader: "qrc:/shaders/ring.frag.qsb"
            // on the render thread: the scene stays asleep while it runs
            UniformAnimator { id: pillDrain; target: pillRing; uniform: "drain"; to: 0 }
        }
        Pointer {
            id: pillPt
            okKey: false
            enabled: osd.pillShown
            onPointed: { osd.zone = "skip"; osd.show() }
            onTapped: osd.skipAction()
        }
    }

    // buffering
    Spinner {
        anchors.centerIn: parent
        id: bufferSpin
        width: 72 * osd.u; height: width
        visible: Player.buffering
    }
    // a torrent that ran dry: whether it comes back
    Text {
        anchors { horizontalCenter: parent.horizontalCenter; top: bufferSpin.bottom; topMargin: 20 * osd.u }
        readonly property var w: win.torrentWait
        visible: bufferSpin.visible && !!w
        text: w ? Theme.rate(w.speed) + "  ·  " + qsTr("%1 connected").arg(w.people) : ""
        color: Theme.fg
        style: Text.Raised; styleColor: Qt.rgba(0, 0, 0, 0.5)
        font { family: Theme.text; pixelSize: Theme.fs(24 * osd.u); weight: Font.DemiBold; features: { "tnum": 1 } }
    }
}
