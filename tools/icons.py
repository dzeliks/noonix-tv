#!/usr/bin/env python3
"""the app icon in every theme's colours (themes/themes.json), for people who change it on their phone:
  icons.py android       android/res + the launcher aliases in AndroidManifest.xml (checked in)
  icons.py ios CATALOG   <name>.appiconset in an asset catalog (mac/ios.sh does it at build time, on a mac)
  icons.py qml           the pictures in the picker (checked in)
  icons.py svg DIR       one svg each, to look at
white stays white and themes keep their colour in dark mode. dyn_<theme>: the theme's by day, today's dark
one by night. the first one, noonix, is the app's own icon and never changes"""
import json, shutil, subprocess, sys, tempfile
from pathlib import Path
from xml.etree import ElementTree as ET

sys.path.insert(0, str(Path(__file__).resolve().parent))
import themes as T

root = T.root
PINK = ["#FF9BCF", "#F0559F", "#B8246E"]
DARK = ["#4A4A50", "#2E2E33", "#1C1C20"]
WHITE = ["#FFFFFF", "#FAFAFC", "#ECECF1"]
GONE = ["rose"]                               # themes there were
MIDDLE = .55                                  # where the middle colour sits
kitty = (root / "mac/Resources/AppIcon.icon/Assets/kitty.svg").read_text()


def pink_kitty():
    """on white the white kitty would be gone: it takes the pink"""
    s = kitty.replace('<stop offset="0" stop-color="#FFFFFF"/>\n      <stop offset="1" stop-color="#FFE6F2"/>',
                      '<stop offset="0" stop-color="#FF9BCF"/>\n      <stop offset="1" stop-color="#F56BAC"/>')
    for a, b in (('stroke="#FFFFFF"', 'stroke="#FF9BCF"'), ("#FFF4FA", "#FF8DC6"), ("#FF7DBA", "#FFFFFF"), ("#FFB3D6", "#FFE3F1"),
                 ("#FF6FAE", "#C42A78"), ("#E9A3C6", "#FFD9EC"), ("#FF9CCB", "#FFFFFF")):
        s = s.replace(a, b)
    return s


def black(plate):
    """oled's: no light on it"""
    return set(plate) == {"#000000"}


def icons():
    """id, plate, plate at night, kitty"""
    ts = T.load()
    out = [("noonix", PINK, PINK, "kitty"), ("white", WHITE, WHITE, "kitty_pink")]
    out += [(t["id"], t["icon"], t["icon"], "kitty") for t in ts if t["id"] != "noonix"]
    return out + [("dyn_" + t["id"], t["icon"], DARK, "kitty") for t in ts]


# ---- android: adaptive icons, all vectors (a few kb for the lot)
A = 'xmlns:android="http://schemas.android.com/apk/res/android"'


def num(x):
    return f"{x:.3f}".rstrip("0").rstrip(".")


def circle(cx, cy, rx, ry):
    return f"M{num(cx - rx)},{num(cy)}a{num(rx)},{num(ry)} 0 1,0 {num(2 * rx)},0a{num(rx)},{num(ry)} 0 1,0 {num(-2 * rx)},0z"


