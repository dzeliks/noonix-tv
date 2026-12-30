// adding a source by its address (qml SourcesFlow + ExtensionSheet): a stremio addon or a noonix
// extension, typed or pasted; a card says what it adds, then the keys it needs are asked for
import { tr } from "../i18n"
import { App, Screen } from "./app"
import { inputScreen } from "./input"
import { askPrompt, Fact } from "./exitprompt"
import * as engine from "../data/engine"
import * as extensions from "../data/extensions"
import * as settings from "../data/settings"

/** the typing box, then the preview; after: once something was added */
export function addByLink(app: App, after?: () => void): void {
    app.push(inputScreen(tr("Add an addon or extension"),
        tr("Its web address: a Stremio addon (…/manifest.json) or a Noonix TV extension"), "https://", function (v) {
            if (!v || v === "https://") return
            app.toast(tr("Reading it…"))
            extensions.preview(v).then(function (p) {
                app.push(previewScreen(app, p, after), true)
            }, function (e) {
                app.toast(tr("Not added: %1", String((e && e.message) || e)))
            })
        }, app.pop), false)
}

function previewScreen(app: App, p: extensions.Preview, after?: () => void): Screen {
    function add(): void {
        // a key still missing: asked for first, then it goes on
        const n = p.needs.filter(function (x) { return !x.set })[0]
        if (n) {
            app.push(inputScreen(tr("Your %1 key", n.name), tr("From %1. It goes only to %2", n.where, n.hosts.join(", ")), extensions.key(n.id), function (v) {
                if (!v) return
                extensions.setKey(n.id, v)
                n.set = true
                add()
            }, app.pop, true), false)
            return
        }
        app.toast(tr("Adding %1…", p.name))
        extensions.apply(p).then(function (name) {
            app.toast(p.update ? tr("Updated %1", name) : tr("Added %1", name))
            if (after) after()
            // its sources are torrents and they were never asked about: asked now
            if (p.torrents && settings.all().torrents === null) askTorrents(app)
        }, function (e) {
            app.toast(tr("Not added: %1", String((e && e.message) || e)))
            // back to try again
            app.push(previewScreen(app, p, after), true)
        })
    }
    const lines: (string | Fact)[] = []
    const d = p.description
    if (d) lines.push(d.length > 170 ? d.slice(0, 168).replace(/\s+\S*$/, "") + "…" : d)
    if (p.hosts.length) lines.push({ sym: "globe", text: p.hosts.slice(0, 4).join(", ") + (p.hosts.length > 4 ? "  +" + (p.hosts.length - 4) : "") })
    p.needs.forEach(function (n) {
        lines.push({ sym: "key", text: tr("Your %1 key", n.name) + "  ·  " + (n.set ? tr("Set") : tr("Needed")), sub: tr("It goes only to %1", n.hosts.join(", ")) })
    })
    const np = p.patterns.preferred.length, nx = p.patterns.excluded.length
    if (np || nx) lines.push({ sym: "filter", text: tr("Release patterns"), sub: tr("%1 preferred · %2 hidden", np, nx) })
    if (p.unencrypted) lines.push({ sym: "warning", warn: true, text: tr("Not encrypted (http)"), sub: tr("What it's asked, and its address, can be read on the way") })
    if (p.torrents) lines.push({ sym: "arrowdown", text: tr("Its sources include torrents"), sub: settings.all().torrents ? tr("Allowed") : tr("Asks first") })
    const by = [p.version ? tr("Version") + " " + p.version : "", p.author ? tr("By %1", p.author) : ""].filter(function (x) { return !!x }).join("  ·  ")
    if (by) lines.push({ sym: "info", text: by })
    return askPrompt(p.update ? tr("Update %1?", p.name) : tr("Add %1?", p.name), lines, p.update ? tr("Update") : tr("Add"), tr("Cancel"),
        function () { app.pop(); add() }, app.pop, p.kind === "addon" ? "globe" : "puzzle", true)
}

/** torrents: what they are, then yes or not now */
export function askTorrents(app: App, then?: () => void): void {
    app.push(askPrompt(tr("Allow torrents?"), torrentLines(), tr("Allow Torrents"), tr("Not Now"), function () {
        settings.put("torrents", true)
        app.pop()
        if (then) then()
    }, function () { settings.put("torrents", false); app.pop() }, "warning"), true)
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
