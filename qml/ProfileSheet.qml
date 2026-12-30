import QtQuick

// a profile as a .noonix file: export shows what goes in (watch history, keys and the app's look and
// settings are choices) and saves it to the downloads folder; import shows what the file adds before
// the new profile is made
CardSheet {
    id: sheet
    property string mode: "export"       // export | import
    property var info: null              // profiles.exportSummary / profiles.importPreview
    property int profile: -1
    property bool watch: true
    property bool keys: false
    property bool look: true
    property bool busy: false
    property int index: 0                // the options, then the buttons' row
    signal closed()
    signal imported(var result)
    readonly property string called: info ? info.name || "" : ""
    title: mode === "export" ? qsTr("Export %1").arg(called) : qsTr("Add %1?").arg(called)
    onOutside: close()
    head: Avatar {
        size: 120 * sheet.u
        colour: sheet.info ? sheet.info.color || "green" : "green"
        image: sheet.info ? sheet.info.image || "" : ""
        letter: sheet.called.trim().charAt(0).toUpperCase()
    }

    function exportProfile(id) {
        profile = id; mode = "export"; watch = true; keys = false; look = true
        Api.call("profiles.exportSummary", { id: id }, function (ok, d) {
            if (!ok) { toast.show(qsTr("Couldn't read that profile")); sheet.closed(); return }
            sheet.info = d
            sheet.show()
        })
    }
    function importFile(path) {
        mode = "import"; look = true
        Api.call("profiles.importPreview", { path: path }, function (ok, d) {
            if (!ok) { toast.show((d && d.error) ? qsTranslate("core", d.error) : qsTr("Couldn't read that file")); sheet.closed(); return }
            sheet.info = d
            sheet.show()
        })
    }
    function show() { busy = false; index = mode === "import" ? options.length : 0; row.at = 0; opacity = 1; forceActiveFocus() }
    function close() { opacity = 0; closed() }

    function list(names) { return (names || []).map(function (n) { return qsTranslate("core", n) }).join(", ") }
    readonly property var facts: {
        var d = info, out = []
        if (!d) return out
        function add(s, t, warn) { out.push({ s: s, t: t, warn: !!warn }) }
        var langs = (d.languages || []).length ? qsTr("Audio: %1").arg(list(d.languages)) : ""
        if ((d.subtitles || []).length) langs += (langs ? "  ·  " : "") + qsTr("Subtitles: %1").arg(list(d.subtitles))
        if (langs) add("audio", langs)
        var ext = (d.extensions || []).length, ad = (d.addons || []).length
        if (mode === "export") {
            if (ext) add("puzzle", Theme.counted(qsTr("%n extension(s): %1", "", ext), ext).arg(d.extensions.join(", ")))
            if (ad) add("globe", Theme.counted(qsTr("%n addon(s): %1", "", ad), ad).arg(d.addons.join(", ")))
            if (!ext && !ad) add("puzzle", qsTr("No addons or extensions"))
        } else {
            if (ext) add("puzzle", Theme.counted(qsTr("Adds %n extension(s): %1", "", ext), ext).arg(d.extensions.join(", ")))
            if (ad) add("globe", Theme.counted(qsTr("Adds %n addon(s): %1", "", ad), ad).arg(d.addons.join(", ")))
            if (d.torrents) add("sync", qsTr("Its sources are torrents: they play only once you allow torrents"))
        }
        if (d.patterns) add("check", Theme.counted(mode === "export" ? qsTr("%n release pattern(s)", "", d.patterns) : qsTr("Adds %n release pattern(s) to yours", "", d.patterns), d.patterns))
        if (mode === "import") {
            if ((d.keys || []).length) add("key", qsTr("Brings keys for %1").arg(d.keys.join(", ")))
            if ((d.keptKeys || []).length) add("key", qsTr("Keeps the keys here for %1").arg(d.keptKeys.join(", ")))
            var w = d.watch
            add("clock", w ? Theme.counted(qsTr("With its watch history: %n title(s)", "", w.titles), w.titles)
                       : qsTr("Without watch history"))
        } else if (!keys && (d.keyedAddons || []).length) {
            var k = d.keyedAddons.length
            add("key", Theme.counted(qsTr("Leaves out %n address(es) that may hold a key: %1", "", k), k).arg(d.keyedAddons.join(", ")))
        }
        if (d.trakt) add("sync", mode === "export" ? qsTr("Trakt stays here: sign in again on the other one") : qsTr("Sign in to Trakt again after adding it"))
        return out
    }
    // the choices: toggles above the buttons
    readonly property var options: {
        var d = info, out = []
        if (!d) return out
        var set = { id: "look", label: qsTr("Theme and settings"), checked: look,
                    detail: mode === "export" ? qsTr("Theme, app icon, language, player and controls") : qsTr("Its theme, app icon, language, player and controls replace the ones here") }
        if (mode === "import") return d.settings ? [set] : out
        var n = (d.watch || {}).titles || 0
        out.push({ id: "watch", label: qsTr("Watch history"), checked: watch,
                   detail: n ? Theme.counted(qsTr("Progress, history, watchlist and rated sources: %n title(s)", "", n), n) : qsTr("Progress, history, watchlist and rated sources") })
        if (d.settings) out.push(set)
        if ((d.keys || []).length || (d.keyedAddons || []).length)
            out.push({ id: "keys", label: qsTr("Keys"), checked: keys,
                       detail: ((d.keys || []).length ? qsTr("Your keys for %1, and addresses with a key in them").arg(d.keys.join(", "))
                                                      : qsTr("Addresses with a key in them")) + ". " + qsTr("Anyone with the file can use them") })
        return out
    }
    readonly property var buttons: mode === "export"
        ? [{ text: qsTr("Save to Downloads"), act: "save", primary: true }, { text: qsTr("Cancel"), act: "close" }]
        : [{ text: qsTr("Add Profile"), act: "import", primary: true }, { text: qsTr("Cancel"), act: "close" }]

    function toggle(id) { if (id === "watch") watch = !watch; else if (id === "keys") keys = !keys; else look = !look }
    function act(a) {
        if (busy) return
        if (a === "close") { close(); return }
        busy = true
        if (a === "save") {
            Api.call("profiles.export", { id: profile, watch: watch, keys: keys, settings: look }, function (ok, r) {
                sheet.busy = false
                if (!ok) { toast.show((r && r.error) ? qsTranslate("core", r.error) : qsTr("Couldn't save it")); return }
                toast.show(qsTr("Saved to Downloads as %1").arg(r.file))
                sheet.close()
            })
        } else if (a === "import") {
            Api.call("profiles.import", { token: info.token, settings: look }, function (ok, r) {
                sheet.busy = false
                if (!ok) { toast.show((r && r.error) ? qsTranslate("core", r.error) : qsTr("Couldn't add it")); return }
                toast.show((r.failed || []).length ? qsTr("Added %1, without %2").arg(r.name).arg(r.failed.join(", ")) : qsTr("Added %1").arg(r.name))
                sheet.close()
                sheet.imported(r)
            })
        }
    }

    CardFacts { facts: sheet.facts }
    Column {
        width: parent.width
        visible: sheet.options.length > 0
        spacing: 4 * sheet.u
        Repeater {
            model: sheet.options
            Toggle {
                width: parent.width
                label: modelData.label
                detail: modelData.detail
                checked: modelData.checked
                grow: 1
                focused: sheet.activeFocus && sheet.index === index
                opacity: sheet.busy ? 0.5 : 1
                TapHandler { onTapped: { sheet.index = index; sheet.toggle(modelData.id) } }
            }
        }
    }
    Text {
        width: parent.width
        visible: sheet.mode === "import" && !!sheet.info && ((sheet.info.extensions || []).length + (sheet.info.addons || []).length) > 0
        text: qsTr("Noonix TV doesn't check what an addon or extension offers. Only add ones you trust, for videos you have the right to watch.")
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: Theme.fg3
        font { family: Theme.text; pixelSize: Theme.fs(22 * sheet.u) }
    }
    CardButtons {
        id: row
        buttons: sheet.buttons
        lit: sheet.activeFocus && sheet.index === sheet.options.length
        busy: sheet.busy ? sheet.buttons[0].act : ""
        onPointed: sheet.index = sheet.options.length
        onPicked: function (a) { sheet.act(a) }
    }

    function ok() {
        if (index < options.length) toggle(options[index].id)
        else row.press()
    }
    Keys.onReturnPressed: ok()
    Keys.onEnterPressed: ok()
    Keys.onUpPressed: if (index < options.length || !row.move("up")) index = Math.max(0, index - 1)
    Keys.onDownPressed: if (index < options.length) index++; else row.move("down")
    Keys.onLeftPressed: if (index === options.length) row.move("left")
    Keys.onRightPressed: if (index === options.length) row.move("right")
    Keys.onEscapePressed: close()
    Keys.onBackPressed: close()
    Keys.onPressed: function (e) { e.accepted = true }
}
