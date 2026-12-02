// home: the top nav, the hero (whatever the focus is on) and the rows under it (qml Home, Hero, MediaRow)
import { platform } from "../platform"
import { indexIn } from "./pointer"
import { h, clear } from "./dom"
import { tr } from "../i18n"
import { Action } from "../keys"
import * as look from "./look"
import { metaLine, hhmm } from "./meta"
import { strip, step, Strip } from "./strip"
import * as home from "../data/home"
import * as tmdb from "../data/tmdb"
import * as progress from "../data/progress"
import * as trakt from "../data/trakt"
import * as library from "../data/library"
import { App, Screen } from "./app"
import { icon } from "./icons"
import * as frost from "./frost"
import { textShade, CLOCK_SHADE } from "./textshade"
import { ident, ahead } from "./ident"
import { face, pickerScreen } from "./profiles"
import { inputScreen } from "./input"
import * as profiles from "../data/profiles"
import * as engine from "../data/engine"

// where the focused row's title rests on the 1080 page, and a row's height (qml MediaRow: title,
// the gap the grown card needs, the card, room; the rows 8 apart)
const rowTitleY = 590
const posterRowH = 40 + 40 + 321 + 30 + 8
const wideRowH = 40 + 40 + 317 + 30 + 8

export const posterKind = {
    width: 214, gap: 34,
    art: function (it: tmdb.Item) { return look.poster(it.poster) },
    // part watched: a bar along the bottom of the poster
    lines: function (it: tmdb.Item): HTMLElement[] {
        const p = progress.get(it.kind, it.id)
        if (p && p.finished && it.kind === "movie") return [h("div.pdone", null, icon("check", 26))]
        const share = !p || p.finished ? 0 : p.duration ? p.position / p.duration : p.share || 0
        if (share < 0.02) return []
        const fill = h("div.pfill")
        fill.style.width = Math.min(100, share * 100).toFixed(1) + "%"
        return [h("div.pbar", null, fill)]
    },
}

// continue watching, up next: the backdrop, the title and the episode under it (qml Card landscape)
const wideKind = {
    width: 400, gap: 44, cls: "wide",
    art: function (it: tmdb.Item) { return look.still(it.backdrop) },
    lines: function (it: tmdb.Item): HTMLElement[] {
        const p = progress.get(it.kind, it.id)
        const ep = p && !p.finished && p.season !== undefined && p.episode !== undefined
            ? "S" + p.season + " · E" + p.episode + (p.episodeTitle ? "  " + p.episodeTitle : "") : ""
        const out = posterKind.lines(it)
        out.push(h("div.label", { text: it.title }), h("div.sublabel", { text: ep }))
        return out
    },
}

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

export type { Screen } from "./app"

