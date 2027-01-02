// subtitles a video doesn't have (core subtitles.rs, cut down): opensubtitles.org (keyless), stremio's
// opensubtitles addon and the user's own subtitle addons, all at once, each within SOURCE_WAIT; srt/vtt
// parsed here and drawn by the player, so avplay and <video> alike
import { bytes, json } from "./http"
import { spoken } from "./beside"
import { decode } from "./charset"
import * as store from "./store"
import * as sources from "./sources"
import * as shares from "./shares"
import { tr } from "../i18n"
import { Ident, family, fit as titleFit, range } from "./ident"

export interface Found { id: string; lang: string; url: string; name: string; addon: string; downloads?: number; /** a file next to the video on its share */ own?: boolean
    /** only the foreign lines: offered, never put on by itself */ aside?: boolean; /** for the hard of hearing */ hi?: boolean }
export interface Lang { code: string; name: string }
export interface Cue { start: number; end: number; text: string }

declare const __VERSION__: string

const opensubs = "https://opensubtitles-v3.strem.io"
// the legacy rest api: no key; its own user agent header (a browser can't set the real one)
const org = "https://rest.opensubtitles.org/search/"
const agent = "NoonixTV v" + (typeof __VERSION__ !== "undefined" ? __VERSION__ : "tv")
/** a source slower than this is left out (seconds) */
const SOURCE_WAIT = 5

// the languages (core stremio.rs LANGUAGE_NAMES, the same list and order as the other builds), as
// 639-1 codes; "balkan" counts serbian, croatian, bosnian and montenegrin as one, "original" (audio
// only) is the title's own language
const names: [string, string][] = [
    ["en", "English"], ["sr", "Serbian"], ["hr", "Croatian"], ["bs", "Bosnian"], ["de", "German"], ["fr", "French"],
    ["es", "Spanish"], ["it", "Italian"], ["pt", "Portuguese"], ["ru", "Russian"], ["uk", "Ukrainian"], ["pl", "Polish"],
    ["hi", "Hindi"], ["ja", "Japanese"], ["ko", "Korean"], ["zh", "Chinese"], ["tr", "Turkish"], ["cs", "Czech"],
    ["hu", "Hungarian"], ["nl", "Dutch"], ["sv", "Swedish"], ["da", "Danish"], ["no", "Norwegian"], ["fi", "Finnish"],
    ["el", "Greek"], ["ro", "Romanian"], ["bg", "Bulgarian"], ["sl", "Slovenian"], ["mk", "Macedonian"],
    ["lt", "Lithuanian"], ["ar", "Arabic"], ["he", "Hebrew"], ["th", "Thai"], ["vi", "Vietnamese"],
]
// what files and addons call them (core stremio.rs LANGS + iso639_tags)
const tags: { [code: string]: string[] } = {
    en: ["eng", "english"], sr: ["srp", "scc", "serbian", "srpski"], hr: ["hrv", "scr", "croatian", "hrvatski"], bs: ["bos", "bosnian", "bosanski"],
    de: ["ger", "deu", "german"], fr: ["fre", "fra", "french", "vff", "truefrench"], es: ["spa", "spanish", "latino", "castellano"],
    it: ["ita", "italian"], pt: ["por", "pob", "portuguese"], ru: ["rus", "russian"], uk: ["ukr", "ukrainian"], pl: ["pol", "polish"],
    hi: ["hin", "hindi"], ja: ["jpn", "japanese"], ko: ["kor", "korean"], zh: ["chi", "zho", "chinese", "mandarin"],
    tr: ["tur", "turkish"], cs: ["cze", "ces", "czech"], hu: ["hun", "hungarian"], nl: ["dut", "nld", "dutch"],
    sv: ["swe", "swedish"], da: ["dan", "danish"], no: ["nor", "nob", "norwegian"], fi: ["fin", "finnish"],
    el: ["gre", "ell", "greek"], ro: ["rum", "ron", "romanian"], bg: ["bul", "bulgarian"], sl: ["slv", "slovenian", "slovenski"],
    mk: ["mac", "mkd", "macedonian", "makedonski"], lt: ["lit", "lithuanian"], ar: ["ara", "arabic"], he: ["heb", "hebrew"],
    th: ["tha", "thai"], vi: ["vie", "vietnamese"],
}
tags.balkan = ["cnr", "montenegrin"].concat(tags.sr, tags.hr, tags.bs, ["sr", "hr", "bs"])

