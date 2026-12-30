// settings (qml Settings): the sections on the left with a search over all of them, the open one's lines on the right
import * as look from "./look"
import * as theme from "./theme"
import { themes } from "../data/themes"
import { indexIn } from "./pointer"
import { h } from "./dom"
import { icon } from "./icons"
import { pad } from "./hints"
import { buttonOf, wordOf, Family } from "../pads"
import { tr, trn, language } from "../i18n"
import { Action } from "../keys"
import { platform } from "../platform"
import { inputScreen } from "./input"
import { askPrompt } from "./exitprompt"
import { App, Page, Screen, MenuEntry } from "./app"
import { Cell, Row, header, note, rowsView } from "./list"
import { profileName } from "./profiles"
import * as settings from "../data/settings"
import * as sources from "../data/sources"
import * as engine from "../data/engine"
import * as speed from "../data/speed"
import * as profiles from "../data/profiles"
import * as extensions from "../data/extensions"
import * as library from "../data/library"
import { addByLink } from "./addsource"
import { libraryRows } from "./library"
import { whatsNewScreen } from "./whatsnew"
import * as store from "../data/store"
import * as trakt from "../data/trakt"
import { languages, LangLine, Loose } from "./languages"
import * as updates from "../data/updates"

declare const __VERSION__: string

/** subtitle sizes in percent (core playback.rs SUB_SIZES) */
export const SUB_SIZES = [80, 100, 125, 150]
export function sizeName(n: number): string {
    return n <= 80 ? tr("Small") : n <= 100 ? tr("Normal") : n <= 125 ? tr("Large") : tr("Larger")
}

export function qualityName(r: number): string { return r >= 2160 ? "4K" : r + "p" }

const none = function (): string { return "" }
const goes = function (): string { return "›" }

/** one of a few, in the middle of the screen (qml Choices) */
function choose(app: App, title: string, options: { label: string; on: boolean; run(): void }[]): void {
    app.menu(title, options.map(function (o): MenuEntry { return { label: o.label, icon: o.on ? "check" : undefined, run: o.run } }))
}

// what github said this run: undefined while it's asked
let latestSeen: string | null | undefined
// the speed check running: mbit/s so far (-1: not yet)
let checking: number | null = null

interface Section { id: string; label: string; icon: string; rows(): Row[] }

