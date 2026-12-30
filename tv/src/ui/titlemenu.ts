// a title's options (qml Main menuOptions): the same ones wherever its card is, opened at the card
import { tr } from "../i18n"
import { App, Box, MenuEntry } from "./app"
import { askPrompt } from "./exitprompt"
import * as tmdb from "../data/tmdb"
import * as progress from "../data/progress"
import * as trakt from "../data/trakt"

export interface Next { season: number; episode: number; title?: string }

/** a show's episode to play: the one left off, the one after the last finished, else the first */
export function nextOf(show: number, firstSeason: number | undefined): Promise<Next | null> {
    const first = firstSeason === undefined ? null : { season: firstSeason, episode: 1 }
    const p = progress.get("show", show)
    if (!p || p.season === undefined || p.episode === undefined) return Promise.resolve(first)
    if (!p.finished) return Promise.resolve({ season: p.season, episode: p.episode, title: p.episodeTitle })
    const s = p.season, e = p.episode
    return tmdb.season(show, s).then(function (cur) {
        const n = cur.episodes.filter(function (x) { return x.episode === e + 1 })[0]
        if (n) return n
        return tmdb.season(show, s + 1).then(function (nx) { return nx.episodes[0] || null }, function () { return null })
    }).then(function (n: tmdb.Episode | null): Next | null {
        return n ? { season: n.season, episode: n.episode, title: n.episodeTitle } : first
    })
}

/** straight into it: a movie where it was left, a show's next episode */
export function playNext(app: App, it: tmdb.Item, start?: number): void {
    tmdb.details(it.kind, it.id).then(function (d) {
        if (it.kind === "movie") { app.play({ item: d, imdb: d.imdb, start: start }); return undefined }
        return nextOf(it.id, d.seasons && d.seasons[0] ? d.seasons[0].number : undefined).then(function (n) {
            if (n) app.play({ item: d, imdb: d.imdb, season: n.season, episode: n.episode, episodeTitle: n.title, start: start })
            else app.open(it)
        })
    }).catch(function () { app.open(it) })
}

/** in the library here or on trakt's watchlist */
export function inLibrary(it: tmdb.Item): boolean {
    return progress.inLibrary(it.kind, it.id) || trakt.onWatchlist(it.kind, it.id)
}

/** in or out of the library (and trakt's watchlist), with the way back */
export function toggleLibrary(app: App, it: tmdb.Item, changed: () => void): void {
    const on = !inLibrary(it)
    const put = function (yes: boolean): void {
        if (progress.inLibrary(it.kind, it.id) !== yes) progress.toggleLibrary(it)
        trakt.setWatchlist(it.kind, it.id, yes).then(changed, function (e) { console.warn("trakt watchlist: " + e) })
        changed()
    }
    put(on)
    app.toast(on ? tr("Added to Library") : tr("Removed from Library"), function () { put(!on) })
}

/** its progress and plays go, here and (signed in) on trakt: that asks first, as it can't be undone */
export function clearProgress(app: App, it: tmdb.Item, changed: () => void): void {
    if (trakt.user()) {
        app.push(askPrompt(tr("Clear Watch Progress?"),
            [tr("%1 starts over here, and its plays and paused spot are removed from Trakt too.", it.title)], tr("Clear"), tr("Cancel"), function () {
                app.pop()
                trakt.clearTitle(it.kind, it.id).then(function () {
                    progress.clearTitle(it.kind, it.id)
                    app.toast(tr("Watch progress cleared"))
                    changed()
                }, function (e) {
                    console.warn("trakt clear: " + e)
                    app.toast(tr("Couldn't clear the progress"))
                })
            }, app.pop, "trash"), true)
        return
    }
    const back = progress.clearTitle(it.kind, it.id)
    changed()
    app.toast(tr("Watch progress cleared"), function () { back(); changed() })
}

const removeWords: { [row: string]: string } = { upnext: "Remove from Up Next", "continue": "Remove from Continue Watching" }

/** row: the home row its card is in; changed: the lists kept on this tv are read again */
export function titleMenu(app: App, it: tmdb.Item, at: Box | undefined, row: string, changed: () => void): void {
    const o: MenuEntry[] = []
    if (it.kind === "movie") {
        o.push({ label: tr("Play"), run: function () { playNext(app, it) } })
        if (progress.resumeAt("movie", it.id, undefined, undefined, 1e9) > 0) {
            o.push({ label: tr("Play from Beginning"), run: function () { playNext(app, it, 0) } })
        }
        o.push({ label: tr("Go to Movie"), run: function () { app.open(it) } })
    } else o.push({ label: tr("Go to Show"), run: function () { app.open(it) } })
    o.push({ label: inLibrary(it) ? tr("Remove from Library") : tr("Add to Library"), run: function () { toggleLibrary(app, it, changed) } })
    if (it.kind === "movie") o.push({ label: tr("Mark as watched"), run: function () {
        progress.markWatched(it)
        trakt.addHistory({ kind: "movie", tmdb: it.id })
        app.toast(tr("Marked as watched"))
        changed()
    } })
    if (removeWords[row]) o.push({ label: tr(removeWords[row]), run: function () {
        const back = progress.dismiss(it.kind, it.id)
        changed()
        app.toast(tr("Removed %1", it.title), function () { back(); changed() })
    } })
    o.push({ label: tr("Clear Watch Progress"), run: function () { clearProgress(app, it, changed) } })
    app.menu(it.title, o, undefined, at)
}
