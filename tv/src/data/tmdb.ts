// tmdb: the lists, details and art (core/src/tmdb.rs, the same shapes)
import { sameTitle } from "./ident"
import { json, query, HttpError } from "./http"
import { cached } from "./store"
import * as settings from "./settings"

const api = "https://api.themoviedb.org/3"
export const imgBase = "https://image.tmdb.org/t/p/"
export const region = "RS"
const lang = "en-US"

// ttl, seconds
const ttlList = 6 * 3600
const ttlDetails = 3 * 86400
const ttlSeason = 12 * 3600

export type Kind = "movie" | "show"

export interface Item {
    kind: Kind
    id: number
    title: string
    year: number | null
    date: string | null
    overview: string
    poster: string | null
    backdrop: string | null
    rating: number | null
    genres: string[]
    originalLanguage?: string
    votes?: number | null
}

export interface Details extends Item {
    logo: string | null
    imdb: string | null
    certification: string | null
    tagline: string | null
    titles: string[]
    /** iso codes of where it's from */
    isos?: string[]
    cast: { name: string; role: string; photo: string | null }[]
    more: Item[]
    runtime: number | null
    network?: string | null
    status?: string | null
    seasons?: { number: number; name: string; episodes: number; poster: string | null; airDate: string | null }[]
    nextAir?: EpisodeBrief | null
    lastAir?: EpisodeBrief | null
    // the more info page (ui/info.ts)
    trailer?: { site: string; key: string; name: string; url: string } | null
    directors?: string[]
    creators?: string[]
    writers?: string[]
    studios?: string[]
    countries?: string[]
    originalTitle?: string | null
    budget?: number | null
    revenue?: number | null
    seasonCount?: number | null
    episodeCount?: number | null
}

export interface EpisodeBrief { season: number; episode: number; title: string; airDate: string | null }

export interface Episode {
    kind: "episode"
    show: number
    season: number
    episode: number
    episodeTitle: string
    overview: string
    still: string | null
    airDate: string | null
    runtime: number | null
    rating: number | null
}

/** tmdb said no to the key this run: settings offers your own */
export let refused = false
const refusedListeners: (() => void)[] = []
export function onRefused(fn: () => void): void { refusedListeners.push(fn) }

function get(path: string, q: [string, string | number][], ttl: number): Promise<any> {
    const key = "tmdb:" + path + "?" + q.map(function (p) { return p[0] + "=" + p[1] }).join("&")
    return cached(key, ttl, function () {
        const pairs: [string, string | number][] = [["language", lang]]
        const own = settings.secret("tmdbApiKey")
        const apiKey = own || __TMDB_KEY__
        const headers: { [k: string]: string } = {}
        if (apiKey) pairs.push(["api_key", apiKey])
        else if (__TMDB_TOKEN__) headers.authorization = "Bearer " + __TMDB_TOKEN__
        else return Promise.reject(new Error("no tmdb key"))
        return json({ url: api + path + "?" + query(pairs.concat(q)), headers: headers }).catch(function (e: HttpError) {
            if (e.status === 401 && !refused) {
                refused = true
                refusedListeners.forEach(function (f) { f() })
            }
            throw e
        })
    })
}

declare const __TMDB_KEY__: string
declare const __TMDB_TOKEN__: string

export function img(path: string | null | undefined, size: string): string | null {
    return path ? imgBase + size + path : null
}

function yearOf(date: string | null | undefined): number | null {
    const y = date ? parseInt(date.slice(0, 4), 10) : NaN
    return isNaN(y) ? null : y
}

const genreNames: { [id: number]: string } = {
    28: "Action", 12: "Adventure", 16: "Animation", 35: "Comedy", 80: "Crime", 99: "Documentary", 18: "Drama",
    10751: "Family", 14: "Fantasy", 36: "History", 27: "Horror", 10402: "Music", 9648: "Mystery", 10749: "Romance",
    878: "Science Fiction", 10770: "TV Movie", 53: "Thriller", 10752: "War", 37: "Western", 10759: "Action & Adventure",
    10762: "Kids", 10763: "News", 10764: "Reality", 10765: "Sci-Fi & Fantasy", 10766: "Soap", 10767: "Talk",
    10768: "War & Politics",
}

