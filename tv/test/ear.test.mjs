// timing by ear: the same cases as core/src/ear.rs
import test from "node:test"
import assert from "node:assert/strict"
import { mkdtempSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join, dirname } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import { build } from "esbuild"

const here = dirname(fileURLToPath(import.meta.url))
const out = mkdtempSync(join(tmpdir(), "noonix-tv-test-"))
await build({ entryPoints: [join(here, "../src/data/ear.ts")], bundle: true, format: "esm", platform: "node", outfile: join(out, "ear.mjs"), logLevel: "silent" })
const ear = await import(pathToFileURL(join(out, "ear.mjs")).href)
rmSync(out, { recursive: true, force: true })
const c = (start, text) => ({ start, end: start + 1, text })

test("only what is said", function () {
    assert.equal(ear.said("[door slams]"), "")
    assert.equal(ear.said("♪ la la la ♪"), "")
    assert.equal(ear.said("- JOHN: Where are you?\n- (sighs) Here."), "Where are you? Here.")
    assert.equal(ear.said("Gde si, čoveče? Đak."), "Gde si, čoveče? Đak.")
    assert.equal(ear.said("どこにいるの"), "")
})

test("the next line worth waiting for", function () {
    const l = [c(1, "Hello there, you"), c(14, "Yeah."), c(16, "[music]"), c(18, "I told you so."), c(90, "Much later on.")]
    assert.deepEqual(ear.next(l, 1), { text: "I told you so.", start: 18, before: "Yeah." })
    assert.equal(ear.next(l, 30).start, 90)
    assert.equal(ear.next(l, 100), null)
    assert.equal(ear.next([c(14, "Yeah."), c(60, "I told you so.")], 0).start, 14)
})
