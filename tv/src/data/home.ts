// the home rows (core/src/home.rs): the lists a tv without a library or trakt can fill
import * as tmdb from "./tmdb"
import * as progress from "./progress"
import * as trakt from "./trakt"
import * as library from "./library"

export interface RowDef {
    id: string
    title: string
    style: "poster" | "landscape" | "episode"
    brand?: "netflix" | "max" | "disney" | "apple"
}

/** rows filled from what's kept on the tv (and trakt): asked again whenever home comes back */
export function isLocal(id: string): boolean { return /^(continue|upnext|library|files)/.test(id) }

export function rows(): RowDef[] {
    return [
        { id: "continue", title: "Continue Watching", style: "landscape" },
        { id: "upnext", title: "Up Next", style: "episode" },
        { id: "files", title: "On Your Network", style: "poster" },
        { id: "library", title: "Library", style: "poster" },
        { id: "trending-tv", title: "Trending Shows", style: "poster" },
        { id: "trending-movie", title: "Trending Movies", style: "poster" },
        { id: "netflix-tv", title: "Netflix Shows", style: "poster", brand: "netflix" },
        { id: "netflix-movie", title: "Netflix Movies", style: "poster", brand: "netflix" },
        { id: "max-tv", title: "Max Shows", style: "poster", brand: "max" },
        { id: "max-movie", title: "Max Movies", style: "poster", brand: "max" },
        { id: "disney-tv", title: "Disney+ Shows", style: "poster", brand: "disney" },
        { id: "disney-movie", title: "Disney+ Movies", style: "poster", brand: "disney" },
        { id: "apple-tv", title: "Apple TV Shows", style: "poster", brand: "apple" },
        { id: "apple-movie", title: "Apple TV Movies", style: "poster", brand: "apple" },
        { id: "popular-tv", title: "Popular TV Shows", style: "poster" },
        { id: "popular-movie", title: "Popular Movies", style: "poster" },
    ]
}

export function movieRows(): RowDef[] {
    return [
        { id: "files-movie", title: "On Your Network", style: "poster" },
        { id: "trending-movie", title: "Trending", style: "poster" },
        { id: "netflix-movie", title: "Netflix", style: "poster", brand: "netflix" },
        { id: "max-movie", title: "Max", style: "poster", brand: "max" },
        { id: "disney-movie", title: "Disney+", style: "poster", brand: "disney" },
        { id: "apple-movie", title: "Apple TV", style: "poster", brand: "apple" },
        { id: "genre-movie-28", title: "Action", style: "poster" },
        { id: "genre-movie-35", title: "Comedy", style: "poster" },
        { id: "genre-movie-18", title: "Drama", style: "poster" },
        { id: "genre-movie-53", title: "Thriller", style: "poster" },
        { id: "genre-movie-878", title: "Science Fiction", style: "poster" },
        { id: "genre-movie-27", title: "Horror", style: "poster" },
        { id: "genre-movie-12", title: "Adventure", style: "poster" },
        { id: "genre-movie-10751", title: "Family", style: "poster" },
        { id: "genre-movie-16", title: "Animation", style: "poster" },
        { id: "genre-movie-80", title: "Crime", style: "poster" },
        { id: "genre-movie-10749", title: "Romance", style: "poster" },
        { id: "popular-movie", title: "Popular", style: "poster" },
    ]
}

