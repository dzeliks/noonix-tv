// the source list's pure parts: the viewers' memory, the torrent link, the ranking
import test from "node:test"
import assert from "node:assert/strict"
import { mkdtempSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join, dirname } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import { build } from "esbuild"

// the tv's storage, in memory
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
writeFileSync(entry, `export * as memory from ${JSON.stringify(join(here, "../src/data/memory.ts"))}
export * as sources from ${JSON.stringify(join(here, "../src/data/sources.ts"))}
export * as torrentwait from ${JSON.stringify(join(here, "../src/data/torrentwait.ts"))}
export * as look from ${JSON.stringify(join(here, "../src/ui/look.ts"))}
`)
await build({ entryPoints: [entry], bundle: true, format: "esm", platform: "node", outfile: join(out, "t.mjs"), logLevel: "silent",
    define: { __SR__: "{}", __TMDB_KEY__: "\"\"", __TMDB_TOKEN__: "\"\"", __HIDE__: "\"\"", __VERSION__: "\"test\"" } })
const { memory, sources, look, torrentwait } = await import(pathToFileURL(join(out, "t.mjs")).href)
rmSync(out, { recursive: true, force: true })

function stream(name, more) {
    return Object.assign({ title: name + "\n👤 12 💾 2 GB", filename: name, resolution: 1080, hdr: [], codec: "", audio: [], source: "WEB-DL",
        size: 2 * 1073741824, cached: null, torrent: false, seeders: null, warn: null }, more || {})
}

test("file keys and release groups", function () {
    assert.equal(memory.fileKey(stream("Show.S01E01.1080p.WEB-DL-GRP.mkv")), "show.s01e01.1080p.web-dl-grp.mkv")
    assert.equal(memory.fileKey({ title: "  Some Title \nsecond line", filename: "" }), "some title")
    assert.equal(memory.groupOf(stream("Show.S01E01.1080p.WEB-DL-GRP.mkv")), "grp")
    assert.equal(memory.groupOf(stream("Show.S01E01.2160p.x265-NTb[rartv].mkv")), "ntb")
    assert.equal(memory.groupOf(stream("Movie 2020 1080p")), null)
})

test("liked first, reported last, the rest as ranked", function () {
    const a = stream("A.S01E01-ONE.mkv"), b = stream("B.S01E01-TWO.mkv"), c = stream("C.S01E01-THREE.mkv"), d = stream("D.S01E02-TWO.mkv")
    assert.deepEqual(memory.order("show", 1, [a, b, c]), [a, b, c])
    memory.report(a)
    memory.like("show", 1, c)
    assert.deepEqual(memory.order("show", 1, [a, b, c]), [c, b, a])
    // the liked group lifts another episode of the same show, not another show
    memory.like("show", 1, b)
    assert.deepEqual(memory.order("show", 1, [c, a, d]).map(memory.fileKey), [c, d, a].map(memory.fileKey))
    assert.equal(memory.isBad(a), true)
    memory.like("show", 1, a)
    assert.equal(memory.isBad(a), false)
})

test("a picked file comes back, another title's never goes first", function () {
    const old = stream("Gumball.S01E01.1080p.WEB.H264-LACTEL.mkv"), other = stream("Weird.Gumball.S01E01.1080p.WEB-DL-NTb.mkv", { off: true, cached: true })
    assert.deepEqual(memory.order("show", 9, [other, old], 1, 1), [old, other])
    assert.equal(memory.skipped(other), true)
    // liking it by watching teaches nothing about the show
    memory.like("show", 9, other)
    assert.deepEqual(memory.order("show", 9, [other, old], 1, 1), [old, other])
    const third = stream("Gumball.S01E01.720p.WEB-ZZZ.mkv")
    memory.pick("show", 9, 1, 1, third)
    assert.deepEqual(memory.order("show", 9, [old, third, other], 1, 1), [third, old, other])
    // it failed: not by itself again
    memory.failed(third)
    assert.equal(memory.skipped(third), true)
    assert.deepEqual(memory.order("show", 9, [third, old], 1, 1), [old, third])
})

test("torrent links the way stremio builds them", function () {
    const h = "0123456789abcdef0123456789abcdef01234567"
    assert.equal(sources.torrentUrl("http://pc:11470", {}, h), "http://pc:11470/" + h + "/-1")
    assert.equal(sources.torrentUrl("http://pc:11470", { fileIdx: 3, sources: ["tracker:udp://t.example:1337", 5] }, h),
        "http://pc:11470/" + h + "/3?tr=" + encodeURIComponent("tracker:udp://t.example:1337"))
    assert.equal(sources.torrentUrl("http://pc:11470", { url: "magnet:?xt=urn:btih:" + h + "&tr=udp%3A%2F%2Fa.example%3A80", fileMustInclude: ["e01"] }, h),
        "http://pc:11470/" + h + "/-1?tr=" + encodeURIComponent("tracker:udp://a.example:80") + "&f=e01")
})

