import QtQuick

// the tv wallpaper (screensaver window) live behind a full-screen sheet of glass, like the
// tv terminal. the stream runs only while this is shown
Item {
    id: wg
    property bool running: true
    // a plain theme (dark, oled) is only its own colour
    readonly property bool plain: Theme.look.plain
    // the stream stays up while this is merely hidden: closing it tears pipewire down on the gui
    // thread (~30 ms), so it only goes where nobody sees (playback starts under the cover)
    property bool hold: false
    // the stream has to draw to become ready, so only the look fades, never the stream item
    visible: running || look.opacity > 0
    property string wallId: ""
    readonly property bool ready: wall.ready
    onReadyChanged: if (Desktop.debug) console.log("wallglass ready", ready, wallId)
    onWallIdChanged: if (Desktop.debug) console.log("wallglass id", wallId)
    // asked often at first (the daemon starts with us), then rarely: no tv wallpaper on this desktop
    property int asks: 0
    Timer {
        interval: wg.asks < 25 ? 200 : 2000
        running: wg.running && wg.wallId === "" && Qt.platform.os === "linux"
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (Remote.wallpaperId !== "") { wg.wallId = Remote.wallpaperId; return }
            wg.asks++
            Remote.askWallpaper()
        }
    }
    Connections {
        target: Remote
        function onWallpaperIdChanged() { if (wg.wallId === "") wg.wallId = Remote.wallpaperId }
    }
    // no wallpaper (another desktop, or not yet): a quiet gradient
    Sky {
        anchors.fill: parent
        wide: !Theme.upright
        opacity: wg.running ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 320 } }
    }
    GlassBackdrop {
        id: wall
        width: wg.width; height: wg.height
        uuid: (wg.running || wg.hold) && !wg.plain ? wg.wallId : ""
        place: Remote.wallRect
    }
    // no live tv wallpaper: the desktop's own picture (windows), frosted the same way
    readonly property string stillUrl: wallId === "" ? Desktop.wallpaper() : ""
    readonly property bool still: !wall.ready && pic.status === Image.Ready
    // the screen's picture where the screen is (a window shows the part behind it)
    readonly property bool placed: Remote.wallRect.width > 0 && Remote.wallRect.height > 0
    Item {
        id: picBox
        width: wg.width; height: wg.height
        Image {
            id: pic
            x: wg.placed ? Remote.wallRect.x : 0; y: wg.placed ? Remote.wallRect.y : 0
            width: wg.placed ? Remote.wallRect.width : wg.width; height: wg.placed ? Remote.wallRect.height : wg.height
            source: wg.running && !wg.plain ? wg.stillUrl : ""
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(Math.max(1, Math.round(width * Theme.dpr / 2)), Math.max(1, Math.round(height * Theme.dpr / 2)))
            asynchronous: true
        }
    }
    GlassSource {
        id: still
        sourceItem: picBox
        hideSource: true
        live: wg.still
    }
    Glass {
        id: look
        anchors.fill: parent
        opacity: wg.running && (wall.ready || wg.still) ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 320 } }
        kind: "panel"
        radius: 0
        refraction: 38 * Theme.u
        dim: 0.58                       // a touch darker than the terminal (0.40): posters sit on it
        backdrop: wall.ready ? wall.tex : still.tex
        frostTex: wall.ready ? wall.frostTex : still.frost
        backdropOn: 1
    }
    // the theme shows through any picture, and a bright one stays dark enough to read on
    Sky { anchors.fill: parent; wide: !Theme.upright; opacity: 0.8 * look.opacity; visible: opacity > 0 }
}
