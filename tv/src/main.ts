// noonix tv for lg webOS and samsung tizen: boot
import { platform, registerKeys, exitApp } from "./platform"
import { listen, Action } from "./keys"
import * as pads from "./pads"
import { made, used } from "./ui/hints"
import { setLanguage, tr } from "./i18n"
import * as settings from "./data/settings"
import * as updates from "./data/updates"
import * as library from "./data/library"
import * as tmdb from "./data/tmdb"
import * as look from "./ui/look"
import * as theme from "./ui/theme"
import * as frost from "./ui/frost"
import { nextFrame, h } from "./ui/dom"
import { icon } from "./ui/icons"
import * as pointer from "./ui/pointer"
import { showSplash } from "./ui/splash"
import { homeScreen, Shell } from "./ui/home"
import { App, PlayReq, Screen, MenuEntry, MenuAt } from "./ui/app"
import { playerScreen } from "./ui/player"
import { sourcesScreen } from "./ui/sources"
import { menuScreen, toast } from "./ui/menu"
import { prepare as preparePlayback } from "./ui/backend"
import { pickerScreen } from "./ui/profiles"
import * as setup from "./ui/setup"
import * as profiles from "./data/profiles"
import { detailsScreen } from "./ui/details"
import { exitPrompt } from "./ui/exitprompt"
import { whatsNewScreen } from "./ui/whatsnew"

declare const __VERSION__: string
declare const __DEV__: boolean

// details pages kept under the top one (more like this, again and again): older ones are let go
const keepDetails = 3

/** the ui is laid out on a 1920x1080 page, scaled to the window (webOS and tizen apps get 1080p) */
function fitStage(stage: HTMLElement): void {
    const k = Math.min(window.innerWidth / 1920, window.innerHeight / 1080)
    stage.style.transform = stage.style.webkitTransform = "scale(" + k + ")"
    stage.style.left = (window.innerWidth - 1920 * k) / 2 + "px"
    stage.style.top = (window.innerHeight - 1080 * k) / 2 + "px"
}

