// the kinds of cards the pages share (qml Card): posters, and the wide ones of what's being watched
import { h } from "./dom"
import { icon } from "./icons"
import * as look from "./look"
import { StripKind } from "./strip"
import * as tmdb from "../data/tmdb"
import * as progress from "../data/progress"

/** part watched: a bar along the bottom of the art; a movie watched to its end: a check */
function badges(it: tmdb.Item): HTMLElement[] {
    const p = progress.get(it.kind, it.id)
    if (p && p.finished && it.kind === "movie") return [h("div.pdone", null, icon("check", 26))]
    const share = !p || p.finished ? 0 : p.duration ? p.position / p.duration : p.share || 0
    if (share < 0.01) return []
    const fill = h("div.pfill")
    fill.style.width = Math.min(100, share * 100).toFixed(1) + "%"
    return [h("div.pbar", null, fill)]
}

const name = function (it: tmdb.Item): string { return it.title }

export const posterKind: StripKind<tmdb.Item> = {
    width: 214, gap: 34, tall: 321, name: name, lines: badges,
    art: function (it) { return look.poster(it.poster) },
}

/** "S1 · E2  Pilot" of the episode a show is at */
export function episodeLine(it: tmdb.Item): string {
    const p = progress.get(it.kind, it.id)
    return p && !p.finished && p.season !== undefined && p.episode !== undefined
        ? "S" + p.season + " · E" + p.episode + (p.episodeTitle ? "  " + p.episodeTitle : "") : ""
}

// continue watching, up next, history: the backdrop, the title and the episode under it (qml Card landscape)
export const wideKind: StripKind<tmdb.Item> = {
    width: 400, gap: 44, tall: 225, cls: "wide", rest: 1,
    art: function (it) { return look.still(it.backdrop) },
    lines: function (it) {
        return badges(it).concat([h("div.label", { text: it.title }), h("div.sublabel", { text: episodeLine(it) })])
    },
}
