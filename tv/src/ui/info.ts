// more about a title (qml Info): the trailer, the whole story, who's in it and who made it
import { h, clear } from "./dom"
import { tr, trn } from "../i18n"
import { Action } from "../keys"
import { icon } from "./icons"
import { metaLine } from "./meta"
import { Screen } from "./app"
import * as tmdb from "../data/tmdb"

// no back button of its own: the remote's back, or the browser version's (main.ts webback)
type Zone = "none" | "trailer" | "cast"

function money(n: number): string {
    if (n >= 1e9) return "$" + (n / 1e9).toFixed(1) + " B"
    // (a short film's: thousands)
    return n >= 1e6 ? "$" + Math.round(n / 1e6) + " M" : n >= 1e3 ? "$" + Math.round(n / 1e3) + " K" : "$" + n
}

/** trailerOnly: opened for its trailer (the title page's Play Trailer): it plays at once, back leaves.
 *  ended: a youtube trailer played to its end (Play Trailer goes on to the first episode) */
export function infoScreen(d: tmdb.Details, trailerOnly?: boolean, ended?: () => void): Screen {
    const isMovie = d.kind === "movie"
    const cast = d.cast || []
    let zone: Zone = d.trailer ? "trailer" : cast.length ? "cast" : "none"
    let at = 0
    let playing: HTMLElement | null = null
    // the details under it in view with nothing to light there (no cast below the trailer, or neither)
    let low = false

    const tile = h("div.itile", null, h("img", { src: d.backdrop || "", alt: "" }))
    if (d.trailer) tile.appendChild(h("div.iplay", null, h("div.icircle", null, icon("play", 46)), h("div.ilabel", { text: tr("Trailer") })))
    const meta = h("div.meta")
    const story = h("div.istory", null, h("div.ititle", { text: d.title }), meta,
        d.tagline ? h("div.itag", { text: d.tagline }) : null, h("div.iplot", { text: d.overview || "" }))
    const people = h("div.itrack")
    cast.forEach(function (p) {
        const initials = (p.name || "").split(" ").slice(0, 2).map(function (w) { return w.charAt(0) }).join("")
        const face = h("div.iface", null, h("span", { text: initials }))
        if (p.photo) face.appendChild(h("img", { src: p.photo, alt: "" }))
        people.appendChild(h("div.iperson", null, face, h("div.iname", { text: p.name || "" }), h("div.irole", { text: p.role || "" })))
    })
    const facts: [string, string][] = []
    function add(label: string, v: string[] | string | null | undefined): void {
        if (Array.isArray(v) ? v.length : v) facts.push([label, Array.isArray(v) ? v.join(", ") : String(v)])
    }
    if (isMovie) add((d.directors || []).length > 1 ? tr("Directors") : tr("Director"), d.directors)
    else add(tr("Created by"), d.creators)
    add(tr("Writing"), d.writers)
    if (!isMovie) add(tr("Network"), d.network)
    add((d.studios || []).length > 1 ? tr("Studios") : tr("Studio"), d.studios)
    add((d.countries || []).length > 1 ? tr("Countries") : tr("Country"), d.countries)
    if (d.originalTitle && d.originalTitle !== d.title) add(tr("Original title"), d.originalTitle)
    if (!isMovie && d.seasonCount) add(tr("Seasons"), trn("%n season(s)", d.seasonCount) + (d.episodeCount ? "  ·  " + trn("%n episode(s)", d.episodeCount) : ""))
    if (d.budget) add(tr("Budget"), money(d.budget))
    if (d.revenue) add(tr("Box office"), money(d.revenue))
    if (d.rating) add("TMDB", "★ " + d.rating.toFixed(1) + (d.votes ? "  ·  " + trn("%n vote(s)", d.votes) : ""))
    const grid = h("div.ifacts")
    facts.forEach(function (f) { grid.appendChild(h("div.ifact", null, h("div.iflabel", { text: f[0] }), h("div.ifvalue", { text: f[1] }))) })

    const body = h("div.ibody", null, h("div.ihead", null, tile, story),
        cast.length ? h("div.isection", null, h("div.ish", { text: tr("Cast") }), h("div.irow", null, people)) : null,
        facts.length ? h("div.isection", null, h("div.ish", { text: tr("Details") }), grid) : null)
    const more = h("div.imore")
    const el = h("div.infopage", null, h("img.ibg", { src: d.backdrop || "", alt: "" }), h("div.ishade"), body, more)

    function light(): void {
        tile.className = "itile" + (d.trailer ? " can" : "") + (zone === "trailer" ? " lit" : "")
        for (let i = 0; i < people.children.length; i++) {
            (people.children[i] as HTMLElement).className = "iperson" + (zone === "cast" && i === at ? " lit" : "")
        }
        // the cast row slides so the lit one stays in view; the page moves up to show it
        const x = Math.max(0, Math.min(at - 3, cast.length - 8)) * 202
        people.style.transform = people.style.webkitTransform = "translate3d(" + -x + "px,0,0)"
        const y = zone === "cast" || low ? Math.max(0, body.scrollHeight - 1080 + 60) : 0
        body.style.transform = body.style.webkitTransform = "translate3d(0," + -y + "px,0)"
        more.className = 160 + body.scrollHeight - y > 1080 + 12 ? "imore on" : "imore"
    }
    // fullscreen on the tv: youtube's (or vimeo's) own player, back closes it
    function playTrailer(): void {
        const t = d.trailer
        if (!t || playing) return
        const yt = t.site !== "Vimeo"
        const src = !yt ? "https://player.vimeo.com/video/" + t.key + "?autoplay=1"
            : "https://www.youtube.com/embed/" + t.key + "?autoplay=1&rel=0&playsinline=1&enablejsapi=1" + (/^https?:/.test(location.origin) ? "&origin=" + encodeURIComponent(location.origin) : "")
        const frame = h("iframe", { src: src, allow: "autoplay; fullscreen", allowfullscreen: true, frameborder: "0", tabindex: "-1" }) as HTMLIFrameElement
        playing = h("div.itrailer", null, frame)
        el.appendChild(playing)
        // youtube's player only talks once it's told someone listens (its end, its state and time for the remote)
        if (yt) {
            ytFrame = frame
            ytState = -1
            ytTime = 0
            frame.onload = function () {
                if (frame.contentWindow) frame.contentWindow.postMessage(JSON.stringify({ event: "listening", id: 1, channel: "widget" }), "*")
            }
            window.addEventListener("message", heard)
        }
    }
    let ytFrame: HTMLIFrameElement | null = null
    let ytState = -1
    let ytTime = 0
    function yt(func: string, args?: any[]): void {
        if (ytFrame && ytFrame.contentWindow)
            ytFrame.contentWindow.postMessage(JSON.stringify({ event: "command", func: func, args: args || [] }), "*")
    }
    function heard(e: MessageEvent): void {
        if (!playing || String(e.origin).indexOf("youtube") < 0) return
        let m: any = null
        try { m = typeof e.data === "string" ? JSON.parse(e.data) : e.data } catch (x) { return }
        if (m && m.event === "infoDelivery" && m.info && typeof m.info.currentTime === "number") ytTime = m.info.currentTime
        const st = !m ? null : m.event === "onStateChange" ? m.info : m.event === "infoDelivery" && m.info ? m.info.playerState : null
        if (typeof st === "number") ytState = st
        if (st !== 0 || !ended) return
        stopTrailer()
        ended()
    }
    function stopTrailer(): void {
        window.removeEventListener("message", heard)
        ytFrame = null
        if (!playing) return
        clear(playing)
        el.removeChild(playing)
        playing = null
    }
    setTimeout(function () { metaLine(meta, d, d); light(); if (trailerOnly) playTrailer() }, 0)

    return {
        el,
        action(a: Action): boolean {
            if (playing) {
                if (a === "back" || a === "stop") { stopTrailer(); return !trailerOnly }
                // the remote: ok pauses, left / right jump 10 s (youtube only)
                if (a === "ok" || a === "playpause") yt(ytState === 1 ? "pauseVideo" : "playVideo")
                else if (a === "play") yt("playVideo")
                else if (a === "pause") yt("pauseVideo")
                else if (a === "left" || a === "rewind") { ytTime = Math.max(0, ytTime - 10); yt("seekTo", [ytTime, true]) }
                else if (a === "right" || a === "forward") { ytTime += 10; yt("seekTo", [ytTime, true]) }
                return true
            }
            if (a === "back") return false
            if (zone === "trailer") {
                if (a === "ok" || a === "play" || a === "playpause") playTrailer()
                else if (a === "down" && cast.length) zone = "cast"
                else if (a === "down") low = true
                else if (a === "up") low = false
            } else if (zone === "none") {
                if (a === "down") low = true
                else if (a === "up") low = false
            } else if (zone === "cast") {
                if (a === "left") at = Math.max(0, at - 1)
                else if (a === "right") at = Math.min(cast.length - 1, at + 1)
                else if (a === "up" && d.trailer) zone = "trailer"
            }
            light()
            return true
        },
        closed(): void { stopTrailer() },
        point(t: HTMLElement): boolean | "back" {
            if (tile.contains(t) && d.trailer) { zone = "trailer"; light(); playTrailer(); return true }
            return false
        },
    }
}
