// the speed check (qml SpeedCheck, Gauge): the internet, then this tv, each on a dial cut into the picture quality
// levels. what you can watch is the weaker of the two
import { h, nextFrame } from "./dom"
import * as frost from "./frost"
import { tr } from "../i18n"
import { Action } from "../keys"
import { Screen } from "./app"
import * as quality from "../data/quality"
import * as speed from "../data/speed"

const colors = ["#FF7A6B", "#FFC24B", "#32D583", "#63C7FF"]
const SVG = "http://www.w3.org/2000/svg"
// the dial: its middle, its size, where it starts and how far round it goes (degrees)
const cx = 185, cy = 112, r = 104, from = -210, sweep = 240
/** the internet dial's end, mbit/s */
const netTop = 600

interface Gauge {
    el: HTMLElement
    /** at: 0-1 along the dial, null: nothing yet; zone: the level it came to (-1: still measuring) */
    draw(at: number | null, zone: number, number: string, unit: string, note: string): void
    /** both are in: only the weaker one keeps its colour */
    chosen(on: boolean): void
    wait(on: boolean): void
}

function spot(deg: number): string {
    const a = deg * Math.PI / 180
    return (cx + r * Math.cos(a)).toFixed(2) + " " + (cy + r * Math.sin(a)).toFixed(2)
}

function gauge(title: string): Gauge {
    const n = quality.LEVELS.length, step = sweep / n
    const svg = document.createElementNS(SVG, "svg")
    svg.setAttribute("width", "370")
    svg.setAttribute("height", "180")
    const arcs = quality.LEVELS.map(function (_l, i) {
        const p = document.createElementNS(SVG, "path")
        p.setAttribute("d", "M" + spot(from + i * step + 4.8) + "A" + r + " " + r + " 0 0 1 " + spot(from + (i + 1) * step - 4.8))
        svg.appendChild(p)
        return p as SVGPathElement
    })
    const needle = h("div.gneedle"), num = h("div.gnum"), unitEl = h("div.gunit"), word = h("div.gword")
    const dial = h("div.gdial", null, needle, h("div.ghub"))
    dial.insertBefore(svg, needle)
    const el = h("div.gauge", null, h("div.gtitle", { text: title }), dial, num, unitEl, word)
    let under = -1, zone = -1, lit = true, noted = false
    const paint = function (): void {
        arcs.forEach(function (p, i) { p.style.stroke = i !== under ? "rgba(255, 255, 255, 0.16)" : lit ? colors[i] : "rgba(255, 255, 255, 0.85)" })
        word.style.color = zone < 0 || noted ? "" : lit ? colors[zone] : "#fff"
    }
    return {
        el,
        draw(at, z, number, unit, note): void {
            const k = at === null ? 0 : Math.max(0, Math.min(1, at))
            zone = z
            under = at === null || k <= 0.002 && z < 0 ? -1 : z >= 0 ? z : Math.min(n - 1, Math.floor(k * n))
            noted = !!note
            needle.style.webkitTransform = needle.style.transform = "rotate(" + (from + sweep * k + 90) + "deg)"
            needle.style.opacity = at === null ? "0.4" : "1"
            num.textContent = number || "–"
            num.className = "gnum" + (number ? "" : " none")
            unitEl.textContent = unit
            word.textContent = note || (z >= 0 ? quality.name(quality.LEVELS[z]) : "")
            word.className = "gword" + (z >= 0 && !note ? " done" : "")
            paint()
        },
        chosen(on): void { lit = on; paint() },
        wait(on): void { el.style.opacity = on ? "0.5" : "" },
    }
}

/** where a reading is along the dial: the levels are as wide as each other */
function along(mbps: number): number {
    const l = quality.LEVELS
    for (let i = l.length - 1; i >= 0; i--) {
        const end = l[i + 1] ? l[i + 1].net : netTop
        if (mbps >= l[i].net) return (i + Math.min(1, (mbps - l[i].net) / (end - l[i].net))) / l.length
    }
    return 0
}

