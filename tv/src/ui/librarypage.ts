// the library (qml Library): files on network shares, the watchlist and what was watched, in a grid
import { indexIn } from "./pointer"
import { h, clear } from "./dom"
import { optionsHint } from "./hints"
import { tr } from "../i18n"
import { Action } from "../keys"
import * as look from "./look"
import { makeCard, pageBox, StripKind } from "./strip"
import { posterKind, wideKind } from "./cards"
import { emptyEl } from "./empty"
import { titleMenu, playNext } from "./titlemenu"
import { App, Page } from "./app"
import * as home from "../data/home"
import * as tmdb from "../data/tmdb"
import * as engine from "../data/engine"
import * as library from "../data/library"

const gridTop = 380
const room = 1080 - gridTop

export function libraryPage(app: App): Page {
    const ids = (engine.onTv() ? ["files"] : []).concat(["watchlist", "history"])
    const names: { [id: string]: string } = { files: tr("On Your Network"), watchlist: tr("Watchlist"), history: tr("History") }
    let tab = ids.indexOf(library.items().length ? "files" : "watchlist")
    let zone: "tabs" | "grid" = "tabs"
    let focused = false
    let alive = true
    let request = 0
    let items: tmdb.Item[] = []
    const cache: { [id: string]: tmdb.Item[] } = {}
    let at = 0
    let cards: HTMLElement[] = []
    let built = ""

    const tabEls = ids.map(function (id) { return h("div.gbutton", { text: names[id] }) })
    const track = h("div.gtrack")
    const ring = look.lowMemory ? h("div.ring") : null
    const empty = h("div.gempty")
    const hint = optionsHint()
    const el = h("div.librarypage.wall", null, h("div.pagetitle", { text: tr("Library") }), h("div.gtabs", null, ...tabEls),
        h("div.grid", null, track, empty), hint)
    if (ring) track.appendChild(ring)

    // the cell of each kind (qml: posters 254x380, history 440x370, the card 20 in)
    const wide = function (): boolean { return ids[tab] === "history" }
    const kind = function (): StripKind<tmdb.Item> { return wide() ? wideKind : posterKind }
    const cw = function (): number { return wide() ? 440 : 254 }
    const ch = function (): number { return wide() ? 370 : 380 }
    const cols = function (): number { return wide() ? 4 : 6 }

    function load(): void {
        const id = ids[tab]
        const mine = ++request
        if (cache[id]) use(id, cache[id])
        else { items = []; rebuild(); clear(empty); ghosts(true) }
        home.row(id === "watchlist" ? "saved" : id).then(function (l) {
            cache[id] = l
            if (alive && mine === request) use(id, l)
        }, function (e) {
            console.warn("library " + id + ": " + e)
            if (alive && mine === request && !cache[id]) say("warning", tr("Couldn't load Library"), "")
        })
    }

    function use(id: string, l: tmdb.Item[]): void {
        const was = items[at]
        items = l
        at = 0
        if (was && built === id) for (let i = 0; i < l.length; i++) if (l[i].kind === was.kind && l[i].id === was.id) at = i
        built = id
        ghosts(false)
        if (!l.length && zone === "grid") zone = "tabs"
        rebuild()
        if (l.length) { clear(empty); return }
        if (id === "history") say("clock", tr("Nothing watched yet"), tr("What you watch shows up here."))
        else if (id === "files") say("folder", tr("No videos from your network yet"), tr("Add the folders your movies and shows are in: Settings › Sources"))
        else say("books", tr("Your watchlist is empty"), tr("Open a title's options and choose Add to Library to keep it here."))
    }

    function say(sym: string, title: string, detail: string): void {
        ghosts(false)
        clear(empty)
        empty.appendChild(emptyEl(sym, title, detail))
    }

    /** grey cards while a tab's titles are on their way (qml Skeleton) */
    let grey: HTMLElement[] = []
    function ghosts(on: boolean): void {
        grey.forEach(function (c) { track.removeChild(c) })
        grey = []
        if (on) for (let i = 0; i < cols() * 2; i++) {
            const c = h("div.card" + (wide() ? ".wide" : "") + ".skel", { style: "left:" + i % cols() * cw() + "px;top:" + Math.floor(i / cols()) * ch() + "px" }, h("div.art"))
            grey.push(c)
            track.appendChild(c)
        }
    }

    function rebuild(): void {
        cards.forEach(function (c) { if (c) track.removeChild(c) })
        cards = []
        if (ring) { ring.style.width = kind().width + "px"; ring.style.height = kind().tall + "px" }
        place()
    }

    const move = function (e: HTMLElement, x: number, y: number): void {
        const t = "translate3d(" + x + "px," + y + "px,0)"
        if (e.style.webkitTransform !== t) e.style.transform = e.style.webkitTransform = t
    }

    /** only the grid's rows in view (and one more) have cards */
    function place(): void {
        const n = cols(), row = Math.floor(at / n), all = Math.ceil(items.length / n)
        const top = Math.max(0, Math.min(row * ch() - 20, all * ch() - room + 20))
        const y = row === 0 ? 0 : top
        move(track, 0, -y)
        const lo = Math.max(0, Math.floor(y / ch()) - 1) * n, hi = Math.min(items.length, Math.ceil((y + room) / ch() + 1) * n)
        for (let i = 0; i < cards.length; i++) if (cards[i] && (i < lo || i >= hi)) { track.removeChild(cards[i]); delete cards[i] }
        const base = "card" + (wide() ? " wide" : "")
        const on = focused && zone === "grid"
        for (let i = lo; i < hi; i++) {
            let c = cards[i]
            if (!c) {
                c = cards[i] = makeCard(kind(), items[i])
                c.style.left = i % n * cw() + "px"
                c.style.top = Math.floor(i / n) * ch() + "px"
                track.appendChild(c)
            }
            const cls = base + (on && !ring && i === at ? " lit" : "")
            if (c.className !== cls) c.className = cls
        }
        if (ring) { move(ring, at % n * cw(), row * ch()); ring.className = "ring" + (on ? " on" : "") }
        for (let i = 0; i < tabEls.length; i++) {
            const cls = "gbutton" + (i === tab ? focused && zone === "tabs" ? " lit" : " sel" : "")
            if (tabEls[i].className !== cls) tabEls[i].className = cls
        }
        hint.style.opacity = on ? "1" : "0"
    }

    function options(): void {
        const c = cards[at], it = items[at]
        if (!c || !it) return
        titleMenu(app, it, pageBox(c.firstChild as HTMLElement, kind().width, kind().tall), "", load)
    }

    function action(a: Action): boolean {
        if (zone === "tabs") {
            if (a === "left" || a === "right") {
                const to = tab + (a === "left" ? -1 : 1)
                if (to < 0 || to >= ids.length) return true
                tab = to
                load()
            } else if ((a === "down" || a === "ok") && items.length) zone = "grid"
            else return a !== "up" && a !== "back"
        } else {
            const n = cols()
            if (a === "left") { if (at % n) at-- }
            else if (a === "right") { if (at % n < n - 1 && at < items.length - 1) at++ }
            else if (a === "up") { if (at >= n) at -= n; else zone = "tabs" }
            else if (a === "down") { if (Math.floor(at / n) < Math.floor((items.length - 1) / n)) at = Math.min(items.length - 1, at + n) }
            else if (a === "pageup" || a === "pagedown") at = Math.max(at % n, Math.min(items.length - 1, at + (a === "pageup" ? -2 : 2) * n))
            else if (a === "ok") { app.open(items[at]); return true }
            else if (a === "playpause" || a === "play") { playNext(app, items[at]); return true }
            else if (a === "menu") { options(); return true }
            else return false
        }
        place()
        return true
    }

    load()
    const off = library.onChange(function () { if (!library.isScanning()) { delete cache.files; if (ids[tab] === "files") load() } })
    return {
        el, action,
        point(t: HTMLElement, how: "click" | "menu"): boolean {
            const ti = indexIn(t, tabEls)
            if (ti >= 0) { focused = true; zone = "tabs"; if (ti !== tab) { tab = ti; load() } place(); return true }
            const i = indexIn(t, cards)
            if (i < 0) return false
            focused = true; zone = "grid"; at = i; place()
            if (how === "menu") options(); else app.open(items[i])
            return true
        },
        enter(): boolean { focused = true; zone = "tabs"; place(); return true },
        leave(): void { focused = false; place() },
        shown: load,
        closed(): void { alive = false; off() },
    }
}