/** the lines to pick from, in the order the other builds show them: the top ones, then a to z */
export function options(subtitles: boolean): Lang[] {
    const top = ["en"].concat(subtitles ? [] : ["original"], ["balkan"])
    const rest = names.filter(function (n) { return top.indexOf(n[0]) < 0 })
        .map(function (n) { return { code: n[0], name: tr(n[1]) } })
        .sort(function (a, b) { return a.name < b.name ? -1 : a.name > b.name ? 1 : 0 })
    return top.map(function (c) { return { code: c, name: languageName(c) } }).concat(rest)
}

export function matches(choice: string, lang: string): boolean {
    const l = lang.toLowerCase()
    return l === choice || (tags[choice] || []).indexOf(l) >= 0
}

export function languageName(lang: string): string {
    if (lang === "original") return tr("Original language")
    if (lang === "balkan") return tr("Balkan (Serbian, Bosnian, Croatian)")
    if (lang === "und") return tr("Unknown")
    for (let i = 0; i < names.length; i++) if (matches(names[i][0], lang)) return tr(names[i][1])
    return lang.toUpperCase()
}

/** a file's own track in that language: by its code, else by the name in its label */
export function trackIn(choice: string, t: { label: string; lang: string }): boolean {
    const l = t.label.toLowerCase()
    if (matches(choice, t.lang.split(/[^a-z]/)[0]) || matches(choice, l.split(/[^a-z]/)[0])) return true
    // by name, in english too ("Serbian" in a label on a tv set to serbian)
    const n = names.filter(function (x) { return x[0] === choice })[0]
    return l.indexOf(languageName(choice).toLowerCase()) >= 0 || (!!n && l.indexOf(n[1].toLowerCase()) >= 0)
}

/** a track's language as a code of this list ("" when it can't be told) */
export function codeOf(t: { label: string; lang: string }): string {
    for (let i = 0; i < names.length; i++) if (trackIn(names[i][0], t)) return names[i][0]
    return ""
}

/** the pick before 1.4.0 (one, as a 639-2 code) as a code of this list */
function fromOld(old: string): string {
    if (!old) return ""
    if (old === "srp") return "balkan"
    for (const c in tags) if (c !== "balkan" && (c === old || tags[c].indexOf(old) >= 0)) return c
    return ""
}

/** the audio languages, best first: the first a video has plays. none: as the file starts */
export function audios(): string[] {
    const l = store.get<string[] | null>("audioLangs", null)
    if (l) return l
    const old = fromOld(store.get<string>("audioLang", ""))
    return old ? [old] : []
}
export function setAudios(l: string[]): void { store.set("audioLangs", l) }

/** the subtitle languages, best first: the first one a video has (or can get) turns on. none: off */
export function choices(): string[] {
    const l = store.get<string[] | null>("subLangs", null)
    if (l) return l
    return [fromOld(store.get<string>("subLang", "")), fromOld(store.get<string>("subLang2", ""))].filter(function (c, i, a) { return !!c && a.indexOf(c) === i })
}
export function setChoices(l: string[]): void { store.set("subLangs", l) }

/** ticks a language on (last in the order) or off */
export function toggled(l: string[], code: string): string[] {
    const i = l.indexOf(code)
    return i >= 0 ? l.filter(function (c) { return c !== code }) : l.concat([code])
}

/** the one at `from` to the place `to` */
export function moved(l: string[], from: number, to: number): string[] {
    const out = l.slice()
    out.splice(to, 0, out.splice(from, 1)[0])
    return out
}

