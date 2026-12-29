// on-screen keyboard (qml Keyboard, KeyCap): the remote moves a focus over the keys
import { h, clear } from "./dom"
import { source } from "./hints"
import { tr } from "../i18n"
import { Action } from "../keys"
import { icon } from "./icons"

interface Key { t: string; w: number; k: "c" | "f" | "gap"; v: string }

function c(ch: string): Key { return { t: ch, w: 1, k: "c", v: ch } }
function f(label: string, w: number, v: string): Key { return { t: label, w: w, k: "f", v: v } }
function g(w: number): Key { return { t: "", w: w, k: "gap", v: "" } }
function chars(s: string): Key[] { return s.split(" ").map(c) }

function pages(enter: string, url: boolean): { [name: string]: Key[][] } {
    const last = function (page: Key): Key[] { return [page, f(tr("space"), 4.5, "space"), f(tr("clear"), 1.5, "clear"), f(enter, 2.5, "enter")] }
    // an address: what it's made of in place of the space bar, no page switching for a link
    const lastUrl = function (page: Key): Key[] { return [page, c("/"), c(":"), c("."), f(".com", 1.5, "type:.com"), f(tr("clear"), 1.5, "clear"), f(enter, 2.5, "enter")] }
    return {
        abc: [
            chars("q w e r t y u i o p"),
            [g(0.5)].concat(chars("a s d f g h j k l"), [g(0.5)]),
            [f("", 1.5, "shift")].concat(chars("z x c v b n m"), [f("", 1.5, "backspace")]),
            (url ? lastUrl : last)(f("123", 1.5, "page:123")),
        ],
        "123": [
            chars("1 2 3 4 5 6 7 8 9 0"),
            chars("- / : ; ( ) $ & @ \""),
            [f("#+=", 1.5, "page:sym")].concat(chars(". , ? ! ' | ~"), [f("", 1.5, "backspace")]),
            last(f("ABC", 1.5, "page:abc")),
        ],
        sym: [
            chars("[ ] { } # % ^ * + ="),
            chars("_ \\ < > & ` $ ~ : \""),
            [f("123", 1.5, "page:123")].concat(chars(". , ? ! ' @ %"), [f("", 1.5, "backspace")]),
            last(f("ABC", 1.5, "page:abc")),
        ],
    }
}

const gap = 7

/** the keys' height at a width, all four rows */
export function keyboardHeight(width: number): number { return 4 * keyHeight(width) + 3 * gap }
function keyHeight(width: number): number { return Math.round((width - 9 * gap) / 10 * 1.36) }

export interface Keyboard {
    el: HTMLElement
    /** a remote key while the focus is here; false: it leaves (the direction it went) */
    action(a: Action): boolean
    setActive(on: boolean): void
    /** the browser version: a click on a key presses it; false: not a key */
    point(t: HTMLElement): boolean
}

/** typed: a character; special: backspace, clear, enter; url: keys for an address on the first page */
export function keyboard(width: number, enter: string, typed: (s: string) => void, special: (name: string) => void, url?: boolean): Keyboard {
    const unit = (width - 9 * gap) / 10
    const keyH = keyHeight(width)
    const all = pages(enter, !!url)
    let page = "abc"
    let shift = false
    let caps = false
    let shiftAt = 0
    let row = 2
    let col = 4
    let active = false
    let keyEls: HTMLElement[][] = []
    let litEl: HTMLElement | null = null
    const el = h("div.kb")
    el.style.width = width + "px"
    el.style.height = keyboardHeight(width) + "px"

    function x(r: number, i: number): number {
        // the centre of key i in row r, in units
        let at = 0
        const keys = all[page][r]
        for (let j = 0; j < i; j++) at += keys[j].w
        return at + keys[i].w / 2
    }

    function nearest(r: number, cx: number): number {
        const keys = all[page][r]
        let best = 0
        let bestD = 1e9
        for (let i = 0; i < keys.length; i++) {
            if (keys[i].k === "gap") continue
            const d = Math.abs(x(r, i) - cx)
            if (d < bestD) { bestD = d; best = i }
        }
        return best
    }

    function build(): void {
        clear(el)
        litEl = null
        keyEls = all[page].map(function (keys, r) {
            let left = 0
            return keys.map(function (k) {
                const w = k.w * unit + (k.w - 1) * gap
                const e = h(k.k === "gap" ? "div" : k.k === "f" ? "div.key.fn" : "div.key", { text: label(k) })
                if (k.k !== "gap") {
                    e.style.left = left + "px"
                    e.style.top = r * (keyH + gap) + "px"
                    e.style.width = w + "px"
                    e.style.height = e.style.lineHeight = keyH + "px"
                    if (k.v === "shift") { e.appendChild(icon(caps ? "capslock" : "shift", 25)); if (shift || caps) e.className += " on" }
                    if (k.v === "backspace") e.appendChild(icon("backspace", 27))
                    el.appendChild(e)
                }
                left += w + gap
                return e
            })
        })
        if (col >= all[page][row].length || all[page][row][col].k === "gap") col = nearest(row, 5)
        light()
    }

    function label(k: Key): string {
        return k.k === "c" && (shift || caps) ? k.t.toUpperCase() : k.t
    }

    /** only the key left and the one reached change */
    function light(): void {
        const now = active ? keyEls[row][col] : null
        if (now === litEl) return
        if (litEl) litEl.className = litEl.className.replace(" lit", "")
        if (now) now.className += " lit"
        litEl = now
    }

    function press(): void {
        const k = all[page][row][col]
        if (k.k === "c") {
            typed(label(k))
            if (shift) { shift = false; build() }
        } else if (k.v === "shift") {
            // twice quickly: caps lock
            const now = Date.now()
            if (caps) caps = shift = false
            else if (shift && now - shiftAt < 450) { caps = true; shift = false }
            else shift = !shift
            shiftAt = now
            build()
        }
        else if (k.v === "space") typed(" ")
        else if (k.v.indexOf("type:") === 0) typed(k.v.slice(5))
        else if (k.v.indexOf("page:") === 0) { page = k.v.slice(5); shift = caps = false; build() }
        else special(k.v)
    }

    function action(a: Action): boolean {
        const keys = all[page]
        if (a === "left" || a === "right") {
            const dir = a === "left" ? -1 : 1
            let n = col + dir
            while (n >= 0 && n < keys[row].length && keys[row][n].k === "gap") n += dir
            if (n < 0 || n >= keys[row].length) return false
            col = n
        } else if (a === "up" || a === "down") {
            const n = row + (a === "up" ? -1 : 1)
            if (n < 0 || n >= keys.length) return false
            col = nearest(n, x(row, col))
            row = n
        } else if (a === "ok") press()
        // a controller's two buttons that would do nothing here
        else if (a === "playpause" && source() === "pad") { special("backspace"); return true }
        else if (a === "menu" && source() === "pad" && all[page][row][col].v !== "backspace") { typed(" "); return true }
        // ok held on backspace: all of it
        else if (a === "menu" && all[page][row][col].v === "backspace") special("clear")
        else if (a === "back") return false
        else return true
        light()
        return true
    }

    build()
    return {
        el,
        action,
        setActive(on: boolean): void { active = on; light() },
        point(t: HTMLElement): boolean {
            for (let r = 0; r < keyEls.length; r++) {
                for (let i = 0; i < keyEls[r].length; i++) {
                    if (!keyEls[r][i].contains(t) || all[page][r][i].k === "gap") continue
                    row = r
                    col = i
                    press()
                    light()
                    return true
                }
            }
            return false
        },
    }
}
