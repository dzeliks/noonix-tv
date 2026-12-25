// is this file (or subtitle) the title we want? the tv's port of the core's ident.rs: the title's names,
// the year, a country tag, and a show's episode names. pure, the tests run it under node on the cases the
// core passes too (core/fixtures/title-fits.json)

/** other = another title or episode by its own words, unknown = a name we don't know (a foreign one, or
 *  another title), unsure = may be a namesake, or holds more than this episode */
export type Fit = "fine" | "unsure" | "unknown" | "other"

export interface Ident {
    titles: string[]
    /** names that belong to another title */
    not: string[]
    year: number | null
    /** iso countries, as tmdb gives them ("US", "GB") */
    countries: string[]
    namesakes: { year: number | null; known: boolean }[]
    episode: string | null
    others: string[]
}

export function words(t: string): string[] {
    // no \p{L} before chromium 64: everything past latin-1's signs counts as a letter, general punctuation doesn't
    return t.toLowerCase().replace(/&/g, " and ").replace(/['\u2019]/g, "").split(/[^0-9a-z\u00c0-\u1fff\u2c00-\u2dff\u3041-\uffff]+/)
        .filter(function (w) { return !!w })
}

function core(v: string[]): string {
    return v.filter(function (x) { return x !== "the" && x !== "a" && x !== "an" }).join(" ")
}

export function sameTitle(a: string, b: string): boolean {
    const x = core(words(a))
    return !!x && x === core(words(b))
}

const EPISODE = /\b(s\d{1,2}[ .]?e\d{1,4}|s\d{1,2}\b|\d{1,2}x\d{2,3}|season\s?\d|complete)/i
const ONE = /\b(?:s\d{1,2}[ .]?e|\d{1,2}x)(\d{1,4})(?:(?:-e?|\s-\s?e|\s?e)(\d{2,4})\b)?/i
const QUALITY = /\b(2160p|1080[pi]|720p|576p|480p|4k|uhd|web-?dl|web-?rip|web|blu-?ray|bdrip|remux|hdtv|dvdrip|amzn|dsnp|nf|hmax|x26[45]|h ?26[45]|hevc)\b/i

function plain(name: string): string {
    return name.slice(name.lastIndexOf("/") + 1).replace(/[._]/g, " ").replace(/^\s*(\[[^\]]*\]|www\.\S+\s*-?)\s*/i, "")
}

/** the release's own name and year, from the front of the file name */
export function named(raw: string): { words: string[]; year: number | null; country: string | null } | null {
    const name = plain(raw)
    const cuts = [name.search(EPISODE), name.search(QUALITY)].filter(function (i) { return i >= 0 })
    if (!cuts.length) return null
    let head = name.slice(0, Math.min.apply(null, cuts))
    let year: number | null = null
    const y = /^(.*[^0-9a-z])(19[2-9]\d|20[0-4]\d)[^0-9a-z]*$/i.exec(head)
    if (y) { year = parseInt(y[2], 10); head = y[1] }
    const w = words(head)
    let country: string | null = null
    while (w.length > 1 && /^(us|uk|au|nz|ca)$/.test(w[w.length - 1])) country = w.pop() || null
    return w.length ? { words: w, year: year, country: country } : null
}

function episodeWords(raw: string): string[] {
    const name = plain(raw)
    const m = ONE.exec(name)
    if (!m) return []
    const rest = name.slice(m.index + m[0].length)
    const q = rest.search(QUALITY)
    return words(q >= 0 ? rest.slice(0, q) : rest)
}

/** more than one episode in the file, by its tag */
export function range(raw: string): boolean {
    const m = ONE.exec(plain(raw))
    if (!m || !m[2]) return false
    const a = parseInt(m[1], 10), b = parseInt(m[2], 10)
    return b > a && b - a < 30
}

function startsWith(w: string[], n: string[]): boolean {
    return n.length > 0 && n.length <= w.length && n.every(function (x, i) { return w[i] === x })
}

/** w taken apart completely into episode names: which ones, null when a word is left over */
function splitNames(w: string[], names: string[][]): number[] | null {
    if (!w.length) return []
    if (w[0] === "and" && w.length > 1) {
        const v = splitNames(w.slice(1), names)
        if (v) return v
    }
    for (let i = 0; i < names.length; i++) {
        if (!startsWith(w, names[i])) continue
        const rest = splitNames(w.slice(names[i].length), names)
        if (rest) return [i].concat(rest)
    }
    return null
}

function episodeFit(id: Ident, raw: string): Fit | null {
    if (!id.episode && !id.others.length) return null
    const own = words(id.episode || "")
    const w = episodeWords(raw)
    if (w.length) {
        const names = [own].concat(id.others.map(words).filter(function (o) { return o.join(" ") !== own.join(" ") }))
        const found = splitNames(w, names)
        if (found) return found.indexOf(0) < 0 ? "other" : found.length === 1 ? "fine" : "unsure"
        if (own.length && (" " + w.join(" ") + " ").indexOf(" " + own.join(" ") + " ") >= 0 && !range(raw)) return "fine"
    }
    return range(raw) ? "unsure" : null
}

/** a name against this title: another year, another country of two titles sharing the name, another episode */
export function fit(id: Ident, raw: string): Fit {
    const ep = episodeFit(id, raw)
    if (ep === "other") return "other"
    const n = named(raw)
    if (!n || !id.titles.length) return ep || "fine"
    const own = core(n.words)
    const is = function (t: string): boolean { return core(words(t)) === own }
    if (id.not.some(is)) return "other"
    if (n.year !== null && id.year !== null) {
        const a = n.year
        if (Math.abs(a - id.year) > 1 || (a !== id.year && id.namesakes.some(function (s) { return s.year === a }))) return "other"
    }
    if (!id.titles.some(is)) return "unknown"
    if (id.namesakes.length) {
        const c = n.country === "uk" ? "GB" : n.country ? n.country.toUpperCase() : null
        if (c && id.countries.length && id.countries.indexOf(c) < 0) return "other"
        const sure = n.year !== null || c !== null || ep === "fine"
        if (!sure && id.namesakes.some(function (s) { return s.known })) return "unsure"
    }
    return ep || "fine"
}

/** the listed names some file goes by that aren't the title's first two: worth a look whose they are */
export function doubtful(id: Ident, main: number, names: string[]): string[] {
    const firsts = id.titles.slice(0, main).map(function (t) { return core(words(t)) })
    const out: string[] = []
    names.forEach(function (raw) {
        const n = named(raw)
        if (!n) return
        const own = core(n.words)
        if (firsts.indexOf(own) >= 0) return
        const t = id.titles.slice(main).filter(function (x) { return core(words(x)) === own })[0]
        if (t && out.indexOf(t) < 0) out.push(t)
    })
    return out
}

/** "dl" out of "WEB-DL.mkv" is nobody's group */
export function realGroup(g: string): boolean {
    const l = g.toLowerCase()
    return !!l && !(/\d/.test(l) && /^[se]*\d*$/.test(l)) && !/^(dl|rip|hd|ma|ray|hdr|hdma|x264|x265|h264|h265|1080p|2160p|720p)$/.test(l)
}

/** who made a release: its group, or its make when the name carries none ("~show|1080p amzn web dl") */
export function family(raw: string): string | null {
    const m = /-([a-z0-9]{2,})(?:\[[^\]]*\])?(?:\.[a-z0-9]{2,4})?$/i.exec(raw)
    if (m && realGroup(m[1])) return m[1].toLowerCase()
    const name = plain(raw).replace(/ (mkv|mp4|avi|m4v|ts)$/, "")
    const n = named(raw), q = name.search(QUALITY)
    if (!n || q < 0) return null
    const tail = words(name.slice(q))
    return tail.length >= 2 ? "~" + n.words.join(" ") + "|" + tail.join(" ") : null
}