/** what the language lists show: the chosen ones in order, then the rest with `loose` (just taken off) on top */
export function ordered(subtitles: boolean, chosen: string[], loose: string[]): { chosen: Lang[]; rest: Lang[] } {
    const all = options(subtitles)
    const at = function (codes: string[]): Lang[] {
        return codes.map(function (c) { return all.filter(function (o) { return o.code === c })[0] }).filter(function (o) { return !!o })
    }
    const first = loose.filter(function (c) { return chosen.indexOf(c) < 0 })
    return { chosen: at(chosen), rest: at(first).concat(all.filter(function (o) { return chosen.indexOf(o.code) < 0 && first.indexOf(o.code) < 0 })) }
}

/** "English, Original language" */
export function summary(l: string[], none: string): string {
    return l.length ? l.map(languageName).join(", ") : none
}

/** the languages the subtitle choices stand for ("balkan" is three) */
function wantedCodes(): string[] {
    const out: string[] = []
    choices().forEach(function (c) {
        (c === "balkan" ? ["sr", "hr", "bs"] : [c]).forEach(function (x) { if (out.indexOf(x) < 0) out.push(x) })
    })
    return out
}

/** opensubtitles.org's id for a language (639-2/b; serbian is its own "scc") */
function orgCode(c: string): string { return c === "sr" ? "scc" : (tags[c] || [])[0] || "" }

/** its gzip link as plain text (asked for as utf-8, it mostly sends the file as it was saved: load sorts it out) */
export function orgPlain(link: string): string {
    const m = /^(https:\/\/dl\.opensubtitles\.org\/[a-z]{2}\/download\/src-api\/vrf-[0-9a-f]+\/)(?:sid-[^\/]+\/)?filead\/(\d+)\.gz$/.exec(link || "")
    return m ? m[1] + "subencoding-utf8/file/" + m[2] : ""
}

function within<T>(p: Promise<T>, secs: number, none: T): Promise<T> {
    return new Promise<T>(function (resolve) {
        const t = window.setTimeout(function () { resolve(none) }, secs * 1000)
        p.then(function (v) { clearTimeout(t); resolve(v) }, function () { clearTimeout(t); resolve(none) })
    })
}

/** one language from opensubtitles.org, kept small (the cache lives in localStorage) */
function orgLang(imdb: string, season: number | undefined, episode: number | undefined, code: string): Promise<Found[]> {
    const num = ("0000000" + imdb.replace(/^tt/, "")).slice(-Math.max(7, imdb.length - 2))
    const path = (season && episode ? "episode-" + episode + "/imdbid-" + num + "/season-" + season : "imdbid-" + num) + "/sublanguageid-" + orgCode(code)
    return store.cached("orgsubs:" + path, 6 * 3600, function () {
        return json({ url: org + path, headers: { "X-User-Agent": agent }, timeout: SOURCE_WAIT, retries: 0 }).then(function (v: any) {
            return (Array.isArray(v) ? v : []).map(function (x: any): Found {
                return { id: "org:" + x.IDSubtitleFile, lang: code, url: orgPlain(x.SubDownloadLink), name: ((x.MovieReleaseName || "") + " " + (x.SubFileName || "")).trim(),
                         addon: "OpenSubtitles.org", downloads: parseInt(x.SubDownloadsCnt, 10) || 0 }
            }).filter(function (f: Found) { return !!f.url })
        })
    })
}

/** every subtitle the sources know for it; a slow or broken one is left out. part: what's in so far,
 *  after each source answers (the player picks from it before the slow ones are done) */
