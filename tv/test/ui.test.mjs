// clearing a title's progress (here and on trakt), where a card's menu opens, the settings search
import test from "node:test"
import assert from "node:assert/strict"
import { mkdtempSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join, dirname } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import { build } from "esbuild"

const kept = new Map()
globalThis.window = globalThis
globalThis.localStorage = {
    getItem: (k) => kept.has(k) ? kept.get(k) : null, setItem: (k, v) => { kept.set(k, String(v)) }, removeItem: (k) => { kept.delete(k) },
    key: (i) => [...kept.keys()][i], get length() { return kept.size },
}
globalThis.document = { documentElement: {}, addEventListener() {}, createElement: () => ({}) }

// trakt, played by a table: what's paused there, and every request made
const asked = []
const paused = [
    { id: 1, type: "movie", movie: { ids: { tmdb: 603 } } }, { id: 2, type: "episode", show: { ids: { tmdb: 85552 } } },
    { id: 3, type: "episode", show: { ids: { tmdb: 85552 } } }, { id: 4, type: "movie", movie: { ids: { tmdb: 85552 } } },
]
let refuse = false
globalThis.XMLHttpRequest = class {
    open(method, url) { this.line = method + " " + url.replace(/^https?:\/\/[^/]+/, "") }
    setRequestHeader() {}
    send(body) {
        asked.push(body ? this.line + " " + body : this.line)
        this.status = refuse ? 401 : this.line.startsWith("DELETE") ? 204 : 200
        this.responseText = this.line.startsWith("GET /sync/playback") ? JSON.stringify(paused) : this.status === 200 ? "{}" : ""
        setTimeout(() => this.onload(), 0)
    }
}

const here = dirname(fileURLToPath(import.meta.url))
const out = mkdtempSync(join(tmpdir(), "noonix-tv-test-"))
const src = (p) => JSON.stringify(join(here, "../src", p))
writeFileSync(join(out, "all.ts"), `export * as progress from ${src("data/progress.ts")}
export * as trakt from ${src("data/trakt.ts")}
export * as store from ${src("data/store.ts")}
export * as profiles from ${src("data/profiles.ts")}
export { worthShowing, takeTurns, arrange } from ${src("data/home.ts")}
export { cardSpot } from ${src("ui/menu.ts")}
export { fold, findRows } from ${src("ui/settings.ts")}
export { lowMemory } from ${src("platform.ts")}`)
await build({ entryPoints: [join(out, "all.ts")], bundle: true, format: "esm", platform: "node", outfile: join(out, "all.mjs"), logLevel: "silent",
    define: { __VERSION__: '"0"', __DEV__: "false", __SR__: "{}", __TMDB_KEY__: '""', __TMDB_TOKEN__: '""', __TRAKT_ID__: '"id"', __TRAKT_SECRET__: '""', __HIDE__: '""' } })
const { progress, trakt, store, profiles, worthShowing, takeTurns, arrange, cardSpot, fold, findRows, lowMemory } = await import(pathToFileURL(join(out, "all.mjs")).href)
rmSync(out, { recursive: true, force: true })

const show = { kind: "show", id: 85552, title: "Euphoria", year: 2019, genres: [], overview: "", rating: 8, poster: null, backdrop: null }
const watch = () => {
    progress.markWatched(show, 1, 1)
    progress.save({ item: show, season: 1, episode: 2, position: 300, duration: 3000, updated: 0, finished: false })
}

test("clearing a show takes its spot and its watched episodes, undo brings both back", function () {
    watch()
    const undo = progress.clearTitle("show", show.id)
    assert.equal(progress.get("show", show.id), null)
    assert.deepEqual(progress.watched(show.id), {})
    undo()
    assert.equal(progress.get("show", show.id).episode, 2)
    assert.deepEqual(progress.watched(show.id), { "1:1": true })
})

