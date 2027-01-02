// which tv this is: lg webOS, samsung tizen, or a desktop browser (development)

export type Os = "webos" | "tizen" | "browser"

export interface Platform {
    os: Os
    /** the tv os version: webOS 4.5 -> 4, webOS 24 -> 24, tizen 6.5 -> 6.5; 0 in a browser */
    version: number
    /** the web engine's chromium version (0 when unknown) */
    chrome: number
    /** low memory mode starts on here, without asking */
    lowMemoryDefault: boolean
    /** from the years that came with enough memory for 4k next to the app (2022 on) */
    newer: boolean
    label: string
}

// webOS tv versions by their engine (lg's tables): 4.x and 4.5 share chromium 53
const webosByChrome: [number, number][] = [[120, 25], [108, 24], [94, 23], [87, 22], [79, 6], [68, 5], [53, 4], [38, 3]]

/** low memory mode by itself: always before `from`, never needed from `sure` on unless the tv says it has about
 *  1 GB. the years between came in both kinds: only one that says it has 2 GB or more goes without */
export function lowMemory(version: number, from: number, sure: number, gb: number | undefined): boolean {
    return version < from || (gb ? gb < 2 : version < sure)
}

declare const tizen: any
declare const webOS: any
declare const PalmServiceBridge: any

function detect(): Platform {
    const ua = navigator.userAgent
    const m = /Chrome\/(\d+)/.exec(ua)
    const chrome = m ? parseInt(m[1], 10) : 0
    // rounded to 1, 2, 4...; chromium before 63 doesn't tell
    const gb: number | undefined = (navigator as any).deviceMemory
    if (/Tizen/.test(ua) || typeof tizen !== "undefined") {
        const v = /Tizen (\d+(?:\.\d+)?)/.exec(ua)
        const version = v ? parseFloat(v[1]) : 0
        return { os: "tizen", version, chrome, lowMemoryDefault: lowMemory(version, 6.5, 7, gb), newer: version >= 6.5, label: "Tizen " + (version || "?") }
    }
    if (/Web0S|webOS/.test(ua) || typeof webOS !== "undefined") {
        let version = 0
        for (let i = 0; i < webosByChrome.length; i++) {
            if (chrome >= webosByChrome[i][0]) { version = webosByChrome[i][1]; break }
        }
        // a newer engine than the table knows: a newer tv
        if (chrome > webosByChrome[0][0]) version = 26
        return { os: "webos", version, chrome, lowMemoryDefault: lowMemory(version, 22, 23, gb), newer: version >= 22, label: "webOS " + (version || "?") }
    }
    return { os: "browser", version: 0, chrome, lowMemoryDefault: false, newer: true, label: "browser" }
}

export const platform = detect()

let lines = 0
/** the panel's lines: 1080, 2160, 4320; 0 while the tv hasn't said */
export function panel(): number { return lines }

let hdr: boolean | null = null
/** the panel shows hdr; null while the tv hasn't said (lg only tells its own webOSTV.js, not in the app) */
export function hdrFound(): boolean | null {
    if (platform.os === "browser" && typeof window !== "undefined" && window.matchMedia) {
        // an engine that doesn't know the question answers "not all"
        const q = window.matchMedia("(dynamic-range: high)")
        return q.media === "not all" ? null : q.matches
    }
    return hdr
}

let asking: any = null
/** asked once at the start (samsung: after webapis.js is in) */
export function askPanel(): void {
    try {
        if (platform.os === "tizen") {
            try { hdr = !!(window as any).webapis.avinfo.isHdrTvSupport() } catch (e) { /* not said */ }
            const info = (window as any).webapis.productinfo
            lines = info.is8KPanelSupported && info.is8KPanelSupported() ? 4320 : info.isUdPanelSupported() ? 2160 : 1080
        } else if (platform.os === "webos" && typeof PalmServiceBridge !== "undefined") {
            // (held: a collected bridge drops the call)
            asking = new PalmServiceBridge()
            asking.onservicecallback = function (r: string) {
                try {
                    // only a plain answer counts: an old tv that doesn't know the word says nothing about its panel
                    const uhd = String(JSON.parse(r).UHD)
                    lines = uhd === "true" ? 2160 : uhd === "false" ? 1080 : 0
                } catch (e) { /* not said */ }
            }
            asking.call("luna://com.webos.service.tv.systemproperty/getSystemInfo", JSON.stringify({ keys: ["UHD"] }))
        }
    } catch (e) {
        console.warn("panel: " + e)
    }
}

/** asks the tv for the remote's media and colour keys (tizen sends only the arrows, ok and back otherwise) */
export function registerKeys(): void {
    if (platform.os !== "tizen") return
    const keys = ["MediaPlayPause", "MediaPlay", "MediaPause", "MediaStop", "MediaRewind", "MediaFastForward",
        "MediaTrackPrevious", "MediaTrackNext", "ColorF0Red", "ColorF1Green", "ColorF2Yellow", "ColorF3Blue",
        "ChannelUp", "ChannelDown", "Info"]
    try {
        const input = tizen.tvinputdevice
        const have: string[] = input.getSupportedKeys().map(function (k: { name: string }) { return k.name })
        const want = keys.filter(function (k) { return have.indexOf(k) >= 0 })
        if (input.registerKeyBatch) input.registerKeyBatch(want)
        else want.forEach(function (k) { input.registerKey(k) })
    } catch (e) {
        console.warn("keys: " + e)
    }
}

/** leaves the app (the tv's home or last input comes back) */
export function exitApp(): void {
    try {
        if (platform.os === "tizen") { tizen.application.getCurrentApplication().exit(); return }
        if (platform.os === "webos" && typeof webOS !== "undefined" && webOS.platformBack) { webOS.platformBack(); return }
    } catch (e) {
        console.warn("exit: " + e)
    }
    window.close()
}

/** samsung's screensaver stays away while a video plays (lg's player holds it off by itself).
 * webapis.js comes from the tv's runtime, loaded once here */
let webapisAsked = false
export function keepAwake(on: boolean): void {
    if (platform.os !== "tizen") return
    const w = (window as any).webapis
    if (!w && !webapisAsked) {
        webapisAsked = true
        const s = document.createElement("script")
        s.src = "$WEBAPIS/webapis/webapis.js"
        s.onload = function () { keepAwake(on) }
        document.head.appendChild(s)
        return
    }
    try {
        const c = w && w.appcommon
        if (c) c.setScreenSaver(on ? c.AppCommonScreenSaverState.SCREEN_SAVER_OFF : c.AppCommonScreenSaverState.SCREEN_SAVER_ON)
    } catch (e) {
        console.warn("screensaver: " + e)
    }
}