export function find(t: sources.Target, part?: (sofar: Found[]) => void): Promise<Found[]> {
    const kind = t.kind === "movie" ? "movie" : "series"
    const id = t.kind === "movie" ? t.imdb : t.imdb + ":" + (t.season || 0) + ":" + (t.episode || 0)
    const bases = [{ base: opensubs, name: "OpenSubtitles" }].concat(sources.addons().filter(function (a) {
        return a.on && a.resources.indexOf("subtitles") >= 0 && a.url.indexOf(opensubs) < 0
    }).map(function (a) { return { base: a.url.replace(/\/manifest\.json$/, ""), name: a.name } }))
    const out: Found[] = []
    const seen: { [u: string]: boolean } = {}
    const add = function (l: Found[]): void {
        l.forEach(function (f: Found) { if (!seen[f.url]) { seen[f.url] = true; out.push(f) } })
        if (part && l.length) part(out.slice())
    }
    const asks: Promise<void>[] = wantedCodes().filter(orgCode).map(function (c) {
        return within(orgLang(t.imdb, t.season, t.episode, c), SOURCE_WAIT, [] as Found[]).then(add)
    })
    bases.forEach(function (b) {
        asks.push(within(store.cached("subs:" + b.base + ":" + id, 3600, function () {
            return json({ url: b.base + "/subtitles/" + kind + "/" + encodeURIComponent(id) + ".json", timeout: SOURCE_WAIT, retries: 0 })
        }).then(function (v: any) {
            return ((v && v.subtitles) || []).filter(function (s: any) { return s && s.url && /^https?:/.test(s.url) }).map(function (s: any): Found {
                return { id: String(s.id || s.url), lang: String(s.lang || "und").toLowerCase(), url: s.url, name: s.subtitleFileName || s.movieReleaseName || "", addon: b.name }
            })
        }), SOURCE_WAIT, [] as Found[]).then(add))
    })
    return Promise.all(asks).then(function () { return out })
}

function words(s: string): string[] {
    return s.toLowerCase().replace(/\.[a-z0-9]{2,4}$/, "").split(/[^a-z0-9]+/).filter(function (w) { return w.length > 1 })
}

/** of one language, the closest to the release playing first (same group and source: the timing fits) */
export function best(found: Found[], choice: string, release: string, id?: Ident | null): Found[] {
    return found.filter(function (f) { return matches(choice, f.lang) })
        .map(function (f, i) { return { f: f, s: fit(f, release, id), i: i } })
        // the same fit: the more downloaded (opensubtitles.org says), then the source's own order
        .sort(function (a, b) { return b.s - a.s || (b.f.downloads || 0) - (a.f.downloads || 0) || a.i - b.i })
        .map(function (x) { return x.f })
}

/** how close a subtitle's name is to the release playing: words in common. one of another episode, or for
 *  two episodes in one file, goes last (the sites count some shows in another order) */
export function fit(f: Found, release: string, id?: Ident | null): number {
    if (f.own) return f.aside ? -50 : f.hi ? 990 : 1000
    const mine = words(release)
    const theirs = words(f.name)
    let n = 0
    if (f.name && ((id && titleFit(id, f.name) === "other") || range(f.name) !== range(release))) n -= 30
    // made by the same group: its timing fits
    const a = family(release), b = family(f.name)
    if (a && a === b && a.charAt(0) !== "~") n += 8
    for (let i = 0; i < theirs.length; i++) if (mine.indexOf(theirs[i]) >= 0) n++
    return n
}

/** told from the text, serbian, croatian and bosnian are one: the viewer's own of them */
function ownBalkan(code: string): string {
    const l = ["sr", "hr", "bs"]
    if (l.indexOf(code) < 0 || choices().some(function (c) { return matches(c, code) })) return code
    return choices().filter(function (c) { return l.indexOf(c) >= 0 })[0] || code
}

/** the subtitle files that came with a share's video. the language from the name, else from what's written in them */
export function near(path: string): Promise<Found[]> {
    return shares.subtitles(path).then(function (l) {
        const out = l.map(function (x): Found {
            return { id: x.path, lang: codeOf({ label: "", lang: x.tag }) || "und", url: x.path, name: x.name, addon: "Network share", own: true, aside: x.forced, hi: x.hi }
        })
        // a folder can hold thirty of them, and an ftp server takes only so many connections
        const odd = out.filter(function (f) { return f.lang === "und" }).slice(0, 8)
        const lane = function (): Promise<void> {
            const f = odd.shift()
            if (!f) return Promise.resolve()
            return load(f.url, "").then(function (cues) {
                f.lang = ownBalkan(spoken(cues.map(function (c) { return c.text }).join("\n"))) || "und"
            }, function (e: Error) {
                // nothing to show in it. one that didn't come through stays, it may the next time
                if (e && e.message === "no cues") out.splice(out.indexOf(f), 1)
            }).then(lane)
        }
        return Promise.all([lane(), lane(), lane()]).then(function () { return out })
    })
}

