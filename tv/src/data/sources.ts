// sources: stremio addons (core stremio.rs, addons.rs, ranking.rs, cut down for a tv). a tv plays what an
// addon hands over as a link (debrid, http). torrents, once allowed, play through a streaming server
// (stremio's model: /<infohash>/<file index>): the tv's own engine (data/engine), or one set in settings
import { json } from "./http"
import * as store from "./store"
import * as settings from "./settings"
import * as engine from "./engine"
import * as speed from "./speed"
import * as memory from "./memory"
import * as library from "./library"
import { platform } from "../platform"
import * as look from "../ui/look"
import { address, parseRelease, parseSize, pattern } from "./release"
import * as tmdb from "./tmdb"
import { Ident, doubtful, fit, sameTitle } from "./ident"

export { parseRelease, pattern }

export interface Addon {
    url: string
    id: string
    name: string
    resources: string[]
    types: string[]
    idPrefixes: string[]
    on: boolean
    /** the extension that added it (removed with it) */
    ext?: string
}

export interface Stream {
    addon: string
    title: string
    url: string
    filename: string | null
    size: number | null
    resolution: number
    hdr: string[]
    codec: string | null
    audio: string[]
    source: string | null
    cached: boolean | null
    service: string | null
    /** played through the streaming server */
    torrent: boolean
    /** a library file on a network share: url is its share path, played through the tv's engine */
    share: boolean
    seeders: number | null
    bingeGroup: string | null
    languages: string[]
    /** why it may not play well on this tv */
    warn: string | null
    /** another title, year or episode by its name: last in the list, never played by itself */
    off?: boolean
    /** may be a title of the same name, or holds more than this episode */
    unsure?: boolean
}

/** a title's sources ask: a movie or one episode */
export interface Target {
    kind: "movie" | "show"
    imdb: string
    /** the viewers' word on its sources (memory.ts) */
    tmdb?: number
    season?: number
    episode?: number
}

// ---- the addon list

export function addons(): Addon[] {
    return store.get<Addon[]>("addons", [])
}

function save(list: Addon[]): void {
    store.set("addons", list)
}

/** reads the manifest and keeps the addon (a stremio link works too) */
export function addAddon(raw: string, ext?: string): Promise<Addon> {
    let url = address(raw)
    if (!/manifest\.json$/.test(url.split("?")[0])) url = url.replace(/\/$/, "") + "/manifest.json"
    return json({ url: url, timeout: 15 }).then(function (m: any) {
        if (!m || !m.id) throw new Error("not a stremio addon")
        const resources: string[] = (m.resources || []).map(function (r: any) { return typeof r === "string" ? r : r.name })
        const a: Addon = {
            url: url, id: m.id, name: m.name || m.id, resources: resources,
            types: m.types || [], idPrefixes: m.idPrefixes || [], on: true,
        }
        if (ext) a.ext = ext
        if (resources.indexOf("stream") < 0 && resources.indexOf("subtitles") < 0) throw new Error("this addon has no sources")
        const list = addons().filter(function (x) { return x.url !== url })
        list.push(a)
        save(list)
        return a
    })
}

export function removeAddon(url: string): void {
    save(addons().filter(function (x) { return x.url !== url }))
}

export function toggleAddon(url: string): void {
    save(addons().map(function (x) { if (x.url === url) x.on = !x.on; return x }))
}

function base(a: Addon): string { return a.url.replace(/\/manifest\.json$/, "") }

function provides(a: Addon, kind: string, id: string): boolean {
    return a.on && a.resources.indexOf("stream") >= 0
        && (!a.types.length || a.types.indexOf(kind) >= 0)
        && (!a.idPrefixes.length || a.idPrefixes.some(function (p) { return id.indexOf(p) === 0 }))
}

// ---- streams

/** the library's files of it, then every addon that serves it, side by side; one that fails or is slow is
 *  left out (a title without an imdb id: the library's only) */
