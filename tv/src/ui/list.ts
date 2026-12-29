// the settings' lines (qml Toggle): a label, what it does under it, and on the right a value, a switch or a slider
import { indexIn } from "./pointer"
import { h } from "./dom"
import { icon } from "./icons"
import { Action } from "../keys"
import { Screen } from "./app"

/** a slider on the right: left/right move it by `by` between lo and hi */
export interface Slide { num(): number; lo: number; hi: number; by: number; set(v: number): void }

export interface Row {
    label: string
    value(): string
    ok(): void
    hint?: string
    /** a line that only says something */
    inert?: boolean
    sym?: string
    /** on the icon's corner: "plus" for a row that adds one, "on" for one in use (qml Toggle.mark) */
    mark?: string
    dim?: boolean
    slide?: Slide
    /** a title over the lines after it: the focus steps over it */
    header?: boolean
    /** a switch, on or off */
    on?: boolean
    /** its place in an order, in a circle */
    badge?: string
    /** the app's own card (about), a picture in place of the label */
    brand?: boolean
    img?: string
    /** things to pick side by side (themes); left and right go along them. the label is only for the search */
    cells?: Cell[]
}

export interface Cell { label: string; on: boolean; ring: string; el(): HTMLElement; run(): void }

const nothing = function (): void { /* only words */ }

export function header(label: string): Row { return { label: label, value: function () { return "" }, ok: nothing, header: true, inert: true } }
export function note(label: string, hint?: string, value?: string): Row {
    return { label: label, value: function () { return value || "" }, ok: nothing, hint: hint, inert: true }
}

/** a row's icon, with its corner mark */
export function symEl(cls: string, sym: string, mark?: string): HTMLElement {
    return h(cls, null, icon(sym, 36), mark ? h("span.lmark." + mark, null, mark === "plus" ? icon("plus", 16) : null) : null)
}

/** the slider's track, its fill and knob (qml Toggle.slider) */
function slideEl(s: Slide): HTMLElement {
    const f = s.hi > s.lo ? (s.num() - s.lo) / (s.hi - s.lo) : 0
    const zero = s.lo < 0 && s.hi > 0 ? h("span.lzero", { style: "left:" + (16 + -s.lo / (s.hi - s.lo) * 268) + "px" }) : null
    return h("span.lslide", null, h("span.lfill", { style: "width:" + (16 + f * 268) + "px" }), zero,
        h("span.lknob", { style: "left:" + f * 268 + "px" }))
}

/** all a row shows: the same words, the same element */
function sig(r: Row): string {
    return [r.label, r.hint || "", r.value(), r.sym || "", r.mark || "", r.dim ? "d" : "", r.header ? "h" : "", r.inert ? "i" : "",
        r.on === undefined ? "" : String(r.on), r.badge || "", r.brand ? "b" : "", r.img || "", r.slide ? String(r.slide.num()) : "", r.cells ? r.cells.map(function (c) { return c.label + c.on }).join() : ""].join("\u0001")
}

function rowClass(r: Row): string { return r.header ? "lhead" : r.cells ? "lcells" : "lrow" + (r.brand ? " brand" : "") + (r.inert ? " inert" : "") }

function rowEl(r: Row): HTMLElement {
    let e: HTMLElement
    if (r.header) e = h("div", { text: r.label })
    else if (r.cells) {
        e = h("div", null, ...r.cells.map(function (c) {
            const pic = h("div.lpic", null, c.el())
            pic.style.setProperty("--ring", c.ring)
            return h("div.lcell" + (c.on ? ".on" : ""), null, pic, h("div.lcname", { text: c.label }))
        }))
    }
    else if (r.brand) {
        e = h("div", null, h("img", { src: "icons/icon-512.png", alt: "" }), h("div.ltext", null, h("div.bname", { text: r.label }),
            h("div.bversion", { text: r.value() }), h("div.bby", { text: r.hint || "" })))
    } else {
        const v = r.value()
        e = h("div", null, r.sym ? symEl("span.lsym", r.sym, r.mark) : null,
            h("div.ltext" + (r.dim ? ".dim" : ""), null, r.img ? h("img.limg", { src: r.img, alt: "" }) : h("div.llabel", { text: r.label }), r.hint ? h("div.ldetail", { text: r.hint }) : null),
            v ? h("div.lvalue", { text: v }) : null,
            r.slide ? slideEl(r.slide) : null,
            r.badge ? h("div.lbadge", { text: r.badge }) : null,
            r.on !== undefined ? h("div.lswitch" + (r.on ? ".on" : ""), null, h("div")) : null)
    }
    e.className = rowClass(r)
    return e
}

export interface RowsView {
    el: HTMLElement
    rows(): Row[]
    /** the lines again: only those that say something else now are drawn */
    redraw(): void
    /** another list: from its first line */
    top(): void
    /** the focus is in here */
    focus(on: boolean): void
    /** false at the ends */
    move(d: number): boolean
    /** left/right on a slider; false: not one */
    slide(d: number): boolean
    ok(): void
    point(t: HTMLElement): boolean
    to(i: number): void
}

