import QtQuick

// the speed check, from settings or first setup: internet, then this device, each on a gauge cut
// into the picture quality zones. what you can watch is the weaker of the two
FocusScope {
    id: sc
    readonly property real u: Theme.u
    property var levels: []
    property var net: null               // null, { running }, { mbps }, { error }
    property var dev: null
    property real liveMbps: 0
    property real liveScore: 0
    property int decoding: 0             // the run whose clip the player is decoding
    property int choice: 1
    property int generation: 0
    readonly property bool running: (!!net && !!net.running) || (!!dev && (!!dev.running || !!dev.next))
    signal measured()
    signal closed()
    // low memory mode turned on from here (settings and setup re-read what they show)
    signal lowMemoryOn()
    visible: opacity > 0
    opacity: 0
    Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    readonly property var names: ({ light: qsTr("Light"), hd: qsTr("Full HD"), "4k": qsTr("4K"), max: qsTr("Maximum") })
    readonly property var colors: ["#FF7A6B", "#FFC24B", "#32D583", "#63C7FF"]
    function zonesFrom(key, top) {
        return levels.map(function (l, i) {
            var next = levels[i + 1]
            return { label: sc.names[l.id] || l.id, from: l[key], to: next ? next[key] : top, color: sc.colors[i % sc.colors.length] }
        })
    }
    readonly property var netZones: zonesFrom("needMbps", 600)
    readonly property var devZones: zonesFrom("needDevice", 120)
    function zoneIn(zs, v) {
        var z = -1
        for (var i = 0; i < zs.length; ++i) if (v >= zs[i].from) z = i
        return z
    }
    function label(zs, v) { var z = zoneIn(zs, v); return z >= 0 ? zs[z].label : "" }
    readonly property bool netDone: !!net && net.mbps !== undefined
    readonly property bool devDone: !!dev && dev.score !== undefined
    function devText(fps) { return qsTr("%1 fps (4K HDR, 40 Mbit/s)").arg(fps) }
    readonly property int netZone: netDone ? zoneIn(netZones, net.mbps) : -1
    readonly property int devZone: devDone ? zoneIn(devZones, dev.score) : -1
    readonly property bool bothDone: netDone && devDone
    readonly property string deviceName: qsTr("Device")
    readonly property bool netFailed: !!net && (!!net.error || !!net.skipped)
    readonly property string headline: {
        if (running || (!netDone && !devDone)) return ""
        if (bothDone) return (netZones[Math.min(netZone, devZone)] || {}).label || ""
        return ((netDone ? netZones[netZone] : devDone ? devZones[devZone] : null) || {}).label || ""
    }
    // a weak device (the lightest zone) or really little memory: low memory mode is offered
    readonly property bool lowRamPc: Desktop.totalRamMb > 0 && Desktop.totalRamMb < 4096
    readonly property bool suggestLow: !running && !Theme.lowMemory && ((devDone && devZone <= 0) || (lowRamPc && (devDone || netDone)))
    onSuggestLowChanged: if (!suggestLow && choice === 2) choice = 1
    function lowOn() {
        Theme.lowMode = "on"
        Api.call("settings.setApp", { key: "low_memory", value: "on" }, function () { sc.lowMemoryOn() })
        choice = 1
    }
    // only said when it's worth knowing: without internet the device alone decides
    readonly property string why: !running && netFailed && devDone ? qsTr("No internet, so it follows the device") : ""
    property bool still: false
    function open(auto) {
        choice = 1
        opacity = 1
        forceActiveFocus()
        Api.call("quality.options", {}, function (ok, d) {
            if (!ok) return
            // the last readings stand still where they are (a run about to start leaves them at zero): the
            // needles only ever move while something is measured
            sc.still = true
            sc.levels = d.levels || []
            if (!auto && !sc.net && d.mbps !== null && d.mbps !== undefined) sc.net = { mbps: d.mbps }
            if (!auto && !sc.dev && d.device !== null && d.device !== undefined) sc.dev = { score: d.device }
            Qt.callLater(function () { sc.still = false })
            // the sheet fades in first: the download and the decode test start once it's still
            if (auto) runSoon.restart()
        })
    }
    Timer { id: runSoon; interval: 350; onTriggered: sc.run() }
    function close() { opacity = 0; closed() }
    // no internet worth waiting for: straight on to the device
    function skip() {
        if (!net || !net.running) return
        net = { skipped: true }
        Api.call("bench.skipInternet", {})
    }
    function run() {
        if (running) return
        var request = ++generation
        liveMbps = 0
        liveScore = 0
        net = { running: true }
        dev = { next: true }
        // one after the other: the cpu test would slow the download down
        Api.call("bench.internet", {}, function (ok, d) {
            if (request !== sc.generation) return
            sc.net = ok ? d : sc.net && sc.net.skipped ? sc.net : { error: qsTr("No connection") }
            sc.device(request)
        })
    }
    // the player decodes a 4k hdr clip the way it plays (hardware decoding where there is one);
    // no clip (no internet): the cpu test, on the same scale
    function device(request) {
        dev = { running: true }
        if (netFailed) { cpu(request); return }
        Api.call("bench.sample", {}, function (ok, d) {
            if (request !== sc.generation) return
            if (ok && d.path) { sc.decoding = request; Player.benchDecode(d.path) }
            else sc.cpu(request)
        })
    }
    function cpu(request) { Api.call("bench.device", {}, function (ok, d) { sc.finish(request, ok, d) }) }
    function finish(request, ok, d) {
        if (request !== generation) return
        dev = ok ? d : { error: qsTr("Couldn't measure") }
        if (ok && Theme.touch) Desktop.haptic("done")
        measured()
    }
    Connections {
        target: Player
        function onBenchDecoded(fps, done) {
            var request = sc.decoding
            if (!request) return
            if (!done) { if (request === sc.generation) sc.liveScore = fps; return }
            sc.decoding = 0
            if (request !== sc.generation) return
            if (fps > 0) Api.call("bench.device", { fps: fps }, function (ok, d) { sc.finish(request, ok, d) })
            else sc.cpu(request)
        }
    }
    Connections {
        target: Api
        function onPushed(name, d) {
            if (name === "bench" && d && sc.net && sc.net.running) sc.liveMbps = d.mbps
            else if (name === "benchDevice" && d && sc.dev && sc.dev.running) sc.liveScore = d.score
        }
    }

    Glass { anchors.fill: parent; kind: "panel"; radius: 0; refraction: 0; dim: Theme.veil }
    Shield { onOutside: sc.close() }

    Item {
        id: card
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: -btns.shift
        width: Theme.fit(880)
        height: body.height + 2 * 44 * sc.u
        Resize on height {}
        scale: sc.opacity > 0.5 ? 1 : 0.96
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Glass { anchors.fill: parent; kind: "panel"; radius: 52 * sc.u }
        Column {
            id: body
            x: 58 * sc.u; y: 44 * sc.u
            width: parent.width - 116 * sc.u
            spacing: 0
            Text {
                text: qsTr("Speed check")
                color: Theme.fg
                font { family: Theme.display; pixelSize: Theme.fs(36 * sc.u); weight: Font.Bold }
            }
            Row {
                topPadding: 26 * sc.u
                spacing: 24 * sc.u
                Gauge {
                    width: (body.width - 24 * sc.u) / 2
                    title: qsTr("Internet")
                    zones: sc.netZones
                    value: sc.netDone ? sc.net.mbps : sc.liveMbps
                    measuring: !!sc.net && !!sc.net.running
                    measured: sc.netDone
                    still: sc.still
                    decided: sc.bothDone
                    chosen: sc.netZone <= sc.devZone
                    number: sc.netDone ? String(sc.net.mbps) : measuring && sc.liveMbps > 0 ? String(Math.round(sc.liveMbps)) : ""
                    unit: qsTr("Mbit/s")
                    note: sc.net && sc.net.skipped ? qsTr("Skipped") : sc.net && sc.net.error ? sc.net.error : ""
                }
                Gauge {
                    width: (body.width - 24 * sc.u) / 2
                    title: sc.deviceName
                    zones: sc.devZones
                    value: sc.devDone ? sc.dev.score : sc.liveScore
                    measuring: !!sc.dev && !!sc.dev.running
                    measured: sc.devDone
                    still: sc.still
                    waiting: !!sc.dev && !!sc.dev.next
                    // without internet the device alone decides
                    decided: sc.bothDone || (sc.netFailed && sc.devDone)
                    chosen: !sc.netDone || sc.devZone <= sc.netZone
                    number: sc.devDone ? String(sc.dev.score) : measuring && sc.liveScore > 0 ? String(Math.round(sc.liveScore)) : ""
                    unit: qsTr("fps · 4K HDR, 40 Mbit/s")
                    note: sc.dev && sc.dev.error ? sc.dev.error : ""
                }
            }
            // what it comes to: the weaker of the two
            Item {
                width: parent.width
                height: verdict.height + 70 * sc.u
                Column {
                    id: verdict
                    y: 34 * sc.u
                    width: parent.width
                    spacing: 6 * sc.u
                    opacity: sc.headline ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 320 } }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: sc.headline ? qsTr("You can watch up to %1").arg(sc.headline) : " "
                        color: Theme.fg
                        font { family: Theme.display; pixelSize: Theme.fs(30 * sc.u); weight: Font.Bold }
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: sc.suggestLow ? (sc.lowRamPc ? Theme.dev(qsTr("This device has little memory: Low Memory Mode helps it run smoothly"))
                                                           : Theme.dev(qsTr("This device is on the slow side: Low Memory Mode helps it run smoothly")))
                            : Theme.lowMemory && sc.headline && sc.headline !== sc.names.light && sc.headline !== sc.names.hd ? qsTr("Low memory mode plays up to Full HD")
                            : sc.why ? (sc.net.skipped ? qsTr("Without the internet check it follows the device. Change it any time in Settings › Sources")
                                                       : qsTr("No internet, so it follows the device. Change it any time in Settings › Sources"))
                            : qsTr("You can change the picture quality any time in Settings › Sources")
                        color: Theme.fg3
                        font { family: Theme.text; pixelSize: Theme.fs(19 * sc.u) }
                    }
                    // the offer, under what it's about
                    Item {
                        visible: sc.suggestLow
                        width: parent.width
                        height: lowBtn.height + 14 * sc.u
                        GlassButton {
                            id: lowBtn
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 14 * sc.u
                            u: sc.u * 0.84
                            text: qsTr("Turn On Low Memory Mode")
                            focused: sc.activeFocus && sc.choice === 2
                            pointerFocus: false
                            onPointed: sc.choice = 2
                            onClicked: sc.lowOn()
                        }
                    }
                }
            }
            SideButtons {
                id: btns
                card: card
                align: Qt.AlignRight
                topPad: 8 * sc.u
                GlassButton {
                    u: btns.side ? btns.bu : sc.u
                    width: btns.w(implicitWidth)
                    // while the internet is measured it can be skipped (no connection, or no patience)
                    text: sc.net && sc.net.running ? qsTr("Skip") : qsTr("Run Again")
                    opacity: sc.running && !(sc.net && sc.net.running) ? 0.45 : 1
                    focused: sc.activeFocus && sc.choice === 0
                    pointerFocus: false
                    onPointed: sc.choice = 0
                    onClicked: sc.skipOrRun()
                }
                GlassButton {
                    u: btns.side ? btns.bu : sc.u
                    width: btns.w(implicitWidth)
                    primary: true
                    text: qsTr("Done")
                    focused: sc.activeFocus && sc.choice === 1
                    pointerFocus: false
                    onPointed: sc.choice = 1
                    onClicked: sc.close()
                }
            }
        }
    }

    // skipping asks first: a guess at what plays here can pick a quality that doesn't
    function skipOrRun() {
        if (!(net && net.running)) { run(); return }
        skipAsk.open({ symbol: "gauge", title: qsTr("Skip the internet check?"),
                       detail: Theme.dev(qsTr("Without it the picture quality follows this device alone, so some videos may stutter or not play at all. You can set it yourself any time in Settings › Quality.")),
                       ok: qsTr("Skip Anyway"), cancel: qsTr("Keep Measuring"), yes: sc.skip })
    }
    function act() { if (choice === 0) skipOrRun(); else if (choice === 2) lowOn(); else close() }
    // the offer (2) sits above the two buttons; on the side those are stacked, run again on top
    Keys.onReturnPressed: act()
    Keys.onEnterPressed: act()
    Keys.onLeftPressed: if (choice !== 2) choice = 0
    Keys.onRightPressed: if (choice !== 2) choice = 1
    Keys.onUpPressed: {
        if (btns.side && choice === 1) choice = 0
        else if (suggestLow) choice = 2
    }
    Keys.onDownPressed: {
        if (choice === 2) choice = btns.side ? 0 : 1
        else if (btns.side) choice = 1
    }
    Keys.onEscapePressed: close()
    Keys.onBackPressed: close()
    Keys.onPressed: function (e) { e.accepted = true }

    Confirm {
        id: skipAsk
        anchors.fill: parent
        z: 2
        onClosed: if (sc.visible) sc.forceActiveFocus()
    }
}