/** auto: it starts measuring at once; else the last reading stands there */
export function speedScreen(close: () => void, auto: boolean): Screen {
    let choice = 1, alive = true, phase: "" | "net" | "tv" = "", run = 0
    const net = gauge(tr("Internet")), tv = gauge(tr("This TV"))
    const head = h("div.shead2"), why = h("div.swhy")
    const again = h("div.button"), done = h("div.button", { text: tr("Done") })
    const el = h("div.prompt.card.speed", null, h("div.box", null, h("div.question", { text: tr("Speed check") }),
        h("div.gauges", null, net.el, tv.el), h("div.sverdict", null, head, why), h("div.buttons", null, again, done)))
    frost.glass(el)
    nextFrame(function () { el.className += " in" })

    const light = function (): void {
        again.textContent = phase === "net" ? tr("Skip") : tr("Run Again")
        again.className = "button" + (choice === 0 ? " lit" : "") + (phase === "tv" ? " off" : "")
        done.className = "button" + (choice === 1 ? " lit" : "")
    }
    const unit = tr("Mbit/s")
    const verdict = function (mbps: number | null): void {
        const t = quality.LEVELS.indexOf(quality.most()), n = mbps === null ? -1 : quality.LEVELS.indexOf(quality.fits(mbps))
        // no reading: what settings recommend without one
        const l = n < 0 ? quality.recommended() : quality.LEVELS[Math.min(t, n)]
        net.chosen(n >= 0 && n <= t)
        tv.chosen(n < 0 || t <= n)
        head.textContent = tr("You can watch up to %1", quality.name(l))
        why.textContent = mbps === null ? tr("No internet reading, so it goes by this TV alone") : tr("You can change the picture quality any time in Settings › Picture quality")
    }
    // what this tv takes goes by its screen, its processor and its memory together: the dial stands in that level's
    // middle, the number is the processor's part
    const tvDone = function (points: number | null): void {
        const z = quality.LEVELS.indexOf(quality.most())
        tv.draw((z + 0.5) / quality.LEVELS.length, z, points === null ? "" : String(points), points === null ? "" : tr("processor points"), "")
    }
    const netDone = function (mbps: number | null, note: string): void {
        if (mbps === null) net.draw(null, -1, "", unit, note)
        else net.draw(along(mbps), quality.LEVELS.indexOf(quality.fits(mbps)), String(mbps), unit, "")
    }

    function start(): void {
        if (phase) return
        const my = ++run
        const mine = function (): boolean { return alive && my === run }
        phase = "net"
        head.textContent = why.textContent = ""
        net.chosen(true)
        tv.chosen(true)
        net.draw(0, -1, "", unit, tr("Measuring…"))
        tv.draw(null, -1, "", "", tr("Waiting"))
        tv.wait(true)
        light()
        // one after the other: the processor's part would slow the download down
        let got: number | null = null
        const then = function (): void {
            if (!mine()) return
            phase = "tv"
            tv.wait(false)
            tv.draw(0, -1, "", "", tr("Measuring…"))
            light()
            speed.cpu().then(function (points) {
                if (!mine()) return
                phase = ""
                tvDone(points)
                verdict(got)
                light()
            })
        }
        speed.run(function (m) { if (mine() && phase === "net") net.draw(along(m), -1, String(m), unit, tr("Measuring…")) }).then(function (x) {
            got = x.mbps
            if (mine()) netDone(got, "")
            then()
        }, function (e) {
            if (mine()) netDone(null, String(e && e.message) === "skipped" ? tr("Skipped") : tr("No connection"))
            then()
        })
    }
    function act(): void {
        if (choice === 1) { close(); return }
        if (phase === "net") speed.skip(); else start()
    }

    const last = speed.last()
    netDone(last ? last.mbps : null, last ? "" : tr("Not measured yet"))
    tvDone(speed.power() || null)
    verdict(last ? last.mbps : null)
    light()
    // the card fades in first
    if (auto) setTimeout(function () { if (alive) start() }, 350)

    return {
        el,
        point(t: HTMLElement): boolean | "back" {
            if (again.contains(t)) { choice = 0; light(); act() }
            else if (done.contains(t)) close()
            else if (!el.firstChild || !el.firstChild.contains(t)) return "back"
            return true
        },
        action(a: Action): boolean {
            if (a === "left") choice = 0
            else if (a === "right") choice = 1
            else if (a === "ok") { act(); return true }
            else if (a === "back") { close(); return true }
            light()
            return true
        },
        closed(): void { alive = false; if (phase === "net") speed.skip() },
    }
}
