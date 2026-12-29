// home, movies and shows: the hero (whatever the focus is on) and the rows under it (qml Home, Hero, MediaRow)
import { platform } from "../platform"
import { indexIn } from "./pointer"
import { h, clear } from "./dom"
import { tr } from "../i18n"
import { Action } from "../keys"
import * as look from "./look"
import { metaLine, day } from "./meta"
import { strip, step, Strip } from "./strip"
import { posterKind, wideKind } from "./cards"
import { titleMenu, playNext } from "./titlemenu"
import * as home from "../data/home"
import * as tmdb from "../data/tmdb"
import * as library from "../data/library"
import { App, Page } from "./app"
import * as frost from "./frost"
import { textShade } from "./textshade"
import { ident, ahead } from "./ident"
import * as engine from "../data/engine"

// where the focused row's title rests on the 1080 page, and a row's height (qml MediaRow: title,
// the gap the grown card needs, the card, room; the rows 8 apart)
const rowTitleY = 573
const posterRowH = 40 + 40 + 321 + 30 + 8
const wideRowH = 40 + 40 + 317 + 30 + 8

interface Row {
    def: home.RowDef
    el: HTMLElement
    h: number
    strip: Strip<tmdb.Item>
    done: boolean
    top: number
    /** catalog rows come a page at a time: the last one asked, more to come, asking now */
    page: number
    more: boolean
    busy: boolean
}

export interface RowsPage extends Page {
    /** home, movies or shows: its own rows, built fresh, the first ones asked for first */
    load(id: string): void
}

const pages: { [id: string]: () => home.RowDef[] } = { home: home.rows, movies: home.movieRows, shows: home.showRows }

