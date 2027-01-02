// settings and the user's own keys (localStorage: the tv keeps it per app)
import * as store from "./store"

export type LowMode = "auto" | "on" | "off"
/** the picture quality levels (quality.ts); auto follows the tv and the speed check */
export type Level = "light" | "hd" | "4k" | "max"
export type Quality = "auto" | Level
// up to 2.1.0 it was a height
const oldQuality: { [q: string]: Level } = { "2160": "4k", "1080": "hd", "720": "light" }

export interface Settings {
    lowMode: LowMode
    language: "en" | "sr"
    quality: Quality
    /** hdr on this screen: auto goes by what the tv says */
    hdr: LowMode
    /** release patterns: words (whole, any case) or /a regex/; preferred lift, hidden drop */
    preferred: string[]
    hidden: string[]
    /** skip "who's watching?": open on the last profile */
    askProfile: boolean
    /** the launch lockup only flashes */
    fastIntro: boolean
    /** what's new shows once after an update */
    notesAuto: boolean
    /** how long a skip button stays up unpressed, seconds (0: until its part ends) */
    skipSecs: number
    /** the next episode card comes this long after the credits start (< 0: before), seconds */
    nextSecs: number
    /** without marked credits: this long before the end, seconds */
    nextEndSecs: number
    /** subtitle size in percent (80 / 100 / 125 / 150), for every video; the player's menu sets one per title */
    subSize: number
    /** torrent sources allowed (asked, as on the other builds): null = never asked, they stay hidden */
    torrents: boolean | null
    /** a stremio-compatible streaming server (stremio service, noonix tv on a computer) that plays torrent
     *  sources instead of this tv's own engine. "" = this tv (a browser: none) */
    server: string
    /** the look (themes.json); one that's gone is the first */
    theme: string
    /** the player's "how's this one?" tip isn't shown any more */
    tipOff: boolean
    /** home, movies and shows don't go through titles by themselves */
    turnsOff: boolean
}

const defaults: Settings = {
    lowMode: "auto", language: "en", quality: "auto", hdr: "auto", preferred: [], hidden: [], askProfile: true, fastIntro: false, notesAuto: true, skipSecs: 10, nextSecs: 5, nextEndSecs: 50, subSize: 100, torrents: null, server: "", theme: "", tipOff: false, turnsOff: false,
}

/** what the user typed, as a base url: "192.168.1.5" -> "http://192.168.1.5:11470" (stremio's port) */
export function serverUrl(typed: string): string {
    let t = typed.trim().replace(/\/+$/, "")
    if (!t) return ""
    if (!/^https?:\/\//i.test(t)) t = "http://" + t
    // no port: stremio's
    if (!/^https?:\/\/[^/]+:\d+/i.test(t) && /^http:/i.test(t)) t = t.replace(/^(http:\/\/[^/]+)/i, "$1:11470")
    return t
}

export function all(): Settings {
    const s = store.get<Partial<Settings>>("settings", {})
    const out = {} as Settings
    for (const k in defaults) (out as any)[k] = (s as any)[k] !== undefined ? (s as any)[k] : (defaults as any)[k]
    out.quality = oldQuality[out.quality] || out.quality
    return out
}

export function put<K extends keyof Settings>(key: K, value: Settings[K]): void {
    const s = store.get<Partial<Settings>>("settings", {})
    s[key] = value
    store.set("settings", s)
}

/** an api key or token the user typed in (empty: the built-in one) */
export function secret(name: string): string {
    return store.get<{ [k: string]: string }>("secrets", {})[name] || ""
}

export function setSecret(name: string, value: string): void {
    const s = store.get<{ [k: string]: string }>("secrets", {})
    if (value) s[name] = value
    else delete s[name]
    store.set("secrets", s)
}
