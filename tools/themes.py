#!/usr/bin/env python3
"""themes/themes.json -> the theme lists of the three apps. run it after editing the list; --check only
tells whether they're up to date. the first theme is the default (and what an unknown id falls back to).

a theme: top and deep (the backdrop, top to bottom), the accent's hue (a full colour: the app icon wears it,
the apps get pastels of it), and for a gradient its two hues with the css angle. plain: no desktop picture shows through it. noonix wears the app's own
icon, the others get one in their hues. they fail here when text on them wouldn't read."""
import json, math, re, sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent


def rgb(h):
    return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))


def hexa(c):
    return "#%02x%02x%02x" % tuple(round(max(0, min(255, x))) for x in c)


def mix(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def lum(c):
    v = [x / 255 / 12.92 if x / 255 <= .04045 else ((x / 255 + .055) / 1.055) ** 2.4 for x in c]
    return .2126 * v[0] + .7152 * v[1] + .0722 * v[2]


def contrast(a, b):
    x, y = sorted((lum(a), lum(b)), reverse=True)
    return (x + .05) / (y + .05)


def lch(h):
    r, g, b = (c / 255 / 12.92 if c / 255 <= .04045 else ((c / 255 + .055) / 1.055) ** 2.4 for c in rgb(h))
    l = (.4122214708 * r + .5363325363 * g + .0514459929 * b) ** (1 / 3)
    m = (.2119034982 * r + .6806995451 * g + .1073969566 * b) ** (1 / 3)
    s = (.0883024619 * r + .2817188376 * g + .6299787005 * b) ** (1 / 3)
    a = 1.9779984951 * l - 2.428592205 * m + .4505937099 * s
    b = .0259040371 * l + .7827717662 * m - .808675766 * s
    return .2104542553 * l + .793617785 * m - .0040720468 * s, math.hypot(a, b), math.atan2(b, a)


def oklch(L, C, h):
    def lin(C):
        a, b = C * math.cos(h), C * math.sin(h)
        l, m, s = (L + .3963377774 * a + .2158037573 * b) ** 3, (L - .1055613458 * a - .0638541728 * b) ** 3, (L - .0894841775 * a - 1.291485548 * b) ** 3
        return (4.0767416621 * l - 3.3077115913 * m + .2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - .3413193965 * s,
                -.0041960863 * l - .7034186147 * m + 1.707614701 * s)
    # as colourful as srgb has it
    while C > 0 and not all(-.0005 <= v <= 1.0005 for v in lin(C)):
        C -= .004
    return hexa(255 * (12.92 * v if v <= .0031308 else 1.055 * v ** (1 / 2.4) - .055) for v in (max(0, min(1, x)) for x in lin(max(0, C))))


def plate(t):
    """light, middle, dark: today's pink steps, in the theme's hues. a darker theme's are darker by as much, so
    its icon isn't its brighter neighbour's"""
    _, C, h = lch(t["accent"])
    h2 = lch(t["c2"])[2] if t["two"] else h
    # the short way round
    d = (h2 - h + math.pi) % (2 * math.pi) - math.pi
    k = C / .15
    dim = min(1, lch(t["c1"])[0] / .36)
    return [oklch(.80 * dim, .115 * k, h), oklch(.64 * dim, .165 * k, h + d * .45), oklch(.46 * dim, .15 * k, h + d)]


def pastels(seed):
    """the same lightness in every theme, so none is louder: accent (small things), soft (a big button: white with
    a hint of it), fill (behind a white knob)"""
    _, C, h = lch(seed)
    k = min(1, C / .12)
    return dict(accent=oklch(.835, .078 * k, h), soft=oklch(.95, .024 * k, h), fill=oklch(.665, .092 * k, h))


WHITE, INK = (255, 255, 255), rgb("#1c1c1e")


def load():
    out, bad = [], []
    for t in json.loads((root / "themes/themes.json").read_text()):
        top, deep, tones = rgb(t["top"]), rgb(t["deep"]), pastels(t["accent"])
        accent = rgb(tones["accent"])
        two = "hues" in t
        wide = t.get("wide") or [hexa(mix(deep, top, .68)), hexa(mix((0, 0, 0), deep, .28))]
        c1, c2 = t["hues"] if two else (t["top"], t["top"])
        r = dict(id=t["id"], name=t["name"], sr=t["sr"], two=two, plain=t.get("plain", False), c1=c1, c2=c2, angle=t.get("angle", 180), top=t["top"],
                 deep=t["deep"], wideTop=t["top"] if two else wide[0], wideEnd=t["deep"] if two else wide[1],
                 **tones)
        for ground in {c1, c2, t["top"], t["deep"]}:
            g = rgb(ground)
            for what, c, least in (("text", WHITE, 7), ("second text", mix(g, WHITE, .66), 4.5), ("hints", mix(g, WHITE, .42), 2.6),
                                   ("accent", accent, 4.5), ("danger", rgb("#ff6f7d"), 3.4)):
                k = contrast(c, g)
                if k < least:
                    bad.append(f"{t['id']}: {what} on {ground} is {k:.2f}, under {least}")
        if contrast(INK, accent) < 7:
            bad.append(f"{t['id']}: the ink doesn't read on its accent")
        r["icon"] = t.get("icon") or plate(dict(r, accent=t["accent"]))
        out.append(r)
    ids = [t["id"] for t in out]
    if len(set(ids)) != len(ids):
        bad.append("two themes with one id")
    if bad:
        sys.exit("\n".join(bad))
    return out


NOTE = "made by tools/themes.py from themes/themes.json"


def qml(ts):
    rows = ",\n".join("    " + json.dumps(t, ensure_ascii=False) for t in ts)
    return f"""// {NOTE}
.pragma library
var list = [
{rows}
]
// an unknown one (removed since) is the default
function get(id) {{ for (var i = 0; i < list.length; ++i) if (list[i].id === id) return list[i]; return list[0] }}
"""


def swift(ts):
    def c(h):
        return "0x" + h[1:]
    rows = ",\n".join(
        f'        .init(id: "{t["id"]}", name: "{t["name"]}", sr: "{t["sr"]}", two: {str(t["two"]).lower()}, plain: {str(t["plain"]).lower()}, angle: {t["angle"]}, '
        f'c1: {c(t["c1"])}, c2: {c(t["c2"])}, top: {c(t["top"])}, deep: {c(t["deep"])}, wideTop: {c(t["wideTop"])}, wideEnd: {c(t["wideEnd"])}, '
        f'accent: {c(t["accent"])}, soft: {c(t["soft"])}, fill: {c(t["fill"])}, icon: [{", ".join(map(c, t["icon"]))}])' for t in ts)
    return f"""// {NOTE}
extension Look {{
    static let all: [Look] = [
{rows},
    ]
}}
"""


def ts_(ts):
    rows = ",\n".join("    " + json.dumps({k: v for k, v in t.items() if k not in ("icon", "plain")}, ensure_ascii=False) for t in ts)
    return f"""// {NOTE}
export interface Theme {{
    id: string, name: string, sr: string, two: boolean, c1: string, c2: string, angle: number
    top: string, deep: string, wideTop: string, wideEnd: string, accent: string, soft: string, fill: string
}}
export const themes: Theme[] = [
{rows},
]
"""


def css(t):
    """style.css with the default's colours: what's there before ui/theme.ts has run"""
    d = rgb(t["deep"])
    wall = (f"linear-gradient(to bottom, rgba({','.join(map(str, d))},0), rgba({','.join(map(str, d))},0.82)), linear-gradient({t['angle']}deg, {t['c1']} 8%, {t['c2']} 92%)"
            if t["two"] else f"linear-gradient(to bottom, {t['wideTop']}, {t['wideEnd']})")
    block = (f":root {{\n    --wall: {wall};\n    --deep: {t['deep']}; --deep-rgb: {','.join(map(str, d))}; --card: {hexa(mix(d, WHITE, .105))};\n"
             f"    --accent: {t['accent']}; --soft: {t['soft']}; --fill: {t['fill']};\n}}")
    return re.sub(r":root \{.*?\n\}", lambda _: block, (root / "tv/static/style.css").read_text(), count=1, flags=re.S)


def main():
    ts, stale = load(), []
    for path, text in (("tv/static/style.css", css(ts[0])), ("qml/Themes.js", qml(ts)), ("mac/Sources/NoonixTV/Themes.swift", swift(ts)), ("tv/src/data/themes.ts", ts_(ts))):
        p = root / path
        if p.is_file() and p.read_text() == text:
            continue
        stale.append(path)
        if "--check" not in sys.argv:
            p.write_text(text)
    if "--check" in sys.argv and stale:
        sys.exit("out of date, run tools/themes.py: " + ", ".join(stale))
    print(len(ts), "themes", "ok" if not stale else "written: " + ", ".join(stale))


if __name__ == "__main__":
    main()
