// the colours picked in settings › appearance (themes/themes.json): variables on <html>, style.css has the rest.
// the accent is for the main button, what's picked and how far something is; white stays the focus
import { themes, Theme } from "../data/themes"
import * as settings from "../data/settings"
import { language } from "../i18n"
import { h } from "./dom"

export let now: Theme = themes[0]

export function name(t: Theme): string { return language() === "sr" ? t.sr : t.name }

function rgb(hex: string): number[] { return [1, 3, 5].map(function (i) { return parseInt(hex.substr(i, 2), 16) }) }

/** its deepest colour as "r,g,b" (the pages' shades fade into it) */
export function deep(): string { return rgb(now.deep).join(",") }

/** the backdrop of a page with no artwork: top to bottom, or two hues at an angle going dark (qml Sky) */
export function sky(t: Theme): string {
    if (!t.two) return "linear-gradient(to bottom, " + t.wideTop + ", " + t.wideEnd + ")"
    const d = rgb(t.deep).join(",")
    return "linear-gradient(to bottom, rgba(" + d + ",0), rgba(" + d + ",0.82)), linear-gradient(" + t.angle + "deg, " + t.c1 + " 8%, " + t.c2 + " 92%)"
}

export function apply(): void {
    const id = settings.all().theme
    now = themes.filter(function (t) { return t.id === id })[0] || themes[0]
    const s = document.documentElement.style
    const put: { [k: string]: string } = {
        wall: sky(now), deep: now.deep, "deep-rgb": deep(), accent: now.accent, soft: now.soft, fill: now.fill,
        // a cover on its way
        card: "rgb(" + rgb(now.deep).map(function (v) { return Math.round(v + (255 - v) * 0.105) }).join(",") + ")",
    }
    for (const k in put) s.setProperty("--" + k, put[k])
}

export function pick(id: string): void { settings.put("theme", id); apply() }

/** home in small for a theme's tile, `w` wide (qml MiniHome) */
export function miniHome(t: Theme, w: number, tall: number): HTMLElement {
    const s = w / 100
    const el = h("div.mini")
    const bit = function (x: number, y: number, bw: number, bh: number, color: string, round?: number): void {
        const b = h("i")
        b.style.cssText = "left:" + (x * s).toFixed(1) + "px;top:" + (y * s).toFixed(1) + "px;width:" + (bw * s).toFixed(1) + "px;height:" + (bh * s).toFixed(1)
            + "px;border-radius:" + ((round || bh / 2) * s).toFixed(1) + "px;background:" + color
        el.appendChild(b)
    }
    const white = function (a: number): string { return "rgba(255,255,255," + a + ")" }
    el.style.background = sky(t)
    el.style.height = tall + "px"
    bit(0, 0, 100, 40, "linear-gradient(to bottom, " + white(0.13) + ", " + white(0) + ")", 0.01)
    bit(28, 4, 44, 6.4, white(0.16))
    for (let i = 0; i < 4; i++) bit(31.4 + i * 10.2, 6.2, 6.6, 2, i ? white(0.5) : t.accent)
    bit(6, 16.5, 29, 4.6, "#fff")
    bit(6, 23.6, 22, 1.8, white(0.45))
    bit(6, 28.6, 15, 6.2, t.accent)
    bit(24, 30.9, 7.2, 1.8, t.accent)
    for (let i = 0; i < 4; i++) bit(32.8 + i * 3.4, 30.9, 1.8, 1.8, white(0.3))
    for (let i = 0; i < 5; i++) bit(6 + i * 23.6, 40, 21, 13.5, white(0.16), 2.4)
    bit(8, 49.9, 17, 1.6, white(0.3))
    bit(8, 49.9, 10.2, 1.6, t.accent)
    bit(6, 57.6, 16, 1.8, white(0.45))
    return el
}
