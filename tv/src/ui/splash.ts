// the launch intro (qml Splash): the pink blooms out of black while the lockup rises into place, the
// kitty glides to the middle as the name slides in behind it, its antennas sway from the move, it
// smiles, leans in and shrinks away as the pink lifts off the app. only transforms and opacity, so
// the old tvs keep up. a key, a button or a click takes the quick way out; settings › fast intro
// does that every time
import { h, nextFrame } from "./dom"

// the overlay's launch card on a 1920 stage: an 800x480 art box at 62.5 % of the width, centred
const k = 1920 * 0.625 / 800
const bx = (1920 - 800 * k) / 2
const by = (1080 - 480 * k) / 2
const iconSize = 168 * k
const iconX = bx + 91 * k
const iconY = by + 156 * k
const clipX = bx + 175 * k
const shift = 1920 / 2 - clipX
const riseBy = 70 * k

const glide = "cubic-bezier(0.5, 0, 0.1, 1)"
const rise = "cubic-bezier(0.16, 1, 0.3, 1)"

function part(file: string, x: number, y: number, w: number, hh: number, cls?: string): HTMLElement {
    const img = h("img.kpart" + (cls ? "." + cls : ""), { src: "kitty/" + file + ".svg", alt: "" })
    img.style.left = (x / 10.24) + "%"
    img.style.top = (y / 10.24) + "%"
    img.style.width = (w / 10.24) + "%"
    img.style.height = (hh / 10.24) + "%"
    return img
}

function move(el: HTMLElement, transform: string, ms: number, ease: string, extra?: string): void {
    const t = ms ? "transform " + ms + "ms " + ease + ", -webkit-transform " + ms + "ms " + ease + (extra ? ", " + extra : "") : "none"
    el.style.webkitTransition = el.style.transition = t
    el.style.webkitTransform = el.style.transform = transform
}

function fade(el: HTMLElement, to: number, ms: number, ease?: string): void {
    el.style.webkitTransition = el.style.transition = "opacity " + ms + "ms " + (ease || "ease-in-out")
    el.style.opacity = String(to)
}

