// a sideways row of cards (qml MediaRow): the focus rests a couple of slots in, art only near the view
import { h } from "./dom"
import * as look from "./look"

export interface StripKind<T> {
    width: number
    gap: number
    /** the card's art url (already sized) */
    art(it: T): string | null
    /** extra lines under the art (episode cards) */
    lines?(it: T): HTMLElement[]
    /** the class on the card: "card" plus this */
    cls?: string
    /** the strip's visible width (default: the page between its margins) */
    room?: number
}

export interface Strip<T> {
    track: HTMLElement
    items: T[]
    cards: HTMLElement[]
    at: number
    fill(items: T[]): void
    /** more cards at the end (the next page), the ones there stay */
    append(items: T[]): void
    /** lit: the focused card shows it; near: this strip is close enough to the view to keep art */
    place(lit: boolean, near: boolean): void
    current(): T | undefined
    /** the first card in view at the last place, the last one it can be, a card and its gap */
    first: number
    maxFirst(): number
    step: number
    /** the screen draws again after a finger moved the row (its place()) */
    onSlide?: () => void
    /** one more tile after the cards (the episodes: the next season), kept through fill() */
    tail: HTMLElement | null
}

/** the strips by their track: a finger on one moves that row (pointer.ts) */
export const byTrack = new WeakMap<HTMLElement, Strip<any>>()

const restSlot = 2

export function strip<T>(kind: StripKind<T>): Strip<T> {
    const track = h("div.track")
    const step = kind.width + kind.gap
    const room = kind.room || 1920 - 2 * 96
    const s: Strip<T> = {
        track,
        items: [],
        cards: [],
        at: 0,
        first: 0,
        step,
        tail: null,
        maxFirst(): number { return Math.max(0, s.cards.length + (s.tail ? 1 : 0) - Math.floor((room + kind.gap) / step)) },
        fill(items: T[]): void {
            while (track.firstChild) track.removeChild(track.firstChild)
            s.items = items
            s.at = Math.min(s.at, Math.max(0, items.length - 1))
            s.cards = items.map(function (it) {
                const card = makeCard(kind, it)
                track.appendChild(card)
                return card
            })
            if (s.tail) {
                // a short row: the tile at the right edge of the room, not right after the last card
                // 240: .card.wide.next (the track may not be on the page yet, so not measured)
                const left = room - items.length * step - 240
                s.tail.style.marginLeft = left > 0 ? left + "px" : ""
                track.appendChild(s.tail)
            }
        },
        append(items: T[]): void {
            items.forEach(function (it) {
                const card = makeCard(kind, it)
                track.insertBefore(card, s.tail && s.tail.parentNode === track ? s.tail : null)
                s.cards.push(card)
                s.items.push(it)
            })
        },
        place(lit: boolean, near: boolean): void {
            const first = Math.max(0, Math.min(s.at - restSlot, s.maxFirst()))
            s.first = first
            track.style.transform = track.style.webkitTransform = "translate3d(" + (-first * step) + "px,0,0)"
            const keep = look.lowMemory ? 10 : 16
            const base = "card" + (kind.cls ? " " + kind.cls : "")
            for (let i = 0; i < s.cards.length; i++) {
                const c = s.cards[i]
                // only the ones that change: an old engine restyles a card even when it's told the same
                const cls = base + (lit && i === s.at ? " lit" : "")
                if (c.className !== cls) c.className = cls
                const box = c.firstChild as HTMLElement
                const url = near && i >= s.at - keep && i <= s.at + keep ? kind.art(s.items[i]) : null
                const has = box.getAttribute("data-src")
                if (url && has !== url) {
                    box.style.backgroundImage = "url(\"" + url + "\")"
                    box.setAttribute("data-src", url)
                } else if (!url && has) {
                    box.style.backgroundImage = ""
                    box.removeAttribute("data-src")
                }
            }
        },
        current(): T | undefined { return s.items[s.at] },
    }
    byTrack.set(track, s)
    return s
}

// a card: the art with its badges (progress, watched) inside it, the text lines in one box under it.
// lit, the art and the lines each move as one piece: two layers a card, not one per badge and line
function makeCard<T>(kind: { cls?: string, lines?: (it: T) => HTMLElement[] }, it: T): HTMLElement {
    const art = h("div.art")
    const text: HTMLElement[] = []
    const parts = kind.lines ? kind.lines(it) : []
    for (let i = 0; i < parts.length; i++) {
        if (/\b(pbar|pdone)\b/.test(parts[i].className)) art.appendChild(parts[i])
        else text.push(parts[i])
    }
    const card = h("div.card" + (kind.cls ? "." + kind.cls : ""), null, art)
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
export function step<T>(s: Strip<T>, dir: number): boolean {
    const n = s.at + dir
    if (n < 0 || n >= s.items.length) return false
    s.at = n
    return true
}