export function showRows(): RowDef[] {
    return [
        { id: "files-show", title: "On Your Network", style: "poster" },
        { id: "trending-tv", title: "Trending", style: "poster" },
        { id: "netflix-tv", title: "Netflix", style: "poster", brand: "netflix" },
        { id: "max-tv", title: "Max", style: "poster", brand: "max" },
        { id: "disney-tv", title: "Disney+", style: "poster", brand: "disney" },
        { id: "apple-tv", title: "Apple TV", style: "poster", brand: "apple" },
        { id: "genre-tv-18", title: "Drama", style: "poster" },
        { id: "genre-tv-35", title: "Comedy", style: "poster" },
        { id: "genre-tv-80", title: "Crime", style: "poster" },
        { id: "genre-tv-10765", title: "Sci-Fi & Fantasy", style: "poster" },
        { id: "genre-tv-10759", title: "Action & Adventure", style: "poster" },
        { id: "genre-tv-9648", title: "Mystery", style: "poster" },
        { id: "genre-tv-16", title: "Animation", style: "poster" },
        { id: "genre-tv-10751", title: "Family", style: "poster" },
        { id: "genre-tv-99", title: "Documentary", style: "poster" },
        { id: "popular-tv", title: "Popular", style: "poster" },
    ]
}

/** local progress first, then what trakt has paused elsewhere. movies: a show's episodes are up
 * next's (resumed there), here only one paused elsewhere of a show not played on this tv */
function continuing(): Promise<tmdb.Item[]> {
    const local = progress.continuing().map(function (p) { return p.item }).filter(function (it) { return it.kind === "movie" })
    const seen: { [k: string]: boolean } = {}
    progress.continuing().concat(progress.upNext()).forEach(function (p) { seen[p.item.kind + ":" + p.item.id] = true })
    return trakt.paused().then(function (list) {
        const more = list.filter(function (p) { return !seen[p.kind + ":" + p.tmdb] && !progress.dismissed(p.kind, p.tmdb, p.at) }).slice(0, 10)
        return Promise.all(more.map(function (p) {
            seen[p.kind + ":" + p.tmdb] = true
            return tmdb.details(p.kind, p.tmdb).then(function (d) {
                // kept like a local one, so play resumes there
                progress.save({ item: d, season: p.season, episode: p.episode, episodeTitle: p.episodeTitle,
                    position: 0, duration: 0, share: p.share, updated: 0, finished: false })
                return d as tmdb.Item
            }, function () { return null })
        }))
    }, function () { return [] as (tmdb.Item | null)[] }).then(function (got: (tmdb.Item | null)[]) {
        const out = local.slice()
        got.forEach(function (x) { if (x) out.push(x) })
        return out
    })
}

/** the library: what was added here, then what trakt's watchlist has more */
function saved(): Promise<tmdb.Item[]> {
    const mine = progress.library()
    const have: { [k: string]: boolean } = {}
    mine.forEach(function (it) { have[it.kind + ":" + it.id] = true })
    return trakt.watchlist().then(function (list) {
        return Promise.all(list.filter(function (w) { return !have[w.kind + ":" + w.tmdb] }).slice(0, 40).map(function (w) {
            return tmdb.details(w.kind, w.tmdb).then(function (d) { return d as tmdb.Item }, function () { return null })
        }))
    }, function () { return [] as (tmdb.Item | null)[] }).then(function (got: (tmdb.Item | null)[]) {
        return mine.concat(got.filter(function (x): x is tmdb.Item { return !!x }))
    })
}

/** the library's titles (files on network shares), newest first */
function files(kind?: tmdb.Kind): Promise<tmdb.Item[]> {
    return Promise.all(library.items(kind).slice(0, 40).map(function (x) {
        return tmdb.details(x.kind, x.id).then(function (d) { return d as tmdb.Item }, function () { return null })
    })).then(function (got: (tmdb.Item | null)[]) {
        return got.filter(function (x): x is tmdb.Item { return !!x })
    })
}

/** the hero's own titles while nothing is picked (home.rs mix): what's trending, popular and on each service in a
 * new order every time. home takes a show and a film in turns, the other two pages keep to their kind */
