// nothing in a page or a list (qml Empty): three blank covers with its sign on the middle one, and a line of what goes there
import { h } from "./dom"
import { icon } from "./icons"

export function emptyEl(sym: string, title: string, detail: string): HTMLElement {
    return h("div.empty", null, h("div.ecovers", null, h("i.l"), h("i.r"), h("span.mid", null, icon(sym, 52))),
        h("div.setitle", { text: title }), detail ? h("div.sedetail", { text: detail }) : null)
}

/** grey lines where words will be, `widths` in px */
export function wordsSkeleton(cls: string, widths: number[]): HTMLElement {
    return h("div.words." + cls, null, ...widths.map(function (w) { return h("i", { style: "width:" + w + "px" }) }))
}
