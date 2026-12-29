// what a screen can ask of the app: other screens, playback, a menu
import { Action } from "../keys"
import * as tmdb from "../data/tmdb"
import { Stream } from "../data/sources"

export interface Screen {
    el: HTMLElement
    action(a: Action): boolean
    /** back on top after the screen over it closed */
    shown?(): void
    /** another screen came over it */
    covered?(): void
    /** gone for good: timers stop */
    closed?(): void
    /** the browser version: a click (or a right click, "menu") on t. true: done here, "back": as the back key,
     *  false: nothing there */
    point?(t: HTMLElement, how: "click" | "menu"): boolean | "back"
    /** the browser version: typed on a real keyboard ("\b" backspace, "\n" enter) or pasted; false: not here */
    text?(s: string): boolean
}

/** a title to play: a movie, or one episode of a show */
export interface PlayReq {
    item: tmdb.Item
    imdb?: string | null
    season?: number
    episode?: number
    episodeTitle?: string
    /** seconds in; undefined: where it was left */
    start?: number
    /** the source picked, and the ones to fall back on after it */
    stream?: Stream
    list?: Stream[]
    /** picked by hand in the sources list: kept as the title's file once it plays (core playback picked) */
    picked?: boolean
}

export interface MenuEntry {
    label: string
    icon?: string
    run(): void
}

/** a menu placed by its bottom left corner (the player's pickers, above its buttons) */
export interface MenuAt {
    left: number
    bottom: number
}

/** a card's place on the 1080 page: its menu opens there */
export interface Box { x: number; y: number; w: number; h: number }

/** what the home shell holds under its bar: a screen that takes the focus and gives it back */
export interface Page extends Screen {
    /** the focus comes in from the bar; false: nothing here to land on */
    enter(): boolean
    /** it went back up to the bar */
    leave(): void
}

export interface App {
    open(it: tmdb.Item): void
    play(req: PlayReq): void
    sources(req: PlayReq): void
    /** a small list over the screen (ok held) */
    menu(title: string, entries: MenuEntry[], at?: MenuAt, card?: Box): void
    push(s: Screen, over: boolean): void
    /** closes the top screen */
    pop(): void
    /** a short note top right; with undo: ok held while it shows runs it */
    toast(text: string, undo?: () => void): void
}