/** again: the lines are drawn again when something they wait for came */
function sections(app: App, again: () => void): Section[] {
    const loose: Loose = {}
    function languageRows(subs: boolean): Row[] {
        const l = languages(app, subs, loose, again)
        const row = function (x: LangLine): Row {
            return { label: x.name, value: none, on: x.n > 0, badge: x.n ? String(x.n) : "", id: x.code, ok: x.tick, drag: x.drag, menu: x.menu }
        }
        return (l.chosen.length ? [header(l.head)] : []).concat(l.chosen.map(row), l.rest.length ? [header(l.more)] : [], l.rest.map(row))
    }

    function pattern(key: "preferred" | "hidden", label: string, title: string, empty: string): Row {
        const l = settings.all()[key]
        return {
            label: label, value: goes, hint: l.length ? l.join(", ") : empty,
            ok: function () {
                app.push(inputScreen(title, tr("Commas between them. Words match whole words in any case; /…/ is a regular expression. Empty clears it"),
                    l.join(", "), function (v) {
                        // a regex may hold commas: /a,b/ stays one
                        const out = (v.match(/\s*\/[^/]+\/\s*|[^,]+/g) || []).map(function (x) { return x.trim() }).filter(function (x) { return !!x })
                        settings.put(key, out)
                        app.toast(tr("Saved"))
                    }, app.pop), false)
            },
        }
    }

    function toggle(key: "fastIntro" | "notesAuto", label: string, hint?: string): Row {
        const on = settings.all()[key]
        return { label: label, hint: hint, value: none, on: on, ok: function () { settings.put(key, !on) } }
    }

    function sourceRows(): Row[] {
        const s = settings.all()
        const rows: Row[] = engine.onTv() ? [header(tr("On this TV"))].concat(libraryRows(app, again)) : []
        rows.push(header(tr("Addons and extensions")), {
            label: tr("Add an addon or extension by link"), sym: "globe", mark: "plus", value: function () { return "+" },
            hint: tr("Its web address: a Stremio addon (…/manifest.json) or a Noonix TV extension"),
            ok: function () { addByLink(app, again) },
        })
        const mine = addonRows(app)
        if (mine.length) rows.push(header(tr("Your addons and extensions")))
        return rows.concat(mine, [
            header(tr("Torrents")),
            { label: tr("Allow torrents"), sym: "arrowdown", value: none, on: !!s.torrents,
                hint: tr("Download only, at your own risk. While it's off, torrent sources stay hidden"),
                ok: function () {
                    if (s.torrents) { settings.put("torrents", false); return }
                    app.push(askPrompt(tr("Allow torrents?"), torrentLines(), tr("Allow Torrents"), tr("Not Now"), function () {
                        settings.put("torrents", true)
                        app.pop()
                        if (!engine.base()) app.toast(tr("Torrent sources need a streaming server"))
                    }, app.pop, "warning"), true)
                } },
            { label: tr("Streaming server"), sym: "tv", value: function () { return s.server ? s.server.replace(/^https?:\/\//, "") : engine.onTv() ? tr("This TV") : tr("None") },
                hint: engine.onTv() ? tr("Torrents play on this TV. Or set a computer on your network: Stremio Service or Noonix TV")
                    : tr("Plays torrent sources: Stremio Service or Noonix TV running on a computer on your network"),
                ok: function () { app.push(serverScreen(app), false) } },
            header(tr("Release patterns")),
            pattern("preferred", tr("Prefer"), tr("Preferred release patterns"), tr("None. Words in a release name you like, best first, like REMUX or a language tag")),
            pattern("hidden", tr("Hide"), tr("Hidden release patterns"), tr("None. Releases with these words never show")),
        ])
    }

    function qualityRows(): Row[] {
        const l = speed.last(), max = sources.maxResolution(), fits = l ? speed.fits(l.mbps) : max
        const about: { [q: string]: string } = { "2160": tr("4K and HDR, without the biggest untouched copies"), "1080": tr("1080p at full quality"), "720": tr("Smaller files. Smooth even on slow internet") }
        const line = function (q: settings.Quality, label: string, hint: string): Row {
            return { label: label, hint: hint, value: none, on: look.quality() === q, ok: function () { settings.put("quality", q); sources.capForNow(Infinity) } }
        }
        const level = function (q: "2160" | "1080" | "720"): Row {
            const r = parseInt(q, 10)
            return line(q, qualityName(r), about[q] + (l && r > fits ? "  ·  " + tr("May stutter on this connection") : ""))
        }
        return [
            header(tr("Picture quality")),
            line("auto", tr("Recommended"), l ? tr("%1 here, from the last speed check", qualityName(Math.min(max, fits))) : tr("%1 here", qualityName(max))),
            ...(look.lowMemory ? [] : [level("2160")]), level("1080"), level("720"),
            { label: tr("Speed check"), value: function () { return checking === null ? tr("Run") : checking < 0 ? tr("Checking…") : tr("%1 Mbit/s…", String(checking)) },
                hint: l ? tr("%1 Mbit/s: up to %2", String(l.mbps), qualityName(fits)) : tr("Not measured yet: the recommendation is a guess"),
                ok: function () {
                    if (checking !== null) return
                    checking = -1
                    const over = function (say: string): void { checking = null; again(); app.toast(say) }
                    speed.run(function (m) { checking = m; again() }).then(function (r) {
                        over(tr("%1 Mbit/s: up to %2", String(r.mbps), qualityName(speed.fits(r.mbps))))
                    }, function () { over(tr("Couldn't reach the speed test")) })
                } },
        ]
    }

    function accountRows(): Row[] {
        const u = trakt.user(), me = profileName(profiles.current()), own = settings.secret("tmdbApiKey")
        const rows: Row[] = [{
            label: "Trakt", value: function () { return u ? tr("Sign out") : trakt.available() ? tr("Sign in") : tr("Not set up") },
            hint: u ? tr("%1 is signed in: Up Next and watch history stay in sync", u) : tr("Up Next and watch history for %1", me),
            ok: function () {
                if (u) { trakt.signOut(); app.toast(tr("Signed out of Trakt")) }
                else if (trakt.available()) app.push(traktScreen(app), false)
                else app.toast(tr("This build has no Trakt app"))
            },
        }, {
            label: tr("Your own TMDB key"), value: function () { return own ? tr("Change") : tr("Add") },
            hint: own ? own.slice(0, 4) + "…" : tr("Optional: Noonix TV's own key is built in"),
            ok: function () {
                app.push(inputScreen(tr("TMDB API key"), tr("themoviedb.org › Settings › API › API Key (the short one)") + "\n" + tr("Empty: the built-in key"), own, function (v) {
                    settings.setSecret("tmdbApiKey", v)
                    app.toast(v ? tr("Key saved") : tr("Built-in key"))
                }, app.pop), false)
            },
        }]
        // a debrid key an extension of yours asks for
        const keys = extensions.debrids.filter(function (d) { return !!extensions.key(d.id) })
        if (keys.length) rows.push(header(tr("Debrid services")))
        keys.forEach(function (d) {
            rows.push({ label: d.name, sym: "key", value: function () { return tr("Change") }, hint: extensions.key(d.id).slice(0, 4) + "…", ok: function () {
                app.push(inputScreen(tr("Your %1 key", d.name), d.where, extensions.key(d.id), function (v) { extensions.setKey(d.id, v) }, app.pop, true), false)
            } })
        })
        return rows
    }

    function profileRows(): Row[] {
        const cur = profiles.current(), many = profiles.list().length > 1
        const rows: Row[] = profiles.list().map(function (p): Row {
            return { label: profileName(p), hint: p.id === cur.id ? tr("Watching now") : undefined, value: goes, ok: function () { profileMenu(app, p) } }
        })
        const auto = !settings.all().askProfile
        rows.push({ label: tr("Add profile"), value: function () { return "+" }, ok: function () {
            app.push(inputScreen(tr("Add a profile"), tr("A name"), "", function (v) {
                if (v) { profiles.add(v); app.toast(tr("Added %1", v)) }
            }, app.pop), false)
        } })
        if (many) rows.push({ label: tr("Auto sign in"), value: none, on: auto,
            ok: function () { settings.put("askProfile", auto) } })
        rows.push(header(tr("Watch history")), {
            label: tr("Clear watch history"), hint: tr("Everything %1 watched on this TV. Trakt keeps its own", profileName(cur)), value: function () { return tr("Clear") },
            ok: function () {
                app.push(askPrompt(tr("Clear watch history?"), [tr("Everything %1 watched on this TV. Trakt keeps its own", profileName(cur))], tr("Clear"), tr("Cancel"), function () {
                    app.pop()
                    store.remove(profiles.key("progress")); store.remove(profiles.key("watched")); store.remove(profiles.key("dismissed"))
                    app.toast(tr("Watch history cleared"))
                }, app.pop, "trash"), true)
            },
        })
        return rows
    }

    function lookRows(): Row[] {
        const cells = themes.map(function (t): Cell {
            return { label: theme.name(t), on: t === theme.now, ring: t.accent, el: function () { return theme.miniHome(t, 216, 134) }, run: function () { theme.pick(t.id) } }
        })
        const rows: Row[] = [header(tr("Theme"))]
        for (let i = 0; i < cells.length; i += 5) {
            const five = cells.slice(i, i + 5)
            rows.push({ label: tr("Theme") + " " + five.map(function (c) { return c.label }).join(" "), value: none, ok: none, cells: five })
        }
        const off = settings.all().turnsOff
        return rows.concat(header(tr("Home")), {
            label: tr("Dynamic suggestion tiles"), hint: tr("Home, Movies and Shows go through titles at the top by themselves. Off: only the one you're on"),
            value: none, on: !off, ok: function () { settings.put("turnsOff", !off) },
        })
    }

    function subtitleRows(): Row[] {
        const size = settings.all().subSize
        const first: Row[] = [
            { label: tr("Subtitle size"), value: function () { return sizeName(size) }, hint: tr("For every video; the player's subtitles menu changes it for one title"),
                ok: function () { choose(app, tr("Subtitle size"), SUB_SIZES.map(function (n) { return { label: sizeName(n), on: n === size, run: function () { settings.put("subSize", n) } } })) } },
        ]
        return first.concat(languageRows(true))
    }

    function playbackRows(): Row[] {
        const s = settings.all()
        const skip = function (n: number, full: boolean): string {
            return n <= 0 ? tr("Until the part ends") : !full ? tr("%1 s", n) : n === 10 ? tr("%1 seconds (default)", n) : tr("%1 seconds", n)
        }
        const n = s.nextSecs
        return [
            { label: tr("Skip buttons"), value: function () { return skip(s.skipSecs, false) }, hint: tr("How long Skip Intro and Skip Recap stay up if you don't press them"),
                ok: function () { choose(app, tr("Skip buttons"), [5, 10, 15, 30, 0].map(function (x) { return { label: skip(x, true), on: x === s.skipSecs, run: function () { settings.put("skipSecs", x) } } })) } },
            // a pointer's click on a slider: a step on, round to the start
            { label: tr("Next episode"), value: function () { return n === 0 ? tr("When the credits start") : n < 0 ? tr("%1 s before", -n) : tr("%1 s after", n) },
                hint: tr("When Next Episode shows up, counted from the start of the credits"),
                slide: { num: function () { return settings.all().nextSecs }, lo: -60, hi: 60, by: 5, set: function (v: number) { settings.put("nextSecs", v) } },
                ok: function () { settings.put("nextSecs", n >= 60 ? -60 : n + 5) } },
            { label: tr("Next episode without marked credits"), value: function () { return tr("%1 s before the end", s.nextEndSecs) },
                hint: tr("When Next Episode shows up if nobody marked where the credits start"),
                slide: { num: function () { return settings.all().nextEndSecs }, lo: 10, hi: 180, by: 5, set: function (v: number) { settings.put("nextEndSecs", v) } },
                ok: function () { settings.put("nextEndSecs", s.nextEndSecs >= 180 ? 10 : s.nextEndSecs + 5) } },
        ]
    }

    function controlRows(): Row[] {
        const f = pad()
        return f ? padRows(f).concat(keyRows()) : keyRows()
    }

    function padRows(f: Family): Row[] {
        const b = function (...a: Action[]): string { return a.map(function (x) { return wordOf(f, buttonOf(f, x)) }).join("  ·  ") }
        return [
            header(tr("Controller")),
            note(tr("Moving around"), tr("The d-pad or the left stick"), "← ↑ ↓ →"),
            note(tr("Select"), "", b("ok")), note(tr("Back"), "", b("back")),
            note(tr("Options"), tr("On a title, an episode or a source"), b("menu")),
            note(tr("Play / Pause"), tr("On a title it starts playing"), b("playpause")),
            note(tr("Previous or next tab, or season"), tr("While playing: back or forward 30 seconds"), b("rewind", "forward")),
            note(tr("Jump through a list"), "", b("pageup", "pagedown")),
            note(tr("While typing"), tr("Backspace and space"), b("playpause", "menu")),
        ]
    }

    function keyRows(): Row[] {
        if (platform.os === "browser") return (pad() ? [header(tr("Keyboard"))] : []).concat([
            note(tr("Moving around"), tr("The arrow keys"), "← ↑ ↓ →"),
            note(tr("Select"), "", "Enter"), note(tr("Options"), tr("On a title, an episode or a source"), "M"), note(tr("Back"), "", "Esc"),
            note(tr("Play / Pause"), "", tr("Space")),
            note(tr("Mouse"), tr("Click to select, right click for options, the wheel scrolls")),
        ])
        return [
            header(tr("Remote")),
            note(tr("Moving around"), "", "← ↑ ↓ →"),
            note(tr("Select"), "", "OK"),
            note(tr("Options"), tr("On a title, an episode or a source"), tr("Hold OK")),
            note(tr("Undo"), tr("While a note with Undo is up"), tr("Hold OK")),
            note(tr("Back"), "", tr("Back")),
            note(tr("Leave Noonix TV"), "", tr("Hold Back")),
            header(tr("While playing")),
            note(tr("Play / Pause"), "", "OK"),
            note(tr("Back or forward 10 seconds"), "", "← →"),
            note(tr("The remote's own play, pause and skip keys"), tr("They work too")),
        ].concat(platform.os === "webos" ? [note(tr("Magic Remote"), tr("Point to move, click to select, the wheel scrolls"))] : [])
    }

    function systemRows(): Row[] {
        const s = settings.all(), auto = tr("Automatic (%1)", platform.lowMemoryDefault ? tr("On") : tr("Off"))
        const modes: { [k: string]: string } = { auto: auto, on: tr("On"), off: tr("Off") }
        return [
            { label: tr("Language"), value: function () { return language() === "sr" ? "Srpski" : "English" },
                ok: function () { settings.put("language", s.language === "sr" ? "en" : "sr"); location.reload() } },
            toggle("fastIntro", tr("Fast intro"), tr("Opens without the launch animation")),
            { label: tr("Low memory mode"), value: function () { return modes[s.lowMode] }, hint: tr("For older TVs: no blur, lighter artwork, shorter animations and sources up to 1080p. Off looks better, on moves faster"),
                ok: function () {
                    choose(app, tr("Low memory mode"), (["auto", "on", "off"] as settings.LowMode[]).map(function (m) {
                        return { label: modes[m], on: m === s.lowMode, run: function () { if (m !== s.lowMode) { settings.put("lowMode", m); location.reload() } } }
                    }))
                } },
            { label: tr("Clear cache"), value: function () { return tr("Clear") }, hint: tr("Lists and artwork are fetched again"),
                ok: function () { store.evict(1); app.toast(tr("Cache cleared")) } },
        ]
    }

    function aboutRows(): Row[] {
        const newer = latestSeen && updates.newer(latestSeen, __VERSION__) ? latestSeen : ""
        return [
            { label: "Noonix TV", brand: true, inert: true, value: function () { return tr("Version %1", __VERSION__) + "  ·  " + platform.label + "  ·  Chromium " + platform.chrome },
                hint: tr("Created by %1", "aleksa.sh"), ok: none },
            note(tr("Updates"), newer ? tr("Install it from github.com/dzeliks/noonix-tv › Releases") : tr("Looks for a new version once a day"),
                latestSeen === undefined ? tr("Checking…") : newer ? tr("%1 is out", newer) : latestSeen ? tr("Up to date") : ""),
            { label: tr("What's new"), value: goes, hint: tr("The release notes for %1", __VERSION__), ok: function () { app.push(whatsNewScreen(app), false) } },
            toggle("notesAuto", tr("Show what's new after an update")),
            { label: tr("Run setup again"), value: goes, hint: tr("Language, profiles, Trakt, sources, picture quality, subtitles"),
                ok: function () { store.remove("setup"); store.remove("setupStep"); location.reload() } },
            note(tr("License"), tr("Free software under the GNU GPL 3.0 or later. Source: github.com/dzeliks/noonix-tv")),
            note(tr("Terms"), tr("A player for your own videos and the sources you add; you answer for what you watch. github.com/dzeliks/noonix-tv › TERMS.md")),
            header(tr("Credits")),
            // tmdb's terms: their logo and this exact notice
            { label: "TMDB", img: "icons/tmdb.svg", inert: true, value: none, ok: none,
                hint: tr("This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.") },
            note("Trakt", tr("Up Next, watch history and scrobbling through the Trakt API. Not affiliated with Trakt.")),
            note("OpenSubtitles.com", tr("Extra subtitles")),
            note("IntroDB", tr("Intro, recap and credits times")),
            note(tr("Stremio addons"), tr("Noonix TV ships no sources: videos come from your library and the addons and extensions you add")),
            note("torrent-stream", tr("Torrents on this TV (MIT and ISC licenses: engine/NOTICES.txt in the app)")),
            note("Inter", tr("Font by Rasmus Andersson (SIL Open Font License)")),
        ]
    }

    return [
        { id: "sources", label: tr("Sources"), icon: "puzzle", rows: sourceRows },
        { id: "quality", label: tr("Quality"), icon: "tv", rows: qualityRows },
        { id: "accounts", label: tr("Accounts"), icon: "key", rows: accountRows },
        { id: "profiles", label: tr("Profiles"), icon: "person", rows: profileRows },
        { id: "look", label: tr("Appearance"), icon: "palette", rows: lookRows },
        { id: "audio", label: tr("Audio"), icon: "audio", rows: function () { return languageRows(false) } },
        { id: "subtitles", label: tr("Subtitles"), icon: "subtitles", rows: subtitleRows },
        { id: "playback", label: tr("Playback"), icon: "playcircle", rows: playbackRows },
        { id: "controls", label: tr("Controls"), icon: "pad", rows: controlRows },
        { id: "system", label: tr("System"), icon: "settings", rows: systemRows },
        { id: "about", label: tr("About"), icon: "info", rows: aboutRows },
    ]
}

/** any case, no accents needed (qml fold) */
export function fold(t: string): string {
    const s = t.toLowerCase()
    return (s.normalize ? s.normalize("NFD").replace(/[\u0300-\u036f]/g, "") : s).replace(/đ/g, "dj")
}

/** the lines whose words hold all the typed ones, under their section's name */
export function findRows(all: { label: string; rows(): Row[] }[], query: string): Row[] {
    const words = fold(query).split(/\s+/).filter(function (w) { return !!w })
    if (!words.length) return [header(tr("Find a setting by its name or what it does"))]
    let out: Row[] = []
    all.forEach(function (s) {
        const hits = s.rows().filter(function (r) {
            if (r.header) return false
            const hay = fold([s.label, r.label, r.hint || "", r.value()].join(" "))
            return words.every(function (w) { return hay.indexOf(w) >= 0 })
        })
        if (hits.length) out = out.concat(header(s.label), hits)
    })
    return out.length ? out : [note(tr("Nothing matches"), tr("Try another word, or fewer of them"))]
}

const pageTop = 200
// a section's button and the gap after it; the search field over them
const menuStep = 92
const menuTop = 78

export function settingsPage(app: App): Page {
    let alive = true
    // the sections' line the focus is on (-1: the search field), the open section
    let at = 0
    let open = 0
    let query = ""
    let zone: "menu" | "page" = "menu"
    let focused = false
    let later = 0

    const all = sections(app, function () { if (alive) view.redraw() })
    const view = rowsView(function () { return open < 0 ? findRows(all, query) : all[open].rows() }, 1080 - pageTop)
    const word = h("span.text")
    const field = h("div.field.find", null, icon("search", 26), word)
    const items = all.map(function (s) { return h("div.sitem", null, icon(s.icon, 30), h("span", { text: s.label }), h("span.go", { text: "›" })) })
    const track = h("div.strack", null, ...items)
    const menu = h("div.smenu", null, h("div.sbox", null, track), field)
    const el = h("div.settingspage.wall", null, menu, h("div.spage", null, view.el))

    function draw(): void {
        const inMenu = focused && zone === "menu"
        for (let i = 0; i < items.length; i++) {
            const c = "sitem" + (i === at ? inMenu ? " sel lit" : " sel" : "")
            if (items[i].className !== c) items[i].className = c
        }
        const m = "smenu" + (inMenu || !focused ? "" : " away")
        if (menu.className !== m) menu.className = m
        const f = "field find" + (query ? "" : " placeholder") + (inMenu && at < 0 ? " lit" : "")
        if (field.className !== f) field.className = f
        const w = query || tr("Search settings")
        if (word.textContent !== w) word.textContent = w
        // the last ones come up as the focus nears them
        const y = Math.ceil(Math.max(0, (at + 1) * menuStep + 60 - (1080 - pageTop - menuTop)) / menuStep) * menuStep
        const t = "translate3d(0," + -y + "px,0)"
        if (track.style.webkitTransform !== t) track.style.transform = track.style.webkitTransform = t
        view.focus(focused && zone === "page")
    }

    function show(i: number): void {
        clearTimeout(later)
        if (open === i && i >= 0) return
        open = i
        view.top()
    }

    function type(): void {
        app.push(inputScreen(tr("Search settings"), tr("Find a setting by its name or what it does"), query, function (v) { find(v) }, app.pop), false)
    }

    function find(v: string): void {
        query = v
        at = v ? -1 : 0
        open = -2
        show(v ? -1 : 0)
        const first = v ? view.rows().map(function (r) { return !r.header && !r.inert }).indexOf(true) : -1
        zone = first >= 0 ? "page" : "menu"
        if (first >= 0) view.to(first)
        draw()
    }

    function action(a: Action): boolean {
        if (zone === "page") {
            if (a === "up") { if (!view.move(-1)) { if (open < 0) { zone = "menu"; draw(); return true } return false } }
            else if (a === "down") view.move(1)
            else if (a === "left") { if (!view.slide(-1)) zone = "menu" }
            else if (a === "right") view.slide(1)
            else if (a === "ok") view.ok()
            else if (a === "menu") view.menu()
            else if (a === "pageup" || a === "pagedown") view.jump(a === "pageup" ? -1 : 1)
            else if (a === "back") zone = "menu"
            draw()
            return true
        }
        if (a === "up") {
            if (at < 0) return false
            at--
        } else if (a === "down") { if (at < items.length - 1) at++ }
        else if (a === "right" || a === "ok") {
            if (at < 0 && a === "ok") { type(); return true }
            if (at >= 0) show(at)
            if (view.rows().some(function (r) { return !r.header })) zone = "page"
        } else if (a === "back") {
            // what's searched for goes first
            if (!query) return false
            find("")
        } else return true
        draw()
        // the page follows once the focus rests: running down the sections doesn't build each one
        clearTimeout(later)
        if (zone === "menu" && at >= 0 && at !== open) later = window.setTimeout(function () { query = ""; show(at); draw() }, 140)
        return true
    }

    view.redraw()
    draw()
    if (latestSeen === undefined) updates.latest().then(function (v) { latestSeen = v; if (alive) view.redraw() })
    const off = library.onChange(function () { if (alive) view.redraw() })
    return {
        el, action,
        point(t: HTMLElement, how: "click" | "menu"): boolean {
            focused = true
            if (how === "menu" && view.menu(t)) { zone = "page"; draw(); return true }
            if (field.contains(t)) { zone = "menu"; at = -1; draw(); type(); return true }
            const i = indexIn(t, items)
            if (i >= 0) { zone = "menu"; at = i; query = ""; show(i); draw(); return true }
            if (!view.point(t)) return false
            zone = "page"
            return true
        },
        enter(): boolean { focused = true; zone = "menu"; draw(); return true },
        leave(): void { focused = false; draw() },
        shown(): void { view.redraw(); draw() },
        closed(): void { alive = false; clearTimeout(later); off() },
    }
}

/** what allowing torrents means (qml SourcesHelp's words) */
function torrentLines(): string[] {
    return [
        tr("A source of yours can answer with torrents: the video comes straight from other people who have it. Noonix TV only downloads, it never shares pieces back, and deletes the file when you stop."),
        tr("It can be slower to start, and videos few people have may not play. Others in the swarm can see your IP address."),
    ].concat(engine.onTv() && !settings.all().server ? [
        tr("On this TV they play through a small engine inside Noonix TV: it only downloads, keeps the video in the TV's memory and saves nothing. The TV's IP address is the one others see."),
    ] : [], [
        tr("Downloading videos you have no right to is illegal in many countries. Use it at your own risk, and only for what you're allowed to watch."),
    ])
}

/** the streaming server's address, checked before it's kept */
function serverScreen(app: App): Screen {
    const empty = engine.onTv() ? tr("Its address, e.g. 192.168.1.20 (port 11470 unless you type one). Empty: this TV")
        : tr("Its address, e.g. 192.168.1.20 (port 11470 unless you type one). Empty: none")
    return inputScreen(tr("Streaming server"), empty,
        settings.all().server.replace(/^http:\/\//, "").replace(/:11470$/, ""), function (v) {
            const url = settings.serverUrl(v)
            if (!url) {
                settings.put("server", "")
                app.toast(engine.onTv() ? tr("Torrents play on this TV") : tr("Torrent sources are off"))
                return
            }
            app.toast(tr("Checking %1… If it's Noonix TV, allow this TV there", url.replace(/^https?:\/\//, "")))
            sources.checkServer(url).then(function () {
                settings.put("server", url)
                app.toast(tr("Streaming server saved: torrent sources play through it"))
            }, function (e: { status?: number }) {
                app.toast(e && e.status === 403 ? tr("The computer didn't allow this TV. Turn its Stream torrents to TVs off and on to ask again")
                    : tr("No streaming server answered at %1", url.replace(/^https?:\/\//, "")))
            })
        }, app.pop)
}

function profileMenu(app: App, p: profiles.Profile): void {
    const cur = profiles.current()
    const entries: MenuEntry[] = []
    if (p.id !== cur.id) entries.push({ label: tr("Switch to %1", profileName(p)), run: function () { profiles.use(p.id); location.reload() } })
    entries.push({ label: tr("Rename"), run: function () {
        app.push(inputScreen(tr("Rename"), profileName(p), p.name, function (v) { profiles.rename(p.id, v) }, app.pop), false)
    } })
    if (profiles.list().length > 1) entries.push({ label: tr("Remove"), run: function () {
        app.push(askPrompt(tr("Remove %1 and what it watched?", profileName(p)), [], tr("Remove"), tr("Cancel"), function () {
            app.pop()
            profiles.remove(p.id)
            if (cur.id === p.id) location.reload()
        }, app.pop), true)
    } })
    app.menu(profileName(p), entries)
}

function addonRows(app: App): Row[] {
    const rows: Row[] = []
    // an extension: one line for all it added
    extensions.list().forEach(function (e) {
        rows.push({
            label: e.name, sym: "puzzle", mark: e.on ? "on" : "", dim: !e.on, value: function () { return e.on ? "›" : tr("Off") },
            hint: [tr("Extension"), trn("%n addon(s)", e.added.length), e.version, e.author].filter(function (x) { return !!x }).join("  ·  "),
            ok: function () {
                const entries: MenuEntry[] = [{ label: e.on ? tr("Turn off") : tr("Turn on"), run: function () { extensions.toggle(e.id) } }]
                if (e.url) entries.push({ label: tr("Update"), run: function () {
                    app.toast(tr("Reading it…"))
                    extensions.preview(e.url).then(function (p) {
                        return extensions.apply(p).then(function (n) { app.toast(tr("Updated %1", n)) })
                    }).catch(function (err) { app.toast(tr("Not updated: %1", String((err && err.message) || err))) })
                } })
                entries.push({ label: tr("Remove"), run: function () { extensions.remove(e.id); app.toast(tr("Removed %1", e.name)) } })
                app.menu(e.name, entries)
            },
        })
    })
    sources.addons().forEach(function (a) {
        if (a.ext) return
        rows.push({
            label: a.name, sym: "globe", mark: a.on ? "on" : "", dim: !a.on, value: function () { return a.on ? "›" : tr("Off") }, hint: a.url.replace(/^https?:\/\//, "").split("/")[0],
            ok: function () {
                app.menu(a.name, [
                    { label: a.on ? tr("Turn off") : tr("Turn on"), run: function () { sources.toggleAddon(a.url) } },
                    { label: tr("Remove"), run: function () { sources.removeAddon(a.url); app.toast(tr("Removed %1", a.name)) } },
                ])
            },
        })
    })
    return rows
}

export function traktScreen(app: App): Screen {
    let alive = true
    let timer = 0
    const code = h("div.tcode", { text: "· · · · · ·" })
    const url = h("div.turl")
    const note = h("div.tnote", { text: tr("Asking Trakt for a code…") })
    const el = h("div.trakt", null, h("div.tbox", null, h("div.ttitle", { text: tr("Sign in to Trakt") }),
        h("div.tsteps", { text: tr("On your phone or computer, open") }), url, h("div.tsteps", { text: tr("and type this code") }), code, note))

    trakt.deviceCode().then(function (c) {
        if (!alive) return
        code.textContent = c.user
        url.textContent = c.url.replace(/^https?:\/\//, "")
        note.textContent = tr("Waiting for you…")
        const until = Date.now() + c.expires * 1000
        const poll = function () {
            if (!alive) return
            if (Date.now() > until) { note.textContent = tr("The code expired: open this again"); return }
            trakt.poll(c).then(function (user) {
                if (!alive) return
                if (user) { app.toast(tr("Signed in as %1", user)); app.pop(); return }
                timer = window.setTimeout(poll, c.interval * 1000)
            }, function (e) {
                if (alive) note.textContent = tr("Not signed in: %1", String(e.message || e))
            })
        }
        timer = window.setTimeout(poll, c.interval * 1000)
    }, function (e) {
        if (alive) note.textContent = tr("Trakt didn't answer: %1", String(e.message || e))
    })

    return {
        el,
        action(a: Action): boolean { return a !== "back" },
        closed(): void { alive = false; clearTimeout(timer) },
        // the browser version: the address opens in a new tab
        point(t: HTMLElement): boolean {
            if (!url.contains(t) || !url.textContent) return false
            window.open("https://" + url.textContent, "_blank")
            return true
        },
    }
}