def vector(svg_text, shade):
    """the kitty's svg as a vector drawable: it only has lines, circles, ellipses, one rounded rect and paths"""
    ns = "{http://www.w3.org/2000/svg}"
    tree = ET.fromstring(svg_text)
    stops = [s.get("stop-color") for g in tree.iter(ns + "linearGradient") if g.get("id") == "face" for s in g]
    out = []

    def attr(e, up, k):
        return e.get(k) or up.get(k)

    def path(d, e, up, plain=None):
        fill, stroke = attr(e, up, "fill"), attr(e, up, "stroke")
        a = ""
        if stroke and not plain:
            a += f' android:strokeColor="{stroke}" android:strokeWidth="{attr(e, up, "stroke-width")}"'
            a += "".join(f' android:stroke{n}="{attr(e, up, k)}"' for k, n in (("stroke-linecap", "LineCap"), ("stroke-linejoin", "LineJoin")) if attr(e, up, k))
        if e.get("opacity"):
            a += f' android:fillAlpha="{e.get("opacity")}"'
        if plain:
            out.append(f'        <path android:pathData="{d}" android:fillColor="{plain}"{a}/>')
        elif fill and fill.startswith("url"):
            y0, y1 = (310, 520) if e.tag == ns + "path" else (410, 810)
            out.append(f'''        <path android:pathData="{d}"{a}>
            <aapt:attr name="android:fillColor"><gradient android:type="linear" android:startX="512" android:startY="{y0}" android:endX="512" android:endY="{y1}" android:startColor="{stops[0]}" android:endColor="{stops[1]}"/></aapt:attr>
        </path>''')
        else:
            out.append(f'        <path android:pathData="{d}"' + (f' android:fillColor="{fill}"' if fill and fill != "none" else "") + a + "/>")

    def shape(e):
        g = lambda k: float(e.get(k))
        t = e.tag.replace(ns, "")
        if t == "path":
            return e.get("d")
        if t == "line":
            return f"M{num(g('x1'))},{num(g('y1'))}L{num(g('x2'))},{num(g('y2'))}"
        if t == "circle":
            return circle(g("cx"), g("cy"), g("r"), g("r"))
        if t == "ellipse":
            return circle(g("cx"), g("cy"), g("rx"), g("ry"))
        if t == "rect":
            x, y, w, h, r = g("x"), g("y"), g("width"), g("height"), g("rx")
            return (f"M{num(x + r)},{num(y)}h{num(w - 2 * r)}a{num(r)},{num(r)} 0 0,1 {num(r)},{num(r)}v{num(h - 2 * r)}a{num(r)},{num(r)} 0 0,1 {num(-r)},{num(r)}"
                    f"h{num(2 * r - w)}a{num(r)},{num(r)} 0 0,1 {num(-r)},{num(-r)}v{num(2 * r - h)}a{num(r)},{num(r)} 0 0,1 {num(r)},{num(-r)}z")
        raise SystemExit("icons.py doesn't know <" + t + ">")

    for e in tree:
        if e.tag == ns + "defs":
            continue
        if e.tag == ns + "g":
            if (e.get("fill") or "").startswith("url"):
                # the head's own soft shadow under it
                out.append(f'        <group android:translateY="20">')
                for k in e:
                    out.append(f'            <path android:pathData="{shape(k)}" android:fillColor="{shade}" android:strokeColor="{shade}" android:strokeWidth="{k.get("stroke-width") or 0}" android:strokeLineJoin="round"/>')
                out.append("        </group>")
            for k in e:
                path(shape(k), k, e)
        else:
            path(shape(e), e, {})
    body = "\n".join(out)
    # 108 units, the middle 72 show: the drawing fills those, a touch smaller so round masks leave the antennas room
    k = 72 / 1024 * .94
    return f"""<?xml version="1.0" encoding="utf-8"?>
<vector {A} xmlns:aapt="http://schemas.android.com/aapt" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">
    <group android:scaleX="{k:.5f}" android:scaleY="{k:.5f}" android:translateX="{54 - 512 * k:.3f}" android:translateY="{54 - 500 * k:.3f}">
{body}
    </group>
</vector>
"""


def plate_xml(p, shine):
    return f"""<?xml version="1.0" encoding="utf-8"?>
<vector {A} xmlns:aapt="http://schemas.android.com/aapt" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">
    <path android:pathData="M0,0h108v108h-108z">
        <aapt:attr name="android:fillColor"><gradient android:type="linear" android:startX="18" android:startY="18" android:endX="90" android:endY="90">
            <item android:offset="0" android:color="{p[0]}"/><item android:offset="{MIDDLE}" android:color="{p[1]}"/><item android:offset="1" android:color="{p[2]}"/>
        </gradient></aapt:attr>
    </path>
    <path android:pathData="M0,0h108v108h-108z">
        <aapt:attr name="android:fillColor"><gradient android:type="radial" android:centerX="40" android:centerY="31" android:gradientRadius="54" android:startColor="{shine}" android:endColor="#00FFFFFF"/></aapt:attr>
    </path>
</vector>
"""


def adaptive(plate, front):
    return f"""<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon {A}>
    <background android:drawable="@drawable/ic_plate_{plate}"/>
    <foreground android:drawable="@drawable/ic_{front}"/>
</adaptive-icon>
"""