/** one shape for every list and card */
export function item(kind: Kind, v: any): Item {
    const movie = kind === "movie"
    const date: string | null = (movie ? v.release_date : v.first_air_date) || null
    const genres: string[] = v.genres
        ? v.genres.map(function (g: { name: string }) { return g.name })
        : (v.genre_ids || []).map(function (id: number) { return genreNames[id] }).filter(function (n: string) { return !!n })
    return {
        kind: movie ? "movie" : "show",
        id: v.id,
        title: (movie ? v.title : v.name) || v.title || v.name || "",
        year: yearOf(date),
        date: date,
        overview: v.overview || "",
        poster: img(v.poster_path, "w500"),
        backdrop: img(v.backdrop_path, "w1280"),
        rating: typeof v.vote_average === "number" ? Math.round(v.vote_average * 10) / 10 : null,
        genres: genres,
        originalLanguage: v.original_language,
        votes: typeof v.vote_count === "number" ? v.vote_count : null,
    }
}

// dev: NOONIX_HIDE keeps titles out of tests and screenshots
const hidden: number[] = String(__HIDE__).split(",").map(function (s) { return parseInt(s, 10) }).filter(function (n) { return !isNaN(n) })
declare const __HIDE__: string

function listed(r: any): boolean {
    return !!r.poster_path && hidden.indexOf(r.id) < 0
}

function results(kind: Kind, v: any): Item[] {
    return ((v && v.results) || []).filter(listed).map(function (r: any) { return item(kind, r) })
}

const pathKind = function (kind: Kind): string { return kind === "movie" ? "movie" : "tv" }

export function popular(kind: Kind, page?: number): Promise<Item[]> {
    return get("/" + pathKind(kind) + "/popular", [["page", page || 1], ["region", region]], ttlList)
        .then(function (v) { return results(kind, v) })
}

export function trending(kind: Kind, page?: number): Promise<Item[]> {
    return get("/trending/" + pathKind(kind) + "/week", [["page", page || 1]], ttlList).then(function (v) { return results(kind, v) })
}

export function topRated(kind: Kind, page?: number): Promise<Item[]> {
    return get("/" + pathKind(kind) + "/top_rated", [["page", page || 1], ["region", region]], ttlList).then(function (v) { return results(kind, v) })
}

/** tmdb's watch providers */
export const services: { [name: string]: number } = { netflix: 8, max: 1899, disney: 337, apple: 350 }

/** discover with a watch provider (0: any) and an optional genre */
export function discover(kind: Kind, provider: number, genre: number | null, page?: number): Promise<Item[]> {
    const q: [string, string | number][] = [["sort_by", "popularity.desc"], ["page", page || 1]]
    if (provider) {
        q.push(["with_watch_providers", provider])
        // tmdb has no apple tv in this region
        q.push(["watch_region", provider === services.apple ? "US" : region])
    }
    if (genre) {
        // titles people know (tmdb's popularity alone is soaps and talk shows on tv, unreleased films)
        q.push(["with_genres", genre], ["vote_count.gte", genre === 99 ? 50 : 200])
        if (kind === "show") q.push(["without_genres", "10763,10766,10767"])
    }
    return get("/discover/" + pathKind(kind), q, ttlList).then(function (v) { return results(kind, v) })
}

export function search(text: string): Promise<Item[]> {
    // one multi search can be all shows ("big": 20 of them, no movie): each kind on its own (tmdb.rs)
    const q: [string, string][] = [["query", text], ["include_adult", "false"]]
    const one = function (kind: Kind) {
        return get("/search/" + pathKind(kind), q, 3600).then(function (v) { return { ok: true, v: v } }, function (e) { return { ok: false, v: e } })
    }
    return Promise.all([one("show"), one("movie")]).then(function (both) {
        if (!both[0].ok && !both[1].ok) throw both[0].v
        const out: Item[] = []
        ;[["show", both[0]], ["movie", both[1]]].forEach(function (p: any) {
            if (p[1].ok) ((p[1].v && p[1].v.results) || []).forEach(function (r: any) { if (listed(r)) out.push(item(p[0], r)) })
        })
        return out
    })
}