export function homeScreen(app: App): Screen {
    const tabs = [
        { id: "search", label: "", icon: "search" },
        { id: "home", label: tr("Home") },
        { id: "movies", label: tr("Movies") },
        { id: "shows", label: tr("Shows") },
        { id: "library", label: tr("Library") },
        { id: "settings", label: "", icon: "settings" },
    ]
    const tabEls = tabs.map(function (t) {
        return h("div.tab" + (t.icon ? ".icon." + t.icon : ""), { text: t.label })
    })
    const clock = h("div.clock")
    const pill = h("div.pill", null, ...tabEls)
    // who's watching, top left (qml TopNav's avatar): left from search, ok opens the picker
    const avatar = face(profiles.current(), "avatar")
    let onFace = false
    const nav = h("div.nav", null, avatar, pill, clock)
    const clockShade = textShade(nav, function () { return [clock] }, 0.17, CLOCK_SHADE)
    frost.glass(pill)

    const backA = h("img.backdrop", { alt: "" }) as HTMLImageElement
    const backB = h("img.backdrop", { alt: "" }) as HTMLImageElement
    let front = backA

    const logo = h("img.logo", { alt: "" }) as HTMLImageElement
    const title = h("div.title")
    const sub = h("div.sub")
    const meta = h("div.meta")
    const overview = h("div.overview")
    const extra = h("div.extra")
    const side = h("div.side", null, overview, extra)
    const idbox = h("div.idbox", null, logo, title)
    const hero = h("div.hero", null, h("div.story", null, idbox, sub, meta), side)
    const sideShade = textShade(hero, function () { return [overview, extra] }, 0.32)
    const name = ident(idbox, logo, title)

    const rowsEl = h("div.rows")
    const emptyEl = h("div.homeempty")
    // a phone's browser: no keys, no mouse, a hold brings the options (like the apps say it)
    const finger = platform.os === "browser" && !!window.matchMedia && window.matchMedia("(pointer: coarse)").matches
    const hint = finger ? h("div.hint", null, h("span", { text: tr("Hold an item for options") }))
        : h("div.hint", null, h("span.cap", { text: platform.os === "browser" ? tr("RIGHT CLICK") : "HOLD OK" }), h("span", { text: tr("Options") }))

    const el = h("div.home", null,
        h("div.backdrops", null, backA, backB),
        h("div.shade"),
        hero, rowsEl, emptyEl, hint, nav)

    let rows: Row[] = []
    let current = 0
    let inNav = false
    let tab = 1
    let page = "home"
    let shown = ""
    let detailTimer = 0
    let sideTimer = 0

    // ---- pages: home, movies, shows (each its own rows, built fresh, the first ones asked for first)

    const pages: { [id: string]: () => home.RowDef[] } = { home: home.rows, movies: home.movieRows, shows: home.showRows, library: home.libraryRows }

    function build(all: home.RowDef[]): void {
        // the rows of files on network shares: only where there's an engine to reach them (not a browser)
        const defs = all.filter(function (d) { return engine.onTv() || !/^files/.test(d.id) })
        clear(rowsEl)
        const mine = rows = defs.map(function (def): Row {
            const wide = def.style !== "poster"
            const s = strip<tmdb.Item>(wide ? wideKind : posterKind)
            s.onSlide = function () { place() }
            // grey cards until it comes (qml Skeleton); fill() replaces them
            for (let k = 0; k < 8; k++) s.track.appendChild(h("div.card.skel" + (wide ? ".wide" : ""), null, h("div.art")))
            const rowEl = h("div.row", null, h("div.rowtitle", { text: tr(def.title) }), s.track)
            rowsEl.appendChild(rowEl)
            return { def, el: rowEl, h: wide ? wideRowH : posterRowH, strip: s, done: false, top: 0, page: 1, more: false, busy: false }
        })
        current = 0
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
                    r.strip.fill(items)
                    loaded(r)
                }, function (e) {
                    console.warn("row " + r.def.id + ": " + e)
                    if (rows === mine) loaded(r)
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
            if (!r.more && r.strip.tail) { r.strip.tail.parentNode && r.strip.tail.parentNode.removeChild(r.strip.tail); r.strip.tail = null }
            if (fresh.length) r.strip.append(fresh)
            place()
        }, function () { r.busy = false })
    }

    function loaded(r: Row): void {
        r.done = true
        layoutRows()
        place()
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
                r.done = true
                layoutRows()
                if (!rows[current] || !rows[current].strip.items.length) {
                    let n = 0
                    while (n < rows.length && !rows[n].strip.items.length) n++
                    current = n < rows.length ? n : 0
                }
                place()
            }, function () { /* kept as it was */ })
        })
    }

    function options(r: Row, it: tmdb.Item): void {
        const entries = []
        const kept = progress.inLibrary(it.kind, it.id)
        entries.push({ label: kept ? tr("Remove from My List") : tr("Add to My List"), icon: kept ? "minus" : "plus", run: function () {
            const added = progress.toggleLibrary(it)
            refreshLocal()
            app.toast(added ? tr("Added to My List") : tr("Removed from My List"),
                added ? undefined : function () { progress.toggleLibrary(it); refreshLocal() })
        } })
        if (r.def.id === "continue" || r.def.id === "upnext" || r.def.id === "history") {
            entries.push({ label: tr("Remove from %1", tr(r.def.title)), icon: "minus", run: function () {
                const was = progress.forget(it.kind, it.id)
                refreshLocal()
                app.toast(tr("Removed %1", it.title), was ? function () { progress.restore(was); refreshLocal() } : undefined)
            } })
        }
        if (it.kind === "movie") {
            entries.push({ label: tr("Mark as watched"), icon: "check", run: function () {
                progress.markWatched(it)
                trakt.addHistory({ kind: "movie", tmdb: it.id })
                app.toast(tr("Marked as watched"))
                refreshLocal()
            } })
            entries.push({ label: tr("Sources"), icon: "list", run: function () { app.sources({ item: it }) } })
        }
        entries.push({ label: tr("Details"), icon: "eye", run: function () { app.open(it) } })
        app.menu(it.title, entries)
    }

    function choose(id: string): void {
        if (!pages[id] || id === page) return
        page = id
        build(pages[id]())
    }

    // ---- rows

    function layoutRows(): void {
        let y = 0
        for (let i = 0; i < rows.length; i++) {
            const r = rows[i]
            // an empty row (nothing came) takes no room
            const there = r.strip.items.length > 0 || !r.done
            r.top = y
            r.el.style.top = y + "px"
            r.el.style.display = there ? "" : "none"
            if (there) y += r.h
        }
    }

    function place(): void {
        const r = rows[current]
        rowsEl.style.transform = rowsEl.style.webkitTransform = "translate3d(0," + (rowTitleY - (r ? r.top : 0)) + "px,0)"
        for (let i = 0; i < rows.length; i++) {
            rows[i].el.className = "row" + (i < current ? " gone" : i === current && !inNav ? " on" : "")
            rows[i].strip.place(!inNav && i === current, Math.abs(i - current) <= (look.lowMemory ? 1 : 2))
            const st = rows[i].strip
            if (rows[i].more && st.items.length && Math.max(st.at, st.first + 6) >= st.items.length - 4) loadMore(rows[i])
        }
        for (let t = 0; t < tabEls.length; t++) {
            tabEls[t].className = "tab" + (tabs[t].icon ? " icon " + tabs[t].icon : "") + (t === tab ? " on" : "") + (inNav && !onFace && t === tab ? " lit" : "")
        }
        avatar.className = "face avatar" + (inNav && onFace ? " lit" : "")
        const any = rows.some(function (x) { return x.strip.items.length > 0 })
        const settled = rows.every(function (x) { return x.done })
        hint.style.opacity = inNav || !any ? "0" : "1"
        emptyEl.textContent = settled && !any
            ? page === "library" ? tr("Nothing here yet: hold OK on a title to add it to My List")
            : navigator.onLine === false ? tr("You're offline") : tr("Nothing came: is the TV online?") : ""
        if (!any && settled) inNav = true
        show(r && r.strip.current())
    }

    // ---- the hero: the focused title, its details a moment later (moving fast fetches nothing)

    function show(it: tmdb.Item | undefined): void {
        const key = it ? it.kind + ":" + it.id : ""
        if (key === shown) return
        shown = key
        clearTimeout(detailTimer)
        clearTimeout(sideTimer)
        if (!it) return
        setBackdrop(look.backdrop(it.backdrop))
        sub.textContent = ""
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
        // moving fast fetches nothing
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
        }, 350)
    }

    function fill(it: tmdb.Item, d: tmdb.Details, fade: boolean): void {
        clearTimeout(sideTimer)
        name.set(shown, it.title, d.logo)
        metaLine(meta, it, d)
        overview.textContent = it.overview || d.overview
        const cast = d.cast.slice(0, 3).map(function (c) { return c.name }).join(", ")
        clear(extra)
        if (cast) extra.appendChild(h("div", { text: tr("Starring %1", cast) }))
        if (d.network) extra.appendChild(h("div.network", { text: d.network }))
        side.className = "side on" + (fade ? " fade" : "")
        sideShade.update()
    }

    function setBackdrop(url: string | null): void {
        const back = front === backA ? backB : backA
        if (!url) { front.className = "backdrop"; frost.source(el, null, frost.homeShade); return }
        back.onload = function () {
            back.className = "backdrop on"
            front.className = "backdrop"
            front = back
            frost.source(el, back, frost.homeShade)
        }
        back.src = url
    }

    // ---- the clock

    function tick(): void { clock.textContent = hhmm(new Date()); clockShade.update() }
    tick()
    const ticker = setInterval(tick, 15000)
    // back online: the rows that came empty while it was off are asked again
    const backOnline = function (): void {
        if (rows.some(function (r) { return r.done && !r.strip.items.length && !home.isLocal(r.def.id) })) build(pages[page]())
        else place()
    }
    window.addEventListener("online", backOnline)
    window.addEventListener("offline", backOnline)

    // ---- keys

    function openPicker(): void {
        app.push(pickerScreen(function (p) {
            if (p.id === profiles.current().id) { app.pop(); return }
            profiles.use(p.id)
            location.reload()
        }, {
            add: function () {
                app.push(inputScreen(tr("Add a profile"), tr("A name"), "", function (v) {
                    if (!v) return
                    profiles.use(profiles.add(v).id)
                    location.reload()
                }, app.pop), false)
            },
            close: app.pop,
        }), true)
    }

    function action(a: Action): boolean {
        if (inNav && onFace) {
            if (a === "right") onFace = false
            else if (a === "ok") { openPicker(); return true }
            else if (a === "down") { onFace = false; if (rows.some(function (r) { return r.strip.items.length > 0 })) inNav = false }
            else return a !== "back"
            place()
            return true
        }
        if (inNav) {
            if (a === "left" && tab === 0) onFace = true
            else if (a === "left" && tab > 0) { tab--; choose(tabs[tab].id) }
            else if (a === "right" && tab < tabs.length - 1) { tab++; choose(tabs[tab].id) }
            else if ((a === "down" || a === "ok") && !pages[tabs[tab].id]) app.page(tabs[tab].id)
            else if (a === "down" || a === "ok") { if (rows.some(function (r) { return r.strip.items.length > 0 })) inNav = false }
            else return a !== "back"
            place()
            return true
        }
        const r = rows[current]
        if (!r) return false
        if (a === "left" || a === "right") step(r.strip, a === "left" ? -1 : 1)
        else if (a === "down") { let n = current + 1; while (n < rows.length && !rows[n].strip.items.length) n++; if (n < rows.length) current = n }
        else if (a === "up") { let n = current - 1; while (n >= 0 && !rows[n].strip.items.length) n--; if (n >= 0) current = n; else inNav = true }
        else if (a === "ok") { const it = r.strip.current(); if (it) app.open(it); return true }
        else if (a === "menu") { const it = r.strip.current(); if (it) options(r, it); return true }
        else if (a === "back" && (current > 0 || r.strip.at > 0)) { current = 0; rows.forEach(function (x) { x.strip.at = 0 }) }
        else return false
        place()
        return true
    }

    /** the browser version: a tab opens its page, a card opens its title (a right click: its options) */
    function point(t: HTMLElement, how: "click" | "menu"): boolean {
        if (avatar.contains(t)) { openPicker(); return true }
        const ti = indexIn(t, tabEls)
        if (ti >= 0) {
            tab = ti
            if (!pages[tabs[ti].id]) { app.page(tabs[ti].id); return true }
            choose(tabs[ti].id)
            inNav = !rows.some(function (r) { return r.strip.items.length > 0 })
            place()
            return true
        }
        for (let i = 0; i < rows.length; i++) {
            const ci = indexIn(t, rows[i].strip.cards)
            if (ci < 0) continue
            current = i
            inNav = false
            rows[i].strip.at = ci
            place()
            const it = rows[i].strip.current()
            if (it) { if (how === "menu") options(rows[i], it); else app.open(it) }
            return true
        }
        return false
    }

    build(home.rows())
    // a scan found new videos: their row
    library.onChange(function () { if (!library.isScanning()) refreshLocal() })
    return {
        el,
        action,
        point,
        shown(): void { tick(); sideShade.update(); refreshLocal() },
        closed(): void { clearInterval(ticker); clearTimeout(detailTimer); clearTimeout(sideTimer); window.removeEventListener("online", backOnline); window.removeEventListener("offline", backOnline) },
    }
}
