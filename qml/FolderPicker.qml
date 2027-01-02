import QtQuick
import QtQuick.Effects

// picking a library folder, or a noonix file (files: true), with the remote (the system's dialog
// wants a mouse): the places to start from (home, its video or downloads folder, the drives), then
// folder by folder. ok opens a folder or picks the file, back goes up. network shares (smb, webdav,
// ftp) are places too: added here with their address and login
FocusScope {
    id: picker
    readonly property real u: Theme.u
    property var view: ({})               // library.browse: path, label, parent, folders, videos, files
    property bool busy: false
    property var files: []               // file extensions to list and pick, none = a folder
    property string caption: qsTr("Add a folder")
    property bool media: !files.length    // android lets these be seen only after asking
    property bool adding: false           // picking the kind of a new network share
    property bool shares: false           // only for a share: the system's own picker has the folders (android)
    signal picked(string path)
    signal closed()
    visible: opacity > 0
    opacity: 0
    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

    function open(share) { shares = share === true; if (media && !shares) Desktop.askMedia(); adding = shares; go(""); opacity = 1; forceActiveFocus() }
    function close() { opacity = 0; closed() }
    function go(path) {
        busy = true
        Api.call("library.browse", { path: path, files: picker.files }, function (ok, d) {
            picker.busy = false
            if (!ok) { toast.show((d && d.error) ? qsTranslate("core", d.error) : qsTr("Couldn't open that folder")); return }
            picker.view = d
            list.currentIndex = 0
            list.positionViewAtBeginning()
        })
    }
    // after the text box: it's inside this scope, which would hand the focus back to it
    // (keys went nowhere, a phone's keyboard stayed up)
    function mine() { list.forceActiveFocus() }
    function up() {
        if (shares && (adding || !view.parent)) close()
        else if (adding) { adding = false; list.currentIndex = 0 }
        else if (view.path) go(view.parent || "")
        else close()
    }

    // a path's last folder ("/home/me/Movies" -> "Movies", a share's too)
    function lastName(p) { var s = String(p).replace(/[\/\\]+$/, ""); return s.slice(Math.max(s.lastIndexOf("/"), s.lastIndexOf("\\")) + 1) }
    function placeName(f) {
        if (f.place === "home") return qsTr("Home folder")
        if (f.place === "storage") return qsTr("Internal storage")
        if (f.place === "videos") return f.name === "Movies" ? qsTr("Movies folder") : qsTr("Videos folder")
        if (f.place === "downloads") return qsTr("Downloads folder")
        return f.name
    }
    readonly property var kinds: [
        { kind: "smb", label: "SMB", detail: qsTr("Windows and macOS sharing, most NAS boxes") },
        { kind: "dav", label: "WebDAV", detail: qsTr("Nextcloud, many NAS boxes and file apps") },
        { kind: "ftp", label: "FTP", detail: qsTr("An FTP server") }
    ]
    function hintFor(kind) {
        if (kind === "smb") return qsTr("The computer or NAS and its share, like 192.168.1.20/Media or nas.local/Videos")
        if (kind === "dav") return qsTr("Like 192.168.1.20:8080/dav, or the whole address with https:// for a secure one")
        return qsTr("Like 192.168.1.20 or nas.local:2121")
    }
    // address, then the login, then it's tried
    function addShare(kind) {
        entry.open({ title: qsTr("Server address"), symbol: "server", hint: hintFor(kind), placeholder: kind === "smb" ? "192.168.1.20/Media" : "192.168.1.20" })
        entry.after = function (address) {
            entry.open({ title: qsTr("User name"), symbol: "person", hint: qsTr("Leave it empty for a guest login"), placeholder: qsTr("User name"), allowEmpty: true })
            entry.after = function (user) {
                entry.open({ title: qsTr("Password"), placeholder: qsTr("Password"), secret: true, allowEmpty: true,
                             check: function (pw, reply) {
                                 Api.call("shares.add", { kind: kind, address: address, user: user, password: pw }, function (ok, d) {
                                     if (ok) entry.added = d.path
                                     reply(ok, ok ? "" : (d && d.error) ? qsTranslate("core", d.error) : "")
                                 })
                             } })
                entry.after = function () { picker.adding = false; picker.mine(); if (entry.added) picker.go(entry.added) }
            }
        }
    }
    readonly property var lines: {
        var v = view, out = []
        if (adding) {
            kinds.forEach(function (k) { out.push({ label: k.label, act: "kind", kind: k.kind, value: "›", detail: k.detail }) })
            return out
        }
        if (v.path && !picker.files.length)
            out.push({ label: qsTr("Add “%1”").arg(v.name || ""), act: "use", value: qsTr("Add"),
                       detail: v.videos ? Theme.counted(qsTr("%n video(s) right here, and what's in the folders inside", "", v.videos), v.videos)
                                        : qsTr("With what's in the folders inside") })
        if (v.path)
            out.push({ label: v.parent && picker.lastName(v.parent) ? qsTr("Up to “%1”").arg(picker.lastName(v.parent)) : qsTr("Back to the start"), act: "up", value: "‹",
                       detail: v.parent ? v.parentLabel || v.parent : picker.files.length ? qsTr("Back to where it may be") : qsTr("Back to where your videos may be") })
        ;(v.files || []).forEach(function (f) {
            out.push({ label: f.name, act: "file", path: f.path, value: qsTr("Open"), detail: "" })
        })
        ;(v.folders || []).forEach(function (f) {
            out.push({ label: picker.placeName(f), act: "open", path: f.path, value: "›",
                       detail: f.place === "drive" ? qsTr("Drive") + "  ·  " + f.label : f.place ? f.label : "" })
        })
        if (!v.path && !picker.files.length)
            out.push({ label: qsTr("Add a network share"), act: "share", value: "+", detail: qsTr("SMB, WebDAV or FTP: a NAS or another computer") })
        if (v.shareRoot)
            out.push({ label: qsTr("Forget this share"), act: "forget", value: "", detail: qsTr("Its folders leave the library too") })
        return out
    }
    function run(l) {
        if (!l || busy) return
        if (l.act === "use") { close(); picked(view.path) }
        else if (l.act === "file") { close(); picked(l.path) }
        else if (l.act === "up") up()
        else if (l.act === "share") { adding = true; list.currentIndex = 0 }
        else if (l.act === "kind") addShare(l.kind)
        else if (l.act === "forget") {
            Api.call("shares.remove", { path: view.path }, function (ok, d) {
                if (!ok) toast.show((d && d.error) ? qsTranslate("core", d.error) : qsTr("That didn't work"))
                else picker.go("")
            })
        }
        else go(l.path)
    }

    Glass { anchors.fill: parent; kind: "panel"; radius: 0; refraction: 0; dim: Theme.veil }
    Shield { onOutside: picker.close() }

    Column {
        anchors.centerIn: parent
        width: Theme.fit(1240)
        spacing: 30 * picker.u
        scale: picker.opacity > 0.5 ? 1 : 0.96
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Row {
            width: parent.width
            spacing: 30 * picker.u
            // back: up a folder, or out from the start
            RoundButton {
                anchors.verticalCenter: parent.verticalCenter
                size: 76
                icon: "chevronleft"
                onClicked: picker.up()
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 76 * picker.u - 30 * picker.u
                spacing: 4 * picker.u
                Text {
                    text: picker.caption
                    color: Theme.fg3
                    font { family: Theme.text; pixelSize: Theme.fs(26 * picker.u); weight: Font.Medium }
                }
                Text {
                    width: parent.width
                    text: picker.adding ? qsTr("Add a network share") : picker.view.path ? picker.view.name : picker.files.length ? qsTr("Where is it?") : qsTr("Where are your videos?")
                    elide: Text.ElideRight
                    color: Theme.fg
                    font { family: Theme.display; pixelSize: Theme.fs(60 * picker.u); weight: Font.Bold }
                    fontSizeMode: Text.HorizontalFit; minimumPixelSize: Math.round(Theme.fs(36 * picker.u))
                }
            }
        }
        // where this is: the whole way down to it
        Row {
            width: parent.width
            visible: !!picker.view.path || picker.adding
            spacing: 14 * picker.u
            Symbol {
                anchors.verticalCenter: parent.verticalCenter
                width: 34 * picker.u; height: width
                name: picker.adding ? "server" : "folder"
                color: Theme.fg2
            }
            Text {
                width: parent.width - 48 * picker.u
                text: picker.adding ? qsTr("What kind of server is it?") : picker.view.label || ""
                elide: Text.ElideMiddle
                color: Theme.fg2
                font { family: Theme.text; pixelSize: Theme.fs(28 * picker.u) }
            }
        }
        Item {
            width: parent.width
            height: Math.max(120 * picker.u, Math.min(640 * picker.u, list.contentHeight)) + 32 * picker.u
            Glass { anchors.fill: parent; kind: "panel"; radius: 40 * picker.u }
            // a click outside the list closes the sheet; on it, it doesn't
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
            ListWheel { view: list }
            Rectangle { id: listMask; anchors.fill: list; radius: 24 * picker.u; visible: false; layer.enabled: true }
            ListView {
                id: list
                anchors { fill: parent; margins: 16 * picker.u }
                clip: true
                // the clip follows the panel's round corners (a flat one cut a lit row square); a layer only while cut
                layer.enabled: contentHeight > height + 1
                layer.effect: MultiEffect { maskEnabled: true; maskSource: listMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
                focus: true
                model: picker.lines
                keyNavigationEnabled: true
                highlightRangeMode: Input.pointing ? ListView.NoHighlightRange : ListView.ApplyRange
                preferredHighlightBegin: 2 * 92 * picker.u
                preferredHighlightEnd: height - 2 * 92 * picker.u
                highlightMoveDuration: 140
                highlightMoveVelocity: -1
                delegate: Toggle {
                    required property var modelData
                    required property int index
                    width: list.width
                    label: modelData.label
                    detail: modelData.detail || ""
                    value: modelData.value || ""
                    checkable: false
                    grow: 1
                    focused: list.currentIndex === index && picker.activeFocus
                    opacity: picker.busy ? 0.5 : 1
                    TapHandler { onTapped: { list.currentIndex = index; picker.run(modelData) } }
                }
                Text {
                    anchors.centerIn: parent
                    visible: !picker.busy && list.count === 0
                    text: picker.files.length ? qsTr("No folders or files here") : qsTr("No folders here")
                    color: Theme.fg3
                    font { family: Theme.text; pixelSize: Theme.fs(28 * picker.u) }
                }
            }
        }
        // the keys' way round; a finger or the mouse has the rows and the back button to see
        Text {
            visible: !picker.adding && !Theme.pointing
            text: picker.files.length ? qsTr("OK opens a folder or the file, Back goes up") : qsTr("OK opens a folder, Back goes up")
            color: Theme.fg3
            font { family: Theme.text; pixelSize: Theme.fs(24 * picker.u) }
        }
    }

    KeyEntry {
        id: entry
        anchors.fill: parent
        z: 10
        property var after: null
        property string added: ""
        onCancel: { close(); after = null; added = ""; picker.mine() }
        onDone: function (v) {
            close()
            var f = after; after = null
            if (f) f(v)
            added = ""
        }
    }

    Keys.onReturnPressed: run(lines[list.currentIndex])
    Keys.onEnterPressed: run(lines[list.currentIndex])
    Keys.onEscapePressed: up()
    Keys.onBackPressed: up()
    Keys.onPressed: function (e) { e.accepted = true }
}
