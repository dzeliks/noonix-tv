import QtQuick
import QtQuick.Effects

// first run (and settings › about): a few calm steps over the app itself, blurred in a window
// in the middle; when it's done that window zooms in and comes into focus.
// every step works with the remote alone: up/down through the lines, ok on a line, down to
// continue
FocusScope {
    id: setup
    readonly property real u: Theme.u
    property int step: 0
    property var info: null                  // setup.state
    property var app: ({})
    property var code: null                  // trakt device code being shown
    property int codeProfile: 0
    property bool busy: false
    property var langs: ({ languages: ["en", "original"], subtitles: ["en"] })
    property var langOptions: null
    property var dropped: ({ languages: [], subtitles: [] })     // turned off on this step, the last one first
    onStepChanged: dropped = { languages: [], subtitles: [] }
    property var quality: null               // quality.options
    // termsOnly: set up before, the terms are new (or changed): just them
    property bool termsOnly: false
    readonly property var steps: termsOnly ? ["terms"] : ["language", "welcome", "terms", "profiles", "videos", "trakt", "audio", "subtitles"].concat(Theme.android ? [] : ["background", "playback"], ["benchmark", "quality", "theme", "done"])
    readonly property var acc: (info && info.accounts) || ({})
    // what still keeps the app from working (the done step says it instead of "all set")
    readonly property var gaps: {
        var g = []
        if (acc.tmdb && !acc.tmdb.set) g.push(qsTr("Home stays empty without a TMDB key (Your videos step)"))
        if (!flow.hasSources) g.push(qsTr("Nothing to play yet: pick a video folder or add a source (Your videos step)"))
        var missing = (acc.debrids || []).filter(function (d) { return d.wanted && !d.set })[0]
        if (missing) g.push(qsTr("An extension still needs your %1 key (Your videos step)").arg(missing.name))
        return g
    }
    readonly property string name: steps[step]
    signal finished()
    visible: false

    function open(onlyTerms) {
        termsOnly = !!onlyTerms
        step = 0
        offered = Theme.fewThemes()
        pane.opacity = 1; shift.x = 0
        frame.reveal = 0
        visible = true
        refresh()
        setup.loadLangs()
        Api.call("languages.options", {}, function (ok, d) { if (ok) setup.langOptions = d })
        continueBtn.forceActiveFocus()
    }
    // asked again once there's a profile: before that there's no answer, and the language steps save what's here
    function loadLangs() {
        Api.call("sources.prefs", {}, function (ok, d) { if (ok) setup.langs = { languages: d.languages, subtitles: d.subtitles } })
    }
    // balkan mode for the whole install; on = "balkan" in the subtitle languages
    // first: set up in serbian, balkan mode leads the subtitles and english follows
    function balkan(on, first) {
        Api.call("setup.setBalkan", { on: on, first: !!first }, function () {
            setup.refresh()
            Api.call("languages.options", {}, function (ok, d) { if (ok) setup.langOptions = d })
            setup.loadLangs()
        })
    }
    function toggleLang(list, code) {
        var r = Theme.langToggled(langs[list], dropped[list], code)
        var d = Object.assign({}, dropped), n = Object.assign({}, langs)
        d[list] = r.dropped; n[list] = r.chosen
        settle = Input.pointing ? "" : "lang:" + list + ":" + code
        dropped = d
        langs = n
    }
    function firstLine() {
        for (var i = 0; i < lines.length; ++i) if (!lines[i].header) return i
        return 0
    }
    // up from the buttons: the line just above them, or where the focus was in the list
    function enterList() {
        if (!lines.length) return
        if (keepIndex < 0) {
            var i = lines.length - 1
            while (i > 0 && lines[i].header) i--
            list.currentIndex = i
            keepIndex = i
        }
        list.forceActiveFocus()
    }
    function refresh() {
        Api.call("setup.state", {}, function (ok, d) { if (ok) setup.info = d })
        flow.load()
        Api.call("settings.app", {}, function (ok, d) { if (ok) setup.app = d })
    }
    function appOn(k) { return app[k] !== false }
    function setApp(k, v) {
        var a = Object.assign({}, app); a[k] = v; app = a
        Api.call("settings.setApp", { key: k, value: v })
    }
    function modeName(m) {
        return m === "own" ? qsTr("Signed in") : info && info.traktRelogin ? qsTr("Sign in once more: Trakt now connects through Noonix TV itself") : qsTr("Not signed in")
    }

    readonly property var title: ({
        language: qsTr("Choose your language"),
        welcome: qsTr("Welcome to Noonix TV"), profiles: qsTr("Who watches here?"),
        terms: qsTr("Before you start"), videos: qsTr("Your videos"), trakt: qsTr("Trakt"), audio: qsTr("Audio languages"), subtitles: qsTr("Subtitles"), background: qsTr("Stay signed in"),
        playback: (Theme.android ? Theme.dev(qsTr("This device")) : qsTr("This PC")), benchmark: qsTr("Speed check"), quality: qsTr("Picture quality"), theme: qsTr("Choose a theme"), done: qsTr("You're all set")
    })
    readonly property var blurb: ({
        language: qsTr("You can change it any time in Settings."),
        welcome: (Theme.android ? Theme.dev(qsTr("Your own movies and shows, and the sources you add, on this device. A few steps and you're watching.")) : qsTr("Your own movies and shows, and the sources you add, on this TV. A few steps and you're watching.")),
        terms: qsTr("Please read this, then agree to go on."),
        profiles: qsTr("Everyone gets their own Up Next, progress and language choices."),
        videos: (Theme.android ? Theme.dev(qsTr("Noonix TV plays the videos on this device and the sources you add yourself. Pick the folders your movies and shows are in; an addon or extension is optional.")) : qsTr("Noonix TV plays the videos on this PC and the sources you add yourself. Pick the folders your movies and shows are in; an addon or extension is optional.")),
        trakt: Theme.say(qsTr("Optional: Trakt keeps what you watched in sync. OK on a profile signs it in or out, or skip it for now."), qsTr("Optional: Trakt keeps what you watched in sync. Tap a profile to sign it in or out, or skip it for now."), qsTr("Optional: Trakt keeps what you watched in sync. Click a profile to sign it in or out, or skip it for now.")),
        audio: Theme.pointing ? qsTr("The languages you like to hear. Drag them into order: Noonix TV picks the audio track by it.") : qsTr("The languages you like to hear, best first. Noonix TV picks the audio track in this order. Right jumps to Continue."),
        subtitles: Theme.pointing ? qsTr("The subtitle languages you want. Drag them into order: Noonix TV turns on the first one a video has and can find the ones it doesn't.") : qsTr("Subtitle languages, best first. Noonix TV turns on the first one a video has and can find the ones it doesn't. Right jumps to Continue."),
        background: qsTr("Logins expire when nothing uses them for a while. Noonix TV can check them once a day."),
        playback: qsTr("These can be changed any time in Settings."),
        benchmark: Theme.dev(qsTr("How fast this internet connection and this device are. The next step picks a picture quality from it.")),
        quality: qsTr("Picked from the speed check. Higher ones may stutter here, lower ones always play smoothly. Sources above it still show, last and marked. You can change it in Settings."),
        theme: qsTr("You'll find more in Settings › Appearance."),
        done: gaps.length ? qsTr("Almost there. You can start now and add the rest later in Settings.") : qsTr("That's everything. You can change any of it later in Settings.")
    })

    // the step's lines: {label, detail, value, checkable, checked, act}
    readonly property var lines: {
        var out = [], s = info
        if (!s) return out
        if (name === "language") {
            // each in its own words, never translated
            out.push({ label: "English", checkable: true, checked: Desktop.language === "en", act: "uilang:en" })
            out.push({ label: "Srpski", checkable: true, checked: Desktop.language === "sr", act: "uilang:sr" })
        } else if (name === "profiles") {
            (s.profiles || []).forEach(function (p, i) { out.push({ label: p.name, symbol: "person", detail: p.trakt === "own" ? setup.modeName(p.trakt) : "", checkable: false, value: "›", act: "edit:" + i }) })
            out.push({ label: qsTr("Add Profile"), symbol: "plus", checkable: false, value: "+", act: "add" })
        } else if (name === "videos") {
            out = out.concat(flow.lines, flow.debridLines, flow.torrentLines)
            if (acc.tmdb && !acc.tmdb.builtin) {
                out.push({ header: true, label: qsTr("Movie and show info") })
                out.push({ label: qsTr("TMDB key"), symbol: "key", detail: acc.tmdb.set ? qsTr("Set up") : qsTr("A free API key from themoviedb.org › Settings › API. Without it home stays empty"),
                           checkable: false, value: acc.tmdb.set ? qsTr("Change") : qsTr("Add"), act: "cred:TMDB_API_KEY" })
            }
        } else if (name === "trakt") {
            (s.profiles || []).forEach(function (p) {
                var waiting = setup.code && setup.codeProfile === p.id
                out.push({ label: p.name, detail: waiting ? qsTr("Waiting for the code below") : setup.modeName(p.trakt), checkable: false, value: "›", act: "trakt:" + p.id + ":" + p.trakt })
            })
        } else if (name === "audio" && langOptions) {
            out = Theme.langLines("languages", langOptions.audio, langs.languages, dropped.languages)
        } else if (name === "subtitles" && langOptions) {
            // the free sources need nothing; an opensubtitles.com key or titlovi.com account stays in settings › accounts
            out.push({ label: qsTr("Find extra subtitles"), detail: qsTr("For languages the video doesn't have: free, from several subtitle sites"), checkable: true, checked: appOn("extra_subs"), act: "app:extra_subs" })
            out.push({ label: qsTr("Balkan mode"), detail: qsTr("Treats Serbian, Croatian and Bosnian as one choice and always picks the best of them"),
                       checkable: true, checked: !!s.balkanOn, act: "balkan" })
            out = out.concat(Theme.langLines("subtitles", langOptions.subtitles, langs.subtitles, dropped.subtitles))
        } else if (name === "background") {
            var k = s.keepalive || {}
            // on by default: a fresh setup gets the timer when it finishes, unless turned off here
            var kOn = !!k.installed || (k.chosen === null && k.scheduler !== false)
            if (k.scheduler === false)
                out.push({ label: qsTr("Checked while Noonix TV is open"), detail: qsTr("This PC has no systemd timers: logins are checked whenever the app runs"), checkable: false })
            else
                out.push({ label: qsTr("Check logins once a day (Recommended)"), detail: qsTr("Trakt, OpenSubtitles and your debrid keys, even on days Noonix TV stays closed"), checkable: true, checked: kOn, act: "keepalive" })
        } else if (name === "benchmark") {
            var bn = speed.net, bd = speed.dev
            out.push({ label: qsTr("Speed check"), checkable: false, act: "bench", value: speed.running ? "…" : qsTr("Run"),
                       detail: speed.running ? qsTr("Measuring…") : speed.headline ? qsTr("You can watch up to %1").arg(speed.headline) + (speed.why ? "  ·  " + speed.why : "") : qsTr("Not measured yet") })
            if (speed.netDone) out.push({ label: qsTr("Internet"), checkable: false, act: "bench", detail: qsTr("%1 Mbit/s down").arg(bn.mbps), value: speed.label(speed.netZones, bn.mbps) })
            if (speed.devDone) out.push({ label: speed.deviceName, checkable: false, act: "bench", detail: speed.devText(bd.score), value: speed.label(speed.devZones, bd.score) })
        } else if (name === "quality") {
            out = Theme.qualityLines(quality, true)
        } else if (name === "theme") {
            out = Theme.themeTiles(3, "", offered)
        } else if (name === "done") {
            gaps.forEach(function (g) { out.push({ label: g, checkable: false }) })
        } else if (name === "playback") {
            var dk = s.desktop || {}
            // the menu entry is on by default: setup adds it when it finishes, unless turned off here
            if (dk.menuFixed)
                out.push({ label: qsTr("In the app menu"), detail: qsTr("Installed with Noonix TV"), checkable: false })
            else
                out.push({ label: qsTr("Add to the app menu"), detail: qsTr("Find Noonix TV with your other apps"), checkable: true,
                           checked: !!dk.menu || dk.menuChosen === null, act: "desk:menu" })
            out.push({ label: qsTr("Open at login"), detail: qsTr("Starts Noonix TV when you sign in, handy on a PC made for the TV"), checkable: true, checked: !!dk.login, act: "desk:login" })
            out.push({ label: qsTr("Match the TV's refresh rate"), detail: qsTr("24 / 25 / 50 / 60 Hz for each video, never the resolution or HDR"), checkable: true, checked: app.refresh_match === true, act: "app:refresh_match" })
            out.push({ label: qsTr("Dim the controllers while playing"), detail: qsTr("Lightbar off, player light low"), checkable: true, checked: appOn("pad_leds"), act: "app:pad_leds" })
        }
        return out
    }

    // the row to land on when the lines are rebuilt (-1: the step's first)
    property int keepIndex: -1
    property real keepY: 0
    property string settle: ""               // the language just turned on or off by the keys
    function run(l) {
        keepIndex = list.currentIndex
        keepY = list.contentY
        var a = l.act || ""
        if (flow.run(a)) return
        if (a.indexOf("uilang:") === 0) {
            Desktop.setLanguage(a.slice(7))
            setApp("ui_lang", a.slice(7))
            // serbian: balkan mode on (and first), so the subtitles step already shows it picked
            if (a === "uilang:sr" && !(info && info.balkanOn)) balkan(true, true)
        } else if (a === "add") {
            add.open((info.profiles || []).map(function (p) { return p.color }))
        } else if (a.indexOf("edit:") === 0) {
            var ep = (info.profiles || [])[Number(a.slice(5))]
            if (ep) add.openEdit(ep)
        } else if (a.indexOf("trakt:") === 0) {
            var parts = a.split(":"), id = Number(parts[1]), mode = parts[2]
            // signed in -> out; out -> sign in with a code
            if (mode === "own") Api.call("profiles.setTrakt", { id: id, mode: "none" }, function () { setup.refresh() })
            else startCode(id)
        } else if (a.indexOf("theme:") === 0) {
            Theme.pickTheme(a.slice(6), app.app_icon)
            setApp("theme", Theme.themeId)
        } else if (a === "bench") {
            speed.open(!speed.netDone || !speed.devDone)
        } else if (a === "quality:onopen") {
            // setup: no pick yet counts as recommended
            var on = !(quality && (quality.auto || !quality.chosen) && quality.checkOnOpen)
            var save = function () { Api.call("settings.setApp", { key: "bench_on_open", value: on }, function () { setup.loadQuality() }) }
            if (on) Api.call("quality.set", { id: "auto" }, save); else save()
        } else if (a.indexOf("quality:") === 0) {
            Api.call("quality.set", { id: a.slice(8) }, function (ok, d) { if (ok) setup.quality = d })
        } else if (a.indexOf("lang:") === 0) {
            var lp = a.split(":")
            // serbian, croatian or bosnian subtitles: balkan mode picks the best of the three
            if (lp[1] === "subtitles" && ["sr", "hr", "bs"].indexOf(lp[2]) >= 0 && !(info && info.balkanOn) && !l.checked) balkan(true)
            else toggleLang(lp[1], lp[2])
        } else if (a.indexOf("desk:") === 0) {
            Api.call("desktop.set", { what: a.slice(5), on: !l.checked }, function () { setup.refresh() })
        } else if (a === "keepalive") {
            busy = true
            Api.call(l.checked ? "keepalive.remove" : "keepalive.install", {}, function (ok, d) {
                setup.busy = false
                if (!ok) toast.show(qsTr("Couldn't change the daily check"))
                setup.refresh()
            })
        } else if (a.indexOf("cred:") === 0) {
            enter(a.slice(5))
        } else if (a.indexOf("app:") === 0) {
            var k = a.slice(4); setApp(k, !appOn(k))
        } else if (a === "balkan") {
            balkan(!l.checked)
        }
    }

    // a key typed on the entry sheet, checked with its service before it's kept
    readonly property var credText: ({
        TMDB_API_KEY: { title: qsTr("TMDB API key"), hint: qsTr("themoviedb.org › Settings › API › API Key (the short one)"), placeholder: qsTr("API key") },
        OPENSUBTITLES_API_KEY: { title: qsTr("OpenSubtitles API key"), hint: qsTr("opensubtitles.com › Consumers › New consumer › API key"), placeholder: qsTr("API key") }
    })
    function enter(key) {
        var t = credText[key] || Theme.debridKeys[key] || { title: key }
        entry.open({ title: t.title, symbol: "key", hint: t.hint, placeholder: t.placeholder,
                     check: function (v, reply) {
                         Api.call("setup.credential", { key: key, value: v }, function (ok, d) {
                             reply(ok && d.ok, ok ? Theme.coreText(d.message, d.count) : qsTr("Couldn't save it"))
                         })
                     } })
        entry.after = function () { setup.refresh() }
    }

    // trakt sign-in with a code
    function startCode(id) {
        codeProfile = id
        Api.call("trakt.deviceCode", {}, function (ok, d) {
            if (!ok) { toast.show(qsTr("Trakt isn't answering")); return }
            // skipped on while it was asked for: the code is no one's now
            if (setup.name !== "trakt" || turn.running) return
            setup.code = d
            poll.interval = (d.interval || 5) * 1000
            poll.left = Math.ceil((d.expires_in || 600) / (d.interval || 5))
            poll.start()
        })
    }
    Timer {
        id: poll
        property int left: 0
        repeat: true
        onTriggered: {
            if (--left <= 0 || !setup.code) { stop(); setup.code = null; return }
            Api.call("trakt.devicePoll", { code: setup.code.device_code, profile: setup.codeProfile }, function (ok, d) {
                if (ok && d.done) {
                    poll.stop(); setup.code = null; setup.refresh(); toast.show(qsTr("Signed in to Trakt"))
                    if (d.local) traktChoice.ask(setup.codeProfile, d.local)
                }
                else if (!ok) { poll.stop(); setup.code = null; toast.show(qsTr("That code didn't work")) }
            })
        }
    }

    // covered: said yes on a card over the step, it's gone under that at once and the next one slides in
    function next(covered) {
        // opened in serbian (the system's language) and left as it was
        if (name === "language" && Desktop.language === "sr" && info && !info.balkanOn) balkan(true, true)
        if (name === "profiles" && !(info && info.profiles && info.profiles.length)) {
            add.open([])
            return
        }
        if (name === "terms") Api.call("setup.agree", {}, function () { if (setup.termsOnly) finish.start() })
        if (termsOnly) return
        // no addon or extension: say plainly what that leaves, once. neutral on purpose: own videos
        // are a full answer, nothing here points anywhere
        if (name === "videos" && !flow.addons.length && !flow.exts.length && !noSourceSure) {
            skipAsk.open({ symbol: "puzzle", title: qsTr("Continue without an addon or extension?"),
                           detail: qsTr("Noonix TV will play only the videos in your folders. You can add an addon or extension any time in Settings › Sources."),
                           ok: qsTr("Continue"), cancel: qsTr("Add One"),
                           yes: function () { setup.noSourceSure = true; setup.next(true) },
                           // back or a tap outside land here too: only the focus moves to the add line
                           no: function () { setup.focusAct("src:url") } })
            return
        }
        // on without a reading: say what that risks, once
        if (name === "benchmark" && !speed.running && !speed.netDone && !speed.devDone && !skipSure) {
            skipAsk.open({ symbol: "gauge", title: qsTr("Skip the speed check?"),
                           detail: Theme.dev(qsTr("Without it Noonix TV can only guess what this connection and this device can play, so some videos may stutter or not play at all. You can set the picture quality yourself any time in Settings › Quality.")),
                           ok: qsTr("Skip Anyway"), cancel: qsTr("Run It"),
                           yes: function () { setup.skipSure = true; setup.next(true) },
                           no: function () { Qt.callLater(function () { speed.open(true) }) } })
            return
        }
        // continuing without a pick keeps the recommended one
        if (name === "quality" && quality && !quality.chosen)
            Api.call("quality.set", { id: "auto" }, function (ok, d) { if (ok) setup.quality = d })
        if (name === "audio" || name === "subtitles")
            Api.call("setup.setLanguages", { languages: langs.languages, subtitles: langs.subtitles })
        if (name === "done") {
            Api.call("setup.finish", {}, function () { finish.start() })
            return
        }
        go(step + 1, covered === true)
    }
    function back() {
        if (add.visible) { add.visible = false; list.forceActiveFocus(); return }
        if (code) { poll.stop(); code = null; return }
        if (step > 0) go(step - 1)
    }

    // steps slide: out to the side they came from, in from the other
    property int target: 0
    property bool benchAsked: false
    property bool skipSure: false
    property bool noSourceSure: false
    property var offered: []                 // the themes on its step
    property int col: 0                      // along a line of tiles
    // the focus onto a line of this step (after a sheet over it has closed and let go of it)
    function focusAct(a) {
        Qt.callLater(function () {
            var i = setup.lines.findIndex(function (l) { return l.act === a })
            if (i < 0) return
            list.currentIndex = i
            setup.keepIndex = i
            list.forceActiveFocus()
            list.positionViewAtIndex(i, ListView.Contain)
        })
    }
    function loadQuality() { Api.call("quality.options", {}, function (ok, d) { if (ok) setup.quality = d }) }
    onNameChanged: {
        scroller.contentY = 0
        if (name === "quality") loadQuality()
    }
    // after the slide: the speed check's sheet and its work don't fight the step coming in
    function entered() {
        if (name === "benchmark" && !benchAsked) { benchAsked = true; speed.open(true) }
    }
    function go(n, covered) {
        if (turn.running) return
        turn.out = covered ? 0 : 150
        // a code still waiting belongs to the trakt step only
        if (code) { poll.stop(); code = null }
        target = n
        turn.dir = n > step ? 1 : -1
        turn.start()
    }
    SequentialAnimation {
        id: turn
        property int dir: 1
        property int out: 150
        ParallelAnimation {
            NumberAnimation { target: pane; property: "opacity"; to: 0; duration: turn.out; easing.type: Easing.InQuad }
            NumberAnimation { target: shift; property: "x"; to: -70 * setup.u * turn.dir; duration: turn.out; easing.type: Easing.InQuad }
        }
        ScriptAction { script: { setup.keepIndex = -1; setup.col = 0; setup.step = setup.target; shift.x = 70 * setup.u * turn.dir; continueBtn.forceActiveFocus() } }
        ParallelAnimation {
            NumberAnimation { target: pane; property: "opacity"; to: 1; duration: 280; easing.type: Easing.OutCubic }
            NumberAnimation { target: shift; property: "x"; to: 0; duration: 340; easing.type: Easing.OutCubic }
        }
        ScriptAction { script: setup.entered() }
    }
    // done: the words go, the app's window zooms in to the whole screen and sharpens
    SequentialAnimation {
        id: finish
        NumberAnimation { target: pane; property: "opacity"; to: 0; duration: 200; easing.type: Easing.InQuad }
        NumberAnimation { target: frame; property: "reveal"; to: 1; duration: 620; easing.type: Easing.OutCubic }
        ScriptAction { script: { setup.visible = false; setup.finished() } }
    }
    Keys.onEscapePressed: back()

    // what the glass over setup refracts (Main's setupGlass): the zoomed, blurred app behind it
    readonly property alias backdropItem: frame
    // the app as a blurred window in the middle (reveal 0) -> the whole screen, sharp (reveal 1)
    Rectangle { anchors.fill: parent; color: Theme.bg; opacity: 1 - frame.reveal }
    Item {
        id: frame
        property real reveal: 0
        anchors.fill: parent
        // a phone: the theme's own ground, the app shows as the steps are done. blurring it live under every frame
        // of a slide or a scroll was the most work on the screen, and its window's edges cut through the page
        readonly property bool plain: Theme.short && Theme.android
        Loader {
            anchors.fill: parent
            active: frame.plain
            sourceComponent: Item {
                Sky { anchors.fill: parent }
                Rectangle { anchors.fill: parent; color: "black"; opacity: 0.42 }
            }
        }
        ShaderEffectSource {
            id: appCopy
            anchors.fill: parent
            sourceItem: browse
            live: setup.visible && (!frame.plain || frame.reveal > 0)
            hideSource: false
            textureSize: Qt.size(width * Theme.dpr / 2, height * Theme.dpr / 2)
            visible: false
        }
        Rectangle { id: round; anchors.fill: parent; radius: 60 * setup.u * (1 - frame.reveal); visible: false; layer.enabled: true }
        MultiEffect {
            anchors.fill: parent
            source: appCopy
            visible: !frame.plain || frame.reveal > 0
            opacity: frame.plain ? Math.min(1, frame.reveal * 2.5) : 1
            autoPaddingEnabled: false
            scale: frame.plain ? 1 : 0.84 + 0.16 * frame.reveal
            blurEnabled: true
            blurMax: 64
            blur: 1 - frame.reveal
            maskEnabled: true
            maskSource: round
        }
        // darker by scaling, not subtracting: the empty app's grey placeholders still show
        Rectangle { anchors.fill: parent; visible: !frame.plain; color: "black"; opacity: 0.62 * (1 - frame.reveal) }
    }
    // the app behind takes no hover, clicks or drags
    Shield {}

    Item {
        id: pane
        anchors.fill: parent
        transform: Translate { id: shift }
    // (where the buttons float over the lines they bring their own shade)
    MoreBelow { z: 1; view: scroller; ground: "#07060c"; visible: opacity > 0 && !Theme.upright && !Theme.touch }
    // a step taller than the screen (a phone): it scrolls, by finger or after the focus
    Flickable {
        id: scroller
        anchors.fill: parent
        contentWidth: width
        // the last buttons clear a phone's gesture bar
        contentHeight: Math.max(height, (Theme.upright ? col.y + col.height + col.under : col.height + 40 * setup.u + Math.max(40 * setup.u, Theme.safeBottom + 28 * setup.u)))
        interactive: contentHeight > height + 1
        boundsBehavior: Flickable.StopAtBounds
        clip: interactive
        Behavior on contentY { enabled: !scroller.moving; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Connections {
            target: setup.Window.window
            function onActiveFocusItemChanged() {
                var it = setup.Window.activeFocusItem
                // a finger or the mouse put the focus where it is: it's already in view (a press
                // while swiping threw the page to the list's end)
                if (!scroller.interactive || !it || Input.pointing) return
                var inCol = false
                for (var p = it; p; p = p.parent) {
                    // a list scrolls itself: its box is what has to show
                    if (p === list) it = list.parent
                    if (p === col) { inCol = true; break }
                }
                if (!inCol) return
                var top = it.mapToItem(col, 0, 0).y + col.y, bottom = top + it.height, pad = 40 * setup.u
                if (top - pad < scroller.contentY) scroller.contentY = Math.max(0, top - pad)
                else if (bottom + pad > scroller.contentY + scroller.height) scroller.contentY = Math.min(scroller.contentHeight - scroller.height, bottom + pad - scroller.height)
            }
        }
    Column {
        id: col
        x: (scroller.width - width) / 2
        // upright: a step starts where a thumb reaches, its lines a bit over half the screen (a short one lower
        // still), and takes the whole screen as it's scrolled
        readonly property real under: Math.max(24 * Theme.pt, Theme.safeBottom + 14 * Theme.pt)
        readonly property real low: Math.max(Theme.safeTop + 36 * Theme.pt,
                                             scroller.height * 0.42 - words.height - spacing, scroller.height - height - under)
        property real rest: low
        Behavior on rest { enabled: Theme.upright && pane.opacity === 1 && !scroller.moving; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        y: Theme.upright ? rest : Math.max(40 * setup.u, (scroller.height - height) / 2)
        width: Theme.fit(1100)
        spacing: 22 * setup.u
        Column {
            id: words
            width: parent.width
            spacing: parent.spacing
            // upright: they fade on their way out of the screen, before they'd run under the clock
            opacity: Theme.upright ? Math.max(0, Math.min(1, 1 - (scroller.contentY - (col.y - Theme.safeTop - 12 * Theme.pt)) / Math.max(1, height * 0.7))) : 1
            Text {
                visible: !setup.termsOnly
                text: qsTr("Step %1 of %2").arg(setup.step + 1).arg(setup.steps.length)
                color: Theme.fg3
                font { family: Theme.text; pixelSize: Theme.fs(23 * setup.u); weight: Font.Medium }
            }
            Text {
                width: parent.width
                text: setup.title[setup.name] || ""
                color: Theme.fg
                wrapMode: Text.WordWrap
                font { family: Theme.display; pixelSize: Theme.fs(56 * setup.u); weight: Font.Bold }
            }
            Text {
                width: parent.width
                text: setup.blurb[setup.name] || ""
                color: Theme.fg2
                wrapMode: Text.WordWrap
                font { family: Theme.text; pixelSize: Theme.fs(28 * setup.u) }
            }
        }
        Item { width: 1; height: 8 * setup.u }
        Item {
            width: parent.width
            // a finger: the whole list, the page scrolls (a list scrolling inside a scrolling page traps the swipe)
            height: setup.lines.length ? Math.min(Theme.touch || Theme.upright ? list.contentHeight : (setup.name === "theme" ? 580 : 530) * setup.u, list.contentHeight) + 32 * setup.u : 0
            visible: height > 0
            // round the theme pictures it follows their corners
            Glass { anchors.fill: parent; kind: "panel"; radius: setup.name === "theme" ? Theme.tileRound + 30 * setup.u : 40 * setup.u }
            ListWheel { view: list }
            Rectangle { id: listMask; anchors.fill: list; radius: 24 * setup.u; visible: false; layer.enabled: true }
            ListView {
                id: list
                anchors { fill: parent; margins: 16 * setup.u }
                clip: true
                // the clip follows the panel's round corners (a flat one cut a lit row square); a layer only while cut
                layer.enabled: contentHeight > height + 1
                layer.effect: MultiEffect { maskEnabled: true; maskSource: listMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
                interactive: !Theme.touch && !Theme.upright
                model: setup.lines
                onModelChanged: {
                    var i = setup.keepIndex < 0 ? setup.firstLine() : Math.min(setup.keepIndex, setup.lines.length - 1)
                    // something just added: the focus goes to its row
                    var added = flow.focusAct ? setup.lines.findIndex(function (l) { return l.act === flow.focusAct }) : -1
                    if (added >= 0) { i = added; setup.keepIndex = added; flow.focusAct = "" }
                    if (setup.settle) { i = Theme.langNext(setup.lines, setup.settle, i); setup.keepIndex = i; setup.settle = "" }
                    while (i > 0 && setup.lines[i] && setup.lines[i].header) i--
                    currentIndex = i
                    Qt.callLater(function () {
                        if (setup.keepIndex >= 0) list.contentY = Math.max(0, Math.min(setup.keepY, list.contentHeight - list.height))
                        list.positionViewAtIndex(list.currentIndex, ListView.Contain)
                    })
                }
                keyNavigationEnabled: true
                // two lines stay in view above and below the focus (except at the ends), and it keeps up
                highlightRangeMode: Input.pointing ? ListView.NoHighlightRange : ListView.ApplyRange
                preferredHighlightBegin: 2 * 92 * setup.u
                preferredHighlightEnd: height - 2 * 92 * setup.u
                highlightMoveDuration: 140
                highlightMoveVelocity: -1
                Reorder {
                    id: mover
                    view: list
                    grips: function (i) { return !!setup.lines[i] && !!setup.lines[i].grip }
                    onMoved: function (a, b) {
                        var p = setup.lines[a].act.split(":"), n = Object.assign({}, setup.langs)
                        n[p[1]] = Theme.langMoved(n[p[1]], p[2], setup.lines[b].code)
                        setup.keepIndex = b
                        setup.keepY = list.contentY
                        setup.langs = n
                    }
                }
                delegate: Loader {
                    id: lineItem
                    required property var modelData
                    required property int index
                    width: list.width
                    z: mover.from === index ? 2 : 0
                    property real shift: mover.shift(index)
                    Behavior on shift { enabled: !mover.still; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                    transform: Translate { y: mover.from === lineItem.index ? mover.dy : lineItem.shift }
                    // a long list's rows below the screen are made bit by bit once the step has slid in (all at once
                    // before it, a phone stood still for 0.2 s). set once: turned off half way it'd make the rest at once
                    property bool late: false
                    active: !late || !turn.running
                    Component.onCompleted: {
                        late = asynchronous = turn.running && Theme.upright && index > 11
                        sourceComponent = modelData.header ? headLine : modelData.cells ? tilesLine : toggleLine
                    }
                    Component {
                        id: headLine
                        Text {
                            height: 76 * setup.u
                            leftPadding: 30 * setup.u
                            bottomPadding: 12 * setup.u
                            verticalAlignment: Text.AlignBottom
                            text: modelData.label
                            color: Theme.fg2
                            font { family: Theme.display; pixelSize: Theme.fs(26 * setup.u); weight: Font.DemiBold }
                        }
                    }
                    Component {
                        id: tilesLine
                        // in from the panel's edge: the picked one's ring has room
                        TilesRow {
                            leftPadding: 14 * setup.u; rightPadding: leftPadding; topPadding: (index === 0 ? 14 : Theme.upright ? 22 : 12) * setup.u; bottomPadding: 6 * setup.u
                            line: modelData
                            lit: list.currentIndex === index && list.activeFocus ? Math.min(setup.col, cells.length - 1) : -1
                            onPointed: function (n) { setup.col = n }
                        }
                    }
                    Component {
                        id: toggleLine
                        Toggle {
                            label: modelData.label
                            detail: modelData.detail || ""
                            value: modelData.value || ""
                            checkable: !!modelData.checkable
                            checked: !!modelData.checked
                            badge: modelData.badge || ""
                            grip: !!modelData.grip
                            lifted: mover.up && mover.from === index
                            onGripped: mover.start(index)
                            onDragged: function (dy) { mover.drag(dy) }
                            onDropped: function (ok) { mover.drop(ok) }
                            symbol: modelData.symbol || ""
                            mark: modelData.mark || ""
                            dim: !!modelData.dim
                            grow: 1
                            inert: !modelData.act && !modelData.checkable
                            focused: list.currentIndex === index && list.activeFocus
                        }
                    }
                }
                Keys.onReturnPressed: {
                    var l = setup.lines[currentIndex]
                    if (l && !l.header) setup.run(l.cells ? l.cells[Math.min(setup.col, l.cells.length - 1)] : l)
                }
                Keys.onUpPressed: function (e) { var i = currentIndex - 1; while (i >= 0 && setup.lines[i].header) i--; if (i >= 0) { currentIndex = i; setup.keepIndex = i } }
                Keys.onDownPressed: function (e) {
                    var i = currentIndex + 1
                    while (i < count && setup.lines[i].header) i++
                    if (i >= count) continueBtn.forceActiveFocus(); else { currentIndex = i; setup.keepIndex = i }
                }
                Keys.onLeftPressed: if (setup.col > 0) setup.col--
                Keys.onRightPressed: {
                    var l = setup.lines[currentIndex]
                    if (l && l.cells && setup.col < l.cells.length - 1) setup.col++
                    else continueBtn.forceActiveFocus()
                }
            }
        }
        // the terms: plain reading, nothing to pick
        Item {
            width: parent.width
            height: setup.name === "terms" ? termsCol.height + 72 * setup.u : 0
            visible: height > 0
            Glass { anchors.fill: parent; kind: "panel"; radius: 40 * setup.u }
            Column {
                id: termsCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 46 * setup.u; rightMargin: 46 * setup.u }
                spacing: 24 * setup.u
                Repeater {
                    model: [
                        (Theme.android ? Theme.dev(qsTr("Noonix TV is only a player. It comes with no videos and no sources: it plays the files on your device and whatever addons or extensions you add yourself.")) : qsTr("Noonix TV is only a player. It comes with no videos and no sources: it plays the files on your PC and whatever addons or extensions you add yourself.")),
                        qsTr("You're responsible for what you watch and download with it. Only use videos you have the right to, and follow the laws where you live."),
                        qsTr("Noonix TV is free software (GNU GPL 3.0) and comes with no warranty. Full terms: github.com/dzeliks/noonix-tv › TERMS.md")
                    ]
                    Text {
                        width: termsCol.width
                        text: modelData
                        wrapMode: Text.WordWrap
                        color: index === 2 ? Theme.fg3 : Theme.fg2
                        lineHeight: 1.12
                        font { family: Theme.text; pixelSize: Theme.fs((index === 2 ? 24 : 28) * setup.u) }
                    }
                }
            }
        }
        // the trakt code, big enough to read from the couch
        Item {
            width: parent.width
            height: setup.code ? codeCol.height + 64 * setup.u : 0
            visible: !!setup.code
            Glass { anchors.fill: parent; kind: "panel"; radius: 40 * setup.u }
            Column {
                id: codeCol
                anchors.centerIn: parent
                spacing: 12 * setup.u
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    readonly property bool here: Desktop.phone || Theme.touch
                    text: !setup.code ? "" : here ? qsTr("Tap to open %1, then enter").arg(setup.code.verification_url)
                        : qsTr("On your phone, open %1 and enter").arg(setup.code.verification_url)
                    TapHandler { enabled: parent.here && !!setup.code; onTapped: Qt.openUrlExternally(setup.code.verification_url) }
                    color: Theme.fg2
                    font { family: Theme.text; pixelSize: Theme.fs(27 * setup.u) }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    // the spacing trails the last letter too
                    anchors.horizontalCenterOffset: font.letterSpacing / 2
                    text: setup.code ? setup.code.user_code : ""
                    color: Theme.fg
                    font { family: Theme.rounded; pixelSize: Theme.fs(84 * setup.u); weight: Font.Bold; letterSpacing: 8 * setup.u }
                }
                Spinner { anchors.horizontalCenter: parent.horizontalCenter; width: 44 * setup.u; height: width; running: !!setup.code }
            }
        }
        Item { width: 1; height: 10 * setup.u }
        // a finger scrolling a long step: the buttons stay at the screen's bottom, over a shade
        Item {
            id: buttons
            width: parent.width
            height: buttonRow.height
            z: 1
            readonly property real lift: Theme.upright ? scroller.contentY + scroller.height - col.under - (col.y + y + height) : !Theme.touch || !scroller.interactive ? 0
                : Math.min(0, scroller.contentY + scroller.height - Math.max(40 * setup.u, Theme.safeBottom + 28 * setup.u) - (col.y + y + height))
            transform: Translate { y: buttons.lift }
            Rectangle {
                x: -col.x
                width: scroller.width
                y: -64 * setup.u
                height: parent.height + 64 * setup.u + Math.max(40 * setup.u, Theme.safeBottom + 28 * setup.u, Theme.upright ? 24 * Theme.pt : 0)
                // stays while the step scrolls, also at its end (the buttons sit on it either way)
                opacity: (Theme.touch || Theme.upright) && scroller.interactive ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 160 } }
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 0.4; color: Qt.rgba(0.03, 0.03, 0.05, 0.88) }
                    GradientStop { position: 1; color: Qt.rgba(0.03, 0.03, 0.05, 0.94) }
                }
            }
            Row {
                id: buttonRow
                spacing: (Theme.upright ? 16 : 24) * setup.u
                layoutDirection: Theme.upright ? Qt.RightToLeft : Qt.LeftToRight
                GlassButton {
                    id: continueBtn
                    primary: true
                    swell: Theme.upright ? 0.015 : 0.08
                    width: Theme.upright ? col.width - (backBtn.visible ? backBtn.width + buttonRow.spacing : 0) : implicitWidth
                    height: Theme.upright ? 50 * Theme.pt : implicitHeight
                    text: setup.name === "done" ? qsTr("Start Watching") : setup.name === "welcome" ? qsTr("Get Started") : setup.name === "terms" ? qsTr("I Agree")
                        : setup.name === "trakt" && !((setup.info && setup.info.profiles) || []).some(function (p) { return p.trakt === "own" }) ? qsTr("Skip for Now") : qsTr("Continue")
                    onClicked: setup.next()
                    KeyNavigation.right: backBtn.visible ? backBtn : null
                    Keys.onUpPressed: setup.enterList()
                }
                GlassButton {
                    id: backBtn
                    visible: setup.step > 0
                    height: continueBtn.height
                    width: Theme.upright ? height : implicitWidth
                    icon: Theme.upright ? "chevronleft" : ""
                    text: Theme.upright ? "" : qsTr("Back")
                    onClicked: setup.back()
                    Keys.onUpPressed: setup.enterList()
                }
            }
        }
    }
    }

    }

    KeyEntry {
        id: entry
        anchors.fill: parent
        // what to do with the value once it's in (the next sheet, a refresh)
        property var after: null
        onCancel: { close(); after = null; list.forceActiveFocus() }
        onDone: function (v) {
            close()
            var f = after; after = null
            if (f) f(v)
            if (!isOpen) list.forceActiveFocus()
        }
    }
    SourcesFlow {
        id: flow
        anchors.fill: parent
        entry: entry
        enterKey: setup.enter
        onChanged: setup.refresh()
        onBack: list.forceActiveFocus()
    }
    // in setup, not the scene's sheet layer: setup is drawn over that
    SpeedCheck {
        id: speed
        anchors.fill: parent
        z: 10
        onMeasured: setup.loadQuality()
        onLowMemoryOn: setup.loadQuality()
        onClosed: continueBtn.forceActiveFocus()
    }
    Confirm {
        id: skipAsk
        anchors.fill: parent
        z: 11
        onClosed: if (!speed.visible) continueBtn.forceActiveFocus()
    }
    ProfileAdd {
        id: add
        anchors.fill: parent
        onCancel: { visible = false; continueBtn.forceActiveFocus() }
        onDone: function (p) { visible = false; setup.refresh(); setup.loadLangs(); win.loadProfiles(); continueBtn.forceActiveFocus() }
    }
}