/** what someone typing this likely means (tmdb.rs suggest). tmdb matches whole words ("bre" finds no
 * breaking bad); cinemeta, stremio's public catalog, is made for typing. tmdb, ranked, only if it can't answer */
export function suggest(text: string): Promise<string[]> {
    const q = text.trim()
    return Promise.all([cinemetaTitles("series", q), cinemetaTitles("movie", q)]).then(function (lists) {
        const out = interleave(lists[0], lists[1])
        if (out.length) return out
        return get("/search/multi", [["query", q], ["include_adult", "false"]], 3600).then(function (v) {
            const list: { t: string; pop: number; votes: number }[] = []
            ;((v && v.results) || []).forEach(function (r: any) {
                if ((r.media_type !== "movie" && r.media_type !== "tv") || !listed(r)) return
                const t = r.title || r.name
                if (t) list.push({ t: t, pop: r.popularity || 0, votes: r.vote_count || 0 })
            })
            return rankSuggestions(q, list)
        })
    })
}

function cinemetaTitles(kind: string, q: string): Promise<string[]> {
    const url = "https://v3-cinemeta.strem.io/catalog/" + kind + "/top/search=" + encodeURIComponent(q) + ".json"
    return json({ url: url, timeout: 3, retries: 0 }).then(function (v: any) {
        return ((v && v.metas) || []).map(function (m: any) { return m.name }).filter(function (n: any) { return typeof n === "string" })
    }, function () { return [] as string[] })
}

/** each list is already best first: side by side, nothing twice */
function interleave(a: string[], b: string[]): string[] {
    const out: string[] = []
    for (let i = 0; i < Math.max(a.length, b.length); i++) {
        ;[a[i], b[i]].forEach(function (t) { if (t && out.indexOf(t) < 0) out.push(t) })
    }
    return out
}

function rankSuggestions(q: string, list: { t: string; pop: number; votes: number }[]): string[] {
    const ql = q.toLowerCase()
    const starts = function (t: string): number {
        const l = t.toLowerCase()
        return l.indexOf(ql) === 0 || l.split(/\s+/).some(function (w) { return w.indexOf(ql) === 0 }) ? 1 : 0
    }
    // nobody's ever rated it: the kind of entry that made the list look random
    const kept = list.filter(function (x) { return x.votes >= 5 })
    kept.sort(function (a, b) { return starts(b.t) - starts(a.t) || b.pop - a.pop })
    const out: string[] = []
    kept.forEach(function (x) { if (out.indexOf(x.t) < 0) out.push(x.t) })
    return out
}

function pickLogo(images: any): string | null {
    const logos: any[] = (images && images.logos) || []
    let best: any = null
    logos.forEach(function (l) {
        if (l.iso_639_1 === "en" && (!best || (l.vote_average || 0) > (best.vote_average || 0))) best = l
    })
    if (!best) best = logos[0]
    // svg logos come as .svg: the png renders better at size
    return best ? img(String(best.file_path).replace(".svg", ".png"), "w500") : null
}

/** a textless backdrop when there is one (hero art), else the default. sized for the tv's 1080p page */
function pickBackdrop(v: any): string | null {
    const backs: any[] = (v.images && v.images.backdrops) || []
    let textless: string | null = null
    for (let i = 0; i < backs.length; i++) {
        if (backs[i].iso_639_1 === null) { textless = backs[i].file_path; break }
    }
    return img(textless || v.backdrop_path, "w1280")
}

function certification(kind: Kind, v: any): string | null {
    const list: any[] = kind === "movie"
        ? (v.release_dates && v.release_dates.results) || []
        : (v.content_ratings && v.content_ratings.results) || []
    const regions = [region, "US", "GB"]
    for (let i = 0; i < regions.length; i++) {
        const r = list.filter(function (x) { return x.iso_3166_1 === regions[i] })[0]
        if (!r) continue
        if (kind === "movie") {
            const d = (r.release_dates || []).filter(function (x: any) { return !!x.certification })[0]
            if (d) return d.certification
        } else if (r.rating) {
            return r.rating
        }
    }
    return null
}