export function streams(t: Target): Promise<Stream[]> {
    const kind = t.kind === "movie" ? "movie" : "series"
    const id = t.kind === "movie" ? t.imdb : t.imdb + ":" + t.season + ":" + t.episode
    const asked = t.imdb ? addons().filter(function (a) { return provides(a, kind, id) }) : []
    const own = library.streams(t)
    let skipped = 0
    return Promise.all(asked.map(function (a) {
        const key = "streams:" + a.url + ":" + id
        return store.cached(key, 600, function () {
            return json({ url: base(a) + "/stream/" + kind + "/" + encodeURIComponent(id) + ".json", timeout: 14, retries: 0 })
                .then(function (v: any) { return (v && v.streams) || [] })
        }).then(function (list: any[]) {
            return list.map(function (s) {
                const st = normalize(a.name, s)
                if (st === "torrent") { skipped++; return null }
                return st
            }).filter(function (s): s is Stream { return !!s })
        }, function (e) {
            console.warn("streams " + a.name + ": " + e)
            return [] as Stream[]
        })
    })).then(function (lists) {
        torrentsSkipped = skipped
        torrentsWhy = settings.all().torrents !== true ? "allow" : "server"
        const all: Stream[] = own.concat.apply(own, lists)
        return identOf(t, all).then(function (id) {
            // another title, year or episode goes last and never plays by itself. an unknown name too, but
            // only while something does match: foreign names must never sink everything
            const fits = all.map(function (s) { return s.share || !id ? "fine" : fit(id, fileName(s)) })
            const named = fits.some(function (f) { return f === "fine" || f === "unsure" })
            all.forEach(function (s, i) {
                s.off = fits[i] === "other" || (fits[i] === "unknown" && named)
                s.unsure = fits[i] === "unsure"
            })
            const ranked = rank(all)
            return t.tmdb ? memory.order(t.kind, t.tmdb, ranked, t.season, t.episode) : ranked
        })
    })
}

function fileName(s: Stream): string { return s.filename || s.title.split("\n")[0] }

let lastIdent: { key: string; id: Ident } | null = null
/** the title the last list was asked for: subtitles are read against it too */
export function identFor(t: Target): Ident | null {
    return lastIdent && lastIdent.key === identKey(t) ? lastIdent.id : null
}
function identKey(t: Target): string { return t.kind + ":" + t.tmdb + ":" + (t.season || 0) + ":" + (t.episode || 0) }

/** how a release of this title is recognised (core addons.rs ident); null when tmdb doesn't answer in time */
function identOf(t: Target, all: Stream[]): Promise<Ident | null> {
    const kind = t.kind, tmdbId = t.tmdb
    if (!tmdbId || !all.length) return Promise.resolve(null)
    const ready = identFor(t)
    if (ready) return Promise.resolve(ready)
    const soon = function <T>(p: Promise<T>, none: T): Promise<T> {
        return new Promise<T>(function (done) {
            const timer = setTimeout(function () { done(none) }, 2500)
            p.then(function (v) { clearTimeout(timer); done(v) }, function () { clearTimeout(timer); done(none) })
        })
    }
    return soon(tmdb.details(kind, tmdbId), null as tmdb.Details | null).then(function (d) {
        if (!d) return null
        const votes = d.votes || 0
        return Promise.all([
            soon(tmdb.namesakes(kind, d.title, tmdbId), []),
            t.season !== undefined && kind !== "movie" ? soon(tmdb.season(tmdbId, t.season).then(function (s) { return s.episodes }), []) : Promise.resolve([] as tmdb.Episode[]),
        ]).then(function (r) {
            const id: Ident = { titles: d.titles.slice(), not: [], year: d.year ? Number(d.year) : null, countries: d.isos || [], episode: null, others: [],
                // a name hardly anyone means says nothing about a file without a year
                namesakes: r[0].map(function (n) { return { year: n.year, known: n.votes >= 50 && n.votes * 5 >= votes } }) }
            r[1].forEach(function (e) {
                // "Episode 4" names nothing
                if (!e.episodeTitle || /^episode \d+$/i.test(e.episodeTitle)) return
                if (e.episode === t.episode) id.episode = e.episodeTitle
                else id.others.push(e.episodeTitle)
            })
            // a listed name can be another title's own ("the wonderfully weird world of gumball")
            const ask = doubtful(id, 2, all.filter(function (s) { return !s.share }).map(fileName)).slice(0, 6)
            return Promise.all(ask.map(function (name) {
                return soon(tmdb.namesakes(kind, name, tmdbId), []).then(function (l) {
                    if (!l.length) return
                    id.titles = id.titles.filter(function (x) { return !sameTitle(x, name) })
                    id.not.push(name)
                })
            })).then(function () {
                lastIdent = { key: identKey(t), id: id }
                return id
            })
        })
    })
}

let torrentsSkipped = 0
let torrentsWhy: "allow" | "server" = "allow"
/** torrent sources the last ask left out: torrents not allowed, or nowhere to play them (a browser) */
export function skippedTorrents(): number { return torrentsSkipped }
export function skippedWhy(): "allow" | "server" { return torrentsWhy }

/** a torrent source's info hash (infoHash, or a magnet link's btih), else null */
function hashOf(s: any): string | null {
    let hash = typeof s.infoHash === "string" ? s.infoHash : null
    if (!hash && typeof s.url === "string") {
        const m = /^magnet:\?.*xt=urn:btih:([0-9a-f]{40})/i.exec(s.url)
        if (m) hash = m[1]
    }
    return hash && /^[0-9a-f]{40}$/i.test(hash) ? hash.toLowerCase() : null
}