test("a title taken out of its row stays out until it's paused again elsewhere", function () {
    watch()
    const before = Date.now() - 60000
    const undo = progress.dismiss("show", show.id)
    assert.equal(progress.dismissed("show", show.id, before), true)
    assert.equal(progress.dismissed("show", show.id, Date.now() + 60000), false)
    assert.deepEqual(progress.watched(show.id), { "1:1": true })
    undo()
    assert.equal(progress.dismissed("show", show.id, before), false)
    assert.equal(progress.get("show", show.id).episode, 2)
})

test("trakt: the plays and only this title's paused spots go", async function () {
    store.set(profiles.key("trakt"), { access: "a", refresh: "r", client: "c", user: "u", expires: Date.now() + 1e9, until: Date.now() + 1e9 })
    await trakt.clearTitle("show", 85552)
    assert.deepEqual(asked, ['POST /sync/history/remove {"shows":[{"ids":{"tmdb":85552}}]}', "GET /sync/playback?limit=100", "DELETE /sync/playback/2", "DELETE /sync/playback/3"])
    refuse = true
    await assert.rejects(trakt.clearTitle("movie", 603))
})

test("a card's menu: over it, under it, or beside it, always on the screen", function () {
    assert.deepEqual(cardSpot({ x: 96, y: 653, w: 400, h: 225 }, 440, 432), { x: 80, y: 201 })
    assert.deepEqual(cardSpot({ x: 96, y: 227, w: 214, h: 321 }, 440, 348), { x: 80, y: 568 })
    assert.deepEqual(cardSpot({ x: 96, y: 653, w: 400, h: 225 }, 440, 684), { x: 516, y: 372 })
    const right = cardSpot({ x: 1610, y: 653, w: 214, h: 321 }, 440, 684)
    assert.ok(right.x + 440 <= 1610 && right.y + 684 <= 1056)
})

test("the settings search: any case, no accents, every word", function () {
    assert.equal(fold("Isključi Đubre"), "iskljuci djubre")
    const row = (label, hint) => ({ label, hint, value: () => "", ok() {} })
    const all = [{ label: "Playback", rows: () => [{ ...row("Title"), header: true }, row("Skip buttons", "How long they stay"), row("Next episode")] }, { label: "System", rows: () => [row("Language")] }]
    assert.deepEqual(findRows(all, "SKIP long").map((r) => r.label), ["Playback", "Skip buttons"])
    assert.deepEqual(findRows(all, "system").map((r) => r.label), ["System", "Language"])
    assert.deepEqual(findRows(all, "nope").map((r) => r.label), ["Nothing matches"])
})

test("the hero's own titles: known ones with a picture, once each, the kinds in turns", function () {
    const v = (id, more) => ({ ...show, id, overview: "x", backdrop: "b", votes: 1500, genres: ["Drama"], ...more })
    const good = worthShowing([v(1), v(1), v(2, { backdrop: null }), v(3, { genres: ["Talk"] }), v(4, { votes: 130 }), v(5),
        v(6, { votes: 130, year: new Date().getFullYear() })])
    assert.deepEqual(good.map((x) => x.id), [1, 5, 6])
    assert.deepEqual(takeTurns([[1, 2], [7, 8, 9]]), [1, 7, 2, 8, 9])
})

test("home's titles: up next's first leads, its second is fifth, fifteen in all", function () {
    const v = (id) => ({ ...show, id }), pop = Array.from({ length: 30 }, (_, i) => v(i + 1))
    const ids = (next, n) => arrange(next.map(v), pop.slice(0, n)).map((x) => x.id)
    assert.deepEqual(ids([90, 3, 91], 30), [90, 1, 2, 4, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14])
    assert.deepEqual(ids([], 30).length, 15)
    assert.deepEqual(ids([90], 2), [90, 1, 2])
    assert.deepEqual(ids([90, 91], 1), [90, 1, 91])
})

test("low memory mode starts by itself on old tvs, and on 2022's and later ones by the memory they tell", function () {
    const samsung = (version, gb) => lowMemory(version, 6.5, 7, gb)
    assert.deepEqual([samsung(6, 4), samsung(6.5, undefined), samsung(6.5, 1), samsung(6.5, 2)], [true, true, true, false])
    assert.deepEqual([samsung(7, undefined), samsung(7, 1), samsung(9, 2)], [false, true, false])
})
