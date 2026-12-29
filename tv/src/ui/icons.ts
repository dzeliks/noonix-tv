// line icons on the 24 grid (qml Symbol): drawn in the text colour
const paths: { [name: string]: string } = {
    check: "M5.5 12.5 L10 17 L18.5 7.5",
    dot: "M9 12 A3 3 0 1 0 15 12 A3 3 0 1 0 9 12 Z",
    play: "M8 5.5 V18.5 L18.5 12 Z",
    back10: "M4.5 12 A7.5 7.5 0 1 0 7 6.4 M7 2.8 V6.6 H10.8",
    plus: "M12 5 V19 M5 12 H19",
    list: "M8.5 7 H19.5 M8.5 12 H19.5 M8.5 17 H19.5 M4.5 7 H4.6 M4.5 12 H4.6 M4.5 17 H4.6",
    pause: "M8 5.5 V18.5 M16 5.5 V18.5",
    next: "M6 5.5 V18.5 L15.5 12 Z M18.5 5.5 V18.5",
    restart: "M4.5 12 A7.5 7.5 0 1 0 7 6.4 M7 2.8 V6.6 H10.8",
    minus: "M5 12 H19",
    grip: "M5 8 H19 M5 12 H19 M5 16 H19",
    film: "M4 5.5 H20 V18.5 H4 Z M8 5.5 V18.5 M16 5.5 V18.5 M4 9.8 H8 M4 14.2 H8 M16 9.8 H20 M16 14.2 H20",
    search: "M10.5 4 A6.5 6.5 0 1 0 10.5 17 A6.5 6.5 0 1 0 10.5 4 M15.3 15.3 L20 20",
    settings: "M19.07 9.81 L21.41 10.09 L21.41 13.91 L19.07 14.19 A7.4 7.4 0 0 1 18.55 15.45 L20.00 17.30 L17.30 20.00 L15.45 18.55 A7.4 7.4 0 0 1 14.19 19.07 L13.91 21.41 L10.09 21.41 L9.81 19.07 A7.4 7.4 0 0 1 8.55 18.55 L6.70 20.00 L4.00 17.30 L5.45 15.45 A7.4 7.4 0 0 1 4.93 14.19 L2.59 13.91 L2.59 10.09 L4.93 9.81 A7.4 7.4 0 0 1 5.45 8.55 L4.00 6.70 L6.70 4.00 L8.55 5.45 A7.4 7.4 0 0 1 9.81 4.93 L10.09 2.59 L13.91 2.59 L14.19 4.93 A7.4 7.4 0 0 1 15.45 5.45 L17.30 4.00 L20.00 6.70 L18.55 8.55 A7.4 7.4 0 0 1 19.07 9.81 Z M9 12 A3 3 0 1 0 15 12 A3 3 0 1 0 9 12",
    clock: "M12 3.5 A8.5 8.5 0 1 0 12 20.5 A8.5 8.5 0 1 0 12 3.5 M12 7.5 V12 L15 14",
    shift: "M12 4 L20 12.5 H15.5 V19 H8.5 V12.5 H4 Z",
    capslock: "M12 3 L20 11.5 H15.5 V16 H8.5 V11.5 H4 Z M8.5 20 H15.5",
    backspace: "M8.5 5.5 H20 V18.5 H8.5 L3 12 Z M11.5 9.5 L16.5 14.5 M16.5 9.5 L11.5 14.5",
    chevronleft: "M15.5 5 L8.5 12 L15.5 19",
    chevronright: "M8.5 5 L15.5 12 L8.5 19",
    fwd10: "M19.5 12 A7.5 7.5 0 1 1 17 6.4 M17 2.8 V6.6 H13.2",
    subtitles: "M3.5 5.5 H20.5 V18.5 H3.5 Z M6.5 14.5 H11 M13 14.5 H17.5 M6.5 11 H9 M11 11 H17.5",
    audio: "M3.5 9.5 H7 L11.5 5.5 V18.5 L7 14.5 H3.5 Z M15 9.5 A3.6 3.6 0 0 1 15 14.5 M17.5 7.2 A6.8 6.8 0 0 1 17.5 16.8",
    fill: "M5 5.5 H19 A2 2 0 0 1 21 7.5 V16.5 A2 2 0 0 1 19 18.5 H5 A2 2 0 0 1 3 16.5 V7.5 A2 2 0 0 1 5 5.5 Z M7.5 12 H16.5 M9.5 10 L7.5 12 L9.5 14 M14.5 10 L16.5 12 L14.5 14",
    fit: "M5 5.5 H19 A2 2 0 0 1 21 7.5 V16.5 A2 2 0 0 1 19 18.5 H5 A2 2 0 0 1 3 16.5 V7.5 A2 2 0 0 1 5 5.5 Z M6.5 12 H10.5 M13.5 12 H17.5 M8.5 10 L10.5 12 L8.5 14 M15.5 10 L13.5 12 L15.5 14",
    // the match button: help (a speech bubble read as subtitles, user)
    feedback: "M3 12 A9 9 0 1 0 21 12 A9 9 0 1 0 3 12 M9.3 9.4 A2.8 2.8 0 1 1 13.4 11.9 C12.5 12.4 12 13 12 13.9 V14.2 M12 17 H12.05",
    pscross: "M7 7 L17 17 M17 7 L7 17",
    pscircle: "M6.5 12 A5.5 5.5 0 1 0 17.5 12 A5.5 5.5 0 1 0 6.5 12",
    pssquare: "M7 7 H17 V17 H7 Z",
    pstriangle: "M12 6 L18 16.5 H6 Z",
    warning: "M12 4 L21 19.5 H3 Z M12 10 V14.5 M12 17 H12.05",
    wifioff: "M2.5 9 A14 14 0 0 1 21.5 9 M5.5 12.3 A9.5 9.5 0 0 1 18.5 12.3 M8.6 15.6 A5 5 0 0 1 15.4 15.6 M11.9 19.3 L12.1 19.3 M4 3.5 L20 20.5",
    info: "M3 12 A9 9 0 1 0 21 12 A9 9 0 1 0 3 12 M12 11 V16.5 M12 7.5 H12.05",
    // setup's and the sources' lines: what each does at a glance
    globe: "M3.5 12 A8.5 8.5 0 1 0 20.5 12 A8.5 8.5 0 1 0 3.5 12 M3.5 12 H20.5 M12 3.5 C8.6 7 8.6 17 12 20.5 M12 3.5 C15.4 7 15.4 17 12 20.5",
    puzzle: "M5 8 H9.2 A2.3 2.3 0 1 1 13.8 8 H18 V11.7 A2.3 2.3 0 1 1 18 16.3 V20 H5 Z",
    folder: "M3.5 7.5 A2 2 0 0 1 5.5 5.5 H9.5 L11.5 7.5 H18.5 A2 2 0 0 1 20.5 9.5 V16.5 A2 2 0 0 1 18.5 18.5 H5.5 A2 2 0 0 1 3.5 16.5 Z",
    person: "M8 8 A4 4 0 1 0 16 8 A4 4 0 1 0 8 8 M4.5 20.5 C5.5 16 8.5 14 12 14 C15.5 14 18.5 16 19.5 20.5",
    sync: "M19.5 9 A7.5 7.5 0 0 0 5.4 7.5 M4.5 15 A7.5 7.5 0 0 0 18.6 16.5 M19.5 4.5 V9 H15 M4.5 19.5 V15 H9",
    books: "M4 4.5 H8 V19.5 H4 Z M9.5 4.5 H13.5 V19.5 H9.5 Z M15 5.8 L18.6 4.8 L21 18.6 L17.4 19.6 Z",
    arrowdown: "M12 4.5 V18.5 M6 12.5 L12 18.5 L18 12.5",
    tv: "M3.5 5.5 H20.5 V17 H3.5 Z M8.5 20.5 H15.5",
    key: "M8 8 A4 4 0 1 0 8 16 A4 4 0 1 0 8 8 M12 12 H21 M17.5 12 V15.5",
    eye: "M2.5 12 C5 7 8.5 5 12 5 C15.5 5 19 7 21.5 12 C19 17 15.5 19 12 19 C8.5 19 5 17 2.5 12 Z M12 9.5 A2.5 2.5 0 1 0 12 14.5 A2.5 2.5 0 1 0 12 9.5",
}
const filled: { [name: string]: boolean } = { play: true, next: true, dot: true }

export function icon(name: string, size: number): HTMLElement {
    const el = document.createElement("span")
    el.className = "ico"
    el.innerHTML = "<svg width=\"" + size + "\" height=\"" + size + "\" viewBox=\"0 0 24 24\" fill=\""
        + (filled[name] ? "currentColor" : "none") + "\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\""
        + " stroke-linejoin=\"round\"><path d=\"" + paths[name] + "\"/></svg>"
    return el
}