function brief(e: any): EpisodeBrief | null {
    return e ? { season: e.season_number, episode: e.episode_number, title: e.name, airDate: e.air_date || null } : null
}

// this run's details, parsed: a title seen (or fetched ahead) draws at once
const known: { [key: string]: Details } = {}
const knownKeys: string[] = []

/** the details already here, or null */
export function detailsNow(kind: Kind, id: number): Details | null { return known[kind + ":" + id] || null }

export function details(kind: Kind, id: number): Promise<Details> {
    const k = kind + ":" + id
    if (known[k]) return Promise.resolve(known[k])
    return fetchDetails(kind, id).then(function (d) {
        if (!known[k]) {
            knownKeys.push(k)
            // a few hundred: each is small, the oldest go
            if (knownKeys.length > 300) delete known[knownKeys.shift() as string]
        }
        known[k] = d
        return d
    })
}

function fetchDetails(kind: Kind, id: number): Promise<Details> {
    const append = kind === "movie"
        ? "images,external_ids,credits,release_dates,recommendations,alternative_titles,videos"
        : "images,external_ids,credits,content_ratings,recommendations,alternative_titles,videos"
    return get("/" + pathKind(kind) + "/" + id, [["append_to_response", append], ["include_image_language", "en,null"],
        ["include_video_language", "en,null"]], ttlDetails)
        .then(function (v) {
            const base = item(kind, v)
            const titles: string[] = []
            ;[v.title, v.name, v.original_title, v.original_name].forEach(function (t) { if (t && titles.indexOf(t) < 0) titles.push(t) })
            const alt = v.alternative_titles && (v.alternative_titles.titles || v.alternative_titles.results) || []
            alt.forEach(function (t: any) { if (t.title && titles.indexOf(t.title) < 0) titles.push(t.title) })
            const d: Details = {
                kind: base.kind, id: base.id, title: base.title, year: base.year, date: base.date, overview: base.overview,
                poster: base.poster, backdrop: pickBackdrop(v), rating: base.rating, genres: base.genres,
                originalLanguage: base.originalLanguage,
                logo: pickLogo(v.images),
                imdb: (v.external_ids && v.external_ids.imdb_id) || null,
                certification: certification(kind, v),
                tagline: v.tagline || null,
                titles: titles,
                cast: ((v.credits && v.credits.cast) || []).slice(0, 15).map(function (p: any) {
                    return { name: p.name, role: p.character, photo: img(p.profile_path, "w185") }
                }),
                more: results(kind, v.recommendations),
                runtime: null,
            }
            if (kind === "movie") {
                d.runtime = v.runtime || null
            } else {
                d.runtime = (v.episode_run_time && v.episode_run_time[0]) || (v.last_episode_to_air && v.last_episode_to_air.runtime) || null
                d.network = (v.networks && v.networks[0] && v.networks[0].name) || null
                d.status = v.status || null
                d.seasons = (v.seasons || []).filter(function (s: any) { return s.season_number > 0 }).map(function (s: any) {
                    return { number: s.season_number, name: s.name, episodes: s.episode_count, poster: img(s.poster_path, "w342"), airDate: s.air_date || null }
                })
                d.nextAir = brief(v.next_episode_to_air)
                d.lastAir = brief(v.last_episode_to_air)
            }
            moreInfo(kind, v, d)
            return d
        })
}

