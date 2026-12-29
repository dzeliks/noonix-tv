// what the player shows of a file's own tracks and subtitles
import test from "node:test"
import assert from "node:assert/strict"
import { mkdtempSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join, dirname } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import { build } from "esbuild"

globalThis.window = globalThis
globalThis.localStorage = { getItem: () => null, setItem: () => {}, removeItem: () => {} }
const here = dirname(fileURLToPath(import.meta.url))
const out = mkdtempSync(join(tmpdir(), "noonix-tv-test-"))
await build({ entryPoints: [join(here, "../src/ui/backend.ts")], bundle: true, format: "esm", platform: "node", outfile: join(out, "backend.mjs"), logLevel: "silent",
    define: { __VERSION__: '"0"', __DEV__: "false", __SR__: "{}", __TMDB_KEY__: '""', __TMDB_TOKEN__: '""', __TRAKT_ID__: '""', __TRAKT_SECRET__: '""', __HIDE__: '""' } })
const { langOf, trackLabel, plainLine } = await import(pathToFileURL(join(out, "backend.mjs")).href)
rmSync(out, { recursive: true, force: true })

test("a track's language", function () {
    assert.equal(langOf("ENG"), "eng")
    for (const l of ["und", "UND", "", null, undefined, "zxx", "mis"]) assert.equal(langOf(l), "")
})

test("a track's name", function () {
    assert.equal(trackLabel("ENG", 1, "6", "AC-3"), "ENG 6ch AC-3")
    assert.equal(trackLabel("", 2, "2", "audio/mpeg"), "Track 2 2ch")
    assert.equal(trackLabel("SRP", 1, undefined, "text/plain"), "SRP")
    assert.equal(trackLabel("", 1, 0, undefined), "Track 1")
})

test("a subtitle line", function () {
    assert.equal(plainLine("Two rows<br>of text\u0000"), "Two rows\nof text")
    assert.equal(plainLine("{\\an8}<i>Up here</i><BR/>\r\n"), "Up here")
    assert.equal(plainLine("1 < 2 and 3 > 2"), "1 < 2 and 3 > 2")
    assert.equal(plainLine(undefined), "")
})
