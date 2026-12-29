// a movie or a show (qml Details): backdrop, logo, meta, the story, actions, seasons + episodes, more like this
import { indexIn } from "./pointer"
import { h, append, clear, nextFrame } from "./dom"
import { padCap } from "./hints"
import { tr } from "../i18n"
import { Action } from "../keys"
import * as look from "./look"
import { icon } from "./icons"
import * as frost from "./frost"
import { textShade } from "./textshade"
import { ident } from "./ident"
import { wordsSkeleton } from "./empty"
import { metaLine, length, day } from "./meta"
import { strip, step } from "./strip"
import { posterKind } from "./cards"
import { nextOf, playNext, titleMenu, toggleLibrary, Next } from "./titlemenu"
import { App, PlayReq, Screen, MenuEntry } from "./app"
import * as tmdb from "../data/tmdb"
import * as progress from "../data/progress"
import * as trakt from "../data/trakt"
import { infoScreen } from "./info"

type Part = "actions" | "seasons" | "episodes" | "more"

// the episode row's two text lines end this far above the screen edge; what sits under the story
const edge = 44
const underInfo = 90 + 60 + 225 + 92 + 4 * 34
// a line of the story (style.css .details .plot)
const plotLine = 34.1

export function detailsScreen(item: tmdb.Item, app: App): Screen {
    const isMovie = item.kind === "movie"
    let details: tmdb.Details | null = null
    let seasonNo = 1
    let seasonAt = 0
    let part: Part = "actions"
    let button = 0
    let alive = true
    const opened = Date.now()

    const back = h("img.backdrop", { alt: "" }) as HTMLImageElement
    const logo = h("img.logo", { alt: "" }) as HTMLImageElement
    const title = h("div.title", { text: item.title })
    const meta = h("div.meta")
    const tagline = h("div.tagline")
    const plot = h("div.plot")
    const starring = h("div.starring")
    const facts = h("div.facts")
    const logobox = h("div.logobox.idbox", null, logo, title)
    const identity = h("div.identity", null, logobox, meta)
    const name = ident(logobox, logo, title)
    name.set("t", item.title, undefined)
    // the story comes all at once (nothing jumps as its lines arrive); the list's words if that's slow
    const story = h("div.story", null, tagline, plot, starring, facts)
    const storyLate = window.setTimeout(function () {
        if (details || !alive) return
        if (ghost && ghost.parentNode) ghost.parentNode.removeChild(ghost)
        plot.textContent = item.overview
        story.className = "story on fade"
        storyShade.update()
    }, 1500)
    const spacer = h("div.spacer")
    const known = !!tmdb.detailsNow(item.kind, item.id)
    // grey lines where the story and the seasons come, unless it's here already
    const ghost = known ? null : wordsSkeleton("storyghost", [691, 660, 620, 380])
    const info = h("div.info", null, identity, story, ghost)
    const storyShade = textShade(info, function () { return [tagline, plot, starring, facts] }, 0.28)
    // the magic remote's wheel over the story scrolls it (not the page); at rest it's cut at seven lines
    plot.addEventListener("wheel", function (e: WheelEvent) {
        if (!plot.classList.contains("open")) {
            if (plot.scrollHeight <= plot.clientHeight + 1) return
            plot.classList.add("open")
        }
        plot.scrollTop += e.deltaMode === 1 ? e.deltaY * 30 : e.deltaY
        storyShade.update()
        e.preventDefault()
        e.stopPropagation()
    }, { passive: false } as any)

    const buttons = h("div.actions")
    const seasonsEl = h("div.seasons")
    const episodes = strip<tmdb.Episode>({
        width: 400, gap: 44, tall: 225, cls: "wide", rest: 1,
        art: function (e) { return look.still(e.still) },
        lines: function (e) {
            const sub = [e.runtime ? length(e.runtime) : "", day(e.airDate, true)].filter(function (x) { return !!x }).join("  ·  ")
            const seen = progress.watched(item.id)[e.season + ":" + e.episode]
            const lines = [h("div.label", { text: e.episode + ".  " + (e.episodeTitle || tr("Episode %1", e.episode)) }), h("div.sublabel", { text: sub })]
            return seen ? [h("div.pdone", null, icon("check", 26))].concat(lines) : lines
        },
    })
    const episodesEl = h("div.episodes", null, episodes.el)
    const more = strip(posterKind)
    episodes.onSlide = more.onSlide = function () { place() }
    const moreEl = h("div.more", null, h("div.rowtitle", { text: tr("More Like This") }), more.el)
    const body = h("div.body", null, spacer, info, buttons, seasonsEl, episodesEl, moreEl)

    // for a pointer; the remote has its own key (the browser version its own button)
    const oback = h("div.oback", null, icon("chevronleft", 34))
    const el = h("div.details", null, back, h("div.shade-side"), h("div.shade-low"), body, oback)

    // ---- what's on it

    metaLine(meta, item, null)
    storyShade.update()
    setBackdrop(item.backdrop)
    if (isMovie || known) episodesEl.style.display = seasonsEl.style.display = "none"
    else {
        for (let i = 0; i < 3; i++) seasonsEl.appendChild(h("div.season.ghost"))
        episodes.skeleton(5)
    }
    moreEl.style.display = "none"

    function noGhosts(): void {
        if (ghost && ghost.parentNode) ghost.parentNode.removeChild(ghost)
        if (!seasonEls.length) episodesEl.style.display = seasonsEl.style.display = "none"
    }

    function setBackdrop(url: string | null): void {
        const u = look.backdrop(url)
        if (!u || back.getAttribute("data-src") === u) return
        back.setAttribute("data-src", u)
        back.className = "backdrop"
        back.onload = function () { back.className = "backdrop on"; frost.source(el, back, frost.detailsShade) }
        back.src = u
    }

    tmdb.details(item.kind, item.id).then(function (d) {
        if (!alive) return
        details = d
        setBackdrop(d.backdrop || item.backdrop)
        clearTimeout(storyLate)
        name.set("t", item.title, d.logo)
        metaLine(meta, item, d)
        tagline.textContent = d.tagline || ""
        plot.textContent = d.overview || item.overview
        plot.classList.remove("open")
        plot.scrollTop = 0
        const cast = d.cast.slice(0, 4).map(function (c) { return c.name }).join(", ")
        starring.textContent = cast ? tr("Starring %1", cast) : ""
        facts.textContent = factLine(d)
        story.className = "story on" + (story.className.indexOf(" on") < 0 && Date.now() - opened > 120 ? " fade" : "")
        storyShade.update()
        if (d.seasons && d.seasons.length) {
            buildSeasons(d.seasons)
            // the season of the episode up next
            const p = progress.get("show", item.id)
            const s = p && p.season !== undefined && d.seasons.some(function (x) { return x.number === p.season }) ? p.season : d.seasons[0].number
            loadSeason(s, p && p.episode ? p.episode - 1 : 0)
            findUp()
        }
        noGhosts()
        if (!isMovie && !seasonEls.length) go()
        more.fill(d.more)
        moreEl.style.display = d.more.length ? "" : "none"
        layout()
        place()
    }, function (e) {
        console.warn("details " + item.kind + " " + item.id + ": " + e)
        if (!alive) return
        clearTimeout(storyLate)
        name.set("t", item.title, null)
        plot.textContent = item.overview
        story.className = "story on fade"
        noGhosts()
        storyShade.update()
        // the show's next episode is known here from what was watched, if it was
        if (!isMovie) findUp(); else go()
        layout()
    })

    function factLine(d: tmdb.Details): string {
        const f: string[] = []
        if (d.network) f.push(d.network)
        if (d.nextAir && d.nextAir.airDate) f.push(tr("New episode %1", day(d.nextAir.airDate, false)))
        else if (d.status && d.status !== "Released" && d.status !== "Returning Series") f.push(tr(d.status))
        return f.join("  ·  ")
    }

    // ---- actions: play (or resume), start over, sources, library

    /** a show's episode to play: the one left off, the one after the last finished, else the first */
    let up: Next | null = null

    function findUp(): void {
        const first = details && details.seasons && details.seasons[0]
        nextOf(item.id, first ? first.number : undefined).then(function (n) {
            if (!alive) return
            up = n
            go()
            place()
        }, function () { if (alive) go() })
    }

    /** a button pressed before the show's episodes were known: a spinner in it, and it goes once they are */
    let waiting = ""
    function soon(id: string): void { waiting = id; place() }
    function go(): void {
        const act = shownActs.filter(function (a) { return a.id === waiting })[0]
        waiting = ""
        if (!act) return
        if (isMovie || up) act.run(); else app.toast(tr("Nothing came: is the TV online?"))
    }

    /** a show not started here yet: the trailer leads (the episodes below still play) */
    function trailerFirst(): boolean {
        if (isMovie || !details || !details.trailer) return false
        if (progress.get("show", item.id)) return false
        for (const k in progress.watched(item.id)) if (k) return false
        return true
    }

    function resumable(): boolean {
        if (isMovie) return progress.resumeAt("movie", item.id, undefined, undefined, 1e9) > 0
        return !!up && progress.resumeAt("show", item.id, up.season, up.episode, 1e9) > 0
    }

    function req(start?: number): PlayReq {
        const r: PlayReq = { item: details || item, imdb: details && details.imdb, start: start }
        if (!isMovie && up) { r.season = up.season; r.episode = up.episode; r.episodeTitle = up.title }
        return r
    }

    function episodeReq(e: tmdb.Episode, start?: number): PlayReq {
        return { item: details || item, imdb: details && details.imdb, season: e.season, episode: e.episode, episodeTitle: e.episodeTitle, start: start }
    }

    interface Act { id: string; icon(): string; label(): string; show(): boolean; run(): void }
    const actionDefs: Act[] = [
        { id: "play", icon: function () { return "play" }, show: function () { return true },
            label: function () {
                if (trailerFirst()) return tr("Play Trailer")
                if (isMovie) return resumable() ? tr("Resume") : tr("Play")
                return up ? (up.season === 1 && up.episode === 1 ? tr("Play") : tr("Continue")) + "  S" + up.season + " E" + up.episode : tr("Play")
            },
            run: function () {
                // the info page's own trailer player, embedded; back comes straight here
                if (trailerFirst() && details) {
                    // played to its end: the first episode follows
                    app.push(infoScreen(details, true, function () { app.pop(); if (up) app.play(req()) }), false)
                    return
                }
                if (isMovie || up) app.play(req()); else soon("play")
            } },
        { id: "restart", icon: function () { return "restart" }, show: resumable, label: function () { return tr("Start Over") },
            run: function () { app.play(req(0)) } },
        { id: "sources", icon: function () { return "list" }, show: function () { return true }, label: function () { return tr("Sources") },
            run: function () { if (isMovie || up) app.sources(req()); else soon("sources") } },
        { id: "library", icon: function () { return progress.inLibrary(item.kind, item.id) ? "check" : "plus" }, show: function () { return true },
            label: function () { return tr("Library") },
            run: function () { toggleLibrary(app, details || item, place) } },
        // more about it: the trailer, the whole story, the cast (ui/info.ts)
        { id: "info", icon: function () { return "info" }, show: function () { return !!details }, label: function () { return tr("Info") },
            run: function () { if (details) app.push(infoScreen(details), false) } },
    ]
    let shownActs: Act[] = []
    let buttonEls: HTMLElement[] = []
    function buildButtons(): void {
        const now = actionDefs.filter(function (a) { return a.show() })
        const same = now.length === shownActs.length && now.every(function (a, i) { return a === shownActs[i] })
        if (!same) {
            const was = shownActs[button]
            shownActs = now
            clear(buttons)
            buttonEls = now.map(function () { const b = h("div.gbutton"); buttons.appendChild(b); return b })
            button = Math.max(0, was ? now.indexOf(was) : 0)
        }
        for (let i = 0; i < shownActs.length; i++) {
            const b = buttonEls[i]
            // built again (and its glass drawn) only when its words or icon change: not on every key
            const sig = shownActs[i].icon() + "|" + shownActs[i].label()
            if (b.getAttribute("data-sig") !== sig) {
                b.setAttribute("data-sig", sig)
                clear(b)
                b.appendChild(icon(shownActs[i].icon(), 30))
                b.appendChild(h("span", { text: shownActs[i].label() }))
                frost.glass(b)
            }
            const cls = "gbutton" + (shownActs[i].id === "play" ? " main" : "") + (shownActs[i].id === waiting ? " wait" : "") + (part === "actions" && i === button ? " lit" : "")
            if (b.className !== cls) b.className = cls
        }
    }

    /** what's watched changed: the checks, the button, the lists */
    function again(): void {
        if (episodes.items.length) episodes.fill(episodes.items)
        if (more.items.length) more.fill(more.items)
        if (!isMovie && details) findUp()
        place()
    }

    function episodeOptions(e: tmdb.Episode): void {
        const seen = progress.watched(item.id)[e.season + ":" + e.episode]
        const entries: MenuEntry[] = [{ label: tr("Play"), run: function () { app.play(episodeReq(e)) } }]
        if (progress.resumeAt("show", item.id, e.season, e.episode, 1e9) > 0) {
            entries.push({ label: tr("Play from Beginning"), run: function () { app.play(episodeReq(e, 0)) } })
        }
        entries.push({ label: tr("Sources"), run: function () { app.sources(episodeReq(e)) } }, {
            label: seen ? tr("Mark as unwatched") : tr("Mark as watched"), run: function () {
                if (seen) progress.markUnwatched(details || item, e.season, e.episode)
                else {
                    progress.markWatched(details || item, e.season, e.episode)
                    trakt.addHistory({ kind: "show", tmdb: item.id, season: e.season, episode: e.episode })
                }
                again()
            },
        })
        app.menu("S" + e.season + " E" + e.episode + "  ·  " + (e.episodeTitle || tr("Episode %1", e.episode)), entries, undefined, episodes.box())
    }

    // ---- seasons and their episodes

    let seasonEls: HTMLElement[] = []
    function buildSeasons(list: NonNullable<tmdb.Details["seasons"]>): void {
        clear(seasonsEl)
        seasonEls = list.map(function (s) {
            const name = !s.name || /^Season \d+$/.test(s.name) ? tr("Season %1", s.number) : s.name
            const p = h("div.season", { text: name })
            seasonsEl.appendChild(p)
            return p
        })
        if (list.length > 1) append(seasonsEl, [padCap("rewind"), padCap("forward")])
        seasonsEl.style.display = ""
    }

    let seasonRequest = 0
    let slowSeason = 0
    /** a season's episodes; land: the card to rest on (-1: the last) */
    function loadSeason(n: number, land: number): void {
        // another season: the row fades and comes back in its place, no cards sliding across
        const swap = episodes.items.length > 0 && n !== seasonNo
        seasonNo = n
        const request = ++seasonRequest
        if (swap) episodesEl.style.opacity = "0"
        // a slow one: grey cards in its place, the focus comes back to the row with the episodes
        const held = part === "episodes"
        clearTimeout(slowSeason)
        if (swap) slowSeason = window.setTimeout(function () {
            episodes.skeleton(5)
            if (part === "episodes") { part = "seasons"; seasonAt = seasonIndex() }
            episodesEl.style.opacity = ""
            place()
        }, 420)
        tmdb.season(item.id, n).then(function (s) {
            if (!alive || request !== seasonRequest) return
            clearTimeout(slowSeason)
            if (held && part === "seasons") part = "episodes"
            episodes.at = land < 0 ? Math.max(0, s.episodes.length - 1) : land
            episodes.tail = nextSeason(n) ? h("div.card.wide.next", null, h("div.art", null, icon("chevronright", 34), h("div", { text: tr("Next Season") }))) : null
            episodes.fill(s.episodes)
            episodesEl.style.display = s.episodes.length ? "" : "none"
            if (!s.episodes.length && part === "episodes") part = "seasons"
            const track = episodes.track
            if (swap) track.style.transition = track.style.webkitTransition = "none"
            layout()
            place()
            if (swap) {
                void track.offsetWidth
                track.style.transition = track.style.webkitTransition = ""
                episodesEl.style.opacity = ""
            }
        }, function (e) { clearTimeout(slowSeason); episodesEl.style.opacity = ""; console.warn("season " + n + ": " + e) })
        place()
    }

    /** the season after n, if the show has one */
    function nextSeason(n: number): { number: number } | undefined {
        const list = (details && details.seasons) || []
        for (let i = 0; i < list.length; i++) if (list[i].number === n) return list[i + 1]
        return undefined
    }

    function seasonIndex(): number {
        const list = (details && details.seasons) || []
        for (let i = 0; i < list.length; i++) if (list[i].number === seasonNo) return i
        return 0
    }

    // ---- layout: shows put the story where the episode row still fits under it

    function layout(): void {
        const shows = !isMovie && episodesEl.style.display !== "none"
        // the story gets the lines that fit above the episodes: one more would push the row down for that story only
        let lines = 7
        if (shows) {
            const rest = info.offsetHeight - plot.offsetHeight
            lines = Math.max(2, Math.min(7, Math.floor((1080 - edge - underInfo - 60 - rest) / plotLine)))
        }
        ;(plot.style as any).webkitLineClamp = plot.classList.contains("open") ? "" : String(lines)
        const top = !shows ? Math.round(1080 * 0.2) : Math.max(60, 1080 - edge - (info.offsetHeight + underInfo))
        spacer.style.height = top + "px"
    }

    function place(): void {
        buildButtons()
        const list = (details && details.seasons) || []
        for (let i = 0; i < seasonEls.length; i++) {
            seasonEls[i].className = "season" + (list[i].number === seasonNo ? " sel" : "") + (part === "seasons" && i === seasonAt ? " lit" : "")
        }
        episodes.place(part === "episodes", true)
        // the story box tells the lit episode's own (the show's when it has none), once the keys rest:
        // running along the row doesn't redraw it (and its shade) per step
        clearTimeout(storyLater)
        storyLater = setTimeout(function () {
            if (!alive) return
            const ep = part === "episodes" ? episodes.current() : null
            const story = (ep && ep.overview) || (details && details.overview) || item.overview || ""
            if (details && plot.textContent !== story) { plot.textContent = story; plot.classList.remove("open"); plot.scrollTop = 0; layout(); storyShade.update() }
        }, 160)
        more.place(part === "more", part !== "actions" || isMovie)
        const y = part === "more" ? Math.max(0, moreEl.offsetTop - 1080 * 0.3) : 0
        body.style.transform = body.style.webkitTransform = "translate3d(0," + (-y) + "px,0)"
        // the buttons' glass shows what's behind them once they're still
        if (y !== bodyY) { bodyY = y; setTimeout(frost.refresh, 340) }
    }
    let bodyY = 0
    let storyLater = 0

    // ---- keys

    function order(): Part[] {
        const p: Part[] = ["actions"]
        if (seasonEls.length) p.push("seasons")
        if (episodes.items.length) p.push("episodes")
        if (more.items.length) p.push("more")
        return p
    }

    function action(a: Action): boolean {
        const parts = order()
        const at = parts.indexOf(part)
        if (a === "up" || a === "down") {
            const n = at + (a === "up" ? -1 : 1)
            if (n < 0 || n >= parts.length) return true
            part = parts[n]
            if (part === "seasons") seasonAt = seasonIndex()
        } else if (a === "left" || a === "right") {
            const dir = a === "left" ? -1 : 1
            if (part === "actions") button = Math.max(0, Math.min(buttonEls.length - 1, button + dir))
            else if (part === "seasons") seasonAt = Math.max(0, Math.min(seasonEls.length - 1, seasonAt + dir))
            else if (part === "episodes" && !step(episodes, dir)) {
                // past the row's end: the next (or last) season
                const list = (details && details.seasons) || []
                const s = list[seasonIndex() + dir]
                if (s) loadSeason(s.number, dir < 0 ? -1 : 0)
            } else if (part === "more") step(more, dir)
        } else if (a === "rewind" || a === "forward") {
            const list = (details && details.seasons) || []
            seasonAt = Math.max(0, Math.min(list.length - 1, seasonIndex() + (a === "rewind" ? -1 : 1)))
            if (!list[seasonAt] || list[seasonAt].number === seasonNo) return true
            loadSeason(list[seasonAt].number, 0)
        } else if (a === "pageup" || a === "pagedown") {
            if (part === "episodes") step(episodes, a === "pageup" ? -4 : 4, true)
            else if (part === "more") step(more, a === "pageup" ? -5 : 5, true)
        } else if (a === "playpause" || a === "play") {
            const e = part === "episodes" ? episodes.current() : null
            const it = part === "more" ? more.current() : null
            if (e) app.play(episodeReq(e)); else if (it) playNext(app, it); else if (shownActs[0]) shownActs[0].run()
            return true
        } else if (a === "menu") {
            if (part === "episodes") { const e = episodes.current(); if (e) episodeOptions(e) }
            else if (part === "more") { const it = more.current(); if (it) titleMenu(app, it, more.box(), "", again) }
            else titleMenu(app, details || item, undefined, "", again)
            return true
        } else if (a === "ok") {
            if (part === "actions") {
                const act = shownActs[button]
                if (act) act.run()
            } else if (part === "episodes") {
                const e = episodes.current()
                if (e) app.play(episodeReq(e))
                return true
            } else if (part === "seasons") {
                const list = (details && details.seasons) || []
                if (list[seasonAt] && list[seasonAt].number !== seasonNo) loadSeason(list[seasonAt].number, 0)
            } else if (part === "more") {
                const it = more.current()
                if (it) app.open(it)
                return true
            }
        } else if (a === "back" && part !== "actions") {
            // back first goes up to the buttons, then out
            part = "actions"
        } else {
            return false
        }
        place()
        return true
    }

    /** the browser version: a button, a season, an episode (plays it), a title below (opens it); right click: options */
    function point(t: HTMLElement, how: "click" | "menu"): boolean | "back" {
        if (oback.contains(t)) return "back"
        let i = indexIn(t, buttonEls)
        if (i >= 0) { part = "actions"; button = i; place(); return action(how === "menu" ? "menu" : "ok") }
        i = indexIn(t, seasonEls)
        if (i >= 0) { part = "seasons"; seasonAt = i; place(); return action("ok") }
        i = indexIn(t, episodes.cards)
        if (i >= 0) { part = "episodes"; episodes.at = i; place(); return action(how === "menu" ? "menu" : "ok") }
        if (episodes.tail && episodes.tail.contains(t)) {
            const s = nextSeason(seasonNo)
            if (s) { part = "episodes"; loadSeason(s.number, 0) }
            return true
        }
        i = indexIn(t, more.cards)
        if (i >= 0) { part = "more"; more.at = i; place(); return action(how === "menu" ? "menu" : "ok") }
        return false
    }

    place()
    // where things go is measured once it's on the page
    nextFrame(function () { if (alive) { layout(); storyShade.update() } })
    return {
        el,
        action,
        point,
        shown(): void {
            storyShade.update()
            // back from the player: what's watched and where to go on
            again()
        },
        closed(): void { alive = false; clearTimeout(slowSeason) },
    }
}
