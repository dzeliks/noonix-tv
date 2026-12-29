// the bar over every page (qml TopNav): the tabs in a glass pill, who's watching on the left, the clock on the right
import { indexIn } from "./pointer"
import { h, append } from "./dom"
import { padCap } from "./hints"
import { icon } from "./icons"
import { tr } from "../i18n"
import { hhmm } from "./meta"
import { face } from "./profiles"
import * as frost from "./frost"
import { textShade, CLOCK_SHADE } from "./textshade"
import * as profiles from "../data/profiles"

export interface Nav {
    el: HTMLElement
    tabs: string[]
    /** at: the tab that's on, -1 the face; lit: the focus is up here */
    show(at: number, lit: boolean): void
    /** what a click is on: a tab, -1 the face, null neither */
    hit(t: HTMLElement): number | null
    tick(): void
}

export function navBar(): Nav {
    const tabs = [
        { id: "search", label: "", icon: "search" },
        { id: "home", label: tr("Home") },
        { id: "movies", label: tr("Movies") },
        { id: "shows", label: tr("Shows") },
        { id: "library", label: tr("Library") },
        { id: "settings", label: "", icon: "settings" },
    ]
    const cls = tabs.map(function (t) { return "tab" + (t.icon ? " icon " + t.icon : "") })
    const els = tabs.map(function (t, i) {
        const e = h("div", null, t.icon ? icon(t.icon, 34) : t.label)
        e.className = cls[i]
        return e
    })
    const clock = h("div.clock")
    const pill = h("div.pill", null, ...els)
    const avatar = face(profiles.current(), "avatar")
    // the shoulder buttons go through the tabs
    append(pill, [padCap("rewind"), padCap("forward")])
    const el = h("div.nav", null, avatar, pill, clock)
    const shade = textShade(el, function () { return [clock] }, 0.17, CLOCK_SHADE)
    frost.glass(pill)
    const set = function (e: HTMLElement, c: string): void { if (e.className !== c) e.className = c }
    return {
        el,
        tabs: tabs.map(function (t) { return t.id }),
        show(at: number, lit: boolean): void {
            for (let i = 0; i < els.length; i++) set(els[i], cls[i] + (i === at ? lit ? " on lit" : " on" : ""))
            set(avatar, "face avatar" + (lit && at < 0 ? " lit" : ""))
        },
        hit(t: HTMLElement): number | null {
            if (avatar.contains(t)) return -1
            const i = indexIn(t, els)
            return i >= 0 ? i : null
        },
        tick(): void {
            const now = hhmm(new Date())
            if (clock.textContent !== now) { clock.textContent = now; shade.update() }
        },
    }
}
