// noonix extensions on the tv: the addresses rendered as the core does them (keys filled in, settings
// as base64 without / or +), the checks on the file, and subtitle language matching
import test from "node:test"
import assert from "node:assert/strict"
import { mkdtempSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join, dirname } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import { build } from "esbuild"

const kept = new Map()
globalThis.localStorage = {
    getItem: function (k) { return kept.has(k) ? kept.get(k) : null },
    setItem: function (k, v) { kept.set(k, String(v)) },
    removeItem: function (k) { kept.delete(k) },
    key: function (i) { return Array.from(kept.keys())[i] ?? null },
    get length() { return kept.size },
    clear: function () { kept.clear() },
}

const here = dirname(fileURLToPath(import.meta.url))
const out = mkdtempSync(join(tmpdir(), "noonix-tv-test-"))
const entry = join(out, "entry.ts")
writeFileSync(entry, `export * as ext from ${JSON.stringify(join(here, "../src/data/extensions.ts"))}
export * as subs from ${JSON.stringify(join(here, "../src/data/subs.ts"))}
`)
await build({ entryPoints: [entry], bundle: true, format: "esm", platform: "node", outfile: join(out, "t.mjs"), logLevel: "silent",
    define: { __SR__: "{}", __TMDB_KEY__: "\"\"", __TMDB_TOKEN__: "\"\"", __HIDE__: "\"\"", __VERSION__: "\"test\"" } })
const { ext, subs } = await import(pathToFileURL(join(out, "t.mjs")).href)
rmSync(out, { recursive: true, force: true })

// the address as it's kept: what fromExtension makes of an entry with settings
const template = (url, config) => url.replace("{config}", "{base64:" + JSON.stringify(config) + "}")

test("keys go into the address, encoded", function () {
    const t = "https://addon.example.com/{torbox}/manifest.json"
    assert.equal(ext.render(t, () => null), null)
    assert.equal(ext.render(t, (id) => id === "torbox" ? "a b" : null), "https://addon.example.com/a%20b/manifest.json")
    assert.equal(ext.render("https://other.example.org/manifest.json", () => null), "https://other.example.org/manifest.json")
    assert.equal(ext.host(t), "addon.example.com")
})

function part(url) { return url.replace("https://addon.example.com/", "").replace("/manifest.json", "") }

test("settings go into the address (core settings_go_into_the_address)", function () {
    const t = template("https://addon.example.com/{config}/manifest.json", { services: [{ service: "torbox", key: "{torbox}" }], torrents: true })
    assert.equal(ext.host(t), "addon.example.com")
    assert.equal(ext.render(t, () => null), null)
    for (const key of ["a\"b/c", "abc", "k+e/y?=="]) {
        const p = part(ext.render(t, () => key))
        assert.ok(!/[/+]/.test(p), p)
        const v = JSON.parse(Buffer.from(p, "base64").toString("utf8"))
        assert.equal(v.services[0].key, key)
        assert.equal(v.torrents, true)
    }
    // any key fits: uuid-like ones in longer settings
    const long = template("https://addon.example.com/{config}/manifest.json", { services: [{ service: "torbox", key: "{torbox}" }], torrents: true,
        languages: { exclude: [], preferred: ["en", "sr"] }, maxSize: 0, cachedOnly: false, resultFormat: ["all"] })
    let seed = 7n
    for (let n = 0; n < 300; n++) {
        let key = ""
        for (let i = 0; i < 36; i++) {
            seed = (seed * 6364136223846793005n + 1442695040888963407n) & 0xffffffffffffffffn
            key += [8, 13, 18, 23].includes(i) ? "-" : "0123456789abcdef"[Number(seed >> 60n)]
        }
        const p = part(ext.render(long, () => key))
        assert.ok(!/[/+]/.test(p), p)
        assert.equal(JSON.parse(Buffer.from(p, "base64").toString("utf8")).services[0].key, key)
    }
})

test("subtitle and audio languages", function () {
    assert.ok(subs.matches("balkan", "hrv") && subs.matches("balkan", "sr") && subs.matches("balkan", "bos"))
    assert.ok(subs.matches("de", "ger") && subs.matches("de", "deu") && !subs.matches("de", "dut"))
    assert.ok(subs.trackIn("en", { label: "English (SDH)", lang: "" }))
    // the pick before 1.4.0 carries over
    localStorage.setItem("noonix:subLang", JSON.stringify("srp"))
    localStorage.setItem("noonix:subLang2", JSON.stringify("eng"))
    const c = subs.choices()
    assert.deepEqual(c, ["balkan", "en"])
    const opts = subs.options(false).map((o) => o.code)
    assert.deepEqual(opts.slice(0, 3), ["en", "original", "balkan"])
    assert.equal(opts.length, 34 + 2)
    assert.deepEqual(subs.toggled(["en", "de"], "en"), ["de"])
    assert.deepEqual(subs.toggled(["de"], "en"), ["de", "en"])
})

test("http addresses: on this network fine, across the internet marked", function () {
    for (const u of ["http://192.168.1.20:7000/manifest.json", "http://10.0.0.5/manifest.json", "http://127.0.0.1:11470/manifest.json",
        "http://nas.local/manifest.json", "http://box/manifest.json", "http://[fd12::1]/manifest.json", "http://media.home.arpa/x"]) {
        assert.equal(ext.unencrypted(u), false, u)
    }
    for (const u of ["http://addon.example.com/manifest.json", "http://10.example.com/manifest.json", "http://8.8.8.8/manifest.json",
        "HTTP://Addon.Example.org:8080/x/manifest.json", "http://[2001:db8::1]/manifest.json"]) {
        assert.equal(ext.unencrypted(u), true, u)
    }
    assert.equal(ext.unencrypted("https://addon.example.com/manifest.json"), false)
})
