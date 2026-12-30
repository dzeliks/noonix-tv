import QtQuick

// "what's this?" next to torrents / a debrid service: the difference in a few lines. asking:
// the torrent one also takes the user's yes or no (a source of theirs answers with torrents)
CardSheet {
    id: help
    property string topic: "torrent"     // torrent | debrid
    property bool asking: false
    signal closed()
    signal answered(bool yes)
    symbol: topic === "debrid" ? "bolt" : "sync"
    title: topic === "debrid" ? qsTr("Debrid services") : asking ? qsTr("Allow torrents?") : qsTr("Torrents")
    onOutside: asking ? answer(false) : close()
    function open(t) { topic = t || "torrent"; asking = false; show() }
    // torrents found: allow them or not
    function ask() { topic = "torrent"; asking = true; show() }
    function show() { opacity = 1; btns.at = 0; forceActiveFocus() }
    function close() { opacity = 0; closed() }
    function answer(yes) { opacity = 0; answered(yes); closed() }

    CardFacts {
        facts: help.topic === "debrid" ? [
            { s: "bolt", t: qsTr("A debrid service (TorBox, Real-Debrid, AllDebrid and others) is a paid service that fetches videos to its own fast servers, and you watch from there. It starts quickly and plays smoothly.") },
            { s: "key", t: qsTr("An addon or extension you added asks for your key from the service. Noonix TV sends it only to the addresses that extension listed.") },
            { s: "info", t: qsTr("Only watch what you have the right to. You're responsible for the sources you add.") }
        ] : [
            { s: "person", t: qsTr("A source of yours can answer with torrents: the video comes straight from other people who have it. Noonix TV only downloads, it never shares pieces back, and deletes the file when you stop.") },
            { s: "eye", t: qsTr("It can be slower to start, and videos few people have may not play. Others in the swarm can see your IP address.") },
            { s: "warning", t: qsTr("Downloading videos you have no right to is illegal in many countries. Use it at your own risk, and only for what you're allowed to watch.") }
        ]
    }
    Text {
        width: parent.width
        visible: help.topic === "torrent"
        text: qsTr("You can change it any time in Settings › Sources.")
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: Theme.fg3
        font { family: Theme.text; pixelSize: Theme.fs(22 * help.u) }
    }
    CardButtons {
        id: btns
        buttons: help.asking ? [{ text: qsTr("Allow Torrents"), act: "yes", primary: true }, { text: qsTr("Not Now"), act: "no" }]
                             : [{ text: qsTr("Got It"), act: "close", primary: true }]
        lit: help.activeFocus
        onPicked: function (a) { if (a === "close") help.close(); else help.answer(a === "yes") }
    }

    Keys.onReturnPressed: btns.press()
    Keys.onEnterPressed: btns.press()
    Keys.onLeftPressed: btns.move("left")
    Keys.onRightPressed: btns.move("right")
    Keys.onUpPressed: btns.move("up")
    Keys.onDownPressed: btns.move("down")
    Keys.onEscapePressed: asking ? answer(false) : close()
    Keys.onBackPressed: asking ? answer(false) : close()
    Keys.onPressed: function (e) { e.accepted = true }
}