/** root: the page the glass copies (the shell); empty: nothing left to focus */
export function rowsPage(app: App, root: HTMLElement, empty: () => void): RowsPage {
    const backA = h("img.backdrop", { alt: "" }) as HTMLImageElement
    const backB = h("img.backdrop", { alt: "" }) as HTMLImageElement
    let front = backA

    const logo = h("img.logo", { alt: "" }) as HTMLImageElement
    const title = h("div.title")
    const meta = h("div.meta")
    const overview = h("div.overview")
    const extra = h("div.extra")
    const side = h("div.side", null, overview, extra)
    const idbox = h("div.idbox", null, logo, title)
    const hero = h("div.hero", null, h("div.story", null, idbox, meta), side)
    const sideShade = textShade(hero, function () { return [overview, extra] }, 0.32)
    const name = ident(idbox, logo, title)

    const rowsEl = h("div.rows")
    const emptyEl = h("div.homeempty")
    // a phone's browser: no keys, no mouse, a hold brings the options (like the apps say it)
    const finger = platform.os === "browser" && !!window.matchMedia && window.matchMedia("(pointer: coarse)").matches
    const hint = finger ? h("div.hint", null, h("span", { text: tr("Hold an item for options") }))
        : platform.os === "browser" ? h("div.hint", null, h("span", { text: tr("Right-click for options") }))
            : h("div.hint", null, h("span.cap", { text: "HOLD OK" }), h("span", { text: tr("Options") }))

    const el = h("div.home", null, h("div.backdrops", null, backA, backB), h("div.shade"), hero, rowsEl, emptyEl, hint)

    let rows: Row[] = []
    let current = 0
    let focused = false
    let moved = false
    let page = ""
    let shown = ""
    let drawn = ""
    let restTimer = 0
    let detailTimer = 0
    let sideTimer = 0

    function build(id: string): void {
        page = id
        // the rows of files on network shares: only where there's an engine to reach them (not a browser)
        const defs = pages[id]().filter(function (d) { return engine.onTv() || !/^files/.test(d.id) })
        clear(rowsEl)
        const mine = rows = defs.map(function (def): Row {
            const wide = def.style !== "poster"
            const s = strip<tmdb.Item>(wide ? wideKind : posterKind)
            s.onSlide = function () { place() }
            const rowEl = h("div.row", null, h("div.rowtitle", { text: tr(def.title) }), s.el)
            rowsEl.appendChild(rowEl)
            return { def, el: rowEl, h: wide ? wideRowH : posterRowH, strip: s, done: false, top: 0, page: 1, more: false, busy: false }
        })
        // grey cards until they come (qml Skeleton); only the rows in view need them
        mine.slice(0, 4).forEach(function (r) { r.strip.skeleton(r.def.style === "poster" ? 8 : 5) })
        current = 0
        moved = false
        shown = ""
        layoutRows()
        mine.forEach(function (r, i) {
            setTimeout(function () {
                if (rows !== mine) return
                home.row(r.def.id).then(function (items) {
                    if (rows !== mine) return
                    r.more = !home.isLocal(r.def.id) && items.length > 0
                    // the next page on its way: a spinner where the next card comes
                    r.strip.tail = r.more ? h("div.card.more", null, h("div.spinner")) : null
                    r.strip.tailWidth = 120
                    r.strip.fill(items)
                    loaded(r)
                }, function (e) {
                    console.warn("row " + r.def.id + ": " + e)
                    if (rows === mine) { r.strip.fill([]); loaded(r) }
                })
            }, i < 3 ? 0 : 300 + i * 80)
        })
        place()
    }

    /** the end of a row coming near: its next page (tmdb pages overlap a little, so only new titles) */
    function loadMore(r: Row): void {
        if (!r.more || r.busy) return
        r.busy = true
        const mine = rows
        home.row(r.def.id, r.page + 1).then(function (items) {
            if (rows !== mine) return
            r.busy = false
            r.page++
            const have: { [k: string]: boolean } = {}
            r.strip.items.forEach(function (x) { have[x.kind + ":" + x.id] = true })
            const fresh = items.filter(function (x) { return !have[x.kind + ":" + x.id] })
            r.more = items.length > 0 && r.page < home.rowPages
            if (!r.more && r.strip.tail) { if (r.strip.tail.parentNode) r.strip.tail.parentNode.removeChild(r.strip.tail); r.strip.tail = null }
            if (fresh.length) r.strip.append(fresh)
            place()
        }, function () { r.busy = false })
    }

    function loaded(r: Row): void {
        r.done = true
        settle()
        layoutRows()
        place()
    }

    /** until a key moved it the focus is on the first row with titles; later only off one that's empty */
    function settle(): void {
        if (moved && rows[current] && there(rows[current])) return
        for (let i = 0; i < rows.length; i++) {
            if (moved ? !rows[i].strip.items.length : !there(rows[i])) continue
            current = i
            return
        }
    }

    /** the rows kept on the tv change under home (played, added): asked again when it's back on top */
    function refreshLocal(): void {
        const mine = rows
        mine.forEach(function (r) {
            if (!home.isLocal(r.def.id)) return
            home.row(r.def.id).then(function (items) {
                if (rows !== mine) return
                const was = r.strip.current()
                r.strip.fill(items)
                if (was) for (let i = 0; i < items.length; i++) if (items[i].kind === was.kind && items[i].id === was.id) r.strip.at = i
                loaded(r)
            }, function () { /* kept as it was */ })
        })
    }

    // ---- rows

    function there(r: Row): boolean { return r.strip.items.length > 0 || !r.done }

    function layoutRows(): void {
        let y = 0
        for (let i = 0; i < rows.length; i++) {
            const r = rows[i]
            // an empty row (nothing came) takes no room
            if (r.top !== y || !r.el.style.top) r.el.style.top = y + "px"
            r.top = y
            if (there(r)) y += r.h
        }
    }

    const set = function (e: HTMLElement, c: string): void { if (e.className !== c) e.className = c }
    let rowsY = ""

    function place(): void {
        const r = rows[current]
        const y = "translate3d(0," + (rowTitleY - (r ? r.top : 0)) + "px,0)"
        if (y !== rowsY) rowsEl.style.transform = rowsEl.style.webkitTransform = rowsY = y
        // only the rows in and next to the view are drawn at all: each is layers an old tv has to carry
        const reach = look.lowMemory ? 1 : 2
        let near = 0
        for (let i = current; i < rows.length; i++) { show(i, near <= reach); if (there(rows[i])) near++ }
        near = 1
        for (let i = current - 1; i >= 0; i--) { show(i, near <= reach); if (there(rows[i])) near++ }
        const any = rows.some(function (x) { return x.strip.items.length > 0 })
        const settled = rows.every(function (x) { return x.done })
        hint.style.opacity = !focused || !any ? "0" : "1"
        const word = settled && !any ? navigator.onLine === false ? tr("You're offline") : tr("Nothing came: is the TV online?") : ""
        if (emptyEl.textContent !== word) emptyEl.textContent = word
        if (!any && settled && focused) { focused = false; empty() }
        spotlight(r && r.strip.current())
    }

    function show(i: number, near: boolean): void {
        const r = rows[i]
        const d = near && there(r) ? "" : "none"
        if (r.el.style.display !== d) r.el.style.display = d
        set(r.el, "row" + (i < current ? " gone" : i === current && focused ? " on" : ""))
        r.strip.place(focused && i === current, near)
        if (near && r.more && r.strip.items.length && Math.max(r.strip.at, r.strip.first + 6) >= r.strip.items.length - 4) loadMore(r)
    }

    // ---- the hero: the focused title, its details a moment later (moving fast draws and fetches nothing)

    function spotlight(it: tmdb.Item | undefined): void {
        const key = it ? it.kind + ":" + it.id : ""
        if (key === shown) return
        shown = key
        clearTimeout(restTimer)
        clearTimeout(detailTimer)
        clearTimeout(sideTimer)
        if (!it) return
        if (!drawn) { draw(it, key); return }
        // the words fade while the focus moves on and come back with the new title (qml Hero's swap)
        if (!look.lowMemory) set(hero, "hero away")
        restTimer = window.setTimeout(function () { if (shown === key) draw(it, key) }, look.lowMemory ? 260 : 180)
    }

    function draw(it: tmdb.Item, key: string): void {
        drawn = key
        set(hero, "hero")
        setBackdrop(look.backdrop(it.backdrop))
        // the titles either side of it, fetched ahead
        const r = rows[current]
        if (r) ahead([r.strip.items[r.strip.at + 1], r.strip.items[r.strip.at - 1], r.strip.items[r.strip.at + 2], r.strip.items[r.strip.at + 3]])
        const known = tmdb.detailsNow(it.kind, it.id)
        if (known) { fill(it, known, false); return }
        // not here yet: the logo's place waits (a spinner if it takes), the story comes all at once
        name.set(key, it.title, undefined)
        metaLine(meta, it, null)
        side.className = "side"
        overview.textContent = ""
        clear(extra)
        sideShade.update()
        // the list's own words if the rest is slow
        sideTimer = window.setTimeout(function () {
            if (shown !== key) return
            overview.textContent = it.overview
            side.className = "side on fade"
            sideShade.update()
        }, 1500)
        detailTimer = window.setTimeout(function () {
            tmdb.details(it.kind, it.id).then(function (d) {
                if (shown === key) fill(it, d, true)
            }, function () {
                if (shown !== key) return
                name.set(key, it.title, null)
                overview.textContent = it.overview
                side.className = "side on fade"
                sideShade.update()
            })
        }, 150)
    }

    function fill(it: tmdb.Item, d: tmdb.Details, fade: boolean): void {
        clearTimeout(sideTimer)
        name.set(shown, it.title, d.logo)
        metaLine(meta, it, d)
        overview.textContent = it.overview || d.overview
        const cast = d.cast.slice(0, 3).map(function (c) { return c.name }).join(", ")
        clear(extra)
        if (cast) extra.appendChild(h("div", { text: tr("Starring %1", cast) }))
        const facts: string[] = []
        if (d.network) facts.push(d.network)
        if (d.nextAir && d.nextAir.airDate) facts.push(tr("New episode %1", day(d.nextAir.airDate, false)))
        else if (d.status && d.status !== "Released" && d.status !== "Returning Series") facts.push(tr(d.status))
        if (facts.length) extra.appendChild(h("div.network", { text: facts.join("  ·  ") }))
        side.className = "side on" + (fade ? " fade" : "")
        sideShade.update()
    }

    function setBackdrop(url: string | null): void {
        const back = front === backA ? backB : backA
        if (!url) { back.onload = null; front.className = "backdrop"; frost.source(root, null, frost.homeShade); return }
        // back to the one that's up while another was on its way
        if (front.getAttribute("src") === url && front.className === "backdrop on") { back.onload = null; return }
        back.onload = function () {
            back.className = "backdrop on"
            front.className = "backdrop"
            front = back
            frost.source(root, back, frost.homeShade)
        }
        back.src = url
    }

    // back online: the rows that came empty while it was off are asked again
    const backOnline = function (): void {
        if (rows.some(function (r) { return r.done && !r.strip.items.length && !home.isLocal(r.def.id) })) build(page)
        else place()
    }
    window.addEventListener("online", backOnline)
    window.addEventListener("offline", backOnline)

    // ---- keys

    function open(r: Row, it: tmdb.Item): void {
        // up next goes straight into its episode
        if (r.def.id === "upnext") playNext(app, it)
        else app.open(it)
    }

    function options(r: Row, it: tmdb.Item): void {
        titleMenu(app, it, r.strip.box(), r.def.id, refreshLocal)
    }

    function action(a: Action): boolean {
        const r = rows[current]
        if (!r) return false
        moved = true
        if (a === "left" || a === "right") { if (!step(r.strip, a === "left" ? -1 : 1)) return true }
        else if (a === "down") {
            let n = current + 1
            while (n < rows.length && !rows[n].strip.items.length) n++
            if (n >= rows.length) return true
            current = n
        } else if (a === "up") {
            let n = current - 1
            while (n >= 0 && !rows[n].strip.items.length) n--
            if (n < 0) return false
            current = n
        }
        else if (a === "ok") { const it = r.strip.current(); if (it) open(r, it); return true }
        else if (a === "menu") { const it = r.strip.current(); if (it) options(r, it); return true }
        else return false
        place()
        return true
    }

    /** the browser version: a card opens its title (a right click: its options) */
    function point(t: HTMLElement, how: "click" | "menu"): boolean {
        for (let i = 0; i < rows.length; i++) {
            const ci = indexIn(t, rows[i].strip.cards)
            if (ci < 0) continue
            current = i
            focused = moved = true
            rows[i].strip.at = ci
            place()
            const it = rows[i].strip.current()
            if (it) { if (how === "menu") options(rows[i], it); else open(rows[i], it) }
            return true
        }
        return false
    }

    // a scan found new videos: their row
    const off = library.onChange(function () { if (!library.isScanning()) refreshLocal() })
    return {
        el,
        action,
        point,
        load: build,
        enter(): boolean {
            // still loading counts: the focus is there when the first titles come
            if (!rows.some(there)) return false
            focused = true
            place()
            return true
        },
        leave(): void { focused = false; place() },
        shown(): void {
            if (front.className === "backdrop on") frost.source(root, front, frost.homeShade)
            sideShade.update()
            refreshLocal()
        },
        closed(): void {
            off()
            clearTimeout(restTimer); clearTimeout(detailTimer); clearTimeout(sideTimer)
            window.removeEventListener("online", backOnline); window.removeEventListener("offline", backOnline)
        },
    }
}
