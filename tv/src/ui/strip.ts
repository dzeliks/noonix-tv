// a sideways row of cards (qml MediaRow): the focus rests a couple of slots in. only the cards in or near the view
// exist, so a row of a hundred titles costs an old tv as much as a row of ten
import { h, clear } from "./dom"
import * as look from "./look"

export interface StripKind<T> {
    width: number
    gap: number
    /** the art's height */
    tall: number
    /** the card's art url (already sized) */
    art(it: T): string | null
    /** its name, shown where there's no art */
    name?(it: T): string
    /** extra lines under the art (episode cards) */
    lines?(it: T): HTMLElement[]
    /** the class on the card: "card" plus this */
    cls?: string
    /** the strip's visible width (default: the page between its margins) */
    room?: number
    /** the slot the focus rests on (default 2) */
    rest?: number
}

export interface Strip<T> {
    /** what goes on the page: the track and the focus ring over it */
    el: HTMLElement
    track: HTMLElement
    items: T[]
    /** by item, with holes where there's no card right now */
    cards: HTMLElement[]
    at: number
    fill(items: T[]): void
    /** more cards at the end (the next page), the ones there stay */
    append(items: T[]): void
    /** grey cards until the titles come */
    skeleton(n: number): void
    /** lit: the focused card shows it; near: this strip is close enough to the view to have cards */
    place(lit: boolean, near: boolean): void
    current(): T | undefined
    /** the focused card's art on the 1080 page (a menu opens at it) */
    box(): { x: number; y: number; w: number; h: number } | undefined
    /** the first card in view at the last place, the last one it can be, a card and its gap */
    first: number
    maxFirst(): number
    step: number
    /** the screen draws again after a finger moved the row (its place()) */
    onSlide?: () => void
    /** one more tile after the cards (the episodes: the next season), kept through fill() */
    tail: HTMLElement | null
    tailWidth: number
}

/** the strips by their track: a finger on one moves that row (pointer.ts) */
export const byTrack = new WeakMap<HTMLElement, Strip<any>>()

const restSlot = 2

function move(el: HTMLElement, x: number): void {
    const t = "translate3d(" + x + "px,0,0)"
    if (el.style.webkitTransform !== t) el.style.transform = el.style.webkitTransform = t
}

/** where an element is on the 1920x1080 page */
export function pageBox(el: HTMLElement, w: number, h: number): { x: number; y: number; w: number; h: number } {
    const stage = (document.getElementById("stage") as HTMLElement).getBoundingClientRect()
    const k = stage.width / 1920 || 1
    const r = el.getBoundingClientRect()
    // its middle, so a lift under way doesn't count
    const cx = ((r.left + r.right) / 2 - stage.left) / k, cy = ((r.top + r.bottom) / 2 - stage.top) / k
    return { x: cx - w / 2, y: cy - h / 2, w: w, h: h }
}