/** the file next to the video that goes on before anything else: in the first of these languages that has one */
export function leading(found: Found[], order: string[]): Found | null {
    for (let k = 0; k < order.length; k++) {
        const hit = best(found.filter(function (f) { return !!f.own && !f.aside }), order[k], "")[0]
        if (hit) return hit
    }
    return null
}

/** made for another cut or episode: lines well past the video's end, or none in its last quarter */
export function otherCut(cues: Cue[], duration: number): boolean {
    const last = cues.length ? cues[cues.length - 1].end : 0
    return duration >= 600 && (last > duration + 90 || last < duration * 0.75)
}

const parsed: { [url: string]: Cue[] } = {}

/** lang: what it should be in, for a file that isn't utf-8 ("" = told from the text) */
export function load(url: string, lang: string): Promise<Cue[]> {
    if (parsed[url]) return Promise.resolve(parsed[url])
    return (shares.isShare(url) ? shares.playUrl(url) : Promise.resolve(url)).then(function (u) { return bytes({ url: u, timeout: 20, retries: 1 }) }).then(function (b) {
        const code = codeOf({ label: "", lang: lang.toLowerCase() })
        let text = decode(b, code)
        const said = code ? "" : spoken(text)
        if (said) text = decode(b, said)
        const cues = parse(unmangle(text))
        if (!cues.length) throw new Error("no cues")
        parsed[url] = cues
        return cues
    })
}

/** saved with � where its letters were: nothing brings them back */
export function ruined(cues: Cue[]): boolean {
    let n = 0
    for (let i = 0; i < cues.length && n < 3; i++) if (cues[i].text.indexOf("\ufffd") >= 0) n++
    return n >= 3
}

// cp1252's 0x80-0x9f, as the characters they turn into
const cp1252: { [ch: string]: number } = {
    "\u20ac": 0x80, "\u201a": 0x82, "\u0192": 0x83, "\u201e": 0x84, "\u2026": 0x85, "\u2020": 0x86, "\u2021": 0x87, "\u02c6": 0x88,
    "\u2030": 0x89, "\u0160": 0x8a, "\u2039": 0x8b, "\u0152": 0x8c, "\u017d": 0x8e, "\u2018": 0x91, "\u2019": 0x92, "\u201c": 0x93,
    "\u201d": 0x94, "\u2022": 0x95, "\u2013": 0x96, "\u2014": 0x97, "\u02dc": 0x98, "\u2122": 0x99, "\u0161": 0x9a, "\u203a": 0x9b,
    "\u0153": 0x9c, "\u017e": 0x9e, "\u0178": 0x9f,
}

/** utf-8 that was read as cp1252 and saved again ("â™ª" for "♪"): put back; anything else stays */
export function unmangle(text: string): string {
    if (!/[\u00c2-\u00f4][\u0080-\u00bf\u0152-\u2122]/.test(text)) return text
    let enc = ""
    for (let i = 0; i < text.length; i++) {
        const c = text.charCodeAt(i)
        const b = c < 0x100 ? c : cp1252[text.charAt(i)]
        // a real character past latin-1: not mangled after all
        if (b === undefined) return text
        enc += b < 0x80 && b !== 0x25 ? text.charAt(i) : "%" + (b < 16 ? "0" : "") + b.toString(16)
    }
    try { return decodeURIComponent(enc) } catch (e) { return text }
}