// the more info page (the core's tmdb::more_info): the trailer, who made it, where and for how much
export function moreInfo(kind: Kind, v: any, d: Details): void {
    d.trailer = trailer(v.videos && v.videos.results)
    const names = function (list: any[] | undefined, keep: (p: any) => boolean, n: number): string[] {
        const out: string[] = []
        ;(list || []).forEach(function (p) { if (out.length < n && keep(p) && p.name && out.indexOf(p.name) < 0) out.push(p.name) })
        return out
    }
    const crew = (v.credits && v.credits.crew) || []
    const job = function (jobs: string[]) { return function (p: any) { return jobs.indexOf(p.job) >= 0 } }
    const all = function () { return true }
    if (kind === "movie") {
        d.directors = names(crew, job(["Director"]), 3)
        d.budget = v.budget > 0 ? v.budget : null
        d.revenue = v.revenue > 0 ? v.revenue : null
    } else {
        d.creators = names(v.created_by, all, 3)
        d.seasonCount = v.number_of_seasons || null
        d.episodeCount = v.number_of_episodes || null
    }
    d.writers = names(crew, job(["Screenplay", "Writer", "Novel", "Story", "Author"]), 3)
    d.studios = names(v.production_companies, all, 2)
    d.countries = names(v.production_countries, all, 3)
    d.originalTitle = (kind === "movie" ? v.original_title : v.original_name) || null
    d.votes = v.vote_count || null
    d.isos = (v.origin_country || []).concat((v.production_countries || []).map(function (c: any) { return c.iso_3166_1 }))
}

// the official trailer on youtube or vimeo (a teaser when there's none)
export function trailer(videos: any[] | undefined): Details["trailer"] {
    let best: any = null, bestRank = 99
    ;(videos || []).forEach(function (x: any) {
        if ((x.site !== "YouTube" && x.site !== "Vimeo") || (x.type !== "Trailer" && x.type !== "Teaser")) return
        const r = (x.type === "Trailer" ? 0 : 2) + (x.official ? 0 : 1)
        if (r < bestRank) { best = x; bestRank = r }
    })
    if (!best) return null
    const url = best.site === "Vimeo" ? "https://vimeo.com/" + best.key : "https://www.youtube.com/watch?v=" + best.key
    return { site: best.site, key: best.key, name: best.name || "", url: url }
}

export function episode(show: number, e: any): Episode {
    return {
        kind: "episode", show: show, season: e.season_number, episode: e.episode_number, episodeTitle: e.name,
        overview: e.overview || "", still: img(e.still_path, "w780"), airDate: e.air_date || null,
        runtime: e.runtime || null, rating: e.vote_average || null,
    }
}

export function season(show: number, n: number): Promise<{ number: number; name: string; episodes: Episode[] }> {
    return get("/tv/" + show + "/season/" + n, [], ttlSeason).then(function (v) {
        return { number: n, name: v.name, episodes: (v.episodes || []).map(function (e: any) { return episode(show, e) }) }
    })
}

/** other titles of this very name, and how known they are (core tmdb.rs namesakes) */
export function namesakes(kind: Kind, name: string, id: number): Promise<{ year: number | null; votes: number }[]> {
    return get(kind === "movie" ? "/search/movie" : "/search/tv", [["query", name], ["include_adult", "false"]], 30 * 86400).then(function (v) {
        return ((v && v.results) || []).filter(function (r: any) {
            return r.id !== id && [r.title, r.name, r.original_title, r.original_name].some(function (t) { return !!t && sameTitle(t, name) })
        }).map(function (r: any) {
            return { year: parseInt(r.release_date || r.first_air_date || "", 10) || null, votes: r.vote_count || 0 }
        })
    })
}

/** the best match for a name read from a file, and its year (core tmdb.rs find): the library's matching.
 *  a month in the cache: the same names come back every scan */
export function find(kind: Kind, name: string, year: number | null): Promise<number | null> {
    const path = kind === "movie" ? "/search/movie" : "/search/tv"
    const first = function (v: any): number | null { return v && v.results && v.results[0] ? v.results[0].id : null }
    const q: [string, string | number][] = [["query", name], ["include_adult", "false"]]
    const plain = function (): Promise<number | null> { return get(path, q, 30 * 86400).then(first) }
    if (!year) return plain()
    return get(path, q.concat([[kind === "movie" ? "year" : "first_air_date_year", year]]), 30 * 86400).then(function (v) {
        return first(v) || plain()
    })
}
