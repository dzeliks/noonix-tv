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
export * as quality from ${JSON.stringify(join(here, "../src/data/quality.ts"))}
export * as settings from ${JSON.stringify(join(here, "../src/data/settings.ts"))}
export * as look from ${JSON.stringify(join(here, "../src/ui/look.ts"))}
`)
await build({ entryPoints: [entry], bundle: true, format: "esm", platform: "node", outfile: join(out, "t.mjs"), logLevel: "silent",
    define: { __SR__: "{}", __TMDB_KEY__: "\"\"", __TMDB_TOKEN__: "\"\"", __HIDE__: "\"\"", __VERSION__: "\"test\"" } })
const { memory, sources, quality, settings, look, torrentwait } = await import(pathToFileURL(join(out, "t.mjs")).href)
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

const names = (list) => sources.rank(list, 120).map((s) => s.title.split("\n")[0])

test("ranking: torrents need people for their bitrate, one to fetch first goes last", function () {
    const t = (name, resolution, gb, seeders) => stream(name, { resolution, size: gb * 1e9, seeders, torrent: true })
    assert.deepEqual(names([t("Few4k", 2160, 14, 20), t("Fine", 1080, 4, 40)]), ["Fine", "Few4k"])
    assert.deepEqual(names([t("Fine", 1080, 4, 400), t("Enough4k", 2160, 14, 40)]), ["Enough4k", "Fine"])
    // 40 people are enough for 4 gb, not for 40
    assert.deepEqual(names([t("Huge", 1080, 40, 40), t("Small", 1080, 4, 40)]), ["Small", "Huge"])
    assert.deepEqual(names([t("Some", 1080, 4, 12), t("Many", 1080, 4, 300)]), ["Many", "Some"])
    assert.deepEqual(names([stream("Cold4k", { resolution: 2160, cached: false }), t("Few", 1080, 4, 5), stream("Ready720", { resolution: 720, cached: true })]),
        ["Ready720", "Few", "Cold4k"])
})

test("ranking: the hdr setting decides within a resolution", function () {
    const list = () => [stream("Sdr", { resolution: 2160, cached: true, hdr: ["SDR"] }), stream("Hdr", { resolution: 2160, cached: true, hdr: ["DV", "HDR10"] }),
        stream("Hd", { cached: true, hdr: ["HDR10"] })]
    const put = (hdr) => localStorage.setItem("noonix:settings", JSON.stringify({ hdr, quality: "max" }))
    put("on")
    assert.deepEqual(names(list()), ["Hdr", "Sdr", "Hd"])
    put("off")
    assert.deepEqual(names(list()), ["Sdr", "Hdr", "Hd"])
    localStorage.removeItem("noonix:settings")
})

test("the release that played last doesn't go first when it would stall", function () {
    const s = (more) => stream("Show.S01E02.1080p.WEB-DL-GRP.mkv", more)
    assert.equal(memory.steady(s({ cached: true }), true), true)
    assert.equal(memory.steady(s({}), true), false)
    assert.equal(memory.steady(s({}), false), true)
    assert.equal(memory.steady(s({ cached: false }), false), false)
    assert.equal(memory.steady(s({ torrent: true, thin: true }), false), false)
})

test("low memory mode: nothing above 1080p, but your own files and a title that only has 4k", function () {
    const uhd = stream("Uhd", { resolution: 2160, cached: true }), hd = stream("Hd", { cached: true }), own = stream("Own", { resolution: 2160, share: true })
    const titles = (list) => sources.rank(list).map((s) => s.title.split("\n")[0])
    const mode = (m) => { localStorage.setItem("noonix:settings", JSON.stringify({ lowMode: m, quality: "2160" })); look.apply() }
    globalThis.window ||= globalThis
    globalThis.document = { documentElement: {} }
    mode("on")
    assert.equal(quality.current().id, "hd")
    assert.deepEqual(quality.offered().map((l) => l.id), ["light", "hd"])
    assert.deepEqual(titles([uhd, hd]), ["Hd"])
    assert.deepEqual(titles([uhd, hd, own]).sort(), ["Hd", "Own"])
    assert.deepEqual(titles([uhd]), ["Uhd"])
    mode("off")
    assert.deepEqual(titles([uhd, hd]), ["Uhd", "Hd"])
    localStorage.removeItem("noonix:settings")
    delete globalThis.document
})

test("picture quality: by the processor once it's measured", function () {
    const most = function (points, more) {
        if (points) localStorage.setItem("noonix:frames", JSON.stringify(points))
        else localStorage.removeItem("noonix:frames")
        localStorage.setItem("noonix:settings", JSON.stringify(more || {}))
        return quality.most().id
    }
    const uhd = quality.level("4k").cpu, max = quality.level("max").cpu
    assert.deepEqual([0, uhd - 1, uhd, max - 1, max, 9 * max].map((p) => most(p)), ["max", "hd", "4k", "4k", "max", "max"])
    // the phone core the points were set by is a tv's kind: it takes everything
    assert.ok(max < 180)
    assert.equal(most(9 * max, { lowMode: "on" }), "hd")
    // a pick from before can't ask for more than the tv takes
    most(uhd - 1, { quality: "max" })
    assert.equal(quality.chosen().id, "hd")
    localStorage.removeItem("noonix:frames")
    localStorage.removeItem("noonix:settings")
})

test("picture quality: the levels as the other builds have them, old picks carried over", function () {
    const put = (s) => localStorage.setItem("noonix:settings", JSON.stringify(s))
    for (const [old, now] of [["2160", "4k"], ["1080", "hd"], ["720", "light"], ["auto", "auto"], ["max", "max"]]) {
        put({ quality: old })
        assert.equal(settings.all().quality, now)
    }
    assert.deepEqual([300, 120, 60, 30, 10].map((m) => quality.fits(m).id), ["max", "max", "4k", "hd", "light"])
    const remux = { resolution: 2160, source: "Remux", mbps: 70 }, web = { resolution: 2160, source: "WEB-DL", mbps: 20 }, hd = { resolution: 1080, source: "WEB-DL", mbps: 6 }
    put({ quality: "4k" })
    assert.deepEqual([remux, web, hd].map((s) => quality.over(s, quality.current())), [true, false, false])
    put({ quality: "max" })
    assert.deepEqual([remux, web, hd].map((s) => quality.below(s).id), ["4k", "hd", "light"])
    // lighter for now: held, and gone with a new pick
    quality.hold(quality.level("hd"))
    assert.deepEqual([quality.current().id, quality.holding().id], ["hd", "hd"])
    quality.hold(null)
    assert.equal(quality.current().id, "max")
    localStorage.removeItem("noonix:settings")
})

test("your own file isn't held to the picture quality", function () {
    localStorage.setItem("noonix:settings", JSON.stringify({ quality: "light" }))
    const own = stream("Own", { resolution: 2160, share: true, size: 60 * 1073741824 }), net = stream("Net", { resolution: 2160 })
    sources.rank([own, net])
    assert.deepEqual([own.warn, net.warn], [null, "level"])
    localStorage.removeItem("noonix:settings")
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