/** the streaming server's link for a torrent, the way stremio builds it: the file index (-1 = the server
 *  picks the biggest video), trackers as tr=, file name hints as f= */
export function torrentUrl(server: string, s: any, hash: string): string {
    const q: string[] = []
    const trackers: string[] = (s.sources || []).filter(function (t: any) { return typeof t === "string" })
    if (typeof s.url === "string" && s.url.indexOf("magnet:") === 0) {
        (s.url.match(/[?&]tr=[^&]+/g) || []).forEach(function (p: string) {
            try { trackers.push("tracker:" + decodeURIComponent(p.slice(4))) } catch (e) { /* a broken one */ }
        })
    }
    trackers.forEach(function (t) { q.push("tr=" + encodeURIComponent(t)) })
    ;(s.fileMustInclude || []).forEach(function (f: any) { if (typeof f === "string") q.push("f=" + encodeURIComponent(f)) })
    const idx = typeof s.fileIdx === "number" && s.fileIdx >= 0 ? s.fileIdx : -1
    return server + "/" + hash + "/" + idx + (q.length ? "?" + q.join("&") : "")
}

function normalize(addon: string, s: any): Stream | "torrent" | null {
    if (!s) return null
    const hash = typeof s.url === "string" && /^https?:/.test(s.url) ? null : hashOf(s)
    let url: string
    if (hash) {
        const server = engine.base()
        if (settings.all().torrents !== true || !server) return "torrent"
        url = torrentUrl(server, s, hash)
    } else if (typeof s.url === "string" && /^https?:/.test(s.url)) url = s.url
    else return null
    const hints = s.behaviorHints || {}
    // a <video> can't send the headers a proxied stream needs
    if (hints.proxyHeaders && hints.proxyHeaders.request) return null
    const name = s.name || ""
    const desc = s.description || s.title || ""
    const filename: string | null = hints.filename || null
    const text = name + "\n" + desc + "\n" + (filename || "")
    const st = parseRelease(text)
    st.addon = addon
    st.url = url
    st.torrent = !!hash
    const seed = /(?:👤|seeds?|seeders?)\s*:?\s*(\d+)/i.exec(text)
    st.seeders = seed ? parseInt(seed[1], 10) : null
    st.filename = filename
    st.title = filename || (desc.split("\n")[0] || name).trim()
    st.size = hints.videoSize || parseSize(text)
    st.bingeGroup = hints.bingeGroup || null
    const lower = text.toLowerCase()
    st.cached = hash ? null : text.indexOf("⚡") >= 0 || text.indexOf("+]") >= 0 || lower.indexOf("instant") >= 0 ? true
        : text.indexOf("⏳") >= 0 || lower.indexOf("download]") >= 0 || lower.indexOf("not ready") >= 0 ? false : null
    const svc = /\[(TB|RD|AD|PM|DL|ED|OC|PKP)\+?\]/.exec(text)
    st.service = svc ? svc[1].toUpperCase() : null
    return st
}

/** a streaming server answers there (stremio's server has /settings, as stremio web asks it) */
export function checkServer(url: string): Promise<void> {
    // noonix tv on a computer holds a new tv's first request while it asks there (a minute)
    return json({ url: url + "/settings", timeout: 65, retries: 0 }).then(function (v: any) {
        if (!v || typeof v !== "object") throw new Error("not a streaming server")
    })
}

// ---- ranking for this tv

declare const webapis: any

/** a full hd panel says so (samsung); lg's answer needs a service call, so it counts as 4k */
function fullHdPanel(): boolean {
    try { return typeof webapis !== "undefined" && webapis.productinfo && webapis.productinfo.isUdPanelSupported() === false } catch (e) { return false }
}

/** the tallest picture worth asking for here: the user's pick, else a full hd tv stays at 1080p and a speed
 *  check run here caps it to what the line carries. low memory mode never goes past 1080p */
export function maxResolution(): number {
    return Math.min(chosenResolution(), sessionCap)
}
function chosenResolution(): number {
    const q = look.quality()
    if (q !== "auto") return parseInt(q, 10)
    const tv = look.lowMemory || fullHdPanel() ? 1080 : 2160
    const line = speed.last()
    return line ? Math.min(tv, speed.fits(line.mbps)) : tv
}

/** the player's "lighter for now" taken: held until the app closes (never stored) */
let sessionCap = Infinity
export function capForNow(res: number): void { sessionCap = res }

