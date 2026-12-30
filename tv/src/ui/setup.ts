// first run (qml Setup, cut to a tv): language, welcome, the terms, who watches, sources, trakt, the
// audio and subtitle languages, picture quality from a speed check, a theme, done. a window in the middle over
// the brand's pink; each step slides in from the side it comes from. every step works with the remote:
// up/down through the lines, ok on a line, down to the buttons
import { indexIn } from "./pointer"
import { h, clear, nextFrame } from "./dom"
import { tr, trn, setLanguage } from "../i18n"
import { Action } from "../keys"
import { App, Screen, MenuEntry } from "./app"
import { inputScreen } from "./input"
import { addByLink } from "./addsource"
import * as extensions from "../data/extensions"
import * as engine from "../data/engine"
import * as library from "../data/library"
import { libraryScreen, librarySummary } from "./library"
import { traktScreen, qualityName } from "./settings"
import { orderEl, symEl, cellEls, Cell } from "./list"
import { languages, LangLine, Loose } from "./languages"
import { dragRows } from "./drag"
import { profileName } from "./profiles"
import { icon } from "./icons"
import * as look from "./look"
import * as theme from "./theme"
import { themes } from "../data/themes"
import * as settings from "../data/settings"
import * as sources from "../data/sources"
import * as store from "../data/store"
import * as trakt from "../data/trakt"
import * as profiles from "../data/profiles"
import * as speed from "../data/speed"

// bumped when the terms change: everyone agrees again
const termsVersion = 1

export function needed(): boolean { return store.get<number>("setup", 0) < termsVersion }

interface Button { label: string; run(): void }
interface Line {
    label: string; detail?: string; value?: string; checked?: boolean; sym?: string; mark?: string; run(): void
    /** a title over the lines after it */
    header?: boolean
    /** a language: its place, the first in bold */
    order?: number; first?: boolean; code?: string; drag?(by: number): void; menu?(): void
    /** themes side by side, in place of the words */
    cells?: Cell[]
}

// a line and the gap under it; a list longer than the room scrolls, the lit one a couple in from the edges
const lineH = 76 + 8
// a line of themes: picture, name and the gap; the room over the first for its ring
const cellsH = 240
const cellsTop = 14
// the window's height, and the buttons' top from its bottom
const winH = 960
const buttonsTop = 56 + 80 + 34

