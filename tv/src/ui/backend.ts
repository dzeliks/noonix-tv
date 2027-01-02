// what plays the video: the tv's <video> (lg, browsers), or samsung's avplay, which takes the mkv files
// debrid links mostly are and 4k hdr (tizen's <video> does mp4 and hls only)
import { h } from "./dom"
import { askPanel, panel, platform } from "../platform"
import { tr } from "../i18n"

export interface Track { id: number; label: string; on: boolean; /** the language code as the file says it, "" when it doesn't */ lang: string }

export interface Events {
    playing(): void
    waiting(): void
    /** loaded again while paused: nothing plays yet, the wait is over */
    ready(): void
    error(why: string): void
    time(): void
    ended(): void
    paused(): void
    /** the length is known: a resume can seek now */
    meta(): void
    /** a subtitle line to draw (avplay hands them over, it doesn't draw them); "" clears */
    subtitle(text: string): void
}

export interface Backend {
    el: HTMLElement
    /** uhd: it's sharper than full hd (samsung's player has to know before it opens) */
    open(url: string, uhd?: boolean): void
    play(): void
    pause(): void
    paused(): boolean
    seek(secs: number): void
    /** seconds */
    time(): number
    duration(): number
    /** how far ahead of the play head is loaded, in seconds from the start */
    buffered(): number
    audioTracks(): Track[]
    setAudio(id: number): void
    textTracks(): Track[]
    /** -1: off */
    setText(id: number): void
    /** the picture fills the screen (cropped) or fits it; absent where the tv's own player can't crop */
    setFill?(on: boolean): void
    /** the app left the screen, and came back to it (tvs only) */
    away(): void
    back(): void
    close(): void
}

/** a track's language, "" when the file doesn't say ("und" is mp4's and mkv's word for that) */
export function langOf(raw: unknown): string {
    const l = String(raw || "").toLowerCase()
    return /^(und|mis|zxx|unk|n\/a)?$/.test(l) ? "" : l
}

/** what a track is called: its name or language, channels and codec (samsung may say a mime type there) */
export function trackLabel(name: string, n: number, channels?: unknown, codec?: unknown): string {
    const ch = parseInt(String(channels || ""), 10)
    const c = String(codec || "")
    return [name || tr("Track %1", n), ch > 0 ? ch + "ch" : "", c.indexOf("/") < 0 ? c.trim() : ""].filter(function (x) { return !!x }).join(" ")
}

declare const webapis: any

/** loads samsung's webapis (avplay) once, at start */
export function prepare(): void {
    if (platform.os !== "tizen" || typeof webapis !== "undefined") { askPanel(); return }
    const s = document.createElement("script")
    s.src = "$WEBAPIS/webapis/webapis.js"
    s.onload = askPanel
    document.head.appendChild(s)
}

export function backend(ev: Events): Backend {
    if (platform.os === "tizen" && typeof webapis !== "undefined" && webapis.avplay) return avplay(ev)
    return video(ev)
}

// ---- <video>

declare const PalmSystem: any

/** the panel's own size (an app's window is 1920 wide on a 4k lg too) */
function panelSize(): { w: number; h: number } {
    if (panel() >= 2160) return { w: 3840, h: 2160 }
    try {
        const d = JSON.parse(PalmSystem.deviceInfo)
        if (d.screenWidth > 0 && d.screenHeight > 0) return { w: d.screenWidth, h: d.screenHeight }
    } catch (e) { /* not webOS, or an old one */ }
    return { w: 1920, h: 1080 }
}

/** webOS picks an hls stream's variant up to 1080p unless told the panel's size (mediaOption, lg's
 *  docs): a type for a <source> then, "" for anything else (a plain file plays 4k / hdr by itself) */