test("ranking: ready links first, then sharper, a cam never", function () {
    const cam = stream("Cam", { source: "CAM" })
    const sd = stream("Sd", { resolution: 720, cached: true })
    const hd = stream("Hd", { resolution: 1080, cached: true })
    const hdr = stream("Hdr", { resolution: 1080, cached: true, hdr: ["HDR10"] })
    const lonely = stream("Lonely", { resolution: 2160, torrent: true, seeders: 1, cached: undefined })
    const shared = stream("Shared", { resolution: 1080, torrent: true, seeders: 80, cached: undefined })
    // an addon that doesn't say how many share it
    const silent = stream("Silent", { resolution: 1080, torrent: true, seeders: null, cached: undefined })
    const got = sources.rank([silent, lonely, shared, cam, sd, hd, hdr, stream("Hd", { resolution: 1080, cached: true })]).map(function (s) { return s.title.split("\n")[0] })
    assert.deepEqual(got, ["Hdr", "Hd", "Sd", "Shared", "Lonely", "Silent"])
})

test("low memory mode: nothing above 1080p, but your own files and a title that only has 4k", function () {
    const uhd = stream("Uhd", { resolution: 2160, cached: true }), hd = stream("Hd", { cached: true }), own = stream("Own", { resolution: 2160, share: true })
    const titles = (list) => sources.rank(list).map((s) => s.title.split("\n")[0])
    const mode = (m) => { localStorage.setItem("noonix:settings", JSON.stringify({ lowMode: m, quality: "2160" })); look.apply() }
    globalThis.window ||= globalThis
    globalThis.document = { documentElement: {} }
    mode("on")
    assert.equal(sources.maxResolution(), 1080)
    assert.deepEqual(titles([uhd, hd]), ["Hd"])
    assert.deepEqual(titles([uhd, hd, own]).sort(), ["Hd", "Own"])
    assert.deepEqual(titles([uhd]), ["Uhd"])
    mode("off")
    assert.deepEqual(titles([uhd, hd]), ["Uhd", "Hd"])
    localStorage.removeItem("noonix:settings")
    delete globalThis.document
})

test("a library file on a share comes first, with no addons and no imdb id", async function () {
    localStorage.setItem("noonix:libraryFiles", JSON.stringify([
        { path: "smb://nas/Media/Movies/Sintel.2010.1080p.mkv", size: 3e9, mtime: 1, kind: "movie", tmdb: 45745, season: null, episode: null, name: "Sintel", year: 2010 },
        { path: "smb://nas/Media/Shows/X/S01E02.ts", size: 1e9, mtime: 1, kind: "episode", tmdb: 7, season: 1, episode: 2, name: "X", year: null },
    ]))
    const got = await sources.streams({ kind: "movie", imdb: "", tmdb: 45745 })
    assert.equal(got.length, 1)
    assert.deepEqual([got[0].share, got[0].addon, got[0].resolution, got[0].url], [true, "Network share", 1080, "smb://nas/Media/Movies/Sintel.2010.1080p.mkv"])
    // a .ts file isn't a cam copy
    const ep = await sources.streams({ kind: "show", imdb: "", tmdb: 7, season: 1, episode: 2 })
    assert.equal(ep.length, 1)
    assert.equal((await sources.streams({ kind: "show", imdb: "", tmdb: 7, season: 1, episode: 3 })).length, 0)
    localStorage.removeItem("noonix:libraryFiles")
})

test("a torrent that's awaited: nobody for half a minute, no data that long, or three minutes in all", function () {
    const s = (peers, downloaded, downloadSpeed) => ({ peers, downloaded, downloadSpeed })
    // an older server says nothing
    assert.equal(torrentwait.follow(0)({}, 1000), null)
    const nobody = torrentwait.follow(0)
    assert.deepEqual([nobody(s(0, 0, 0), 29000).phase, nobody(s(0, 0, 0), 29000).giveUp, nobody(s(0, 0, 0), 30000).giveUp], ["looking", false, true])
    // slow but coming: kept, up to three minutes
    const slow = torrentwait.follow(0)
    for (let t = 1; t < 180; t++) assert.equal(slow(s(2, t * 1000, 1000), t * 1000).giveUp, false, t + " s")
    assert.equal(slow(s(2, 1e6, 1000), 180000).giveUp, true)
    // found late: their half minute starts then
    const late = torrentwait.follow(0)
    late(s(0, 0, 0), 25000)
    assert.equal(late(s(1, 0, 0), 28000).giveUp, false)
    assert.equal(late(s(1, 0, 0), 50000).phase, "stalled")
    assert.equal(late(s(1, 0, 0), 58000).giveUp, true)
    assert.equal(torrentwait.statsUrl("http://127.0.0.1:11470/" + "a".repeat(40) + "/-1?tr=x"), "http://127.0.0.1:11470/" + "a".repeat(40) + "/stats.json")
    assert.equal(torrentwait.statsUrl("https://x.example/movie.mkv"), "")
    assert.deepEqual([torrentwait.rateText(812000, "."), torrentwait.rateText(3240000, ","), torrentwait.rateText(12.4e6, ".")], ["812 KB/s", "3,2 MB/s", "12 MB/s"])
})
