// a title's name on the hero and the title page: its logo when it has one, else the name. never the
// name first and then the logo over it: a slow logo keeps a small spinner in its place, then fades
// in. the titles next to the focus are fetched ahead, so moving along a row mostly finds them ready
import { h } from "./dom"
import * as tmdb from "../data/tmdb"
import * as look from "./look"

const ready: { [url: string]: boolean } = {}
const failed: { [url: string]: boolean } = {}
const waiting: { [url: string]: ((ok: boolean) => void)[] } = {}

/** the logo in the browser's cache: true once it can draw at once */
export function preload(url: string, done?: (ok: boolean) => void): void {
    if (ready[url] || failed[url]) { if (done) done(!!ready[url]); return }
    if (waiting[url]) { if (done) waiting[url].push(done); return }
    waiting[url] = done ? [done] : []
    const img = new Image()
    const end = function (ok: boolean): void {
        if (ok) ready[url] = true
        else failed[url] = true
        const l = waiting[url] || []
        delete waiting[url]
        l.forEach(function (f) { f(ok) })
    }
    img.onload = function () { end(true) }
    img.onerror = function () { end(false) }
    img.src = url
}

// ---- ahead: the details and logos of the titles around the focus, one at a time

let queue: tmdb.Item[] = []
let busy = false

export function ahead(items: tmdb.Item[]): void {
    queue = items.filter(function (it) { return !!it && (it.kind === "movie" || it.kind === "show") }).slice(0, look.lowMemory ? 2 : 4)
    pump()
}

function pump(): void {
    if (busy) return
    const it = queue.shift()
    if (!it) return
    const known = tmdb.detailsNow(it.kind, it.id)
    if (known) {
        if (known.logo && !ready[known.logo]) { busy = true; preload(known.logo, function () { busy = false; pump() }) }
        else pump()
        return
    }
    busy = true
    tmdb.details(it.kind, it.id).then(function (d) {
        if (d.logo) preload(d.logo, function () { busy = false; pump() })
        else { busy = false; pump() }
    }, function () { busy = false; pump() })
}

// ---- the identity box

export interface Ident {
    /** a new title: its name, and its logo (undefined: not known yet, null: it has none) */
    set(key: string, title: string, logo: string | null | undefined): void
}

export function ident(box: HTMLElement, logo: HTMLImageElement, title: HTMLElement): Ident {
    const spin = h("div.ispin", null, h("div.spinner"))
    box.appendChild(spin)
    let current = ""
    let spinTimer = 0
    let giveUp = 0
    function state(s: "wait" | "logo" | "name", fade: boolean): void {
        clearTimeout(spinTimer)
        clearTimeout(giveUp)
        box.classList.toggle("fade", fade)
        box.classList.toggle("wait", s === "wait")
        logo.style.display = s === "logo" ? "block" : "none"
        title.style.display = s === "name" ? "" : "none"
        box.classList.remove("shown")
        spin.className = "ispin"
        if (s === "wait") {
            // a moment before the spinner: a quick answer never shows one
            spinTimer = window.setTimeout(function () { spin.className = "ispin on" }, 300)
            return
        }
        if (!fade) { box.classList.add("shown"); return }
        // the fade in starts from 0 on the next frame
        void box.offsetWidth
        box.classList.add("shown")
    }
    return {
        set(key: string, name: string, url: string | null | undefined): void {
            const fresh = key !== current
            current = key
            title.textContent = name
            title.classList.toggle("long", name.length > 22)
            if (url === undefined) { if (fresh) state("wait", false); return }
            if (url === null) { state("name", !fresh); return }
            if (ready[url]) {
                if (logo.getAttribute("src") !== url) logo.src = url
                state("logo", !fresh && !box.classList.contains("shown"))
                return
            }
            if (fresh || box.classList.contains("shown")) state("wait", false)
            // a logo that never comes: the name after a while
            giveUp = window.setTimeout(function () { if (current === key) state("name", true) }, 3000)
            preload(url, function (ok) {
                if (current !== key) return
                if (!ok) { state("name", true); return }
                logo.src = url
                state("logo", true)
            })
        },
    }
}
