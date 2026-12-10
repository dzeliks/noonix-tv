// noonix extensions (core extensions.rs, cut down): one json file from an address that bundles a setup
// someone made: stremio addon addresses (which may carry a debrid key, written {torbox}), whether its
// sources are torrents, and release patterns. adding shows exactly what it adds first; removing it
// removes all of it. a plain stremio addon address goes through the same preview. docs/extensions.md
import { json } from "./http"
import * as store from "./store"
import * as settings from "./settings"
import * as sources from "./sources"
import { address } from "./release"

const FORMAT = 1
const MAX_ADDONS = 20
const MAX_PATTERNS = 50

export interface Patterns { preferred: string[]; excluded: string[] }

export interface Extension {
    id: string
    name: string
    version: string
    author: string
    description: string
    /** where it came from: update fetches it again */
    url: string
    /** the addresses as written, keys as {torbox} */
    addons: string[]
    /** the addresses as added (keys filled in) */
    added: string[]
    torrents: boolean
    patterns: Patterns
    on: boolean
}

/** the debrid services an address can hold a key for */
export const debrids: { id: string; name: string; where: string }[] = [
    { id: "torbox", name: "TorBox", where: "torbox.app › Settings › API key" },
    { id: "realdebrid", name: "Real-Debrid", where: "real-debrid.com/apitoken" },
    { id: "alldebrid", name: "AllDebrid", where: "alldebrid.com › Account › API keys" },
]

export function key(id: string): string { return settings.secret("debrid:" + id) }
export function setKey(id: string, v: string): void { settings.setSecret("debrid:" + id, v) }

export function list(): Extension[] { return store.get<Extension[]>("extensions", []) }

function save(l: Extension[]): void {
    store.set("extensions", l)
    // the patterns of the ones on, for the ranking (sources.ts reads them with the user's own)
    const p: Patterns = { preferred: [], excluded: [] }
    l.forEach(function (e) { if (e.on) { p.preferred = p.preferred.concat(e.patterns.preferred); p.excluded = p.excluded.concat(e.patterns.excluded) } })
    store.set("extPatterns", p)
}

// ---- addresses

/** where an address carries its settings: written {base64:<json>} in the stored template */
const ENCODED = "{base64:"

function placeholders(t: string): string[] {
    return debrids.filter(function (d) { return t.indexOf("{" + d.id + "}") >= 0 }).map(function (d) { return d.id })
}

function utf8(s: string): number[] {
    const e = unescape(encodeURIComponent(s))
    const out: number[] = []
    for (let i = 0; i < e.length; i++) out.push(e.charCodeAt(i))
    return out
}

const B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
function b64(b: number[]): string {
    let out = ""
    for (let i = 0; i < b.length; i += 3) {
        const n = (b[i] << 16) | ((b[i + 1] || 0) << 8) | (b[i + 2] || 0)
        out += B64[(n >> 18) & 63] + B64[(n >> 12) & 63] + (i + 1 < b.length ? B64[(n >> 6) & 63] : "=") + (i + 2 < b.length ? B64[n & 63] : "=")
    }
    return out
}
function clean(b: number[]): boolean { const s = b64(b); return s.indexOf("/") < 0 && s.indexOf("+") < 0 }

/** the settings with the keys filled in, as base64 the path can hold: plain base64 (what these addons
 *  decode) without / or +. json can spell the same thing many ways (a space after , : { [, a
 *  string's character as \u00xx), so the spelling is picked group by group until all are clean */
