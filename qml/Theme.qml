pragma Singleton
import QtQuick
import "Themes.js" as Themes

// design tokens: a 1920x1080 grid scaled to the screen (u = 2 on the 4k tv)
QtObject {
    property real u: 1
    // device pixels per point (phones ~2.6, scaled desktops): images and backdrop copies are sized in these
    property real dpr: 1
    // a backdrop copy for glass, ~1000 device px across whatever the screen: a quarter at 4k, half on
    // a phone or at 1080p (a quarter of a phone's points was ~220 px: the frost came out in blocks)
    function copySize(w, h) {
        var k = Math.min(0.5, Math.max(0.25, 1000 / Math.max(1, w * dpr)))
        return Qt.size(Math.max(1, Math.round(w * dpr * k)), Math.max(1, Math.round(h * dpr * k)))
    }
    // the frost's two blur passes: their taps are one texel of this, so they render at exactly this
    // size (at the screen's density they skipped texels of the big copy and the frost streaked)
    readonly property size frostSize: upright ? Qt.size(135, 240) : Qt.size(240, 135)
    // a phone held upright (demo builds, Desktop.upright): Main sets it from the window's shape. pages keep
    // the layout they had while a video turns the phone (pagesUp)
    property bool upright: false
    property bool pagesUp: false
    // the pages out of sight follow a moment later (Main): the turn itself has only what's on screen to lay out
    property bool lateUp: false
    // upright builds keep both layouts of a page, each at its own size: turning the phone only swaps them
    property real landW: 1920
    property real landH: 1080
    // one point of a phone's screen (dp there): the upright layouts are drawn in these
    property real pt: 1
    // a phone's text: the tv's sizes come out too small to read in the hand, so the small ones grow towards
    // 20 points (more in upright builds), never under 11. large ones and other screens stay. the same
    // both ways up: a size changing with the turn laid every text out again in the middle of it
    readonly property real textLift: !Desktop.phone ? 0 : Desktop.upright ? 0.2 : 0.14
    function fs(px) {
        if (!textLift) return px
        var s = px / pt
        return s >= 20 ? px : Math.max(11, s + (20 - s) * textLift) * pt
    }
    // a sheet's width: what it was made with, or what the window leaves it
    function fit(w) { return Math.min(w * u, gw * u - (upright ? 32 * pt : 96 * u)) }
    // the window in grid units (1920x1080 on a 16:9 screen, ~1630x770 on a phone): layouts that
    // run short of room ask these instead of assuming the tv's page
    property real gw: 1920
    property real gh: 1080
    // size classes: short = a phone in landscape, compact = narrow (portrait, small windows; later)
    readonly property bool short: Desktop.upright || gh < 900
    readonly property bool compact: gw < 1200
    // the narrowest grid the layouts are made for (Main sets it); lower it once every page has a
    // compact layout. phones draw larger (Desktop.boost): their grid is narrower
    property real minGridW: 1920
    // a phone, tablet or android tv: no desktop parts, a device rather than a pc
    readonly property bool android: Qt.platform.os === "android"
    // a finger or the mouse was used last (Main keeps it in step with Input.pointing)
    property bool pointing: false
    // a controller, remote or keyboard has been used: a phone or tablet shows its controls settings only then
    property bool keysSeen: false
    // a finger on a phone or tablet: no focus marks, taps instead
    readonly property bool touch: android && pointing && !mouseMode
    // a mouse is in use (a keyboard beside it keeps it, a remote or pad key ends it): the pointer's
    // own controls show (the volume slider, row arrows). a remote never sees them
    property bool mouseMode: false
    // the picture fills the screen (cropped) instead of fitting it, for the whole run of the app
    property bool videoFill: false
    // counts up every 30 s (main's timer): artwork off screen for a few of these lets go of its pixels
    property int nap: 0
    // low memory mode (settings: "auto" | "on" | "off"; auto = a phone with little ram): no pages
    // built ahead, artwork let go sooner, less looked ahead, a lighter backdrop, playback up to 1080p
    property string lowMode: "auto"
    readonly property bool lowMemory: lowMode === "on" || (lowMode !== "off" && Desktop.lowRam)
    // the suggestions that take turns at the top of home, movies and shows (settings)
    property bool turns: true
    readonly property real backdropScale: lowMemory ? 0.75 : 1
    // posters and stills, many at once: low memory decodes them a little under the screen's density
    readonly property real artDpr: lowMemory ? Math.min(dpr, 1.5) : dpr
    readonly property bool mouse: mouseMode
    // the focus look of something under a Pointer: a finger only while it's down, the mouse only
    // while it's on it (the focus stays where the mouse left it, unlit), keys always
    function lit(focus, pt) { return touch ? pt.lights : !!focus && (!pointing || pt.containsMouse) }
    // under the pointer: the mouse while it's the one in use, a finger only while it's down
    function hover(pt) { return touch ? pt.down : pointing && pt.containsMouse }
    // the words for what was used last: the remote's, a tap's or a click's
    function say(remote, tap, click) { return !pointing ? remote : touch ? tap : click }
    // how dark the frost behind a full-screen prompt or sheet is
    readonly property real veil: 0.74
    readonly property color skeleton: Qt.rgba(1, 1, 1, 0.1)
    // sf pro where the pc has it (apple's licence: it can't ship with us), else the bundled inter
    readonly property var families: Qt.fontFamilies()
    function has(f) { return families.indexOf(f) >= 0 }
    readonly property bool needInter: !has("SF Pro Display") || !has("SF Pro Text") || !has("SF Pro Rounded")
    property FontLoader inter: FontLoader { source: needInter ? "qrc:/fonts/InterVariable.ttf" : "" }
    readonly property string fallback: inter.name || "Inter"
    readonly property string display: has("SF Pro Display") ? "SF Pro Display" : fallback
    readonly property string text: has("SF Pro Text") ? "SF Pro Text" : fallback
    readonly property string rounded: has("SF Pro Rounded") ? "SF Pro Rounded" : fallback

    readonly property color bg: "#000000"
    // the backdrop's colours (themes/themes.json, settings › look). Sky draws them
    property string themeId: ""
    readonly property var themes: Themes.list
    readonly property var look: Themes.get(themeId)
    function themeName(t) { return Desktop.language === "sr" ? t.sr : t.name }
    // pictures to pick from as lines of n (TilesRow); what: the word search finds them by
    function tiles(cells, n, what) {
        var out = [], find = what + " " + cells.map(function (c) { return c.label }).join(" ")
        for (var i = 0; i < cells.length; i += n) out.push({ kind: "tiles", cells: cells.slice(i, i + n), across: n, find: find })
        return out
    }
    function themeTiles(n, what, some) {
        return tiles((some || themes).map(function (t) { return { act: "theme:" + t.id, label: themeName(t), look: t } }), n, what)
    }
    // setup shows a few, the one that's on among them; the rest are in settings
    readonly property real tileRound: upright ? 16 * pt : 24 * u
    function fewThemes() {
        var few = themes.slice(0, 6)
        if (few.indexOf(look) < 0) few[5] = look
        return few
    }
    function pickTheme(id, icon) {
        easeLook = true
        themeId = id
        if (icon === "dynamic") putIcon(icon)
    }
    // the launcher's icon follows once you leave the app (NoonixActivity.setIcon)
    function putIcon(ic) { Desktop.setIcon(ic === "dynamic" ? "dyn_" + look.id : ic || "") }
    // one that's gone since (its theme was) is the app's own
    function knownIcon(ic) { return ic === "dynamic" || ic === "white" || themes.some(function (t) { return t.id === ic }) ? ic : "" }
    // a new one eases in, but not the one the app starts with
    property bool easeLook: false
    // where the covers' shading ends too: a cover fades into the page, not into black
    property color deep: look.deep
    property color ground: look.top
    property color skyA: look.c1
    property color skyB: look.c2
    property color wideTop: look.wideTop
    property color wideEnd: look.wideEnd
    Behavior on deep { enabled: easeLook; ColorAnimation { duration: 320 } }
    Behavior on ground { enabled: easeLook; ColorAnimation { duration: 320 } }
    Behavior on skyA { enabled: easeLook; ColorAnimation { duration: 320 } }
    Behavior on skyB { enabled: easeLook; ColorAnimation { duration: 320 } }
    Behavior on wideTop { enabled: easeLook; ColorAnimation { duration: 320 } }
    Behavior on wideEnd { enabled: easeLook; ColorAnimation { duration: 320 } }
    Behavior on accent { enabled: easeLook; ColorAnimation { duration: 320 } }
    function shade(a) { return Qt.alpha(deep, a) }
    readonly property color fg: "#FFFFFF"
    readonly property color fg2: Qt.rgba(1, 1, 1, 0.66)
    readonly property color fg3: Qt.rgba(1, 1, 1, 0.42)
    // the small lines under a story: solid (a see-through grey dimmed to nothing over a light backdrop)
    readonly property color meta: "#cecfd3"
    property color accent: look.accent
    // the accent says what's picked or how far something is, always flat: no words, icons or main buttons in
    // it. a switch takes the fill. white says where the focus is
    property color accentSoft: look.soft
    property color accentFill: look.fill
    Behavior on accentSoft { enabled: easeLook; ColorAnimation { duration: 320 } }
    Behavior on accentFill { enabled: easeLook; ColorAnimation { duration: 320 } }
    // the logo's plate (kitty/plate.svg)
    readonly property var brandPlate: ["#FF9BCF", "#F0559F", "#B8246E"]
    readonly property color focusFg: "#1C1C1E"
    readonly property color cached: "#FFD60A"
    readonly property color danger: "#FF6F7D"

    // a notch or punch hole on a side (android, either landscape): content stays clear of it on that
    // side only, the other one keeps its usual margin
    property real safeLeft: 0
    property real safeRight: 0
    property real safeTop: 0            // upright: the status bar or the camera
    property real safeBottom: 0         // a gesture bar / nav bar along the bottom
    // phones: a slim rail at the left edge instead of the top bar (F1 step 1, like the iphone's); pages keep
    // their layout, the side margin makes room for it
    // a desktop window made phone-shaped (wide and short, Main decides with some give) gets it too
    // a phone at a tablet's size (a foldable opened up) gets the top bar back (Main sets it)
    readonly property bool rail: (Desktop.phone && !tabletSize) || deskRail
    property bool deskRail: false
    property bool tabletSize: false
    // 0 the top bar .. 1 the rail, eased (Main): the bars cross-fade and the pages slide over with it
    property real railK: rail ? 1 : 0
    readonly property real railW: 118
    // the rail is up (Main: no title page, nothing playing): only then do pages make room for it
    property bool railShown: true
    // what the top bar took at the top of a page, given back under the rail: a page's top y (in grid
    // units, as if under the bar) lifted by it, never into the edge
    readonly property real headH: Math.max(safeTop + 8 * pt, 20 * pt) + 52 * pt    // upright: the page's name and the face, some air over them
    readonly property real barH: Math.max(safeBottom, 12 * pt) + 64 * pt  // upright: the tab bar
    function top(y) { return upright ? headH + 8 * pt + Math.max(0, y - 174) * u : y * u + railK * (Math.max(44 * u, (y - 126) * u) - y * u) }
    readonly property real railRoom: railShown ? railK * (railW + 24) * u : 0
    readonly property real margin: upright ? 20 * pt : marginL
    readonly property real marginL: Math.max(96 * u, safeLeft + 20 * u) + railRoom   // the left side margin (tv: both)
    readonly property real sideMargin: upright ? 20 * pt : sideMarginL
    readonly property real sideMarginL: Math.max(96 * u, safeRight + 20 * u)   // the right side: the rail's room is on the left only
    // every on-screen keyboard's width (search's column, the cards' content), on the 1080 grid
    readonly property real keyboardW: 575
    readonly property real radius: 22 * u

    // springs shared by every focus lift, so the whole ui moves alike
    // how much of the screen the phone's keyboard took the last time, held up and sideways (a first guess)
    property real keysUp: 0.38
    property real keysSide: 0.52
    readonly property real springK: 4.2
    readonly property real springDamp: 0.62
    // the mouse lighting a button up (and letting it go): one eased step, no spring, white over the
    // glass instead of a cross-fade (two fades at once dipped through see-through grey)
    readonly property int hoverMs: 170
    // the mouse: the lists under it and when the wheel last moved one
    // shields up (setup, sheets): the pages under them take no finger drags
    property int shields: 0
    // the ones up, the last one on top, and how often that changed (Pointer: only what's on top lights)
    property var shieldList: []
    property int shieldTurn: 0
    function shield(s, up) {
        shieldList = up ? shieldList.concat([s]) : shieldList.filter(function (o) { return o !== s })
        shields = shieldList.length
        shieldTurn++
    }
    // behind the shield on top
    function covered(item) {
        if (!shields) return false
        var top = shieldList[shields - 1].parent
        for (var d = item; d; d = d.parent) if (d === top) return false
        return true
    }
    property var wheelList: null
    property var wheelRow: null
    property double wheelAt: 0

    function px(v) { return v * u }
    // bytes a second, as downloads say it
    function rate(b) {
        if (b < 1e6) return Math.round(b / 1000) + " KB/s"
        var m = b / 1e6
        return (m < 10 ? m.toFixed(1).replace(".", Qt.locale().decimalPoint) : String(Math.round(m))) + " MB/s"
    }
    function time(secs) {
        secs = Math.max(0, Math.floor(secs || 0))
        var h = Math.floor(secs / 3600), m = Math.floor(secs / 60) % 60, s = secs % 60
        return (h ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(s).padStart(2, "0")
    }
    function runtime(mins) {
        if (!mins) return ""
        var h = Math.floor(mins / 60), m = mins % 60
        return h ? h + "h " + (m ? m + "m" : "") : m + "m"
    }
    // a counted line in english, which has no translation file to settle "(s)" in qsTr("%n season(s)", "", n)
    function escapeHtml(t) { return String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    function counted(t, n) { return t.replace("(s)", n === 1 ? "" : "s") }
    // a language list's lines: the chosen ones in their order, then the rest, what was just turned off on top
    function langLines(list, opts, chosen, dropped) {
        function line(o) {
            var r = chosen.indexOf(o.code)
            return { label: qsTranslate("core", o.name), checkable: true, checked: r >= 0, badge: r >= 0 ? String(r + 1) : "",
                     grip: r >= 0 && chosen.length > 1, code: o.code, act: "lang:" + list + ":" + o.code,
                     detail: o.code === "balkan" ? qsTr("Whichever fits the release best, Serbian first on a tie") : "" }
        }
        function at(codes) { return codes.map(function (c) { return opts.filter(function (o) { return o.code === c })[0] }).filter(function (o) { return !!o }) }
        var off = dropped.filter(function (c) { return chosen.indexOf(c) < 0 })
        var rest = at(off).concat(opts.filter(function (o) { return chosen.indexOf(o.code) < 0 && off.indexOf(o.code) < 0 }))
        var out = [{ header: true, checkable: false, label: qsTr("Selected languages, first choice on top") }].concat(at(chosen).map(line))
        return rest.length ? out.concat([{ header: true, checkable: false, label: qsTr("More languages") }], rest.map(line)) : out
    }
    // on or off (the last one stays on): {chosen, dropped}
    function langToggled(chosen, dropped, code) {
        var on = chosen.indexOf(code) >= 0
        if (on && chosen.length < 2) return { chosen: chosen, dropped: dropped }
        var others = function (l) { return l.filter(function (c) { return c !== code }) }
        return { chosen: on ? others(chosen) : chosen.concat([code]), dropped: on ? [code].concat(others(dropped)) : others(dropped) }
    }
    // where the keys go on: one turned off is on top of the rest (ok again puts it back), one turned on leaves
    // them on the next
    function langNext(lines, act, i) {
        var at = lines.findIndex(function (l) { return l.act === act })
        return at < 0 || lines[at].checked ? Math.min(i + 1, lines.length - 1) : at
    }
    function langMoved(chosen, code, to) {
        var a = chosen.indexOf(code), b = chosen.indexOf(to), l = chosen.slice()
        if (a >= 0 && b >= 0) l.splice(b, 0, l.splice(a, 1)[0])
        return l
    }
    readonly property bool padHints: Remote.inputKind === "pad" && !Input.pointing
    // page up / down (a pad's triggers) in a row or a grid: by items at once. the right trigger goes on,
    // a remote's channel up goes back up
    function skip(e, view, by) {
        if (e.key !== Qt.Key_PageUp && e.key !== Qt.Key_PageDown) return false
        var on = (e.key === Qt.Key_PageUp) === (Remote.inputKind === "pad")
        if (view.count > 0) view.currentIndex = Math.max(0, Math.min(view.count - 1, view.currentIndex + (on ? by : -by)))
        e.accepted = true
        return true
    }
    function playKey(e) { return e.key === Qt.Key_MediaTogglePlayPause || e.key === Qt.Key_MediaPlay }
    // "today", "tomorrow", "Sat 25 Oct"
    function day(iso) {
        if (!iso) return ""
        var d = new Date(iso), now = new Date()
        var a = new Date(now.getFullYear(), now.getMonth(), now.getDate()), b = new Date(d.getFullYear(), d.getMonth(), d.getDate())
        var diff = Math.round((b - a) / 86400000)
        return diff === 0 ? qsTr("today") : diff === 1 ? qsTr("tomorrow") : Qt.formatDate(d, "ddd d MMM")
    }
    // a moment past (unix secs): "today at 14:20", "yesterday at 09:05", "Sat 5 Dec at 21:40"
    function when(unix) {
        var d = new Date(unix * 1000), now = new Date()
        var a = new Date(now.getFullYear(), now.getMonth(), now.getDate()), b = new Date(d.getFullYear(), d.getMonth(), d.getDate())
        var ago = Math.round((a - b) / 86400000)
        var dd = ago === 0 ? qsTr("today") : ago === 1 ? qsTr("yesterday") : Qt.formatDate(d, "ddd d MMM")
        return qsTr("%1 at %2").arg(dd).arg(Qt.formatTime(d, "HH:mm"))
    }
    // "this device" as what it is: this phone, this tablet, this tv (a pc's lines say pc themselves). the serbian
    // endings are the same for all of them
    readonly property string deviceWord: !android ? "" : Desktop.tv ? "TV" : Desktop.phone ? "phone" : "tablet"
    function dev(t) {
        if (!deviceWord) return t
        var sr = { phone: "telefon", tablet: "tablet", TV: "TV" }[deviceWord], dash = deviceWord === "TV" ? "-" : ""
        return t.replace(/\b([Tt]his|[Yy]our) ([Dd])evice\b/g, function (m, a, d) { return a + " " + (d === "D" ? deviceWord.charAt(0).toUpperCase() + deviceWord.slice(1) : deviceWord) })
                .replace(/([OoTt]v(?:aj|oj|om|og|im)) uređaj(em|a|u)?/g, function (m, a, end) { return a + " " + sr + (end ? dash + (end === "em" ? "om" : end) : "") })
    }
    // subtitle timing: "+0.4 s", "−1.2 s"
    function signedSecs(s) { return (s > 0 ? "+" : s < 0 ? "−" : "") + Math.abs(s || 0).toFixed(1).replace(".", Qt.locale().decimalPoint) + " s" }
    // a line the core sent in english (qml/CoreStrings.js lists them), %1 = its count
    function coreText(msg, count) {
        var t = qsTranslate("core", msg || "")
        return count !== undefined && count !== null ? t.arg(count) : t
    }
    // the key sheets of the debrid services an extension can ask for
    readonly property var debridKeys: ({
        TORBOX_API_KEY: { title: qsTr("TorBox API key"), hint: qsTr("torbox.app › Settings › API key"), placeholder: "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx" },
        REALDEBRID_API_KEY: { title: qsTr("Real-Debrid API token"), hint: qsTr("real-debrid.com/apitoken, signed in"), placeholder: qsTr("API token") },
        ALLDEBRID_API_KEY: { title: qsTr("AllDebrid API key"), hint: qsTr("alldebrid.com › Account › API keys › Create"), placeholder: qsTr("API key") }
    })
    readonly property var levelNames: ({ light: qsTr("Light"), hd: qsTr("Full HD"), "4k": qsTr("4K"), max: qsTr("Maximum") })
    function qualityName(id) { return levelNames[id] || id }
    // picture quality levels (quality.options) as setup / settings lines: the recommended one says so,
    // the ones above it say why they may not play well here
    // (setup shows the recommended one checked until something is picked)
    function qualityLines(q, setup) {
        if (!q || !q.levels) return []
        var names = levelNames
        var about = {
            light: qsTr("Up to 1080p in smaller files. Smooth even on slow internet"),
            hd: qsTr("1080p at full quality"),
            "4k": qsTr("4K and HDR, without the biggest untouched copies"),
            max: qsTr("Everything, up to untouched copies of 60 GB and more")
        }
        // automatic: the recommendation of the last speed check, whatever it is then (setup's pick unless one is chosen)
        var auto = q.auto || (setup && !q.chosen)
        var cur = auto ? "" : q.current, rec = 0
        for (var i = 0; i < q.levels.length; ++i) if (q.levels[i].id === q.recommended) rec = i
        var out = []
        // the player's "try lower for now" taken: said here, with the way back
        if (!setup && q.session)
            out.push({ label: qsTr("%1 for now").arg(names[q.session]), detail: qsTr("Until you quit, after playback kept stopping. OK goes back now"),
                       checkable: false, value: qsTr("Undo"), act: "quality:session" })
        // the speed check's pick; it moves on its own only when the check runs on open (the line under it)
        out.push({ label: qsTr("Recommended"), detail: qsTr("%1 here, from the last speed check").arg(names[q.recommended]), checkable: true, checked: auto, act: "quality:auto" })
        // a tv has its own speed check (not every open)
        if (!Desktop.tv)
            out.push({ label: qsTr("Check the speed when the app opens"), detail: qsTr("Measures your connection in the background and plays in the quality it suggests"),
                       checkable: true, checked: auto && q.checkOnOpen === true, act: "quality:onopen" })
        return out.concat(q.levels.map(function (l, i) {
            var warn = q.lowMemory && l.id !== "light" && l.id !== "hd" ? qsTr("Low memory mode plays up to Full HD")
                : i <= rec ? ""
                : !l.netOk ? qsTr("May stutter: wants about %1 Mbit/s, this connection has %2").arg(l.needMbps).arg(q.mbps)
                : !l.deviceOk ? Theme.dev(qsTr("May be too much for this device"))
                : qsTr("Not measured yet: may stutter here")
            return { label: names[l.id], detail: about[l.id] + (warn ? "  ·  " + warn : ""), checkable: true, checked: l.id === cur, act: "quality:" + l.id }
        }))
    }
    // "ends at 23:41" for something that still has `secs` to go
    function endsAt(secs) {
        if (!secs || secs <= 0) return ""
        return Qt.formatTime(new Date(Date.now() + secs * 1000), "HH:mm")
    }
    // track language tags (iso 639-1/2, with or without a region: en-US, es-419) as names
    function langName(tag) {
        var parts = (tag || "").split(/[-_]/), l = parts[0].toLowerCase(), region = (parts[1] || "").toUpperCase()
        var regional = { "es-419": "Spanish (Latin America)", "pt-BR": "Portuguese (Brazil)", "fr-CA": "French (Canada)",
                         "zh-HANT": "Chinese (Traditional)", "zh-TW": "Chinese (Traditional)", "zh-HK": "Chinese (Hong Kong)" }
        var r = regional[l + "-" + region] || regional[l + "-" + (parts[1] || "")]
        if (r) return qsTranslate("core", r)
        var names = { eng: "English", en: "English", srp: "Serbian", sr: "Serbian", scc: "Serbian", hrv: "Croatian", hr: "Croatian", scr: "Croatian",
                      bos: "Bosnian", bs: "Bosnian", ger: "German", deu: "German", de: "German", fre: "French", fra: "French", fr: "French",
                      spa: "Spanish", es: "Spanish", ita: "Italian", it: "Italian", rus: "Russian", ru: "Russian", jpn: "Japanese", ja: "Japanese",
                      kor: "Korean", ko: "Korean", por: "Portuguese", pt: "Portuguese", slv: "Slovenian", sl: "Slovenian", mac: "Macedonian", mkd: "Macedonian",
                      pol: "Polish", pl: "Polish", dut: "Dutch", nld: "Dutch", nl: "Dutch", tur: "Turkish", tr: "Turkish", chi: "Chinese", zho: "Chinese", zh: "Chinese",
                      bul: "Bulgarian", bg: "Bulgarian", gre: "Greek", ell: "Greek", el: "Greek", cze: "Czech", ces: "Czech", cs: "Czech",
                      slo: "Slovak", slk: "Slovak", sk: "Slovak", hun: "Hungarian", hu: "Hungarian", rum: "Romanian", ron: "Romanian", ro: "Romanian",
                      swe: "Swedish", sv: "Swedish", dan: "Danish", da: "Danish", nor: "Norwegian", nob: "Norwegian", no: "Norwegian", nb: "Norwegian",
                      fin: "Finnish", fi: "Finnish", ice: "Icelandic", isl: "Icelandic", est: "Estonian", et: "Estonian", lav: "Latvian", lv: "Latvian",
                      lit: "Lithuanian", lt: "Lithuanian", ukr: "Ukrainian", uk: "Ukrainian", ara: "Arabic", ar: "Arabic", heb: "Hebrew", he: "Hebrew",
                      hin: "Hindi", hi: "Hindi", tha: "Thai", th: "Thai", vie: "Vietnamese", vi: "Vietnamese", ind: "Indonesian", id: "Indonesian",
                      may: "Malay", msa: "Malay", ms: "Malay", fil: "Filipino", tgl: "Filipino", cat: "Catalan", ca: "Catalan", baq: "Basque", eus: "Basque",
                      glg: "Galician", gl: "Galician", per: "Persian", fas: "Persian", fa: "Persian", alb: "Albanian", sqi: "Albanian", sq: "Albanian",
                      tam: "Tamil", ta: "Tamil", tel: "Telugu", te: "Telugu", is: "Icelandic", mk: "Macedonian",
                      mon: "Mongolian", mn: "Mongolian", kaz: "Kazakh", kk: "Kazakh", geo: "Georgian", kat: "Georgian", ka: "Georgian",
                      arm: "Armenian", hye: "Armenian", hy: "Armenian", ben: "Bengali", bn: "Bengali", urd: "Urdu", ur: "Urdu",
                      kan: "Kannada", kn: "Kannada", mal: "Malayalam", ml: "Malayalam", mar: "Marathi", mr: "Marathi",
                      lat: "Latin", la: "Latin", wel: "Welsh", cym: "Welsh", cy: "Welsh", gle: "Irish", ga: "Irish",
                      swa: "Swahili", sw: "Swahili", afr: "Afrikaans", af: "Afrikaans", zul: "Zulu", zu: "Zulu",
                      yue: "Cantonese", nno: "Norwegian", und: qsTr("Unknown") }
        return names[l] ? qsTranslate("core", names[l]) : (l ? l.toUpperCase() : qsTr("Unknown"))
    }
    // the same tag short, for a button with little room: EN, SR, PT-BR
    function langCode(tag) {
        var parts = (tag || "").split(/[-_]/), l = parts[0].toLowerCase()
        var two = { eng: "en", srp: "sr", scc: "sr", hrv: "hr", scr: "hr", bos: "bs", ger: "de", deu: "de", fre: "fr", fra: "fr",
                    spa: "es", ita: "it", rus: "ru", jpn: "ja", kor: "ko", por: "pt", slv: "sl", mac: "mk", mkd: "mk", pol: "pl",
                    dut: "nl", nld: "nl", tur: "tr", chi: "zh", zho: "zh", bul: "bg", gre: "el", ell: "el", cze: "cs", ces: "cs",
                    slo: "sk", slk: "sk", hun: "hu", rum: "ro", ron: "ro", swe: "sv", dan: "da", nor: "no", nob: "nb", nno: "nn",
                    fin: "fi", ukr: "uk", ara: "ar", heb: "he", hin: "hi", tha: "th", vie: "vi", ind: "id", alb: "sq", sqi: "sq" }
        var code = (two[l] || l).toUpperCase()
        return parts[1] && parts[1].length === 2 ? code + "-" + parts[1].toUpperCase() : code
    }
}
