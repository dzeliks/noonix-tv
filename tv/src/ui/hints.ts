// the key that does something, next to its name ("HOLD OK  Options"): in whatever was used last, the remote's
// words, the mouse's, or the button as it's printed on the controller (qml KeyHint)
import { h, clear } from "./dom"
import { tr } from "../i18n"
import { Action, Source } from "../keys"
import { buttonOf, Family, nameOf } from "../pads"
import { platform } from "../platform"
import { icon } from "./icons"

let family: Family = "generic"
let src: Source | "pointer" = "keys"
let seen = false

/** the controller that was used, null when none was */
export function pad(): Family | null { return seen ? family : null }
export function source(): Source | "pointer" { return src }

/** what the last press came from: the hints follow by css (body.pad, body.pointer) */
export function used(s: Source | "pointer"): void {
    if (s === src) return
    src = s
    document.body.classList.toggle("pad", s === "pad")
    // a list that's put in order shows grips to drag or numbers
    document.body.classList.toggle("pointer", s === "pointer")
}

/** another make of controller: the buttons on the page change their print */
export function made(f: Family): void {
    seen = true
    if (f === family) return
    family = f
    const all = document.querySelectorAll(".padcap")
    for (let i = 0; i < all.length; i++) print(all[i] as HTMLElement)
}

function print(e: HTMLElement): void {
    const name = nameOf(family, buttonOf(family, e.getAttribute("data-key") as Action))
    clear(e)
    if (/^ps/.test(name)) e.appendChild(icon(name, 26)); else e.textContent = name
    e.classList.toggle("round", name.length === 1 && !/^[LR]$/.test(name) || /^ps/.test(name))
}

/** a controller's button, there only while one is used */
export function padCap(a: Action): HTMLElement {
    const e = h("span.cap.padcap", { "data-key": a })
    print(e)
    return e
}

/** how a title's options open */
export function optionsHint(finger?: boolean): HTMLElement {
    const web = platform.os === "browser"
    return h("div.hint", null,
        h("span.forpad", null, padCap("playpause"), h("span", { text: tr("Play") }), padCap("menu"), h("span", { text: tr("Options") })),
        web ? h("span.forkeys", { text: finger ? tr("Hold an item for options") : tr("Right-click for options") })
            : h("span.forkeys", null, h("span.cap", { text: "HOLD OK" }), h("span", { text: tr("Options") })))
}