function encode(config: any, keyOf: (id: string) => string | null): string | null {
    let missing = false
    const fill = function (v: any): any {
        if (typeof v === "string") {
            let s = v
            placeholders(s).forEach(function (id) { const k = keyOf(id); if (k === null) missing = true; else s = s.split("{" + id + "}").join(k) })
            return s
        }
        if (Array.isArray(v)) return v.map(fill)
        if (v && typeof v === "object") { const o: any = {}; for (const k in v) o[k] = fill(v[k]); return o }
        return v
    }
    const text = JSON.stringify(fill(config))
    if (missing) return null
    const pieces: number[][][] = []
    let quoted = false
    for (let i = 0; i < text.length; i++) {
        const c = text[i]
        const raw = utf8(c)
        if (c === "\"") { quoted = !quoted; pieces.push([raw]) }
        else if (c === "\\" && quoted) {
            // an escape stays as it is: \" \\ \n \uxxxx
            const n = text[i + 1] === "u" ? 5 : 1
            pieces.push([utf8(text.slice(i, i + 1 + n))])
            i += n
        } else if (quoted && c.charCodeAt(0) >= 0xd800 && c.charCodeAt(0) < 0xdc00) {
            // past the basic plane: as it is (json has no shorter \u for it)
            pieces.push([utf8(text.slice(i, i + 2))])
            i++
        } else if (quoted) {
            const code = c.charCodeAt(0)
            const hex = ("000" + code.toString(16)).slice(-4)
            pieces.push([raw, utf8("\\u" + hex)])
        } else if (c === "," || c === ":" || c === "{" || c === "[") pieces.push([raw, raw.concat([32])])
        else pieces.push([raw])
    }
    const out: number[] = []
    let budget = 200000
    const walk = function (i: number): boolean {
        if (i === pieces.length) return clean(out.slice(out.length - out.length % 3))
        for (let a = 0; a < pieces[i].length; a++) {
            if (budget-- <= 0) return false
            const start = out.length
            for (let j = 0; j < pieces[i][a].length; j++) out.push(pieces[i][a][j])
            const done = start - start % 3
            const whole = out.length - out.length % 3
            let ok = true
            for (let g = done; g < whole; g += 3) if (!clean(out.slice(g, g + 3))) { ok = false; break }
            if (ok && walk(i + 1)) return true
            out.length = start
        }
        return false
    }
    return walk(0) ? b64(out) : null
}

/** an address with the keys filled in; null while one of them is missing */
export function render(template: string, keyOf: (id: string) => string | null): string | null {
    let url = "", tail = template
    const i = template.indexOf(ENCODED)
    if (i >= 0) {
        const rest = template.slice(i + ENCODED.length)
        // the json runs to the brace that closes it
        let depth = 0, end = -1, q = false
        for (let j = 0; j < rest.length; j++) {
            const c = rest[j]
            if (q) { if (c === "\\") j++; else if (c === "\"") q = false; continue }
            if (c === "\"") q = true
            else if (c === "{" || c === "[") depth++
            else if (c === "}" || c === "]") { depth--; if (depth === 0) { end = j + 1; break } }
        }
        if (end < 0 || rest[end] !== "}") return null
        let config: any
        try { config = JSON.parse(rest.slice(0, end)) } catch (e) { return null }
        const enc = encode(config, keyOf)
        if (enc === null) return null
        url = template.slice(0, i) + enc
        tail = rest.slice(end + 1)
    }
    url += tail
    const ids = placeholders(url)
    for (let k = 0; k < ids.length; k++) {
        const v = keyOf(ids[k])
        if (v === null) return null
        url = url.split("{" + ids[k] + "}").join(encodeURIComponent(v))
    }
    return url
}