/** a scrolling column of rows, `tall` high */
export function rowsView(rows: () => Row[], tall: number): RowsView {
    let list: Row[] = []
    let els: HTMLElement[] = []
    let sigs: string[] = []
    let tops: number[] = []
    let highs: number[] = []
    let total = 0
    let at = 0
    // along a row of cells: kept going up and down
    let col = 0
    let cellEl: HTMLElement | null = null
    let y = 0
    let focused = false
    let litEl: HTMLElement | null = null
    const track = h("div.ltrack")
    const thumb = h("div.lthumb")
    const bar = h("div.lbar", null, thumb)
    const el = h("div.lbox", { style: "height:" + tall + "px" }, track, bar)

    /** the row the focus can rest on from i, going d */
    function next(i: number, d: number): number {
        while (i >= 0 && i < list.length && list[i].header) i += d
        return i >= 0 && i < list.length ? i : -1
    }

    function redraw(): void {
        list = rows()
        let changed = els.length !== list.length
        list.forEach(function (r, i) {
            const s = sig(r)
            if (sigs[i] === s && els[i]) return
            const e = rowEl(r)
            // the same words in another state (a switch flips, a slider moves) keep the row's height
            if (!sigs[i] || sigs[i].split("\u0001").slice(0, 2).join() !== s.split("\u0001").slice(0, 2).join()) changed = true
            if (els[i]) { if (litEl === els[i]) litEl = null; track.replaceChild(e, els[i]) } else track.appendChild(e)
            els[i] = e
            sigs[i] = s
        })
        while (els.length > list.length) { const e = els.pop() as HTMLElement; sigs.pop(); if (litEl === e) litEl = null; track.removeChild(e) }
        const n = next(Math.max(0, Math.min(at, list.length - 1)), 1)
        at = n >= 0 ? n : Math.max(0, next(list.length - 1, -1))
        if (changed) tops = []
        draw()
    }

    function measure(): void {
        // read in one go: one layout for the whole list
        tops = els.map(function (e) { return e.offsetTop })
        highs = els.map(function (e) { return e.offsetHeight })
        total = els.length ? tops[els.length - 1] + highs[els.length - 1] + 40 : 0
    }

    function draw(): void {
        const now = focused && list[at] ? els[at] : null
        if (now !== litEl) {
            if (litEl) litEl.className = litEl.className.replace(" lit", "")
            if (now) now.className += " lit"
            litEl = now
        }
        const cells = now && list[at].cells
        const cell = cells ? (now as HTMLElement).children[Math.min(col, cells.length - 1)] as HTMLElement : null
        if (cell !== cellEl) {
            if (cellEl) cellEl.className = cellEl.className.replace(" lit", "")
            if (cell) cell.className += " lit"
            cellEl = cell
        }
        if (!el.offsetParent && !el.clientHeight) { tops = []; return }
        if (tops.length !== els.length) measure()
        const max = Math.max(0, total - tall)
        if (list[at]) {
            if (tops[at] - y < 110) y = tops[at] - 110
            if (tops[at] + highs[at] - y > tall - 130) y = tops[at] + highs[at] - tall + 130
        }
        y = Math.round(Math.max(0, Math.min(max, y)))
        const t = "translate3d(0," + -y + "px,0)"
        if (track.style.webkitTransform !== t) track.style.transform = track.style.webkitTransform = t
        const more = max > 0 ? "" : "none"
        if (bar.style.display !== more) bar.style.display = more
        if (max > 0) {
            const th = Math.max(48, tall / total * tall)
            thumb.style.height = Math.round(th) + "px"
            thumb.style.transform = thumb.style.webkitTransform = "translate3d(0," + Math.round((tall - th) * y / max) + "px,0)"
        }
    }

    function slide(d: number): boolean {
        const cells = list[at] && list[at].cells
        if (cells) {
            const to = Math.min(col, cells.length - 1) + d
            if (to < 0) return false
            col = Math.min(to, cells.length - 1)
            draw()
            return true
        }
        const s = list[at] && list[at].slide
        if (!s) return false
        s.set(Math.max(s.lo, Math.min(s.hi, s.num() + d * s.by)))
        redraw()
        return true
    }

    function ok(): void {
        const r = list[at]
        if (!r || r.inert || r.slide) return
        if (r.cells) r.cells[Math.min(col, r.cells.length - 1)].run(); else r.ok()
        redraw()
    }

    return {
        el,
        rows(): Row[] { return list },
        redraw,
        top(): void {
            at = col = y = 0
            redraw()
            // things to pick come first: on the picked one
            if (list[at] && list[at].cells) list.forEach(function (r, i) {
                (r.cells || []).forEach(function (c, j) { if (c.on) { at = i; col = j } })
            })
            draw()
        },
        focus(on: boolean): void { focused = on; draw() },
        move(d: number): boolean {
            const n = next(at + d, d)
            if (n < 0) {
                // the title over the first line comes back into view
                return false
            }
            at = n
            draw()
            return true
        },
        slide,
        ok,
        to(i: number): void { at = Math.max(0, next(i, 1)); draw() },
        point(t: HTMLElement): boolean {
            const i = indexIn(t, els)
            if (i < 0 || list[i].header) return false
            const c = list[i].cells ? indexIn(t, els[i].children) : 0
            if (c < 0) return true
            focused = !list[i].inert
            at = i
            if (list[i].cells) { col = c; ok(); return true }
            draw()
            if (!list[i].inert) { list[i].ok(); redraw() }
            return true
        },
    }
}

export type ListScreen = Screen & { redraw(): void; top(title?: string): void }

/** a page of its own with a title over the rows */
export function listScreen(title: string, rows: () => Row[]): ListScreen {
    const view = rowsView(rows, 850)
    const titleEl = h("div.ltitle", { text: title })
    const el = h("div.list.wall", null, titleEl, view.el)
    view.redraw()
    view.focus(true)
    // measured once it's on the page
    setTimeout(view.redraw, 0)
    return {
        el,
        redraw: view.redraw,
        top(t?: string): void { if (t !== undefined) titleEl.textContent = t; view.top() },
        action(a: Action): boolean {
            view.focus(true)
            if (a === "up") view.move(-1)
            else if (a === "down") view.move(1)
            else if (a === "left") view.slide(-1)
            else if (a === "right") view.slide(1)
            else if (a === "ok") view.ok()
            else return a !== "back"
            return true
        },
        shown: view.redraw,
        point: view.point,
    }
}

