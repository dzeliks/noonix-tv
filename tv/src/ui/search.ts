// search (qml Search): results on the left in two rows, shows then movies; on the right what's typed, the suggestions
// and the keyboard under them
import { indexIn } from "./pointer"
import { h, clear } from "./dom"
import { tr } from "../i18n"
import { Action } from "../keys"
import { icon } from "./icons"
import { emptyEl } from "./empty"
import { keyboard, keyboardHeight } from "./keyboard"
import { strip, step, Strip, StripKind } from "./strip"
import { posterKind } from "./cards"
import { titleMenu, playNext } from "./titlemenu"
import { App, Page } from "./app"
import * as tmdb from "../data/tmdb"

type Zone = "keys" | "suggestions" | "rows"

const columnW = 575
const areaW = 1920 - 96 - columnW - 56
const kind: StripKind<tmdb.Item> = { width: 214, gap: 34, tall: 321, room: areaW - 96, name: posterKind.name, art: posterKind.art, lines: posterKind.lines }
// under the bar, a row's title to the next one's (qml: 30 between them)
const rowPitch = 457
const most = 6

export function searchPage(app: App): Page {
    let query = ""
    let zone: Zone = "keys"
    let focused = false
    let suggestions: string[] = []
    let sugAt = 0
    let rowAt = 0
    let alive = true

    const text = h("span.text")
    const field = h("div.field.lens", null, icon("search", 26), text, h("span.caret"))
    const kb = keyboard(columnW, tr("search"), function (s) { setQuery(query + s) }, function (name) {
        if (name === "backspace") setQuery(query.slice(0, -1))
        else if (name === "clear") setQuery("")
        else if (name === "enter" && any()) { zone = "rows"; place() }
    })
    kb.el.style.top = 1036 - keyboardHeight(columnW) + "px"
    const sugTitle = h("div.sugtitle", { text: tr("Suggestions") })
    const sugEl = h("div.suggestions")
    const column = h("div.column", null, field, sugTitle, sugEl, kb.el)

    const rows: Strip<tmdb.Item>[] = [strip(kind), strip(kind)]
    rows.forEach(function (r) { r.onSlide = function () { place() } })
    const titles = [h("div.rowtitle"), h("div.rowtitle")]
    // the rows run out softly under the column (style.css)
    const rowEls = rows.map(function (r, i) { return h("div.srow", null, titles[i], r.el) })
    const empty = h("div.sempty")
    const area = h("div.area", null, rowEls[0], rowEls[1], empty)
    const el = h("div.searchpage.wall", null, area, column)

    function any(): boolean { return rows.some(function (r) { return r.items.length > 0 }) }

    // ---- what's typed: suggestions and results a moment later

    let request = 0
    let timer = 0
    function setQuery(q: string): void {
        query = q
        text.textContent = q || tr("Movies and shows")
        const cls = "field lens" + (q ? "" : " placeholder")
        if (field.className !== cls) field.className = cls
        clearTimeout(timer)
        const mine = ++request
        if (q.trim().length < 2) {
            showPopular()
            place()
            return
        }
        if (navigator.onLine === false) { offline(); return }
        timer = window.setTimeout(function () {
            if (!any()) greyRows(tr("Shows"), tr("Movies"))
            tmdb.suggest(q).then(function (list) { if (alive && mine === request) suggest(list) }, function () { /* the last ones stay */ })
            tmdb.search(q).then(function (items) {
                if (!alive || mine !== request) return
                fill(items.filter(function (x) { return x.kind === "show" }), items.filter(function (x) { return x.kind === "movie" }), false)
                if (!items.length) say("search", tr("No results for “%1”", q.trim()), tr("Check the spelling, or try the original title"))
            }, function (e) {
                console.warn("search: " + e)
                if (!alive || mine !== request) return
                if (navigator.onLine === false) offline(); else if (skeletons) fill([], [], false)
            })
        }, 320)
    }

    function suggest(list: string[]): void {
        const now = list.slice(0, most)
        if (now.join("\n") === suggestions.join("\n")) return
        suggestions = now
        clear(sugEl)
        now.forEach(function (s) { sugEl.appendChild(h("div.suggestion", { text: s })) })
        sugTitle.style.display = now.length ? "" : "none"
        sugAt = Math.min(sugAt, Math.max(0, now.length - 1))
        if (zone === "suggestions" && !now.length) zone = "keys"
        place()
    }

    function say(sym: string, title: string, detail: string): void {
        clear(empty)
        if (title) empty.appendChild(emptyEl(sym, title, detail))
    }

    /** no network: that, not "no results"; it picks up again once the tv is back online */
    function offline(): void {
        fill([], [], false)
        say("wifioff", tr("You're offline"), tr("Search needs the internet. It picks up again once you're back online."))
    }
    const backOnline = function (): void { if (alive) setQuery(query) }
    window.addEventListener("online", backOnline)
    window.addEventListener("offline", backOnline)

    let popular: { shows: tmdb.Item[]; movies: tmdb.Item[] } | null = null
    let popularShown = false
    function showPopular(): void {
        if (popular) { if (!popularShown) fill(popular.shows, popular.movies, true); suggest(popular.shows.map(function (x) { return x.title })); return }
        if (navigator.onLine === false) { offline(); return }
        greyRows(tr("Popular Shows"), tr("Popular Movies"))
        const mine = request
        Promise.all([tmdb.popular("show"), tmdb.popular("movie")]).then(function (v) {
            popular = { shows: v[0], movies: v[1] }
            if (alive && mine === request) showPopular()
        }, function (e) {
            console.warn("popular: " + e)
            if (alive && mine === request) { if (navigator.onLine === false) offline(); else fill([], [], true) }
        })
    }
    let skeletons = false
    /** grey cards until the titles come (qml Skeleton) */
    function greyRows(shows: string, movies: string): void {
        say("", "", "")
        titles[0].textContent = shows
        titles[1].textContent = movies
        rows.forEach(function (r) { r.skeleton(5) })
        skeletons = true
        place()
    }

    function fill(shows: tmdb.Item[], movies: tmdb.Item[], pop: boolean): void {
        popularShown = pop
        skeletons = false
        say("", "", "")
        rows[0].at = rows[1].at = 0
        rows[0].fill(shows)
        rows[1].fill(movies)
        titles[0].textContent = pop ? tr("Popular Shows") : tr("Shows")
        titles[1].textContent = pop ? tr("Popular Movies") : tr("Movies")
        if (!rows[rowAt].items.length) rowAt = rows[0].items.length ? 0 : 1
        if (zone === "rows" && !rows[rowAt].items.length) zone = "keys"
        place()
    }

    // ---- drawing

    function place(): void {
        kb.setActive(focused && zone === "keys")
        for (let i = 0; i < sugEl.childNodes.length; i++) {
            const e = sugEl.childNodes[i] as HTMLElement
            const c = "suggestion" + (focused && zone === "suggestions" && i === sugAt ? " lit" : "")
            if (e.className !== c) e.className = c
        }
        let y = 0
        for (let i = 0; i < rows.length; i++) {
            const has = rows[i].items.length > 0 || skeletons
            const lit = focused && zone === "rows" && i === rowAt
            rowEls[i].style.display = has ? "" : "none"
            rowEls[i].style.top = y + "px"
            rowEls[i].className = "srow" + (lit ? " on" : "")
            if (has) y += rowPitch
            rows[i].place(lit, true)
        }
    }

    // ---- keys

    function action(a: Action): boolean {
        if (zone === "keys") {
            if (kb.action(a)) return true
            if (a === "left" && rows[rowAt].items.length) zone = "rows"
            else if (a === "up" && suggestions.length) { zone = "suggestions"; sugAt = suggestions.length - 1 }
            else return a !== "back" && a !== "up"
        } else if (zone === "suggestions") {
            if (a === "up") { if (sugAt > 0) sugAt--; else return false }
            else if (a === "down") { if (sugAt < suggestions.length - 1) sugAt++; else zone = "keys" }
            else if (a === "left" && rows[rowAt].items.length) zone = "rows"
            else if (a === "ok") { const s = suggestions[sugAt]; zone = "keys"; setQuery(s); return true }
            else if (a === "back") zone = "keys"
            else return true
        } else {
            const r = rows[rowAt]
            if (a === "left") step(r, -1)
            else if (a === "right") { if (!step(r, 1)) zone = "keys" }
            else if (a === "up" && rowAt === 1 && rows[0].items.length) rowAt = 0
            else if (a === "up") return false
            else if (a === "down" && rowAt === 0 && rows[1].items.length) rowAt = 1
            else if (a === "ok") { const it = r.current(); if (it) app.open(it); return true }
            else if (a === "playpause" || a === "play") { const it = r.current(); if (it) playNext(app, it); return true }
            else if (a === "menu") { const it = r.current(); if (it) titleMenu(app, it, r.box(), "", redraw); return true }
            // back to typing
            else if (a === "back") zone = "keys"
            else return true
        }
        place()
        return true
    }

    /** the cards again (a progress bar gone, a check come) */
    function redraw(): void {
        rows.forEach(function (r) { r.fill(r.items) })
        place()
    }

    // the browser version: clicks, and typing on a real keyboard (enter goes to the results once something's typed)
    let typedHere = false
    function point(t: HTMLElement, how: "click" | "menu"): boolean {
        focused = true
        if (kb.point(t)) { zone = "keys"; place(); return true }
        const si = indexIn(t, sugEl.childNodes)
        if (si >= 0) { zone = "suggestions"; sugAt = si; return action("ok") }
        for (let r = 0; r < rows.length; r++) {
            const ci = indexIn(t, rows[r].cards)
            if (ci < 0) continue
            zone = "rows"; rowAt = r; rows[r].at = ci; place()
            action(how === "click" ? "ok" : "menu")
            return true
        }
        if (field.contains(t)) { zone = "keys"; place(); return true }
        return false
    }
    function typed(s: string): boolean {
        if (s === "\n") {
            if (!typedHere || !any()) return false
            zone = "rows"; place(); return true
        }
        typedHere = focused = true
        zone = "keys"
        if (s === "\b") setQuery(query.slice(0, -1)); else setQuery(query + s)
        return true
    }

    sugTitle.style.display = "none"
    setQuery("")
    return {
        el, action, point, text: typed,
        enter(): boolean { focused = true; zone = "keys"; place(); return true },
        leave(): void { focused = false; place() },
        shown: redraw,
        closed(): void {
            alive = false
            clearTimeout(timer)
            window.removeEventListener("online", backOnline)
            window.removeEventListener("offline", backOnline)
        },
    }
}
