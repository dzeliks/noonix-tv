// what a name says about the title, against the cases the core passes too (core/fixtures/title-fits.json)
import test from "node:test"
import assert from "node:assert/strict"
import { readFileSync, mkdtempSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join, dirname } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import { build } from "esbuild"

const here = dirname(fileURLToPath(import.meta.url))
const out = mkdtempSync(join(tmpdir(), "noonix-tv-test-"))
await build({ entryPoints: [join(here, "../src/data/ident.ts")], bundle: true, format: "esm", platform: "node", outfile: join(out, "ident.mjs"), logLevel: "silent" })
const ident = await import(pathToFileURL(join(out, "ident.mjs")).href)
rmSync(out, { recursive: true, force: true })
const cases = JSON.parse(readFileSync(join(here, "../../core/fixtures/title-fits.json"), "utf8"))

test("title fits", function () {
    for (const c of cases.fits) assert.equal(ident.fit(cases.titles[c.title], c.name), c.fit, c.title + ": " + c.name)
})

test("release families", function () {
    for (const c of cases.groups) assert.equal(ident.family(c.name), c.family, c.name)
})
