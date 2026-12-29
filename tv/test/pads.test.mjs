// controllers: whose buttons they are, what they do, and a press that comes twice counted once
import test from "node:test"
import assert from "node:assert/strict"
import { mkdtempSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join, dirname } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import { build } from "esbuild"

const src = join(dirname(fileURLToPath(import.meta.url)), "..", "src")
const dir = mkdtempSync(join(tmpdir(), "noonix-pads-"))
const load = async (name) => {
    await build({ entryPoints: [join(src, name + ".ts")], bundle: true, format: "esm", outfile: join(dir, name + ".mjs"), logLevel: "error" })
    return import(pathToFileURL(join(dir, name + ".mjs")))
}
const keys = await load("keys"), pads = await load("pads")
test.after(() => rmSync(dir, { recursive: true, force: true }))

const padOf = (on, more = {}) => ({ id: "", mapping: "standard", axes: [0, 0, 0, 0], ...more,
    buttons: Array.from({ length: more.count || 17 }, (_, i) => ({ pressed: on.includes(i), value: 0 })) })
const down = (on, f, more) => pads.actionsOf(padOf(on, more), f, null).down

test("the make comes from the usb ids or the name", () => {
    const of = pads.familyOf
    assert.equal(of("Wireless Controller (STANDARD GAMEPAD Vendor: 054c Product: 0ce6)"), "playstation")
    assert.equal(of("DualSense Edge Wireless Controller"), "playstation")
    assert.equal(of("Wireless Controller"), "playstation")
    assert.equal(of("Xbox Wireless Controller (STANDARD GAMEPAD Vendor: 045e Product: 0b13)"), "xbox")
    assert.equal(of("Xbox 360 Controller (XInput STANDARD GAMEPAD)"), "xbox")
    assert.equal(of("Pro Controller (STANDARD GAMEPAD Vendor: 057e Product: 2009)"), "nintendo")
    assert.equal(of("28de-1102-Steam Controller"), "steam")
    assert.equal(of("USB Gamepad (Vendor: 0079 Product: 0011)"), "generic")
})

test("nintendo confirms with the right button, the others with the bottom one", () => {
    assert.deepEqual(down([0], "xbox"), ["ok"])
    assert.deepEqual(down([1], "xbox"), ["back"])
    assert.deepEqual(down([0], "nintendo"), ["back"])
    assert.deepEqual(down([1], "nintendo"), ["ok"])
    assert.equal(pads.nameOf("nintendo", pads.buttonOf("nintendo", "ok")), "A")
})

test("shoulders, menu keys and the d-pad", () => {
    assert.deepEqual(down([4], "playstation"), ["rewind"])
    assert.deepEqual(down([5], "playstation"), ["forward"])
    assert.deepEqual(down([3, 8], "playstation"), ["menu"])
    assert.deepEqual(down([2, 9], "playstation"), ["playpause"])
    assert.deepEqual(down([12, 15], "xbox"), ["up", "right"])
})

test("a pad the browser doesn't know: the d-pad is the last two axes", () => {
    const raw = { mapping: "", axes: [0, 0, 0, 0, 0, 0, -1, 0] }
    assert.deepEqual(down([], "xbox", raw), ["left"])
    assert.deepEqual(down([2], "playstation", { ...raw, axes: [0, 0] }), ["menu"])
    assert.deepEqual(down([6], "xbox", { mapping: "", axes: [0, 0], count: 11 }), ["menu"])
})

test("the stick lets go later than it takes", () => {
    const at = (x, was) => pads.actionsOf(padOf([], { axes: [x, 0.1] }), "xbox", was).stick
    assert.equal(at(0.5, null), null)
    assert.equal(at(0.7, null), "right")
    assert.equal(at(0.5, "right"), "right")
    assert.equal(at(0.3, "right"), null)
})

test("a pad's press the tv sends as a key too counts once", () => {
    const got = [], from = []
    let t = 1000
    const k = keys.presses((a) => got.push(a), (s) => from.push(s), () => t)
    k.press("down", false, "pad"); t += 20
    k.press("down", false, "keys"); t += 80
    k.release("down", "pad"); t += 20
    k.release("down", "keys"); t += 400
    k.press("down", false, "keys")
    assert.deepEqual(got, ["down", "down"])
    assert.deepEqual(from, ["pad", "keys"])
    k.press("ok", false, "keys"); t += 10
    k.press("ok", false, "pad"); t += 50
    k.release("ok", "pad")
    assert.equal(got.length, 2)
    k.release("ok", "keys")
    assert.deepEqual(got.slice(2), ["ok"])
})

test("ok held is the menu, once, and its release nothing", async () => {
    const got = []
    const k = keys.presses((a) => got.push(a), () => {})
    k.press("ok", false, "pad")
    await new Promise((r) => setTimeout(r, keys.holdMs + 60))
    k.release("ok", "pad")
    assert.deepEqual(got, ["menu"])
})
