// what the tv can draw well: set once at start as classes on <html> (style.css follows them)
import { platform } from "../platform"
import * as settings from "../data/settings"
import * as frost from "./frost"

/** low memory mode: lighter artwork, no blur, fewer cards kept, sources up to 1080p */
export let lowMemory = false

export function apply(): void {
    const mode = settings.all().lowMode
    lowMemory = mode === "on" || (mode === "auto" && platform.lowMemoryDefault)
    const root = document.documentElement
    const blur = !lowMemory && (cssSupports("backdrop-filter", "blur(2px)") || cssSupports("-webkit-backdrop-filter", "blur(2px)"))
    // no real blur: the copy of the backdrop under each panel (frost.ts). low memory mode leaves it out too:
    // drawing those copies is main thread work an old tv feels; the panels are plain tinted glass then
    const copies = !blur && !lowMemory
    frost.enable(copies)
    root.className = [platform.os, lowMemory ? "low" : "", blur ? "blur" : copies ? "frost" : "flat", platform.chrome && platform.chrome < 62 ? "static" : ""].filter(function (c) { return !!c }).join(" ")
}

/** the picture quality in use: 4k picked before low memory mode was on is 1080p in it */
export function quality(): settings.Quality {
    const q = settings.all().quality
    return lowMemory && q === "2160" ? "1080" : q
}

function cssSupports(prop: string, value: string): boolean {
    const css = (window as any).CSS
    return !!(css && css.supports && css.supports(prop, value))
}

/** the size of a poster or backdrop to ask tmdb for: the ui is a 1080p page. covers stay sharp in low memory
 *  mode too: only the ones in view are kept */
export function poster(url: string | null): string | null {
    return url ? url.replace(/\/t\/p\/w\d+\//, "/t/p/w342/") : null
}

export function backdrop(url: string | null): string | null {
    return url ? url.replace(/\/t\/p\/(w\d+|original)\//, lowMemory ? "/t/p/w780/" : "/t/p/w1280/") : null
}

/** an episode still for a 400 wide card */
export function still(url: string | null): string | null {
    return url ? url.replace(/\/t\/p\/(w\d+|original)\//, lowMemory ? "/t/p/w500/" : "/t/p/w780/") : null
}
