// how a torrent that's awaited is doing, from the server's stats (the core's playback.waiting): nobody found
// for half a minute, or no data for that long, is no use waiting for; while data comes it may take 3 minutes
import { json } from "./http"

export interface Wait { phase: "looking" | "loading" | "stalled"; speed: number; people: number; giveUp: boolean }

export const QUIET = 30000
export const START = 180000

/** fed the server's stats as they come; null while it says nothing (an older server: a plain time limit then) */
export function follow(since: number): (stats: any, now: number) => Wait | null {
    let bytes = 0, moved = since, found = false
    return function (stats, now) {
        if (!stats || typeof stats.downloadSpeed !== "number") return null
        const people = +stats.peers || 0, got = +stats.downloaded || 0
        // somebody's there: their time starts now
        if (!found && (people > 0 || got > 0)) { found = true; moved = now }
        if (got > bytes) { bytes = got; moved = now }
        const quiet = now - moved
        return {
            phase: !found ? "looking" : quiet >= 8000 ? "stalled" : "loading",
            speed: stats.downloadSpeed, people: people, giveUp: quiet >= QUIET || now - since >= START,
        }
    }
}

/** the stats address of a torrent's play link ("" for anything else) */
export function statsUrl(url: string): string {
    const m = /^(https?:\/\/[^?#]*\/[0-9a-f]{40})\/-?\d+(?:[/?#]|$)/i.exec(url)
    return m ? m[1] + "/stats.json" : ""
}

export function ask(url: string): Promise<any> {
    return json({ url: url, timeout: 3, retries: 0 }).then(function (d) { return d }, function () { return null })
}

/** bytes a second, as downloads say it */
export function rateText(b: number, point: string): string {
    if (b < 1e6) return Math.round(b / 1000) + " KB/s"
    const m = b / 1e6
    return (m < 10 ? m.toFixed(1).replace(".", point) : String(Math.round(m))) + " MB/s"
}
