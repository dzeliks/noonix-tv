// controllers over the browser's gamepad api: what each button does (the apps' own mapping) and what it's called
// on each make (qml Pads.js)
import { Action, Keys } from "./keys"

export type Family = "playstation" | "xbox" | "nintendo" | "steam" | "generic"
export type Button = "south" | "east" | "west" | "north" | "lb" | "rb" | "lt" | "rt" | "select" | "start"

/** the make by what the browser calls it: usb ids where it tells them, else the name */
export function familyOf(id: string): Family {
    const s = id.toLowerCase()
    if (/054c|sony|playstation|dual ?shock|dual ?sense|ps[345]\b/.test(s)) return "playstation"
    if (/057e|nintendo|joy-?con|switch pro|^pro controller/.test(s)) return "nintendo"
    if (/28de|valve|steam/.test(s)) return "steam"
    if (/045e|xbox|xinput|microsoft/.test(s)) return "xbox"
    // sony's older pads and its remote play ones say only this
    return /^wireless controller/.test(s) ? "playstation" : "generic"
}

const names: { [f in Family]: { [b in Button]: string } } = {
    playstation: { south: "pscross", east: "pscircle", west: "pssquare", north: "pstriangle", lb: "L1", rb: "R1", lt: "L2", rt: "R2", select: "Create", start: "Options" },
    xbox: { south: "A", east: "B", west: "X", north: "Y", lb: "LB", rb: "RB", lt: "LT", rt: "RT", select: "View", start: "Menu" },
    nintendo: { south: "B", east: "A", west: "Y", north: "X", lb: "L", rb: "R", lt: "ZL", rt: "ZR", select: "−", start: "+" },
    steam: { south: "A", east: "B", west: "X", north: "Y", lb: "L1", rb: "R1", lt: "L2", rt: "R2", select: "View", start: "Menu" },
    generic: { south: "A", east: "B", west: "X", north: "Y", lb: "LB", rb: "RB", lt: "LT", rt: "RT", select: "Select", start: "Start" },
}

/** what's printed on the button: a playstation shape is an icon's name */
export function nameOf(f: Family, b: Button): string { return names[f][b] }

const shapes: { [icon: string]: string } = { pscross: "Cross", pscircle: "Circle", pssquare: "Square", pstriangle: "Triangle" }
/** the same as a word */
export function wordOf(f: Family, b: Button): string { return shapes[names[f][b]] || names[f][b] }

/** the button that does it: nintendo confirms with the right one */
export function buttonOf(f: Family, a: Action): Button {
    const nin = f === "nintendo"
    switch (a) {
        case "ok": return nin ? "east" : "south"
        case "back": return nin ? "south" : "east"
        case "menu": return "north"
        case "rewind": return "lb"
        case "forward": return "rb"
        case "pageup": return "lt"
        case "pagedown": return "rt"
        default: return "west"
    }
}

interface Pad { id: string; mapping?: string; buttons: ArrayLike<{ pressed: boolean; value: number }>; axes: ArrayLike<number> }

const order: Button[] = ["south", "east", "west", "north", "lb", "rb", "lt", "rt", "select", "start"]

/** what a pad holds down right now, as actions. was: the stick's direction the last time, let go of later than taken */
export function actionsOf(p: Pad, f: Family, was: Action | null): { down: Action[]; stick: Action | null } {
    const std = p.mapping === "standard"
    const down: Action[] = []
    const add = function (a: Action): void { if (down.indexOf(a) < 0) down.push(a) }
    const on = function (i: number): boolean { const b = p.buttons[i]; return !!b && (b.pressed || b.value > 0.5) }
    const axis = function (i: number): number { return i >= 0 && p.axes[i] || 0 }
    for (let i = 0; i < order.length; i++) {
        if (!on(i)) continue
        let b = order[i]
        // sony's raw order has the triangle before the square, the others' has their menu keys where its triggers are
        if (!std && f === "playstation" && (b === "west" || b === "north")) b = b === "west" ? "north" : "west"
        if (!std && f !== "playstation" && p.buttons.length < 12) b = b === "lt" ? "select" : b === "rt" ? "start" : b
        if (b === "select" || b === "north") add("menu")
        else if (b === "start" || b === "west") add("playpause")
        else for (const a of ["ok", "back", "rewind", "forward", "pageup", "pagedown"] as Action[]) if (buttonOf(f, a) === b) add(a)
    }
    if (std) (["up", "down", "left", "right"] as Action[]).forEach(function (a, i) { if (on(12 + i)) add(a) })
    else if (p.axes.length >= 8) {
        // raw: the d-pad is the last pair of axes
        const x = axis(p.axes.length - 2), y = axis(p.axes.length - 1)
        if (x < -0.5) add("left"); else if (x > 0.5) add("right")
        if (y < -0.5) add("up"); else if (y > 0.5) add("down")
    }
    const x = axis(0), y = axis(1), far = Math.max(Math.abs(x), Math.abs(y))
    let stick: Action | null = null
    if (far > (was ? 0.4 : 0.6)) stick = Math.abs(x) > Math.abs(y) ? (x < 0 ? "left" : "right") : (y < 0 ? "up" : "down")
    if (stick) add(stick)
    return { down, stick }
}

const repeats: Action[] = ["up", "down", "left", "right", "pageup", "pagedown"]

/** reads the pads while there is one and presses the keys; made: the make of the one in use */
export function watch(keys: Keys, made: (f: Family) => void): void {
    const nav = navigator as any
    if (!nav.getGamepads) return
    const state: { [i: number]: { stick: Action | null; next: { [a: string]: number } } } = {}
    let timer = 0

    function read(): void {
        const list: (Pad | null)[] = [].slice.call(nav.getGamepads() || [])
        let any = false
        const t = Date.now()
        list.forEach(function (p, i) {
            if (!p) return
            any = true
            const f = familyOf(p.id)
            const s = state[i] || (state[i] = { stick: null, next: {} })
            const now = actionsOf(p, f, s.stick)
            s.stick = now.stick
            for (const a in s.next) if (now.down.indexOf(a as Action) < 0) { delete s.next[a]; keys.release(a as Action, "pad") }
            now.down.forEach(function (a) {
                if (s.next[a] === undefined) { made(f); s.next[a] = t + 400; keys.press(a, false, "pad") }
                else if (t >= s.next[a] && repeats.indexOf(a) >= 0) { s.next[a] = t + 90; keys.press(a, true, "pad") }
            })
        })
        for (const i in state) if (!list[i]) {
            for (const a in state[i].next) keys.release(a as Action, "pad")
            delete state[i]
        }
        if (!any) stop()
    }
    function start(): void { if (!timer && !document.hidden) timer = window.setInterval(read, 20) }
    function stop(): void { clearInterval(timer); timer = 0 }

    window.addEventListener("gamepadconnected", start)
    document.addEventListener("visibilitychange", function () { if (document.hidden) stop(); else start() })
    start()
}
