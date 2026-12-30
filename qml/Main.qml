import QtQuick
import QtQuick.Window
import Noonix.Core
import Noonix.Video

// noonix tv: browse ui over a black scene; during playback the window is transparent and the
// video subsurface below shows through, only the osd draws (windows: the video is drawn in the
// scene, under the ui, and the window stays opaque)
Window {
    id: win
    width: 1920
    height: 1080
    visible: false
    // windows draws the video in the scene (black behind), unless mpv has its own window under
    // this one (hdr): then see-through while video is up
    color: Qt.platform.os === "windows" && !(Video.native && videoUp) ? "black" : "transparent"
    onVideoUpChanged: { Video.showNative(videoUp); if (Desktop.upright && Theme.android) turn(videoUp) }
    title: "Noonix TV"

    // dev: NOONIX_DEBUG=1 logs where the focus goes
    onActiveFocusItemChanged: {
        if (Desktop.debug) console.log("focus:", activeFocusItem, "active:", active)
        if (cardUp && inPages(activeFocusItem)) Qt.callLater(keepCard)
    }
    // a card over the pages keeps the keys until it's answered: a page that's done loading under it
    // asks for the focus too, and the selection moved about behind the card
    readonly property var cardUp: exitPrompt.up ? exitPrompt : whatsNew.up ? whatsNew : confirmClear.up ? confirmClear : trailerQr.up ? trailerQr
        : profilePicker.visible && pickerFade.to === 1 ? profList : menuPopup.visible ? menuList : sources.up ? sources : null
    function inPages(i) {
        for (; i; i = i.parent) if (i === scene || i === nav) return true
        return false
    }
    function keepCard() { if (cardUp && inPages(activeFocusItem)) cardUp.forceActiveFocus() }
    // the 1920x1080 grid fits either way: a 4:3 or 16:10 tablet gets more height, not a narrower page.
    // a narrow window keeps the size until the grid is Theme.minGridW wide (compact layouts below 1200)
    // a desktop window smaller than 960x540 keeps u at 0.5 (text stays readable) and gets a shorter or
    // narrower grid instead, like a phone's; the window's minimum size stops it where that still fits
    // a phone held upright: the same size as on its side (the grid is as wide as that one is high)
    readonly property real u: tall ? width / 1080 * Desktop.boost
        : Math.max(Qt.platform.os === "android" ? 0 : 0.5, Math.min(height / 1080 * Desktop.boost, width / Theme.minGridW))
    readonly property bool tall: Desktop.upright && height > width && !(Theme.android && Math.min(width, height) >= 600)
    onTallChanged: { relayout(); if (turning && tall !== videoUp) turnDone.restart() }
    property bool turning: false
    // upright builds: the phone goes on its side for the video and back after it, black meanwhile (the pages
    // keep their size and place under it)
    readonly property bool holdPages: Desktop.upright && (videoUp || turning)
    function turn(on) {
        turning = true
        cover.opacity = 1
        Desktop.turnLandscape(on)
        turnLate.interval = on ? 900 : 600       // held on its side already: nothing turns
        turnLate.restart()
    }
    function turned() {
        turnLate.stop(); turnDone.stop()
        if (!turning) return
        turning = false
        laidOut = false      // nothing flies out from under the cover
        relayout()
        cover.opacity = 0
    }
    Timer { id: turnLate; onTriggered: win.turned() }
    Timer { id: turnDone; interval: 120; onTriggered: win.turned() }
    // the window's shape, handed to the pages in one step: where everything was, the other layout, and each
    // piece on its way there (Turn). while a video is up they keep the one they had
    property real pageW: width
    property real pageH: height
    property bool laidOut: false
    function relayout() {
        if (!Desktop.upright) return
        if (holdPages) { Theme.upright = tall; return }
        if (Theme.upright === tall && pageW === width && pageH === height && laidOut) return
        var swap = laidOut && Theme.pagesUp !== tall
        var was = swap ? Turn.look(pageW, pageH) : null
        Theme.landW = Math.max(width, height)
        Theme.landH = Math.min(width, height)
        Theme.upright = tall
        Theme.pagesUp = tall
        pageW = width
        pageH = height
        if (!laidOut) Theme.lateUp = tall
        laidOut = true
        if (!swap) return
        lateTurn.restart()
        if (menuPopup.visible) menuPopup.visible = false
        // at once (android can draw before anything queued runs), and again when the lists have settled
        placeTurn(was)
        Qt.callLater(function () {
            placeTurn(was)
            turnFrames.count = 0
            turnFrames.enabled = true
            turnGo.restart()
        })
    }
    function placeTurn(was) {
        var l = currentPage()
        if (l && l.item && l.item.settle) l.item.settle()
        Turn.play(was, win.width, win.height)
    }
    // the pieces leave once the new layout has been on screen: a slow first frame would eat their way
    Connections {
        id: turnFrames
        property int count: 0
        target: win
        enabled: false
        function onFrameSwapped() { if (++count >= 2) turnGo.triggered() }
    }
    Timer { id: turnGo; interval: 900; onTriggered: { stop(); turnFrames.enabled = false; Turn.run() } }
    Timer { id: lateTurn; interval: 700; onTriggered: Theme.lateUp = Theme.pagesUp }
    Binding { target: Theme; property: "pt"; value: Theme.android ? 1 : Math.min(win.width, win.height) / 411 }
    Binding { target: Theme; property: "safeTop"; value: safeProbe.SafeArea.margins.top }
    onUChanged: { Theme.u = u; Theme.gw = width / u; Theme.gh = height / u }
    Binding { target: Theme; property: "minGridW"; value: Desktop.gridW > 0 ? Desktop.gridW : 1920 / Desktop.boost }
    Binding { target: Theme; property: "pointing"; value: Input.pointing === true }
    Binding { target: Theme; property: "railShown"; value: !win.detailStack.length && !win.playing }
    Connections {
        target: Input
        function onPointingChanged() { if (Input.pointing !== true) Theme.keysSeen = true }
        function onPadKindChanged() { Theme.keysSeen = true }
    }
    Binding { target: Theme; property: "dpr"; value: Math.max(1, Screen.devicePixelRatio) }
    Binding { target: Theme; property: "mouseMode"; value: Input.mouseMode === true }
    Timer { interval: 30000; repeat: true; running: true; onTriggered: Theme.nap++ }
    // the window's safe area: backgrounds still go under a cutout, the side margins clear it
    Item { id: safeProbe; anchors.fill: parent }
    Binding { target: Theme; property: "safeLeft"; value: safeProbe.SafeArea.margins.left; when: !win.tall; restoreMode: Binding.RestoreNone }
    Binding { target: Theme; property: "safeRight"; value: safeProbe.SafeArea.margins.right; when: !win.tall; restoreMode: Binding.RestoreNone }
    Binding { target: Theme; property: "safeBottom"; value: safeProbe.SafeArea.margins.bottom }
    onWidthChanged: { Theme.gw = width / u; railCheck(); relayout() }
    onHeightChanged: { Theme.gh = height / u; railCheck(); relayout() }
    // a desktop window made phone-shaped (twice as wide as tall or more, under 900 high) takes the
    // phones' side rail; a little give either way so a resize along the line doesn't flip it back and forth
    function railCheck() {
        Theme.tabletSize = Theme.android && Math.min(width, height) >= 600   // dp there; the pc phone test is px
        if (Desktop.phone || Theme.android) return
        var a = width / Math.max(1, height)
        Theme.deskRail = height < 900 && (Theme.deskRail ? a >= 1.9 : a >= 2.0)
    }
    // the switch eased: the old bar fades, the new one comes in, margins and tops slide over
    Item {
        id: railEase
        property real k: Theme.rail ? 1 : 0
        Behavior on k { enabled: !Desktop.upright; NumberAnimation { duration: 360; easing.type: Easing.InOutCubic } }
    }
    Binding { target: Theme; property: "railK"; value: railEase.k }

    // ---- state
    property string page: "home"
    property var detailStack: []
    // the page stays under a title's own page till that's all there (gone at once, the screen dipped to black)
    readonly property bool pageCovered: detailStack.length > 0 && detailsL.opacity === 1
    property var profiles: []
    property var profile: null
    readonly property bool playing: Player.state !== "idle"
    property bool videoUp: false          // ui hidden, video visible
    property var playTarget: null
    // the card or page it came from (its title for the sources sheet)
    property var playFrom: null
    property var fallbacks: []            // ranked sources left to try when one fails or never starts
    property bool retried: false
    property bool handPicked: false       // this source was chosen in the list: a failure asks, never moves on by itself
    property int autoTries: 0             // whole lists asked again after every runner-up failed
    property string autoReq: ""
    property bool setupDone: true
    property bool autoLogin: false       // off: "who's watching?" after the launch splash
    property bool matchTipOff: true      // "don't show again" on the match tip (settings say otherwise)
    property int skipSecs: 10            // how long a skip button stays up unpressed (0: until its part ends)
    property int nextSecs: 5             // the next episode card comes this long after the outro starts (< 0: before)
    property int nextEndSecs: 50         // without a marked outro: this long before the end
    property bool matchTipShown: false   // ok: once per launch
    property bool tipPaused: false
    property bool switchingSource: false // "picture or sound problem": until the next source plays
    property string sourceAddon: ""      // the addon filter on the sources list when one was picked

    function loadProfiles() {
        Api.call("profiles.list", {}, function (ok, d) {
            if (!ok) return
            win.profiles = d.profiles
            for (var i = 0; i < d.profiles.length; ++i) if (d.profiles[i].id === d.current) win.profile = d.profiles[i]
            win.prepareLaunch()
        })
    }
    // the profiles' names and logins changed (settings), nothing else
    function refreshProfiles() {
        Api.call("profiles.list", {}, function (ok, d) {
            if (!ok) return
            win.profiles = d.profiles
            for (var i = 0; i < d.profiles.length; ++i) if (d.profiles[i].id === d.current) win.profile = d.profiles[i]
        })
    }
    Timer { id: openedCheck; interval: 15000; onTriggered: if (!win.playing) Api.call("quality.opened", {}) }
    Component.onCompleted: {
        railCheck()
        relayout()
        Theme.u = u
        Theme.gw = width / u
        Theme.gh = height / u
        loadProfiles()
        Api.call("setup.state", {}, function (ok, d) {
            if (!ok) return
            // nothing else starts: setup on an empty db would only be lost again
            if (d.dataError) { dataError.error = d.dataError; return }
            // set up before but the terms are new: those first, then on as usual
            win.setupDone = d.done && d.termsAgreed
            win.setupKnown = true
            // automatic quality with check-on-open: the internet measured again once the start has settled
            if (d.done && !Desktop.tv) openedCheck.start()
            if (!d.done) win.openSetup()
            else if (!d.termsAgreed) setupView.open(true)
            // trakt used to come from a file on the pc: one sign-in inside noonix tv
            win.prepareLaunch()
        })
        Api.call("settings.app", {}, function (ok, d) {
            if (ok) win.autoLogin = !!d.auto_login
            if (ok) win.matchTipOff = !!d.match_tip_off
            if (ok) win.takeSettings(d)
            if (ok) Theme.lowMode = d.low_memory || "auto"
            // the core keeps playback to 1080p in low memory mode: it needs to know what automatic found
            if (ok && (d.low_ram === true) !== Desktop.lowRam) Api.call("settings.setApp", { key: "low_ram", value: Desktop.lowRam })
            // the language picked in setup, else what the pc's locale says
            Desktop.setLanguage(ok && d.ui_lang ? d.ui_lang : Desktop.systemLanguage)
            win.settingsKnown = true
            win.prepareLaunch()
        })
        if (splash.visible) splash.forceActiveFocus()
        Api.call("local.start", {})      // whatever this build brings along, in the background
        Api.call("library.scan", {})     // new files in the library folders
        updateCheck.start()
        notesCheck.start()
        // a turn later: the player is wired to the core only after the qml has loaded
        if (Desktop.devPlay) Qt.callLater(function () { var dp = JSON.parse(Desktop.devPlay); win.startPlay(dp, dp.stream || null, null) })
    }

    function takeSettings(d) {
        if (typeof d.skip_secs === "number") skipSecs = d.skip_secs
        if (typeof d.next_secs === "number") nextSecs = d.next_secs
        if (typeof d.next_end_secs === "number") nextEndSecs = d.next_end_secs
        if (d.controls) Input.setBindings(d.controls)
    }
    // a profile's file brought the settings of the app it comes from
    function settingsCame() {
        Api.call("settings.app", {}, function (ok, d) {
            if (!ok) return
            takeSettings(d)
            Desktop.setHaptics(d.haptics_off !== true)
            Theme.turns = d.turns_off !== true
            Theme.pickTheme(d.theme || "", d.app_icon)
            if (d.ui_lang) Desktop.setLanguage(d.ui_lang)
        })
    }

    // ---- tv wallpaper: animate it only while our glass shows it, pause it behind opaque pages / video
    readonly property bool wallShown: (page === "search" || page === "settings" || page === "library") && !detailStack.length && !videoUp
    readonly property bool coversWall: visible && visibility !== Window.Minimized && !wallShown
    // only that screen's wallpaper: noonix tv on another monitor leaves it alone
    readonly property bool onTv: !!screen && Desktop.wallpaperOutput !== "" && screen.name === Desktop.wallpaperOutput
    readonly property bool coversTv: coversWall && onTv
    onCoversTvChanged: Remote.setCovered(coversTv)
    // our glass shows the wallpaper: the screensaver's clock steps aside
    readonly property bool glassOnTv: wallShown && onTv && visible && visibility !== Window.Minimized
    onGlassOnTvChanged: Remote.setGlass(glassOnTv)
    onActiveChanged: {
        if (Desktop.debug) console.log("window active:", active)
        if (active && onTv) { Remote.setCovered(coversTv); Remote.setGlass(glassOnTv) }   // someone else may have said otherwise meanwhile
    }

    // ---- glass backdrop: the browse scene at quarter size + a tiny blurred copy (the overlay's pipeline).
    // over video it's the video surface's own quarter-size copy, at most 30 updates a second
    property alias backdropTex: bdTex
    property alias sheetLayer: sheetLayer
    property alias frostTex: frostV
    readonly property bool videoGlass: videoUp && (osd.glassUp || tracks.visible || subPick.visible || sources.visible || matchSheet.visible || timing.visible || matchTip.visible
                                                || toast.visible || switching.visible)
    // android hdr from the decoder has no frames for the glass (it'd keep a stale one)
    readonly property bool backdropOn: !videoUp || (vglass.ready && Video.colour.decoder !== true)
    // the decoder draws under a see-through window: no frames to frost, the video shows through
    readonly property bool videoThrough: videoUp && Video.colour.decoder === true
    readonly property bool resting: [homeL, moviesL, showsL].some(function (l) { return l.item !== null && l.item.resting })
    readonly property bool backdropLive: videoUp ? videoGlass : !resting
    // over video the glass waits for the copy that starts with it (a frame or two): the plain dark stand-in
    // flashed in each time the controls came up. 0.3 s at most, then the stand-in after all
    readonly property bool glassHold: videoUp && !videoThrough && videoGlass && !vglass.ready && !glassWaited
    property bool glassWaited: false
    onVideoGlassChanged: { glassWaited = false; if (videoGlass) glassWait.restart(); else glassWait.stop() }
    Timer { id: glassWait; interval: 300; onTriggered: win.glassWaited = true }
    VideoLayer { anchors.fill: parent }
    VideoGlass {
        id: vglass
        surface: Video
        running: win.videoGlass
        onReadyChanged: if (Desktop.debug) console.log("video glass ready:", ready)
        onRunningChanged: if (Desktop.debug) console.log("video glass running:", running)
        width: Math.max(1, Math.round(win.width / 4)); height: Math.max(1, Math.round(win.height / 4))
        visible: false
    }
    ShaderEffect {
        id: vtone
        width: vglass.width; height: vglass.height; visible: false
        property variant source: ShaderEffectSource { sourceItem: vglass; hideSource: true; live: win.videoGlass }
        property real mode: Video.colour.transfer === "pq" ? 1 : Video.colour.transfer === "hlg" ? 2 : 0
        fragmentShader: "qrc:/shaders/vidtone.frag.qsb"
    }
    ShaderEffectSource {
        id: bdTex
        sourceItem: win.videoUp ? vtone : scene
        hideSource: false
        live: win.backdropLive
        mipmap: true
        smooth: true
        // the frost blurs it anyway: a ~1000 px copy keeps animations cheap at 4k
        textureSize: Theme.copySize(win.width, win.height)
        visible: false
    }
    ShaderEffect {
        id: blurH
        width: Theme.frostSize.width; height: Theme.frostSize.height; visible: false
        property variant source: bdTex
        property vector2d dir: Qt.vector2d(1 / Theme.frostSize.width, 0)
        property real sigma: 2.8
        fragmentShader: "qrc:/shaders/blur.frag.qsb"
    }
    ShaderEffectSource { id: blurHTex; sourceItem: blurH; hideSource: true; live: win.backdropLive; smooth: true; textureSize: Theme.frostSize; visible: false }
    ShaderEffect {
        id: blurV
        width: Theme.frostSize.width; height: Theme.frostSize.height; visible: false
        property variant source: blurHTex
        property vector2d dir: Qt.vector2d(0, 1 / Theme.frostSize.height)
        property real sigma: 2.8
        fragmentShader: "qrc:/shaders/blur.frag.qsb"
    }
    ShaderEffectSource { id: frostV; sourceItem: blurV; hideSource: true; live: win.backdropLive; smooth: true; textureSize: Theme.frostSize; visible: false }
    // while setup is up, the glass over it refracts its zoomed copy of the app; the app's own glass
    // (the bar) still refracts the app, or it would show a piece of the zoomed copy
    GlassSource { id: setupGlass; sourceItem: setupView.backdropItem; live: setupView.visible }
    // the settings rows' lit glass frosts the wallpaper under them, not the rows (low memory: no glass, no copy)
    property alias wallSource: wallSrc
    GlassSource { id: wallSrc; sourceItem: wallItem; live: win.page === "settings" && win.wallShown && !Theme.lowMemory }
    function inBrowse(it) {
        for (var p = it; p; p = p.parent) if (p === browse) return true
        return false
    }
    function glassTex(it) { return setupView.visible && !inBrowse(it) ? setupGlass.tex : bdTex }
    function glassFrost(it) { return setupView.visible && !inBrowse(it) ? setupGlass.frost : frostV }

    // ---- browse
    FocusScope {
        id: browse
        width: Desktop.upright ? win.pageW : win.width
        height: Desktop.upright ? win.pageH : win.height
        visible: !win.videoUp
        focus: !win.playing
        Keys.onMenuPressed: function (event) { event.accepted = toast.trigger() }

        Item {
            id: scene
            anchors.fill: parent
            Keys.onPressed: function (e) { win.padKey(e) }
            Rectangle { anchors.fill: parent; color: Theme.bg }
            // search and settings sit on the frosted tv wallpaper, like the terminal
            WallGlass {
                id: wallItem
                anchors.fill: parent
                readonly property bool wanted: win.wallShown
                running: wanted
                hold: !win.playing && win.visible
            }

            // pages take the focus only when it goes down into them (focusPage): a page picked in
            // the bar would pull the focus through all its rows and back, starting every focus
            // animation on the way
            Loader {
                id: homeL
                width: Desktop.upright ? Theme.landW : parent.width; height: Desktop.upright ? Theme.landH : parent.height
                active: true
                visible: win.page === "home" && !win.pageCovered
                focus: win.page === "home" && !win.detailStack.length && !nav.activeFocus
                sourceComponent: Home {
                    focus: true
                    page: "home"
                    profileId: win.profile ? win.profile.id : 0
                    onOpen: function (it) { win.openItem(it) }
                    onPlay: function (it) { win.playNext(it) }
                    onMenu: function (it, rowId, at) { win.rowMenu(it, rowId, homeL.item, at) }
                    onUpFromTop: win.focusBar()
                }
            }
            Loader {
                id: moviesL
                width: Desktop.upright ? Theme.landW : parent.width; height: Desktop.upright ? Theme.landH : parent.height
                active: win.page === "movies" || (!Theme.lowMemory && (item !== null || win.warmed >= 1))
                asynchronous: win.page !== "movies"
                visible: win.page === "movies" && !win.pageCovered
                focus: win.page === "movies" && !win.detailStack.length && !nav.activeFocus
                sourceComponent: Home {
                    focus: true
                    page: "movies"
                    profileId: win.profile ? win.profile.id : 0
                    onOpen: function (it) { win.openItem(it) }
                    onPlay: function (it) { win.playNext(it) }
                    onMenu: function (it, rowId, at) { win.rowMenu(it, rowId, moviesL.item, at) }
                    onUpFromTop: win.focusBar()
                }
            }
            Loader {
                id: showsL
                width: Desktop.upright ? Theme.landW : parent.width; height: Desktop.upright ? Theme.landH : parent.height
                active: win.page === "shows" || (!Theme.lowMemory && (item !== null || win.warmed >= 2))
                asynchronous: win.page !== "shows"
                visible: win.page === "shows" && !win.pageCovered
                focus: win.page === "shows" && !win.detailStack.length && !nav.activeFocus
                sourceComponent: Home {
                    focus: true
                    page: "shows"
                    profileId: win.profile ? win.profile.id : 0
                    onOpen: function (it) { win.openItem(it) }
                    onPlay: function (it) { win.playNext(it) }
                    onMenu: function (it, rowId, at) { win.rowMenu(it, rowId, showsL.item, at) }
                    onUpFromTop: win.focusBar()
                }
            }
            Loader {
                id: searchL
                anchors.fill: parent
                active: win.page === "search" || (!Theme.lowMemory && (item !== null || win.warmed >= 4))
                asynchronous: win.page !== "search"
                visible: win.page === "search" && !win.pageCovered
                focus: win.page === "search" && !win.detailStack.length && !nav.activeFocus
                sourceComponent: Search {
                    focus: true
                    onOpen: function (it) { win.openItem(it) }
                    onMenu: function (it, rowId, at) { win.rowMenu(it, rowId, searchL.item, at) }
                    onUpFromTop: win.focusBar()
                }
            }
            Loader {
                id: settingsL
                anchors.fill: parent
                active: win.page === "settings" || (!Theme.lowMemory && (item !== null || win.warmed >= 5))
                asynchronous: win.page !== "settings"
                visible: win.page === "settings" && !win.detailStack.length
                focus: visible && !nav.activeFocus
                sourceComponent: Settings { focus: true; onUpFromTop: win.focusBar() }
            }
            Loader {
                id: libraryL
                anchors.fill: parent
                active: win.page === "library" || (!Theme.lowMemory && (item !== null || win.warmed >= 3))
                asynchronous: win.page !== "library"
                visible: win.page === "library" && !win.pageCovered
                focus: win.page === "library" && !win.detailStack.length && !nav.activeFocus
                sourceComponent: Library {
                    focus: true
                    profileId: win.profile ? win.profile.id : 0
                    onOpen: function (it) { win.openItem(it) }
                    onMenu: function (it, rowId, at) { win.rowMenu(it, rowId, libraryL.item, at) }
                    onUpFromTop: win.focusBar()
                }
            }
            // built once (warmed with the pages) and kept: opening a title swaps its item, closing
            // fades it out over the page with its content still there
            Loader {
                id: detailsL
                width: Desktop.upright ? Theme.landW : parent.width; height: Desktop.upright ? Theme.landH : parent.height
                readonly property bool shown: win.detailStack.length > 0
                property var shownItem: null
                active: shown || item !== null || win.warmed >= 6
                asynchronous: !shown
                focus: shown
                visible: opacity > 0
                opacity: shown ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 220 } }
                sourceComponent: Details {
                    focus: true
                    item: detailsL.shownItem
                    onPlay: function (t, s) { win.startPlay(t, s) }
                    onSources: function (t) { win.openSources(t) }
                    onOpen: function (it) { win.openItem(it) }
                    onMenu: function (it, at) { win.rowMenu(it, "", detailsL.item, at) }
                    onNotice: function (message) { toast.show(message) }
                    onBack: win.back()
                }
            }
        }

        // the rail's words out: a finger anywhere on the page folds them (and still does what it does)
        MouseArea {
            anchors.fill: parent
            enabled: Theme.rail && nav.railOpen && nav.railLens < 0
            onPressed: function (m) { nav.railClose(); m.accepted = false }
        }

        TopNav {
            id: nav
            width: parent.width
            page: win.page
            profile: win.profile
            // a title opening: the bar fades with the page going, not gone in one frame
            opacity: win.detailStack.length ? 0 : 1
            visible: opacity > 0 && !Theme.pagesUp
            enabled: !win.detailStack.length && !Theme.pagesUp
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            // the page behind changes, focus stays in the bar until down
            onChosen: function (p) { Desktop.mark("page " + p); win.page = p; nav.forceActiveFocus() }
            onAgain: function (p) { if (p === "search" && searchL.item) searchL.item.typeAgain() }
            onProfileRequested: profilePicker.open()
            onEntered: win.focusPage()
            Keys.onDownPressed: if (Theme.rail) nav.step(1); else win.focusPage()
            // on search the keyboard types: letters go in, backspace is still back
            readonly property bool typing: activeFocus && win.page === "search"
            Keys.onPressed: function (e) {
                if (win.padKey(e) || !typing) return
                if (e.key === Qt.Key_Backspace) {
                    if (searchL.item && searchL.item.query) searchL.item.query = searchL.item.query.slice(0, -1)
                    else win.back()
                    e.accepted = true
                    return
                }
                if (e.text.length === 1 && e.text > " " && !(e.modifiers & Qt.ControlModifier) && searchL.item) {
                    searchL.item.typeFromBar(e.text)
                    e.accepted = true
                }
            }
        }
        Loader {
            id: uprightBar
            anchors.fill: parent
            active: Theme.pagesUp || item !== null
            visible: opacity > 0 && Theme.pagesUp
            opacity: win.detailStack.length ? 0 : 1
            enabled: !win.detailStack.length
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            sourceComponent: UprightBar {
                page: win.page
                profile: win.profile
                readonly property var open: { var o = win.currentPage(); return o && o.item && (win.page === "settings" ? o.item.openTitle : o.item.listTitle) || "" }
                canBack: open !== ""
                title: open || ({ home: qsTr("Home"), movies: qsTr("Movies"), shows: qsTr("Shows"), library: qsTr("Library"), search: qsTr("Search"), settings: qsTr("Settings") })[win.page] || ""
                scrolled: { var l = win.currentPage(); return l && l.item && l.item.upScroll || 0 }
                nameK: { var o = win.currentPage(); return win.page !== "settings" ? 1 : o && o.item ? o.item.nameK : 0 }
                onBack: win.back()
                onFace: profilePicker.open()
                onSettings: win.page = "settings"
                onChosen: function (p) {
                    if (win.page !== p) { Desktop.mark("page " + p); win.page = p; return }
                    if (p === "search") { if (searchL.item) searchL.item.typeAgain(); return }
                    // the tab that's on: back to its top
                    var l = win.currentPage()
                    if (l && l.item && l.item.toTop) l.item.toTop()
                }
            }
        }
        // sheets a page opens (qr card, key entry): over the scene, never in it, or their
        // glass would blur their own white parts back in as a glow
        Item { id: sheetLayer; anchors.fill: parent; z: 50 }
        WhatsNew {
            id: whatsNew
            parent: sheetLayer
            anchors.fill: parent
            onAutoSet: if (settingsL.item) settingsL.item.load()
            onClosed: win.focusPage()
        }
        SiteCard {
            id: trailerQr
            parent: sheetLayer
            anchors.fill: parent
            // nothing followed it here: the first episode doesn't go on by itself
            onClosed: { win.trailerEnded(false); win.focusPage() }
        }
        Confirm {
            id: confirmClear
            parent: sheetLayer
            anchors.fill: parent
            onClosed: win.focusPage()
        }

        Keys.onEscapePressed: win.back()
        Keys.onBackPressed: win.back()
    }

    function currentPage() {
        if (detailStack.length) return detailsL
        return { home: homeL, movies: moviesL, shows: showsL, search: searchL, library: libraryL, settings: settingsL }[page] || homeL
    }
    // the bar takes no focus upright: the page keeps it
    function focusBar() { if (Theme.pagesUp) focusPage(); else nav.forceActiveFocus() }
    // settings, open at one of its sections
    function openSettings(id) {
        Desktop.mark("page settings"); win.page = "settings"
        Qt.callLater(function () {
            var s = settingsL.item
            if (!s) return
            s.showSection(Math.max(1, s.sectionIds.indexOf(id)))
            if (s.up) s.opened = true
            win.focusPage()
        })
    }
    function focusPage() { var l = currentPage(); if (l) l.forceActiveFocus() }
    onPageChanged: {
        if (!nav.activeFocus) focusPage()
        if (Theme.lowMemory) trimLater.restart()
    }
    // low memory: the page just left is gone, its memory back to the system once it's torn down
    Timer { id: trimLater; interval: 2500; onTriggered: Player.trimMemory() }
    Binding { target: Player; property: "lowMemory"; value: Theme.lowMemory }

    function back() {
        if (sources.up) { sources.close(); return }
        if (menuPopup.visible) { menuPopup.visible = false; focusPage(); return }
        if (profileAdd.visible) { profileAdd.visible = false; profileReturn.forceActiveFocus(); return }
        if (profilePicker.visible) { profilePicker.close(); win.focusBar(); return }
        if (detailStack.length && detailsL.item && detailsL.item.infoOpen) { detailsL.item.closeInfo(); return }
        if (detailStack.length) {
            var s = detailStack.slice(); s.pop(); detailStack = s
            focusPage()
            return
        }
        if (page === "search" && !nav.activeFocus && searchL.item && searchL.item.backToTyping()) return
        if (Theme.pagesUp && ["home", "movies", "shows"].indexOf(page) >= 0) { var ho = currentPage().item; if (ho && ho.closeList()) return }
        // a finger never sees the focus: back goes straight on
        if (page === "settings" && Theme.pagesUp && settingsL.item && settingsL.item.opened) { settingsL.item.leaveSection(); return }
        if (page === "settings" && !nav.activeFocus && settingsL.item && settingsL.item.leaveSearch()) return
        if (!nav.activeFocus && !Theme.touch && !Theme.pagesUp) { win.focusBar(); return }
        if (page !== "home") { page = "home"; win.focusBar(); return }
        // a phone or tablet leaves like any app (no asking); a tv or a computer asks first
        if (Theme.touch || (Theme.android && !Desktop.tv)) { Input.toBackground(); return }
        exitPrompt.open()
    }

    property int detailDepth: 0
    // where each title below the shown one had the focus (the page is one, reused)
    property var detailMarks: []
    onDetailStackChanged: {
        var n = detailStack.length, d = detailsL.item
        if (n) {
            if (detailDepth === 0) {
                // the same title again still loads afresh
                detailsL.shownItem = null
                detailMarks = []
                if (d) d.opened()
            } else if (n > detailDepth) {
                // a title from this one (more like this): it starts at the top, on play
                if (d) { detailMarks = detailMarks.concat([d.mark()]); d.opened() }
            } else if (d) {
                var m = detailMarks.slice()
                d.comeBack = m.pop() || null
                detailMarks = m
            }
            detailsL.shownItem = detailStack[n - 1]
        }
        detailDepth = n
    }

    // a pad's shoulder buttons: the tab beside, on a title page the season beside
    function padKey(e) {
        var d = e.key === Qt.Key_AudioForward ? 1 : e.key === Qt.Key_AudioRewind ? -1 : 0
        if (!d || Remote.inputKind !== "pad") return false
        e.accepted = true
        if (detailStack.length) { if (detailsL.item && !detailsL.item.infoOpen) detailsL.item.stepSeason(d, "first"); return true }
        var ids = Theme.pagesUp ? ["home", "movies", "shows", "library", "search"] : nav.tabs.map(function (t) { return t.id })
        var to = ids[ids.indexOf(page) + d]
        if (to && ids.indexOf(page) >= 0) { Desktop.mark("page " + to); page = to }
        return true
    }
    // play pressed on a card: a show's page opens and plays its next episode once it knows it
    function playItem(it) {
        if (!it) return
        if (it.kind !== "show") { playNext(it); return }
        openItem(it)
        if (detailsL.item) detailsL.item.press("play")
    }
    function openItem(it) {
        // an episode card opens its show on that episode (info, the ones around it, more like
        // this); continue is the first button there
        detailStack = detailStack.concat([it])
    }

    // ---- card options (menu / the pad's create): go to the show, library, remove from a row
    property var menuItem: null
    property string menuRow: ""
    property var menuHome: null
    property rect menuAt: Qt.rect(0, 0, 0, 0)
    property int libraryState: -1          // -1 asking, 0 no, 1 in the library
    property int menuRequest: 0
    readonly property bool menuEpisode: !!menuItem && menuItem.kind === "episode"
    readonly property string menuTitle: !menuItem ? "" : menuEpisode
        ? (menuItem.showTitle || "") + "  ·  S" + menuItem.season + " · E" + menuItem.episode
        : menuItem.title || menuItem.name || ""
    readonly property var menuOptions: {
        var it = menuItem, o = []
        if (!it) return o
        if (menuEpisode || it.kind === "show") o.push({ label: qsTr("Go to Show"), act: "open" })
        else if (it.kind === "movie") o.push({ label: qsTr("Play"), act: "play" })
        // resume is the default everywhere (apple tv); starting over is one menu away
        if ((it.kind === "episode" || it.kind === "movie") && (it.progress || 0) > 0.01)
            o.push({ label: qsTr("Play from Beginning"), act: "restart" })
        // a movie card plays on a press: its page is one menu away
        if (it.kind === "movie") o.push({ label: qsTr("Go to Movie"), act: "open" })
        o.push({ label: libraryState === -1 ? qsTr("Checking Library…") : libraryState === -2 ? qsTr("Retry Library") : libraryState === 1 ? qsTr("Remove from Library") : qsTr("Add to Library"), act: "library" })
        var rm = { upnext: qsTr("Remove from Up Next"), "continue": qsTr("Remove from Continue Watching"), "continue-movie": qsTr("Remove from Continue Watching"), recent: qsTr("Remove from Recently Played") }[menuRow]
        if (rm) o.push({ label: rm, act: "dismiss" })
        // watching it starts over: the progress and the plays go (here and on trakt)
        if (it.kind === "movie" || it.kind === "episode" || it.kind === "show") o.push({ label: qsTr("Clear Watch Progress"), act: "clear" })
        return o
    }
    function libraryTarget(it) {
        return { profile: profile ? profile.id : 0, kind: it.kind === "movie" ? "movie" : "show", tmdb: it.kind === "episode" ? it.show : it.id }
    }
    function rowMenu(it, rowId, home, at) {
        if (toast.trigger()) return
        if (!it) return
        menuItem = it; menuRow = rowId; menuHome = home; menuAt = at || Qt.rect(Theme.margin, height / 2, 440 * u, 0)
        if (menuHome) menuHome.menuItem = it
        loadMenuLibrary()
        menuList.currentIndex = 0
        menuPopup.visible = true
        menuList.forceActiveFocus()
    }
    function loadMenuLibrary() {
        libraryState = -1
        var request = ++menuRequest, t = libraryTarget(menuItem)
        Api.call("library.state", t, function (ok, d) {
            if (request === win.menuRequest) win.libraryState = ok ? (d.inLibrary ? 1 : 0) : -2
        })
    }
    function menuRun(o) {
        var it = menuItem
        if (!o || !it) return
        if (o.act === "library" && libraryState < 0) {
            if (libraryState === -2) loadMenuLibrary()
            return
        }
        if (o.act === "dismiss") { dismiss(); return }
        if (o.act === "clear") { clearProgress(); return }
        menuPopup.visible = false
        focusPage()
        if (o.act === "who") { profilePicker.open(); return }
        if (o.act === "settings") { page = "settings"; return }
        if (o.act === "open") {
            detailStack = detailStack.concat([it.kind !== "episode" ? it : { kind: "show", id: it.show, title: it.showTitle, backdrop: it.backdrop, poster: it.poster }])
        } else if (o.act === "play") {
            startPlay({ kind: "movie", tmdb: it.id }, null, it)
        } else if (o.act === "restart") {
            startPlay(it.kind === "movie" ? { kind: "movie", tmdb: it.id, start: 0 }
                                          : { kind: "show", tmdb: it.show, season: it.season, episode: it.episode, start: 0 }, null, it)
        } else if (o.act === "library") {
            var t = libraryTarget(it), on = libraryState !== 1
            if (!on && menuHome && menuHome.removeLocal && menuRow.indexOf("library") === 0) menuHome.removeLocal(menuRow, it)
            Api.call("library.set", Object.assign({ on: on }, t), function (ok) {
                refreshLists()
                if (!ok) { toast.show(on ? qsTr("Couldn't add it") : qsTr("Couldn't remove it")); return }
                if (on && Theme.touch) Desktop.haptic("done")
                toast.show(on ? qsTr("Added to Library") : qsTr("Removed from Library"), qsTr("Undo"), function () {
                    Api.call("library.set", Object.assign({ on: !on }, t), function (ok) {
                        if (ok) refreshLists()
                        else toast.show(qsTr("Couldn't undo that change"))
                    })
                })
            })
        }
    }
    // the same title can sit in rows on every page and in the library
    function refreshRows() {
        [homeL, moviesL, showsL].forEach(function (l) { if (l.item) l.item.refreshPersonal() })
    }
    function refreshLists() {
        refreshRows()
        if (libraryL.item) libraryL.item.load()
    }
    // menu > remove: the tile stays and waits out its undo time (cards draw it), then it goes
    property var removals: ({})
    property int removalsVersion: 0
    readonly property int removeMs: 6000
    // as the core hides it: an episode stands for its show, in every row at once
    function itemKey(it) { return !it ? "" : it.kind === "episode" ? "show:" + it.show : it.kind + ":" + it.id }
    function removalOf(it) { return it ? (removals[itemKey(it)] || null) : null }
    function setRemovals(r) { removals = r; removalsVersion++ }
    function dismiss() {
        var it = menuItem
        menuPopup.visible = false
        focusPage()
        var r = removals, k = itemKey(it)
        if (r[k]) return
        r[k] = { item: it, profile: profile.id, total: removeMs, until: Date.now() + removeMs, done: false }
        setRemovals(r)
        armRemovals()
    }
    // in a personal row or the library's history the tile counts down like a removal; anywhere else a
    // toast holds the undo
    function clearProgress() {
        var it = menuItem, t = libraryTarget(it)
        menuPopup.visible = false
        focusPage()
        // signed in to trakt: its plays go there too, so ask first (and no undo after)
        if (profile && profile.trakt && profile.trakt !== "none") {
            confirmClear.open({
                symbol: "trash",
                title: qsTr("Clear Watch Progress?"),
                detail: qsTr("%1 starts over here, and its plays and paused spot are removed from Trakt too.").arg(menuTitle),
                ok: qsTr("Clear"),
                yes: function () {
                    Api.call("progress.clear", t, function (ok) {
                        toast.show(ok ? qsTr("Watch progress cleared") : qsTr("Couldn't clear the progress"))
                        win.refreshLists()
                    })
                }
            })
            return
        }
        if (["upnext", "continue", "continue-movie", "recent"].indexOf(menuRow) >= 0 || (menuRow === "library" && libraryL.item && libraryL.item.history)) {
            var r = removals, k = itemKey(it)
            if (r[k]) return
            r[k] = { item: it, profile: profile.id, total: removeMs, until: Date.now() + removeMs, done: false, clear: t }
            setRemovals(r)
            armRemovals()
            return
        }
        toast.show(qsTr("Watch progress cleared"), qsTr("Undo"), function () {}, 6, function () {
            Api.call("progress.clear", t, function (ok) {
                if (!ok) toast.show(qsTr("Couldn't clear the progress"))
                win.refreshLists()
            })
        })
    }
    function undoRemoval(it) {
        var r = removals, k = itemKey(it)
        if (!r[k] || r[k].done) return
        delete r[k]
        setRemovals(r)
        armRemovals()
    }
    function armRemovals() {
        var next = -1
        for (var k in removals) if (!removals[k].done && (next < 0 || removals[k].until < next)) next = removals[k].until
        if (next < 0) { removalTimer.stop(); return }
        removalTimer.interval = Math.max(1, next - Date.now())
        removalTimer.restart()
    }
    Timer {
        id: removalTimer
        onTriggered: {
            var now = Date.now()
            for (var k in win.removals) if (!win.removals[k].done && win.removals[k].until <= now + 20) win.commitRemoval(k)
            win.armRemovals()
        }
    }
    // the line ran out: the title leaves its rows and is hidden here (trakt keeps it) until it's played
    function commitRemoval(k) {
        var rec = removals[k], it = rec.item
        rec.done = true
        ;[homeL, moviesL, showsL].forEach(function (l) { if (l.item) l.item.leave(it) })
        Api.call(rec.clear ? "progress.clear" : "home.dismiss", rec.clear || { item: it, profile: rec.profile }, function (ok) {
            if (ok) return
            toast.show(rec.clear ? qsTr("Couldn't clear the progress") : qsTr("Couldn't remove it"))
            var r = win.removals; delete r[k]; win.setRemovals(r)
            refreshRows()
        })
        forgetLater.start()
    }
    // every row has had time to animate it out
    Timer {
        id: forgetLater
        interval: 900
        onTriggered: {
            var r = win.removals, any = false
            for (var k in r) if (r[k].done) { delete r[k]; any = true }
            if (any) { win.setRemovals(r); win.refreshLists() }
        }
    }

    // ---- sources sheet
    function openSources(t, known) {
        playTarget = t
        var d = detailStack.length ? detailStack[detailStack.length - 1] : null
        var f = playFrom || {}
        var label = d ? (d.title || d.showTitle || "") : (f.showTitle || f.title || "")
        if (t.season) label += (label ? "  ·  " : "") + "S" + t.season + " · E" + t.episode
        sources.up = true
        sources.start(t, label, known)
    }

    // ---- the match sheet's answers: remember a good one, fix a bad one
    function openTiming() {
        osd.hide()
        timing.open()
    }
    function matchAction(what) {
        if (what === "sync") { openTiming(); return }
        if (what === "good") {
            Api.call("match.rate", { verdict: "good" }, function (ok) {
                toast.show(ok ? qsTr("Saved · Noonix TV picks these again") : qsTr("Couldn't save that"))
            })
            return
        }
        Api.call("match.rate", { verdict: "bad", reason: what }, function (ok) {
            if (!ok) { toast.show(qsTr("Couldn't save that")); return }
            if (what === "av") nextSource(); else nextSubs(what)
        })
    }
    function nextSubs(why) {
        switching.start(qsTr("Finding other subtitles…"))
        Api.call("match.nextSub", { tracks: Player.subtitleTracks }, function (ok, d) {
            switching.stop()
            var left = ok && d && d.left > 0 ? d.left : 0
            var switched = ok && !!d && (!!d.select || !!d.added)
            if (ok && d.select) Player.setSubtitleTrack(d.select)
            var more = left > 0 ? "  ·  " + qsTr("%n more to try", "", left) : ""
            if (!ok) toast.show(qsTr("Couldn't look for other subtitles"))
            else if (switched) toast.show(qsTr("Subtitles switched") + more)
            else toast.show(qsTr("No other subtitles in your languages"))
        })
    }
    // kind: offline | nosources | failed | noneleft. raw: the player's own words (failed), known: a sources
    // list that came back empty (nosources)
    function playProblem(kind, raw, known) {
        var t = playTarget
        if (kind !== "noneleft" && !Input.online) kind = "offline"
        var why = String(raw || "").toLowerCase()
        var o
        if (kind === "offline")
            o = { symbol: "wifioff", title: qsTr("You're offline"), detail: qsTr("Noonix TV can't reach the internet right now. Check the connection, then try again."),
                  ok: qsTr("Try again"), cancel: qsTr("Close"), yes: function () { if (t) win.startPlay(t, null, win.playFrom) } }
        else if (kind === "nosources")
            o = { symbol: "search", title: qsTr("No sources found"), detail: qsTr("None of your sources has this one right now. New releases often show up a little later."),
                  ok: qsTr("Show sources"), cancel: qsTr("Close"), yes: function () { if (t) win.openSources(t, known || null) } }
        else if (kind === "noneleft")
            o = { symbol: "list", title: qsTr("No other source left"), detail: qsTr("Every other source for this one was tried already. Pick one from the full list, or keep watching this one."),
                  ok: qsTr("Show sources"), cancel: qsTr("Keep watching"), yes: function () { if (t) win.openSources(t) } }
        else
            o = { symbol: "warning", title: qsTr("Couldn't play this"),
                  detail: /format|nothing to play|no audio or video/.test(why) ? qsTr("This file is in a format that can't be played here. Another source usually works.")
                        : /output|decod/.test(why) ? Theme.dev(qsTr("This device couldn't play the picture or sound of this file. Another source usually works."))
                        : /torrent|peer/.test(why) ? qsTr("Nobody is sharing this torrent right now. Another source usually works.")
                        : why === "no start" ? qsTr("Nothing started in time. Your connection might be the issue: try another network, or a lower quality in Settings › Quality.")
                        : qsTr("The source stopped answering or its link ran out. Another source usually works."),
                  ok: qsTr("Pick another source"), cancel: qsTr("Close"), yes: function () { if (t) win.openSources(t) } }
        o.suggestYes = true
        problem.back = win.activeFocusItem
        problem.open(o)
    }
    // it keeps stopping to load (or drops frames): one level lower until the app quits, on a source that fits it
    function suggestLower(d) {
        var name = Theme.qualityName(d.level)
        var why = d.why === "device" ? Theme.dev(qsTr("This device is struggling with this one")) : qsTr("Playback keeps stopping to load")
        toast.show(qsTr("%1 · try %2 for now?").arg(why).arg(name), qsTr("Switch"), function () {
            Api.call("quality.session", { id: d.level }, function (ok) {
                if (ok) win.nextSource(qsTr("%1 until you quit · Settings › Quality changes it for good").arg(name))
            })
        }, 12)
    }
    function nextSource(why, keepIfNone) {
        // why: the app's own reason (an error clip); a report needs none. keepIfNone: nothing else
        // left keeps this one playing (dolby vision 5 still plays, only the colours are off)
        if (why) toast.show(why)
        switching.start(qsTr("Switching source…"))
        Api.call("match.nextSource", { position: Player.position, addon: win.sourceAddon }, function (ok, d) {
            if (ok && d.stream) {
                win.playTarget = d.target
                win.retried = true
                // the core walks its own list from here
                win.fallbacks = []
                win.handPicked = false
                win.autoTries = 0
                win.switchingSource = true
                watchStart(d.stream)
                Player.play(Object.assign({}, d.target, { stream: d.stream, start: d.start }))
            } else {
                switching.stop()
                if (keepIfNone) { toast.show(qsTr("No other version left: the colours may look off")); return }
                if (d && d.target) win.playTarget = d.target
                win.playProblem("noneleft")
            }
        })
    }

    // ---- playback
    // a trailer in the app: android's web view, else this player when yt-dlp is installed (never
    // shipped with the app). false = the browser. d: the title's details
    // done: played to its end (else stopped, or it didn't play)
    signal trailerEnded(bool done)
    function playTrailer(d) {
        var url = d && d.trailer ? d.trailer.url : ""
        if (!url) return false
        // an earlier one left with back (android's web view doesn't say) goes on to nothing
        win.trailerEnded(false)
        if (Desktop.playTrailer(url)) return true
        if (Player.canTrailer()) {
            finder.trailer({ kind: d.kind === "movie" ? "movie" : "show", tmdb: d.id })
            Player.playTrailer(url, d.trailer.name || d.title || "", win.height * Screen.devicePixelRatio)
            return true
        }
        return win.embedTrailer(url) || win.trailerCard(d.title || d.trailer.name || "", url)
    }
    // a pc without yt-dlp: youtube's player in the app, with a mouse too
    function embedTrailer(url) {
        if (Theme.android || !WebTrailer.on) return false
        webTrailer.url = url
        webTrailer.active = true
        if (webTrailer.status === Loader.Ready) return true
        webTrailer.active = false
        return false
    }
    // a remote with no player for it here (windows, the appimage): the qr card, the phone plays it,
    // or the browser by choice. a mouse gets the browser right away (false)
    function trailerCard(title, url) {
        if (Theme.android || Input.mouseMode) return false
        trailerQr.open(url, title || qsTr("Trailer"))
        return true
    }
    // yt-dlp found nothing: the in-app player (the first episode still follows), else the browser
    function trailerProblem(url) {
        var title = Player.item ? Player.item.title || "" : ""
        win.stopPlayback()
        finder.close()
        if (win.embedTrailer(url)) return
        win.trailerEnded(false)
        if (win.trailerCard(title, url)) return
        toast.show(qsTr("The trailer didn't play here, opening it in the browser"))
        Qt.openUrlExternally(url)
    }
    Connections {
        target: Player
        // played to its end: back to the page (a show nobody started goes on to its first episode)
        function onEnded(completed) {
            // the in-app web player took over (trailerProblem): its own end counts
            if (!Player.item || !Player.item.trailer || webTrailer.active) return
            // stopped by hand: stopPlayback already ran
            if (completed) win.stopPlayback()
            win.trailerEnded(completed)
        }
        function onTrailerFailed(url) { win.trailerProblem(url) }
    }
    Connections {
        target: Input
        function onTrailerEnded() { win.trailerEnded(true) }
    }
    // up next: the next episode on the source that was playing, or the ranked best
    function playNext(it) {
        if (it.kind === "movie") startPlay({ kind: "movie", tmdb: it.id }, null, it)
        else startPlay({ kind: "show", tmdb: it.show, season: it.season, episode: it.episode }, null, it)
    }
    function startPlay(t, stream, from) {
        playTarget = t
        playFrom = from || null
        // played before its line ran out: it isn't going anywhere
        var pending = removals[(t.kind === "movie" ? "movie:" : "show:") + t.tmdb]
        if (pending) undoRemoval(pending.item)
        retried = false
        autoTries = 0
        sourceAddon = ""
        if (stream) { fallbacks = []; begin(stream, true); return }
        findBest(t, from)
    }
    function findBest(t, from) {
        finder.open(t, from, true)
        autoReq = "auto-" + Date.now()
        var req = autoReq
        Api.call("streams.list", Object.assign({ req: req }, t), function (ok, d) {
            if (req !== win.autoReq) return
            // another title's file, a reported one or one that just failed never plays by itself
            var list = (ok && d ? d.streams || [] : []).filter(function (s) { return !s.offTitle && !s.broken })
            if (!list.length) {
                finder.close()
                win.playProblem("nosources", "", ok && d && d.done ? d : null)
                return
            }
            win.fallbacks = list.slice(1, 6)
            win.begin(list[0])
        })
    }
    // picked: chosen by hand in the sources list (the core keeps it as the title's file right away)
    function begin(stream, picked) {
        if (!finder.active) finder.open(playTarget)
        handPicked = !!picked
        finder.starting(stream, retried && !picked)
        watchStart(stream)
        Player.play(Object.assign({}, playTarget, { stream: stream, picked: !!picked }))
    }
    // a source that never starts: on to the next (a torrent first finds people; a file here waits)
    function watchStart(stream) {
        startTimer.stop()
        waitTurn++
        torrentWait = null
        if (!stream || stream.local) return
        // a torrent says itself when it's no use waiting (waitPoll), this is only in case it can't. usenet: the nzb
        // and every volume's first part come before the video
        startTimer.interval = stream.infoHash && !stream.url ? 200000 : stream.packed && !stream.url ? 75000 : stream.cached === true ? 15000 : 25000
        startTimer.restart()
    }
    Timer {
        id: startTimer
        onTriggered: win.tooLong()
    }
    function tooLong() {
        if (Player.state !== "opening" && Player.state !== "loading") return
        finder.timedOut()
        win.sourceFailed("no start", qsTr("That source took too long, trying another"))
    }
    // a torrent that's awaited (starting, or the video ran dry): whether data comes, how fast, from how many
    property var torrentWait: null
    property int waitTurn: 0
    Timer {
        id: waitPoll
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: startTimer.running || (win.videoUp && Player.buffering)
        onRunningChanged: if (!running) { win.waitTurn++; win.torrentWait = null }
        onTriggered: {
            var turn = win.waitTurn
            Api.call("playback.waiting", {}, function (ok, d) {
                if (turn !== win.waitTurn) return
                win.torrentWait = ok ? d : null
                if (ok && d && d.giveUp && startTimer.running) win.tooLong()
            })
        }
    }
    // enough of waiting for this one: the next ranked one, or the list to pick from
    function skipSource() {
        var t = playTarget
        if (fallbacks.length) {
            retried = true
            begin(fallbacks.shift())
        } else {
            cancelFind()
            if (t) openSources(t)
        }
    }
    // the next ranked one, a fresh list when they ran out (what failed is marked by then), else the popup.
    // quiet while the finder is up: it says what it tries
    function sourceFailed(raw, say) {
        startTimer.stop()
        if (win.fallbacks.length) {
            win.retried = true
            if (win.videoUp) toast.show(say)
            win.begin(win.fallbacks.shift())
        } else if (!win.handPicked && Input.online && win.autoTries < 2 && win.playTarget) {
            win.autoTries++
            win.retried = true
            win.findBest(win.playTarget, win.playFrom)
        } else {
            finder.close()
            win.stopPlayback()
            win.playProblem("failed", raw)
        }
    }
    // the next episode on the source the core prepared (at the end, or asked for sooner)
    function nextEpisode() {
        var n = Player.next
        if (!n || !n.stream) return
        playTarget = { kind: "show", tmdb: n.tmdb, season: n.season, episode: n.episode }
        playFrom = { episodeTitle: n.title || "" }
        fallbacks = []
        retried = false
        handPicked = false
        autoTries = 0
        watchStart(n.stream)
        Player.playNext()
    }
    // it wasn't starting: the same title in a lower quality until the app quits
    function playLower(level) {
        autoReq = ""
        startTimer.stop()
        if (Player.state !== "idle") Player.stop()
        fallbacks = []
        autoTries = 0
        retried = false
        Api.call("quality.session", { id: level }, function (ok) {
            if (!finder.active || !win.playTarget) return
            if (ok) toast.show(qsTr("%1 until you quit · Settings › Quality changes it for good").arg(Theme.qualityName(level)))
            win.findBest(win.playTarget, win.playFrom)
        })
    }
    function cancelFind() {
        autoReq = ""
        if (Player.state !== "idle") Player.stop()
        finder.close()
        browse.forceActiveFocus()
        focusPage()
    }
    function closePickers() {
        if (tracks.visible) tracks.close()
        if (subPick.visible) subPick.close()
        if (matchSheet.visible) matchSheet.close()
    }
    function stopPlayback() {
        startTimer.stop()
        closePickers()
        // a timing changed by hand stays (playback.stop keeps it for this pair)
        if (timing.visible) timing.leave()
        switching.stop()
        switchingSource = false
        tipTimer.stop()
        matchTip.close()
        Player.stop()
        win.videoUp = false
        cover.opacity = 1
        coverOut.restart()
        browse.forceActiveFocus()
        focusPage()
        if (homeL.item) homeL.item.refreshPersonal()
        if (detailsL.item) detailsL.item.refresh()
    }
    Connections {
        target: Player
        // the small window (android picture in picture): the picture and its subtitles, nothing over them
        function onPipChanged() {
            if (!Player.pip) return
            win.closePickers()
            // a timing changed by hand stays (playback.stop keeps it for this pair)
        if (timing.visible) timing.leave()
            osd.hide()
        }
        function onStateChanged() {
            var s = Player.state
            if (win.switchingSource && (s === "playing" || s === "error")) {
                win.switchingSource = false
                switching.stop()
                // what it switched to, as the match sheet names it
                if (s === "playing") Api.call("match.state", {}, function (ok, d) {
                    var label = ok && d && d.release ? d.release.label : ""
                    toast.show(label ? qsTr("Switched to %1").arg(label) : qsTr("Source switched"))
                })
            }
            if (s === "playing" && win.videoUp) finder.close()
            if (s === "playing" && !win.videoUp) {
                // cut, never fade: hdr video under a fading window dips (kwin blends in linear light)
                win.videoUp = true
                if (!win.turning) cover.opacity = 0
                finder.close()
                osd.forceActiveFocus()
                if (!win.matchTipOff && !win.matchTipShown && !(Player.item && Player.item.trailer)) tipTimer.restart()
            } else if (s === "error") {
                if (Player.item && Player.item.trailer) win.trailerProblem(Player.item.url)
                else win.sourceFailed(Player.errorText, qsTr("That source didn't play, trying another"))
            }
            if (s !== "opening" && s !== "loading") startTimer.stop()
        }
    }

    // black between the ui and the video (both ways)
    Rectangle {
        id: cover
        anchors.fill: parent
        color: "black"
        opacity: 0
        visible: opacity > 0
        Behavior on opacity { enabled: !win.videoUp; NumberAnimation { duration: 240 } }
        Timer { id: coverOut; interval: 60; onTriggered: if (!win.turning) cover.opacity = 0 }
    }

    // the glass can't frost this picture: a sheet over it would show the line through it
    SubText {
        anchors.fill: parent
        covered: (timing.visible && timing.ear) || tracks.visible || subPick.visible || sources.up || matchSheet.visible || matchTip.visible || switching.visible || problem.visible
    }

    Osd {
        id: osd
        anchors.fill: parent
        // the tip pauses the video: no controls behind it
        visible: win.videoUp && !matchTip.visible && !Player.pip
        quiet: timing.visible
        // not while the loading card is up: its back and ok are the ones that count
        focus: win.playing && !finder.active
        onExit: win.stopPlayback()
        // one picker at a time, its own button closes it
        onPickTracks: function (kind, x, w) {
            var same = tracks.visible && tracks.kind === kind
            win.closePickers()
            if (!same) tracks.open(kind, x, w)
        }
        onRateMatch: function (x, w) {
            var same = matchSheet.visible
            win.closePickers()
            if (!same) matchSheet.open(x, w)
        }
        pickerOpen: tracks.visible || subPick.visible || matchSheet.visible
    }
    Finder {
        id: finder
        anchors.fill: parent
        onCancel: win.cancelFind()
        onPlayLower: function (level) { win.playLower(level) }
        waiting: win.torrentWait
        onSkip: win.skipSource()
    }
    // youtube's player in the app (embedTrailer): only while it's open, each one starts chromium
    Loader {
        id: webTrailer
        anchors.fill: parent
        active: false
        property string url: ""
        source: "TrailerWeb.qml"
        onLoaded: { item.url = url; item.forceActiveFocus() }
        Connections {
            target: webTrailer.item
            function onDone(ended) {
                webTrailer.active = false
                browse.forceActiveFocus()
                win.focusPage()
                win.trailerEnded(ended)
            }
        }
    }
    Tracks {
        id: tracks
        anchors.fill: parent
        onClosed: osd.forceActiveFocus()
        onAddFile: win.addSubFile()
        onTiming: win.openTiming()
    }
    FolderPicker {
        id: subPick
        anchors.fill: parent
        z: 5
        files: ["srt", "ass", "ssa", "vtt", "sub"]
        media: true
        caption: qsTr("Add a subtitle file")
        onClosed: {
            if (win.videoUp) osd.forceActiveFocus()
            win.releaseSubs()
        }
        onPicked: function (path) { win.importSub(path) }
    }
    Match {
        id: matchSheet
        anchors.fill: parent
        onClosed: if (!timing.visible) osd.forceActiveFocus()
        onChosen: function (what) { win.matchAction(what) }
    }
    Timing {
        id: timing
        anchors.fill: parent
        onClosed: function (saved) {
            osd.forceActiveFocus()
            // an episode: the same subtitles' timing carries on to the next ones (core set_offset)
            var episode = !!(Player.item && Player.item.subtitle)
            if (saved) Api.call("match.offset", { ms: Math.round(Player.subDelay * 1000) }, function (ok) {
                toast.show(!ok ? qsTr("Couldn't save the timing") : episode ? qsTr("Timing saved, for the next episodes too")
                                                                      : qsTr("Timing saved"))
            })
        }
    }
    // the first play: what the match button is for, once the picture has settled
    Timer {
        id: tipTimer
        interval: 2500
        onTriggered: {
            if (Player.state !== "playing" || matchSheet.visible || timing.visible || tracks.visible || sources.up) return
            win.matchTipShown = true
            win.tipPaused = !Player.paused
            if (win.tipPaused) Player.setPaused(true)
            osd.hide()
            matchTip.open()
        }
    }
    MatchTip {
        id: matchTip
        anchors.fill: parent
        onDone: function (forever) {
            if (forever) {
                win.matchTipOff = true
                Api.call("settings.setApp", { key: "match_tip_off", value: true })
            }
            if (win.tipPaused) Player.setPaused(false)
            win.tipPaused = false
            osd.forceActiveFocus()
        }
    }
    Connections {
        target: Player
        function onNotice(text) { toast.show(text) }
        // played on by hand meanwhile: not held any more
        function onPausedChanged() { if (!Player.paused) win.subHeld = false }
    }
    // a subtitle search or file pick holds the picture, and plays on after if it was playing
    property int subHolds: 0
    property bool subHeld: false
    function holdForSubs() {
        if (subHolds++ === 0 && !Player.paused) {
            Player.setPaused(true)
            subHeld = true
        }
    }
    function releaseSubs() {
        if (subHolds === 0 || --subHolds > 0) return
        if (subHeld && win.videoUp) Player.setPaused(false)
        subHeld = false
    }
    // android: the system's picker (the in-app browser can't see files outside media folders there)
    readonly property bool systemFiles: Theme.android && Input.canPickFile()
    function addSubFile() {
        holdForSubs()
        if (systemFiles) Input.pickFile("sub", 8 << 20)
        else subPick.open()
    }
    function importSub(path) {
        Api.call("playback.importSub", { path: path }, function (ok) {
            if (!ok) toast.show(qsTr("Couldn't read that file"))
        })
    }
    // android closes an app's sockets while it's away: torrents, shares and downloads start theirs again
    property bool wasAway: false
    Connections {
        target: Qt.application
        enabled: Theme.android
        function onStateChanged() {
            if (Qt.application.state === Qt.ApplicationSuspended || Qt.application.state === Qt.ApplicationHidden) win.wasAway = true
            else if (Qt.application.state === Qt.ApplicationActive && win.wasAway) { win.wasAway = false; Api.call("app.awake", {}, function () {}) }
        }
    }
    // the core saved where a video stopped (or trakt took it): the rows showing it load again
    Timer {
        id: progressRefresh
        interval: 250
        onTriggered: {
            [homeL, moviesL, showsL].forEach(function (l) { if (l.item) l.item.refreshPersonal() })
            if (detailsL.item) detailsL.item.refresh()
        }
    }
    Connections {
        target: Api
        function onPushed(name, d) { if (name === "progress") progressRefresh.restart() }
    }
    Connections {
        target: Api
        // the source sent an error clip instead of the title: the next one, like a report
        function onPushed(name, d) {
            if (!win.playing) return
            if (name === "playback.dud") {
                // still loading: on to the next without a word. a pick of the viewer's own is explained
                if (!win.videoUp && !win.handPicked) win.sourceFailed("clip", "")
                else win.nextSource(qsTr("That source sent an error clip · trying another"))
            }
            else if (name === "playback.dv") win.nextSource(qsTr("Dolby Vision without HDR10 · switching to another version"), true)
            // every source answered (or ran out of time) and none of the subtitle languages is there
            else if (name === "playback.nosubs") toast.show(qsTr("No subtitles found in your languages"))
            else if (name === "playback.slow") win.suggestLower(d)
        }
    }

    Sources {
        id: sources
        anchors.fill: parent
        function close() { up = false; win.focusPage() }
        onPick: function (s) {
            up = false
            win.sourceAddon = sources.only
            win.retried = true
            win.begin(s)
        }
        Keys.onEscapePressed: close()
        Keys.onBackPressed: close()
    }

    // options for a card (menu key / the pad's create button): a glass popover above the card
    Item {
        id: menuPopup
        anchors.fill: parent
        visible: false
        onVisibleChanged: {
            if (!visible && win.menuHome) win.menuHome.menuItem = null
            if (visible) popIn.restart()
        }
        readonly property real u: win.u
        // it grows out of the card it's for
        property real pop: 1
        NumberAnimation { id: popIn; target: menuPopup; property: "pop"; from: 0; to: 1; duration: 260; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
        opacity: Math.min(1, pop * 2)
        transform: Scale {
            // it grows out of the card's side it sits on
            origin.x: optPanel.side !== "beside" ? Math.max(optPanel.x, Math.min(optPanel.x + optPanel.width, win.menuAt.x + win.menuAt.width / 2))
                      : optPanel.rightOf ? optPanel.x : optPanel.x + optPanel.width
            origin.y: optPanel.side === "below" ? optPanel.y : optPanel.side === "above" ? optPanel.y + optPanel.height
                      : Math.max(optPanel.y, Math.min(optPanel.y + optPanel.height, win.menuAt.y + win.menuAt.height / 2))
            xScale: 0.88 + 0.12 * menuPopup.pop; yScale: xScale
        }
        // a click beside it only closes it
        Shield { onOutside: win.back() }
        Glass {
            id: optPanel
            width: Math.max(440 * win.u, win.menuAt.width)
            height: optHead.height + menuList.height + 2 * 16 * win.u
            // above the card, left edges aligned; below it when only that fits; neither (a tall menu, a short
            // window): beside the card, on the side with room. never over the card itself
            readonly property real edge: 24 * win.u
            readonly property real gap: 20 * win.u
            readonly property real aboveY: win.menuAt.y - height - gap
            readonly property real belowY: win.menuAt.y + win.menuAt.height + gap
            readonly property string side: aboveY >= edge ? "above" : belowY + height <= win.height - edge ? "below" : "beside"
            readonly property bool rightOf: win.menuAt.x + win.menuAt.width + gap + width <= win.width - edge
                                            || win.menuAt.x - gap - width < edge && win.width - win.menuAt.x - win.menuAt.width > win.menuAt.x
            x: side !== "beside" ? Math.max(edge, Math.min(win.menuAt.x, win.width - width - edge))
               : rightOf ? Math.min(win.width - width - edge, win.menuAt.x + win.menuAt.width + gap)
               : Math.max(edge, win.menuAt.x - gap - width)
            y: side === "above" ? aboveY : side === "below" ? belowY
               : Math.max(edge, Math.min(win.height - height - edge, win.menuAt.y + (win.menuAt.height - height) / 2))
            radius: 40 * win.u                 // rows 24 + inset 16
            kind: "panel"
        }
        MouseArea { anchors.fill: optPanel; hoverEnabled: true; acceptedButtons: Qt.AllButtons }
        Text {
            id: optHead
            x: optPanel.x + 16 * win.u + 30 * win.u
            y: optPanel.y + 16 * win.u
            width: optPanel.width - 2 * (16 + 30) * win.u
            height: 64 * win.u
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            text: win.menuTitle
            color: Theme.fg2
            font { family: Theme.display; pixelSize: Theme.fs(24 * win.u); weight: Font.DemiBold }
        }
        ListView {
            id: menuList
            x: optPanel.x + 16 * win.u
            y: optHead.y + optHead.height
            width: optPanel.width - 32 * win.u
            // a short screen (a phone on its side): the rows flick inside what fits
            readonly property real full: win.menuOptions.reduce(function (h, o) { return h + (o.act === "dismiss" ? 108 : 84) * win.u }, 0)
            height: Math.min(full, win.height - (120 + 40 + 64 + 32 + 40) * win.u - Theme.safeBottom)
            interactive: full > height + 1
            clip: interactive
            boundsBehavior: Flickable.StopAtBounds
            model: win.menuOptions
            keyNavigationEnabled: true
            delegate: Toggle {
                required property var modelData
                required property int index
                width: menuList.width
                height: (modelData.act === "dismiss" ? 108 : 84) * win.u
                label: modelData.label
                wrapLabel: true
                opacity: modelData.act === "library" && win.libraryState === -1 ? 0.5 : 1
                checkable: false
                grow: 1
                focused: ListView.isCurrentItem && menuList.activeFocus
                slides: menuSlide.enabled
                pressed: menuSlide.at === index
            }
            Keys.onReturnPressed: win.menuRun(win.menuOptions[currentIndex])
            Keys.onEnterPressed: win.menuRun(win.menuOptions[currentIndex])
            Keys.onEscapePressed: win.back()
            Keys.onMenuPressed: win.back()
        }
        Slide { id: menuSlide; view: menuList }
    }

    // profiles
    Item {
        id: profilePicker
        anchors.fill: parent
        visible: false
        function open(noFocus) {
            profList.chosen = -1
            for (var i = 0; i < win.profiles.length; ++i) if (win.profile && win.profiles[i].id === win.profile.id) profList.currentIndex = i
            pickerFade.stop()
            pickerFade.to = 1
            visible = true
            // under the splash it's just there: fading in, home showed through it as a fast intro lifted
            if (noFocus) opacity = 1; else pickerFade.start()
            if (!noFocus) profList.forceActiveFocus()
        }
        function arrive() { if (!visible || pickerFade.to === 0) return; close(); win.focusBar() }
        Timer {
            id: switched
            property double since: 0
            property double at: 0            // when the page was ready: its picture gets a moment more
            interval: 40; repeat: true
            onTriggered: {
                var o = win.currentPage(), now = Date.now()
                if (!at && (!o || !o.item || o.item.topReady)) at = now
                if (at && now - at > 200 || now - since > 1300) { stop(); profilePicker.arrive() }
            }
        }
        function close() {
            switched.stop()
            pickerFade.stop()
            pickerFade.to = 0
            pickerFade.start()
        }
        opacity: 0
        NumberAnimation {
            id: pickerFade
            target: profilePicker; property: "opacity"; duration: 240; easing.type: Easing.OutCubic
            onFinished: if (to === 0) profilePicker.visible = false
        }
        // the page behind, frosted
        Glass { anchors.fill: parent; kind: "panel"; radius: 0; refraction: 0; dim: Theme.veil }
        // a click in the empty space beside the profiles goes back
        Shield { onOutside: win.back() }
        Text {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: profList.top; bottomMargin: (Theme.short ? 72 : 96) * win.u }
            text: qsTr("Who's watching?")
            color: Theme.fg
            font { family: Theme.display; pixelSize: Theme.fs(56 * win.u); weight: Font.Bold }
        }
        ListWheel { view: profList; across: !Theme.upright }
        GridView {
            id: profList
            anchors.centerIn: parent
            // one row; upright two across, down the page
            flow: Theme.upright ? GridView.FlowLeftToRight : GridView.FlowTopToBottom
            cellWidth: 300 * win.u
            readonly property real rowH: (Theme.upright ? 340 : Theme.short ? 270 : 320) * win.u
            cellHeight: rowH
            width: Theme.upright ? 2 * cellWidth : Math.min(parent.width - Theme.margin - Theme.sideMargin + 60 * win.u, count * cellWidth)
            // short screens: no slack under the names, so the gaps above and below match
            height: Theme.upright ? Math.min(Math.ceil(count / 2) * rowH, parent.height - 640 * win.u) : rowH
            clip: Theme.upright && contentHeight > height + 1
            model: win.profiles.concat([{ id: -1 }])
            keyNavigationEnabled: true
            // the one just picked: it stays ringed (pressed in, for a finger) until the picker goes
            property int chosen: -1
            onActiveFocusChanged: if (activeFocus && !pickLater.running) chosen = -1
            Timer {
                id: pickLater
                interval: Theme.touch ? 130 : 60
                onTriggered: { profList.pick(); letGo.restart() }
            }
            // still up (a switch that failed): let it go
            Timer { id: letGo; interval: 1500; onTriggered: profList.chosen = -1 }
            // the profiles, then "add profile"
            delegate: Column {
                required property var modelData
                required property int index
                readonly property bool foc: profList.chosen === index || (profList.chosen < 0 && GridView.isCurrentItem && Theme.lit(profList.activeFocus, profPt))
                readonly property bool pressed: Theme.touch && (profList.chosen === index || profPt.down)
                readonly property bool adder: modelData.id === -1
                readonly property bool current: !!win.profile && win.profile.id === modelData.id
                width: profList.cellWidth
                // upright: one alone in the last row sits in the middle
                transform: Translate { x: Theme.upright && index % 2 === 0 && index === profList.count - 1 ? profList.cellWidth / 2 : 0 }
                spacing: 24 * win.u
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 200 * win.u; height: width
                    Pointer { id: profPt; sinks: false }
                    scale: parent.pressed ? 0.94 : parent.foc ? 1.12 : 1
                    Behavior on scale { SpringAnimation { spring: Theme.springK; damping: Theme.springDamp; epsilon: 0.0005 } }
                    Avatar {
                        visible: !parent.parent.adder
                        size: parent.width
                        colour: modelData.color || "green"
                        image: modelData.avatar || ""
                        letter: (modelData.name || "").charAt(0).toUpperCase()
                    }
                    Rectangle {
                        visible: parent.parent.adder
                        anchors.fill: parent
                        radius: width / 2
                        color: Qt.rgba(1, 1, 1, parent.parent.foc ? 0.22 : 0.1)
                        Symbol { anchors.centerIn: parent; width: parent.width * 0.36; height: width; name: "plus"; weight: 2.4; color: Theme.fg }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: "transparent"
                        border.width: 6 * win.u
                        border.color: "white"
                        opacity: parent.parent.foc ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 140 } }
                    }
                    // who is watching now
                    Rectangle {
                        visible: parent.parent.current
                        anchors { right: parent.right; bottom: parent.bottom; margins: 4 * win.u }
                        width: 52 * win.u; height: width; radius: width / 2
                        color: Theme.accent
                        Symbol { anchors.centerIn: parent; width: 30 * win.u; height: width; name: "check"; weight: 3; color: Theme.focusFg }
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: parent.adder ? qsTr("Add Profile") : modelData.name
                    color: parent.foc || Theme.touch ? Theme.fg : Theme.fg2
                    font { family: Theme.display; pixelSize: Theme.fs(32 * win.u); weight: Font.DemiBold }
                }
            }
            Keys.onReturnPressed: {
                if (chosen >= 0) return
                chosen = currentIndex
                if (Theme.touch) Desktop.haptic("soft")
                // the press shows before the picker moves on
                pickLater.restart()
            }
            function pick() {
                if (currentIndex === win.profiles.length) {
                    win.addProfile(profList)
                    return
                }
                var p = win.profiles[currentIndex]
                if (!p) return
                Api.call("profiles.select", { id: p.id }, function (ok) {
                    if (!ok) { toast.show(qsTr("Couldn't switch profile")); return }
                    toast.shown = false
                    win.profile = p
                    win.detailStack = []
                    // it stays over the new page until that has its first picture: seen, the old rows went,
                    // then blanks, then the new ones
                    var o = win.currentPage()
                    if (o && o.item && o.item.topReady !== undefined) { switched.since = Date.now(); switched.at = 0; switched.start() }
                    else profilePicker.arrive()
                })
            }
            Keys.onEscapePressed: win.back()
            Keys.onMenuPressed: {
                var p = win.profiles[currentIndex]
                if (p) win.editProfile(p, profList)
            }
            Keys.onDownPressed: autoLoginLine.forceActiveFocus()
        }
        // on: noonix tv opens straight on the last profile; off: it asks here every time
        Toggle {
            id: autoLoginLine
            anchors { horizontalCenter: parent.horizontalCenter; top: profList.bottom; topMargin: (Theme.short ? 24 : 64) * win.u }
            u: win.u * 1.15
            width: Math.min(parent.width - 2 * Theme.margin, hug)
            label: qsTr("Auto sign in")
            checked: win.autoLogin
            focused: activeFocus
            Keys.onUpPressed: profList.forceActiveFocus()
            Keys.onEscapePressed: win.back()
            Keys.onReturnPressed: win.setAutoLogin(!win.autoLogin)
            Keys.onEnterPressed: win.setAutoLogin(!win.autoLogin)
        }
    }

    function openSetup() { setupView.open() }
    Setup {
        id: setupView
        anchors.fill: parent
        onFinished: {
            // the terms only, at launch: who's watching comes after them
            if (!win.setupDone) {
                win.setupDone = true
                if (setupView.termsOnly && !win.autoLogin && win.profiles.length) { profilePicker.open(); return }
            }
            win.loadProfiles()
            if (homeL.item) homeL.item.refreshPersonal()
            browse.forceActiveFocus()
            win.focusPage()
        }
    }

    // profiles are edited from the picker (menu on one) and from settings > profiles
    property Item profileReturn: profList
    function editProfile(p, from) { if (!p) return; profileReturn = from; profileAdd.openEdit(p) }
    function addProfile(from) { profileReturn = from; profileAdd.open(profiles.map(function (p) { return p.color })) }
    function setAutoLogin(on) {
        autoLogin = on
        Api.call("settings.setApp", { key: "auto_login", value: on })
    }
    // the scene's backdrop doesn't have the picker: the card over it gets its own copy to refract
    readonly property bool pickerGlass: profileAdd.visible && profilePicker.visible
    ShaderEffectSource {
        id: pickerTex
        sourceItem: profilePicker
        live: win.pickerGlass
        mipmap: true
        smooth: true
        textureSize: Theme.copySize(win.width, win.height)
        visible: false
    }
    ShaderEffect {
        id: pickerBlurH
        width: Theme.frostSize.width; height: Theme.frostSize.height; visible: false
        property variant source: pickerTex
        property vector2d dir: Qt.vector2d(1 / Theme.frostSize.width, 0)
        property real sigma: 2.8
        fragmentShader: "qrc:/shaders/blur.frag.qsb"
    }
    ShaderEffectSource { id: pickerBlurHTex; sourceItem: pickerBlurH; hideSource: true; live: win.pickerGlass; smooth: true; textureSize: Theme.frostSize; visible: false }
    ShaderEffect {
        id: pickerBlurV
        width: Theme.frostSize.width; height: Theme.frostSize.height; visible: false
        property variant source: pickerBlurHTex
        property vector2d dir: Qt.vector2d(0, 1 / Theme.frostSize.height)
        property real sigma: 2.8
        fragmentShader: "qrc:/shaders/blur.frag.qsb"
    }
    ShaderEffectSource { id: pickerFrost; sourceItem: pickerBlurV; hideSource: true; live: win.pickerGlass; smooth: true; textureSize: Theme.frostSize; visible: false }
    ProfileAdd {
        id: profileAdd
        anchors.fill: parent
        backdrop: win.pickerGlass ? pickerTex : win.glassTex(profileAdd)
        frost: win.pickerGlass ? pickerFrost : win.glassFrost(profileAdd)
        onCancel: { visible = false; win.profileReturn.forceActiveFocus() }
        onDone: function (p) {
            visible = false
            var edited = !!editId
            win.loadProfiles()
            if (edited && win.profile && win.profile.id === p.id) win.profile = Object.assign({}, win.profile, p)
            win.profileReturn.forceActiveFocus()
            if (!edited) toast.show(qsTr("Added %1").arg(p.name))
        }
    }

    // the page the wheel scrolls in pixels: nothing over it, and it knows how
    readonly property bool pageClear: !(win.videoUp || win.playing || finder.visible || sources.up || profilePicker.visible || profileAdd.visible
                                        || setupView.visible || exitPrompt.visible || splash.visible || Theme.shields > 0)
    function wheelPage() {
        if (!pageClear) return null
        var l = currentPage()
        return l && l.item && l.item.wheelScroll ? l.item : null
    }
    // the card under the mouse (card options on right click); covered by a sheet there's none
    property var pointedCard: null
    // the mouse everywhere: right click (or the side back button) is back, or a card's options, the
    // wheel moves the list under the mouse or the page, never the focus (only over the video it's the arrows)
    Item {
        anchors.fill: parent
        z: 20
        TapHandler {
            // a mouse's right or back button; a touch has no buttons, every tap would count
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            acceptedButtons: Qt.RightButton | Qt.BackButton
            onTapped: function (point, button) {
                if (button === Qt.RightButton && win.pointedCard) {
                    win.pointedCard.go()
                    Remote.pointerKey("MENU")
                } else {
                    Remote.pointerKey("BACK")
                }
            }
        }
        // one handler sees one orientation only: a sideways swipe or tilt needs its own
        WheelHandler {
            id: wheelUpDown
            property real acc: 0
            property real accX: 0
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            function step(w) {
                // scrolling away from the options closes them
                if (menuPopup.visible) { win.back(); return }
                if (whatsNew.visible) { whatsNew.wheelScroll(w); return }
                var across = w.angleDelta.y === 0 || (w.modifiers & Qt.ShiftModifier) !== 0
                var list = across ? Theme.wheelRow : Theme.wheelList
                if (list && list.view.visible) { list.scroll(w); return }
                var page = across ? null : win.wheelPage()
                if (page) { page.wheelScroll(w); return }
                if (!win.videoUp && !win.playing) return
                // a touchpad coasting after the fingers lift would keep stepping on its own
                if (w.phase === Qt.ScrollMomentum) return
                var dx = w.angleDelta.x, dy = w.angleDelta.y
                if (w.modifiers & Qt.ShiftModifier) { dx = dy; dy = 0 }
                acc += dy; accX += dx
                // over the video the mouse stays the mouse: up and down turn the volume (like its slider),
                // sideways seeks 10 s
                var vol = Player.muted ? 0 : Player.volume
                while (acc >= 120) { acc -= 120; vol += 5 }
                while (acc <= -120) { acc += 120; vol -= 5 }
                if (vol !== (Player.muted ? 0 : Player.volume)) Player.setVolume(vol)
                while (accX >= 120) { accX -= 120; Player.seek(-10) }
                while (accX <= -120) { accX += 120; Player.seek(10) }
                osd.show()
            }
            onWheel: function (w) { step(w) }
        }
        WheelHandler {
            orientation: Qt.Horizontal
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: function (w) { if (w.angleDelta.y === 0) wheelUpDown.step(w) }
        }
    }

    // full screen on a desktop, nothing playing: the mouse pushed against the top edge pulls a wide
    // "exit full screen" bar down over the app (the only thing it does)
    Item {
        id: fullEdge
        z: 19
        anchors.fill: parent
        visible: !Theme.android && Remote.fullScreen && !win.playing && !win.videoUp
        property bool out: false
        onVisibleChanged: if (!visible) out = false
        Item {
            width: parent.width; height: Math.max(2, 3 / Theme.dpr)
            HoverHandler {
                id: edgeHover
                // wayland: qt can report the mouse as a touchpad
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                // a short dwell: aiming at the tabs and overshooting doesn't pull it. the bar sliding past a
                // real pointer flips hovered off and on with the mouse still at the top: that's no leaving
                function pull() {
                    if (!hovered) return
                    if (fullEdge.out) edgeAway.stop()
                    else if (Input.pointerLive() && !edgeDwell.running) edgeDwell.restart()
                }
                onHoveredChanged: {
                    if (hovered) { pull(); return }
                    edgeDwell.stop()
                    // pulled, then the mouse went elsewhere without the bar
                    if (fullEdge.out && !barHover.hovered) edgeAway.restart()
                }
                // already at the top (full screen asked from there): moving along it pulls too
                onPointChanged: pull()
            }
            Timer { id: edgeDwell; interval: 140; onTriggered: if (edgeHover.hovered) { fullEdge.out = true; edgeAway.stop() } }
        }
        Timer { id: edgeAway; interval: 450; onTriggered: if (!edgeHover.hovered && !barHover.hovered) fullEdge.out = false }
        Glass {
            id: fullBar
            kind: "panel"
            x: 24 * win.u
            width: parent.width - 48 * win.u
            height: 96 * win.u
            radius: height / 2
            y: fullEdge.out ? 20 * win.u : -height - 30 * win.u
            Behavior on y { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
            visible: y > -height - 29 * win.u
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: "white"
                opacity: barHover.hovered ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
            }
            Row {
                anchors.centerIn: parent
                spacing: 18 * win.u
                Symbol {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 38 * win.u; height: width
                    name: "unfullscreen"
                    weight: 2.4
                    color: barHover.hovered ? Theme.focusFg : Theme.fg
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Exit Full Screen")
                    color: barHover.hovered ? Theme.focusFg : Theme.fg
                    font { family: Theme.display; pixelSize: Theme.fs(32 * win.u); weight: Font.DemiBold }
                }
            }
            HoverHandler {
                id: barHover
                onHoveredChanged: if (hovered) edgeAway.stop(); else if (fullEdge.out) edgeAway.restart()
            }
            MouseArea {
                anchors.fill: parent
                enabled: fullEdge.out
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    fullEdge.out = false
                    Remote.exitFullScreen()
                    // the same as settings › system › open in a window
                    Api.call("settings.setApp", { key: "title_bar", value: true })
                }
            }
        }
    }

    ExitPrompt {
        id: exitPrompt
        anchors.fill: parent
        z: 9
        onStay: { close(); win.focusBar() }
        onLeave: Qt.quit()
    }
    // holding back (keyboard, pad) leaves from anywhere
    Connections {
        target: Input
        function onHoldBack() { Qt.quit() }
        function onFilePicked(tag, path) {
            if (tag !== "sub") return
            if (path === "!big") toast.show(qsTr("That file is too big"))
            else if (path === "!fail") toast.show(qsTr("Couldn't read that file"))
            else if (path && win.videoUp) win.importSub(path)
            win.releaseSubs()
            if (win.videoUp) osd.forceActiveFocus()
        }
    }
    // a word from the core (tmdb refused the key, ...)
    Connections {
        target: Api
        function onPushed(name, d) {
            if (name === "notice" && d && d.message) toast.notify(qsTranslate("core", d.message))
            // a library scan finished: its rows follow
            if (name === "library") refreshRows()
            // a tv wants this computer's torrents: allowed once, by address
            if (name === "tvServer.ask" && d && d.ip) {
                var who = d.device === "lg" ? qsTr("An LG TV") : d.device === "samsung" ? qsTr("A Samsung TV") : qsTr("A device")
                tvAsk.back = win.activeFocusItem
                tvAsk.open({ symbol: "tv", title: qsTr("Allow this TV?"), ok: qsTr("Allow"),
                    detail: qsTr("%1 at %2 wants to play torrents through this computer. Allow only TVs in your home: what they download is your responsibility, as if you watched it here.").arg(who).arg(d.ip),
                    yes: function () { Api.call("tvServer.allow", { ip: d.ip, allow: true }, function () {}) },
                    no: function () { Api.call("tvServer.allow", { ip: d.ip, allow: false }, function () {}) } })
            }
        }
    }

    // a tv asking for this computer's torrents: over everything, focus goes back where it was
    // a playback problem, said in a popup: what happened and the way on from it
    Choices {
        id: subSizes
        anchors.fill: parent
        z: 9
        onClosed: tracks.focusList()
    }
    Confirm {
        id: problem
        property Item back: null
        anchors.fill: parent
        z: 9
        onClosed: { if (back && back.visible) back.forceActiveFocus(); else win.focusPage(); back = null }
    }
    Confirm {
        id: tvAsk
        property Item back: null
        anchors.fill: parent
        z: 9
        onClosed: { if (back) back.forceActiveFocus(); else win.focusPage(); back = null }
    }

    TraktChoice {
        id: traktChoice
        anchors.fill: parent
        z: 9
        onChosen: win.refreshLists()
    }
    // the network's gone: a small capsule at the bottom of the browse pages (saved rows still show), gone
    // once it's back. playback and popups say it their own way
    Item {
        id: offlinePill
        z: 8
        readonly property bool on: !Input.online && !win.playing && !setupView.visible && !splash.visible
        opacity: on ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        width: offRow.width + 64 * Theme.u
        height: 64 * Theme.u
        x: (win.width - width) / 2
        y: win.height - height - Math.max(30 * Theme.u, Theme.safeBottom + 8 * Theme.u)
        Glass { anchors.fill: parent; kind: "panel"; radius: height / 2 }
        Row {
            id: offRow
            anchors.centerIn: parent
            spacing: 16 * Theme.u
            Symbol { anchors.verticalCenter: parent.verticalCenter; width: 30 * Theme.u; height: width; name: "wifioff"; weight: 2; color: Theme.fg }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("You're offline")
                color: Theme.fg
                font { family: Theme.display; pixelSize: Theme.fs(26 * Theme.u); weight: Font.DemiBold }
            }
        }
    }
    Toast {
        id: toast
        z: 10
        held: !win.watching
        // under the bar, or under the player's clock and end time
        atY: Theme.upright ? Theme.headH + 10 * Theme.pt : (win.videoUp ? 168 : 140) * u
    }
    // someone is watching: setup is done, the splash and "who's watching?" are gone. from then on
    // news can show; a profile chosen with a trakt login to redo hears about it (that one only)
    readonly property bool watchingNow: setupDone && !!profile && !splash.visible && !profilePicker.visible
    property bool watching: false
    onWatchingNowChanged: if (watchingNow) { watching = true; reloginCheck() }
    onProfileChanged: { removalTimer.stop(); setRemovals({}); if (watching) reloginCheck() }
    function reloginCheck() {
        reloginHint.stop()
        if (profile && profile.traktRelogin) reloginHint.start()
    }
    Switching {
        id: switching
        anchors.centerIn: parent
        z: 9
    }
    Timer {
        id: reloginHint
        interval: 3000
        onTriggered: if (!win.videoUp && win.profile && win.profile.traktRelogin) toast.notify(qsTr("Sign in to Trakt once more: Settings › Accounts"))
    }
    // updated since the last run: what's new, once, when home is up (never over setup, the picker or a video)
    function openWhatsNew() { whatsNew.open() }
    Timer {
        id: notesCheck
        interval: 5000
        property int tries: 0
        // home with nothing over it. the notes take a moment to come, so it's asked again once they're here
        function free() { return !win.videoUp && !win.playing && !splash.visible && !setupView.visible && !win.cardUp && win.page === "home" && !win.detailStack.length }
        onTriggered: {
            if (!free()) { if (++tries < 60) restart(); return }
            Api.call("update.notes", {}, function (ok, d) {
                if (!ok || !d.fresh || !d.blocks || !d.blocks.length) return
                if (free()) whatsNew.show(d); else if (++tries < 60) restart()
            })
        }
    }
    // a new release: one quiet line after launch, never over a video
    Timer {
        id: updateCheck
        interval: 20000
        onTriggered: Api.call("update.check", { auto: true }, function (ok, d) {
            if (ok && d.available && !win.videoUp)
                toast.notify(qsTr("Noonix TV %1 is out  ·  Settings › About").arg(d.latest))
        })
    }

    // launch splash over everything until it has played; then home, setup or "who's watching?"
    Splash {
        id: splash
        z: 30
        anchors.fill: parent
        visible: Desktop.splash
        fast: Core.appFlag("fast_intro")
        Component.onCompleted: { Desktop.setHaptics(!Core.appFlag("haptics_off")); Theme.turns = !Core.appFlag("turns_off"); Theme.themeId = Core.appText("theme") }
        ui: win.launchPicker ? profilePicker : browse
        // never before it's known what it opens on: home flashed by under the picker
        ready: win.launchKnown && (win.homeReady || win.homeLate) || setupView.visible || win.launchLate
        onFinished: {
            if (setupView.visible) return
            if (win.launchPicker && profilePicker.visible) profList.forceActiveFocus()
            else { browse.forceActiveFocus(); win.focusPage() }
        }
    }
    // over the splash too: the launch stops here
    DataError {
        id: dataError
        z: 31
        anchors.fill: parent
        onLeave: Qt.quit()
    }
    // the page the splash reveals is set up underneath while it still holds: home, or
    // "who's watching?" (no glimpse of home first, no hitch when it starts moving)
    property bool launchPicker: false
    property bool setupKnown: false
    property bool settingsKnown: false
    readonly property bool launchKnown: setupKnown && settingsKnown && profiles.length > 0
    property bool homeLate: false
    property bool launchLate: false
    function prepareLaunch() {
        if (!splash.visible || splash.phase !== "waiting" || launchPicker) return
        if (!setupKnown || !settingsKnown || !profiles.length) return
        if (setupDone && !autoLogin) {
            launchPicker = true
            profilePicker.open(true)
        }
    }
    readonly property bool homeReady: homeL.item ? homeL.item.marked : false
    // the other pages build one by one while home sits idle, so a first visit doesn't stall
    property int warmed: 0
    Timer {
        interval: 1500
        repeat: true
        running: win.warmed < 6 && win.homeReady && !!win.profile && !win.playing && !splash.visible && !Theme.lowMemory
        onTriggered: win.warmed++
    }
    // every face the ui draws with, opened while home sits idle: a first use (details, settings)
    // otherwise reads the font file from disk mid-frame. one every 150 ms
    readonly property var faces: {
        var out = [], fams = [Theme.display, Theme.text, Theme.rounded], ws = [Font.Normal, Font.Medium, Font.DemiBold, Font.Bold]
        for (var f = 0; f < fams.length; ++f) for (var w = 0; w < ws.length; ++w) out.push({ family: fams[f], weight: ws[w] })
        return out
    }
    property int facesWarm: 0
    Timer {
        interval: 150
        repeat: true
        running: win.facesWarm < win.faces.length && win.homeReady && !win.playing
        onTriggered: win.facesWarm++
    }
    Repeater {
        model: win.facesWarm
        Text {
            required property int index
            opacity: 0
            text: "Ag"
            font { family: win.faces[index].family; weight: win.faces[index].weight; pixelSize: Theme.fs(26 * win.u) }
        }
    }
    Connections {
        target: Remote
        function onRevealed() { splash.revealed = true }
    }
    // no launch card on a desk monitor or with the intro; with the fast splash on the tv the
    // overlay says when its card is gone, else (started some other way) go anyway
    onVisibleChanged: if (visible && splash.visible) revealLater.start()
    Timer { id: revealLater; interval: win.onTv && Desktop.splashFast ? 2000 : 0; onTriggered: { splash.revealed = true; readyLater.start() } }
    Timer { id: readyLater; interval: 3000; onTriggered: { win.homeLate = true; launchGiveUp.start() } }
    Timer { id: launchGiveUp; interval: 5000; onTriggered: win.launchLate = true }
}