export function host(template: string): string {
    const p = render(template.replace("stremio://", "https://"), function () { return "x" }) || template
    const m = /^[a-z]+:\/\/([^/:?#]+)/i.exec(p)
    return m ? m[1] : "?"
}

// ---- reading one

export interface Preview {
    kind: "addon" | "extension"
    name: string
    version: string
    author: string
    description: string
    /** the hosts of its addons */
    hosts: string[]
    /** the keys it needs: the service, the hosts that get it, whether there's one already */
    needs: { id: string; name: string; where: string; hosts: string[]; set: boolean }[]
    torrents: boolean
    patterns: Patterns
    /** an addon (or an extension) with this id is already in: adding updates it */
    update: boolean
    /** plain http off this network somewhere in it */
    unencrypted: boolean
    ext: Extension | null
    addonUrl: string
}

function fail(msg: string): never { throw new Error(msg) }

/** this tv or its own network: loopback, private and link-local addresses, .local / .lan / single-label names */
function privateHost(h: string): boolean {
    h = h.toLowerCase().replace(/^\[|\]$/g, "")
    // an ip only (a name like 10.example.com is a real host)
    const ip4 = /^\d+\.\d+\.\d+\.\d+$/.test(h)
    return ip4 && /^(127\.|10\.|192\.168\.|169\.254\.|172\.(1[6-9]|2\d|3[01])\.)/.test(h) || h === "localhost" || h === "::1"
        || /^f[cd][0-9a-f]{2}:/.test(h) || /^fe[89ab][0-9a-f]:/.test(h) || h.indexOf(".") < 0 && h.indexOf(":") < 0
        || /\.(local|lan|home\.arpa|internal)$/.test(h)
}

/** plain http that leaves this network: what's asked and the address (keys in it too) can be read on the way */
export function unencrypted(u: string): boolean {
    const m = /^http:\/\/(\[[^\]]+\]|[^/:?#]+)/i.exec(u)
    return !!m && !privateHost(m[1])
}

function checkAddress(a: string): string {
    const u = a.replace(/^stremio:\/\//, "https://")
    if (!/^https?:\/\/[^/]/i.test(u)) fail("an addon address starts with https:// or http://: " + host(a))
    // a key in plain http across the internet: never
    if (placeholders(u).length && unencrypted(u)) fail("an address would send your key without encryption (http): " + host(a))
    return u
}

/** reads the address: a stremio addon's manifest, or an extension's json */
export function preview(raw: string): Promise<Preview> {
    const url = address(raw)
    const asAddon = function (): Promise<Preview> {
        const m = /manifest\.json$/.test(url.split("?")[0]) ? url : url.replace(/\/$/, "") + "/manifest.json"
        return json({ url: m, timeout: 15 }).then(function (v: any) { return fromAddon(m, v) })
    }
    if (/manifest\.json$/.test(url.split("?")[0])) return asAddon()
    return json({ url: url, timeout: 15 }).then(function (v: any) {
        if (v && typeof v === "object" && v.noonix !== undefined) return fromExtension(url, v)
        if (v && v.id && v.resources) return fromAddon(url, v)
        return asAddon()
    }, function () { return asAddon() })
}

function fromAddon(url: string, m: any): Preview {
    if (!m || !m.id) fail("not a stremio addon")
    const resources: string[] = (m.resources || []).map(function (r: any) { return typeof r === "string" ? r : r.name })
    if (resources.indexOf("stream") < 0 && resources.indexOf("subtitles") < 0) fail("this addon has no sources")
    return {
        kind: "addon", name: String(m.name || m.id), version: String(m.version || ""), author: "", description: String(m.description || ""),
        hosts: [host(url)], needs: [], torrents: false, patterns: { preferred: [], excluded: [] },
        update: sources.addons().some(function (a) { return a.url === url }), ext: null, addonUrl: url, unencrypted: unencrypted(url),
    }
}

function fromExtension(url: string, m: any): Preview {
    if (typeof m.noonix !== "number" || m.noonix > FORMAT) fail("made for a newer Noonix TV: update it first")
    const id = String(m.id || "")
    if (!/^[a-z0-9._-]{1,80}$/.test(id)) fail("its id isn't valid")
    const name = String(m.name || "").slice(0, 80)
    if (!name) fail("it has no name")
    const raw: any[] = Array.isArray(m.addons) ? m.addons : []
    if (raw.length > MAX_ADDONS) fail("more than " + MAX_ADDONS + " addons")
    const addons = raw.map(function (a: any): string {
        if (typeof a === "string") return checkAddress(a)
        if (a && typeof a.url === "string" && a.config && typeof a.config === "object" && a.url.split("{config}").length === 2) {
            return checkAddress(a.url).replace("{config}", ENCODED + JSON.stringify(a.config) + "}")
        }
        return fail("an addon with settings needs one {config} in its address")
    })
    const pat = m.patterns || {}
    const patterns: Patterns = {
        preferred: (Array.isArray(pat.preferred) ? pat.preferred : []).map(String),
        excluded: (Array.isArray(pat.excluded) ? pat.excluded : []).map(String),
    }
    if (patterns.preferred.length + patterns.excluded.length > MAX_PATTERNS) fail("more than " + MAX_PATTERNS + " patterns")
    // a key it brings is used only while there's none
    const keys = m.keys && typeof m.keys === "object" ? m.keys : {}
    debrids.forEach(function (d) { if (typeof keys[d.id] === "string" && keys[d.id] && !key(d.id)) setKey(d.id, keys[d.id]) })
    const needs = debrids.filter(function (d) { return addons.some(function (a) { return placeholders(a).indexOf(d.id) >= 0 }) }).map(function (d) {
        const hosts: string[] = []
        addons.forEach(function (a) { if (placeholders(a).indexOf(d.id) >= 0 && hosts.indexOf(host(a)) < 0) hosts.push(host(a)) })
        return { id: d.id, name: d.name, where: d.where, hosts: hosts, set: !!key(d.id) }
    })
    const hosts: string[] = []
    addons.forEach(function (a) { const h = host(a); if (hosts.indexOf(h) < 0) hosts.push(h) })
    const ext: Extension = {
        id: id, name: name, version: String(m.version || ""), author: String(m.author || ""), description: String(m.description || ""),
        url: url, addons: addons, added: [], torrents: m.torrents === true, patterns: patterns, on: true,
    }
    return {
        kind: "extension", name: name, version: ext.version, author: ext.author, description: ext.description, hosts: hosts, needs: needs,
        torrents: ext.torrents, patterns: patterns, update: list().some(function (e) { return e.id === id }), ext: ext, addonUrl: "",
        unencrypted: addons.some(unencrypted),
    }
}

// ---- adding, removing

/** adds what the preview showed (its keys set by now); resolves to what was added */
export function apply(p: Preview): Promise<string> {
    if (p.kind === "addon") return sources.addAddon(p.addonUrl).then(function (a) { return a.name })
    const ext = p.ext as Extension
    const keyOf = function (id: string): string | null { return key(id) || null }
    const old = list().filter(function (e) { return e.id === ext.id })[0]
    // an update: its old addons go first
    if (old) old.added.forEach(function (u) { sources.removeAddon(u) })
    const urls = ext.addons.map(function (t) { return render(t, keyOf) }).filter(function (u): u is string { return !!u })
    // one at a time: each manifest is read; one that fails leaves the rest
    const added: string[] = []
    let errors = 0
    let chain: Promise<unknown> = Promise.resolve()
    urls.forEach(function (u) {
        chain = chain.then(function () {
            return sources.addAddon(u, ext.id).then(function (a) { added.push(a.url) }, function () { errors++ })
        })
    })
    return chain.then(function () {
        ext.added = added
        if (old) ext.on = old.on
        save(list().filter(function (e) { return e.id !== ext.id }).concat([ext]))
        if (!added.length && urls.length) throw new Error("none of its addons answered")
        return ext.name
    })
}

export function remove(id: string): void {
    const e = list().filter(function (x) { return x.id === id })[0]
    if (!e) return
    e.added.forEach(function (u) { sources.removeAddon(u) })
    save(list().filter(function (x) { return x.id !== id }))
}

export function toggle(id: string): void {
    const l = list().map(function (e) {
        if (e.id === id) {
            e.on = !e.on
            const on = e.on
            sources.addons().forEach(function (a) { if (e.added.indexOf(a.url) >= 0 && a.on !== on) sources.toggleAddon(a.url) })
        }
        return e
    })
    save(l)
}
