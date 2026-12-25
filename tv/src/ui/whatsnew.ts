// what's new in this version (qml WhatsNew): the release notes, once after an update and from settings
import { Action } from "../keys"
import { App, Screen } from "./app"
import { h, clear } from "./dom"
import { tr } from "../i18n"
import * as updates from "../data/updates"

declare const __VERSION__: string

export function whatsNewScreen(app: App): Screen {
    let y = 0
    const track = h("div.ntrack", null, h("div.nline", { text: tr("Loading…") }))
    const more = h("div.nmore")
    const box = h("div.nbox", null, track, more)
    const el = h("div.list.notes", null, h("div.ltitle", { text: tr("What's new in %1", __VERSION__) }), box)
    function place(): void {
        const max = Math.max(0, track.offsetHeight - box.offsetHeight)
        y = Math.max(0, Math.min(max, y))
        track.style.transform = track.style.webkitTransform = "translate3d(0," + -y + "px,0)"
        more.className = y < max - 12 ? "nmore on" : "nmore"
    }
    updates.notes().then(function (blocks) {
        clear(track)
        if (!blocks.length) { track.appendChild(h("div.nline", { text: tr("This version has no release notes") })); return }
        blocks.forEach(function (b) {
            if (b.k === "li") track.appendChild(h("div.nitem", null, b.head ? h("b", { text: b.head + " " }) : null, document.createTextNode(b.t)))
            else track.appendChild(h(b.k === "h" ? "div.nhead" : "div.nline", { text: b.t }))
        })
        place()
    }, function () {
        clear(track)
        track.appendChild(h("div.nline", { text: tr("Couldn't reach GitHub") }))
    })
    updates.notesSeen()
    return {
        el,
        action(a: Action): boolean {
            if (a === "back") return false
            if (a === "ok") { app.pop(); return true }
            if (a === "down") y += 240
            else if (a === "up") y -= 240
            place()
            return true
        },
        point(): boolean | "back" { return "back" },
    }
}
