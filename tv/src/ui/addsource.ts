// adding a source by its address (qml SourcesFlow + ExtensionSheet): a stremio addon or a noonix
// extension, typed or pasted; what it adds shows first, keys it needs are asked for, then Add
import { tr } from "../i18n"
import { App, Screen } from "./app"
import { inputScreen } from "./input"
import { listScreen, Row } from "./settings"
import * as extensions from "../data/extensions"
import * as settings from "../data/settings"

/** the typing box, then the preview; after: once something was added */
export function addByLink(app: App, after?: () => void): void {
    app.push(inputScreen(tr("Add an addon or extension"),
        tr("Its web address: a Stremio addon (…/manifest.json) or a Noonix TV extension"), "https://", function (v) {
            if (!v || v === "https://") return
            app.toast(tr("Reading it…"))
            extensions.preview(v).then(function (p) {
                app.push(previewScreen(app, p, after), false)
            }, function (e) {
                app.toast(tr("Not added: %1", String((e && e.message) || e)))
            })
        }, app.pop), false)
}

function previewScreen(app: App, p: extensions.Preview, after?: () => void): Screen {
    let busy = false
    const about = [p.author ? tr("By %1", p.author) : "", p.description].filter(function (x) { return !!x }).join("  ·  ")
    function askKey(n: extensions.Preview["needs"][0], then?: () => void): void {
        app.push(inputScreen(tr("Your %1 key", n.name), tr("From %1. It goes only to %2", n.where, n.hosts.join(", ")), extensions.key(n.id), function (v) {
            if (!v) return
            extensions.setKey(n.id, v)
            n.set = true
            if (then) then()
        }, app.pop, true), false)
    }
    function add(): void {
        if (busy) return
        // a key still missing: asked for first, then it goes on
        const missing = p.needs.filter(function (n) { return !n.set })[0]
        if (missing) { askKey(missing, add); return }
        busy = true
        app.toast(tr("Adding %1…", p.name))
        extensions.apply(p).then(function (name) {
            busy = false
            app.pop()
            app.toast(p.update ? tr("Updated %1", name) : tr("Added %1", name))
            // its sources are torrents and they were never asked about: asked now
            if (p.torrents && settings.all().torrents === null) {
                app.menu(tr("Allow torrents?"), [
                    { label: tr("Allow"), run: function () { settings.put("torrents", true) } },
                    { label: tr("Not now"), run: function () { settings.put("torrents", false) } },
                ])
            }
            if (after) after()
        }, function (e) {
            busy = false
            app.toast(tr("Not added: %1", String((e && e.message) || e)))
        })
    }
    const screen = listScreen(p.kind === "addon" ? tr("Add the addon %1?", p.name) : tr("Add the extension %1?", p.name), function (): Row[] {
        const rows: Row[] = []
        p.hosts.forEach(function (hst) {
            rows.push({ label: hst, value: function () { return p.kind === "addon" ? tr("Addon") + (p.version ? " " + p.version : "") : tr("Addon") }, hint: about, inert: true, ok: function () { /* info */ } })
        })
        p.needs.forEach(function (n) {
            rows.push({ label: tr("Your %1 key", n.name), value: function () { return n.set ? tr("Set") : tr("Needed") },
                hint: tr("It goes only to %1", n.hosts.join(", ")), ok: function () { askKey(n) } })
        })
        const np = p.patterns.preferred.length, nx = p.patterns.excluded.length
        if (np || nx) rows.push({ label: tr("Release patterns"), value: function () { return tr("%1 preferred · %2 hidden", np, nx) },
            hint: p.patterns.preferred.concat(p.patterns.excluded).join(", "), inert: true, ok: function () { /* info */ } })
        if (p.unencrypted) rows.push({ label: tr("Not encrypted (http)"), value: function () { return "" },
            hint: tr("What it's asked, and its address, can be read on the way"), inert: true, ok: function () { /* info */ } })
        if (p.torrents) rows.push({ label: tr("Its sources include torrents"),
            value: function () { return settings.all().torrents ? tr("Allowed") : tr("Asks first") },
            hint: tr("Download only, at your own risk. While it's off, torrent sources stay hidden"), inert: true, ok: function () { /* info */ } })
        if (p.version && p.kind === "extension") rows.push({ label: tr("Version"), value: function () { return p.version }, hint: about, inert: true, ok: function () { /* info */ } })
        rows.push({ label: p.update ? tr("Update") : tr("Add"), value: function () { return "" }, hint: about, ok: add })
        rows.push({ label: tr("Cancel"), value: function () { return "" }, ok: function () { app.pop() } })
        return rows
    })
    // the focus starts on Add
    for (let i = 0; i < 12; i++) screen.action("down")
    screen.action("up")
    return screen
}
