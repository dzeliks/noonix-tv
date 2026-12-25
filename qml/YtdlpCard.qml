import QtQuick

// settings › playback › trailers without yt-dlp: what it's for and how to get it on this system.
// the app never installs it: it shows the command, copies it, or opens yt-dlp's own page
FocusScope {
    id: yc
    readonly property real u: Theme.u
    readonly property string page: "https://github.com/yt-dlp/yt-dlp/wiki/Installation"
    property var cmds: []
    property bool copied: false
    signal closed()
    visible: opacity > 0
    opacity: 0
    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    function open() {
        cmds = Player.ytdlpHow()
        copied = false
        opacity = 1
        closeBtn.forceActiveFocus()
    }
    function close() { opacity = 0; closed() }
    function copy() {
        clip.text = cmds.join(" && ")
        clip.selectAll()
        clip.copy()
        copied = true
    }
    Keys.onEscapePressed: close()
    Keys.onBackPressed: close()

    // the clipboard's way in from qml
    TextEdit { id: clip; visible: false }

    Rectangle { anchors.fill: parent; color: "black"; opacity: 0.4 }
    // nothing behind it hovers, clicks or scrolls (Main's wheel looks at Theme.shields)
    Shield { onOutside: yc.close() }

    Item {
        id: card
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: -btns.shift
        width: Theme.fit(900)
        // the same room above and below
        height: body.height + 120 * yc.u
        Resize on height {}
        scale: yc.opacity > 0.5 ? 1 : 0.96
        Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Glass { anchors.fill: parent; kind: "panel"; radius: 52 * yc.u }
        MouseArea { anchors.fill: parent }
        Column {
            id: body
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 60 * yc.u }
            width: parent.width - 120 * yc.u
            spacing: 0
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("Get yt-dlp")
                color: Theme.fg
                font { family: Theme.display; pixelSize: Theme.fs(46 * yc.u); weight: Font.Bold }
            }
            Item { width: 1; height: 14 * yc.u }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: qsTr("A free tool that lets Noonix TV play trailers here, in its own player like an episode, instead of in your browser.")
                color: Theme.fg2
                font { family: Theme.text; pixelSize: Theme.fs(27 * yc.u); weight: Font.Medium }
            }
            Item { width: 1; height: 36 * yc.u }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: !yc.cmds.length ? qsTr("Its page shows how to install it on this computer.")
                    : Qt.platform.os === "windows" ? qsTr("Right-click the Start button, open Terminal, type this and press Enter:")
                    : yc.cmds.length > 1 ? qsTr("Open a terminal and run these, one after the other:")
                    : qsTr("Open a terminal, type this and press Enter:")
                color: Theme.fg
                font { family: Theme.text; pixelSize: Theme.fs(27 * yc.u); weight: Font.Medium }
            }
            Repeater {
                model: yc.cmds
                Item {
                    required property string modelData
                    width: body.width
                    height: 78 * yc.u
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        width: Math.min(parent.width, cmdText.implicitWidth + 56 * yc.u)
                        height: 62 * yc.u
                        radius: 18 * yc.u
                        color: Qt.rgba(1, 1, 1, 0.08)
                        Text {
                            id: cmdText
                            anchors.centerIn: parent
                            text: modelData
                            color: Theme.fg
                            font { family: "monospace"; pixelSize: Theme.fs(27 * yc.u) }
                        }
                    }
                }
            }
            Item { width: 1; height: yc.cmds.length ? 26 * yc.u : 0 }
            Text {
                width: parent.width
                visible: yc.cmds.length > 0
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: qsTr("Then play a trailer again: no restart needed.")
                color: Theme.fg2
                font { family: Theme.text; pixelSize: Theme.fs(24 * yc.u); weight: Font.Medium }
            }
            Item { width: 1; height: btns.side ? 0 : 38 * yc.u }
            SideButtons {
                id: btns
                card: card
                extra: 38 * yc.u
                GlassButton {
                    id: copyBtn
                    visible: yc.cmds.length > 0
                    u: btns.side ? btns.bu : yc.u
                    width: btns.w(implicitWidth)
                    primary: true
                    text: yc.copied ? qsTr("Copied") : qsTr("Copy")
                    onClicked: yc.copy()
                    KeyNavigation.right: pageBtn
                    KeyNavigation.down: pageBtn
                }
                GlassButton {
                    id: pageBtn
                    u: btns.side ? btns.bu : yc.u
                    width: btns.w(implicitWidth)
                    primary: !copyBtn.visible
                    text: qsTr("yt-dlp's Page")
                    onClicked: { Qt.openUrlExternally(yc.page); yc.close() }
                    KeyNavigation.left: copyBtn.visible ? copyBtn : null
                    KeyNavigation.up: copyBtn.visible ? copyBtn : null
                    KeyNavigation.right: closeBtn
                    KeyNavigation.down: closeBtn
                }
                GlassButton {
                    id: closeBtn
                    u: btns.side ? btns.bu : yc.u
                    width: btns.w(implicitWidth)
                    text: qsTr("Close")
                    onClicked: yc.close()
                    KeyNavigation.left: pageBtn
                    KeyNavigation.up: pageBtn
                }
            }
        }
    }
}
