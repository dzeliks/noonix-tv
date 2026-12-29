// while nothing is picked the hero goes through popular titles by itself (qml Home): their list, the clock, and
// what's under the title for it: the details button and the dots, the current one filling until the next one comes
import { h, clear } from "./dom"
import { tr } from "../i18n"
import { icon } from "./icons"
import * as look from "./look"
import * as frost from "./frost"
import * as home from "../data/home"
import * as tmdb from "../data/tmdb"
import { preload } from "./ident"

const titleMs = 11000
// a slow line gets this much more before the next one comes anyway
const lateMs = 5000
// an automatic change reads after this: a press sooner still means the title before
const readMs = 1080

export interface Roam {
    el: HTMLElement
    button: HTMLElement
    /** it runs the hero now */
    on: boolean
    /** the last change was by hand: no slow fade */
    byHand: boolean
    /** the title it shows, null while it doesn't run */
    item(): tmdb.Item | null
    /** what someone pressing now has read */
    read(): tmdb.Item | null
    /** another page: its own titles */
    page(id: string): void
    /** nobody is choosing: it starts after `wait` ms */
    idle(yes: boolean, wait: number): void
    /** the clock stands (the page covered, the mouse on the button) */
    hold(yes: boolean): void
    /** left and right on the button */
    turn(dir: number): void
    stop(): void
}

/** focused: the title picked in the rows; changed: the hero has another title to show */
export function roam(focused: () => tmdb.Item | null, changed: () => void): Roam {
    const button = h("div.gbutton", null, icon("info", 26), h("span", { text: tr("Details") }))
    frost.glass(button)
    const dots = h("div.rdots")
    const el = h("div.roam", null, button, dots)

    let id = ""
    let mix: tmdb.Item[] = []
    let asking = false
    let at = 0
    let seen = false
    let want = false
    let due = false
    let held = false
    let before: tmdb.Item | null = null
    let since = 0
    let ready = ""
    let startTimer = 0
    let clockTimer = 0
    let left = titleMs
    let began = 0

    const key = function (it: tmdb.Item): string { return it.kind + ":" + it.id }
    const next = function (): tmdb.Item { return mix[(at + 1) % mix.length] }

    const r: Roam = {
        el, button, on: false, byHand: false,
        item(): tmdb.Item | null { return r.on ? mix[at] : null },
        read(): tmdb.Item | null {
            if (r.on && !r.byHand && before && Date.now() - since < readMs) return before
            return r.item() || focused()
        },
        page(page: string): void {
            r.stop()
            id = page
            mix = []
            seen = false
            at = 0
            draw()
        },
        idle(yes: boolean, wait: number): void {
            if (yes === want) return
            want = yes
            due = false
            clearTimeout(startTimer)
            if (yes) {
                ask()
                startTimer = window.setTimeout(function () { due = true; start() }, wait)
            } else if (r.on) { off(); changed() }
        },
        hold(yes: boolean): void {
            if (yes === held) return
            held = yes
            if (yes) pause(); else run()
        },
        turn(dir: number): void {
            if (!mix.length) return
            clearTimeout(startTimer)
            go(r.on ? at + dir : at, true)
        },
        stop(): void {
            clearTimeout(startTimer)
            want = due = false
            off()
        },
    }

    function ask(): void {
        if (mix.length || asking) return
        const page = id
        asking = true
        home.mix(page, look.lowMemory ? 2 : 3).then(function (list) {
            asking = false
            if (page !== id) { if (want) ask(); return }
            mix = list
            draw()
            start()
        })
    }

    function start(): void {
        if (r.on || !want || !due || !mix.length) return
        go(seen ? at + 1 : at, false)
    }

    function off(): void {
        pause()
        r.on = false
        draw()
    }

    function go(i: number, hand: boolean): void {
        pause()
        before = r.item() || focused()
        since = Date.now()
        at = (i + mix.length) % mix.length
        r.on = seen = true
        r.byHand = hand
        left = titleMs
        draw()
        changed()
        prepare()
        run()
    }

    /** the next one whole before its turn: its details, logo and picture */
    function prepare(): void {
        ready = ""
        if (mix.length < 2) return
        const it = next(), k = key(it)
        const done = function (): void { if (k === key(next())) ready = k }
        tmdb.details(it.kind, it.id).then(function (d) {
            const urls = [d.logo, look.backdrop(it.backdrop)].filter(function (u): u is string { return !!u })
            let n = urls.length
            if (!n) done()
            urls.forEach(function (u) { preload(u, function () { if (--n === 0) done() }) })
        }, done)
    }

    // ---- the clock: one timer, the dot fills by a transition the compositor runs by itself

    function run(): void {
        if (!r.on || held || clockTimer || mix.length < 2) return
        began = Date.now()
        fill(Math.max(0, left))
        clockTimer = window.setTimeout(over, Math.max(0, left))
    }

    function pause(): void {
        if (!clockTimer) return
        clearTimeout(clockTimer)
        clockTimer = 0
        left -= Date.now() - began
        fill(0)
    }

    function over(): void {
        clockTimer = 0
        if (ready === key(next()) || Date.now() - began >= left + lateMs) { go(at + 1, false); return }
        clockTimer = window.setTimeout(over, 200)
    }

    function move(e: HTMLElement, share: number, ms: number): void {
        e.style.transition = e.style.webkitTransition = ms ? "transform " + ms + "ms linear" : "none"
        e.style.transform = e.style.webkitTransform = "translate3d(" + (share - 1) * 100 + "%,0,0)"
    }

    /** from where it is to full in ms; 0: it stays there */
    function fill(ms: number): void {
        const dot = dots.children[at % 5]
        const bar = dot && dot.firstChild as HTMLElement
        if (!bar) return
        move(bar, Math.max(0.14, Math.min(1, 1 - left / titleMs)), 0)
        if (!ms) return
        void bar.offsetWidth
        move(bar, 1, ms)
    }

    function draw(): void {
        const n = Math.min(5, mix.length)
        if (dots.children.length !== n) {
            clear(dots)
            for (let i = 0; i < n; i++) dots.appendChild(h("div.rdot", null, h("i")))
        }
        for (let i = 0; i < n; i++) {
            const c = i === at % 5 ? "rdot on" : "rdot"
            if (dots.children[i].className !== c) dots.children[i].className = c
        }
        const c = r.on && n > 1 ? "rdots on" : "rdots"
        if (dots.className !== c) dots.className = c
    }

    return r
}
