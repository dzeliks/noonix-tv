// the remote's and a controller's keys as actions, like the other clients: ok held = menu (the lg and samsung
// remotes have no menu key the app gets), back held = leave

export type Action = "up" | "down" | "left" | "right" | "ok" | "back" | "menu" | "leave"
    | "playpause" | "play" | "pause" | "stop" | "rewind" | "forward" | "next" | "previous"
    | "red" | "green" | "yellow" | "blue" | "pageup" | "pagedown" | "info"

export type Source = "keys" | "pad"

export const holdMs = 650

// keyCode -> action: the dom codes, webOS (back 461) and tizen (back 10009, media 10252)
const codes: { [code: number]: Action } = {
    37: "left", 38: "up", 39: "right", 40: "down", 13: "ok",
    461: "back", 10009: "back", 27: "back", 8: "back",
    415: "play", 19: "pause", 10252: "playpause", 413: "stop", 412: "rewind", 417: "forward",
    10232: "previous", 10233: "next",
    403: "red", 404: "green", 405: "yellow", 406: "blue",
    33: "pageup", 34: "pagedown", 427: "pageup", 428: "pagedown",
    457: "info", 77: "menu", 93: "menu", 32: "playpause"
}

type Handler = (action: Action, repeat: boolean) => void

interface Hold { timer: number; long: boolean }

export interface Keys {
    press(a: Action, repeat: boolean, src: Source): void
    release(a: Action, src: Source): void
    /** nothing is held any more: the app went to the background, a pad was unplugged */
    drop(): void
}

/** ok and back wait for their release: held they're menu and leave. some tvs turn a pad's buttons into the
 *  remote's keys too, so each press comes twice: whichever came first is the one that counts */
export function presses(handler: Handler, used: (src: Source) => void, now: () => number = Date.now): Keys {
    const last: { [a: string]: { src: Source; at: number; down: boolean } } = {}
    const held: { [a: string]: Hold } = {}
    const long: { [a: string]: Action } = { ok: "menu", back: "leave" }

    const drop = function (): void {
        for (const a in held) { clearTimeout(held[a].timer); delete held[a] }
        for (const a in last) last[a].down = false
    }
    return {
        press(a: Action, repeat: boolean, src: Source): void {
            const l = last[a], t = now()
            if (l && l.src !== src && t - l.at < (l.down ? 600 : 150)) return
            if (held[a]) return
            last[a] = { src, at: t, down: true }
            used(src)
            if (!long[a]) { handler(a, repeat); return }
            const h: Hold = held[a] = { timer: 0, long: false }
            h.timer = setTimeout(function () { h.long = true; handler(long[a], false) }, holdMs) as any
        },
        release(a: Action, src: Source): void {
            const l = last[a]
            if (!l || l.src !== src) return
            l.at = now()
            l.down = false
            const h = held[a]
            if (!h) return
            delete held[a]
            clearTimeout(h.timer)
            if (!h.long) handler(a, false)
        },
        drop,
    }
}

/** listens on the document and calls back with actions; used: what the last press came from */
export function listen(handler: Handler, used: (src: Source) => void): Keys {
    const k = presses(handler, used)
    document.addEventListener("keydown", function (e: KeyboardEvent) {
        const action = codes[e.keyCode]
        if (!action) return
        e.preventDefault()
        k.press(action, e.repeat, "keys")
    }, true)
    document.addEventListener("keyup", function (e: KeyboardEvent) {
        const action = codes[e.keyCode]
        if (action) k.release(action, "keys")
    }, true)
    // the app went to the background mid-press: no release will come
    document.addEventListener("visibilitychange", function () { if (document.hidden) k.drop() })
    return k
}
