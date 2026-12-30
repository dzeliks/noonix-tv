// a question over everything, two answers: leave noonix tv? allow torrents? (the safe answer is
// focused, so a stray ok or back is harmless)
import { h, nextFrame } from "./dom"
import { icon } from "./icons"
import * as frost from "./frost"
import { tr } from "../i18n"
import { Action } from "../keys"
import { Screen } from "./app"

/** what something is or does, a symbol in front: a line of a card's list */
export interface Fact { sym: string; text: string; sub?: string; warn?: boolean }

/** a card over everything: a symbol, the question, a few paragraphs or a list of facts; yes/no: the button labels, no is lit unless yesFirst */
export function askPrompt(question: string, lines: (string | Fact)[], yes: string, no: string, onYes: () => void, onNo: () => void, symbol?: string, yesFirst?: boolean): Screen {
    let choice = yesFirst ? 0 : 1
    const yesBtn = h("div.button", { text: yes })
    const noBtn = h("div.button", { text: no })
    const paras: HTMLElement[] = [], facts: HTMLElement[] = []
    lines.forEach(function (l) {
        if (typeof l === "string") paras.push(h("div.pline", { text: l }))
        else facts.push(h("div.pfact" + (l.warn ? ".warn" : ""), null, icon(l.sym, 32),
            h("div.ftext", null, h("div", { text: l.text }), l.sub ? h("div.fsub", { text: l.sub }) : null)))
    })
    const el = h("div.prompt.card", null,
        h("div.box" + (facts.length > 5 ? ".many" : ""), null, symbol ? h("div.psym", null, icon(symbol, 46)) : null, h("div.question", { text: question }),
            paras.length ? h("div.ptext", null, ...paras) : null, facts.length ? h("div.pfacts", null, ...facts) : null,
            h("div.buttons", null, yesBtn, noBtn)))
    const light = function () {
        yesBtn.className = "button" + (choice === 0 ? " lit" : "")
        noBtn.className = "button" + (choice === 1 ? " lit" : "")
    }
    light()
    frost.glass(el)
    nextFrame(function () { el.className += " in" })
    const close = function (then: () => void) {
        el.className = el.className.replace(" in", "")
        setTimeout(function () { if (el.parentNode) el.parentNode.removeChild(el) }, 200)
        then()
    }
    return {
        el,
        point(t: HTMLElement): boolean | "back" {
            if (yesBtn.contains(t)) close(onYes)
            else if (noBtn.contains(t)) close(onNo)
            else if (!el.firstChild || !el.firstChild.contains(t)) return "back"
            return true
        },
        action(a: Action): boolean {
            if (a === "left") choice = 0
            else if (a === "right") choice = 1
            else if (a === "ok") close(choice === 0 ? onYes : onNo)
            else if (a === "back") close(onNo)
            light()
            return true
        },
    }
}

export function exitPrompt(leave: () => void, stay: () => void): Screen {
    return askPrompt(tr("Exit Noonix TV?"), [], tr("Exit"), tr("Stay"), leave, stay, "power")
}