function secs(t: string): number {
    const m = /(?:(\d+):)?(\d+):(\d+)[,.](\d+)/.exec(t)
    if (!m) return -1
    return (m[1] ? parseInt(m[1], 10) * 3600 : 0) + parseInt(m[2], 10) * 60 + parseInt(m[3], 10) + parseInt((m[4] + "00").slice(0, 3), 10) / 1000
}

const ad = /opensubtitles\.(org|com)|osdb\.link|advertise your product|become vip member|opensubtitles v3\+/i

/** ass and ssa: the words of their lines, without the styles */
function parseAss(text: string): Cue[] {
    const out: Cue[] = []
    text.split("\n").forEach(function (l) {
        const m = /^Dialogue:[^,]*,([^,]*),([^,]*),(?:[^,]*,){6}(.*)$/.exec(l)
        // \p draws shapes
        if (!m || /\{[^}]*\\p[1-9]/.test(m[3])) return
        const start = secs(m[1]), end = secs(m[2])
        const body = m[3].replace(/\{[^}]*\}/g, "").replace(/\\[Nn]/g, "\n").replace(/\\h/g, " ").trim()
        // effects put the same line there several times
        if (start < 0 || end <= start || !body || ad.test(body) || out.slice(-50).some(function (c) { return c.start === start && c.text === body })) return
        out.push({ start: start, end: end, text: body })
    })
    return out
}

/** the old .sub that counts frames ("{120}{180}Hello|there"). only with its speed on the first line: a tv doesn't say the video's */
function parseFrames(text: string): Cue[] {
    const out: Cue[] = []
    let fps = 0
    text.split("\n").forEach(function (l) {
        const m = /^\s*\{(\d+)\}\{(\d*)\}(.*)$/.exec(l)
        if (!m) return
        const from = parseInt(m[1], 10), to = parseInt(m[2], 10) || 0
        if (!fps) { if (from <= 1) fps = parseFloat(m[3].replace(",", ".")) || 0; return }
        const body = m[3].replace(/\{[^}]*\}/g, "").replace(/\|/g, "\n").trim()
        if (body && !ad.test(body)) out.push({ start: from / fps, end: to > from ? to / fps : from / fps + 3, text: body })
    })
    return out
}

/** srt, vtt, ass, ssa or a .sub in frames */
export function parse(text: string): Cue[] {
    text = text.replace(/^\ufeff/, "").replace(/\r/g, "")
    const byStart = function (a: Cue, b: Cue): number { return a.start - b.start }
    if (/^\s*\[Script Info\]/i.test(text)) return parseAss(text).sort(byStart)
    if (/^\s*\{\d+\}\{\d*\}/.test(text)) return parseFrames(text).sort(byStart)
    const out: Cue[] = []
    const blocks = text.split(/\n\s*\n/)
    for (let i = 0; i < blocks.length; i++) {
        const lines = blocks[i].split("\n").filter(function (l) { return l.trim() !== "" })
        let k = 0
        while (k < lines.length && lines[k].indexOf("-->") < 0) k++
        if (k >= lines.length) continue
        const parts = lines[k].split("-->")
        const start = secs(parts[0]), end = secs(parts[1])
        if (start < 0 || end <= start) continue
        const body = lines.slice(k + 1).join("\n")
            .replace(/<[^>]+>/g, "").replace(/\{\\[^}]*\}/g, "")
            .replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&nbsp;/g, " ").trim()
        // a site's own line slipped in ("advertise with us", an addon's banner)
        if (body && !ad.test(body)) out.push({ start: start, end: end, text: body })
    }
    return out.sort(byStart)
}

/** the line(s) showing at t */
export function at(cues: Cue[], t: number): string {
    let lo = 0, hi = cues.length - 1, hit = -1
    while (lo <= hi) {
        const m = (lo + hi) >> 1
        if (cues[m].start <= t) { hit = m; lo = m + 1 } else hi = m - 1
    }
    const out: string[] = []
    // overlapping cues: the few before the last start can still be on
    for (let i = hit; i >= 0 && i > hit - 4; i--) if (cues[i].end > t) out.unshift(cues[i].text)
    return out.join("\n")
}
