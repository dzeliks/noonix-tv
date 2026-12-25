// subtitle timing by ear (the core's ear.rs): which line to listen for. here only the lines of the subtitle
// on screen itself, when it's in the language that's spoken: a tv can't read the file's own ones
import type { Cue } from "./subs"

/** time to read it before it's said */
const AHEAD = 12
/** a short "yeah" is only taken when nothing better comes this soon after it */
const BETTER = 20

export interface Line { text: string; start: number; before: string }

/** letters the viewer can follow while listening */
export function readable(lang: string): boolean {
    return ["ja", "zh", "ko", "th", "ar", "he", "fa", "ur", "hi", "bn", "ta", "te", "ru", "uk", "bg", "mk", "el", "ka", "hy"].indexOf(lang) < 0
}

/** what is really said in a line: no sounds, songs or names of who speaks */
export function said(t: string): string {
    const s = t.replace(/<[^>]*>|\{[^}]*\}/g, "").replace(/\[[^\]]*\]|\([^)]*\)|[♪♫#][^♪♫#]*[♪♫#]?/g, "")
        .split("\n").map(function (l) { return l.replace(/^\s*(?:[-–—]\s*)?(?:[A-Z][A-Z0-9 .'’]+:\s*)?/, "").trim() })
        .filter(function (l) { return /[A-Za-z\u00c0-\u024f]/.test(l) }).join(" ")
    const odd = s.replace(/[^\u0370-\u1dff\u2e80-\ud7ff]/g, "").length
    return odd * 10 > s.length ? "" : s
}

/** the line to listen for after `time` (in the subtitle's own time), with the one said before it */
export function next(cues: Cue[], time: number): Line | null {
    let hit = -1, short = -1, tries = 0
    for (let i = 0; i < cues.length && tries < 10; i++) {
        if (cues[i].start < time + AHEAD) continue
        if (short >= 0 && cues[i].start > cues[short].start + BETTER) break
        tries++
        const s = said(cues[i].text)
        if (!s) continue
        if (s.split(/\s+/).length >= 3) { hit = i; break }
        if (short < 0) short = i
    }
    if (hit < 0) hit = short
    if (hit < 0) return null
    let before = ""
    for (let i = hit - 1; i >= 0 && i >= hit - 3 && !before; i--) before = said(cues[i].text)
    return { text: said(cues[hit].text), start: cues[hit].start, before: before }
}
