// the subtitle files that came with a video on a share (core beside.rs: the same rules, both pass
// core/fixtures/beside.json): which ones are its own goes by their names, the language by the name too or
// else by what's written in them

export const VIDEO = /\.(mkv|mp4|m4v|avi|mov|wmv|webm|ts|m2ts|mpg|mpeg|ogv|flv)$/i
const KINDS = /\.(srt|vtt|ass|ssa|sub)$/
/** folders next to a video that hold its subtitles */
export const FOLDERS = /^(subs?|subtitles?|titlovi|titl|prevodi?)$/i

/** words in a name that say something else than the language */
const marks = ["forced", "sdh", "hi", "cc", "full", "default", "utf", "sub", "subs", "subtitles", "latn", "latin", "lat", "latinica", "cyrl", "cyr", "cirilica",
    "br", "us", "gb", "rs", "hans", "hant", "cn", "tw"]

export interface Near {
    name: string
    /** the word that may be its language ("sr", "english"), "" when the name doesn't say */
    tag: string
    /** only the lines in foreign languages */
    forced: boolean
    /** for the hard of hearing */
    hi: boolean
}

function has(l: string[], w: string): boolean { return l.indexOf(w) >= 0 }
function wordsOf(s: string): string[] { return s.split(/[^a-z\u00c0-\u024f\u0400-\u04ff]+/).filter(function (w) { return !!w }) }
export function stem(name: string): string { return name.replace(/\.[^.]*$/, "") }

function said(text: string): { word: string; more: boolean; forced: boolean; hi: boolean } {
    const all = wordsOf(text)
    const words = all.filter(function (w) { return !has(marks, w) })
    return { word: words.length ? words[words.length - 1] : "", more: words.length > 1, forced: has(all, "forced"), hi: has(all, "sdh") || has(all, "hi") || has(all, "cc") }
}

/** what comes after the video's name in a file's ("Show 1" isn't in "Show 10"), null when it isn't there */
function after(bare: string, video: string): string | null {
    if (bare.slice(0, video.length) !== video) return null
    const c = bare.charAt(video.length)
    return c && (/\d/.test(c) || c.toLowerCase() !== c.toUpperCase()) ? null : bare.slice(video.length)
}

/** season, episode and the last one of a double, and where the name goes on after it */
function episode(lower: string): { is: string; end: number } | null {
    const m = /(?:^|[^a-z0-9])s(\d{1,2})[ ._-]?e(\d{1,3})(?:-?e(\d{1,3}))?/.exec(lower)
    if (m) return { is: [+m[1], +m[2], +(m[3] || 0)].join("x"), end: m.index + m[0].length }
    const x = /(?:^|[^a-z0-9])(\d{1,2})x(\d{2,3})(?=[^a-z0-9]|$)/.exec(lower)
    return x ? { is: [+x[1], +x[2], 0].join("x"), end: x.index + x[0].length } : null
}

/** of a folder's files, the subtitles that go with a video: named after it, of the same episode, or any when
 *  it's the only video. videos: what's in the video's own folder */
export function matching(video: string, videos: string[], files: string[]): Near[] {
    const lower = video.toLowerCase()
    const own = stem(lower)
    const others = videos.map(function (v) { return v.toLowerCase() })
        .filter(function (v) { return VIDEO.test(v) && v !== lower && v.indexOf("sample") < 0 }).map(stem)
    const mine = episode(own)
    const low = files.map(function (f) { return f.toLowerCase() })
    const out: Near[] = []
    low.forEach(function (f, i) {
        if (f.charAt(0) === "." || !KINDS.test(f)) return
        const bare = stem(f)
        // pictures, with their times in the .idx
        if (/\.sub$/.test(f) && has(low, bare + ".idx")) return
        const rest = after(bare, own)
        // another video's: "Film.Extended.srt" isn't for Film.mkv when Film.Extended.mkv is there
        if (others.some(function (o) { return after(bare, o) !== null && (rest === null || o.length > own.length) })) return
        const ep = episode(bare)
        let s
        if (rest !== null) s = said(rest)
        else if (ep) {
            if (!mine || ep.is !== mine.is) return
            s = said(bare.slice(ep.end))
        } else if (!others.length) {
            s = said(bare)
            // a title, not a language: "Let.It.srt", or "It.srt" for It.2017.mkv
            if (s.more && s.word.length === 2 || has(wordsOf(own), s.word)) s.word = ""
        } else return
        out.push({ name: files[i], tag: s.word, forced: s.forced, hi: s.hi })
    })
    return out
}