export function showSplash(stage: HTMLElement, version: string, fast: boolean): Promise<void> {
    const bg = h("div.sbg")
    const name = h("div.sname", { text: "Noonix TV" })
    const nameClip = h("div.sclip", null, name)
    const eyeL = part("eye-left", 376, 544, 88, 112, "eye")
    const eyeR = part("eye-right", 560, 544, 88, 112, "eye")
    const happyL = part("eye-happy-left", 376, 544, 88, 112, "eye")
    const happyR = part("eye-happy-right", 560, 544, 88, 112, "eye")
    const mouth = part("mouth", 456, 688, 112, 48)
    const smile = part("smile", 432, 680, 160, 112, "smile")
    const blush = part("blush", 334, 662, 356, 56)
    const antL = part("antenna-left", 312, 100, 400, 312, "ant")
    const antR = part("antenna-right", 312, 100, 400, 312, "ant")
    antR.className += " r"
    const zoom = h("div.szoom", null,
        part("plate", 0, 0, 1024, 1024), antL, antR, part("head", 232, 300, 560, 544),
        eyeL, eyeR, happyL, happyR, part("features", 280, 640, 464, 96), mouth, smile, blush)
    const lift = h("div.slift", null, zoom)
    const kitty = h("div.skitty", null, lift)
    const ver = h("div.version", { text: version })
    const el = h("div.splash", null, bg, nameClip, kitty, ver)
    kitty.style.left = iconX + "px"
    kitty.style.top = iconY + "px"
    kitty.style.width = kitty.style.height = iconSize + "px"
    nameClip.style.left = clipX + "px"
    name.style.left = (114 * k) + "px"
    happyL.style.opacity = happyR.style.opacity = "0"
    smile.style.opacity = "0"
    blush.style.opacity = "0.5625"
    stage.appendChild(el)

    return new Promise<void>(function (resolve) {
        const timers: number[] = []
        const at = function (ms: number, f: () => void): void { timers.push(window.setTimeout(f, ms)) }
        let phase: "intro" | "show" | "out" = "intro"
        let skipped = fast
        let gone = false
        function finish(): void {
            if (gone) return
            gone = true
            timers.forEach(clearTimeout)
            document.removeEventListener("keydown", skip, true)
            document.removeEventListener("click", skip, true)
            if (el.parentNode) el.parentNode.removeChild(el)
            resolve()
        }
        // the quick way out, from wherever it is
        function out(): void {
            if (phase === "out") return
            phase = "out"
            timers.forEach(clearTimeout)
            move(zoom, "scale(0)", 300, "cubic-bezier(0.55, 0, 1, 0.45)")
            fade(name, 0, 150)
            fade(el, 0, 300)
            at(320, finish)
        }
        function skip(): void {
            skipped = true
            out()
        }
        document.addEventListener("keydown", skip, true)
        document.addEventListener("click", skip, true)

        function show(): void {
            if (skipped) { out(); return }
            phase = "show"
            // the icon to the middle; the name the other way, all of it in behind the icon
            const nw = name.offsetWidth
            move(kitty, "translate3d(" + shift + "px,0,0)", 1000, glide)
            move(nameClip, "translate3d(" + shift + "px,0,0)", 1000, glide)
            move(name, "translate3d(" + (-nw - 4 * k - 114 * k) + "px,0,0)", 1000, glide)
            antL.className += " swing"
            antR.className += " swing"
            // the smile: eyes close into themselves and open as happy arcs, the mouth grows open
            at(1160, function () {
                move(eyeL, "scale(0.25)", 150, "ease-in", "opacity 150ms ease-in")
                move(eyeR, "scale(0.25)", 150, "ease-in", "opacity 150ms ease-in")
                eyeL.style.opacity = eyeR.style.opacity = "0"
                fade(mouth, 0, 120, "ease-in")
                fade(blush, 1, 520)
            })
            at(1230, function () {
                move(smile, "scale(0.45)", 0, "")
                void smile.offsetWidth
                move(smile, "scale(1)", 420, "cubic-bezier(0.33, 1, 0.68, 1)", "opacity 140ms linear")
                smile.style.opacity = "1"
            })
            at(1290, function () {
                [happyL, happyR].forEach(function (e) {
                    move(e, "scale(0.4)", 0, "")
                    void e.offsetWidth
                    move(e, "scale(1)", 360, "cubic-bezier(0.33, 1, 0.68, 1)", "opacity 120ms linear")
                    e.style.opacity = "1"
                })
            })
            // lean in, then all the way out to the middle as the pink lifts off the app
            at(1920, function () { move(zoom, "scale(1.08)", 380, "ease-in-out") })
            at(2300, function () { move(zoom, "scale(0)", 640, "cubic-bezier(0.6, 0, 0.4, 1)") })
            at(2440, function () { fade(el, 0, 520) })
            at(2980, finish)
        }

        if (fast) {
            // straight on the card, then the quick way out
            bg.style.opacity = "1"
            at(300, out)
            return
        }
        // the intro: the pink fades in over the black while the lockup rises into its place, a breath
        move(lift, "translate3d(0," + riseBy + "px,0)", 0, "")
        move(nameClip, "translate3d(0," + riseBy + "px,0)", 0, "")
        kitty.style.opacity = nameClip.style.opacity = "0"
        nextFrame(function () {
            fade(bg, 1, 700)
            move(lift, "translate3d(0,0,0)", 900, rise, "opacity 550ms ease-out")
            move(nameClip, "translate3d(0,0,0)", 900, rise, "opacity 550ms ease-out")
            kitty.style.webkitTransition = kitty.style.transition = "opacity 550ms ease-out"
            kitty.style.opacity = nameClip.style.opacity = "1"
            at(1100, function () {
                // the rise moved the clip: the glide starts from where it is
                move(nameClip, "translate3d(0,0,0)", 0, "")
                show()
            })
        })
    })
}
