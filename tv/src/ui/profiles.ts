// who's watching (qml ProfilePicker): at start when the tv has more than one profile, and from the
// face top left on home (there with a card to add one, and back closes it)
import { indexIn } from "./pointer"
import { h } from "./dom"
import { tr } from "../i18n"
import { Action } from "../keys"
import { Screen } from "./app"
import * as profiles from "../data/profiles"

export function profileName(p: profiles.Profile): string { return p.name || tr("Profile %1", p.id) }

/** the round face with the first letter, in the profile's colour */
export function face(p: profiles.Profile, cls?: string): HTMLElement {
    const f = h("div.face" + (cls ? "." + cls : ""), { text: profileName(p).charAt(0).toUpperCase() })
    f.style.backgroundColor = p.color
    return f
}

export interface PickerWays {
    /** a card to add one: asks for the name */
    add?: () => void
    /** back closes it (none at start: nothing under it to go back to) */
    close?: () => void
}

export function pickerScreen(picked: (p: profiles.Profile) => void, ways?: PickerWays): Screen {
    const w = ways || {}
    const list = profiles.list()
    let at = Math.max(0, list.indexOf(profiles.current()))
    const cards = list.map(function (p) {
        return h("div.pcard", null, face(p), h("div.pname", { text: profileName(p) }))
    })
    if (w.add) cards.push(h("div.pcard.add", null, h("div.face", { text: "+" }), h("div.pname", { text: tr("Add Profile") })))
    const el = h("div.picker" + (w.close ? ".over" : ""), null, h("div.ptitle2", { text: tr("Who's watching?") }), h("div.pcards", null, ...cards))
    function light(): void { for (let i = 0; i < cards.length; i++) cards[i].className = "pcard" + (i >= list.length ? " add" : "") + (i === at ? " lit" : "") }
    function choose(): void {
        if (at < list.length) picked(list[at])
        else if (w.add) w.add()
    }
    light()
    return {
        el,
        point(t: HTMLElement): boolean {
            const i = indexIn(t, cards)
            if (i < 0) return false
            at = i
            choose()
            return true
        },
        action(a: Action): boolean {
            if (a === "left" && at > 0) at--
            else if (a === "right" && at < cards.length - 1) at++
            else if (a === "ok") { choose(); return true }
            else if (a === "back") { if (w.close) w.close(); return true }
            light()
            return true
        },
    }
}
