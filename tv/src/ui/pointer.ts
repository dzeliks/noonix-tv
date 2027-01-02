// the browser version's mouse, touch and keyboard (the tv apps go by the remote): a click focuses what it's on
// and presses ok there, a right click is ok held there (its menu), the wheel and swipes are the arrows, the
// browser's back (and a phone's back gesture) is back, a real keyboard types where there's typing.
// on lg the remote's pointer hovers, clicks and scrolls the same way, its keys stay the remote's
import { Action, holdMs } from "../keys"
import { platform } from "../platform"
import { Screen } from "./app"
import { used } from "./hints"
import { byTrack, slide, Strip } from "./strip"

/** which of els holds t; -1 none */
export function indexIn(t: Node | null, els: ArrayLike<Node>): number {
    for (let i = 0; i < els.length; i++) if (els[i] && els[i].contains(t)) return i
    return -1
}

/** the last press came from a finger (its tap also sends mouse moves, which aren't a mouse) */
export let touching = false

let atX = -1, atY = -1, before = false
let last: MouseEvent | null = null
/** the pointer really moved: a page drawn again under a still one, or a finger's tap, sends moves too. by where it
 *  was only on a tv, whose engine may not fill in movementX (a tap elsewhere would count in a browser) */
export function movedBy(e: MouseEvent): boolean {
    if (e !== last) {
        last = e
        before = !!(e.movementX || e.movementY) || platform.os !== "browser" && atX >= 0 && (e.screenX !== atX || e.screenY !== atY)
        atX = e.screenX
        atY = e.screenY
    }
    return before
}

/** lg's cursorStateChange: the remote's pointer came (true) or went */
export function pointerShown(e: Event): boolean {
    const d = (e as any).detail
    return !(d && d.visibility === false)
}

