// the shell (qml Main's pages): the bar stays, search, home, movies, shows, library and settings change under it
import { h } from "./dom"
import { tr } from "../i18n"
import { Action } from "../keys"
import * as look from "./look"
import * as frost from "./frost"
import { App, Page, Screen } from "./app"
import { navBar } from "./nav"
import { rowsPage, RowsPage } from "./rows"
import { searchPage } from "./search"
import { settingsPage } from "./settings"
import { libraryPage } from "./librarypage"
import { pickerScreen } from "./profiles"
import { inputScreen } from "./input"
import * as profiles from "../data/profiles"

export interface Shell extends Screen {
    /** to one of the bar's pages, the focus in it */
    go(id: string): void
}

const isRows = function (id: string): boolean { return id === "home" || id === "movies" || id === "shows" }

export function homeScreen(app: App): Shell {
    const nav = navBar()
    const host = h("div.pages")
    const el = h("div.shell", null, host, nav.el)
    let tab = nav.tabs.indexOf("home")
    // what's under the bar, and what the bar is on: running along it builds nothing until it rests
    let on = ""
    let inNav = false
    let onFace = false
    let turn = 0

    const rows: RowsPage = rowsPage(app, el, function () { inNav = true; draw() })
    host.appendChild(rows.el)
    // the other pages stay once built; in low memory mode the one left is gone
    const kept: { [id: string]: Page } = {}

    function make(id: string): Page {
        return id === "search" ? searchPage(app) : id === "settings" ? settingsPage(app) : libraryPage(app)
    }

    function page(): Page { return isRows(on) ? rows : kept[on] }

    function open(id: string): void {
        clearTimeout(turn)
        if (id === on) return
        const was = on
        on = id
        if (isRows(id)) {
            rows.el.style.display = ""
            rows.load(id)
            if (was && !isRows(was) && rows.shown) rows.shown()
        } else {
            rows.el.style.display = "none"
            if (rows.covered) rows.covered()
            frost.source(el, null, frost.homeShade)
            if (!kept[id]) { kept[id] = make(id); host.appendChild(kept[id].el) }
            else { kept[id].el.style.display = ""; const again = kept[id].shown; if (again) again() }
        }
        if (was && !isRows(was)) {
            const p = kept[was]
            if (look.lowMemory) {
                delete kept[was]
                host.removeChild(p.el)
                if (p.closed) p.closed()
            } else p.el.style.display = "none"
        }
    }

    function draw(): void { nav.show(onFace ? -1 : tab, inNav) }

    function enter(): void {
        open(nav.tabs[tab])
        if (page().enter()) inNav = false
        draw()
    }

    function toNav(): void {
        inNav = true
        page().leave()
        draw()
    }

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

    /** the tab beside it, the focus where it was: up in the bar or in the page */
    function turnTab(d: number): void {
        const n = Math.max(0, Math.min(nav.tabs.length - 1, tab + d))
        if (n === tab && !onFace) return
        if (!inNav) page().leave()
        tab = n
        onFace = false
        if (inNav) { draw(); open(nav.tabs[tab]) } else enter()
    }

    function navAction(a: Action): boolean {
        if (a === "left") {
            if (tab > 0) tab--
            else onFace = true
        } else if (a === "right") {
            if (onFace) onFace = false
            else if (tab < nav.tabs.length - 1) tab++
        } else if (a === "ok" && onFace) { openPicker(); return true }
        else if (a === "ok" || a === "down") { onFace = false; enter(); return true }
        else if (a === "back" && (onFace || nav.tabs[tab] !== "home")) { onFace = false; tab = nav.tabs.indexOf("home") }
        else return a !== "back"
        draw()
        clearTimeout(turn)
        if (!onFace) turn = window.setTimeout(function () { open(nav.tabs[tab]) }, look.lowMemory ? 260 : 140)
        return true
    }

    const ticker = setInterval(nav.tick, 15000)
    nav.tick()
    open("home")
    // the focus is in the rows from the start, before any has come
    rows.enter()
    draw()

    return {
        el,
        go(id: string): void {
            const i = nav.tabs.indexOf(id)
            if (i < 0) return
            tab = i
            onFace = false
            enter()
        },
        action(a: Action): boolean {
            if (a === "rewind" || a === "forward") { turnTab(a === "rewind" ? -1 : 1); return true }
            if (inNav) return navAction(a)
            if (page().action(a)) return true
            if (a !== "up" && a !== "back") return false
            toNav()
            return true
        },
        point(t: HTMLElement, how: "click" | "menu"): boolean | "back" {
            const i = nav.hit(t)
            if (i === -1) { openPicker(); return true }
            if (i !== null) {
                page().leave()
                tab = i
                onFace = false
                inNav = true
                enter()
                return true
            }
            const p = page()
            const done = p.point ? p.point(t, how) : false
            if (done && inNav && done !== "back") { inNav = false; onFace = false; draw() }
            return done
        },
        text(s: string): boolean {
            const p = page()
            if (!p.text || !p.text(s)) return false
            if (inNav) { inNav = false; onFace = false; draw() }
            return true
        },
        shown(): void { nav.tick(); const p = page(); if (p.shown) p.shown() },
        covered(): void { const p = page(); if (p.covered) p.covered() },
        closed(): void { clearInterval(ticker) },
    }
}
