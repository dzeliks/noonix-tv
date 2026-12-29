// the options menu at a card (ok held), one of a few in the middle (qml Choices), and short notes top right (qml Toast)
import { indexIn } from "./pointer"
import { h, clear } from "./dom"
import { padCap } from "./hints"
import { tr } from "../i18n"
import { platform } from "../platform"
import { Action } from "../keys"
import { icon } from "./icons"
import * as frost from "./frost"
import { Box, MenuEntry, MenuAt, Screen } from "./app"

// a menu at a card: its row, the title and the padding, how far it stays from the card and the screen's edge
const rowH = 84
const around = 64 + 16 * 2
const gap = 20
const edge = 24

/** over the card, else under it, else beside it */
export function cardSpot(c: Box, w: number, tall: number): { x: number; y: number } {
    const x = Math.max(edge, Math.min(1920 - edge - w, c.x - 16))
    if (c.y - gap - tall >= edge) return { x: x, y: c.y - gap - tall }
    if (c.y + c.h + gap + tall <= 1080 - edge) return { x: x, y: c.y + c.h + gap }
    const right = c.x + c.w + gap
    return { x: right + w <= 1920 - edge ? right : Math.max(edge, c.x - gap - w), y: Math.max(edge, Math.min(1080 - edge - tall, c.y)) }
}

export function menuScreen(title: string, entries: MenuEntry[], close: () => void, place?: MenuAt, card?: Box): Screen {
    let at = 0
    // the icon column only when one of them has an icon (a check)
    const icons = entries.some(function (e) { return !!e.icon })
    const texts: HTMLElement[] = []
    const rows = entries.map(function (e) {
        const t = h("div.mtext", null, h("span", { text: e.label }))
        texts.push(t)
        // at a card and in the middle the check is on the right (qml Toggle's value)
        if (!place) return h("div.mrow", null, t, e.icon ? icon(e.icon, 30) : null)
        return icons ? h("div.mrow", null, e.icon ? icon(e.icon, 30) : h("span.ico.blank"), t) : h("div.mrow", null, t)
    })
    const track = h("div.mtrack", null, ...rows)
    const box = h("div.mbox", null, h("div.mtitle", { text: title }), h("div.mlist", null, track))
    const el = h("div.menu" + (place ? ".at" : card ? ".card" : ".mid"), null, box)
    if (place) { box.style.left = place.left + "px"; box.style.bottom = place.bottom + "px" }
    if (card && !place) {
        const w = Math.max(440, card.w + 32), spot = cardSpot(card, w, around + rowH * rows.length)
        box.style.width = w + "px"
        box.style.left = spot.x + "px"
        box.style.top = spot.y + "px"
    }
    frost.glass(box)
    // a long one scrolls: the lit row stays a couple in from the edges
    const shown = 9
    if (rows.length > shown) box.className += " long"
    // the lit row's text, too long for the box, runs to its end and back (qml Marquee)
    let run = 0
    function marquee(): void {
        const mine = ++run
        texts.forEach(function (t) {
            t.className = "mtext"
            const sp = t.firstChild as HTMLElement
            sp.style.webkitTransition = sp.style.transition = "none"
            sp.style.webkitTransform = sp.style.transform = ""
        })
        const t = texts[at]
        if (!t) return
        const sp = t.firstChild as HTMLElement
        const go = function (): void {
            if (mine !== run || !el.parentNode) return
            t.className = "mtext run"
            const over = sp.offsetWidth - t.clientWidth
            if (over <= 0) { t.className = "mtext"; return }
            const secs = Math.max(1.5, over / 80)
            sp.style.webkitTransition = sp.style.transition = "-webkit-transform " + secs + "s linear, transform " + secs + "s linear"
            sp.style.webkitTransform = sp.style.transform = "translate3d(" + (-over) + "px,0,0)"
            setTimeout(function () {
                if (mine !== run) return
                sp.style.webkitTransition = sp.style.transition = "none"
                sp.style.webkitTransform = sp.style.transform = ""
                setTimeout(go, 1200)
            }, secs * 1000 + 1500)
        }
        setTimeout(go, 1000)
    }
    function light(): void {
        for (let i = 0; i < rows.length; i++) {
            const c = "mrow" + (i === at ? " lit" : "")
            if (rows[i].className !== c) rows[i].className = c
        }
        marquee()
        const first = Math.max(0, Math.min(at - 4, rows.length - shown))
        track.style.transform = track.style.webkitTransform = "translate3d(0," + (-first * rowH) + "px,0)"
    }
    light()
    return {
        el,
        point(t: HTMLElement): boolean | "back" {
            const i = indexIn(t, rows)
            if (i < 0) return box.contains(t) ? true : "back"
            at = i
            const e = entries[at]; run++; close(); e.run()
            return true
        },
        action(a: Action): boolean {
            if (a === "up" && at > 0) at--
            else if (a === "down" && at < rows.length - 1) at++
            else if (a === "ok") { const e = entries[at]; run++; close(); e.run(); return true }
            else if (a === "back" || a === "menu") { run++; close(); return true }
            light()
            return true
        },
    }
}

let toastEl: HTMLElement | null = null
let toastTimer = 0

/** undo: it says how to take it back (a click on it in the browser runs it) */
export function toast(stage: HTMLElement, text: string, ms: number, undo?: () => void): void {
    if (!toastEl) {
        toastEl = h("div.toast")
        stage.appendChild(toastEl)
    }
    const t = toastEl
    clear(t)
    t.appendChild(h("span.ttext", { text: text }))
    if (undo) {
        const way = h("span.undo", null, padCap("menu"), platform.os === "browser" ? null : h("span.cap.forkeys", { text: "HOLD OK" }), h("span", { text: tr("Undo") }))
        way.addEventListener("click", function (e) { e.stopPropagation(); undo() })
        t.appendChild(way)
    }
    // laid out before it moves: it comes in from the edge
    void t.offsetWidth
    t.className = "toast on"
    clearTimeout(toastTimer)
    toastTimer = window.setTimeout(function () { t.className = "toast" }, ms || 3000)
}
