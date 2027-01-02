// what the viewers said about a source (core matches.rs, cut down): a liked file first, then the
// show's liked groups; a reported file goes last. per profile
import type { Stream } from "./sources"
import * as profiles from "./profiles"
import * as store from "./store"
import { family } from "./ident"

interface Memory {
    /** "movie:1" / "show:1" -> liked files and release groups */
    good: { [title: string]: { files: string[]; groups: string[] } }
    bad: string[]
    /** what was picked by hand: "movie:1" / "show:1:2:3" -> its file */
    picked?: { [title: string]: string }
}

function get(): Memory { return store.get<Memory>(profiles.key("sources"), { good: {}, bad: [] }) }
function put(m: Memory): void { store.set(profiles.key("sources"), m) }

export function fileKey(s: Stream): string { return (s.filename || s.title.split("\n")[0]).trim().toLowerCase() }

/** who made it: the release group, or the make of a name without one */
export function groupOf(s: Stream): string | null { return family(s.filename || s.title.split("\n")[0]) }

function keep<T>(list: T[], v: T, max: number): T[] {
    return [v].concat(list.filter(function (x) { return x !== v })).slice(0, max)
}

export function like(kind: string, tmdb: number, s: Stream): void {
    const m = get()
    const k = kind + ":" + tmdb
    const g = m.good[k] || { files: [], groups: [] }
    g.files = keep(g.files, fileKey(s), 20)
    const grp = s.off ? null : groupOf(s)
    if (grp && kind === "show") g.groups = keep(g.groups, grp, 5)
    m.good[k] = g
    m.bad = m.bad.filter(function (f) { return f !== fileKey(s) })
    put(m)
}

export function report(s: Stream): void {
    const m = get()
    m.bad = keep(m.bad, fileKey(s), 200)
    put(m)
}

export function isGood(kind: string, tmdb: number, s: Stream): boolean {
    const g = get().good[kind + ":" + tmdb]
    return !!g && g.files.indexOf(fileKey(s)) >= 0
}

export function isBad(s: Stream): boolean { return get().bad.indexOf(fileKey(s)) >= 0 }

function pickKey(kind: string, tmdb: number, season?: number, episode?: number): string {
    return kind + ":" + tmdb + (kind === "show" ? ":" + season + ":" + episode : "")
}

/** a source chosen by hand: this title comes back to it (the show's other episodes take its make, like()) */
export function pick(kind: string, tmdb: number, season: number | undefined, episode: number | undefined, s: Stream): void {
    like(kind, tmdb, s)
    const m = get()
    const all = m.picked || {}
    const k = pickKey(kind, tmdb, season, episode)
    // the oldest go first: the store is small
    const keys = Object.keys(all).filter(function (x) { return x !== k }).slice(-199)
    const out: { [title: string]: string } = {}
    keys.forEach(function (x) { out[x] = all[x] })
    out[k] = fileKey(s)
    m.picked = out
    put(m)
}

/** files that didn't play, until the app closes: a link can come back */
const dead: string[] = []
export function failed(s: Stream): void { if (dead.indexOf(fileKey(s)) < 0) dead.push(fileKey(s)) }

/** never by itself: another title's file, a reported one, one that just failed */
export function skipped(s: Stream): boolean { return !!s.off || isBad(s) || dead.indexOf(fileKey(s)) >= 0 }

/** good enough to go before the ranking for its make alone: not one to wait for or that stalls */
export function steady(s: Stream, ready: boolean): boolean {
    return !s.warn && !s.unsure && !s.thin && (ready ? s.cached === true : s.cached !== false)
}

/** the list in the viewers' order; the rest keeps the ranking */
export function order(kind: string, tmdb: number, list: Stream[], season?: number, episode?: number): Stream[] {
    const m = get()
    const g = m.good[kind + ":" + tmdb]
    const mine = (m.picked || {})[pickKey(kind, tmdb, season, episode)]
    const ready = list.some(function (s) { return s.cached === true && !s.off })
    const tier = function (s: Stream): number {
        const f = fileKey(s)
        if (m.bad.indexOf(f) >= 0 || dead.indexOf(f) >= 0) return 5
        if (f === mine && s.cached !== false) return 0
        if (s.off) return 4
        // your own file plays from the network share: before anything liked online
        if (s.share) return 0.5
        if (g && g.files.indexOf(f) >= 0 && s.cached !== false) return 1
        const grp = groupOf(s)
        if (g && grp && g.groups.indexOf(grp) >= 0 && steady(s, ready)) return 2
        return 3
    }
    return list.map(function (s, i) { return { s: s, t: tier(s), i: i } })
        .sort(function (a, b) { return a.t - b.t || a.i - b.i })
        .map(function (x) { return x.s })
}

/** a show's tracks picked by hand (core playback.rs show_tracks): its next episodes start with them */
export interface Tracks { audio?: string; subsOff?: boolean }

export function tracks(show: number): Tracks {
    return store.get<{ [show: string]: Tracks }>(profiles.key("tracks"), {})[show] || {}
}

export function keepTracks(show: number, change: Tracks): void {
    const all = store.get<{ [show: string]: Tracks }>(profiles.key("tracks"), {})
    const t = all[show] || {}
    if (change.audio) t.audio = change.audio
    if (change.subsOff === true) t.subsOff = true
    if (change.subsOff === false) delete t.subsOff
    all[show] = t
    store.set(profiles.key("tracks"), all)
}

/** subtitle size in percent per title (a show: all its episodes; core playback.rs size_key); none = the default */
export function subSize(kind: string, id: number): number | undefined {
    return store.get<{ [title: string]: number }>(profiles.key("subsize"), {})[kind + ":" + id]
}

export function keepSubSize(kind: string, id: number, size: number): void {
    const all = store.get<{ [title: string]: number }>(profiles.key("subsize"), {})
    all[kind + ":" + id] = size
    store.set(profiles.key("subsize"), all)
}