function webosHls(url: string): string {
    if (platform.os !== "webos" || !/\.m3u8(\?|#|$)/i.test(url)) return ""
    const p = panelSize()
    if (p.w <= 1920) return ""
    const opt = { option: { adaptiveStreaming: { maxWidth: p.w, maxHeight: p.h } } }
    return "application/vnd.apple.mpegurl;mediaOption=" + encodeURIComponent(JSON.stringify(opt))
}

function video(ev: Events): Backend {
    const v = h("video.video") as HTMLVideoElement
    let wasOn = false
    v.setAttribute("preload", "auto")
    v.addEventListener("playing", ev.playing)
    v.addEventListener("waiting", ev.waiting)
    v.addEventListener("canplay", function () { if (v.paused) ev.ready() })
    v.addEventListener("error", function () { ev.error("error " + (v.error ? v.error.code : "?")) })
    v.addEventListener("timeupdate", ev.time)
    v.addEventListener("progress", ev.time)
    v.addEventListener("ended", ev.ended)
    v.addEventListener("pause", function () { if (!v.ended) ev.paused() })
    v.addEventListener("loadedmetadata", ev.meta)
    // the tracks the engine exposes (webOS has audioTracks; chromium only behind a flag)
    const list = function (l: any, kind: string): Track[] {
        const out: Track[] = []
        if (!l) return out
        for (let i = 0; i < l.length; i++) {
            const t = l[i]
            const lang = langOf(t.language)
            out.push({ id: i, label: trackLabel(t.label || lang.toUpperCase(), i + 1), on: kind === "audio" ? !!t.enabled : t.mode === "showing", lang: lang })
        }
        return out
    }
    return {
        el: v,
        setFill(on: boolean): void { v.style.objectFit = on ? "cover" : "" },
        open(url: string): void {
            const type = webosHls(url)
            while (v.firstChild) v.removeChild(v.firstChild)
            if (type) {
                v.removeAttribute("src")
                v.appendChild(h("source", { src: url, type: type }))
            } else {
                v.src = url
            }
            v.load()
            const p = v.play() as Promise<void> | undefined
            if (p && p.catch) p.catch(function (e) { console.warn("play: " + e) })
        },
        play(): void { v.play() },
        pause(): void { v.pause() },
        paused(): boolean { return v.paused },
        seek(secs: number): void { v.currentTime = secs },
        time(): number { return v.currentTime },
        duration(): number { return isFinite(v.duration) ? v.duration : 0 },
        buffered(): number {
            let b = 0
            const t = v.currentTime
            for (let i = 0; i < v.buffered.length; i++) if (v.buffered.start(i) <= t + 1) b = Math.max(b, v.buffered.end(i))
            return b
        },
        audioTracks(): Track[] { return list((v as any).audioTracks, "audio") },
        setAudio(id: number): void {
            const l = (v as any).audioTracks
            if (l) for (let i = 0; i < l.length; i++) l[i].enabled = i === id
        },
        textTracks(): Track[] { return list(v.textTracks, "text") },
        setText(id: number): void {
            for (let i = 0; i < v.textTracks.length; i++) v.textTracks[i].mode = i === id ? "showing" : "disabled"
        },
        away(): void { wasOn = !v.paused; v.pause() },
        back(): void { if (wasOn) v.play(); wasOn = false },
        close(): void {
            v.pause()
            while (v.firstChild) v.removeChild(v.firstChild)
            v.removeAttribute("src")
            v.load()
        },
    }
}

// ---- samsung avplay: draws under the page, through a transparent <object>

/** a subtitle line as samsung sends it: <br> between its rows, tags, an odd nul at the end */
export function plainLine(raw: unknown): string {
    return String(raw || "").replace(/<br\s*\/?>/gi, "\n").replace(/<\/?[a-z][^>]*>/gi, "").replace(/\{\\[^}]*\}/g, "")
        .replace(/[\r\u0000]/g, "").replace(/^\s+|\s+$/g, "")
}

function avplay(ev: Events): Backend {
    const av = webapis.avplay
    const el = h("object.video", { type: "application/avplayer" })
    let paused = false
    let dur = 0
    let now = 0
    let ahead = 0
    let done = false
    // one per open(): a source that failed says so twice, the second time after the next one is opened
    let turn = 0
    // prepared and playing: before that it reports loading too
    let going = false
    // one jump at a time: play waits for the first (a resume), the last one asked for follows
    let seeking = false, seekNext = -1, seekTimer = 0
    let afterSeek: (() => void) | null = null
    // the subtitles are off: samsung still names a track as the current one
    let silent = false
    let lineTimer = 0
    let left = false

    function trackList(kind: string): Track[] {
        try {
            const cur = av.getCurrentStreamInfo().filter(function (t: any) { return t.type === kind })
                .map(function (t: any) { return t.index })
            return av.getTotalTrackInfo().filter(function (t: any) { return t.type === kind }).map(function (t: any, n: number) {
                let info: any = {}
                try { info = JSON.parse(t.extra_info) } catch (e) { /* no extra */ }
                const lang = langOf(info.language || info.track_lang)
                return { id: t.index, label: trackLabel(lang.toUpperCase(), n + 1, info.channels, info.fourCC),
                         on: cur.indexOf(t.index) >= 0 && !(kind === "TEXT" && silent), lang: lang }
            })
        } catch (e) {
            return []
        }
    }

    function line(text: string, ms: number): void {
        clearTimeout(lineTimer)
        ev.subtitle(text)
        if (text && ms > 0) lineTimer = window.setTimeout(function () { hideLine(ms) }, ms)
    }
    // it stays up while the picture stands still
    function hideLine(ms: number): void {
        if (paused) lineTimer = window.setTimeout(function () { hideLine(ms) }, 300)
        else ev.subtitle("")
    }

    function jump(secs: number): void {
        now = secs
        line("", 0)
        if (seeking) { seekNext = secs; return }
        const my = turn
        const over = function (): void {
            if (my !== turn || !seeking) return
            clearTimeout(seekTimer)
            seeking = false
            if (seekNext >= 0) { const to = seekNext; seekNext = -1; jump(to); return }
            const then = afterSeek
            afterSeek = null
            if (then) then()
            ev.time()
        }
        seeking = true
        // no answer: it plays on from where it is (sooner at the start, a source has 15 s to begin)
        seekTimer = window.setTimeout(over, going ? 10000 : 4000)
        try { av.seekTo(Math.floor(secs * 1000), over, over) } catch (e) { over() }
    }

    function stop(): void {
        turn++
        going = seeking = left = false
        seekNext = -1
        afterSeek = null
        clearTimeout(seekTimer)
        clearTimeout(lineTimer)
        // each on its own: stop throws when nothing plays, and close must still run
        try { av.stop() } catch (e) { /* nothing playing */ }
        try { av.close() } catch (e) { /* nothing open */ }
    }

    return {
        el,
        open(url: string, uhd?: boolean): void {
            // the video is drawn under the page: the page goes see-through while it plays
            if (!/ av\b/.test(document.documentElement.className)) document.documentElement.className += " av"
            stop()
            done = paused = silent = false
            dur = now = ahead = 0
            const my = turn
            let failed = false
            const fail = function (why: string): void {
                if (my !== turn || failed) return
                failed = true
                ev.error(why)
            }
            const mine = function (f: () => void): () => void { return function () { if (my === turn) f() } }
            let step = "open"
            try {
                av.open(url)
                step = "display"
                av.setDisplayRect(0, 0, window.innerWidth, window.innerHeight)
                av.setDisplayMethod("PLAYER_DISPLAY_MODE_LETTER_BOX")
                // 4k streams need it asked for before prepare
                if (uhd || !platform.lowMemoryDefault) try { av.setStreamingProperty("SET_MODE_4K", "TRUE") } catch (e) { /* hd tv */ }
                // starts after a few seconds in hand; after a stall it waits for more, so it doesn't stall again at once
                try {
                    av.setBufferingParam("PLAYER_BUFFER_FOR_PLAY", "PLAYER_BUFFER_SIZE_IN_SECOND", 4)
                    av.setBufferingParam("PLAYER_BUFFER_FOR_RESUME", "PLAYER_BUFFER_SIZE_IN_SECOND", platform.lowMemoryDefault ? 8 : 12)
                } catch (e) { /* the tv's own sizes */ }
                step = "listener"
                av.setListener({
                    onbufferingstart: mine(function () { if (going) ev.waiting() }),
                    onbufferingcomplete: mine(function () { if (going) { if (paused) ev.ready(); else ev.playing() } }),
                    oncurrentplaytime: function (ms: number) {
                        if (my !== turn || seeking) return
                        now = ms / 1000
                        ahead = Math.max(ahead, now)
                        ev.time()
                    },
                    onstreamcompleted: mine(function () { done = true; ev.ended() }),
                    onerror: function (e: string) { fail(String(e)) },
                    onsubtitlechange: function (ms: any, text: string) {
                        if (my === turn && !silent) line(plainLine(text), parseInt(ms, 10))
                    },
                })
                step = "prepare"
                av.prepareAsync(mine(function () {
                    dur = av.getDuration() / 1000
                    const go = function (): void {
                        try { av.play() } catch (e) { fail("play " + (e && (e as any).name || e)); return }
                        going = true
                        ev.playing()
                        // the tv's home came up while it loaded
                        if (document.hidden) leave()
                    }
                    ev.meta()
                    if (my !== turn) return
                    if (seeking) afterSeek = go; else go()
                }), function (e: any) { fail("prepare " + (e && e.name || e)) })
            } catch (e) {
                // avplay throws WebAPIException objects: their name says what went wrong
                const x = e as any
                let state = "?"
                try { state = av.getState() } catch (e2) { /* old firmware */ }
                fail(step + " (" + state + ") " + (x && x.name ? x.name + " " + (x.message || "") : x))
            }
        },
        play(): void { try { av.play(); paused = false; ev.playing() } catch (e) { /* not ready */ } },
        pause(): void { try { av.pause(); paused = true; ev.paused() } catch (e) { /* not ready */ } },
        paused(): boolean { return paused || done },
        seek(secs: number): void { jump(secs) },
        time(): number { return now },
        duration(): number { return dur },
        buffered(): number { return ahead },
        audioTracks(): Track[] { return trackList("AUDIO") },
        setAudio(id: number): void { try { av.setSelectTrack("AUDIO", id) } catch (e) { console.warn("audio track: " + e) } },
        textTracks(): Track[] { return trackList("TEXT") },
        setText(id: number): void {
            silent = id < 0
            if (silent) line("", 0)
            try {
                av.setSilentSubtitle(silent)
                if (!silent) av.setSelectTrack("TEXT", id)
            } catch (e) { console.warn("text track: " + e) }
        },
        away: leave,
        back(): void {
            if (!left) return
            left = false
            try { av.restore() } catch (e) { console.warn("restore: " + e) }
            if (!paused) ev.playing()
        },
        close(): void {
            stop()
            document.documentElement.className = document.documentElement.className.replace(/ av\b/g, "")
        },
    }

    // samsung plays on behind its home screen unless it's told
    function leave(): void {
        if (!going || left) return
        try { av.suspend() } catch (e) { console.warn("suspend: " + e); return }
        left = true
        if (!paused) ev.paused()
    }
}