export function mix(page: string): Promise<tmdb.Item[]> {
    const kinds: tmdb.Kind[] = page === "movies" ? ["movie"] : page === "shows" ? ["show"] : ["show", "movie"]
    return Promise.all(kinds.map(function (kind) {
        const asks = [tmdb.trending(kind), tmdb.popular(kind, 1), tmdb.popular(kind, 2)]
        for (const s in tmdb.services) asks.push(tmdb.discover(kind, tmdb.services[s], null))
        // one missing is fine
        return Promise.all(asks.map(function (a) { return a.catch(function () { return [] as tmdb.Item[] }) })).then(function (lists) {
            return shuffle(worthShowing(([] as tmdb.Item[]).concat(...lists)))
        })
    })).then(takeTurns)
}

/** how many the hero goes through */
export const turns = 15

/** home's: up next's first leads and its second is fifth, the popular ones around them, none twice */
export function arrange(next: tmdb.Item[], popular: tmdb.Item[]): tmdb.Item[] {
    const key = function (it: tmdb.Item): string { return it.kind + ":" + it.id }
    const mine = next.slice(0, 2), have = mine.map(key)
    const out = popular.filter(function (it) { return have.indexOf(key(it)) < 0 }).slice(0, turns - mine.length)
    if (mine[0]) out.unshift(mine[0])
    if (mine[1]) out.splice(Math.min(4, out.length), 0, mine[1])
    return out
}

/** a title once, with a wide picture and a story, that enough people know (a new one has few votes yet); no talk
 * shows, news or soaps */
export function worthShowing(list: tmdb.Item[]): tmdb.Item[] {
    const seen: { [id: number]: boolean } = {}, last = new Date().getFullYear() - 1
    return list.filter(function (it) {
        if (seen[it.id] || (it.votes || 0) < ((it.year || 0) >= last ? 100 : 1000) || !it.backdrop || !it.overview) return false
        if (it.genres.some(function (g) { return g === "Talk" || g === "News" || g === "Soap" })) return false
        return seen[it.id] = true
    })
}

function shuffle<T>(l: T[]): T[] {
    for (let i = l.length - 1; i > 0; i--) {
        const j = Math.floor(Math.random() * (i + 1)), x = l[i]
        l[i] = l[j]
        l[j] = x
    }
    return l
}

/** one of each list after the other, what's left of the longer one at the end */
export function takeTurns<T>(lists: T[][]): T[] {
    const out: T[] = []
    const most = Math.max(...lists.map(function (l) { return l.length }))
    for (let i = 0; i < most; i++) lists.forEach(function (l) { if (i < l.length) out.push(l[i]) })
    return out
}

/** pages a catalog row goes to (tmdb's 20 each): 100 titles */
export const rowPages = 5

/** one page of a row; the tv's own rows come whole on page 1 */
export function row(id: string, page?: number): Promise<tmdb.Item[]> {
    const p = page || 1
    if (p > 1 && (isLocal(id) || p > rowPages)) return Promise.resolve([])
    if (id === "continue") return continuing()
    if (id === "files") return files()
    if (id === "files-movie") return files("movie")
    if (id === "files-show") return files("show")
    // every show going: the one half way through an episode (its card says which) or the next one up
    if (id === "upnext") {
        const shows = progress.continuing().filter(function (p) { return p.item.kind === "show" }).concat(progress.upNext())
        shows.sort(function (a, b) { return b.updated - a.updated })
        return Promise.resolve(shows.map(function (p) { return p.item }))
    }
    if (id === "library") return Promise.resolve(progress.library())
    if (id === "saved") return saved()
    if (id === "history") return Promise.resolve(progress.history())
    const parts = id.split("-")
    const kind: tmdb.Kind = parts[1] === "tv" ? "show" : "movie"
    switch (parts[0]) {
        case "popular": return tmdb.popular(kind, p)
        case "trending": return tmdb.trending(kind, p)
        case "toprated": return tmdb.topRated(kind, p)
        case "netflix": case "max": case "disney": case "apple": return tmdb.discover(kind, tmdb.services[parts[0]], null, p)
        case "genre": return tmdb.discover(kind, 0, parseInt(parts[2], 10), p)
    }
    return Promise.reject(new Error("unknown row " + id))
}
