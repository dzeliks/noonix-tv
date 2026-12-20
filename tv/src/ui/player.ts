// the player (qml Player + its osd): the tv's own <video> plays the link, the osd comes and goes over it.
// a source that won't play hands over to the next one; a show's next episode comes up at the end
import { indexIn } from "./pointer"
import * as pointer from "./pointer"
import { h, clear } from "./dom"
import { textShade, CLOCK_SHADE } from "./textshade"
import { tr, trn } from "../i18n"
import { Action } from "../keys"
import { icon } from "./icons"
import { hhmm } from "./meta"
import * as look from "./look"
import { backend } from "./backend"
import { App, PlayReq, Screen, MenuEntry } from "./app"
import * as tmdb from "../data/tmdb"
import * as sources from "../data/sources"
import * as progress from "../data/progress"
import * as trakt from "../data/trakt"
import * as subtitles from "../data/subs"
import * as memory from "../data/memory"
import * as skip from "../data/skip"
import * as settings from "../data/settings"
import * as engine from "../data/engine"
import * as shares from "../data/shares"
import * as platform from "../platform"
import * as frost from "./frost"
import { askPrompt } from "./exitprompt"
import { SUB_SIZES, sizeName } from "./settings"

/** shorter than this and not the title (tmdb says longer): an error clip */
const DUD_SECS = 90

const saveEvery = 10000
/** a source that hasn't started in this long is passed over */
const startWait = 25000
/** fit or fill: kept for the run of the app, like the other clients */
let fillOn = false

function clock(s: number): string {
    s = Math.max(0, Math.floor(s))
    const hh = Math.floor(s / 3600), mm = Math.floor(s / 60) % 60, ss = s % 60
    return (hh ? hh + ":" + (mm < 10 ? "0" : "") : "") + mm + ":" + (ss < 10 ? "0" : "") + ss
}

