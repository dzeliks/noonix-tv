// the sources of a title (qml Sources): every addon's links, best first, with what they are
import { indexIn } from "./pointer"
import { platform } from "../platform"
import { h, clear } from "./dom"
import * as frost from "./frost"
import { icon } from "./icons"
import { emptyEl } from "./empty"
import { tr, trn } from "../i18n"
import { Action } from "../keys"
import { App, PlayReq, Screen } from "./app"
import * as tmdb from "../data/tmdb"
import * as sources from "../data/sources"
import * as settings from "../data/settings"
import * as engine from "../data/engine"
import * as memory from "../data/memory"

const rowH = 132
const visible = 5

export function warnText(w: string): string {
    switch (w) {
        case "level": return settings.all().quality === "auto" ? tr("Above the recommended quality") : tr("Above your picture quality")
        case "panel": return tr("Too big for this TV")
        case "codec": return platform.os === "browser" ? tr("This browser may not decode it") : tr("This TV may not decode it")
        case "dv": return tr("Dolby Vision only: colours may be off")
        case "truehd": return tr("May have no sound on this TV (TrueHD)")
        case "audio": return platform.os === "browser" ? tr("No sound in this browser (Dolby or DTS)") : tr("No sound on this TV (DTS)")
    }
    return ""
}

export function sourcesScreen(app: App, req: PlayReq): Screen {
    let list: sources.Stream[] = []
    let at = 0
    let alive = true

    // a panel on the right over the page it came from (qml Sources: the glass sheet)
    const back = h("div.oback", null, icon("chevronleft", 34))
    const head = h("div.shead", null, back,
        h("div.stitle", { text: tr("Sources") }),
        h("div.ssub", { text: req.item.title + (req.item.kind === "show" && req.season !== undefined
            ? "  ·  S" + req.season + " E" + req.episode + (req.episodeTitle ? "  " + req.episodeTitle : "") : "") }))
    const status = h("div.sstatus.note", { text: tr("Looking for sources…") })
    const track = h("div.strack")
    const listEl = h("div.slist", null, track)
    const none = h("div.snone")
    const panel = h("div.spanel", null, head, status, listEl, none)
    const el = h("div.sources", null, panel)
    frost.glass(panel)
    // it slid in: its glass shows what's behind it where it stands
    setTimeout(frost.refresh, 440)
    // grey rows until they come
    for (let i = 0; i < 6; i++) track.appendChild(h("div.srcrow.ghost", null, h("i"), h("i"), h("i")))

    const imdb = req.imdb ? Promise.resolve(req.imdb) : tmdb.details(req.item.kind, req.item.id).then(function (d) { return d.imdb })
    let noImdb = false
    imdb.then(function (id) {
        // no imdb id: only the library's files of it
        noImdb = !id
        req.imdb = id
        return sources.streams({ kind: req.item.kind, imdb: id || "", tmdb: req.item.id, season: req.season, episode: req.episode })
    }).then(function (got) {
        if (!alive) return
        list = got
        const skipped = sources.skippedTorrents()
        const left = !skipped ? "" : sources.skippedWhy() === "allow" ? trn("%n torrent source is hidden: allow torrents in Settings", skipped)
            : trn("%n torrent source needs a streaming server (Settings)", skipped)
        // with sources listed the note goes under the title, out of the list's way
        status.textContent = got.length ? left : ""
        if (!got.length) {
            if (!sources.addons().length) say("folder", tr("No sources set up yet"), engine.onTv() ? tr("Add a video folder or a source in Settings › Sources.") : tr("No addons yet: add one in Settings"))
            else say("search", tr("No sources found"), left || (noImdb ? tr("This title has no imdb id: addons can't look it up") : tr("Nothing you've added has this one.")))
        }
        build()
    }).catch(function (e) {
        if (!alive) return
        status.textContent = ""
        clear(track)
        say("warning", tr("No sources found"), String(e.message || e))
    })

    function say(sym: string, title: string, detail: string): void {
        clear(none)
        none.appendChild(emptyEl(sym, title, detail))
    }

    function badge(text: string, cls: string): HTMLElement { return h("span.badge" + (cls ? "." + cls : ""), { text: text }) }

    function build(): void {
        clear(track)
        track.className = "strack come"
        list.forEach(function (s) {
            const badges = h("div.badges")
            badges.appendChild(badge(s.resolution >= 2160 ? "4K" : s.resolution ? s.resolution + "p" : "?", "res"))
            s.hdr.forEach(function (x) { badges.appendChild(badge(x, "hdr")) })
            if (s.cached === true) badges.appendChild(badge("⚡", "fast"))
            if (s.torrent) badges.appendChild(badge(s.seeders !== null ? "P2P · " + s.seeders : "P2P", ""))
            const line = [s.share ? tr(s.addon) : s.addon, sources.sizeText(s.size), s.codec || "", s.audio.slice(0, 2).join(" "), s.source || "",
                s.languages.filter(function (l) { return l !== "en" }).join(" ").toUpperCase()].filter(function (x) { return !!x }).join("  ·  ")
            // what the viewers said (how's this one?) before the tv's own warning
            const said = memory.isBad(s) ? h("span.warn", { text: "  ·  " + tr("Picture or sound problem") })
                : memory.isGood(req.item.kind, req.item.id, s) ? h("span.good", { text: "  ·  " + tr("Good match") }) : null
            const w = s.warn ? warnText(s.warn) : ""
            track.appendChild(h("div.srcrow", null, badges, h("div.stext", null,
                h("div.sname", { text: s.title }),
                h("div.sline", null, line, said, w ? h("span.warn", { text: "  ·  " + w }) : null))))
        })
        place()
    }

    function place(): void {
        const rows = track.childNodes
        if (!list.length) return
        for (let i = 0; i < rows.length; i++) (rows[i] as HTMLElement).className = "srcrow" + (i === at ? " lit" : "")
        const first = Math.max(0, Math.min(at - 2, list.length - visible))
        track.style.transform = track.style.webkitTransform = "translate3d(0," + (-first * rowH) + "px,0)"
    }

    function action(a: Action): boolean {
        if (a === "up" && at > 0) at--
        else if (a === "down" && at < list.length - 1) at++
        else if (a === "pageup") at = Math.max(0, at - visible)
        else if (a === "pagedown") at = Math.min(list.length - 1, at + visible)
        else if (a === "ok" && list[at]) {
            app.play({ item: req.item, imdb: req.imdb, season: req.season, episode: req.episode, episodeTitle: req.episodeTitle,
                start: req.start, stream: list[at], list: list.filter(function (s, i) { return i !== at }), picked: true })
            return true
        } else if (a === "back") return false
        else return true
        place()
        return true
    }

    function point(t: HTMLElement): boolean | "back" {
        if (!panel.contains(t) || back.contains(t)) return "back"
        const i = indexIn(t, track.childNodes)
        if (i < 0) return true
        at = i
        place()
        return action("ok")
    }

    return { el, action, point, closed(): void { alive = false } }
}