/** the words people say all the time, per language */
const common: [string, string[]][] = [
    ["en", ["the", "and", "you", "that", "what", "are", "have", "not", "this", "with", "for", "your", "was"]],
    ["sr", ["je", "da", "sam", "nije", "što", "šta", "sto", "sta", "ali", "samo", "ovo", "nisam", "kako"]],
    ["sl", ["je", "da", "sem", "ni", "kaj", "bi", "pa", "zdaj", "ampak", "nisem", "tudi", "lahko", "kako"]],
    ["de", ["der", "die", "und", "ich", "nicht", "das", "ist", "sie", "wir", "ein", "mit", "auf"]],
    ["fr", ["les", "est", "pas", "je", "vous", "que", "une", "dans", "pour", "nous", "qui", "mais", "avec"]],
    ["es", ["el", "los", "que", "no", "una", "por", "está", "qué", "para", "con", "pero", "es", "como"]],
    ["pt", ["que", "não", "uma", "você", "para", "está", "isso", "com", "mas", "ele", "eu", "é", "como"]],
    ["it", ["che", "non", "di", "è", "il", "per", "una", "sono", "mi", "ho", "ma", "con"]],
    ["pl", ["nie", "się", "to", "jest", "na", "że", "jak", "co", "ty", "ale", "czy", "mnie"]],
    ["nl", ["de", "het", "een", "ik", "niet", "je", "van", "dat", "wat", "zijn", "maar", "en"]],
    ["cs", ["je", "to", "se", "že", "na", "jsem", "co", "jak", "ale", "není", "jsi", "proč"]],
    ["tr", ["bir", "ve", "bu", "ne", "için", "değil", "evet", "ben", "sen", "var", "çok"]],
    ["hu", ["a", "az", "és", "nem", "hogy", "egy", "van", "ez", "mit", "igen", "itt"]],
    ["ro", ["nu", "și", "să", "este", "ce", "pe", "un", "sunt", "mai", "ai", "că"]],
    ["sv", ["jag", "är", "det", "och", "inte", "att", "du", "en", "som", "vi", "har", "på"]],
    ["da", ["jeg", "ikke", "hvad", "mig", "dig", "af", "noget", "blev", "nej", "og", "det"]],
    ["no", ["jeg", "ikke", "hva", "meg", "deg", "av", "noe", "ble", "nei", "og", "det"]],
    ["fi", ["on", "ei", "ja", "se", "minä", "hän", "että", "mitä", "olen", "oli", "niin", "mutta"]],
    ["lt", ["ir", "kad", "tai", "ne", "aš", "yra", "kaip", "tu", "su", "bet", "jis"]],
    ["vi", ["không", "là", "và", "có", "tôi", "của", "anh", "em", "đã", "cho"]],
]
// serbian and croatian write these differently (bosnian goes with croatian here)
const ekavian = ["gde", "vreme", "dete", "uvek", "ovde", "lepo", "videti", "video", "hteo", "mesto", "reč", "neko", "ko"]
const ijekavian = ["gdje", "vrijeme", "dijete", "uvijek", "ovdje", "lijepo", "vidjeti", "vidio", "htio", "mjesto", "riječ", "netko", "tko"]

/** the language something is written in (639-1), "" when it can't be told */
export function spoken(text: string): string {
    text = text.slice(0, 40000).toLowerCase()
    const count = function (re: RegExp): number { return (text.match(re) || []).length }
    const letters = count(/[a-z\u00c0-\u024f\u1e00-\u1eff]/g)
    const kana = count(/[\u3040-\u30ff]/g)
    const scripts: [string, number][] = [
        ["cyr", count(/[\u0400-\u04ff]/g)], ["zh", count(/[\u4e00-\u9fff]/g) + kana], ["ko", count(/[\uac00-\ud7af]/g)], ["el", count(/[\u0370-\u03ff]/g)],
        ["he", count(/[\u0590-\u05ff]/g)], ["ar", count(/[\u0600-\u06ff]/g)], ["hi", count(/[\u0900-\u097f]/g)], ["th", count(/[\u0e00-\u0e7f]/g)],
    ]
    const top = scripts.reduce(function (a, b) { return b[1] > a[1] ? b : a })
    if (top[1] > letters) {
        if (top[1] < 20) return ""
        if (top[0] === "zh") return kana * 10 > top[1] ? "ja" : "zh"
        // persian and urdu have letters arabic doesn't
        if (top[0] === "ar") return /[پچگ]/.test(text) ? "" : "ar"
        if (top[0] !== "cyr") return top[0]
        return /[ђћ]/.test(text) ? "sr" : /[ѓќѕ]/.test(text) ? "mk" : /[јљњџ]/.test(text) ? "sr" : /[іїє]/.test(text) ? "uk" : /[ыэё]/.test(text) ? "ru" : /ъ/.test(text) ? "bg" : ""
    }
    const words = text.split(/[^a-z\u00c0-\u024f\u1e00-\u1eff]+/).filter(function (w) { return !!w })
    const hits = function (set: string[]): number { return words.filter(function (w) { return has(set, w) }).length }
    const by = common.map(function (c, i) { return { l: c[0], n: hits(c[1]), i: i } }).sort(function (a, b) { return b.n - a.n || a.i - b.i })
    if (by[0].n < 6 || by[0].n * 100 < words.length * 6 || by[0].n * 4 < by[1].n * 5) return ""
    return by[0].l === "sr" && hits(ijekavian) > hits(ekavian) ? "hr" : by[0].l
}
