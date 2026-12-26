// what's new in this version (qml WhatsNew): the release notes, once after an update and from settings
import { Action } from "../keys"
import { App, Screen } from "./app"
import { h, clear } from "./dom"
import { tr } from "../i18n"
import * as updates from "../data/updates"
import * as settings from "../data/settings"

declare const __VERSION__: string

export function whatsNewScreen(app: App): Screen {
    let y = 0
    let choice = 0
    const track = h("div.ntrack", null, h("div.nline", { text: tr("Loading…") }))
    const more = h("div.nmore")
    const box = h("div.nbox", null, track, more)
    const el = h("div.list.notes", null, h("div.ltitle", { text: tr("What's new in %1", __VERSION__) }), box)
    // close, and never show (turned off already: the way back)
    const btns = [h("div.gbutton", { text: tr("Close") }), h("div.gbutton")]
    el.appendChild(h("div.nbtns", null, btns[0], btns[1]))
    function light(): void {
        btns[1].textContent = settings.all().notesAuto ? tr("Never show") : tr("Show after updates")
        btns.forEach(function (b, i) { b.className = "gbutton" + (i === choice ? " lit" : "") })
    }
    function run(i: number): void {
        if (i === 1) {
            settings.put("notesAuto", !settings.all().notesAuto)
            app.toast(settings.all().notesAuto ? tr("What's new shows after updates") : tr("What's new stays in Settings"))
        }
        app.pop()
    }
    light()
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
            if (a === "ok") { run(choice); return true }
            if (a === "left" || a === "right") { choice = a === "left" ? 0 : 1; light(); return true }
            if (a === "down") y += 240
            else if (a === "up") y -= 240
            place()
            return true
        },
        point(t: HTMLElement): boolean | "back" {
            const i = btns[0].contains(t) ? 0 : btns[1].contains(t) ? 1 : -1
            if (i < 0) return box.contains(t) ? true : "back"
            run(i)
            return true
        },
    }
}
