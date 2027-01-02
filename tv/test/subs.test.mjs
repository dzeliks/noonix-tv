// subtitle files as they come: in old code pages, and next to a video on a share
import test from "node:test"
import assert from "node:assert/strict"
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join, dirname } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import { build } from "esbuild"

globalThis.window = globalThis
globalThis.localStorage = { getItem: () => null, setItem: () => {}, removeItem: () => {} }
const here = dirname(fileURLToPath(import.meta.url))
const out = mkdtempSync(join(tmpdir(), "noonix-tv-test-"))
const src = (f) => JSON.stringify(join(here, "../src/data", f))
writeFileSync(join(out, "e.ts"), `export { decode } from ${src("charset.ts")}\nexport { codeOf, leading, otherCut, parse, ruined } from ${src("subs.ts")}\nexport { matching, spoken } from ${src("beside.ts")}\n`)
await build({ entryPoints: [join(out, "e.ts")], bundle: true, format: "esm", platform: "node", outfile: join(out, "e.mjs"), logLevel: "silent",
    define: { __VERSION__: '"0"', __DEV__: "false", __SR__: "{}", __TMDB_KEY__: '""', __TMDB_TOKEN__: '""', __TRAKT_ID__: '""', __TRAKT_SECRET__: '""', __HIDE__: '""' } })
const { codeOf, decode, leading, matching, otherCut, parse, ruined, spoken } = await import(pathToFileURL(join(out, "e.mjs")).href)
rmSync(out, { recursive: true, force: true })

const utf8 = (s) => new Uint8Array(Buffer.from(s, "utf8"))

test("serbian letters, whatever the file was saved in", function () {
    const line = "Šta će đak? Čaša žute ćuprije."
    // windows-1250
    const old = { "Š": 0x8a, "ć": 0xe6, "đ": 0xf0, "Č": 0xc8, "š": 0x9a, "ž": 0x9e }
    const bytes = new Uint8Array(Array.from(line).map((c) => old[c] || c.charCodeAt(0)))
    for (const lang of ["sr", "hr", "", "bs"]) assert.equal(decode(bytes, lang), line)
    assert.equal(decode(utf8(line), "sr"), line)
    assert.equal(decode(new Uint8Array([0xef, 0xbb, 0xbf, ...utf8(line)]), "sr").replace("\ufeff", ""), line)
    assert.equal(decode(new Uint8Array([0xff, 0xfe, ...Buffer.from(line, "utf16le")]), "sr").replace("\ufeff", ""), line)
})

test("cyrillic in windows-1251", function () {
    assert.equal(decode(new Uint8Array([0xcf, 0xf0, 0xe8, 0xe2, 0xe5, 0xf2]), "sr"), "Привет")
})

test("utf-8 cut off at its end stays utf-8", function () {
    const b = utf8("čćžšđ čćžšđ č")
    assert.equal(decode(b.slice(0, b.length - 1), "sr").slice(0, 11), "čćžšđ čćžšđ")
})

test("a file saved with � is told from a good one", function () {
    const cue = (text) => ({ start: 0, end: 1, text })
    assert.equal(ruined([cue("\ufffdta"), cue("ka\ufffda"), cue("\ufffduma")]), true)
    assert.equal(ruined([cue("šta"), cue("\ufffd")]), false)
})

// the same cases as the core (beside.rs)
const cases = JSON.parse(readFileSync(join(here, "../../core/fixtures/beside.json"), "utf8"))

test("the subtitles that came with a video", function () {
    for (const c of cases.files)
        assert.deepEqual(matching(c.video, c.videos, c.files).map((x) => [x.name, codeOf({ label: "", lang: x.tag }), x.forced]), c.want, c.why)
})

test("the language from the text", function () {
    for (const c of cases.text) assert.equal(spoken(c.text), c.lang, c.text)
})

test("ass: the words without the styles", function () {
    const head = "[Script Info]\r\nTitle: x\r\n\r\n[Events]\r\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\r\n"
    const line = (from, to, text) => `Dialogue: 0,0:00:${from},0:00:${to},Default,,0,0,0,,${text}\r\n`
    assert.deepEqual(parse(head + line("05.00", "06.50", "later") + line("01.00", "02.50", "{\\i1}Hi, you{\\i0}\\Nthere") + line("01.00", "02.50", "Hi, you\\Nthere") + line("03.00", "04.00", "{\\p1}m 0 0 l 5 5")), [
        { start: 1, end: 2.5, text: "Hi, you\nthere" }, { start: 5, end: 6.5, text: "later" }])
})

test("a .sub in frames needs its speed", function () {
    assert.deepEqual(parse("{1}{1}25.000\r\n{25}{50}{y:i}Hi|there\r\n"), [{ start: 1, end: 2, text: "Hi\nthere" }])
    assert.deepEqual(parse("{25}{50}Hi|there\n"), [])
})

test("subtitles made for another cut", function () {
    const until = (end) => [{ start: 1, end: 2, text: "a" }, { start: end - 2, end: end, text: "b" }]
    assert.equal(otherCut(until(5900), 6000), false)
    assert.equal(otherCut(until(6200), 6000), true)
    assert.equal(otherCut(until(3000), 6000), true)
    assert.equal(otherCut(until(3000), 0), false)
})

test("a file next to the video leads, in the best of your languages it has", function () {
    const f = (id, lang, more) => ({ id, lang, url: id, name: id, addon: "", own: true, ...more })
    const id = (list) => (leading(list, ["balkan", "en"]) || { id: null }).id
    assert.equal(id([f("en", "en"), f("hr", "hr")]), "hr")
    assert.equal(id([f("online", "sr", { own: false }), f("en", "en")]), "en")
    assert.equal(id([f("forced", "sr", { aside: true }), f("en-sdh", "en", { hi: true }), f("en", "en")]), "en")
    assert.equal(id([f("de", "de"), f("und", "und")]), null)
})