export function playerScreen(app: App, first: PlayReq): Screen {
    let req = first
    // the binge group of the source that played (a switch or a fallback changes it)
    let playedGroup: string | null = first.stream ? first.stream.bingeGroup : null
    let list: sources.Stream[] = []
    let at = 0
    let alive = true
    let osdTimer = 0
    let saveTimer = 0
    let startTimer = 0
    let started = false
    let seekTo = -1
    let seekTimer = 0
    let seekRun = 0
    let lastSeek = 0
    let nextReq: PlayReq | null = null
    let nextLeft = -1
    let nextTimer = 0
    let nextOff = false

    let ended = false
    // subtitles found online: drawn here from their cues, moved by delay (seconds)
    let ext: subtitles.Cue[] | null = null
    let extName = ""
    let extId = ""
    /** the external subtitle on is the app's own pick (a better one may replace it) */
    let extAuto = false
    let delay = 0
    let extTimer = 0
    let found: subtitles.Found[] | null = null
    /** subtitle size in percent: the title's own, else the default from settings */
    let subSize = 100
    function setSubSize(n: number, mine: boolean): void {
        subSize = SUB_SIZES.indexOf(n) >= 0 ? n : 100
        subs.style.fontSize = Math.round(46 * subSize / 100) + "px"
        if (mine) memory.keepSubSize(req.item.kind, req.item.id, subSize)
    }
    // intro / recap / credits of this episode, and the one the play head is in
    let segs: skip.Segment[] = []
    let inSeg: skip.Segment | null = null
    const skipLabel = h("span")
    const skipBtn = h("div.skipbtn", null, skipLabel)
    // its time left: a line round the inside of the edge from the top centre, its end backing off (svg)
    const SVG = "http://www.w3.org/2000/svg"
    const ringSvg = document.createElementNS(SVG, "svg")
    const ringPath = document.createElementNS(SVG, "path") as SVGPathElement
    ringSvg.setAttribute("class", "skipring")
    ringSvg.appendChild(ringPath)
    skipBtn.appendChild(ringSvg)
    const subs = h("div.subs")
    const poster = h("img.pbackdrop", { alt: "" }) as HTMLImageElement
    const status = h("div.pstatus")
    const spinner = h("div.spinner")
    // the osd (qml Osd): back top left, the clock top right, the logo over the bar, a row of buttons under it
    const logoImg = h("img", { alt: "" }) as HTMLImageElement
    const titleEl = h("div.ptitle")
    const subEl = h("div.psub")
    const logoBox = h("div.ologo", null, logoImg, titleEl)
    const fill = h("div.fill")
    const buffered = h("div.buffered")
    const knob = h("div.knob")
    // the magic remote's pointer is a mouse: a dot and the time where it points, the thumb under it while held
    const hoverDot = h("div.hdot")
    const hoverTip = h("div.btip")
    const bar = h("div.bar", null, buffered, fill, hoverDot, knob, hoverTip)
    const posEl = h("div.pos")
    const leftEl = h("div.left")
    const endsEl = h("div.pends")
    const clockEl = h("div.pclock")
    const backBtn = h("div.oback", null, icon("chevronleft", 34))
    const subsText = h("span")
    const audioText = h("span")
    const subsBtn = h("div.ochip", null, icon("subtitles", 34), subsText)
    const audioBtn = h("div.ochip", null, icon("audio", 34), audioText)
    const matchBtn = h("div.oround", null, icon("feedback", 34))
    // fit or fill, bottom right (the other clients: next to full screen); a phone pinches the picture too
    const fillBtn = h("div.oround")
    const rewBtn = h("div.tbtn", null, icon("back10", 38))
    const playBtn = h("div.tbtn.play")
    const fwdBtn = h("div.tbtn", null, icon("fwd10", 38))
    const osd = h("div.osd", null, h("div.ograd"), h("div.ogradtop"), backBtn, h("div.pclockbox", null, clockEl, endsEl),
        logoBox, subEl, bar, posEl, leftEl,
        h("div.orow", null, subsBtn, audioBtn, matchBtn), h("div.transport", null, rewBtn, playBtn, fwdBtn),
        h("div.oright", null, fillBtn))
    // a soft shade behind the logo (its own shape), the line under it and the clock
    const logoShade = textShade(osd, function () { return [logoImg, titleEl, subEl] }, 0.5)
    logoShade.el.className += " ologoshade"
    const clockShade = textShade(osd, function () { return [clockEl, endsEl] }, 0.17, CLOCK_SHADE)
    const nextTitle = h("div.ntitle")
    const nextCount = h("div.ncount")
    const nextCard = h("div.nextcard", null, h("div.nlabel", { text: tr("Up Next") }), nextTitle, nextCount,
        h("div.nhint", { text: tr("OK to play now, Back to stay") }))
    const el = h("div.player", null, poster, spinner, status, osd, skipBtn, nextCard)

    // ---- what plays

    function label(): void {
        const it = req.item
        titleEl.textContent = it.title
        subEl.textContent = it.kind === "show" && req.season !== undefined
            ? "S" + req.season + " E" + req.episode + (req.episodeTitle ? "  ·  " + req.episodeTitle : "")
            : ""
        // on the episode line, or down in its place when there's none (a movie)
        logoBox.className = "ologo" + (subEl.textContent ? "" : " low")
        const b = look.backdrop(it.backdrop)
        if (b) poster.src = b
        // the logo over the bar, the title until it's in (or when there's none)
        logoImg.style.display = "none"
        titleEl.style.display = ""
        logoImg.removeAttribute("src")
        logoShade.update()
        tmdb.details(it.kind, it.id).then(function (d) {
            if (!alive || req.item !== it || !d.logo) return
            logoImg.onload = function () { if (req.item === it) { logoImg.style.display = ""; titleEl.style.display = "none"; logoShade.update() } }
            logoImg.src = d.logo
        }, function () { /* the title stays */ })
    }

    function target(): trakt.Target {
        return { kind: req.item.kind, tmdb: req.item.id, imdb: req.imdb, season: req.season, episode: req.episode }
    }

    function load(r: PlayReq): void {
        req = r
        started = false
        nextReq = null
        nextOff = false
        hideNext()
        label()
        poster.style.display = ""
        say(tr("Looking for sources…"))
        spinner.style.display = ""
        if (r.stream) {
            list = [r.stream].concat((r.list || []).filter(function (s) { return s !== r.stream }))
            at = 0
            start()
            return
        }
        imdbOf(r).then(function (imdb) {
            if (!alive || req !== r) return
            r.imdb = imdb
            // no imdb id: only the library's files of it
            return sources.streams({ kind: r.item.kind, imdb: imdb || "", tmdb: r.item.id, season: r.season, episode: r.episode }).then(function (got) {
                if (!alive || req !== r) return
                list = pickOrder(got)
                at = 0
                if (!list.length) {
                    spinner.style.display = "none"
                    if (!imdb) say(tr("This title has no imdb id: addons can't look it up"))
                    else { say(""); problem("nosources") }
                    return
                }
                start()
            })
        }).catch(function (e) {
            if (!alive) return
            spinner.style.display = "none"
            if (navigator.onLine === false) { say(""); problem("offline"); return }
            say(String(e.message || e))
        })
    }

    /** a playback problem, said in a popup over the player (qml playProblem): what happened and the way on.
     * kind: offline | nosources | failed | noneleft; why: what went wrong (failed) */
    function problem(kind: string, why?: string): void {
        if (kind !== "noneleft" && navigator.onLine === false) kind = "offline"
        const r = req, w = String(why || "").toLowerCase()
        // the prompt goes, then the player for every answer but "keep watching"
        const done = function (then?: () => void) { return function () { app.pop(); app.pop(); if (then) then() } }
        const toSources = done(function () { app.sources({ item: r.item, season: r.season, episode: r.episode, imdb: r.imdb }) })
        let p: Screen
        if (kind === "offline")
            p = askPrompt(tr("You're offline"), [tr("Noonix TV can't reach the internet right now. Check the connection, then try again.")],
                tr("Try again"), tr("Close"), function () { app.pop(); load(r) }, done())
        else if (kind === "nosources")
            p = askPrompt(tr("No sources found"), [sources.addons().length
                ? tr("None of your sources has this one right now. New releases often show up a little later.")
                : tr("No addons yet: add one in Settings")], tr("Show sources"), tr("Close"), toSources, done())
        else if (kind === "noneleft")
            p = askPrompt(tr("No other source left"), [tr("Every other source for this one was tried already. Pick one from the full list, or keep watching this one.")],
                tr("Show sources"), tr("Keep watching"), toSources, function () { app.pop() })
        else
            p = askPrompt(tr("Couldn't play this"), [/format|nothing to play|no audio or video|decode|src_not_supported/.test(w)
                ? tr("This file is in a format that can't be played here. Another source usually works.")
                : /torrent|peer/.test(w) ? tr("Nobody is sharing this torrent right now. Another source usually works.")
                : tr("The source stopped answering or its link ran out. Another source usually works.")],
                tr("Pick another source"), tr("Close"), toSources, done())
        app.push(p, true)
    }

    function imdbOf(r: PlayReq): Promise<string | null> {
        if (r.imdb) return Promise.resolve(r.imdb)
        return tmdb.details(r.item.kind, r.item.id).then(function (d) { return d.imdb })
    }

    /** the next episode keeps to the release that played last (its binge group), unless it was reported */
    function pickOrder(got: sources.Stream[]): sources.Stream[] {
        const group = playedGroup
        if (!group) return got
        const same = function (s: sources.Stream): boolean { return s.bingeGroup === group && !memory.isBad(s) }
        return got.filter(same).concat(got.filter(function (s) { return !same(s) }))
    }

    function start(): void {
        const s = list[at]
        if (!s) {
            spinner.style.display = "none"
            say("")
            problem("failed", lastWhy)
            return
        }
        say(at ? tr("Trying another source…") : "")
        spinner.style.display = ""
        ended = false
        subs.textContent = ""
        dropExt()
        found = null
        setSubSize(memory.subSize(req.item.kind, req.item.id) || settings.all().subSize, false)
        segs = []
        showSkip(null)
        clearTimeout(startTimer)
        const open = function (url?: string) {
            video.open(url || s.url)
            // a torrent first finds people and its file list on the server
            startTimer = window.setTimeout(function () { if (!started) fail("no start") }, s.torrent ? startWait * 3 : startWait)
        }
        // a file on a network share: the engine opens it and hands a link
        if (s.share) {
            shares.playUrl(s.url).then(function (url) {
                if (alive && list[at] === s) open(url)
            }, function (e) {
                if (!alive || list[at] !== s) return
                // what the server said (the name or password, a share gone), then the next source
                app.toast(String(e.message || e))
                fail(String(e.message || e))
            })
            return
        }
        if (!s.torrent) return open()
        // this tv's own engine is started first (a server set in settings is already running)
        engine.ensure(s.url).then(function () {
            if (alive && list[at] === s) open()
        }, function (e) {
            if (alive && list[at] === s) fail(String(e.message || e))
        })
    }

    // ---- how's this one? (qml Match): what works is remembered for the next episodes, what doesn't gets fixed here

    function rate(): void {
        const s = list[at]
        if (!started || !s) return
        pick()
        app.menu(tr("How's this one?"), [
            { label: tr("Good match"), icon: "check", run: function () {
                memory.like(req.item.kind, req.item.id, s)
                app.toast(tr("Good match · saved"))
            } },
            // only when another source is left to move to
            // the subtitle fixes, then the release. out of sync: the timing, which leads with other subtitles
            ext ? { label: tr("Subtitles out of sync"), run: function () { timing("") } } : null,
            // wrong ones (or timing that can't move: subtitles in the file): the list to pick from. off: nothing
            // to call wrong (qml Match, subOn)
            ext || video.textTracks().some(function (t) { return t.on }) ? { label: tr("Wrong subtitles"), run: subsMenu } : null,
            at + 1 < list.length ? { label: tr("Picture or sound problem"), run: function () { memory.report(s); playedGroup = null; otherSource() } } : null,
        ].filter(function (x) { return x !== null }) as MenuEntry[], above)
    }

    /** tmdb lists this title as a couple of minutes at most (a short film, a mini episode) */
    function listedShort(): Promise<boolean> {
        const it = req.item
        const mins: Promise<number | null> = it.kind === "movie"
            ? tmdb.details("movie", it.id).then(function (d) { return d.runtime })
            : req.season === undefined ? Promise.resolve(null)
            : tmdb.season(it.id, req.season).then(function (sn) {
                const e = sn.episodes.filter(function (x) { return x.episode === req.episode })[0]
                return e ? e.runtime : null
            })
        return mins.then(function (m) { return m !== null && m > 0 && m <= 2 }, function () { return false })
    }

    /** another source, from the same spot */
    function otherSource(): void {
        if (at + 1 >= list.length) { problem("noneleft"); return }
        save(false)
        req.start = video.time()
        started = false
        app.toast(tr("Another source, from the same spot"))
        at++
        start()
    }

    // ---- playback that keeps stopping to load: a lighter source for now (the core's playback.slow)
    let startedAt = 0, stallFrom = 0, stalls = 0, stalled = 0, slowAsked = false
    function slowCheck(): void {
        if (slowAsked || !(stalls >= 3 || stalled >= 12000)) return
        const cur = list[at]
        if (!cur || cur.share) return
        // the next one down the list under this one's resolution
        let to = -1
        for (let i = at + 1; i < list.length; i++) if (list[i].resolution > 0 && list[i].resolution < cur.resolution) { to = i; break }
        if (to < 0) return
        slowAsked = true
        const res = list[to].resolution, name = res >= 1080 ? tr("Full HD") : tr("Light")
        app.push(askPrompt(tr("Playback keeps stopping to load"), [tr("%1 · try %2 for now?", cur.resolution >= 2160 ? tr("4K") : tr("Full HD"), name)],
            tr("Switch"), tr("Keep watching"), function () {
                app.pop()
                sources.capForNow(res)
                save(false)
                req.start = video.time()
                started = false
                at = to
                app.toast(tr("%1 until you quit · Settings › Picture quality changes it for good", name))
                start()
            }, function () { app.pop() }), true)
    }

    let lastWhy = ""
    function fail(why: string): void {
        if (!alive) return
        lastWhy = why
        console.warn("source " + (at + 1) + "/" + list.length + " failed: " + why)
        at++
        start()
    }

    function say(text: string): void {
        status.textContent = text
        status.style.display = text ? "" : "none"
    }

    // ---- the video's events

    const video = backend({
        meta(): void {
            const d = video.duration()
            // an error clip instead of the title: reported, on to the next source (a file on a share is
            // whatever it is, and so is a title tmdb lists as that short). the core does the same
            const cur = list[at]
            if (d > 0 && d < DUD_SECS && cur && !cur.share) {
                listedShort().then(function (short) {
                    if (short || !alive || list[at] !== cur) return
                    memory.report(cur)
                    playedGroup = null
                    started = false
                    app.toast(tr("That source sent an error clip · trying another"))
                    at++
                    start()
                })
            }
            const resume = req.start !== undefined ? req.start : progress.resumeAt(req.item.kind, req.item.id, req.season, req.episode, d)
            if (resume > 0 && resume < d - 30) video.seek(resume)
        },
        playing(): void {
            platform.keepAwake(true)
            spinner.style.display = "none"
            if (stallFrom) { stalled += Date.now() - stallFrom; stallFrom = 0; slowCheck() }
            light()
            if (!started) {
                started = true
                startedAt = Date.now()
                clearTimeout(startTimer)
                if (list[at]) playedGroup = list[at].bingeGroup
                // picked by hand: this title's file from now on, not only after a good match (a resume after leaving early)
                if (req.picked && at === 0 && list[0] && video.duration() >= 300) memory.like(req.item.kind, req.item.id, list[0])
                poster.style.display = "none"
                say("")
                trakt.scrobble("start", target(), share())
                show()
                autoAudio()
                autoSubs()
                findSegments()
            }
        },
        waiting(): void {
            if (!started) return
            spinner.style.display = ""
            // a wait for data once it's been playing a while (not the first fill, not a seek)
            if (Date.now() - startedAt > 4000 && seekTo < 0) { stallFrom = Date.now(); stalls++ }
        },
        error(why: string): void {
            platform.keepAwake(false)
            if (!started) fail(why)
            else { spinner.style.display = "none"; say(tr("Playback stopped: the source broke off")) }
        },
        time(): void {
            if (seekTo < 0) drawBar()
            checkSkip()
            if (req.item.kind === "show" && started && !nextOff && nextLeft < 0 && video.time() >= nextAt()) upNext()
        },
        ended(): void {
            platform.keepAwake(false)
            ended = true
            save(true)
            trakt.scrobble("stop", target(), 1)
            if (nextReq) { playNext(); return }
            app.pop()
        },
        paused(): void {
            platform.keepAwake(false)
            light()
            if (!started || ended) return
            save(false)
            trakt.scrobble("pause", target(), share())
        },
        subtitle(text: string): void { if (!ext) subs.textContent = text },
    })
    el.insertBefore(video.el, poster.nextSibling)
    // after the osd: it moves up over the title while the osd shows
    el.insertBefore(subs, skipBtn)

    function share(): number { return video.duration() ? video.time() / video.duration() : 0 }

    function save(done: boolean): void {
        if (!started || !video.duration()) return
        progress.save({
            item: req.item, season: req.season, episode: req.episode, episodeTitle: req.episodeTitle,
            position: done ? video.duration() : video.time(), duration: video.duration(), updated: 0, finished: done,
        })
    }
    saveTimer = window.setInterval(function () { if (!video.paused()) save(false) }, saveEvery)

    // ---- the osd

    function drawBar(): void {
        const d = video.duration()
        if (!d) { posEl.textContent = leftEl.textContent = endsEl.textContent = ""; return }
        // held by the pointer: the thumb there, the times stay on the play position (its label says where)
        const t = dragAt >= 0 ? dragAt : seekTo >= 0 ? seekTo : video.time()
        const k = Math.max(0, Math.min(1, t / d))
        fill.style.width = k * 100 + "%"
        knob.style.left = k * 100 + "%"
        const b = video.buffered()
        buffered.style.width = Math.min(1, b / d) * 100 + "%"
        const tt = dragAt >= 0 ? video.time() : t
        posEl.textContent = clock(tt)
        leftEl.textContent = "-" + clock(d - tt)
        const ends = tr("Ends at %1", hhmm(new Date(Date.now() + (d - t) * 1000)))
        if (ends !== endsEl.textContent) { endsEl.textContent = ends; clockShade.update() }
    }

    // ---- the pointer on the bar (no seeks while it's held: the tv's own pipeline seeks slowly; one on release)
    let hovering = false
    let dragAt = -1
    function barFrac(e: MouseEvent): number {
        const r = bar.getBoundingClientRect()
        return r.width > 0 ? Math.max(0, Math.min(1, (e.clientX - r.left) / r.width)) : 0
    }
    function pointTip(k: number): void {
        const d = video.duration()
        hoverDot.style.left = k * 100 + "%"
        hoverTip.textContent = clock(k * d)
        // kept inside the screen, like the scrub chip
        const w = bar.offsetWidth, tw = hoverTip.offsetWidth
        const x = Math.max(-72 + tw / 2, Math.min(w + 72 - tw / 2, k * w))
        hoverTip.style.left = x + "px"
        const left = (hovering || dragAt >= 0) && x - tw / 2 < 470
        osd.className = "osd on" + (picking ? " picking" : "") + (left ? " tipleft" : "")
    }
    bar.addEventListener("mousemove", function (e: MouseEvent) {
        if (!started || !video.duration()) return
        if (!shown) show(3, "bar"); else show(3)
        hovering = true
        if (dragAt < 0) pointTip(barFrac(e))
        light()
    })
    bar.addEventListener("mouseleave", function () { hovering = false; if (dragAt < 0) { light(); show(3) } })
    bar.addEventListener("mousedown", function (e: MouseEvent) {
        if (!started || !video.duration() || e.button !== 0) return
        e.preventDefault()
        dragAt = barFrac(e) * video.duration()
        pointTip(dragAt / video.duration())
        show(5, "bar")
    })
    document.addEventListener("mousemove", onDrag)
    document.addEventListener("mouseup", onDrop)
    function onDrag(e: MouseEvent): void {
        if (dragAt < 0) return
        const k = barFrac(e)
        dragAt = k * video.duration()
        show(5)
        pointTip(k)
        drawBar()
    }
    function onDrop(): void {
        if (dragAt < 0) return
        seekTo = dragAt
        dragAt = -1
        video.seek(seekTo)
        clearTimeout(seekTimer)
        seekTimer = window.setTimeout(function () { seekTo = -1; drawBar() }, 1500)
        light()
        show(3)
    }
    // moving the pointer over the picture brings the controls up
    el.addEventListener("mousemove", function () { if (started && !shown && !pointer.touching) show(3) })

    // zones like the other clients: the bar (left/right seek), the row of buttons, the skip pill, back
    const buttons = ["subs", "audio", "match", "rew", "play", "fwd"].concat(video.setFill ? ["fill"] : [])
    if (!video.setFill) fillBtn.style.display = "none"
    else video.setFill(fillOn)
    let shown = false
    let zone = "bar"
    let rowAt = 4
    let exitArmed = false
    // a picker (subtitles, audio, how's this one) is up over the row: the osd stays
    let picking = false
    let playIcon = ""
    /** where the pickers open: above the left buttons, like the track picker */
    const above = { left: 96, bottom: 142 }

    /** the controls always come up on play / pause; seeking keeps the bar */
    function show(secs?: number, z?: string): void {
        // timing by ear has its own capsule and bar: the controls stay down under it
        if (el.classList.contains("timed")) return
        if (!shown) {
            zone = z || "row"
            rowAt = buttons.indexOf("play")
        }
        shown = true
        el.style.cursor = ""
        osd.className = "osd on" + (picking ? " picking" : "")
        const now = hhmm(new Date())
        if (now !== clockEl.textContent) { clockEl.textContent = now; clockShade.update() }
        drawBar()
        light()
        clearTimeout(osdTimer)
        if (!video.paused() && !picking) osdTimer = window.setTimeout(function () { if (!video.paused() && !picking) hide() }, (secs || 5) * 1000)
        // a skip button that went comes back with the controls
        checkSkip()
    }

    /** a picker opens over the row: the osd stays, the logo and the times make room */
    function pick(): void {
        picking = true
        clearTimeout(osdTimer)
        osd.className = "osd on picking"
    }

    function hide(): void {
        // a mouse's arrow goes with the controls
        el.style.cursor = "none"
        shown = false
        zone = "bar"
        exitArmed = false
        osd.className = "osd"
        light()
        checkSkip()
    }

    /** what's lit, the labels, play or pause */
    function light(): void {
        const foc = function (b: string): string { return shown && zone === "row" && buttons[rowAt] === b ? " lit" : "" }
        subsBtn.className = "ochip" + foc("subs")
        audioBtn.className = "ochip" + foc("audio")
        matchBtn.className = "oround" + foc("match")
        rewBtn.className = "tbtn" + foc("rew")
        playBtn.className = "tbtn play" + foc("play")
        fwdBtn.className = "tbtn" + foc("fwd")
        fillBtn.className = "oround" + foc("fill")
        const fillWant = fillOn ? "fit" : "fill"
        if (fillWant !== fillIcon) { fillIcon = fillWant; clear(fillBtn); fillBtn.appendChild(icon(fillWant, 34)) }
        backBtn.className = "oback" + (shown && (zone === "back" || exitArmed) ? " lit" : "")
        bar.className = "bar" + (shown && zone === "bar" ? " foc" : "") + (hovering ? " hov" : "") + (dragAt >= 0 ? " held" : "")
        skipBtn.className = "skipbtn" + (inSeg ? " on" : "") + (inSeg && (!shown || zone === "skip") ? " lit" : "")
        const want = started && video.paused() ? "play" : "pause"
        if (want !== playIcon) { playIcon = want; clear(playBtn); playBtn.appendChild(icon(want, 46)) }
        subsText.textContent = subLabel()
        audioText.textContent = audioLabel()
    }

    function subLabel(): string {
        if (ext) return extName
        const t = video.textTracks().filter(function (x) { return x.on })[0]
        return t ? t.label : tr("Off")
    }

    function audioLabel(): string {
        const t = video.audioTracks().filter(function (x) { return x.on })[0]
        return t ? t.label : tr("Audio")
    }

    function toggle(): void {
        if (!started) return
        if (video.paused()) { video.play(); show(2) }
        else { video.pause(); show() }
    }

    function act(b: string): void {
        if (b === "play") toggle()
        else if (b === "rew") seek(-1, 10)
        else if (b === "fwd") seek(1, 10)
        else if (b === "subs") subsMenu()
        else if (b === "audio") audioMenu()
        else if (b === "match") rate()
        else if (b === "fill") setFill(!fillOn)
    }
    let fillIcon = ""
    function setFill(on: boolean): void {
        if (!video.setFill) return
        fillOn = on
        video.setFill(on)
        light()
    }
    // two fingers: apart fills, together fits
    let pinch0 = 0, pinchK = 1
    const spread = function (e: TouchEvent): number {
        const a = e.touches[0], b = e.touches[1]
        return Math.sqrt((a.clientX - b.clientX) * (a.clientX - b.clientX) + (a.clientY - b.clientY) * (a.clientY - b.clientY))
    }
    el.addEventListener("touchstart", function (e: TouchEvent) { if (e.touches.length === 2) { pinch0 = spread(e); pinchK = 1 } }, { passive: true } as any)
    el.addEventListener("touchmove", function (e: TouchEvent) { if (pinch0 && e.touches.length === 2) pinchK = spread(e) / pinch0 }, { passive: true } as any)
    el.addEventListener("touchend", function () {
        if (!pinch0) return
        if (pinchK > 1.15) setFill(true); else if (pinchK < 0.87) setFill(false)
        pinch0 = 0
    }, { passive: true } as any)

    /** presses close together go further each time; the jump lands once they stop */
    function seek(dir: number, base: number): void {
        if (!started || !video.duration()) return
        const now = Date.now()
        seekRun = now - lastSeek < 700 ? seekRun + 1 : 0
        lastSeek = now
        const step = base * (seekRun < 3 ? 1 : seekRun < 8 ? 3 : 6)
        const from = seekTo >= 0 ? seekTo : video.time()
        seekTo = Math.max(0, Math.min(video.duration() - 2, from + dir * step))
        show(5, "bar")
        clearTimeout(seekTimer)
        seekTimer = window.setTimeout(function () {
            video.seek(seekTo)
            seekTo = -1
        }, 550)
    }

    // ---- up next

    /** Settings › Next episode from the marked credits' start (can be before it), else the other setting's
     *  time before the end; never later than 5 s before the end (qml Osd.nextAt) */
    function nextAt(): number {
        const d = video.duration()
        if (!(d > 0)) return Infinity
        let t = Infinity
        for (let i = 0; i < segs.length; i++) if (segs[i].kind === "outro") t = Math.min(t, segs[i].start)
        if (isFinite(t)) return Math.max(0, Math.min(t + settings.all().nextSecs, d - 5))
        // short videos: the last seconds as before
        return d > 300 ? d - Math.max(5, settings.all().nextEndSecs) : d - 10
    }

    function upNext(): void {
        nextLeft = 1
        findNext().then(function (n) {
            if (!alive || !n) { nextLeft = -1; nextOff = true; return }
            nextReq = n
            nextTitle.textContent = "S" + n.season + " E" + n.episode + (n.episodeTitle ? "  ·  " + n.episodeTitle : "")
            nextCard.className = "nextcard on"
            tickNext()
        })
    }

    function tickNext(): void {
        nextCount.textContent = tr("Starts in %1", Math.max(0, Math.round(video.duration() - video.time())))
        nextTimer = window.setTimeout(tickNext, 500)
    }

    function hideNext(): void {
        clearTimeout(nextTimer)
        nextCard.className = "nextcard"
        nextLeft = -1
    }

    function findNext(): Promise<PlayReq | null> {
        const it = req.item
        if (it.kind !== "show" || req.season === undefined || req.episode === undefined) return Promise.resolve(null)
        const s = req.season, e = req.episode
        return tmdb.season(it.id, s).then(function (cur) {
            const n = cur.episodes.filter(function (x) { return x.episode === e + 1 })[0]
            if (n) return n
            return tmdb.season(it.id, s + 1).then(function (nx) { return nx.episodes[0] || null }, function () { return null })
        }).then(function (n: tmdb.Episode | null) {
            // not out yet: nothing to play
            if (!n || (n.airDate && Date.parse(n.airDate) > Date.now())) return null
            return { item: it, imdb: req.imdb, season: n.season, episode: n.episode, episodeTitle: n.episodeTitle, start: 0 }
        }, function () { return null })
    }

    function playNext(): void {
        const n = nextReq
        if (!n) return
        save(true)
        trakt.scrobble("stop", target(), 1)
        hideNext()
        video.pause()
        load(n)
    }

    // ---- keys

    function action(a: Action): boolean {
        if (nextReq && nextCard.className.indexOf("on") >= 0) {
            if (a === "ok" || a === "next") { playNext(); return true }
            if (a === "back") { hideNext(); nextReq = null; nextOff = true; return true }
        }
        if (a === "playpause") toggle()
        else if (a === "play") { if (video.paused()) toggle() }
        else if (a === "pause") { if (!video.paused()) toggle() }
        else if (a === "rewind") seek(-1, 30)
        else if (a === "forward") seek(1, 30)
        else if (a === "next") upNextNow()
        else if (a === "stop") app.pop()
        else if (a === "menu") options()
        else if (a === "back") {
            // the controls down: the first back lands on the back button, a second one leaves
            if (exitArmed) { app.pop(); return true }
            if (shown) hide()
            else { show(); zone = "back"; exitArmed = true; light() }
        } else move(a)
        return true
    }

    function move(a: Action): void {
        exitArmed = false
        if (!shown) {
            if (a === "left") seek(-1, 10)
            else if (a === "right") seek(1, 10)
            else if (a === "ok" && inSeg) doSkip()
            else show()
            return
        }
        if (zone === "bar") {
            if (a === "left") { seek(-1, 10); return }
            if (a === "right") { seek(1, 10); return }
            if (a === "ok") { toggle(); return }
            if (a === "down") { zone = "row"; rowAt = buttons.indexOf("play") }
            else if (a === "up") zone = inSeg ? "skip" : "back"
        } else if (zone === "row") {
            if (a === "left") rowAt = Math.max(0, rowAt - 1)
            else if (a === "right") rowAt = Math.min(buttons.length - 1, rowAt + 1)
            else if (a === "up") zone = "bar"
            else if (a === "ok") { act(buttons[rowAt]); if (!picking) show(); return }
        } else if (zone === "skip") {
            if (a === "down") zone = "bar"
            else if (a === "up") zone = "back"
            else if (a === "ok") { doSkip(); zone = "bar" }
        } else if (zone === "back") {
            if (a === "down") zone = inSeg ? "skip" : "bar"
            else if (a === "ok") { app.pop(); return }
        }
        show()
    }

    function openSources(): void {
        app.sources({ item: req.item, imdb: req.imdb, season: req.season, episode: req.episode, episodeTitle: req.episodeTitle,
            start: started ? video.time() : undefined })
    }

    /** ok held: what the row doesn't have (qml Osd: the menu key) */
    function options(): void {
        const entries: MenuEntry[] = []
        if (started && list[at]) entries.push({ label: tr("How's this one?"), icon: "feedback", run: rate })
        if (req.item.kind === "show") entries.push({ label: tr("Next Episode"), icon: "next", run: upNextNow })
        entries.push({ label: tr("Start Over"), icon: "restart", run: function () { video.seek(0); show() } })
        entries.push({ label: tr("Sources"), icon: "list", run: function () { video.pause(); openSources() } })
        app.menu(tr("Options"), entries)
    }

    /** the subtitles (qml Tracks): your languages first (the file's own tracks in them, then the best two found
     *  online each), timing, size, and everything else behind one All Subtitles line */
    function subsMenu(): void {
        const text = video.textTracks()
        const order = subtitles.choices()
        const rankOf = function (t: { label: string; lang: string }): number {
            for (let k = 0; k < order.length; k++) if (subtitles.trackIn(order[k], t)) return k
            return order.length
        }
        const any = !!ext || text.some(function (t) { return t.on })
        const entries: MenuEntry[] = []
        const rest: MenuEntry[] = []
        const shown: { [id: string]: boolean } = {}
        const own = function (t: { id: number; label: string; on: boolean }): MenuEntry {
            return { label: t.label, icon: t.on && !ext ? "check" : undefined, run: function () { dropExt(); video.setText(t.id); keep({ subsOff: false }) } }
        }
        const online = function (x: subtitles.Found): MenuEntry {
            shown[x.id] = true
            const name = x.name.replace(/\.(srt|vtt|sub|ass)$/i, "")
            return { label: subtitles.languageName(x.lang) + "  ·  " + (name.length > 42 ? name.slice(0, 41) + "…" : name || x.addon),
                     icon: x.id === extId ? "check" : undefined, run: function () { useExt(x, true); keep({ subsOff: false }) } }
        }
        entries.push({ label: tr("Off"), icon: any ? undefined : "check", run: function () { dropExt(); video.setText(-1); subs.textContent = ""; keep({ subsOff: true }) } })
        order.forEach(function (c, k) {
            text.forEach(function (t) { if (rankOf(t) === k) entries.push(own(t)) })
            if (found) subtitles.best(found, c, release()).slice(0, 2).forEach(function (x) { entries.push(online(x)) })
        })
        text.forEach(function (t) { if (rankOf(t) === order.length) (t.on && !ext ? entries : rest).push(own(t)) })
        if (ext && !shown[extId]) entries.push({ label: extName, icon: "check", run: function () { /* on */ } })
        if (!found && req.imdb) entries.push({ label: tr("Looking for subtitles…"), run: function () { foundList().then(function () { if (alive) subsMenu() }) } })
        if (ext) entries.push({ label: tr("Subtitle Timing") + (delay ? " (" + (delay > 0 ? "+" : "") + delay.toFixed(1) + " s)" : ""), icon: "clock", run: function () { timing("") } })
        entries.push({ label: tr("Subtitle Size") + "  ·  " + sizeName(subSize), run: function () {
            setSubSize(SUB_SIZES[(SUB_SIZES.indexOf(subSize) + 1) % SUB_SIZES.length], true)
            subsMenu()
        } })
        // everything else: the file's tracks in other languages, and every other one found, by language
        const more = rest.slice()
        if (found) {
            const langs: string[] = []
            found.forEach(function (x) { if (langs.indexOf(x.lang) < 0) langs.push(x.lang) })
            const rank = function (l: string): number {
                for (let k = 0; k < order.length; k++) if (subtitles.matches(order[k], l)) return k
                return order.length
            }
            langs.sort(function (a, b) { return rank(a) - rank(b) || (subtitles.languageName(a) < subtitles.languageName(b) ? -1 : 1) })
            langs.forEach(function (l) {
                subtitles.best(found as subtitles.Found[], l, release()).forEach(function (x) { if (!shown[x.id]) more.push(online(x)) })
            })
        }
        if (more.length) entries.push({ label: tr("All Subtitles") + "  ·  " + trn("%n more", more.length), icon: "list", run: function () {
            pick()
            app.menu(tr("All Subtitles"), more, above)
        } })
        pick()
        app.menu(tr("Subtitles"), entries, above)
    }

    function audioMenu(): void {
        const audio = video.audioTracks()
        const entries: MenuEntry[] = audio.map(function (t): MenuEntry {
            return { label: t.label, icon: t.on ? "check" : undefined, run: function () { video.setAudio(t.id); keep({ audio: subtitles.codeOf(t) }) } }
        })
        // the tv lists no tracks: the one that plays
        if (!entries.length) entries.push({ label: (list[at] && list[at].audio.join(" ")) || tr("Audio"), icon: "check", run: function () { /* on */ } })
        pick()
        app.menu(tr("Audio"), entries, above)
    }

    function subTarget(): sources.Target | null {
        return req.imdb ? { kind: req.item.kind, imdb: req.imdb, season: req.season, episode: req.episode } : null
    }

    function release(): string {
        const s = list[at]
        return s ? (s.filename || s.title) : ""
    }

    function foundList(part?: (sofar: subtitles.Found[]) => void): Promise<subtitles.Found[]> {
        if (found) return Promise.resolve(found)
        const t = subTarget()
        if (!t) return Promise.resolve([])
        return subtitles.find(t, part).then(function (f) { found = f; return f })
    }

    /** a track picked by hand, kept for the show's next episodes (a movie is its own thing) */
    function keep(change: memory.Tracks): void {
        if (req.item.kind === "show") memory.keepTracks(req.item.id, change)
    }

    function kept(): memory.Tracks {
        return req.item.kind === "show" ? memory.tracks(req.item.id) : {}
    }

    /** the audio language from settings, when the file has it and doesn't start in it */
    function autoAudio(): void {
        const list = video.audioTracks()
        const orig = req.item.originalLanguage || ""
        // the first language in the order the file has: its track, if it isn't on already. the one
        // picked on the show's earlier episodes goes first
        const mine = kept().audio
        const order = (mine ? [mine] : []).concat(subtitles.audios())
        for (let k = 0; k < order.length; k++) {
            const want = order[k] === "original" ? orig : order[k]
            if (!want) continue
            const hit = list.filter(function (t) { return subtitles.trackIn(want, t) })
            if (!hit.length) continue
            if (!hit.some(function (t) { return t.on })) video.setAudio(hit[0].id)
            return
        }
    }

    function autoSubs(): void {
        // turned off on the show's earlier episodes: off here too, nothing looked up
        if (kept().subsOff) { video.setText(-1); return }
        const order = subtitles.choices()
        if (!order.length || ext) return
        const own = video.textTracks()
        const ownFor = function (choice: string): number {
            for (let i = 0; i < own.length; i++) if (subtitles.trackIn(choice, own[i])) return i
            return -1
        }
        // the first choice the file has wins outright; past that the online ones count too
        const first = ownFor(order[0])
        if (first >= 0) { if (!own[first].on) video.setText(own[first].id); return }
        const r = req
        const t0 = Date.now()
        // what's on from here: its place in the order and its fit (a better one replaces it later)
        let onK = -1, onFit = -1
        let sofar: subtitles.Found[] = []
        const choose = function (f: subtitles.Found[], last: boolean): void {
            if (!alive || req !== r) return
            // the viewer picked something themselves: it stays
            if (ext && !extAuto) return
            for (let k = 0; k < order.length; k++) {
                const mine = k ? ownFor(order[k]) : -1
                if (mine >= 0) { if (!ext && !own[mine].on) video.setText(own[mine].id); return }
                const pick = subtitles.best(f, order[k], release())[0]
                if (!pick) continue
                const s = subtitles.fit(pick, release())
                if (!ext) {
                    // the first pick waits a moment for the other sources unless all are in
                    if (!last && Date.now() - t0 < 1500) return
                } else if (pick.id === extId || !(k < onK || (k === onK && s >= onFit + 2))) {
                    return
                }
                onK = k
                onFit = s
                useExt(pick, false, true)
                return
            }
            if (last && !ext && !order.some(function (c) { return ownFor(c) >= 0 })) app.toast(tr("No subtitles found in your languages"))
        }
        window.setTimeout(function () { choose(sofar, false) }, 1600)
        foundList(function (f) { sofar = f; choose(f, false) }).then(function (f) { choose(f, true) })
    }

    function useExt(f: subtitles.Found, say: boolean, auto?: boolean): void {
        const r = req
        subtitles.load(f.url).then(function (cues) {
            if (!alive || req !== r) return
            video.setText(-1)
            ext = cues
            extAuto = !!auto
            extId = f.id
            extName = subtitles.languageName(f.lang)
            delay = 0
            clearInterval(extTimer)
            extTimer = window.setInterval(drawExt, 200)
            drawExt()
            light()
            if (say) app.toast(tr("Subtitles: %1", extName))
        }, function () { if (say) app.toast(tr("Those subtitles didn't load")) })
    }

    function drawExt(): void { if (ext) subs.textContent = subtitles.at(ext, video.time() - delay) }

    function dropExt(): void {
        clearInterval(extTimer)
        if (ext) subs.textContent = ""
        ext = null
        extId = ""
        delay = 0
    }

    /** the cue on screen now (index), -1 none */
    function cueNow(): number {
        if (!ext) return -1
        const t = video.time() - delay
        for (let i = 0; i < ext.length; i++) {
            if (ext[i].start > t) break
            if (ext[i].end > t) return i
        }
        return -1
    }
    /** the first cue still to come */
    function cueNext(): number {
        if (!ext) return -1
        const t = video.time() - delay
        for (let i = 0; i < ext.length; i++) if (ext[i].start > t) return i
        return -1
    }

    /** subtitle timing (qml Timing): by ear (ok the moment a line starts being spoken; a line already up:
     * that one or the next), by hand with left / right 0.1 s (held: faster). it plays on, the playback
     * under it (down): 10 s back, play, 10 s on, another file. ok keeps, back undoes */
    function timing(why: string): void {
        if (!ext) return
        const before = delay
        // the time it takes to press after hearing it (a hand is a little slower than an ear)
        const reaction = 0.3
        // while listening the lines come this much early, so the one heard is already up (one choice,
        // not a wait). the answer doesn't depend on it: a cue is matched by its own start
        const advance = 1.0
        let early = false
        const setEarly = function (on: boolean): void {
            if (on === early) return
            early = on
            delay = Math.max(-60, Math.min(60, delay + (on ? -advance : advance)))
            drawExt()
        }
        // pick: the three ways first, other subtitles (the only fix for a drift) leading
        let step = "pick"
        let pickAt = 0
        let choice = 0
        let row = "time"
        let at = 1
        // held: the remote's repeats (a quick one, under 0.2 s, is the same press still down) run it on after
        // 0.4 s, slow at first (0.5 s a second), then faster, 5 s a second from 3 s on (qml Timing holdShift)
        const holdShift = function (t: number): number { return t <= 0 ? 0 : t < 3 ? 0.5 * t + t * t * t / 6 : 6 + 5 * (t - 3) }
        let holdDir = 0, holdFrom = 0, holdT0 = 0, holdLast = 0, holdFast = false, holdTimer = 0
        const holdEnd = function (): void { if (holdTimer) window.clearInterval(holdTimer); holdTimer = 0; holdDir = 0 }
        const holdKey = function (dir: number): void {
            const now = Date.now()
            if (holdTimer && holdDir === dir && now - holdLast < 200) { holdLast = now; holdFast = true; return }
            holdEnd()
            nudge(0.1 * dir)
            holdDir = dir; holdFrom = delay; holdT0 = now; holdLast = now; holdFast = false
            holdTimer = window.setInterval(function () {
                const at = Date.now()
                if (at - holdLast > (holdFast ? 250 : 600)) { holdEnd(); return }
                const t = (at - holdT0) / 1000 - 0.4
                if (t <= 0 || !holdFast) return
                delay = Math.max(-60, Math.min(60, Math.round((holdFrom + holdDir * holdShift(t)) * 10) / 10))
                drawExt()
                draw()
            }, 50)
        }
        // the other files of this language, closest to the release first
        const others = function (): subtitles.Found[] {
            const on = (found || []).filter(function (f) { return f.id === extId })[0]
            return on ? subtitles.best(found || [], on.lang, release()) : []
        }
        const backB = h("div.tbtn.round", null, icon("back10", 34))
        const playB = h("div.tbtn.round", null, icon("pause", 34))
        const fwdB = h("div.tbtn.round", null, icon("fwd10", 34))
        const clockEl = h("div.tclock")
        const fill = h("div.tfill")
        const track = h("div.ttrack", null, fill)
        const otherText = h("span")
        const otherB = h("div.tbtn", null, icon("subtitles", 30), otherText)
        const btns = [backB, playB, fwdB, otherB]
        const bar = h("div.tbar", null, backB, playB, fwdB, clockEl, track, otherB)
        frost.glass(bar)
        const press = function (i: number): void {
            if (i === 0) video.seek(Math.max(0, video.time() - 10))
            else if (i === 1) toggle()
            else if (i === 2) video.seek(Math.min(video.duration() - 1, video.time() + 10))
            else {
                const o = others()
                if (o.length < 2) return
                const i2 = o.map(function (f) { return f.id }).indexOf(extId)
                useExt(o[(i2 + 1) % o.length], false)
                early = false
                delay = 0
                setEarly(true)
                step = "ear"
            }
        }
        let heard = 0
        let heardCue = -1
        const titleEl = h("div.ttitle")
        const detailEl = h("div.tdetail")
        const lineEl = h("div.tline")
        const onBtn = h("div.tchoice", { text: tr("On Screen") })
        const nextBtn = h("div.tchoice", { text: tr("Not Up Yet") })
        const choices = h("div.tchoices", null, onBtn, nextBtn)
        const pickBtns = [h("div.tchoice", null, icon("sync", 26), h("span", { text: tr("Other Subtitles") })),
                          h("div.tchoice", { text: tr("By Ear") }), h("div.tchoice", { text: tr("By Hand") })]
        const picks = h("div.tchoices", null, pickBtns[0], pickBtns[1], pickBtns[2])
        const hintEl = h("div.thint")
        const whyEl = h("div.twhy", { text: why })
        const box = h("div.tbox", null, whyEl, titleEl, detailEl, lineEl, choices, picks, hintEl)
        const view = h("div.timing", null, box, bar)
        frost.glass(box)
        // by ear needs the sound
        if (video.paused()) toggle()
        hide()
        el.classList.add("timed")
        const secs = function (): string { return Math.abs(delay).toFixed(1) + " s" }
        const draw = function (): void {
            whyEl.style.display = why && (step === "pick" || step === "ear") ? "" : "none"
            whyEl.textContent = why
            titleEl.textContent = step === "pick" ? tr("Subtitles out of sync") : step === "ear" ? tr("Sync by Ear") : step === "which" ? tr("Which line was it?")
                : (delay > 0 ? "+" : delay < 0 ? "−" : "") + secs()
            titleEl.className = "ttitle" + (step === "set" ? " big" : "")
            detailEl.textContent = step === "pick" ? tr("Worse as it goes on: other subtitles. Off by the same amount all through: by ear or by hand.")
                : step === "ear" ? tr("Press OK the moment you hear a line start")
                : step === "which" ? tr("The one on screen, or one that isn't up yet?")
                : delay > 0 ? tr("Subtitles come %1 s later", Math.abs(delay).toFixed(1)) : delay < 0 ? tr("Subtitles come %1 s earlier", Math.abs(delay).toFixed(1)) : tr("Subtitles as they came")
            const line = step === "which" && ext && heardCue >= 0 ? ext[heardCue].text : subs.textContent || ""
            const flat = line.replace(/\s*\n\s*/g, " ")
            lineEl.textContent = flat ? "“" + flat + "”" : "…"
            lineEl.className = "tline" + (flat ? "" : " none")
            choices.style.display = step === "which" ? "" : "none"
            picks.style.display = step === "pick" ? "" : "none"
            pickBtns.forEach(function (b, i) { b.className = "tchoice" + (row === "time" && pickAt === i ? " lit" : "") })
            const o = others()
            const d = video.duration()
            bar.style.display = step === "which" ? "none" : ""
            bar.className = "tbar" + (row === "play" ? " on" : "")
            playB.replaceChild(icon(video.paused() ? "play" : "pause", 34), playB.firstChild as Node)
            clockEl.textContent = clock(video.time()) + " / " + clock(d)
            fill.style.width = (d ? Math.min(100, video.time() / d * 100) : 0) + "%"
            otherB.style.display = o.length > 1 ? "" : "none"
            otherText.textContent = tr("Other Subtitles  %1/%2", o.map(function (f) { return f.id }).indexOf(extId) + 1, o.length)
            btns.forEach(function (b, i) { b.className = b.className.replace(/ lit/g, "") + (row === "play" && at === i ? " lit" : "") })
            onBtn.className = "tchoice" + (choice === 0 ? " lit" : "")
            nextBtn.className = "tchoice" + (choice === 1 ? " lit" : "")
            hintEl.textContent = row === "play" && step !== "which" ? tr("◀ ▶  choose     OK  press     ▲  timing")
                : step === "pick" ? tr("◀ ▶  choose     OK  pick     ▼  playback     Back  close")
                : step === "ear" ? tr("OK  heard it     ◀ ▶  0.1 s     ▼  playback     Back  back")
                : step === "which" ? tr("◀ ▶  choose     OK  pick     Back  back")
                : tr("◀ ▶  0.1 s (hold: faster)     ▼  playback     OK  keep     Back  undo")
        }
        const nudge = function (d: number): void {
            setEarly(false)
            step = "set"
            delay = Math.max(-60, Math.min(60, Math.round((delay + d) * 10) / 10))
            drawExt()
        }
        // the cue that starts at `start` (its own time) should show when it was heard
        const match = function (i: number): void {
            step = "set"
            if (ext && i >= 0) {
                early = false
                delay = Math.max(-60, Math.min(60, Math.round((heard - ext[i].start) * 100) / 100))
            } else setEarly(false)
            drawExt()
        }
        const choose = function (i: number): void {
            if (i === 0) {
                // the next file of this language (closest to the release first), timed as it came
                const o = others()
                if (o.length < 2) { why = tr("No other subtitles fit, so set the timing by ear or by hand"); pickAt = 1; return }
                const i2 = o.map(function (f) { return f.id }).indexOf(extId)
                useExt(o[(i2 + 1) % o.length], false)
                delay = 0
                drawExt()
                const left = o.length - 1 - ((i2 + 1) % o.length)
                why = tr("Switched, see if these fit") + (left > 0 ? "  ·  " + trn("%n more to try", left) : "")
            } else if (i === 1) { why = ""; step = "ear"; setEarly(true) }
            else { why = ""; setEarly(false); step = "set" }
        }
        const live = window.setInterval(draw, 250)
        draw()
        const screen: Screen = {
            el: view,
            // the browser version: a click on the capsule is ok (heard it, keep), the two choices pick
            point(t: HTMLElement): boolean {
                if (bar.contains(t)) {
                    for (let i = 0; i < btns.length; i++) if (btns[i].contains(t)) { press(i); draw(); return true }
                    return true
                }
                // beside the box: nothing (it closes by back or OK only)
                if (!box.contains(t)) return true
                if (step === "pick") {
                    for (let i = 0; i < pickBtns.length; i++) if (pickBtns[i].contains(t)) { choose(i); draw(); return true }
                    return true
                }
                if (step === "which") {
                    if (onBtn.contains(t)) choice = 0
                    else if (nextBtn.contains(t)) choice = 1
                    else return true
                }
                return screen.action("ok")
            },
            action(a: Action): boolean {
                if (a === "playpause" || a === "play" || a === "pause") { toggle(); return true }
                if (step === "which") {
                    if (a === "left" || a === "right") choice = a === "left" ? 0 : 1
                    else if (a === "ok") match(choice === 0 ? heardCue : heardCue + 1)
                    else if (a === "back") step = "ear"
                    draw()
                    return true
                }
                const last = others().length > 1 ? 3 : 2
                if (step === "pick" && row === "time") {
                    if (a === "left") pickAt = Math.max(0, pickAt - 1)
                    else if (a === "right") pickAt = Math.min(2, pickAt + 1)
                    else if (a === "ok") choose(pickAt)
                    else if (a === "down") { row = "play"; at = Math.min(at, last) }
                    else if (a === "back") { early = false; delay = before; drawExt(); app.pop() }
                    draw()
                    return true
                }
                if (row === "play") {
                    if (a === "left") at = Math.max(0, at - 1)
                    else if (a === "right") at = Math.min(last, at + 1)
                    else if (a === "ok") press(at)
                    else if (a === "up" || a === "back") row = "time"
                    draw()
                    return true
                }
                if (a === "left") holdKey(-1)
                else if (a === "right") holdKey(1)
                else if (a === "down") { row = "play"; at = Math.min(at, last) }
                else if (a === "up") { /* the timing row is the top one */ }
                else if (a === "ok" && step === "ear") {
                    heard = video.time() - reaction
                    heardCue = cueNow()
                    choice = 0
                    // nothing up: it can only be the next one, and its start is known
                    if (heardCue < 0) match(cueNext()); else step = "which"
                } else if (a === "ok") { setEarly(false); app.pop() }
                else if (a === "back" && step === "ear") { setEarly(false); step = "pick" }
                else if (a === "back") { early = false; delay = before; drawExt(); app.pop() }
                draw()
                return true
            },
            closed(): void { holdEnd(); setEarly(false); clearInterval(live); el.classList.remove("timed") },
        }
        app.push(screen, true)
    }

    // ---- skip intro (introdb)

    function findSegments(): void {
        const r = req
        if (r.item.kind !== "show" || !r.imdb || r.season === undefined || r.episode === undefined) return
        skip.segments(r.imdb, r.season, r.episode).then(function (s) {
            if (alive && req === r) { segs = s; checkSkip() }
        })
    }

    // a skip button goes by itself, unpressed: after Settings › Skip buttons or when its part ends, whichever
    // is first, while the line drains to then. it counts while playing (a pause holds it); once it went, the
    // controls still show it (no line) until the part ends
    let skipKey = "", skipAway = "", skipTotal = 0, skipLeft = 0, skipTick = 0
    let ringW = 0, ringLen = 0, ringRunning = false

    function checkSkip(): void {
        if (!started || !segs.length) return
        const t = video.time()
        let hit: skip.Segment | null = null
        for (let i = 0; i < segs.length; i++) if (t >= segs[i].start && t < segs[i].end - 1) hit = segs[i]
        // the credits hand over to up next when there's a next episode
        if (hit && hit.kind === "outro" && (nextOff || nextLeft >= 0)) hit = null
        const key = hit ? hit.kind + hit.start : ""
        const rel = hit ? Math.max(0, hit.end - 1 - t) : 0
        if (key !== skipKey) {
            skipKey = key
            skipAway = ""
            skipTick = 0
            const secs = settings.all().skipSecs
            skipTotal = hit ? (secs > 0 ? Math.min(secs, rel) : rel) : 0
            skipLeft = skipTotal
        }
        const counting = !!hit && !video.paused() && skipLeft > 0
        if (counting) {
            const now = Date.now()
            if (skipTick) skipLeft -= (now - skipTick) / 1000
            skipTick = now
            // a seek inside the part leaves less of it
            skipLeft = Math.min(skipLeft, rel)
            if (skipLeft <= 0) { skipLeft = 0; skipAway = key }
        } else skipTick = 0
        const vis = hit && (shown || key !== skipAway) ? hit : null
        if (vis !== inSeg) showSkip(vis)
        drawRing(counting && skipLeft > 0)
    }

    function drawRing(running: boolean): void {
        const on = !!inSeg && skipTotal > 0 && skipLeft > 0
        ringSvg.style.display = on ? "" : "none"
        if (!on) { ringRunning = false; return }
        const w = skipBtn.offsetWidth, ht = skipBtn.offsetHeight
        if (!w || !ht) return
        if (w !== ringW) {
            // a capsule 7 px in from the edge, from the top centre round clockwise
            const i = 7, r = ht / 2 - i
            ringSvg.setAttribute("width", String(w))
            ringSvg.setAttribute("height", String(ht))
            ringPath.setAttribute("d", "M" + w / 2 + " " + i + "H" + (w - i - r) + "A" + r + " " + r + " 0 0 1 " + (w - i - r) + " " + (ht - i)
                + "H" + (i + r) + "A" + r + " " + r + " 0 0 1 " + (i + r) + " " + i + "Z")
            ringLen = ringPath.getTotalLength()
            ringPath.style.strokeDasharray = ringLen + " " + ringLen
            ringW = w
            ringRunning = false
        }
        const at = ringLen * (1 - skipLeft / skipTotal)
        if (running && ringRunning) return
        // from where it is: a run to empty in the time left (one transition), or held still
        ringPath.style.transition = "none"
        ringPath.style.strokeDashoffset = String(at)
        ringRunning = running
        if (!running) return
        ringPath.getBoundingClientRect()
        ringPath.style.transition = "stroke-dashoffset " + skipLeft + "s linear"
        ringPath.style.strokeDashoffset = String(ringLen)
    }

    function showSkip(s: skip.Segment | null): void {
        inSeg = s
        if (s) skipLabel.textContent = s.kind === "intro" ? tr("Skip Intro") : s.kind === "recap" ? tr("Skip Recap") : tr("Skip Credits")
        if (!s && zone === "skip") zone = "bar"
        light()
    }

    function doSkip(): void {
        const s = inSeg
        if (!s) return
        showSkip(null)
        if (s.kind === "outro" && req.item.kind === "show") {
            findNext().then(function (n) {
                if (!alive) return
                if (n) { nextReq = n; playNext() } else { nextOff = true; video.seek(Math.max(0, video.duration() - 2)) }
            })
            return
        }
        video.seek(s.end)
    }

    function upNextNow(): void {
        findNext().then(function (n) { if (alive && n) { nextReq = n; playNext() } })
    }

    load(first)
    /** the browser version: the buttons, the picture (play / pause, twice: full screen), skip and up next */
    let lastTap = 0
    function point(t: HTMLElement, how: "click" | "menu"): boolean {
        if (how === "menu") { options(); return true }
        // the bar seeks on its own (mousedown / up)
        if (bar.contains(t)) return true
        if (nextReq && nextCard.className.indexOf("on") >= 0 && nextCard.contains(t)) { playNext(); return true }
        if (inSeg && skipBtn.contains(t)) { doSkip(); return true }
        if (shown && backBtn.contains(t)) { app.pop(); return true }
        const els = [subsBtn, audioBtn, matchBtn, rewBtn, playBtn, fwdBtn, fillBtn]
        const i = indexIn(t, els)
        if (shown && i >= 0) {
            zone = "row"
            rowAt = i
            act(buttons[i])
            if (!picking) show()
            return true
        }
        // the picture: a tap shows the controls first, then plays / pauses; two quick ones go full screen
        const now = Date.now()
        if (now - lastTap < 300) { fullScreen(); lastTap = 0; return true }
        lastTap = now
        if (!shown) show(3); else toggle()
        return true
    }
    function fullScreen(): void {
        const d = document as any
        const on = d.fullscreenElement || d.webkitFullscreenElement
        try {
            if (on) (d.exitFullscreen || d.webkitExitFullscreen).call(d)
            else { const r = document.documentElement as any; (r.requestFullscreen || r.webkitRequestFullscreen).call(r) }
        } catch (e) { /* not allowed here */ }
    }
    // f: full screen, like a browser's players
    function typed(s: string): boolean {
        if (s !== "f" && s !== "F") return false
        fullScreen()
        return true
    }

    return {
        el,
        action,
        point: platform.platform.os === "browser" ? point : undefined,
        text: platform.platform.os === "browser" ? typed : undefined,
        // a picker or a menu closed over it
        shown(): void { picking = false; show() },
        closed(): void {
            alive = false
            platform.keepAwake(false)
            if (started && !ended) {
                save(false)
                trakt.scrobble(share() >= 0.92 ? "stop" : "pause", target(), share())
            }
            clearTimeout(osdTimer); clearInterval(saveTimer); clearTimeout(startTimer); clearTimeout(seekTimer); clearTimeout(nextTimer); clearInterval(extTimer)
            document.removeEventListener("mousemove", onDrag)
            document.removeEventListener("mouseup", onDrop)
            // the decoder is let go now, not when the element is collected
            video.close()
        },
    }
}