export function strip<T>(kind: StripKind<T>): Strip<T> {
    const track = h("div.track")
    // low memory mode: the ring is one element that glides over the row, the cards never draw again for a move
    const ring = look.lowMemory ? h("div.ring") : null
    if (ring) { ring.style.width = kind.width + "px"; ring.style.height = kind.tall + "px" }
    const el = h("div.strip", null, track, ring)
    const step = kind.width + kind.gap
    const room = kind.room || 1920 - 2 * 96
    const rest = kind.rest === undefined ? restSlot : kind.rest
    const seen = Math.ceil((room + 96) / step)
    const base = "card" + (kind.cls ? " " + kind.cls : "")
    let skeletons = false
    let placed = false

    const s: Strip<T> = {
        el,
        track,
        items: [],
        cards: [],
        at: 0,
        first: 0,
        step,
        tail: null,
        tailWidth: 240,
        maxFirst(): number { return Math.max(0, s.items.length + (s.tail ? 1 : 0) - Math.floor((room + kind.gap) / step)) },
        fill(items: T[]): void {
            clear(track)
            skeletons = false
            s.items = items.slice()
            s.cards = []
            s.at = Math.min(s.at, Math.max(0, items.length - 1))
            size()
            if (placed) s.place(false, true)
        },
        append(items: T[]): void {
            s.items = s.items.concat(items)
            size()
        },
        skeleton(n: number): void {
            clear(track)
            s.items = []
            s.cards = []
            skeletons = true
            for (let i = 0; i < n; i++) {
                const c = h("div." + base.split(" ").join(".") + ".skel", null, h("div.art"))
                c.style.left = i * step + "px"
                track.appendChild(c)
            }
        },
        place(lit: boolean, near: boolean): void {
            placed = near
            if (skeletons) return
            const first = Math.max(0, Math.min(s.at - rest, s.maxFirst()))
            s.first = first
            move(track, -first * step)
            // ahead of the view a card or two, behind it only where they fade out
            const lo = near ? first - (look.lowMemory ? 0 : 3) : 0
            const hi = near ? first + seen + (look.lowMemory ? 1 : 4) : -1
            for (let i = 0; i < s.cards.length; i++) {
                if (s.cards[i] && (i < lo || i > hi)) { track.removeChild(s.cards[i]); delete s.cards[i] }
            }
            for (let i = Math.max(0, lo); i <= hi && i < s.items.length; i++) {
                let c = s.cards[i]
                if (!c) {
                    c = s.cards[i] = makeCard(kind, s.items[i])
                    c.style.left = i * step + "px"
                    c.className = base + (i < first ? " out" : "")
                    track.appendChild(c)
                }
                // only the ones that change: an old engine restyles a card even when it's told the same
                const cls = base + (i < first ? " out" : "") + (lit && !ring && i === s.at ? " lit" : "")
                if (c.className !== cls) c.className = cls
            }
            if (ring) {
                const on = "ring" + (lit && s.items.length ? " on" : "")
                move(ring, (s.at - first) * step)
                if (ring.className !== on) ring.className = on
            }
        },
        current(): T | undefined { return s.items[s.at] },
        box() {
            const c = s.cards[s.at]
            return c ? pageBox(c.firstChild as HTMLElement, kind.width, kind.tall) : undefined
        },
    }

    function size(): void {
        // the cards stand on their own: the track says how long they'd be (a finger's drag is measured by it)
        track.style.width = Math.max(step, s.items.length * step) + "px"
        if (!s.tail) return
        // a short row: the tile at the right edge of the room, not right after the last card
        const after = s.items.length * step
        s.tail.style.left = Math.max(after, s.tailWidth === 240 ? room - 240 : 0) + "px"
        if (s.tail.parentNode !== track) track.appendChild(s.tail)
    }

    byTrack.set(track, s)
    return s
}

/** the art of a card, its picture asked for (its name where there's none) */
export function setArt(art: HTMLElement, url: string | null, name: string): void {
    if (url) art.style.backgroundImage = "url(\"" + url + "\")"
    else if (name) art.appendChild(h("div.noart", { text: name }))
}

// a card: the art with its badges (progress, watched) inside it, the text lines in one box under it.
// lit, the art and the lines each move as one piece: two layers a card, not one per badge and line
export function makeCard<T>(kind: StripKind<T>, it: T): HTMLElement {
    const art = h("div.art")
    setArt(art, kind.art(it), kind.name ? kind.name(it) : "")
    const text: HTMLElement[] = []
    const parts = kind.lines ? kind.lines(it) : []
    for (let i = 0; i < parts.length; i++) {
        if (/\b(pbar|pdone)\b/.test(parts[i].className)) art.appendChild(parts[i])
        else text.push(parts[i])
    }
    const card = h("div.card" + (kind.cls ? "." + kind.cls.split(" ").join(".") : ""), null, art)
    if (text.length) card.appendChild(h("div.lines", null, ...text))
    return card
}

/** a finger moved the row n cards on: the focus goes along, so the row rests there */
export function slide<T>(s: Strip<T>, n: number): void {
    const to = Math.max(0, Math.min(s.maxFirst(), s.first + n))
    s.at = to === 0 ? Math.min(s.at, restSlot, s.items.length - 1) : Math.min(s.items.length - 1, to + restSlot)
    if (s.onSlide) s.onSlide()
}

/** a step left or right; false at the ends */
export function step<T>(s: Strip<T>, dir: number, far?: boolean): boolean {
    // a jump stops at the end instead
    const n = far ? Math.max(0, Math.min(s.items.length - 1, s.at + dir)) : s.at + dir
    if (n < 0 || n >= s.items.length) return false
    s.at = n
    return true
}