def android():
    res = root / "android/res"
    files = {"drawable/ic_kitty.xml": vector(kitty, "#2E000000"), "drawable/ic_kitty_pink.xml": vector(pink_kitty(), "#14000000"),
             "drawable/ic_plate_night.xml": plate_xml(DARK, "#29FFFFFF")}
    names = []
    for id, day, night, front in icons():
        dyn = id.startswith("dyn_")
        if not dyn:
            files[f"drawable/ic_plate_{id}.xml"] = plate_xml(day, "#00FFFFFF" if black(day) else "#59FFFFFF")
        name = "ic_launcher" if id == "noonix" else "ic_" + id
        files[f"mipmap-anydpi-v26/{name}.xml"] = adaptive(id.replace("dyn_", ""), front)
        if dyn:
            files[f"mipmap-night-anydpi-v26/{name}.xml"] = adaptive("night", front)
        names.append((id, name))
    # what an earlier list left
    for d, pat in (("drawable", "ic_plate_*.xml"), ("drawable", "ic_kitty*.xml"), ("mipmap-anydpi-v26", "*.xml"), ("mipmap-night-anydpi-v26", "*.xml")):
        for f in (res / d).glob(pat):
            f.unlink()
    for path, text in files.items():
        (res / path).parent.mkdir(parents=True, exist_ok=True)
        (res / path).write_text(text)
    # the launcher's entries: one is on at a time. the first keeps the name the app always had, so the icon
    # already on a home screen stays. a gone theme's stay too, off and in noonix's icon: without the one
    # someone had on, an update would take the app off their launcher
    names += [("dyn_" * dyn + id, "ic_dyn_noonix" if dyn else "ic_launcher") for id in GONE for dyn in (0, 1)]
    pkg = "io.github.dzeliks.noonixtv"
    out = []
    for id, name in names:
        own = id == "noonix"
        cat = '\n                <category android:name="android.intent.category.LEANBACK_LAUNCHER" />' if own else ""
        out.append(f"""        <activity-alias
            android:name="{pkg}.{'NoonixActivity' if own else 'icon.' + id}"
            android:targetActivity="{pkg}.NoonixMain"
            android:label="Noonix TV"
            android:icon="@mipmap/{name}"
            android:enabled="{str(own).lower()}"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />{cat}
            </intent-filter>
            <meta-data android:name="android.app.lib_name" android:value="-- %%INSERT_APP_LIB_NAME%% --" />
            <meta-data android:name="android.app.arguments" android:value="-- %%INSERT_APP_ARGUMENTS%% --" />
        </activity-alias>
""")
    man = root / "android/AndroidManifest.xml"
    a, b = "        <!-- icons: tools/icons.py android -->\n", "        <!-- /icons -->\n"
    s = man.read_text()
    man.write_text(s[:s.index(a) + len(a)] + "".join(out) + s[s.index(b):])
    print(len(names), "android icons")


# ---- ios: icon composer files, the system draws the glass and the dark one
def ios(cat):
    """ordinary icon sets, light + dark, only in the sizes a home screen shows: a layered .icon brings 5 mb of
    pictures for ios before 26 each, whatever actool is told. each size says whose it is: a universal one is
    kept once for phones and once for tablets"""
    plates = {}
    tmp = Path(tempfile.mkdtemp())
    for id, day, night, front in icons():
        if id == "noonix":
            continue
        o = cat / f"{id}.appiconset"
        o.mkdir(parents=True, exist_ok=True)
        images = []
        for plate, look in ((day, {}), (night, {"appearances": [{"appearance": "luminosity", "value": "dark"}]})):
            key = (*plate, front)
            if key not in plates:
                plates[key] = tmp / f"{len(plates)}.png"
                src = plates[key].with_suffix(".svg")
                src.write_text(svg(plate, front, 0))
                subprocess.run(["sips", "-s", "format", "png", src, "--out", plates[key]], check=True, stdout=subprocess.DEVNULL)
            for px, size, scale, on in ((120, "60x60", "2x", "iphone"), (180, "60x60", "3x", "iphone"), (152, "76x76", "2x", "ipad"), (167, "83.5x83.5", "2x", "ipad")):
                f = f"{px}{'-dark' if look else ''}.png"
                subprocess.run(["sips", "-z", str(px), str(px), plates[key], "--out", o / f], check=True, stdout=subprocess.DEVNULL)
                images.append({"filename": f, "idiom": on, "size": size, "scale": scale, **look})
        (o / "Contents.json").write_text(json.dumps({"images": images, "info": {"version": 1, "author": "xcode"}}))
        print(id)
    shutil.rmtree(tmp)


def svg(plate, front, round=230):
    """the whole icon in one piece"""
    s = pink_kitty() if front == "kitty_pink" else kitty
    for a, b in zip(PINK, plate):
        s = s.replace(f'<stop offset="0" stop-color="{a}"/>\n      <stop offset="0.55"', f'<stop offset="0" stop-color="{b}"/>\n      <stop offset="0.55"', 1)
        s = s.replace(f'offset="0.55" stop-color="{a}"', f'offset="0.55" stop-color="{b}"').replace(f'offset="1" stop-color="{a}"', f'offset="1" stop-color="{b}"')
    if black(plate):
        s = s.replace('stop-opacity="0.35"', 'stop-opacity="0"')
    at = s.index("</defs>") + len("</defs>")
    return s[:at] + f'\n  <rect width="1024" height="1024" rx="{round}" fill="url(#bg)"/>\n  <rect width="1024" height="1024" rx="{round}" fill="url(#shine)"/>' + s[at:]


def main():
    a = sys.argv[1:]
    if a == ["android"]:
        android()
    elif a == ["qml"]:
        (root / "qml/assets/kitty/icon.svg").write_text(kitty)
        (root / "qml/assets/kitty/icon-pink.svg").write_text(pink_kitty())
    elif len(a) == 2 and a[0] == "ios":
        ios(Path(a[1]))
    elif len(a) == 2 and a[0] == "svg":
        d = Path(a[1])
        d.mkdir(parents=True, exist_ok=True)
        for id, day, night, front in icons():
            (d / f"{id}.svg").write_text(svg(day, front))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