function boot(): void {
    const stage = document.getElementById("stage") as HTMLElement
    fitStage(stage)
    window.addEventListener("resize", function () { fitStage(stage) })
    registerKeys()
    preparePlayback()
    // the browser version: settings, profiles and logins live in the browser's storage, asked to keep it
    // instead of clearing it when space runs low
    const st = (navigator as any).storage
    if (platform.os === "browser" && st && st.persist) st.persisted().then(function (on: boolean) { return on || st.persist() }).catch(function () { /* asked again next start */ })
    look.apply()
    theme.apply()
    setLanguage(settings.all().language)
    console.log("noonix tv " + __VERSION__ + " on " + platform.label + ", chromium " + platform.chrome
        + (look.lowMemory ? ", low memory" : ""))

    const screens: Screen[] = []
    const details: Screen[] = []
    // screens[i] drawn over the one under it (a panel, a menu): that one stays drawn
    const overs: boolean[] = []

    /** a page over the others: fades in, what's under it stops drawing once it's covered */
    function push(s: Screen, over: boolean): void {
        const was = screens[screens.length - 1]
        if (was && was.covered) was.covered()
        screens.push(s)
        overs.push(over)
        s.el.className += " screen"
        stage.appendChild(s.el)
        nextFrame(function () { s.el.className += " in" })
        // covered: everything under it stops drawing (a panel's page too)
        glassBase()
        if (!over) setTimeout(function () {
            if (screens[screens.length - 1] !== s) return
            for (let i = 0; i < screens.length - 1; i++) screens[i].el.style.display = "none"
        }, 260)
    }

    function pop(): void {
        const s = screens.pop()
        overs.pop()
        if (!s) return
        const di = details.indexOf(s)
        if (di >= 0) details.splice(di, 1)
        const under = screens[screens.length - 1]
        if (under) {
            under.el.style.display = ""
            for (let i = screens.length - 1; i > 0 && overs[i]; i--) screens[i - 1].el.style.display = ""
            if (under.shown) under.shown()
        }
        glassBase()
        s.el.className = s.el.className.replace(/ in\b/g, "")
        setTimeout(function () { if (s.el.parentNode) s.el.parentNode.removeChild(s.el) }, 260)
        if (s.closed) s.closed()
    }

    // the network's gone: a small capsule at the bottom of the browse pages (qml offlinePill), not over
    // the player or the first run; toasts move up over it
    const offlinePill = h("div.offlinepill", null, icon("wifioff", 30), h("span", { text: tr("You're offline") }))
    stage.appendChild(offlinePill)
    function pillCheck(): void {
        const on = navigator.onLine === false && !screens.some(function (x) { return /\b(player|setup)\b/.test(x.el.className) })
        offlinePill.classList.toggle("on", on)
        stage.classList.toggle("offline", on)
    }
    window.addEventListener("online", pillCheck)
    window.addEventListener("offline", pillCheck)

    // the page the panels' glass copies (frost.ts): the top one that isn't a panel
    function glassBase(): void {
        pillCheck()
        for (let i = screens.length - 1; i >= 0; i--) if (!overs[i]) { frost.setBase(screens[i].el); return }
        frost.setBase(null)
    }

    let player: Screen | null = null
    let undoing: (() => void) | null = null
    let undoUntil = 0
    const undoMs = 6000

    function takeBack(): void {
        const f = undoing
        undoing = null
        if (!f) return
        f()
        toast(stage, tr("Undone"), 0)
    }

    const app: App = {
        open: openDetails,
        play(req: PlayReq): void {
            // one player: a source picked while one plays takes its place
            if (player) {
                while (screens.length > 1 && screens[screens.length - 1] !== player) pop()
                if (screens[screens.length - 1] === player) pop()
            }
            const p = playerScreen(app, req)
            player = p
            const closed = p.closed
            p.closed = function () { if (player === p) player = null; if (closed) closed() }
            push(p, false)
        },
        sources(req: PlayReq): void { push(sourcesScreen(app, req), true) },
        menu(title: string, entries: MenuEntry[], at?: MenuAt, card?): void {
            if (!entries.length) return
            const under = screens[screens.length - 1]
            // the page under it redraws once the pick has run (the menu closes first)
            const after = entries.map(function (e): MenuEntry {
                return { label: e.label, icon: e.icon, run: function () {
                    e.run()
                    if (screens[screens.length - 1] === under && under.shown) under.shown()
                } }
            })
            push(menuScreen(title, after, pop, at, card), true)
        },
        push: push,
        pop: pop,
        toast(text: string, undo?: () => void): void {
            undoing = undo || null
            undoUntil = Date.now() + undoMs
            toast(stage, text, undo ? undoMs : 0, undo && takeBack)
        },
    }

    function openDetails(it: tmdb.Item): void {
        const d = detailsScreen(it, app)
        push(d, false)
        details.push(d)
        if (details.length > keepDetails) {
            const old = details.shift() as Screen
            const oi = screens.indexOf(old)
            screens.splice(oi, 1)
            overs.splice(oi, 1)
            if (old.el.parentNode) old.el.parentNode.removeChild(old.el)
            if (old.closed) old.closed()
        }
    }

    // the home builds under the splash, so its first rows are there when it lifts
    const shell: Shell = homeScreen(app)
    screens.push(shell)
    overs.push(false)
    stage.appendChild(shell.el)
    glassBase()
    let ready = false
    // a first run has nothing new to tell
    const fresh = updates.notesFresh() && !setup.needed()
    if (setup.needed()) updates.notesSeen()
    // more than one profile: who's watching, once a run (a switch reloads past it)
    let picked = false
    try { picked = sessionStorage.getItem("noonix:picked") === "1" } catch (e) { /* no session storage */ }
    if (setup.needed()) {
        // the first run: home waits under it
        push(setup.setupScreen(app, function () {
            try { sessionStorage.setItem("noonix:picked", "1") } catch (e) { /* fine */ }
            pop()
        }), false)
    } else if (profiles.list().length > 1 && !picked && settings.all().askProfile) {
        push(pickerScreen(function (p) {
            try { sessionStorage.setItem("noonix:picked", "1") } catch (e) { /* asked again next run */ }
            if (p.id !== profiles.current().id) { profiles.use(p.id); location.reload(); return }
            pop()
        }), true)
    }
    showSplash(stage, __VERSION__, settings.all().fastIntro).then(function () {
        ready = true
        // a while after start, once: a newer release on github
        setTimeout(function () { updates.announce(function (v) { app.toast(tr("%1 is out", "Noonix TV " + v)) }) }, 15000)
        // updated since the last run: what's new, once (not over setup or the picker)
        if (fresh) setTimeout(function () { if (screens.length === 1) push(whatsNewScreen(app), false) }, 3000)
        // the library's folders on network shares: new videos, every start
        if (library.on() && library.folders().length) setTimeout(function () { library.scan().catch(function () { /* a toast is too much here */ }) }, 4000)
    })
    function onAction(a: Action, repeat?: boolean): void {
        if (!ready) return
        // held, they wind the video; the tabs and the seasons go one a press
        if (repeat && (a === "rewind" || a === "forward") && screens[screens.length - 1] !== player) return
        if (a === "leave") { exitApp(); return }
        // ok held while a note with undo is up takes it back
        if (undoing && a === "menu" && Date.now() < undoUntil) { takeBack(); return }
        const top = screens[screens.length - 1]
        if (top.action(a) || a !== "back") return
        if (screens.length > 1) { pop(); return }
        // a browser tab can't close itself: back on home stays
        if (platform.os === "browser") return
        // back with nothing left to close: ask first
        push(exitPrompt(exitApp, pop), true)
    }
    pads.watch(listen(onAction, used), made)
    // samsung's remote has no pointer in apps
    if (platform.os !== "tizen") pointer.install(stage, function () { return screens[screens.length - 1] }, onAction)
    if (platform.os === "browser") {
        // a back button for the mouse and a finger on the pages (the player and the panels have their own way out)
        const back = h("div.webback", null, icon("chevronleft", 34))
        back.addEventListener("click", function (e) { e.stopPropagation(); onAction("back") })
        stage.appendChild(back)
        const showBack = function (): void {
            const top = screens[screens.length - 1]
            back.style.display = screens.length > 1 && !overs[overs.length - 1] && top !== player ? "" : "none"
        }
        showBack()
        setInterval(showBack, 300)
    }
    // dev builds: tests open the player or a title straight away
    if (__DEV__) (window as any).noonixDev = { play: app.play, open: app.open, go: shell.go, ready: function () { return ready } }
}

if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot)
else boot()