/** the browser version: what its <video> says it takes ("" = no), asked once each */
const plays: { [type: string]: boolean } = {}
function browserPlays(type: string): boolean {
    if (!(type in plays)) {
        let ok = false
        try { ok = document.createElement("video").canPlayType(type) !== "" } catch (e) { /* no video element */ }
        plays[type] = ok
    }
    return plays[type]
}

/** what this tv's player is known to trip on */
function trouble(s: Stream): string | null {
    if (s.source === "CAM") return "cam"
    if (s.resolution > maxResolution()) return "level"
    if (platform.os === "browser") {
        // a browser decodes what it says it does: hevc and av1 only with the gpu's help, dolby and dts audio hardly
        if (s.codec === "HEVC" && !browserPlays('video/mp4; codecs="hvc1.1.6.L150.B0"')) return "codec"
        if (s.codec === "AV1" && !browserPlays('video/mp4; codecs="av01.0.08M.08"')) return "codec"
        const dolby = browserPlays('audio/mp4; codecs="ec-3"')
        if (s.audio.length && s.audio.every(function (a) { return /^(DTS|DTS-HD|TrueHD|Atmos)$/.test(a) || /^DD/.test(a) && !dolby })) return "audio"
    } else if (s.codec === "AV1" && (platform.os !== "webos" || platform.version < 6)) return "codec"
    // dolby vision with nothing under it: a tv without dv shows it purple and green
    if (s.hdr.length === 1 && s.hdr[0] === "DV") return "dv"
    // samsung dropped dts in 2018
    if (platform.os === "tizen" && s.audio.length && s.audio.every(function (a) { return a === "DTS" || a === "DTS-HD" })) return "audio"
    return null
}

function releaseText(s: Stream): string { return (s.filename || "") + "\n" + s.title }

export function rank(list: Stream[]): Stream[] {
    const seen: { [k: string]: boolean } = {}
    const set = settings.all()
    // the user's own patterns, then the ones of the extensions that are on
    const ext = store.get<{ preferred: string[]; excluded: string[] }>("extPatterns", { preferred: [], excluded: [] })
    const hidden = set.hidden.concat(ext.excluded).map(pattern).filter(function (r): r is RegExp { return !!r })
    const liked = set.preferred.concat(ext.preferred).map(pattern).filter(function (r): r is RegExp { return !!r })
    let out = list.filter(function (s) {
        const k = (s.filename || s.title) + "|" + s.size
        if (seen[k]) return false
        seen[k] = true
        s.warn = trouble(s)
        const t = releaseText(s)
        return s.warn !== "cam" && !hidden.some(function (r) { return r.test(t) })
    })
    // low memory mode leaves out what's above 1080p, but not your own files, nor when there's nothing else
    if (look.lowMemory) {
        const light = function (s: Stream): boolean { return s.resolution <= 1080 }
        if (out.some(light)) out = out.filter(function (s) { return light(s) || !!s.share })
    }
    const score = function (s: Stream): number {
        let n = s.off ? -1e9 : 0
        // your own file first, as the core's local ones
        if (s.share) n += 1e8
        if (!s.warn) n += 1e7
        if (s.cached === true) n += 4e6
        // a torrent comes after the links that are ready: it has to find people first; nearly nobody sharing, or nobody says how many, last
        // (below what any resolution adds, as the core's tier does: a 4k copy nobody shares stalls)
        else if (s.torrent) n += s.seeders === null || s.seeders < 3 ? -3e6 : 1e6 + Math.min(s.seeders || 0, 500) * 100
        else if (s.cached === null) n += 2e6
        // may be a namesake's, or two episodes in one file
        if (s.unsure) n -= 25e5
        n += Math.min(s.resolution, maxResolution()) * 1000
        // over the limit: the closest one first
        if (s.warn === "level") n -= s.resolution * 10
        if (s.hdr.length && s.hdr[0] !== "DV" || s.hdr.length > 1) n += 500
        // a liked pattern lifts it within its tier (resolutions are 360000 apart), the first one most
        const t = releaseText(s)
        for (let i = 0; i < liked.length; i++) if (liked[i].test(t)) { n += (liked.length - i) * 1000; break }
        if (s.source === "Remux") n -= 200 // a remux is huge for what a tv's wifi can carry
        // bigger is better within a tier, to about 40 gb
        n += Math.min(s.size || 0, 40 * 1073741824) / 1073741824
        return n
    }
    out.sort(function (a, b) { return score(b) - score(a) })
    return out
}

export function sizeText(n: number | null): string {
    if (!n) return ""
    return n >= 1073741824 ? (n / 1073741824).toFixed(1) + " GB" : Math.round(n / 1048576) + " MB"
}
