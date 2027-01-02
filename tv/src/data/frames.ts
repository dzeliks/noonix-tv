// the speed check's processor work: core bench/decoder.rs, the same blocks in js. work shaped like a video decoder's
// (serial arithmetic decoding, integer transforms, 10-bit filtering), so what comes out is real frames

/** blocks of it a tv's js does in the time its chip decodes one real 4k frame. from a phone with a tv's kind of core (arm
 *  cortex-a55, 1.77 ghz): native code decodes 1.80 frames a second there (the core's count, held against a real 4k hevc
 *  clip), the same work in its browser makes 19200 blocks a second */
const BLOCKS_PER_FRAME = 10650

/** processor points: 4k frames one core would decode in 100 s. at least 1 (0: not measured) */
export function points(blocksPerSecond: number): number {
    return Math.max(1, Math.round(blocksPerSecond * 100 / BLOCKS_PER_FRAME))
}

const PLANE = 256
const TAPS = [-1, 4, -11, 40, 40, -11, 4, -1]

export class Decoder {
    private bits = new Uint8Array(1 << 16)
    reference = new Uint16Array(PLANE * PLANE)
    out = new Uint16Array(PLANE * PLANE)
    private ctx = new Uint8Array(64)
    private pos = 0
    private range = 510
    private value = 0
    private x = 0
    private y = 0
    private coeff = new Int32Array(64)
    private rows = new Int32Array(64)
    private res = new Int32Array(64)

    /** next: random 32-bit numbers (the test hands in the core's own) */
    constructor(next: () => number) {
        for (let i = 0; i < this.bits.length; i++) this.bits[i] = next()
        for (let i = 0; i < this.reference.length; i++) this.reference[i] = next() & 0x3ff
    }

    private bin(c: number): number {
        const state = this.ctx[c]
        const lps = 2 + ((this.range >> 6) & 3) * 4 + (63 - state) * 2
        let range = this.range - lps, value = this.value, bit = 0
        if (value >= range << 7) {
            value -= range << 7
            range = lps
            this.ctx[c] = state ? state - 1 : 0
            bit = 1
        } else this.ctx[c] = state < 62 ? state + 1 : 62
        while (range < 256) {
            range <<= 1
            this.pos = (this.pos + 1) & 0xffff
            value = ((value << 1) | (this.bits[this.pos] & 1)) & 0xffff
        }
        this.range = range
        this.value = value
        return bit
    }

    block(): void {
        const coeff = this.coeff, rows = this.rows, res = this.res
        for (let k = 0; k < 64; k++) {
            let v = 0
            if (this.bin(k) === 1) {
                let level = 1
                while (level < 16 && this.bin((k + level) & 63) === 1) level++
                v = (this.bin(63) === 1 ? -level : level) * 16
            }
            coeff[k] = v
        }
        for (let i = 0; i < 8; i++) idct8(coeff, i * 8, 1, rows, 7)
        for (let j = 0; j < 8; j++) idct8(rows, j, 8, res, 12)
        const from = this.reference, out = this.out, bx = this.x, by = this.y
        for (let yy = 0; yy < 16; yy++) {
            for (let xx = 0; xx < 16; xx++) {
                const at = ((by + yy) % (PLANE - 8)) * PLANE + (bx + xx) % (PLANE - 8)
                let p = 0
                for (let k = 0; k < 8; k++) p += TAPS[k] * from[at + k]
                const v = (((p + 32) / 64) | 0) + res[(yy & 7) * 8 + (xx & 7)]
                out[at] = v < 0 ? 0 : v > 1023 ? 1023 : v
            }
        }
        this.x = (this.x + 16) % PLANE
        if (this.x) return
        this.y = (this.y + 16) % PLANE
        // the next ones predict from these now and then, like a p frame
        if (!this.y) { this.reference = out; this.out = from }
    }
}

/** hevc's 8-point inverse transform, one row or column (step) of s into the same place in d */
function idct8(s: Int32Array, at: number, step: number, d: Int32Array, shift: number): void {
    const s0 = s[at], s1 = s[at + step], s2 = s[at + 2 * step], s3 = s[at + 3 * step]
    const s4 = s[at + 4 * step], s5 = s[at + 5 * step], s6 = s[at + 6 * step], s7 = s[at + 7 * step]
    const o0 = 89 * s1 + 75 * s3 + 50 * s5 + 18 * s7, o1 = 75 * s1 - 18 * s3 - 89 * s5 - 50 * s7
    const o2 = 50 * s1 - 89 * s3 + 18 * s5 + 75 * s7, o3 = 18 * s1 - 50 * s3 + 75 * s5 - 89 * s7
    const eo0 = 83 * s2 + 36 * s6, eo1 = 36 * s2 - 83 * s6
    const ee0 = 64 * s0 + 64 * s4, ee1 = 64 * s0 - 64 * s4
    const e0 = ee0 + eo0, e1 = ee1 + eo1, e2 = ee1 - eo1, e3 = ee0 - eo0
    d[at] = (e0 + o0) >> shift
    d[at + step] = (e1 + o1) >> shift
    d[at + 2 * step] = (e2 + o2) >> shift
    d[at + 3 * step] = (e3 + o3) >> shift
    d[at + 4 * step] = (e3 - o3) >> shift
    d[at + 5 * step] = (e2 - o2) >> shift
    d[at + 6 * step] = (e1 - o1) >> shift
    d[at + 7 * step] = (e0 - o0) >> shift
}

const WARM = 400, FOR = 1600, SLICE = 40, PAUSE = 8

/** measures this tv, a slice at a time so the page keeps drawing. the js engine warms up first, then the faster half of
 *  the slices counts (something else going on only ever makes one slower) */
export function measure(): Promise<number> {
    return new Promise<number>(function (ok) {
        let seed = 0x9e3779b9
        const dec = new Decoder(function () {
            seed ^= seed << 13
            seed ^= seed >>> 17
            seed ^= seed << 5
            return seed >>> 0
        })
        const clock = window.performance && performance.now ? function () { return performance.now() } : Date.now
        const rates: number[] = []
        let spent = 0
        const piece = function (): void {
            const from = clock()
            let t = from, n = 0
            while (t - from < SLICE) {
                for (let i = 0; i < 16; i++) dec.block()
                n += 16
                t = clock()
            }
            spent += t - from
            if (spent > WARM) rates.push(n * 1000 / (t - from))
            if (spent < WARM + FOR) { setTimeout(piece, PAUSE); return }
            rates.sort(function (a, b) { return b - a })
            const best = rates.slice(0, Math.ceil(rates.length / 2))
            ok(best.reduce(function (a, b) { return a + b }, 0) / best.length)
        }
        piece()
    })
}