export function install(stage: HTMLElement, top: () => Screen | undefined, act: (a: Action) => void): void {
    window.addEventListener("mousemove", function (e: MouseEvent) { if (movedBy(e)) used("pointer") }, true)
    document.addEventListener("cursorStateChange", function (e: Event) { if (!pointerShown(e)) used("keys") })
    window.addEventListener("mousedown", function () { used("pointer") }, true)
    window.addEventListener("touchstart", function () { used("pointer") }, true)

    const ask = function (e: MouseEvent, how: "click" | "menu"): boolean {
        const s = top()
        // an icon is svg, not html; a button redrawn under the press: what's there now
        let t = e.target as Node | null
        if (!t || !document.body.contains(t)) t = document.elementFromPoint(e.clientX, e.clientY)
        if (!s || !s.point || !(t instanceof Element)) return false
        const r = s.point(t as HTMLElement, how)
        if (r === "back") act("back")
        return r !== false
    }
    // lg: ok held on the pointer is the menu, like on its arrows (a mouse has its right button)
    let held = false
    if (platform.os === "webos") {
        let timer = 0
        stage.addEventListener("mousedown", function (e: MouseEvent) {
            held = false
            clearTimeout(timer)
            // the player's bar is dragged
            if (e.target instanceof Element && e.target.closest(".bar")) return
            timer = window.setTimeout(function () { held = true; ask(e, "menu") }, holdMs)
        })
        window.addEventListener("mouseup", function () { clearTimeout(timer) }, true)
    }
    stage.addEventListener("click", function (e: MouseEvent) {
        if (held) { held = false; return }
        // the tap that caught a coasting row only stops it
        if (Date.now() - caughtAt < 700) { caughtAt = 0; e.preventDefault(); return }
        if (ask(e, "click")) e.preventDefault()
    })
    stage.addEventListener("contextmenu", function (e: MouseEvent) {
        e.preventDefault()
        if (!ask(e, "menu")) act("back")
    })
    // the mouse's own back button
    window.addEventListener("mouseup", function (e: MouseEvent) { if (e.button === 3) { e.preventDefault(); act("back") } })

    // the wheel: a step per notch (a trackpad's run adds up to steps), sideways too
    let dx = 0, dy = 0, last = 0
    stage.addEventListener("wheel", function (e: WheelEvent) {
        e.preventDefault()
        const k = e.deltaMode === 1 ? 40 : e.deltaMode === 2 ? 800 : 1
        const now = Date.now()
        if (now - last > 400) { dx = 0; dy = 0 }
        last = now
        dx += e.deltaX * k
        dy += (e.shiftKey && !e.deltaX ? 0 : e.deltaY) * k
        if (e.shiftKey && !e.deltaX) dx += e.deltaY * k
        while (Math.abs(dy) >= 60) { act(dy > 0 ? "down" : "up"); dy -= dy > 0 ? 100 : -100 }
        while (Math.abs(dx) >= 60) { act(dx > 0 ? "right" : "left"); dx -= dx > 0 ? 100 : -100 }
    }, { passive: false } as any)

    // a row under the finger follows it, then rests on the card nearest where it would coast to. on the whole window: on an
    // upright phone most of the screen is the black around the page
    let caughtAt = 0
    let row: Strip<any> | null = null, rowMode = 0, rowScale = 1, lastX = 0, lastT = 0, speed = 0, base = 0
    const rowAt = function (x: number): string { return "translate3d(" + x + "px,0,0)" }
    window.addEventListener("touchmove", function (e: TouchEvent) {
        if (!row || rowMode < 0 || multi) return
        const p = e.touches[0]
        const dx = p.clientX - sx, dy = p.clientY - sy
        if (rowMode === 0) {
            if (Math.max(Math.abs(dx), Math.abs(dy)) < 10) return
            rowMode = Math.abs(dx) > Math.abs(dy) ? 1 : -1
            if (rowMode < 0) return
            row.track.style.transition = row.track.style.webkitTransition = "none"
        }
        const now = Date.now()
        if (now > lastT) speed = speed * 0.4 + 0.6 * (p.clientX - lastX) / (now - lastT)
        lastX = p.clientX; lastT = now
        // past either end it gives a little, like a native list
        let x = base + dx / rowScale
        const lo = -row.maxFirst() * row.step
        if (x > 0) x = x / 3; else if (x < lo) x = lo + (x - lo) / 3
        row.track.style.transform = row.track.style.webkitTransform = rowAt(x)
    }, { passive: true } as any)

    // swipes: the content follows the finger (a swipe left goes on to the right), a step per 160 px
    let sx = 0, sy = 0, st = 0
    window.addEventListener("pointerdown", function (e: PointerEvent) {
        touching = e.pointerType === "touch"
        document.body.classList.toggle("finger", touching)
    }, true)
    window.addEventListener("mousemove", function (e: MouseEvent) {
        // a real mouse moved (a finger's tap repeats its spot)
        if (touching && movedBy(e)) touching = false
    }, true)
    // two fingers (a pinch on the picture) are never a swipe or a row's drag
    let multi = false
    window.addEventListener("touchstart", function (e: TouchEvent) {
        touching = true
        if (e.touches.length > 1) { multi = true; row = null; return }
        multi = false
        const p = e.touches[0]
        sx = p.clientX; sy = p.clientY; st = Date.now()
        const tr = e.target instanceof Element ? e.target.closest(".track") as HTMLElement | null : null
        row = tr ? byTrack.get(tr) || null : null
        rowMode = 0; speed = 0; lastX = sx; lastT = st; caughtAt = 0
        // the page is drawn on the 1920 grid and scaled to the window
        if (row) {
            rowScale = (tr!.getBoundingClientRect().width / Math.max(1, tr!.offsetWidth)) || 1
            // a row still coasting is caught where it is
            base = -row.first * row.step
            const m = /matrix\(([^)]*)\)/.exec(getComputedStyle(tr!).transform || "")
            const now = m ? parseFloat(m[1].split(",")[4]) : NaN
            if (!isNaN(now) && Math.abs(now - base) > 1) {
                base = now
                caughtAt = Date.now()
                tr!.style.transition = tr!.style.webkitTransition = "none"
                tr!.style.transform = tr!.style.webkitTransform = rowAt(now)
            }
        }
    }, { passive: true } as any)
    window.addEventListener("touchend", function (e: TouchEvent) {
        if (multi) { row = null; return }
        const p = e.changedTouches[0]
        if (row && rowMode === 0 && caughtAt) {
            // caught and let go: it rests on the nearest card
            const r = row
            r.track.style.transition = r.track.style.webkitTransition = ""
            slide(r, Math.round(-base / r.step) - r.first)
        }
        if (row && rowMode > 0) {
            const r = row
            row = null
            // where it would coast to (about what a phone list coasts), slowing in as long as a phone's does
            const fast = Date.now() - lastT < 80 ? speed : 0
            const to = base + (p.clientX - sx + fast * 420) / rowScale
            const ease = Math.abs(fast) > 0.3 ? "0.55s cubic-bezier(0.1, 0.75, 0.25, 1)" : ""
            r.track.style.transition = r.track.style.webkitTransition = ease ? "-webkit-transform " + ease + ", transform " + ease : ""
            if (ease) setTimeout(function () { if (row !== r) r.track.style.transition = r.track.style.webkitTransition = "" }, 600)
            slide(r, Math.round(-to / r.step) - r.first)
            return
        }
        row = null
        const x = sx - p.clientX, y = sy - p.clientY
        const far = Math.max(Math.abs(x), Math.abs(y))
        if (far < 40 || Date.now() - st > 900) return
        const steps = Math.max(1, Math.min(6, Math.round(far / 160)))
        const a: Action = Math.abs(x) > Math.abs(y) ? (x > 0 ? "right" : "left") : (y > 0 ? "down" : "up")
        for (let i = 0; i < steps; i++) act(a)
    }, { passive: true } as any)

    if (platform.os !== "browser") return

    // the browser's back: one entry of our own, used up by each back. chrome skips entries a page adds without the
    // user's touch, so it's put back on the next click or key (two backs with nothing between leave the page)
    let armed = false
    const arm = function (): void {
        if (armed) return
        try { history.pushState({ noonix: 1 }, ""); armed = true } catch (e) { /* no history (a file page) */ }
    }
    window.addEventListener("pointerdown", arm, true)
    window.addEventListener("keydown", arm, true)
    window.addEventListener("touchstart", arm, true)
    window.addEventListener("popstate", function () {
        if (!armed) return
        armed = false
        act("back")
    })

    // a real keyboard: letters where there's typing (before the remote keys take them: space, backspace, m)
    window.addEventListener("keydown", function (e: KeyboardEvent) {
        const s = top()
        if (!s || !s.text || e.ctrlKey || e.metaKey || e.altKey) return
        const ch = e.key === "Backspace" ? "\b" : e.key === "Enter" ? "\n" : e.key && e.key.length === 1 ? e.key : ""
        if (ch && s.text(ch)) { e.preventDefault(); e.stopImmediatePropagation() }
    }, true)
    window.addEventListener("paste", function (e: ClipboardEvent) {
        const s = top()
        const t = e.clipboardData ? e.clipboardData.getData("text") : ""
        if (s && s.text && t && s.text(t.replace(/[\r\n]+/g, " ").trim())) e.preventDefault()
    })
}
