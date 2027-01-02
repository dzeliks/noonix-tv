// the speed check's processor work lands on the same pixels as the core's (core/src/bench/decoder.rs same_everywhere)
import test from "node:test"
import assert from "node:assert/strict"
import { mkdtempSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join, dirname } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import { build } from "esbuild"

const here = dirname(fileURLToPath(import.meta.url))
const out = mkdtempSync(join(tmpdir(), "noonix-tv-test-"))
await build({ entryPoints: [join(here, "../src/data/frames.ts")], bundle: true, format: "esm", platform: "node", target: "es2015", outfile: join(out, "t.mjs"), logLevel: "silent" })
const { Decoder, points } = await import(pathToFileURL(join(out, "t.mjs")).href)
rmSync(out, { recursive: true, force: true })

const M = (1n << 64n) - 1n
function seeded(seed) {
    let s = (BigInt(seed) * 0x9e3779b97f4a7c15n & M) | 1n
    return function () {
        s ^= s << 13n & M
        s ^= s >> 7n
        s ^= s << 17n & M
        return Number(s & 0xffffffffn)
    }
}

test("same pixels as the core", function () {
    const d = new Decoder(seeded(1))
    for (let i = 0; i < 3000; i++) d.block()
    let h = 0n
    for (const plane of [d.out, d.reference]) for (const v of plane) h = h * 31n + BigInt(v) & M
    assert.equal(h, 7355553605840988953n)
})

test("points are 4k frames in 100 seconds, a measured tv never reads 0", function () {
    assert.equal(points(19200), 180)
    assert.equal(points(1), 1)
})
