import QtQuick

// an addon or extension: before it's added, exactly what it brings (addresses, keys it sends
// where, torrents, release patterns) with add / cancel; once it's in, the same lines with
// on / off, update and remove (which asks once more, on the same card)
CardSheet {
    id: sheet
    property var info: null
    property string mode: "preview"      // preview | extension | addon
    property bool busy: false
    property string doing: ""            // the button that has it busy
    property bool confirmRemove: false
    signal closed()
    signal installed(var result)
    signal changed()
    signal wantKey(string key)
    symbol: confirmRemove ? "trash" : isAddon ? "globe" : "puzzle"
    readonly property string called: info ? Theme.dev(info.name || "") : ""
    title: confirmRemove ? qsTr("Remove %1?").arg(called) : mode !== "preview" ? called : info && info.installed ? qsTr("Update %1?").arg(called) : qsTr("Add %1?").arg(called)
    detail: !confirmRemove && info && info.description || ""
    onOutside: close()

    function preview(d) { info = d; mode = "preview"; show() }
    function manage(d, kind) { info = d; mode = kind; show() }
    function show() { busy = false; confirmRemove = false; row.start(); opacity = 1; forceActiveFocus() }
    function close() { opacity = 0; closed() }

    readonly property bool isAddon: mode === "addon" || (mode === "preview" && info && info.kind === "addon")
    readonly property var facts: {
        var d = info, out = []
        if (!d || confirmRemove) return out
        function add(s, t, warn) { out.push({ s: s, t: t, warn: !!warn }) }
        var open = d.unencrypted ? qsTr("Not encrypted (http): what it's asked, and its address, can be read on the way") : ""
        if (isAddon) {
            var host = mode === "addon" ? d.address : (d.hosts || [])[0]
            add("globe", qsTr("A Stremio addon at %1").arg(host || "?"))
            var res = (d.resources || []).map(function (r) {
                return { stream: qsTr("videos"), catalog: qsTr("catalogs"), meta: qsTr("details"), subtitles: qsTr("subtitles") }[r] || r
            })
            if (res.length) add("playcircle", qsTr("Offers %1").arg(res.join(", ")))
            if (open) add("warning", open, true)
            if (mode === "addon" && d.lastError) add("warning", qsTr("Didn't answer last time"), true)
            if (mode === "addon" && d.formatting === "unsupported") add("info", qsTr("Its source names are hard to read: badges and the auto pick may be off"))
            return out
        }
        if (mode === "extension" && (d.missingKeys || []).length) add("key", qsTr("Not working yet: it needs your %1 key").arg(d.missingKeys[0].name), true)
        var n = mode === "preview" ? d.addons : d.listed
        if (n) add("globe", Theme.counted(qsTr("Adds %n source(s) from %1", "", n), n).arg((d.hosts || []).join(", ") || d.source || ""))
        ;(d.keys || []).forEach(function (k) {
            var to = (k.hosts || []).join(", ")
            if (!k.set && k.bundled && mode === "preview") add("key", qsTr("Brings a %1 key, sent only to %2").arg(k.name).arg(to))
            else add("key", qsTr("Sends your %1 key to %2").arg(k.name).arg(to)
                            + (k.set || mode !== "preview" ? "" : "  ·  " + qsTr("you'll add the key next")))
        })
        if (open) add("warning", open, true)
        if (d.torrents) add("sync", qsTr("Its sources are torrents: they play only once you allow torrents"))
        var p = d.patterns || {}
        if ((p.preferred || []).length) add("check", qsTr("Prefers releases with %1").arg(p.preferred.join(", ")))
        if ((p.excluded || []).length) add("xmark", qsTr("Hides releases with %1").arg(p.excluded.join(", ")))
        var by = (d.version ? qsTr("Version %1").arg(d.version) : "") + (d.author ? (d.version ? "  ·  " : "") + qsTr("by %1").arg(d.author) : "")
        if (by) add("info", by)
        if (mode === "preview" && d.installed) add("copy", qsTr("Replaces the version you have (%1)").arg(d.installedVersion || "?"))
        if (mode === "extension" && d.source) add("doc", d.source === "file" ? qsTr("Added from a file") : qsTr("From %1").arg(d.source))
        return out
    }
    readonly property var buttons: {
        var d = info || {}
        if (confirmRemove) return [{ text: qsTr("Remove"), act: "remove" }, { text: qsTr("Cancel"), act: "keep", primary: true }]
        if (mode === "preview")
            return [{ text: d.installed ? qsTr("Update") : qsTr("Add"), act: "install", primary: true }, { text: qsTr("Cancel"), act: "close" }]
        var out = []
        if (mode === "extension" && (d.missingKeys || []).length) out.push({ text: qsTr("Add Key"), act: "key", primary: true })
        out.push({ text: d.enabled ? qsTr("Turn Off") : qsTr("Turn On"), act: "toggle", primary: !d.enabled && !out.length })
        if (mode === "extension" && d.updatable) out.push({ text: qsTr("Update"), act: "update" })
        out.push({ text: qsTr("Remove"), act: "remove" })
        out.push({ text: qsTr("Done"), act: "close", primary: !!d.enabled && !(d.missingKeys || []).length })
        return out
    }

    function act(a) {
        if (busy) return
        var d = info
        if (a === "close") { close(); return }
        if (a === "keep") { confirmRemove = false; row.start(); return }
        if (a === "key") { close(); wantKey(d.missingKeys[0].key); return }
        doing = a
        if (a === "install") {
            busy = true
            Api.call("extensions.install", { token: d.token }, function (ok, r) {
                sheet.busy = false
                if (!ok) { toast.show((r && r.error) ? qsTranslate("core", r.error) : qsTr("Couldn't add it")); return }
                sheet.close()
                sheet.installed(r)
            })
        } else if (a === "toggle") {
            busy = true
            var call = mode === "addon" ? ["addons.enable", { id: d.id, on: !d.enabled }] : ["extensions.enable", { id: d.id, on: !d.enabled }]
            Api.call(call[0], call[1], function () { sheet.busy = false; sheet.close(); sheet.changed() })
        } else if (a === "update") {
            busy = true
            Api.call("extensions.update", { id: d.id }, function (ok, r) {
                sheet.busy = false
                if (!ok) { toast.show((r && r.error) ? qsTranslate("core", r.error) : qsTr("Couldn't reach it")); return }
                sheet.preview(r)
            })
        } else if (a === "remove") {
            if (!confirmRemove) { confirmRemove = true; row.at = 1; return }
            busy = true
            var rm = mode === "addon" ? ["addons.remove", { id: d.id }] : ["extensions.remove", { id: d.id }]
            Api.call(rm[0], rm[1], function () { sheet.busy = false; sheet.close(); sheet.changed() })
        }
    }

    CardFacts { facts: sheet.facts }
    Text {
        width: parent.width
        visible: sheet.mode === "preview"
        text: qsTr("Noonix TV doesn't check what an addon or extension offers. Only add ones you trust, for videos you have the right to watch.")
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: Theme.fg3
        font { family: Theme.text; pixelSize: Theme.fs(22 * sheet.u) }
    }
    CardButtons {
        id: row
        buttons: sheet.buttons
        lit: sheet.activeFocus
        busy: sheet.busy ? sheet.doing : ""
        onPicked: function (a) { sheet.act(a) }
    }

    function back() { if (confirmRemove) act("keep"); else close() }
    Keys.onReturnPressed: row.press()
    Keys.onEnterPressed: row.press()
    Keys.onLeftPressed: row.move("left")
    Keys.onRightPressed: row.move("right")
    Keys.onUpPressed: row.move("up")
    Keys.onDownPressed: row.move("down")
    Keys.onEscapePressed: back()
    Keys.onBackPressed: back()
    Keys.onPressed: function (e) { e.accepted = true }
}
