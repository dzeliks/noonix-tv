import QtQuick
import "Pads.js" as Pads

// settings: sections on the left, the section on the right (tvos layout)
FocusScope {
    id: settings
    readonly property real u: Theme.u
    // the first one is search: a visit opens on sources
    property int section: 1
    // upright: the sections, then the one opened in their place (back, or the header's arrow, returns)
    readonly property bool up: visible ? Theme.pagesUp : Theme.lateUp
    property bool opened: false
    readonly property string openTitle: opened ? sections[section] || "" : ""
    function leaveSection() { opened = false }
    // upright the lines start as far down as setup's, the page's name large over them
    readonly property real reach: up && !finding && !field.kbUp ? Math.max(0, height * 0.42 - page.y) : 0
    // how much of the small name in the header shows: none while the large one's there
    readonly property real nameK: { var h = !up ? null : opened || finding ? page.headerItem : menu.headerItem; return h ? h.fold : 1 }
    // upright: what the search found stands where the sections are
    readonly property bool finding: up && !opened && liveQuery !== ""
    property bool copied: false
    Timer { id: copiedTimer; interval: 2200; onTriggered: settings.copied = false }
    // a phone or tablet with nothing but a finger: no buttons to set up (a controller, remote or keyboard brings them)
    readonly property bool hideControls: Theme.android && !Desktop.tv && !Theme.keysSeen
    readonly property var sectionIds: ["search", "sources", "quality", "accounts", "profiles", "look", "audio", "subtitles", "playback", "controls", "system", "about"]
                                      .filter(function (s) { return !(hideControls && s === "controls") })
    readonly property var sectionNames: ({ search: qsTr("Search"), sources: qsTr("Sources"), quality: qsTr("Quality"), accounts: qsTr("Accounts"), profiles: qsTr("Profiles"), look: qsTr("Appearance"), audio: qsTr("Audio"),
                                           subtitles: qsTr("Subtitles"), playback: qsTr("Playback"), controls: qsTr("Controls"), system: qsTr("System"), about: qsTr("About") })
    readonly property var sections: sectionIds.map(function (s) { return sectionNames[s] })
    // what search looks for, typed in its field (a remote or pad: on the glass keyboard's card, live too)
    property string query: ""
    property bool searching: false
    readonly property string liveQuery: (searching ? entry.text : query).trim()
    property var acc: ({})
    readonly property string sectionId: sectionIds[section] || ""
    property var patterns: null
    property var desktop: null
    property var prefs: null
    property var dropped: ({ languages: [], subtitles: [] })     // turned off while here, the last one first
    onSectionIdChanged: dropped = { languages: [], subtitles: [] }
    property var langOptions: null
    property var quality: null
    property var app: ({})
    // what the screen was found to show (display.state)
    property var screen: ({})
    property var template: null
    property var update: null
    property string version: ""
    // "", "checking", "installing", "installed", or an error line
    property string updateState: ""
    property int updatePct: 0
    signal upFromTop()

    Connections {
        target: Api
        function onPushed(name, d) { if (name === "update.progress" && d) settings.updatePct = d.pct }
    }
    function checkUpdate(auto) {
        if (!auto) updateState = "checking"
        Api.call("update.check", { auto: auto }, function (ok, d) {
            if (ok) { settings.update = d; if (!auto) settings.updateState = "" }
            else if (!auto) settings.updateState = (d && d.error) ? qsTranslate("core", d.error) : qsTr("Couldn't check")
        })
    }

    function load() {
        flow.load()
        Api.call("patterns.get", {}, function (ok, d) { if (ok) settings.patterns = d })
        Api.call("desktop.status", {}, function (ok, d) { if (ok) settings.desktop = d })
        Api.call("sources.prefs", {}, function (ok, d) { if (ok) settings.prefs = d })
        Api.call("languages.options", {}, function (ok, d) { if (ok) settings.langOptions = d })
        Api.call("quality.options", {}, function (ok, d) { if (ok) settings.quality = d })
        Api.call("settings.app", {}, function (ok, d) { if (ok) settings.app = d })
        Api.call("display.state", {}, function (ok, d) { if (ok) settings.screen = d })
        Api.call("addons.formatter", {}, function (ok, d) { if (ok) settings.template = d })
        Api.call("ping", {}, function (ok, d) { if (ok) settings.version = d.version })
        checkUpdate(true)
        Api.call("setup.accounts", {}, function (ok, d) { if (ok) settings.acc = d })
    }
    Component.onCompleted: { menu.currentIndex = section; syncRows(); load() }
    // built once and kept (main.qml warms it up): a visit shows what's loaded, load() only refreshes.
    // the rows wait for the first answers, so they never fill in one by one
    readonly property bool ready: (patterns !== null && prefs !== null && quality !== null && langOptions !== null) || readyLate.ran
    Timer { id: readyLate; property bool ran: false; interval: 1500; running: true; onTriggered: ran = true }
    onVisibleChanged: {
        if (visible) { load(); return }
        if (iconLate || iconSoon.running) putIcon()
        // the next visit starts at the top, like a fresh page
        swap.stop()
        opened = false
        page.opacity = 1
        query = ""
        showSection(1)
        page.toTop()
    }

    // what the controls section lists, in this order (the remote's actions)
    readonly property var controlActions: [
        { id: "OK", label: qsTr("Select") }, { id: "BACK", label: qsTr("Back") }, { id: "MENU", label: qsTr("Options") },
        { id: "PLAYPAUSE", label: qsTr("Play / Pause") }, { id: "RW", label: qsTr("Rewind") }, { id: "FF", label: qsTr("Fast-forward") },
        { id: "CH_DOWN", label: qsTr("Back 30 seconds") }, { id: "CH_UP", label: qsTr("Forward 30 seconds") }, { id: "HOME", label: qsTr("Home") }
    ]
    function savePrefs(p) {
        prefs = p
        Api.call("sources.setPrefs", p)
    }
    function toggleLang(listName, code) {
        var p = JSON.parse(JSON.stringify(prefs)), d = Object.assign({}, dropped), at = page.currentIndex
        var r = Theme.langToggled(p[listName] || [], d[listName], code)
        d[listName] = r.dropped
        p[listName] = r.chosen
        dropped = d
        savePrefs(p)
        if (!Input.pointing) page.currentIndex = Theme.langNext(lines, "lang:" + listName + ":" + code, at)
    }
    function appOn(key) { return app[key] !== false }
    // the row says it short, the choices in full (the default marked)
    function skipLabel(n, full) {
        if (n <= 0) return qsTr("Until the part ends")
        return !full ? qsTr("%1 s").arg(n) : n === 10 ? qsTr("%1 seconds (default)").arg(n) : qsTr("%1 seconds").arg(n)
    }
    function nextLabel(n) {
        return n === 0 ? qsTr("When the credits start") : n < 0 ? qsTr("%1 s before").arg(-n) : qsTr("%1 s after").arg(n)
    }
    function endLabel(n) { return qsTr("%1 s before the end").arg(n) }
    // a slider line moved: the value at once, saved once it rests
    function slide(l, v) {
        v = Math.max(l.from, Math.min(l.to, v))
        if (l.act === "nextsecs") win.nextSecs = v
        else if (l.act === "nextend") win.nextEndSecs = v
        else return
        slideSave.restart()
    }
    Timer {
        id: slideSave
        interval: 400
        onTriggered: { settings.setApp("next_secs", win.nextSecs); settings.setApp("next_end_secs", win.nextEndSecs) }
    }
    function setApp(key, v) {
        var a = Object.assign({}, app); a[key] = v; app = a
        Api.call("settings.setApp", { key: key, value: v })
    }

    // sections
    ListWheel { view: menu }
    // cut under the search field, wider than the lines: a lifted one keeps its rounded corners
    Item {
        id: menuBox
        readonly property real pad: 24 * settings.u
        readonly property real over: field.below ? 0 : 6 * settings.u
        x: Theme.margin - pad
        y: Theme.top(200) + (field.below ? 0 : field.height + 10 * settings.u) - over
        width: (settings.up ? settings.width - 2 * Theme.margin : 420 * settings.u) + 2 * pad
        height: (field.below && !settings.up ? field.y - 8 * Theme.pt : settings.height) - y
        clip: true
        ListView {
            id: menu
            x: menuBox.pad
            y: menuBox.over
            width: menuBox.width - 2 * menuBox.pad
            // the sections go left as one opens over them
            opacity: settings.up && (settings.opened || settings.finding) ? 0 : 1
            visible: opacity > 0
            transform: Translate { x: settings.up ? (menu.opacity - 1) * 60 * Theme.pt : 0 }
            Behavior on opacity { enabled: settings.up; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            height: menuBox.height - y
            // the last section keeps room under it (it sat on the window's edge)
            // upright: enough under a short list for the large name to fold away
            bottomMargin: settings.up ? Math.max(field.room, headerItem ? height - contentHeight + headerItem.height : 0) : field.below ? 0 : Math.max(48 * settings.u, Theme.safeBottom + 24 * settings.u)
            focus: true
            header: settings.up ? menuTop : null
            Component { id: menuTop; BigTitle { view: menu; text: qsTr("Settings"); tall: settings.reach } }
            model: settings.sections
            spacing: 8 * settings.u
            keyNavigationEnabled: true
            // keys keep the focused section well inside the screen and the list keeps up with them
            // (the default 400 px/s glide fell behind and the last ones sat under the window's edge)
            highlightRangeMode: Input.pointing ? ListView.NoHighlightRange : ListView.ApplyRange
            preferredHighlightBegin: 80 * settings.u
            preferredHighlightEnd: height - bottomMargin - 120 * settings.u
            highlightMoveDuration: 180
            highlightMoveVelocity: -1
            // the page follows once the focus rests: running down the menu doesn't rebuild it per step.
            // under the mouse it waits for the click
            onCurrentIndexChanged: if (!Input.pointing) sectionLater.restart()
            Timer { id: sectionLater; interval: 140; onTriggered: if (settings.section !== menu.currentIndex) swap.restart() }
            // the first one is the search field over them
            Keys.onUpPressed: function (e) { if (currentIndex === 0) settings.upFromTop(); else if (currentIndex === 1) settings.toField(); else decrementCurrentIndex() }
            Keys.onRightPressed: if (settings.lines.some(function (l) { return !l.header })) page.forceActiveFocus()   // a search with nothing found: nowhere to go
            Keys.onPressed: function (e) {
                if (currentIndex !== 0 || e.text.length !== 1 || e.text <= " " || (e.modifiers & Qt.ControlModifier)) return
                settings.query += e.text
                settings.toField()
                e.accepted = true
            }
            Keys.onReturnPressed: {
                // search: straight to typing
                if (currentIndex === 0) { settings.showSection(0); settings.openSearch(); return }
                if (settings.up) settings.opened = true
                if (settings.section !== currentIndex) swap.restart(); else page.forceActiveFocus()
            }
            delegate: Toggle {
                required property var modelData
                required property int index
                width: menu.width
                // search has its own field, not a line
                gone: index === 0
                visible: index > 0
                label: modelData
                checkable: false
                value: "›"
                focused: ListView.isCurrentItem && menu.activeFocus
                source: win.wallSource
                // the open section keeps a faint capsule; the mouse off the list (or the keys in the page): the
                // others go grey, so the open one reads at a glance
                // (the keys: the one they're on, the page behind follows a moment later)
                selected: (Theme.pointing ? settings.section : menu.currentIndex) === index && !settings.up
                opacity: selected || settings.up || (Theme.pointing ? menuHover.hovered : menu.activeFocus) ? 1 : 0.5
                Behavior on opacity { NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
            }
        }
    }
    HoverHandler { id: menuHover; parent: menu }

    // a section at once, without the fade (typing, a fresh visit)
    function showSection(i) {
        swap.stop()
        page.opacity = 1
        section = i
        menu.currentIndex = i
    }
    // the keys go up from the sections
    function toField() {
        menu.currentIndex = 0
        if (field.by === "keys") edit.forceActiveFocus(); else menu.forceActiveFocus()
    }
    function dropIme() { (finding || !up ? page : menu).forceActiveFocus() }
    function toMenu() { if (menu.currentIndex === 0) toField(); else menu.forceActiveFocus() }
    // back with something typed (or the page of search open): the sections again
    function leaveSearch() {
        if (!query) return false
        query = ""
        ime.text = ""
        page.toTop()
        if (up || Theme.touch) { showSection(1); menu.forceActiveFocus() } else toField()
        return true
    }
    onQueryChanged: if (query && visible) { opened = false; showSection(0); page.toTop() }
                    else if (visible && up && section === 0) showSection(1)

    // the search field: over the sections; on a phone at the thumb, over the tab bar or the phone's keyboard
    FocusScope {
        id: field
        // how it's typed: "ime" the phone's keyboard, "keys" a real one, "osk" the glass keyboard's card
        // it stays while it's typed into (a key from the phone's keyboard isn't a real one); only a remote takes over
        readonly property string now: Theme.touch ? "ime" : InputMode.remote || InputMode.pcFinger ? "osk" : "keys"
        property string by: now
        onNowChanged: {
            if (on && now !== "osk") return
            if (on) menu.forceActiveFocus()
            by = now
        }
        readonly property bool below: settings.up || Desktop.phone
        readonly property real kbTop: Math.min(settings.height, settings.mapFromItem(null, 0, ime.keyboardTop).y)
        readonly property bool kbUp: kbTop < settings.height - 1
        readonly property real room: Theme.barH + height + 20 * Theme.pt
        readonly property real textSize: below ? 16 * Theme.pt : 26 * settings.u
        readonly property bool on: edit.activeFocus || ime.activeFocus
        readonly property bool lit: on || (menu.activeFocus && menu.currentIndex === 0 && !Theme.pointing)
        z: 3
        visible: !settings.opened
        x: Theme.margin
        width: menu.width
        height: settings.up ? 46 * Theme.pt : below ? 42 * Theme.pt : 68 * settings.u
        y: !below ? Theme.top(200)
           : kbUp ? kbTop - height - 8 * Theme.pt
           : settings.height - height - (settings.up ? Theme.barH + 8 * Theme.pt : Math.max(Theme.safeBottom, 14 * Theme.pt))
        onOnChanged: {
            if (!on) by = now
            if (on) { if (!settings.up && settings.section !== 0) settings.showSection(0) }
            else if (!settings.query && settings.section === 0 && menu.currentIndex === 0 && !menu.activeFocus && !settings.searching) settings.showSection(1)
        }
        // the lines pass under it
        Rectangle {
            anchors.fill: parent
            visible: settings.up
            radius: height / 2
            color: Qt.lighter(Theme.ground, 1.25)
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Qt.rgba(1, 1, 1, field.lit ? 0.15 : 0.1)
            border.width: Math.max(1, 1.5 * settings.u)
            border.color: Qt.rgba(1, 1, 1, field.lit ? 0.32 : 0.14)
        }
        Symbol {
            id: lens
            anchors { left: parent.left; leftMargin: field.height * 0.36; verticalCenter: parent.verticalCenter }
            width: field.textSize; height: width
            name: "search"; weight: 2.2; color: Theme.fg2
        }
        EditLine {
            id: edit
            visible: field.by === "keys"
            enabled: visible
            anchors { left: lens.right; leftMargin: field.textSize * 0.6; right: clear.visible ? clear.left : parent.right; rightMargin: clear.visible ? 0 : field.height * 0.36; verticalCenter: parent.verticalCenter }
            size: field.textSize
            value: settings.query
            placeholder: qsTr("Search settings")
            onEdited: function (t) { settings.query = t }
            onDone: settings.firstHit()
            Keys.onUpPressed: settings.upFromTop()
            Keys.onDownPressed: { if (settings.finding) settings.firstHit(); else { menu.currentIndex = 1; menu.forceActiveFocus() } }
        }
        FieldText {
            visible: !edit.visible
            anchors { left: lens.right; leftMargin: field.textSize * 0.6 - 9 * u; right: clear.visible ? clear.left : parent.right; rightMargin: clear.visible ? 0 : field.height * 0.36; verticalCenter: parent.verticalCenter }
            size: field.textSize
            text: settings.searching ? entry.text : field.by === "ime" ? ime.displayText : settings.query
            placeholder: qsTr("Search settings")
            active: ime.activeFocus
        }
        ImeInput {
            id: ime
            on: field.by === "ime"
            value: settings.query
            EnterKey.type: Qt.EnterKeySearch
            onEdited: function (t) { settings.query = t }
            // the keyboard goes, what it found stays
            onDone: settings.dropIme()
        }
        Pointer {
            visible: field.by !== "keys"
            okKey: false
            takesFocus: false
            cursorShape: Qt.IBeamCursor
            onTapped: if (field.by === "ime") ime.open(); else { settings.showSection(0); settings.openSearch() }
        }
        Item {
            id: clear
            visible: settings.query !== "" && Theme.pointing
            anchors { right: parent.right; rightMargin: field.height * 0.1; verticalCenter: parent.verticalCenter }
            width: field.height * 0.8; height: field.height
            Rectangle { anchors.centerIn: parent; width: field.textSize * 1.15; height: width; radius: width / 2; color: Qt.rgba(1, 1, 1, 0.22) }
            Symbol { anchors.centerIn: parent; width: field.textSize * 0.62; height: width; name: "xmark"; weight: 3; color: Theme.fg }
            Pointer { okKey: false; takesFocus: false; onTapped: { settings.query = ""; if (ime.activeFocus) ime.text = "" } }
        }
    }

    // the section's lines, one list model per section: {label, detail, value, checkable, checked, badge, act}
    // the trailers row looks for yt-dlp again (after its card closes: maybe installed meanwhile)
    property int ytdlpTick: 0
    readonly property var lines: sectionId === "search" ? searchLines() : linesFor(sectionId)
    // search: every section's lines whose words hold all the typed ones (any case, no accents needed)
    function fold(t) { return String(t || "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/đ/g, "dj") }
    function searchLines() {
        var q = liveQuery
        if (!q) return [{ header: true, label: qsTr("Find a setting by its name or what it does") }]
        var out = []
        var words = fold(q).split(/\s+/), found = 0
        for (var i = 0; i < sectionIds.length; ++i) {
            if (sectionIds[i] === "search") continue
            var name = fold(sections[i])
            var hits = linesFor(sectionIds[i]).filter(function (l) {
                if (l.header) return false
                var hay = name + " " + fold(l.label) + " " + fold(l.detail) + " " + fold(l.value) + " " + fold(l.find)
                return words.every(function (w) { return hay.indexOf(w) >= 0 })
            })
            if (!hits.length) continue
            out.push({ header: true, label: sections[i] })
            out = out.concat(hits)
            found += hits.length
        }
        if (!found) out.push({ label: qsTr("Nothing matches"), detail: qsTr("Try another word, or fewer of them"), checkable: false })
        return out
    }
    function openSearch() {
        searching = true
        entry.open({ title: qsTr("Search settings"), placeholder: qsTr("A setting"), text: query, allowEmpty: true, phone: false })
        entry.after = function (v) { settings.query = v; settings.searching = false; if (v.trim()) Qt.callLater(settings.firstHit) }
    }
    // the focus on the first thing found
    function firstHit() {
        for (var i = 0; i < lines.length; ++i) if (!lines[i].header && (lines[i].act || lines[i].cells)) { page.currentIndex = i; page.forceActiveFocus(); return }
    }
    // pictures to pick from: a line holds a few side by side, left and right go through them
    function tiles(cells, n) {
        var out = [], find = cells.map(function (c) { return c.label }).join(" ")
        for (var i = 0; i < cells.length; i += n)
            out.push({ kind: "tiles", cells: cells.slice(i, i + n), across: n, find: (cells[0].look ? qsTr("Theme") : qsTr("App icon")) + " " + find })
        return out
    }
    function themeName(t) { return Desktop.language === "sr" ? t.sr : t.name }
    property int col: 0
    function cellAt(line) { return line && line.cells ? line.cells[Math.min(col, line.cells.length - 1)] : null }
    // the launcher's icon follows a moment after the last pick. one that goes with the theme waits until
    // you're done here: every change makes the launcher (and ios, with a note) redraw it
    property bool iconLate: false
    Timer { id: iconSoon; interval: 900; onTriggered: settings.putIcon() }
    function putIcon() {
        iconSoon.stop(); iconLate = false
        var ic = app.app_icon || ""
        Desktop.setIcon(ic === "dynamic" ? "dyn_" + Theme.look.id : ic)
    }
    onSectionChanged: if (iconLate) putIcon()
    onOpenedChanged: if (!opened && iconLate) putIcon()
    Connections { target: Qt.application; function onStateChanged() { if (settings.iconLate && Qt.application.state !== Qt.ApplicationActive) settings.putIcon() } }
    function linesFor(sid) {
        var out = []
        if (sid === "sources") {
            out = out.concat(flow.lines, flow.torrentLines)
            out.push({ header: true, label: qsTr("Release patterns") })
            var pt = patterns || {}
            out.push({ label: qsTr("Prefer"), value: "›", act: "patterns:preferred",
                       detail: (pt.preferred || []).length ? pt.preferred.join(", ") : qsTr("None. Words in a release name you like, best first, like REMUX or a language tag") })
            out.push({ label: qsTr("Hide"), value: "›", act: "patterns:excluded",
                       detail: (pt.excluded || []).length ? pt.excluded.join(", ") : qsTr("None. Releases with these words never show") })
            out.push({ header: true, label: qsTr("Advanced") })
            out.push({ label: qsTr("Noonix formatter for AIOStreams"), checkable: false, value: copied ? qsTr("Copied") : qsTr("Copy"),
                       detail: qsTr("If you run your own AIOStreams: paste it into its Formatter › Custom when a source says Unsupported formatting"), act: "copy-template" })
            if (prefs) {
                out.push({ label: qsTr("Show sources that need downloading"), checkable: true, checked: prefs.showUncached, act: "pref:showUncached" })
            }
        } else if (sid === "quality") {
            if (quality) {
                out.push({ label: qsTr("Picture quality"), checkable: false, header: true })
                out = out.concat(Theme.qualityLines(quality))
                var q = quality
                out.push({ label: qsTr("Speed check"), checkable: false, act: "bench", value: qsTr("Run"),
                           detail: q.mbps !== null && q.mbps !== undefined ? (q.checkedAt ? qsTr("Checked %1").arg(Theme.when(q.checkedAt)) + "  ·  " : "")
                                     + qsTr("%1 Mbit/s down, %2").arg(q.mbps).arg(q.device !== null && q.device !== undefined ? speedCheck.devText(q.device) : "–")
                                 : q.device !== null && q.device !== undefined ? qsTr("Last time: no internet reading, %1").arg(speedCheck.devText(q.device))
                                 : qsTr("Not measured yet: the recommendation is a guess") })
            }
            var hs = app.hdr_screen || "auto"
            var found = screen.hdr === true ? qsTr("HDR") : screen.hdr === false ? qsTr("no HDR") : ""
            out.push({ label: qsTr("HDR on this screen"), detail: qsTr("Picks the sources that suit it best. Set it yourself if the screen is guessed wrong"), checkable: false,
                       value: hs === "on" ? qsTr("On") : hs === "off" ? qsTr("Off") : found ? qsTr("Automatic (%1)").arg(found) : qsTr("Automatic"), act: "hdrscreen" })
        } else if (sid === "accounts") {
            var os = acc.opensubtitles || {}, osOn = !!os.set && app.opensubtitles !== false
            out = out.concat(flow.debridLines)
            if (out.length) out.push({ header: true, label: qsTr("Other accounts") })
            // trakt belongs to the profile that's watching
            var me = win.profile || {}, traktOn = me.trakt === "own"
            out.push({ label: "Trakt", checkable: false, value: traktOn ? qsTr("Sign out") : qsTr("Sign in"), act: "trakt",
                       detail: traktOn ? qsTr("%1 is signed in: Up Next and watch history stay in sync").arg(me.name || "")
                                       : qsTr("Up Next and watch history for %1").arg(me.name || "") })
            // built in on release builds; your own key goes first and keeps home working if tmdb refuses that one
            var tm = acc.tmdb || {}
            out.push({ label: tm.builtin ? qsTr("Your own TMDB key") : qsTr("Movie and show info (TMDB)"), checkable: false, value: tm.own ? qsTr("Change") : qsTr("Add"), act: "cred:TMDB_API_KEY",
                       detail: tm.refused ? qsTr("TMDB refused the key in use: add your own (themoviedb.org › Settings › API)")
                             : tm.own ? tm.own : tm.builtin ? qsTr("Optional: Noonix TV's own key is built in") : qsTr("Not set: home stays empty") })
            // the region's own subtitle site: a free account (its api wants one)
            var tl = acc.titlovi || {}
            out.push({ label: qsTr("Titlovi.com account"), checkable: false, value: tl.user ? qsTr("Change") : qsTr("Sign in"), act: "titlovi",
                       detail: tl.user ? qsTr("Signed in as %1").arg(tl.user) : qsTr("Free account: more Serbian, Croatian and Bosnian subtitles") })
            out.push({ label: qsTr("Use my OpenSubtitles.com account"), detail: qsTr("Also searches there with your own key; the free sources work without it"), checkable: true, checked: osOn, act: "os" })
            if (osOn) {
                out.push({ label: qsTr("OpenSubtitles API key"), detail: os.preview || "", checkable: false, value: qsTr("Change"), act: "cred:OPENSUBTITLES_API_KEY" })
                out.push({ label: qsTr("OpenSubtitles sign-in"), detail: os.user ? qsTr("Signed in as %1").arg(os.user) : qsTr("Optional: raises the daily limit"), checkable: false, value: os.user ? qsTr("Change") : "›", act: "oslogin" })
            }
        } else if (sid === "profiles") {
            for (var q = 0; q < win.profiles.length; ++q)
                out.push({ label: win.profiles[q].name, detail: qsTr("Name, colour and picture"), checkable: false, value: "›", act: "profile:" + q })
            out.push({ label: qsTr("Add profile"), checkable: false, value: "+", act: "profile-add" })
            out.push({ label: qsTr("Sign in automatically"), detail: qsTr("Open on the last profile without asking who's watching"),
                       checkable: true, checked: win.autoLogin, act: "auto-login" })
            out.push({ header: true, label: qsTr("Another device"), checkable: false })
            out.push({ label: qsTr("Export this profile"), checkable: false, value: "›", act: "profile-export",
                       detail: qsTr("%1's languages, sources and history as a file, for Noonix TV on another device").arg(win.profile ? win.profile.name : "") })
            out.push({ label: qsTr("Import a profile"), checkable: false, value: "+", act: "profile-import",
                       detail: qsTr("A .noonix file from another device, as a new profile") })
        } else if (sid === "audio" && prefs && langOptions) {
            out = out.concat(Theme.langLines("languages", langOptions.audio, prefs.languages, dropped.languages))
        } else if (sid === "subtitles" && prefs && langOptions) {
            out.push({ label: qsTr("Subtitle size"), detail: qsTr("For every video; the player's subtitles menu changes it for one title"), checkable: false,
                       value: tracks.sizeName(app.sub_size || 100), act: "subsize" })
            out.push({ label: qsTr("Balkan mode"), detail: qsTr("Treats Serbian, Croatian and Bosnian subtitles as one choice and always picks the best of them; sources that have them come first"),
                       checkable: true, checked: app.balkan_subs === true, act: "balkan" })
            out = out.concat(Theme.langLines("subtitles", langOptions.subtitles, prefs.subtitles, dropped.subtitles))
        } else if (sid === "playback") {
            if (!Theme.android || Desktop.tv)
                out.push({ label: qsTr("Match the TV's refresh rate"), detail: qsTr("Switches the TV to 24 / 25 / 50 / 60 Hz for each video (never the resolution or HDR)"), checkable: true, checked: app.refresh_match === true, act: "app:refresh_match" })
            out.push({ label: qsTr("Skip buttons"), detail: qsTr("How long Skip Intro and Skip Recap stay up if you don't press them"), checkable: false,
                       value: settings.skipLabel(win.skipSecs), act: "skipsecs" })
            out.push({ label: qsTr("Next episode"), detail: qsTr("When Next Episode shows up, counted from the start of the credits"), checkable: false,
                       value: settings.nextLabel(win.nextSecs), act: "nextsecs", slider: true, from: -60, to: 60, num: win.nextSecs, stepBy: 5 })
            out.push({ label: qsTr("Next episode without marked credits"), detail: qsTr("When Next Episode shows up if nobody marked where the credits start"), checkable: false,
                       value: settings.endLabel(win.nextEndSecs), act: "nextend", slider: true, from: 10, to: 180, num: win.nextEndSecs, stepBy: 5 })
            // trailers: in this player with the user's own yt-dlp (never shipped), else the browser.
            // only a quiet row: how to get it is one press away, nothing pops up anywhere
            if (!Theme.android) {
                var ytdl = settings.ytdlpTick >= 0 && Player.canTrailer()
                out.push(ytdl ? { label: qsTr("Trailers"), detail: qsTr("Play here like an episode, with yt-dlp"), checkable: false, value: qsTr("In the player") }
                              : { label: qsTr("Trailers"), detail: qsTr("To play them here like an episode, install the free yt-dlp"), checkable: false,
                                  // youtube's player in the app when this build has it
                                  value: WebTrailer.on ? qsTr("In the app") : Input.mouseMode ? qsTr("In the browser") : qsTr("Phone or browser"), act: "ytdlp" })
            }
            out.push({ label: qsTr("Find extra subtitles"), detail: qsTr("From OpenSubtitles, Titlovi.com and your subtitle addons, for your languages the file doesn't have"), checkable: true, checked: appOn("extra_subs"), act: "app:extra_subs" })
            if (!Theme.android)
                out.push({ label: qsTr("Dim the controllers while playing"), detail: qsTr("Lightbar off, player light low"), checkable: true, checked: appOn("pad_leds"), act: "app:pad_leds" })
        } else if (sid === "system") {
            var dk = desktop || {}
            // the language's own name, whichever one is on
            out.push({ label: qsTr("Language"), checkable: false, value: Desktop.language === "sr" ? "Srpski" : "English", act: "uilang" })
            if (!Theme.android) {
                out.push(dk.menuFixed ? { label: qsTr("In the app menu"), detail: qsTr("Installed with Noonix TV"), checkable: false }
                                      : { label: qsTr("Add to the app menu"), detail: qsTr("Find Noonix TV with your other apps"), checkable: true, checked: !!dk.menu, act: "desk:menu" })
                out.push({ label: qsTr("Open at login"), detail: qsTr("Starts Noonix TV when you sign in to this PC"), checkable: true, checked: !!dk.login, act: "desk:login" })
                // off: full screen (a tv). the window always has its title bar
                out.push({ label: qsTr("Open in a window"), detail: qsTr("A normal window with its title bar and buttons. Off: full screen"), checkable: true, checked: Remote.titleBar, act: "titlebar" })
                // more than one screen: which one it opens on
                var outs = Remote.screens()
                if (outs.length > 1 || app.screen) {
                    var onOut = outs.find(function (o) { return o.name === app.screen })
                    out.push({ label: qsTr("Screen"), detail: qsTr("Which screen Noonix TV opens on"), checkable: false,
                               value: onOut ? onOut.label : qsTr("Main screen"), act: "screen" })
                }
            }
            out.push({ label: qsTr("Fast intro"), detail: qsTr("Opens without the launch animation"), checkable: true, checked: app.fast_intro === true, act: "fastintro" })
            // only a phone with a real haptic engine (an older one would just buzz)
            if (Desktop.canHaptic)
                out.push({ label: qsTr("Haptics"), detail: qsTr("A light touch you feel on taps and switches"), checkable: true, checked: app.haptics_off !== true, act: "haptics" })
            var lm = app.low_memory || "auto", auto = Desktop.lowRam ? qsTr("On") : qsTr("Off")
            out.push({ label: qsTr("Low memory mode"), detail: qsTr("For phones and older PCs with little memory: plays up to Full HD and keeps fewer pages and pictures ready"), checkable: false,
                       value: lm === "on" ? qsTr("On") : lm === "off" ? qsTr("Off") : qsTr("Automatic (%1)").arg(auto), act: "lowmem" })
        } else if (sid === "look") {
            out.push({ header: true, label: qsTr("Theme") })
            out = out.concat(tiles(Theme.themes.map(function (t) { return { act: "theme:" + t.id, label: themeName(t), look: t, on: t === Theme.look } }), up ? 3 : 5))
            if (Desktop.canIcon) {
                var ic = app.app_icon || ""
                out.push({ header: true, label: qsTr("App icon") })
                out = out.concat(tiles([{ act: "icon:", label: "Noonix", plate: Theme.brandPlate, on: ic === "" },
                                        { act: "icon:dynamic", label: qsTr("Dynamic"), plate: Theme.look.icon, night: true, on: ic === "dynamic" },
                                        { act: "icon:white", label: qsTr("White"), plate: ["#ffffff", "#fafafc", "#ececf1"], pink: true, on: ic === "white" }]
                    .concat(Theme.themes.map(function (t) { return { act: "icon:" + t.id, label: themeName(t), plate: t.icon, on: ic === t.id } })), up ? 3 : 6))
                out.push({ label: qsTr("Dynamic"), detail: qsTr("Goes with your theme, and turns dark when this device is in dark mode"), checkable: false })
            }
            out.push({ header: true, label: qsTr("Home") })
            out.push({ label: qsTr("Titles that take turns"), detail: Theme.pagesUp ? qsTr("The big cards at the top of Home, Movies and Shows. Off: only the rows")
                                                                                  : qsTr("Home, Movies and Shows go through titles at the top by themselves. Off: only the one you're on"),
                       checkable: true, checked: app.turns_off !== true, act: "turns" })
        } else if (sid === "controls") {
            var b = Input.bindings, kind = Input.padKind
            var pos = { south: qsTr("Button 1"), east: qsTr("Button 2"), west: qsTr("Button 3"), north: qsTr("Button 4") }
            out.push({ label: qsTr("Controller"), checkable: false, header: true })
            controlActions.forEach(function (c) {
                out.push({ label: c.label, checkable: false, act: "bind:pad:" + c.id,
                           value: ((b.pad || {})[c.id] || []).map(function (x) { return Pads.text(kind, x, pos) }).join("  ·  ") || "–" })
            })
            out.push({ label: qsTr("Keyboard"), checkable: false, header: true })
            controlActions.forEach(function (c) {
                out.push({ label: c.label, checkable: false, act: "bind:keys:" + c.id,
                           value: ((b.keys || {})[c.id] || []).map(Pads.keyText).join("  ·  ") || "–" })
            })
            out.push({ label: qsTr("Built in"), checkable: false, header: true })
            out.push({ label: qsTr("Moving around"), detail: qsTr("The d-pad, the left stick and the arrow keys"), checkable: false })
            out.push({ label: qsTr("Mouse"), detail: qsTr("Point to move, click to select, right click goes back, the wheel scrolls"), checkable: false })
            out.push({ label: qsTr("Reset controls"), detail: qsTr("The controller and keyboard as they came"), checkable: false, value: qsTr("Reset"), act: "bind-reset" })
        } else if (sid === "about") {
            // who made it, with the website a press away (qr for the phone)
            out.push({ kind: "brand", label: "Noonix TV", value: version, checkable: false, act: "site" })
            var u = update, st = updateState, det, val
            if (st === "checking") { det = qsTr("Checking…"); val = "" }
            else if (st === "installing") { det = qsTr("Downloading %1").arg(u.latest); val = updatePct + "%" }
            else if (st === "installed") { det = qsTr("%1 is installed").arg(u.latest); val = qsTr("Restart") }
            else if (st !== "") { det = st; val = qsTr("Check") }
            else if (u && u.available && u.canInstall) { det = qsTr("%1 is out").arg(u.latest); val = qsTr("Install") }
            else if (u && u.available) { det = qsTr("%1 is out").arg(u.latest) + (u.why ? "  ·  " + qsTranslate("core", u.why) : ""); val = qsTr("Check") }
            else { det = u && u.latest ? qsTr("Up to date") : qsTr("Looks for a new version once a day"); val = qsTr("Check") }
            out.push({ label: qsTr("Updates"), detail: det, checkable: false, value: val, act: "update" })
            out.push({ label: qsTr("What's new"), detail: qsTr("The release notes for %1").arg(version), checkable: false, value: "›", act: "whatsnew" })
            out.push({ label: qsTr("Show what's new after an update"), checkable: true, checked: appOn("notes_auto"), act: "app:notes_auto" })
            out.push({ label: qsTr("Run setup again"), detail: qsTr("Language, profiles, Trakt, sources, picture quality, subtitles"), checkable: false, value: "›", act: "setup" })
            // tmdb's terms: their logo and this exact notice
            out.push({ label: qsTr("License"), detail: qsTr("Free software under the GNU GPL 3.0 or later. Source: github.com/dzeliks/noonix-tv"), checkable: false })
            out.push({ label: qsTr("Terms"), detail: qsTr("A player for your own videos and the sources you add; you answer for what you watch. github.com/dzeliks/noonix-tv › TERMS.md"), checkable: false })
            out.push({ label: qsTr("Credits"), checkable: false, header: true })
            out.push({ label: "", icon: "qrc:/qml/assets/credits/tmdb.svg", checkable: false,
                       detail: qsTr("This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.") })
            out.push({ label: "Trakt", detail: qsTr("Up Next, watch history and scrobbling through the Trakt API. Not affiliated with Trakt."), checkable: false })
            out.push({ label: "OpenSubtitles.com", detail: qsTr("Extra subtitles"), checkable: false })
            out.push({ label: "IntroDB", detail: qsTr("Intro, recap and credits times"), checkable: false })
            out.push({ label: qsTr("Stremio addons"), detail: qsTr("Noonix TV ships no sources: videos come from your library and the addons and extensions you add"), checkable: false })
            out.push({ label: "mpv · FFmpeg", detail: qsTr("Video playback (GPL)"), checkable: false })
            out.push({ label: "Qt", detail: qsTr("The interface (LGPL-3.0)"), checkable: false })
            out.push({ label: "Inter", detail: qsTr("Font by Rasmus Andersson (SIL Open Font License)"), checkable: false })
            out.push({ label: qsTr("Licenses"), detail: qsTr("Every bundled library with its license and source: THIRD-PARTY.txt in the app's files"), checkable: false })
            return out
        }
        return out
    }
    function run(line) {
        var a = line.act || ""
        if (flow.run(a)) return
        if (a.indexOf("theme:") === 0) {
            Theme.easeLook = true
            Theme.themeId = a.slice(6)
            setApp("theme", Theme.themeId)
            if (app.app_icon === "dynamic") iconLate = true
            return
        }
        if (a.indexOf("icon:") === 0) { setApp("app_icon", a.slice(5)); iconSoon.restart(); return }
        if (a.indexOf("patterns:") === 0) {
            var which = a.slice(9), pt = patterns || { preferred: [], excluded: [] }
            entry.open({ title: which === "preferred" ? qsTr("Preferred release patterns") : qsTr("Hidden release patterns"),
                         placeholder: "REMUX, HDR10+, /\\bITA\\b/",
                         hint: qsTr("Commas between them. Words match whole words in any case; /…/ is a regular expression. Empty clears it"),
                         text: (pt[which] || []).join(", "), allowEmpty: true,
                         check: function (v, reply) {
                             var p = { preferred: pt.preferred || [], excluded: pt.excluded || [] }
                             p[which] = v.split(",").map(function (x) { return x.trim() }).filter(function (x) { return x !== "" })
                             Api.call("patterns.set", p, function (ok, d) {
                                 if (ok) settings.patterns = d
                                 reply(ok, ok ? qsTr("Saved") : ((d && d.error) || qsTr("Couldn't save it")))
                             })
                         } })
        } else if (a === "quality:session") {
            Api.call("quality.session", { id: null }, function (ok, d) { if (ok) settings.quality = d })
        } else if (a === "quality:onopen") {
            // on: it sets the quality too, so recommended is what plays
            var on = !(quality && quality.auto && quality.checkOnOpen)
            var save = function () {
                Api.call("settings.setApp", { key: "bench_on_open", value: on }, function () {
                    Api.call("quality.options", {}, function (ok, d) { if (ok) settings.quality = d })
                })
            }
            if (on) Api.call("quality.set", { id: "auto" }, save); else save()
        } else if (a.indexOf("quality:") === 0) {
            Api.call("quality.set", { id: a.slice(8) }, function (ok, d) { if (ok) settings.quality = d })
        } else if (a === "bench") {
            speedCheck.open(true)
        } else if (a === "skipsecs") {
            choices.open({ title: qsTr("Skip buttons"), detail: qsTr("How long Skip Intro and Skip Recap stay up if you don't press them. With the controls up, they're there until the part ends"),
                           current: String(win.skipSecs),
                           options: [5, 10, 15, 30, 0].map(function (n) { return { id: String(n), label: settings.skipLabel(n, true) } }),
                           pick: function (id) { win.skipSecs = parseInt(id); settings.setApp("skip_secs", win.skipSecs) } })
        } else if (a === "whatsnew") {
            win.openWhatsNew()
        } else if (a === "subsize") {
            choices.open({ title: qsTr("Subtitle size"), detail: qsTr("For every video; the player's subtitles menu changes it for one title"),
                           current: String(app.sub_size || 100),
                           options: tracks.sizes.map(function (n) { return { id: String(n), label: tracks.sizeName(n) } }),
                           pick: function (id) { settings.setApp("sub_size", parseInt(id)) } })
        } else if (a === "hdrscreen") {
            var seen = screen.hdr === true ? qsTr("HDR") : screen.hdr === false ? qsTr("no HDR") : ""
            choices.open({ title: qsTr("HDR on this screen"), detail: qsTr("Picks the sources that suit it best. Set it yourself if the screen is guessed wrong"),
                           current: app.hdr_screen || "auto",
                           options: [{ id: "auto", label: seen ? qsTr("Automatic (%1)").arg(seen) : qsTr("Automatic") }, { id: "on", label: qsTr("On") }, { id: "off", label: qsTr("Off") }],
                           pick: function (id) { settings.setApp("hdr_screen", id) } })
        } else if (a === "screen") {
            var outList = Remote.screens(), mainOut = outList.find(function (o) { return o.main })
            var outOpts = [{ id: "", label: mainOut ? qsTr("Main screen (%1)").arg(mainOut.label) : qsTr("Main screen") }]
            // the main one is the first choice already (unless it was picked by name before)
            outList.forEach(function (o) { if (!o.main || o.name === app.screen) outOpts.push({ id: o.name, label: o.label }) })
            choices.open({ title: qsTr("Screen"), detail: qsTr("Which screen Noonix TV opens on. Unplugged, it opens on the main screen"),
                           current: outList.some(function (o) { return o.name === app.screen }) ? app.screen : "",
                           options: outOpts,
                           pick: function (id) { settings.setApp("screen", id); Remote.useScreen(id) } })
        } else if (a === "lowmem") {
            var la = Desktop.lowRam ? qsTr("On") : qsTr("Off")
            choices.open({ title: qsTr("Low memory mode"), detail: qsTr("For phones and older PCs with little memory: plays up to Full HD and keeps fewer pages and pictures ready"),
                           current: app.low_memory || "auto",
                           options: [{ id: "auto", label: qsTr("Automatic (%1)").arg(la) }, { id: "on", label: qsTr("On") }, { id: "off", label: qsTr("Off") }],
                           pick: function (id) {
                               var c = Object.assign({}, settings.app); c.low_memory = id; settings.app = c
                               Theme.lowMode = id
                               // the quality lines say what it holds back
                               Api.call("settings.setApp", { key: "low_memory", value: id }, function () {
                                   Api.call("quality.options", {}, function (ok, d) { if (ok) settings.quality = d })
                               })
                           } })
        } else if (a === "uilang") {
            var nl = Desktop.language === "sr" ? "en" : "sr"
            Desktop.setLanguage(nl)
            setApp("ui_lang", nl)
            // serbian: balkan mode for the subtitles too
            if (nl === "sr" && app.balkan_subs !== true) Api.call("setup.setBalkan", { on: true }, function () { settings.load() })
        } else if (a.indexOf("bind:") === 0) {
            var bp = a.split(":")
            bindSheet.open({ side: bp[1], action: bp[2], title: controlActions.filter(function (x) { return x.id === bp[2] })[0].label, custom: app.controls || {},
                             positions: { south: qsTr("Button 1"), east: qsTr("Button 2"), west: qsTr("Button 3"), north: qsTr("Button 4") } })
        } else if (a === "bind-reset") {
            setApp("controls", {})
            Input.setBindings({})
        } else if (a === "ytdlp") {
            ytdlpCard.open()
        } else if (a === "site") {
            // the phone in hand already: no code to scan, the browser straight away
            if (Desktop.phone || Theme.touch) Qt.openUrlExternally("https://aleksa.sh")
            else siteCard.open("https://aleksa.sh", "aleksa.sh")
        } else if (a === "trakt") {
            var p = win.profile
            if (!p) return
            if (p.trakt === "own") Api.call("profiles.setTrakt", { id: p.id, mode: "none" }, function () { win.refreshProfiles() })
            else traktCode.open(p.id, p.name)
        } else if (a.indexOf("desk:") === 0) {
            Api.call("desktop.set", { what: a.slice(5), on: !line.checked }, function (ok, d) { if (ok) settings.desktop = d })
        } else if (a === "copy-template") {
            if (template) {
                Desktop.copy(template.name + "\n\n" + template.description)
                copied = true; copiedTimer.restart()
                toast.show(qsTr("Copied"))
            }
        } else if (a.indexOf("pref:") === 0) {
            var p = JSON.parse(JSON.stringify(prefs)); var key = a.slice(5); p[key] = !p[key]; savePrefs(p)
        } else if (a.indexOf("lang:") === 0) {
            var parts = a.split(":")
            // serbian, croatian or bosnian subtitles: balkan mode picks the best of the three
            if (parts[1] === "subtitles" && ["sr", "hr", "bs"].indexOf(parts[2]) >= 0 && app.balkan_subs !== true && !line.checked)
                Api.call("setup.setBalkan", { on: true }, function () { settings.load() })
            else toggleLang(parts[1], parts[2])
        } else if (a.indexOf("app:") === 0) {
            var k = a.slice(4); setApp(k, !appOn(k))
        } else if (a === "haptics") {
            setApp("haptics_off", app.haptics_off !== true)
            Desktop.setHaptics(app.haptics_off !== true)
            if (app.haptics_off !== true) Desktop.haptic("select")
        } else if (a === "fastintro") {
            setApp("fast_intro", app.fast_intro !== true)
        } else if (a === "turns") {
            setApp("turns_off", app.turns_off !== true)
            Theme.turns = app.turns_off !== true
        } else if (a === "titlebar") {
            var windowed = !Remote.titleBar
            setApp("title_bar", windowed)
            Remote.setTitleBar(windowed)
        } else if (a === "balkan") {
            var on = app.balkan_subs !== true
            Api.call("setup.setBalkan", { on: on }, function () { settings.load() })
        } else if (a === "update") {
            var u = update
            if (updateState === "installing" || updateState === "checking") return
            if (updateState === "installed") {
                Api.call("update.relaunch", {}, function (ok) { if (ok) Qt.quit() })
            } else if (updateState === "" && u && u.available && u.canInstall) {
                updatePct = 0; updateState = "installing"
                Api.call("update.install", {}, function (ok, d) {
                    settings.updateState = ok ? (d.installed ? "installed" : "") : ((d && d.error) || qsTr("Couldn't update"))
                })
            } else checkUpdate(false)
        } else if (a.indexOf("cred:") === 0) {
            enter(a.slice(5))
        } else if (a === "os") {
            var osWas = !!(acc.opensubtitles && acc.opensubtitles.set) && app.opensubtitles !== false
            setApp("opensubtitles", !osWas)
            if (!osWas && !(acc.opensubtitles && acc.opensubtitles.set)) enter("OPENSUBTITLES_API_KEY")
        } else if (a === "titlovi") {
            entry.open({ title: qsTr("Titlovi.com username"), placeholder: qsTr("Username") })
            entry.after = function (user) {
                entry.open({ title: qsTr("Titlovi.com password"), placeholder: qsTr("Password"), secret: true,
                             check: function (v, reply) {
                                 Api.call("setup.credential", { key: "TITLOVI_LOGIN", value: { username: user, password: v } }, function (ok, d) {
                                     reply(ok && d.ok, ok ? Theme.coreText(d.message, d.count) : qsTr("Couldn't save it"))
                                 })
                             } })
                entry.after = function () { settings.load() }
            }
        } else if (a === "oslogin") {
            entry.open({ title: qsTr("OpenSubtitles username"), placeholder: qsTr("Username") })
            entry.after = function (user) {
                entry.open({ title: qsTr("OpenSubtitles password"), placeholder: qsTr("Password"), secret: true,
                             check: function (v, reply) {
                                 Api.call("setup.credential", { key: "OPENSUBTITLES_LOGIN", value: { username: user, password: v } }, function (ok, d) {
                                     reply(ok && d.ok, ok ? Theme.coreText(d.message, d.count) : qsTr("Couldn't save it"))
                                 })
                             } })
                entry.after = function () { settings.load() }
            }
        } else if (a === "setup") {
            win.openSetup()
        } else if (a.indexOf("profile:") === 0) {
            win.editProfile(win.profiles[Number(a.slice(8))], page)
        } else if (a === "profile-add") {
            win.addProfile(page)
        } else if (a === "profile-export") {
            if (win.profile) profileSheet.exportProfile(win.profile.id)
        } else if (a === "profile-import") {
            profilePick.open()
        } else if (a === "auto-login") {
            win.setAutoLogin(!win.autoLogin)
        }
    }

    readonly property var credText: ({
        TMDB_API_KEY: { title: qsTr("TMDB API key"), hint: qsTr("themoviedb.org › Settings › API › API Key (the short one)"), placeholder: qsTr("API key") },
        OPENSUBTITLES_API_KEY: { title: qsTr("OpenSubtitles API key"), hint: qsTr("opensubtitles.com › Consumers › New consumer › API key"), placeholder: qsTr("API key") }
    })
    function enter(key) {
        var t = credText[key] || Theme.debridKeys[key] || { title: key }
        entry.open({ title: t.title, hint: t.hint, placeholder: t.placeholder,
                     check: function (v, reply) {
                         Api.call("setup.credential", { key: key, value: v }, function (ok, d) {
                             reply(ok && d.ok, ok ? Theme.coreText(d.message, d.count) : qsTr("Couldn't save it"))
                         })
                     } })
        entry.after = function () { settings.load() }
    }

    // the rows on screen follow `lines` in place: a value that changes (a load answering, a toggle)
    // updates its row instead of rebuilding the list, which flickered
    ListModel { id: rows }
    // another section: out, fresh rows (they start at their size, nothing reflows), in
    SequentialAnimation {
        id: swap
        NumberAnimation { target: page; property: "opacity"; to: 0; duration: 90; easing.type: Easing.InQuad }
        ScriptAction { script: { settings.section = menu.currentIndex; page.toTop() } }
        NumberAnimation { target: page; property: "opacity"; to: 1; duration: 180; easing.type: Easing.OutCubic }
    }
    property string shownSection: ""
    onLinesChanged: {
        if (sectionId !== shownSection) {
            shownSection = sectionId
            rows.clear()
        }
        syncRows()
    }
    function norm(l) {
        return { label: l.label || "", detail: l.detail || "", value: l.value || "", checkable: !!l.checkable, checked: !!l.checked,
                 badge: l.badge || "", grip: !!l.grip, act: l.act || "", header: !!l.header, icon: l.icon || "", symbol: l.symbol || "", mark: l.mark || "", dim: !!l.dim, kind: l.kind || "",
                 slider: !!l.slider, from: l.from || 0, to: l.to || 0, num: l.num || 0, stepBy: l.stepBy || 1 }
    }
    function syncRows() {
        var L = lines
        for (var i = 0; i < L.length; ++i) {
            var n = norm(L[i])
            if (i >= rows.count) { rows.append(n); continue }
            var c = rows.get(i), same = true
            for (var k in n) if (c[k] !== n[k]) { same = false; break }
            if (!same) rows.set(i, n)
        }
        while (rows.count > L.length) rows.remove(rows.count - 1)
        // something just added: the focus goes to its row
        if (flow.focusAct) {
            var at = L.findIndex(function (l) { return l.act === flow.focusAct })
            if (at >= 0) { page.currentIndex = at; flow.focusAct = "" }
        }
    }

    ListWheel { view: page }
    ListView {
        id: page
        visible: settings.ready && (!settings.up || settings.opened || settings.finding)
        // the clip is wider than the rows: a lifted row keeps its rounded corners
        readonly property real pad: 24 * settings.u
        x: settings.up ? Theme.margin - pad : Theme.margin + menu.width + 80 * settings.u - pad
        y: Theme.top(200)
        width: settings.width - x - (Theme.sideMargin - pad)
        height: (field.kbUp ? (field.below && settings.up ? field.y - 8 * Theme.pt : field.kbTop) : settings.height) - y
        enabled: !settings.up || settings.opened || settings.finding
        topMargin: 12 * settings.u
        bottomMargin: settings.finding && !field.kbUp ? field.room : settings.up && settings.opened ? Math.max(Theme.barH + 8 * Theme.pt, headerItem ? height - topMargin - contentHeight + headerItem.height : 0) : 40 * settings.u
        header: settings.up ? pageTop : null
        Component { id: pageTop; BigTitle { view: page; text: settings.openTitle; tall: settings.reach } }
        // a scroll through what it found puts the phone's keyboard away
        onMovementStarted: if (ime.activeFocus) settings.dropIme()
        clip: true
        model: rows
        spacing: 6 * settings.u
        keyNavigationEnabled: true
        highlightRangeMode: Input.pointing ? ListView.NoHighlightRange : ListView.ApplyRange
        preferredHighlightBegin: 100 * settings.u
        preferredHighlightEnd: height - 160 * settings.u
        highlightMoveDuration: 180
        highlightMoveVelocity: -1
        // a whole section stays laid out: the rows' real heights are known, the origin doesn't drift
        cacheBuffer: 6000
        // positionViewAtBeginning() leaves out the top margin once the origin has moved: every
        // section has to start at the same height
        function toTop() {
            currentIndex = 0
            forceLayout()
            contentY = originY - topMargin
        }
        // on a slider left and right move it (back still leaves)
        Keys.onLeftPressed: { var l = settings.lines[currentIndex]; if (l && l.cells && settings.col > 0) settings.col = Math.min(settings.col, l.cells.length - 1) - 1; else if (l && l.slider) settings.slide(l, l.num - l.stepBy); else settings.toMenu() }
        Keys.onRightPressed: { var l = settings.lines[currentIndex]; if (l && l.cells) settings.col = Math.min(settings.col + 1, l.cells.length - 1); else if (l && l.slider) settings.slide(l, l.num + l.stepBy) }
        Keys.onReturnPressed: if (settings.lines[currentIndex] && !settings.lines[currentIndex].header && !settings.lines[currentIndex].slider) settings.run(settings.cellAt(settings.lines[currentIndex]) || settings.lines[currentIndex])
        // headers are only titles: the focus steps over them
        function step(d) {
            var i = currentIndex + d
            while (i >= 0 && i < count && settings.lines[i].header) i += d
            if (i < 0 || i >= count) return false
            currentIndex = i
            return true
        }
        Keys.onUpPressed: if (!step(-1)) { if (settings.finding) settings.toField(); else settings.upFromTop() }
        Keys.onDownPressed: step(1)
        onActiveFocusChanged: if (activeFocus && settings.lines[currentIndex] && settings.lines[currentIndex].header) step(1)
        // the view puts its delegates at x 0: the inset (room for the lift) goes on the line inside
        Reorder {
            id: mover
            view: page
            grips: function (i) { return !!settings.lines[i] && !!settings.lines[i].grip }
            onMoved: function (a, b) {
                var l = settings.lines[a].act.split(":"), p = JSON.parse(JSON.stringify(settings.prefs))
                p[l[1]] = Theme.langMoved(p[l[1]], l[2], settings.lines[b].code)
                page.currentIndex = b
                settings.savePrefs(p)
            }
        }
        delegate: Item {
            id: lineItem
            required property var model
            required property int index
            width: page.width
            height: line.height
            z: mover.from === index ? 2 : 0
            property real shift: mover.shift(index)
            Behavior on shift { enabled: !mover.still; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            transform: Translate { y: mover.from === lineItem.index ? mover.dy : lineItem.shift }
            Loader {
                id: line
                x: page.pad
                width: page.width - 2 * page.pad
                sourceComponent: model.header ? headerLine : model.kind === "brand" ? brandLine : model.kind === "tiles" ? tilesLine : toggleLine
            }
            Component {
                id: headerLine
                // a section that opens with a header starts where the others' first row does
                Text {
                    height: (index === 0 ? 52 : 90) * settings.u + bottomPadding
                    bottomPadding: 14 * settings.u
                    verticalAlignment: Text.AlignBottom
                    text: model.label
                    color: Theme.fg2
                    font { family: Theme.display; pixelSize: Theme.fs(26 * settings.u); weight: Font.DemiBold }
                }
            }
            Component {
                id: tilesLine
                Row {
                    id: tl
                    readonly property var line: settings.lines[index] || ({})
                    readonly property var cells: line.cells || []
                    readonly property real gap: (settings.up ? 12 * Theme.pt : 24 * settings.u)
                    spacing: gap
                    topPadding: 6 * settings.u; bottomPadding: 10 * settings.u
                    Repeater {
                        model: tl.cells.length
                        LookTile {
                            required property int modelData
                            width: (page.width - 2 * page.pad - tl.gap * (tl.line.across - 1)) / tl.line.across
                            cell: tl.cells[modelData] || ({})
                            lit: page.currentIndex === lineItem.index && Math.min(settings.col, tl.cells.length - 1) === modelData && page.activeFocus
                            onPointed: settings.col = modelData
                        }
                    }
                }
            }
            Component {
                id: brandLine
                Item {
                    id: br
                    readonly property bool foc: page.currentIndex === index && Theme.lit(page.activeFocus, brPt)
                    readonly property real u: settings.u
                    height: 220 * u
                    // the card's corners follow the icon's (22.4 % of it) + the 40 around it
                    RowGlass {
                        anchors.fill: parent
                        radius: 72 * br.u
                        lit: br.foc
                        rest: Qt.rgba(1, 1, 1, 0.06)
                        source: win.wallSource
                        scale: br.foc ? 1.02 : 1
                        Behavior on scale { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
                    }
                    Image {
                        id: appIcon
                        x: 40 * br.u
                        anchors.verticalCenter: parent.verticalCenter
                        width: 140 * br.u; height: width
                        source: "qrc:/noonix-tv.svg"
                        sourceSize: Qt.size(width * Theme.dpr, height * Theme.dpr)
                    }
                    Column {
                        anchors { left: appIcon.right; leftMargin: 36 * br.u; right: parent.right; rightMargin: 40 * br.u; verticalCenter: parent.verticalCenter }
                        spacing: 6 * br.u
                        Text {
                            text: model.label
                            color: Theme.fg
                            font { family: Theme.display; pixelSize: Theme.fs(44 * br.u); weight: Font.Bold }
                        }
                        Text {
                            visible: model.value !== ""
                            text: qsTr("Version %1").arg(model.value)
                            color: br.foc ? Theme.fg2 : Theme.fg3
                            font { family: Theme.text; pixelSize: Theme.fs(22 * br.u) }
                        }
                        Item { width: 1; height: 8 * br.u }
                        // "created by" in the ui's words, the name always as it's written
                        Text {
                            textFormat: Text.StyledText
                            text: qsTr("Created by %1").arg("<b>aleksa.sh</b>")
                            color: br.foc ? Theme.fg : Theme.fg2
                            font { family: Theme.text; pixelSize: Theme.fs(26 * br.u) }
                        }
                    }
                    Text {
                        anchors { right: parent.right; rightMargin: 40 * br.u; verticalCenter: parent.verticalCenter }
                        text: "›"
                        color: br.foc ? Theme.fg : Theme.fg2
                        font { family: Theme.text; pixelSize: Theme.fs(34 * br.u) }
                    }
                    Pointer { id: brPt }
                }
            }
            Component {
                id: toggleLine
                Toggle {
                    label: model.label
                    detail: model.detail
                    value: model.value
                    checkable: model.checkable
                    checked: model.checked
                    badge: model.badge
                    grip: model.grip
                    lifted: mover.from === index
                    onGripped: mover.start(index)
                    onDragged: function (dy) { mover.drag(dy) }
                    onDropped: function (ok) { mover.drop(ok) }
                    icon: model.icon
                    symbol: model.symbol
                    mark: model.mark
                    dim: model.dim
                    inert: !model.act && !model.checkable
                    focused: page.currentIndex === index && page.activeFocus
                    source: win.wallSource
                    slider: model.slider
                    from: model.from
                    to: model.to
                    num: model.num
                    stepBy: model.stepBy
                    onSlid: function (v) { page.currentIndex = index; settings.slide(settings.lines[index], v) }
                }
            }
        }
    }

    SpeedCheck {
        id: speedCheck
        parent: win.sheetLayer
        anchors.fill: parent
        onMeasured: Api.call("quality.options", {}, function (ok, d) { if (ok) settings.quality = d })
        onLowMemoryOn: settings.load()
        onClosed: page.forceActiveFocus()
    }

    Choices {
        id: choices
        parent: win.sheetLayer
        anchors.fill: parent
        onClosed: page.forceActiveFocus()
    }

    BindSheet {
        id: bindSheet
        parent: win.sheetLayer
        anchors.fill: parent
        onClosed: page.forceActiveFocus()
        onSaved: function (c) { settings.setApp("controls", c) }
    }

    SiteCard {
        id: siteCard
        parent: win.sheetLayer
        anchors.fill: parent
        onClosed: page.forceActiveFocus()
    }
    YtdlpCard {
        id: ytdlpCard
        parent: win.sheetLayer
        anchors.fill: parent
        // back on the trailers row, now saying where they play
        onClosed: { settings.ytdlpTick++; page.forceActiveFocus() }
    }

    TraktCode {
        id: traktCode
        parent: win.sheetLayer
        anchors.fill: parent
        onDone: function (ok) { win.refreshProfiles(); page.forceActiveFocus() }
    }

    SourcesFlow {
        id: flow
        parent: win.sheetLayer
        anchors.fill: parent
        entry: entry
        enterKey: settings.enter
        onBack: page.forceActiveFocus()
    }

    FolderPicker {
        id: profilePick
        parent: win.sheetLayer
        anchors.fill: parent
        files: ["noonix"]
        caption: qsTr("Import a profile")
        onPicked: function (path) { profileSheet.importFile(path) }
        onClosed: if (!profileSheet.visible) page.forceActiveFocus()
    }

    ProfileSheet {
        id: profileSheet
        parent: win.sheetLayer
        anchors.fill: parent
        onClosed: page.forceActiveFocus()
        onImported: { win.refreshProfiles(); settings.load() }
    }

    KeyEntry {
        id: entry
        parent: win.sheetLayer
        anchors.fill: parent
        property var after: null
        onCancel: { close(); after = null; if (settings.searching) { settings.searching = false; menu.forceActiveFocus() } else page.forceActiveFocus() }
        onDone: function (v) {
            close()
            var f = after; after = null
            if (f) f(v)
            if (!isOpen) page.forceActiveFocus()
        }
    }
}
