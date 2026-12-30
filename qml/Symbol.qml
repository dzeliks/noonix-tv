// line icons like sf symbols: 24x24 round-capped strokes, `name` picks one
import QtQuick
import QtQuick.Shapes

Item {
    id: sym
    property string name: ""
    property color color: "white"
    property real weight: 2.0          // stroke width in the 24-unit grid
    implicitWidth: 48; implicitHeight: 48

    readonly property var paths: ({
        "xmark": "M6.5 6.5 L17.5 17.5 M17.5 6.5 L6.5 17.5",
        "warning": "M12 4 L21 19.5 H3 Z M12 10 V13.8 M12 16.8 V16.9",
        "tv": "M3.5 5.5 H20.5 V16.5 H3.5 Z M8.5 20 H15.5",
        "house": "M3.5 11 L12 4 L20.5 11 M6 9 V19.5 H18 V9 M10 19.5 V14.5 H14 V19.5",
        "film": "M4.5 4.5 H19.5 V19.5 H4.5 Z M8.5 4.5 V19.5 M15.5 4.5 V19.5 M4.5 9.5 H8.5 M4.5 14.5 H8.5 M15.5 9.5 H19.5 M15.5 14.5 H19.5",
        "books": "M4 4.5 H8 V19.5 H4 Z M9.5 4.5 H13.5 V19.5 H9.5 Z M15 5.8 L18.6 4.8 L21 18.6 L17.4 19.6 Z",
        "bluetooth": "M7 7.5 L17 16.5 L12 21 V3 L17 7.5 L7 16.5",
        "closeall": "M8.5 4.5 H17.5 A2 2 0 0 1 19.5 6.5 V15.5 M4.5 10.5 A2 2 0 0 1 6.5 8.5 H13.5 A2 2 0 0 1 15.5 10.5 V17.5 A2 2 0 0 1 13.5 19.5 H6.5 A2 2 0 0 1 4.5 17.5 Z M8 12 L12 16 M12 12 L8 16",
        "timer": "M4.5 13.5 A7.5 7.5 0 1 0 19.5 13.5 A7.5 7.5 0 1 0 4.5 13.5 M12 13.5 V9.5 M9.5 3 H14.5 M12 3 V6 M18.2 6.8 L19.4 5.6",
        "clock": "M3.5 12 A8.5 8.5 0 1 0 20.5 12 A8.5 8.5 0 1 0 3.5 12 M12 7.2 V12.2 L15.4 14.2",
        "moon": "M19.5 14.6 A8 8 0 1 1 9.4 4.5 A6.4 6.4 0 0 0 19.5 14.6 Z",
        "sun": "M8 12 A4 4 0 1 0 16 12 A4 4 0 1 0 8 12 M12 2.5 V4.5 M12 19.5 V21.5 M2.5 12 H4.5 M19.5 12 H21.5 M5.3 5.3 L6.7 6.7 M17.3 17.3 L18.7 18.7 M5.3 18.7 L6.7 17.3 M17.3 6.7 L18.7 5.3",
        "power": "M7.4 6.6 A7.5 7.5 0 1 0 16.6 6.6 M12 3.5 V11.5",
        "stop": "M7.5 7.5 H16.5 V16.5 H7.5 Z",
        "menu": "M9.5 7 H19.5 M9.5 12 H19.5 M9.5 17 H19.5 M4.5 7 H4.6 M4.5 12 H4.6 M4.5 17 H4.6",
        "terminal": "M5 4.5 H19 A2.5 2.5 0 0 1 21.5 7 V17 A2.5 2.5 0 0 1 19 19.5 H5 A2.5 2.5 0 0 1 2.5 17 V7 A2.5 2.5 0 0 1 5 4.5 Z M7 9.5 L10 12 L7 14.5 M12.5 15 H17",
        "chevronleft": "M15.5 5 L8.5 12 L15.5 19",
        "speakermute": "M3.5 9.5 H7 L11.5 5.5 V18.5 L7 14.5 H3.5 Z M15.5 9.5 L20.5 14.5 M20.5 9.5 L15.5 14.5",
        "fullscreen": "M4 9 V4 H9 M15 4 H20 V9 M20 15 V20 H15 M9 20 H4 V15",
        "fill": "M5 5.5 H19 A2 2 0 0 1 21 7.5 V16.5 A2 2 0 0 1 19 18.5 H5 A2 2 0 0 1 3 16.5 V7.5 A2 2 0 0 1 5 5.5 Z M7.5 12 H16.5 M9.5 10 L7.5 12 L9.5 14 M14.5 10 L16.5 12 L14.5 14",
        "fit": "M5 5.5 H19 A2 2 0 0 1 21 7.5 V16.5 A2 2 0 0 1 19 18.5 H5 A2 2 0 0 1 3 16.5 V7.5 A2 2 0 0 1 5 5.5 Z M6.5 12 H10.5 M13.5 12 H17.5 M8.5 10 L10.5 12 L8.5 14 M15.5 10 L13.5 12 L15.5 14",
        "unfullscreen": "M9 4 V9 H4 M20 9 H15 V4 M15 20 V15 H20 M4 15 H9 V20",
        "chevronright": "M8.5 5 L15.5 12 L8.5 19",
        "speaker": "M3.5 9.5 H7 L11.5 5.5 V18.5 L7 14.5 H3.5 Z",
        "wave1": "M15 9.5 A3.6 3.6 0 0 1 15 14.5",
        "wave2": "M17.5 7.2 A6.8 6.8 0 0 1 17.5 16.8",
        "wave3": "M20 5 A10 10 0 0 1 20 19",
        "mute": "M15.5 9.5 L20.5 14.5 M20.5 9.5 L15.5 14.5",
        "info": "M3 12 A9 9 0 1 0 21 12 A9 9 0 1 0 3 12 M12 11 V16.5 M12 7.5 H12.05",
        "grip": "M5 8 H19 M5 12 H19 M5 16 H19",
        "check": "M5.5 12.5 L10 17 L18.5 7.5",
        "backspace": "M9 5.5 H19 A2 2 0 0 1 21 7.5 V16.5 A2 2 0 0 1 19 18.5 H9 L3 12 Z M11.5 9.5 L16.5 14.5 M16.5 9.5 L11.5 14.5",
        "return": "M19.5 5 V12.5 A2 2 0 0 1 17.5 14.5 H5 M9 10.5 L5 14.5 L9 18.5",
        "shift": "M12 3.5 L20.5 12.5 H15.5 V20 H8.5 V12.5 H3.5 Z",
        "shiftfill": "M12 3.5 L20.5 12.5 H15.5 V20 H8.5 V12.5 H3.5 Z",
        "capslock": "M12 3.5 L20.5 11.5 H15.5 V16 H8.5 V11.5 H3.5 Z M8.5 20 H15.5",
        "arrowup": "M12 19 V5.5 M6 11.5 L12 5.5 L18 11.5",
        "arrowdown": "M12 5 V18.5 M6 12.5 L12 18.5 L18 12.5",
        "arrowleft": "M19 12 H5.5 M11.5 6 L5.5 12 L11.5 18",
        "arrowright": "M5 12 H18.5 M12.5 6 L18.5 12 L12.5 18",
        "tab": "M3.5 12 H16.5 M11.5 7 L16.5 12 L11.5 17 M20.5 6 V18",
        "pscross": "M7 7 L17 17 M17 7 L7 17",
        "pscircle": "M6.5 12 A5.5 5.5 0 1 0 17.5 12 A5.5 5.5 0 1 0 6.5 12",
        "pssquare": "M7 7 H17 V17 H7 Z",
        "pstriangle": "M12 6 L18 16.5 H6 Z",
        "dpad": "M9.5 3.5 H14.5 V9.5 H20.5 V14.5 H14.5 V20.5 H9.5 V14.5 H3.5 V9.5 H9.5 Z",
        "palette": "M12 3.5 A8.5 8.5 0 0 0 12 20.5 C13.7 20.5 14.2 19.3 13.6 18.2 C12.8 16.8 13.6 15.3 15.2 15.3 H17.2 C19.2 15.3 20.5 14 20.5 12 C20.5 7.2 16.6 3.5 12 3.5 Z M7.7 12.6 H7.75 M9.4 8.5 H9.45 M14.2 7.8 H14.25",
        "playcircle": "M3.5 12 A8.5 8.5 0 1 0 20.5 12 A8.5 8.5 0 1 0 3.5 12 M10.2 8.7 V15.3 L15.6 12 Z",
        "pad": "M7.6 6.5 H16.4 C18.9 6.5 20.3 8.2 20.8 10.8 L21.6 15.2 C22 17.7 19.1 19 17.5 17 L15.6 14.6 H8.4 L6.5 17 C4.9 19 2 17.7 2.4 15.2 L3.2 10.8 C3.7 8.2 5.1 6.5 7.6 6.5 Z M8.3 9 V12 M6.8 10.5 H9.8 M15 11.8 H15.05 M17 9.4 H17.05",
        "play": "M8 5.5 V18.5 L18.5 12 Z",
        "pause": "M8 5.5 V18.5 M16 5.5 V18.5",
        "back10": "M4.5 12 A7.5 7.5 0 1 0 7 6.4 M7 2.8 V6.6 H10.8",
        "fwd10": "M19.5 12 A7.5 7.5 0 1 1 17 6.4 M17 2.8 V6.6 H13.2",
        "subtitles": "M3.5 5.5 H20.5 V18.5 H3.5 Z M6.5 14.5 H11 M13 14.5 H17.5 M6.5 11 H9 M11 11 H17.5",
        "wifioff": "M2.5 9 A14 14 0 0 1 21.5 9 M5.5 12.3 A9.5 9.5 0 0 1 18.5 12.3 M8.6 15.6 A5 5 0 0 1 15.4 15.6 M11.9 19.3 L12.1 19.3 M4 3.5 L20 20.5",
        "search": "M4 10.5 A6.5 6.5 0 1 0 17 10.5 A6.5 6.5 0 1 0 4 10.5 M15.3 15.3 L20.5 20.5",
        "gear": "M19.07 9.81 L21.41 10.09 L21.41 13.91 L19.07 14.19 A7.4 7.4 0 0 1 18.55 15.45 L20.00 17.30 L17.30 20.00 L15.45 18.55 A7.4 7.4 0 0 1 14.19 19.07 L13.91 21.41 L10.09 21.41 L9.81 19.07 A7.4 7.4 0 0 1 8.55 18.55 L6.70 20.00 L4.00 17.30 L5.45 15.45 A7.4 7.4 0 0 1 4.93 14.19 L2.59 13.91 L2.59 10.09 L4.93 9.81 A7.4 7.4 0 0 1 5.45 8.55 L4.00 6.70 L6.70 4.00 L8.55 5.45 A7.4 7.4 0 0 1 9.81 4.93 L10.09 2.59 L13.91 2.59 L14.19 4.93 A7.4 7.4 0 0 1 15.45 5.45 L17.30 4.00 L20.00 6.70 L18.55 8.55 A7.4 7.4 0 0 1 19.07 9.81 Z M9 12 A3 3 0 1 0 15 12 A3 3 0 1 0 9 12",
        "undo": "M8.5 5 L4.5 9 L8.5 13 M4.5 9 H14 A5.5 5.5 0 0 1 14 20 H8",
        "plus": "M12 5 V19 M5 12 H19",
        "minus": "M5 12 H19",
        "list": "M8.5 7 H19.5 M8.5 12 H19.5 M8.5 17 H19.5 M4.5 7 H4.6 M4.5 12 H4.6 M4.5 17 H4.6",
        "bolt": "M13 3 L5.5 13.5 H11.5 L10.5 21 L18.5 10.5 H12.5 Z",
        "hourglass": "M7 3.5 H17 M7 20.5 H17 M8 3.5 C8 9 16 9 16 12 C16 15 8 15 8 20.5 M16 3.5 C16 9 8 9 8 12",
        "trash": "M4.5 6.5 H19.5 M9.5 6.5 V4.5 H14.5 V6.5 M6.5 6.5 L7.5 20 H16.5 L17.5 6.5",
        "eye": "M2.5 12 C5 7 9 5 12 5 C15 5 19 7 21.5 12 C19 17 15 19 12 19 C9 19 5 17 2.5 12 Z M9.5 12 A2.5 2.5 0 1 0 14.5 12 A2.5 2.5 0 1 0 9.5 12",
        "copy": "M8.5 8.5 H18.5 V19.5 H8.5 Z M5.5 15.5 V4.5 H15.5",
        "person": "M8 8 A4 4 0 1 0 16 8 A4 4 0 1 0 8 8 M4.5 20.5 C5.5 16 8.5 14 12 14 C15.5 14 18.5 16 19.5 20.5",
        "forward": "M4.5 6 L12 12 L4.5 18 Z M12 6 L19.5 12 L12 18 Z",
        "rewind": "M19.5 6 L12 12 L19.5 18 Z M12 6 L4.5 12 L12 18 Z",
        "next": "M5.5 6 L14.5 12 L5.5 18 Z M18.5 6 V18",
        "audio": "M3.5 9.5 H7 L11.5 5.5 V18.5 L7 14.5 H3.5 Z M15 9.5 A3.6 3.6 0 0 1 15 14.5 M17.5 7.2 A6.8 6.8 0 0 1 17.5 16.8",
        // the match button: help (a question mark in a ring; a speech bubble read as subtitles, user)
        "feedback": "M3 12 A9 9 0 1 0 21 12 A9 9 0 1 0 3 12 M9.3 9.4 A2.8 2.8 0 1 1 13.4 11.9 C12.5 12.4 12 13 12 13.9 V14.2 M12 17 H12.05",
        "checkcircle": "M3 12 A9 9 0 1 0 21 12 A9 9 0 1 0 3 12 M8 12.2 L10.8 15 L16 9.4",
        // setup's lines: an address online, a file here, a key, an extension
        // cast: a screen with waves from its corner (android's cast mark)
        "cast": "M3.5 9 V6.5 A1.5 1.5 0 0 1 5 5 H19 A1.5 1.5 0 0 1 20.5 6.5 V17.5 A1.5 1.5 0 0 1 19 19 H13.5 M3.5 19 H3.6 M3.5 15.5 A3.5 3.5 0 0 1 7 19 M3.5 12 A7 7 0 0 1 10.5 19",
        "globe": "M3.5 12 A8.5 8.5 0 1 0 20.5 12 A8.5 8.5 0 1 0 3.5 12 M3.5 12 H20.5 M12 3.5 C8.6 7 8.6 17 12 20.5 M12 3.5 C15.4 7 15.4 17 12 20.5",
        "doc": "M6.5 3.5 H13.5 L18.5 8.5 V20.5 H6.5 Z M13.5 3.5 V8.5 H18.5",
        "key": "M3.5 16 A4 4 0 1 0 11.5 16 A4 4 0 1 0 3.5 16 M10.4 13.1 L19.5 4 M16.5 7 L19 9.5 M13.8 9.7 L15.8 11.7",
        "camera": "M4.5 7.5 H8 L9.5 5 H14.5 L16 7.5 H19.5 A1.5 1.5 0 0 1 21 9 V17.5 A1.5 1.5 0 0 1 19.5 19 H4.5 A1.5 1.5 0 0 1 3 17.5 V9 A1.5 1.5 0 0 1 4.5 7.5 Z M8.5 13 A3.5 3.5 0 1 0 15.5 13 A3.5 3.5 0 1 0 8.5 13",
        "gauge": "M5.4 18 A8.8 8.8 0 1 1 18.6 18 M12 13 L15.8 8.6 M12 13 H12.05",
        "puzzle": "M5 8 H9.2 A2.3 2.3 0 1 1 13.8 8 H18 V11.7 A2.3 2.3 0 1 1 18 16.3 V20 H5 Z",
        "folder": "M3.5 7.5 A2 2 0 0 1 5.5 5.5 H9.5 L11.5 7.5 H18.5 A2 2 0 0 1 20.5 9.5 V16.5 A2 2 0 0 1 18.5 18.5 H5.5 A2 2 0 0 1 3.5 16.5 Z",
        "server": "M4.5 5 H19.5 V10.5 H4.5 Z M4.5 13.5 H19.5 V19 H4.5 Z M8 7.8 H8.01 M8 16.2 H8.01",
        "film": "M4 5.5 H20 V18.5 H4 Z M8 5.5 V18.5 M16 5.5 V18.5 M4 9.8 H8 M4 14.2 H8 M16 9.8 H20 M16 14.2 H20",
        "sliders": "M5 4.5 V19.5 M12 4.5 V19.5 M19 4.5 V19.5 M3 14.5 H7 M10 8.5 H14 M17 15.5 H21",
        "sync": "M19.5 9.5 A7.6 7.6 0 0 0 5.5 7.6 M4.5 14.5 A7.6 7.6 0 0 0 18.5 16.4 M5 3.5 V7.8 H9.3 M19 20.5 V16.2 H14.7",
        "spark": ""
    })
    // a spark: rays of uneven length around a point
    function spark() {
        var out = "", lens = [8.6, 6.4, 8.9, 7.0, 8.2, 6.2, 8.8, 6.8, 8.0, 7.2, 8.7, 6.6]
        for (var i = 0; i < lens.length; ++i) {
            var a = i / lens.length * Math.PI * 2 - Math.PI / 2 + 0.13
            out += "M" + (12 + Math.cos(a) * 2.2).toFixed(2) + " " + (12 + Math.sin(a) * 2.2).toFixed(2) +
                   " L" + (12 + Math.cos(a) * lens[i]).toFixed(2) + " " + (12 + Math.sin(a) * lens[i]).toFixed(2) + " "
        }
        return out
    }
    readonly property string d: name === "spark" ? spark() : (paths[name] || "")
    readonly property bool filled: name === "speaker" || name === "forward" || name === "rewind" || name === "stop" || name === "moon" || name === "shiftfill" || name === "capslock"
                                  || name === "play" || name === "bolt" || name === "forward" || name === "rewind" || name === "next"

    Shape {
        anchors.centerIn: parent
        width: 24; height: 24
        scale: Math.min(sym.width, sym.height) / 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: sym.color
            strokeWidth: sym.name === "spark" ? 2.3 : sym.weight
            fillColor: sym.filled ? sym.color : "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: sym.d }
        }
    }
}
