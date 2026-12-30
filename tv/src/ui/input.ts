// typing a line with the remote (qml TextEntry): an addon link, a key. the phone's keyboard is the
// other way in (settings shows a link) where typing a long url by remote is too much
import { h } from "./dom"
import { tr } from "../i18n"
import { Action } from "../keys"
import { icon } from "./icons"
import { keyboard } from "./keyboard"
import { Screen } from "./app"

/** secret: a password, shown as dots */
export function inputScreen(title: string, hint: string, value: string, done: (text: string) => void, close: () => void, secret?: boolean, symbol?: string): Screen {
    let text = value
    const shown = h("span.text")
    const field = h("div.field.wide", null, shown, h("span.caret"))
    // the search page's size: one keyboard size everywhere
    const kb = keyboard(575, tr("done"), function (s) { set(text + s) }, function (name) {
        if (name === "backspace") set(text.slice(0, -1))
        else if (name === "clear") set("")
        else if (name === "enter") { close(); done(text.trim()) }
    }, /^https?:\/\/$/.test(value))
    kb.setActive(true)
    const el = h("div.input", null,
        h("div.ibox", null, h("div.psym", null, icon(symbol || (secret ? "key" : /^https?:/.test(value) ? "globe" : "person"), 40)), h("div.ititle", { text: title }), h("div.ihint", { text: hint }), field, kb.el))

    function set(t: string): void {
        text = t
        shown.textContent = secret ? new Array(t.length + 1).join("•") : t
        // a long line shows its end, where the typing is
        field.scrollLeft = field.scrollWidth
    }
    set(value)

    let typedHere = false
    return {
        el,
        point(t: HTMLElement): boolean | "back" {
            if (kb.point(t) || el.firstChild && el.firstChild.contains(t)) return true
            return "back"
        },
        // the browser version: a real keyboard and paste; enter is done once something's typed
        text(s: string): boolean {
            if (s === "\n") { if (!typedHere) return false; close(); done(text.trim()); return true }
            typedHere = true
            if (s === "\b") set(text.slice(0, -1))
            // a whole address pasted: it takes the place of the https:// already there
            else set(/^https?:\/\/$/.test(text) && /^[a-z]+:\/\//i.test(s) ? s : text + s)
            return true
        },
        action(a: Action): boolean {
            if (kb.action(a)) return true
            if (a === "back") { close(); return true }
            return true
        },
    }
}
