// a new version (qml Settings › Updates): a tv can't install it itself, so it only says so
import { json } from "./http"
import * as store from "./store"
import * as settings from "./settings"

declare const __VERSION__: string

/** the latest release's version, looked up once a day; null when github can't say */
export function latest(): Promise<string | null> {
    // only the tag is kept: the release itself lists every asset
    return store.cached("update:tag", 86400, function () {
        return json({ url: "https://api.github.com/repos/dzeliks/noonix-tv/releases/latest", timeout: 15, retries: 0 }).then(function (v: any) {
            return v && v.tag_name ? String(v.tag_name).replace(/^v/, "") : null
        })
    }).then(function (v) { return v || null }, function () { return null })
}

/** a newer than b, by numbers (0.4.10 > 0.4.9) */
export function newer(a: string, b: string): boolean {
    const x = a.split(/[.-]/), y = b.split(/[.-]/)
    for (let i = 0; i < Math.max(x.length, y.length); i++) {
        const p = parseInt(x[i] || "0", 10) || 0, q = parseInt(y[i] || "0", 10) || 0
        if (p !== q) return p > q
    }
    return false
}

/** a version newer than this one, once per version: told at start */
export function announce(say: (version: string) => void): void {
    latest().then(function (v) {
        if (!v || !newer(v, __VERSION__) || store.get<string>("updateTold", "") === v) return
        store.set("updateTold", v)
        say(v)
    })
}

export interface NoteBlock { k: "p" | "h" | "li"; t: string; head?: string }

/** release notes as plain blocks (core update::note_blocks): headings, items with their bold lead, lines */
export function noteBlocks(body: string): NoteBlock[] {
    function plain(t: string): string {
        return t.replace(/\[([^\]]*)\]\([^)]*\)/g, "$1").replace(/\*\*|__|`/g, "").trim()
    }
    const out: NoteBlock[] = []
    body.split(/\r?\n/).forEach(function (line) {
        const l = line.trim()
        if (!l || l.indexOf("SHA256SUMS") >= 0 || l.indexOf("![") === 0) return
        if (l.charAt(0) === "#") { out.push({ k: "h", t: plain(l.replace(/^#+/, "")) }); return }
        const m = /^[-*] (.*)$/.exec(l)
        if (!m) { out.push({ k: "p", t: plain(l) }); return }
        // "**bold**, rest": the comma stays with the bold, there's a space after it
        const lead = /^\*\*(.+?)\*\*(\S*)(.*)$/.exec(m[1].trim())
        out.push(lead ? { k: "li", head: plain(lead[1]) + lead[2], t: plain(lead[3]) } : { k: "li", t: plain(m[1]) })
    })
    return out
}

/** this version's notes, kept once fetched */
export function notes(): Promise<NoteBlock[]> {
    return store.cached("notes:" + __VERSION__, 86400 * 365, function () {
        return json({ url: "https://api.github.com/repos/dzeliks/noonix-tv/releases/tags/v" + __VERSION__, timeout: 15, retries: 0 }).then(function (v: any) {
            return v && typeof v.body === "string" ? v.body : null
        })
    }).then(function (b) { return b ? noteBlocks(String(b)) : [] })
}

/** updated since the notes were last shown (a new install isn't). read at start, before latest() runs */
export function notesFresh(): boolean {
    // never show: this one counts as seen (turned on again, the next version's come)
    if (!settings.all().notesAuto) { notesSeen(); return false }
    const seen = store.get<string>("notesSeen", "")
    if (seen) return seen !== __VERSION__ && newer(__VERSION__, seen)
    // from before the notes: a run that looked for updates was there before this version
    const before = store.cacheGet("update:tag", true) !== null || store.get<string>("updateTold", "") !== ""
    if (!before) store.set("notesSeen", __VERSION__)
    return before
}

export function notesSeen(): void { store.set("notesSeen", __VERSION__) }