export function setupScreen(app: App, done: () => void): Screen {
    const steps = ["language", "welcome", "terms", "profiles", "sources"].concat(trakt.available() ? ["trakt"] : [],
        ["audio", "subtitles", "quality", "theme", "done"])
    // a language pick reloads the app: it comes back on the same step
    let step = Math.max(0, Math.min(steps.length - 1, store.get<number>("setupStep", 0)))
    let buttons: Button[] = []
    let lines: Line[] = []
    /** where the focus is: a line, or a button */
    let zone: "lines" | "buttons" = "buttons"
    let line = 0
    let at = 0
    /** along a line of themes */
    let col = 0
    // the themes on their step: a few, the one that's on among them; the rest are in settings
    const offered = themes.slice(0, 6)
    if (offered.indexOf(theme.now) < 0) offered[5] = theme.now
    /** a theme picked: the step isn't skipped any more */
    let themed = theme.now !== themes[0]
    // the speed check running on the quality step: mbit/s so far (-1: starting)
    let checking: number | null = null
    // lines in view at once: as many as fit above the buttons
    let shown = 5

    let pane = h("div.spane")
    const win = h("div.swin", null, pane)
    const el = h("div.setup", null, h("div.sbg"), h("div.sblob.a"), h("div.sblob.b"), h("div.sdim"), win)
    if (look.lowMemory) el.className += " still"
    // the window comes in once the splash has lifted
    nextFrame(function () { el.className += " in" })
    let els = { count: h("div"), title: h("div"), sub: h("div"), body: h("div"), list: h("div"), track: h("div"), row: h("div"), bar: h("div"), thumb: h("div") }

    /** the no-addon question is up on the sources step; asked and answered once */
    let noSource = false
    let noSourceSure = false

    function go(n: number): void {
        const dir = n > step ? 1 : -1
        noSource = false
        step = n
        store.set("setupStep", n)
        at = 0
        line = 0
        col = 0
        zone = "buttons"
        // the old step slides out to the side it came from, the new one in from the other
        const old = pane
        pane = h("div.spane")
        win.appendChild(pane)
        draw(true)
        move(pane, dir * 300, 0, "")
        void pane.offsetWidth
        move(pane, 0, 1, "opacity 0.3s ease 0.1s")
        move(old, -dir * 300, 0, "opacity 0.18s ease")
        setTimeout(function () { if (old.parentNode) old.parentNode.removeChild(old) }, 420)
    }
    function move(p: HTMLElement, x: number, o: number, fade: string): void {
        const t = fade ? fade + ", -webkit-transform 0.42s cubic-bezier(0.2, 0.8, 0.2, 1), transform 0.42s cubic-bezier(0.2, 0.8, 0.2, 1)" : "none"
        p.style.webkitTransition = p.style.transition = t
        p.style.webkitTransform = p.style.transform = "translate3d(" + x + "px,0,0)"
        p.style.opacity = String(o)
    }
    function next(): void {
        if (step < steps.length - 1) { go(step + 1); return }
        store.set("setup", termsVersion)
        store.remove("setupStep")
        el.className += " out"
        setTimeout(done, 380)
    }
    function back(): void { if (step > 0) go(step - 1) }

    function profilesMenu(p: profiles.Profile): void {
        const entries: MenuEntry[] = [{ label: tr("Rename"), run: function () {
            app.push(inputScreen(tr("Rename"), profileName(p), p.name, function (v) { if (v) profiles.rename(p.id, v) }, app.pop), false)
        } }]
        if (profiles.list().length > 1) entries.push({ label: tr("Remove"), run: function () {
            const was = profiles.current().id === p.id
            profiles.remove(p.id)
            if (was) profiles.use(profiles.list()[0].id)
            draw(false)
        } })
        app.menu(profileName(p), entries)
    }

    // the language steps: the chosen ones on top in their order, ok ticks one on (last) or off
    let loose: Loose = {}
    function langLines(subs: boolean): Line[] {
        const l = languages(app, subs, loose, function () { draw(false) })
        const row = function (x: LangLine, i: number, all: LangLine[]): Line {
            return { label: x.name, checked: x.n > 0, order: x.n && l.chosen.length > 1 ? x.n : 0, first: x.n === 1, code: x.code, drag: x.drag, menu: x.menu,
                run: function () {
                    // the focus stays on the line after it
                    const by = (all[i + 1] || all[i - 1] || x).code
                    x.tick()
                    draw(false)
                    line = Math.max(0, lines.map(function (y) { return y.code }).indexOf(by))
                    light()
                } }
        }
        const head = function (label: string): Line[] { return [{ label: label, header: true, run: function () { /* a title */ } }] }
        return (l.chosen.length ? head(l.head) : []).concat(l.chosen.map(row), l.rest.length ? head(l.more) : [], l.rest.map(row))
    }

    function runSpeed(): void {
        if (checking !== null) return
        checking = -1
        draw(false)
        const mine = step
        speed.run(function (m) { checking = m; if (step === mine) draw(false) }).then(function () {
            checking = null
            if (step === mine) draw(false)
        }, function () {
            checking = null
            if (step === mine) draw(false)
            app.toast(tr("Couldn't reach the speed test"))
        })
    }

    /** the step into the pane: fresh (a new pane) or in place (something on it changed) */
    function draw(fresh: boolean): void {
        if (fresh || !pane.firstChild) {
            clear(pane)
            els = { count: h("div.sstep"), title: h("div.stitle"), sub: h("div.ssub"), body: h("div.sbody"), list: h("div.slist"), track: h("div.strack"), row: h("div.sbuttons"),
                bar: h("div.sbar"), thumb: h("div.sthumb") }
            els.list.appendChild(els.track)
            els.bar.appendChild(els.thumb)
            pane.appendChild(h("div.shead", null, els.count, els.title, els.sub))
            pane.appendChild(els.body)
            pane.appendChild(els.list)
            pane.appendChild(els.bar)
            pane.appendChild(els.row)
        }
        const name = steps[step]
        if (fresh) loose = {}
        els.count.textContent = tr("Step %1 of %2", step + 1, steps.length)
        clear(els.body)
        lines = []
        const added = sources.addons()
        const user = trakt.user()
        const s = settings.all()
        if (name === "language") {
            els.title.textContent = tr("Choose your language")
            els.sub.textContent = tr("You can change it any time in Settings.")
            const pick = function (l: "en" | "sr") {
                return function () {
                    if (s.language === l) return
                    settings.put("language", l)
                    setLanguage(l)
                    location.reload()
                }
            }
            // each in its own words, never translated
            lines = [{ label: "English", checked: s.language !== "sr", run: pick("en") }, { label: "Srpski", checked: s.language === "sr", run: pick("sr") }]
            buttons = [{ label: tr("Continue"), run: next }]
        } else if (name === "welcome") {
            els.title.textContent = tr("Welcome to Noonix TV")
            els.sub.textContent = tr("Your own movies and shows, and the sources you add, on this TV. A few steps and you're watching.")
            buttons = [{ label: tr("Get Started"), run: next }]
        } else if (name === "terms") {
            els.title.textContent = tr("Before you start")
            els.sub.textContent = tr("Please read this, then agree to go on.")
            els.body.appendChild(h("div.sterms", null,
                h("p", { text: tr("Noonix TV is only a player. It comes with no videos and no sources: it plays the files on your device and whatever addons or extensions you add yourself.") }),
                h("p", { text: tr("You're responsible for what you watch and download with it. Only use videos you have the right to, and follow the laws where you live.") }),
                h("p.small", { text: tr("Noonix TV is free software (GNU GPL 3.0) and comes with no warranty. Full terms: github.com/dzeliks/noonix-tv › TERMS.md") })))
            buttons = [{ label: tr("I Agree"), run: next }]
        } else if (name === "profiles") {
            els.title.textContent = tr("Who watches here?")
            els.sub.textContent = tr("Everyone gets their own Up Next, progress and Trakt.")
            const cur = profiles.current()
            lines = profiles.list().map(function (p): Line {
                return { label: profileName(p), sym: "person", detail: p.id === cur.id ? tr("This one starts") : "", value: "›", run: function () { profilesMenu(p) } }
            })
            lines.push({ label: tr("Add Profile"), sym: "plus", value: "+", run: function () {
                app.push(inputScreen(tr("Add a profile"), tr("A name"), "", function (v) { if (v) profiles.add(v) }, app.pop), false)
            } })
            buttons = [{ label: tr("Continue"), run: next }]
        } else if (name === "sources" && noSource) {
            // no addon: say plainly what that leaves, once. neutral on purpose, own videos are a full answer
            els.title.textContent = tr("Continue without an addon or extension?")
            els.sub.textContent = engine.onTv() ? tr("Noonix TV will play only the videos on your network shares. You can add an addon or extension any time in Settings › Sources.")
                : tr("Without one, there's nothing to play here yet. You can add an addon or extension any time in Settings › Sources.")
            buttons = [
                { label: tr("Continue"), run: function () { noSource = false; noSourceSure = true; next() } },
                // on the add line (the library's is above it on a tv)
                { label: tr("Add One"), run: function () { noSource = false; at = 0; zone = "lines"; line = engine.onTv() ? 1 : 0; draw(false) } },
            ]
        } else if (name === "sources") {
            els.title.textContent = tr("Your videos")
            els.sub.textContent = tr("Add a Stremio addon or a Noonix TV extension by its link. A debrid one plays best on a TV.")
            // the library first (the tv's own way in: folders on a nas or another computer, the browser can't
            // reach them), then adding one, then what's added
            lines = []
            if (engine.onTv()) lines.push({ label: tr("Library"), sym: "folder", detail: tr("Movies and shows on a NAS or another computer: SMB, WebDAV or FTP"),
                value: librarySummary(), run: function () { app.push(libraryScreen(app), false) } })
            lines.push({ label: tr("Add an addon or extension by link"), sym: "globe", mark: "plus", detail: tr("Its web address: a Stremio addon (…/manifest.json) or a Noonix TV extension"),
                value: "+", run: function () { addByLink(app, function () { draw(false) }) } })
            lines = lines.concat(extensions.list().map(function (e): Line {
                return { label: e.name, sym: "puzzle", mark: "on", detail: tr("Extension") + "  ·  " + trn("%n addon(s)", e.added.length), value: "›", run: function () {
                    app.menu(e.name, [{ label: tr("Remove"), run: function () { extensions.remove(e.id); app.toast(tr("Removed %1", e.name)); draw(false) } }])
                } }
            }).concat(added.filter(function (a) { return !a.ext }).map(function (a): Line {
                return { label: a.name, sym: "globe", mark: "on", value: "›", run: function () {
                    app.menu(a.name, [{ label: tr("Remove"), run: function () { sources.removeAddon(a.url); app.toast(tr("Removed %1", a.name)); draw(false) } }])
                } }
            })))
            buttons = [{ label: added.length ? tr("Continue") : tr("Skip for Now"), run: function () {
                if (added.length || noSourceSure || (engine.onTv() && library.folders().length)) { next(); return }
                noSource = true
                at = 0
                zone = "buttons"
                draw(false)
            } }]
        } else if (name === "trakt") {
            els.title.textContent = "Trakt"
            els.sub.textContent = tr("Optional: Trakt keeps what you watched in sync.")
            lines = [{ label: profileName(profiles.current()), detail: user ? tr("Signed in as %1", user) : tr("Not signed in"),
                value: user ? tr("Sign out") : tr("Sign in"), run: function () {
                    if (user) { trakt.signOut(); draw(false) } else app.push(traktScreen(app), false)
                } }]
            buttons = [{ label: user ? tr("Continue") : tr("Skip for Now"), run: next }]
        } else if (name === "audio") {
            els.title.textContent = tr("Audio languages")
            els.sub.textContent = tr("The languages you like to hear, best first. Noonix TV picks the audio track in this order. Right jumps to Continue.")
            lines = langLines(false)
            buttons = [{ label: tr("Continue"), run: next }]
        } else if (name === "subtitles") {
            els.title.textContent = tr("Subtitles")
            els.sub.textContent = tr("Subtitle languages, best first. Noonix TV turns on the first one a video has and can find the ones it doesn't. Right jumps to Continue.")
            lines = langLines(true)
            buttons = [{ label: tr("Continue"), run: next }]
        } else if (name === "quality") {
            els.title.textContent = tr("Picture quality")
            els.sub.textContent = tr("Picked from the speed check. Higher ones may stutter here, lower ones always play smoothly. Sources above it still show, last and marked. You can change it in Settings.")
            const l = speed.last()
            lines = [{ label: tr("Speed check"),
                detail: checking !== null ? "" : l ? tr("%1 Mbit/s: up to %2", String(l.mbps), qualityName(speed.fits(l.mbps))) : tr("How fast this TV's internet is"),
                value: checking !== null ? (checking < 0 ? tr("Checking…") : tr("%1 Mbit/s…", String(checking))) : l ? tr("Again") : tr("Check"),
                run: runSpeed }]
            const pick = function (q: settings.Quality): Line {
                return { label: q === "auto" ? tr("Auto") + " (" + qualityName(sources.maxResolution()) + ")" : qualityName(parseInt(q, 10)),
                    checked: look.quality() === q, run: function () { settings.put("quality", q); draw(false) } }
            }
            lines = lines.concat([pick("auto")].concat(look.lowMemory ? [] : [pick("2160")], [pick("1080"), pick("720")]))
            buttons = [{ label: tr("Continue"), run: next }]
            // the first time here: it measures by itself
            if (fresh && !l && checking === null) setTimeout(runSpeed, 500)
        } else if (name === "theme") {
            els.title.textContent = tr("Choose a theme")
            els.sub.textContent = tr("You'll find more in Settings › Appearance.")
            const cells = offered.map(function (t): Cell {
                return { label: theme.name(t), on: t === theme.now, ring: t.accent, el: function () { return theme.miniHome(t, 300, 186) },
                    run: function () { theme.pick(t.id); themed = true; el.className = el.className.replace(" themed", "") + " themed"; draw(false) } }
            })
            for (let i = 0; i < cells.length; i += 3) lines.push({ label: "", cells: cells.slice(i, i + 3), run: function () { /* its cells' */ } })
            buttons = [{ label: themed ? tr("Continue") : tr("Skip for Now"), run: next }]
        } else {
            els.title.textContent = tr("You're all set")
            els.sub.textContent = added.length ? tr("That's everything. You can change any of it later in Settings.")
                : tr("Almost there. You can start now and add the rest later in Settings.")
            buttons = [{ label: tr("Start Watching"), run: next }]
        }
        if (step > 0 && !noSource) buttons.push({ label: tr("Back"), run: back })
        if (fresh) {
            // the focus starts on the chosen line, or on the first button
            const ci = lines.map(function (x) { return !!x.checked }).indexOf(true)
            if (name === "language" && ci >= 0) { zone = "lines"; line = ci }
        }
        if (!lines.length) zone = "buttons"
        line = Math.max(0, Math.min(line, lines.length - 1))
        if (lines[line] && lines[line].header) line++
        at = Math.min(at, buttons.length - 1)
        els.list.style.display = lines.length ? "" : "none"
        clear(els.track)
        lines.forEach(function (l) {
            if (l.cells) { els.track.appendChild(h("div.scells", null, ...cellEls(l.cells))); return }
            if (l.header) { els.track.appendChild(h("div.sline.shd", { text: l.label })); return }
            const mark = l.checked !== undefined ? h("span.scheck", null, l.checked ? icon("check", 34) : null)
                : l.sym ? symEl("span.ssym", l.sym, l.mark) : null
            const text = h("div.stext", null, h("div.slabel" + (l.first ? ".first" : ""), { text: l.label }), l.detail ? h("div.sdetail", { text: l.detail }) : null)
            els.track.appendChild(h("div.sline" + (l.detail ? ".two" : ""), null, mark, text, l.value ? h("span.svalue", { text: l.value }) : null, l.order ? orderEl(String(l.order), !!l.drag) : null))
        })
        fit()
        light()
        // laid out first time round: measured on the next frame
        if (!pane.offsetParent) nextFrame(function () { fit(); light() })
    }

    function tall(): number { return lines[0] && lines[0].cells ? cellsH : lineH }

    function fit(): void {
        const lineH = tall(), top = lineH === cellsH ? cellsTop : 0
        if (pane.offsetParent) shown = Math.max(2, Math.floor((winH - buttonsTop - els.list.offsetTop - top) / lineH))
        els.list.style.height = Math.min(lines.length, shown) * lineH + top + "px"
        // a longer list than the room: a bar beside it says how much more there is
        els.bar.style.display = lines.length > shown ? "" : "none"
        els.bar.style.top = els.list.offsetTop + "px"
        els.bar.style.height = (shown * lineH - 8) + "px"
        els.thumb.style.height = Math.max(36, (shown / Math.max(1, lines.length)) * (shown * lineH - 8)) + "px"
    }

    function light(): void {
        const ls = els.track.childNodes
        const lineH = tall()
        for (let i = 0; i < ls.length; i++) {
            const cells = lines[i].cells
            if (cells) {
                const on = zone === "lines" && i === line ? Math.min(col, cells.length - 1) : -1
                cells.forEach(function (c, j) { (ls[i].childNodes[j] as HTMLElement).className = "lcell" + (c.on ? " on" : "") + (j === on ? " lit" : "") })
                continue
            }
            (ls[i] as HTMLElement).className = "sline" + (lines[i].header ? " shd" : "") + (lines[i].detail ? " two" : "") + (zone === "lines" && i === line ? " lit" : "")
        }
        const first = Math.max(0, Math.min(line - 2, lines.length - shown))
        els.track.style.webkitTransform = els.track.style.transform = "translate3d(0," + (-first * lineH) + "px,0)"
        if (lines.length > shown) {
            const room = shown * lineH - 8 - Math.max(36, (shown / lines.length) * (shown * lineH - 8))
            els.thumb.style.webkitTransform = els.thumb.style.transform = "translate3d(0," + Math.round(room * first / Math.max(1, lines.length - shown)) + "px,0)"
        }
        clear(els.row)
        buttons.forEach(function (b, i) { els.row.appendChild(h("div.button" + (zone === "buttons" && i === at ? ".lit" : ""), { text: b.label })) })
    }

    // the next line up or down that isn't a title; -1: none
    function near(from: number, d: number): number {
        let i = from + d
        while (lines[i] && lines[i].header) i += d
        return lines[i] ? i : -1
    }

    dragRows(el, ".lgrip", function (t) {
        const ls = [].slice.call(els.track.childNodes) as HTMLElement[]
        const i = indexIn(t, ls)
        const last = function (d: number): number { let k = i; while (lines[k + d] && lines[k + d].drag) k += d; return k }
        return i < 0 || !lines[i].drag ? null : { at: i, from: last(-1), to: last(1), els: ls,
            start: function () { zone = "lines"; line = i; light() },
            drop: function (to: number) { const f = lines[i].drag; if (to !== i && f) { f(to - i); line = to; draw(false) } } }
    })

    draw(true)
    return {
        el,
        action(a: Action): boolean {
            if (a === "back") {
                // back on the question: the step as it was
                if (noSource) { noSource = false; at = 0; draw(false) } else back()
                return true
            }
            const cells = zone === "lines" && lines[line].cells
            if (cells && a === "left") col = Math.max(0, col - 1)
            else if (cells && a === "right" && col < cells.length - 1) col++
            else if (zone === "lines") {
                if (a === "up" || a === "down" && near(line, 1) >= 0) { const n = near(line, a === "up" ? -1 : 1); if (n >= 0) line = n }
                // down past the last line, or right: the buttons
                else if (a === "down" || a === "right") { zone = "buttons"; at = 0 }
                else if (a === "ok") { if (cells) cells[Math.min(col, cells.length - 1)].run(); else lines[line].run(); return true }
                else if (a === "menu" && lines[line].menu) { (lines[line].menu as () => void)(); return true }
            } else {
                if (a === "left" && at > 0) at--
                else if (a === "right" && at < buttons.length - 1) at++
                else if (a === "up" && lines.length) zone = "lines"
                else if (a === "ok") { buttons[at].run(); return true }
            }
            light()
            return true
        },
        // back from the keyboard, a menu or the trakt code: what changed shows
        shown(): void { draw(false) },
        point(t: HTMLElement, how: "click" | "menu"): boolean {
            const li = indexIn(t, els.track.childNodes)
            const cells = li >= 0 && lines[li] && lines[li].cells
            if (cells) {
                const c = indexIn(t, els.track.childNodes[li].childNodes)
                if (c >= 0) { zone = "lines"; line = li; col = c; cells[c].run() }
                return true
            }
            if (li >= 0 && lines[li] && lines[li].header) return true
            const menu = li >= 0 && lines[li] && lines[li].menu
            if (how === "menu" && menu) { zone = "lines"; line = li; light(); menu(); return true }
            if (li >= 0 && lines[li]) { zone = "lines"; line = li; light(); lines[li].run(); return true }
            const i = indexIn(t, els.row.childNodes)
            if (i < 0 || !buttons[i]) return false
            zone = "buttons"
            at = i
            buttons[i].run()
            return true
        },
    }
}
