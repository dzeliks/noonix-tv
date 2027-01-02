// how much a source may ask of this tv and its internet (core quality.rs: the same four levels, names and limits)
import { platform, panel } from "../platform"
import * as settings from "./settings"
import * as speed from "./speed"
import * as look from "../ui/look"
import { tr } from "../i18n"

export interface Level {
    id: settings.Level
    res: number
    remux: boolean
    /** average bitrate cap, mbit/s */
    cap: number
    /** what the speed check should show for it to play smoothly (peaks run ~2x the average) */
    net: number
    /** processor points (frames.ts) a tv needs for it. the video chip decodes the picture, the processor carries the file
     *  to it: from a share (the dearest way, encrypted) 3.5 points for each MB/s, at the peaks (70 and 120 mbit/s), twice
     *  that because an arm core does worse at it than the pc it was measured on */
    cpu: number
}

export const LEVELS: Level[] = [
    { id: "light", res: 1080, remux: false, cap: 8, net: 0, cpu: 0 },
    { id: "hd", res: 1080, remux: false, cap: 20, net: 25, cpu: 0 },
    { id: "4k", res: 2160, remux: false, cap: 35, net: 50, cpu: 60 },
    { id: "max", res: 4320, remux: true, cap: Infinity, net: 120, cpu: 120 },
]

/** what a source is, as far as its level goes */
export interface Weight { resolution: number; source: string | null; mbps?: number | null }

function rank(l: Level): number { return LEVELS.indexOf(l) }
function lower(a: Level, b: Level): Level { return rank(a) < rank(b) ? a : b }
export function level(id: string): Level { return LEVELS.filter(function (l) { return l.id === id })[0] || LEVELS[2] }

export function name(l: Level): string {
    return l.id === "max" ? tr("Maximum") : l.id === "4k" ? tr("4K") : l.id === "hd" ? tr("Full HD") : tr("Light")
}

/** the best one a processor keeps up with */
function runs(points: number): Level { return LEVELS.filter(function (l) { return points >= l.cpu }).pop() || LEVELS[0] }

/** the most this tv takes, by its screen and its processor: a full hd panel stays at full hd, and so does low memory
 *  mode switched on by hand. one that came on by itself leaves 4k at most (the picture is the tv's own player's work,
 *  not the app's memory), on an older tv only with a fast processor. processor not measured: by the tv's year alone */
export function most(): Level {
    if (panel() === 1080 || settings.all().lowMode === "on") return level("hd")
    const points = speed.power()
    if (!look.lowMemory) return points ? runs(points) : level("max")
    if (platform.newer) return points ? lower(runs(points), level("4k")) : level("4k")
    return level(points >= level("max").cpu ? "4k" : "hd")
}

/** the levels there are to pick from here */
export function offered(): Level[] { return LEVELS.slice(0, rank(most()) + 1) }

/** the best one a line carries */
export function fits(mbps: number): Level {
    return LEVELS.filter(function (l) { return mbps >= l.net }).pop() || LEVELS[0]
}

/** from the last speed check; not measured: 4k (an untouched copy on an unknown line is a gamble) */
export function recommended(): Level {
    const s = speed.last()
    return lower(most(), s ? fits(s.mbps) : level("4k"))
}

/** the one picked in settings */
export function chosen(): Level {
    const q = settings.all().quality
    return q === "auto" ? recommended() : lower(level(q), most())
}

/** the player's "lighter for now" taken: held until the app closes (never stored) */
let held: Level | null = null
export function hold(l: Level | null): void { held = l }
/** the one held for now, when it's under the chosen one */
export function holding(): Level | null { return held && rank(held) < rank(chosen()) ? held : null }

/** what plays now */
export function current(): Level { return holding() || chosen() }

/** above the level: too sharp, an untouched copy it leaves out, or more bits per second than it allows */
export function over(s: Weight, l: Level): boolean {
    return s.resolution > l.res || !l.remux && s.source === "Remux" || !!s.mbps && s.mbps > l.cap
}

/** people a torrent needs to keep up with playing: by its bitrate, at least 10 (4k: 30), 100 is enough for
 *  anything (core ranking.rs seeders_needed) */
export function seedersNeeded(s: Weight): number {
    return Math.max(s.resolution >= 2160 ? 30 : 10, Math.floor(Math.min((s.mbps || 0) * 1.5, 100)))
}

/** what a source comes to */
export function of(s: Weight): Level {
    return level(s.source === "Remux" ? "max" : s.resolution > 1080 ? "4k" : s.resolution > 720 ? "hd" : "light")
}

/** one below what plays: 4k -> full hd -> light, null under light */
export function below(s: Weight): Level | null { return LEVELS[rank(lower(of(s), current())) - 1] || null }
