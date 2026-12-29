// a list's lines dragged into another order by their grip, with the magic remote, a mouse or a finger (qml Reorder):
// the held one follows, the ones it passes make room, and nothing is kept until it's let go
import { pageScale } from "./dom"

export interface Drag {
    /** the held line; the first and the last place it can go to */
    at: number
    from: number
    to: number
    els: HTMLElement[]
    start?(): void
    drop(to: number): void
}

const move = function (e: HTMLElement, y: number, ms: number): void {
    e.style.transition = e.style.webkitTransition = ms ? "transform " + ms + "ms ease-out" : "none"
    e.style.transform = e.style.webkitTransform = y ? "translate3d(0," + y + "px,0)" : ""
}

/** find: what's held when the press is on t, null when it isn't one that moves */
export function dragRows(box: HTMLElement, grip: string, find: (t: HTMLElement) => Drag | null): void {
    let d: Drag | null = null
    let to = 0, y0 = 0, k = 1
    let tops: number[] = [], highs: number[] = []

    function press(e: Event, y: number): void {
        const t = e.target
        if (!(t instanceof Element) || !t.closest(grip)) return
        // a swipe or a click under it would do something else
        e.stopPropagation()
        const f = find(t as HTMLElement)
        if (!f) return
        d = f
        to = f.at
        y0 = y
        k = pageScale()
        tops = f.els.map(function (x) { return x.offsetTop })
        highs = f.els.map(function (x) { return x.offsetHeight })
        if (f.start) f.start()
        f.els[f.at].className += " held"
        if (navigator.vibrate) navigator.vibrate(12)
    }

    function drag(y: number): void {
        if (!d) return
        const me = d.at, h = highs[me]
        const by = Math.max(tops[d.from] - tops[me], Math.min(tops[d.to] + highs[d.to] - tops[me] - h, (y - y0) / k))
        let n = me
        for (let i = d.from; i <= d.to; i++) {
            const mid = tops[i] + highs[i] / 2
            if (i < me && tops[me] + by < mid) n = Math.min(n, i)
            if (i > me && tops[me] + h + by > mid) n = Math.max(n, i)
        }
        move(d.els[me], by, 0)
        if (n === to) return
        to = n
        if (navigator.vibrate) navigator.vibrate(6)
        const room = d.from < d.to ? tops[d.from + 1] - tops[d.from] : 0
        for (let i = d.from; i <= d.to; i++) if (i !== me) move(d.els[i], i > me && i <= n ? -room : i < me && i >= n ? room : 0, 160)
    }

    function drop(): void {
        if (!d) return
        const was = d
        d = null
        const me = was.els[was.at]
        move(me, to > was.at ? tops[to] + highs[to] - highs[was.at] - tops[was.at] : tops[to] - tops[was.at], 140)
        setTimeout(function () {
            for (let i = was.from; i <= was.to; i++) { move(was.els[i], 0, 0) }
            me.className = me.className.replace(" held", "")
            was.drop(to)
            requestAnimationFrame(function () { for (let i = was.from; i <= was.to; i++) was.els[i].style.transition = was.els[i].style.webkitTransition = "" })
        }, 150)
    }

    box.addEventListener("mousedown", function (e: MouseEvent) { if (!e.button) press(e, e.clientY) })
    window.addEventListener("mousemove", function (e: MouseEvent) { if (d) drag(e.clientY) })
    window.addEventListener("mouseup", drop)
    // the click after it isn't one on the line
    box.addEventListener("click", function (e: MouseEvent) { if (e.target instanceof Element && e.target.closest(grip)) e.stopPropagation() })
    const quiet = { passive: false } as any
    box.addEventListener("touchstart", function (e: TouchEvent) { press(e, e.touches[0].clientY); if (d) e.preventDefault() }, quiet)
    box.addEventListener("touchmove", function (e: TouchEvent) { if (!d) return; drag(e.touches[0].clientY); e.preventDefault(); e.stopPropagation() }, quiet)
    const end = function (e: TouchEvent): void { if (d) { drop(); e.stopPropagation() } }
    box.addEventListener("touchend", end)
    box.addEventListener("touchcancel", end)
}
