// the audio and subtitle languages as lines, for settings and setup (qml Theme.languageLines): the chosen ones on top in
// their order, the rest under them. one taken off by mistake waits on top of the rest
import { tr } from "../i18n"
import { App, MenuEntry } from "./app"
import * as subtitles from "../data/subs"

export interface LangLine { code: string; name: string; n: number; tick(): void; drag?(by: number): void; menu?(): void }
export interface Languages { chosen: LangLine[]; rest: LangLine[]; head: string; more: string }

export type Loose = { [kind: string]: string[] }

/** again: something changed from a menu */
export function languages(app: App, subs: boolean, loose: Loose, again: () => void): Languages {
    const kind = subs ? "subs" : "audio"
    const get = subs ? subtitles.choices : subtitles.audios
    const set = subs ? subtitles.setChoices : subtitles.setAudios
    const cur = get(), off = loose[kind] || (loose[kind] = [])
    const tick = function (code: string): void {
        const on = get().indexOf(code) >= 0
        loose[kind] = (on ? [code] : []).concat(loose[kind].filter(function (c) { return c !== code }))
        set(subtitles.toggled(get(), code))
    }
    const l = subtitles.ordered(subs, cur, off)
    const line = function (o: subtitles.Lang): LangLine {
        const n = cur.indexOf(o.code)
        const out: LangLine = { code: o.code, name: o.name, n: n + 1, tick: function () { tick(o.code) } }
        if (n < 0) return out
        const go = function (by: number): void { set(subtitles.moved(get(), n, n + by)) }
        if (cur.length > 1) out.drag = go
        // the remote's way to order them
        out.menu = function () {
            const e: MenuEntry[] = []
            if (n > 0) e.push({ label: tr("Move up"), run: function () { go(-1); again() } })
            if (n < cur.length - 1) e.push({ label: tr("Move down"), run: function () { go(1); again() } })
            e.push({ label: tr("Remove"), run: function () { tick(o.code); again() } })
            app.menu(o.name, e)
        }
        return out
    }
    return { chosen: l.chosen.map(line), rest: l.rest.map(line), head: tr("Selected languages, first choice on top"), more: tr("More languages") }
}
