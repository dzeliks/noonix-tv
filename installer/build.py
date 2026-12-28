#!/usr/bin/env python3
"""packs the installer. one engine in every package, only the python around it differs.
  build.py pyz        noonix-tv-installer.pyz, for terminals, termux and a-shell (needs python 3.8+ there)
  build.py linux      Noonix-TV-Installer-linux-<x64|arm64>.AppImage (either arch, on linux)
  build.py windows    Noonix-TV-Installer-windows.exe (needs makensis)
  build.py macos      Noonix-TV-Installer-macos.zip, both kinds of mac (on a mac)
names must not end like the app's own files: the app updates itself to the first asset with its ending"""
import hashlib, io, os, pathlib, shutil, subprocess, sys, tarfile, urllib.request, zipfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT, OUT = HERE.parent, HERE / "dist"
CACHE = pathlib.Path(os.environ.get("NOONIX_CACHE") or pathlib.Path.home() / ".cache" / "noonix-tv-installer")
VERSION = (HERE / "noonix_installer/__init__.py").read_text().split('VERSION = "')[1].split('"')[0]
PY, PBS = "3.13.18", "20261215"
WINPY = "3.14.11"  # python.org stops making windows files for a version after two years
TOOL = "1.9.1"
SUMS = HERE / "build-sums.txt"
# parts of python the installer never touches
DROP = ("test", "idlelib", "tkinter", "turtledemo", "ensurepip", "lib2to3", "pydoc_data", "site-packages", "unittest", "sqlite3", "curses", "venv", "dbm", "turtle.py", "pydoc.py", "_pyrepl")


def get(url, name=None):
    """a download, checked against build-sums.txt"""
    name = name or url.rsplit("/", 1)[1]
    path = CACHE / name
    want = dict(reversed(x.split()) for x in SUMS.read_text().splitlines() if x) if SUMS.exists() else {}
    if not path.exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        print("downloading", name)
        with urllib.request.urlopen(url, timeout=120) as r:
            path.with_suffix(".part").write_bytes(r.read())
        path.with_suffix(".part").rename(path)
    got = hashlib.sha256(path.read_bytes()).hexdigest()
    if "--pin" in sys.argv:
        want[name] = got
        SUMS.write_text("".join("%s  %s\n" % (h, n) for n, h in sorted(want.items())))
    if want.get(name) != got:
        path.unlink()
        sys.exit("%s: checksum %s isn't the one in build-sums.txt" % (name, got))
    return path


def done(path):
    (OUT / (path.name + ".sha256")).write_text("%s  %s\n" % (hashlib.sha256(path.read_bytes()).hexdigest(), path.name))
    print("%s  %.1f MB" % (path, path.stat().st_size / 1e6))


def pyz():
    OUT.mkdir(exist_ok=True)
    b = io.BytesIO()
    with zipfile.ZipFile(b, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        def add(name, data):
            e = zipfile.ZipInfo(name, (2020, 1, 1, 0, 0, 0))
            e.compress_type, e.external_attr = zipfile.ZIP_DEFLATED, 0o644 << 16
            z.writestr(e, data)
        add("__main__.py", "import sys\nfrom noonix_installer.__main__ import main\nsys.exit(main())\n")
        for f in sorted((HERE / "noonix_installer").rglob("*")):
            if f.is_file() and "__pycache__" not in f.parts:
                add(f.relative_to(HERE).as_posix(), f.read_bytes())
        add("LICENSE", (ROOT / "LICENSE").read_bytes())
    path = OUT / "noonix-tv-installer.pyz"
    path.write_bytes(b"#!/usr/bin/env python3\n" + b.getvalue())
    path.chmod(0o755)
    done(path)
    return path


def python(triple, to):
    """a portable python without the parts nobody needs"""
    name = "cpython-%s+%s-%s-install_only_stripped.tar.gz" % (PY, PBS, triple)
    src = get("https://github.com/astral-sh/python-build-standalone/releases/download/%s/%s" % (PBS, name.replace("+", "%2B")), name)
    with tarfile.open(src) as t:
        t.extractall(to.parent, **({"filter": "tar"} if hasattr(tarfile, "tar_filter") else {}))
    (to.parent / "python").rename(to)
    lib = to / "lib/python3.13"
    for x in DROP:
        p = lib / x
        shutil.rmtree(p) if p.is_dir() else p.unlink(missing_ok=True)
    for p in list(lib.glob("config-*")) + [to / "include", to / "share"] + list((to / "lib").glob("tcl*")) + list((to / "lib").glob("tk*")) + list((to / "lib").glob("itcl*")) + list((to / "lib").glob("thread*")) + list((to / "lib").glob("pkgconfig")):
        shutil.rmtree(p, ignore_errors=True)
    for p in list((to / "lib").glob("libtcl*")) + list((to / "lib").glob("libtk*")) + list((lib / "lib-dynload").glob("_t[ek]*")) + list((lib / "lib-dynload").glob("_sqlite3*")) + list((lib / "lib-dynload").glob("*test*")):
        p.unlink()
    for p in (to / "bin").iterdir():
        if p.name != "python3.13":
            p.unlink()


def linux():
    app, tmp = pyz(), CACHE / "work-linux"
    host = {"x86_64": "x86_64", "aarch64": "aarch64"}[os.uname().machine]
    tool = get("https://github.com/AppImage/appimagetool/releases/download/%s/appimagetool-%s.AppImage" % (TOOL, host))
    tool.chmod(0o755)
    for arch, short in (("x86_64", "x64"), ("aarch64", "arm64")):
        shutil.rmtree(tmp, ignore_errors=True)
        d = tmp / "AppDir"
        d.mkdir(parents=True)
        python(arch + "-unknown-linux-gnu", d / "python")
        shutil.copy(app, d / "installer.pyz")
        shutil.copy(HERE / "noonix_installer/page/icon.png", d / "noonix-tv-installer.png")
        (d / "AppRun").write_text('#!/bin/sh\nd="$(dirname "$(readlink -f "$0")")"\nexec "$d/python/bin/python3.13" -I -B "$d/installer.pyz" "$@"\n')
        (d / "AppRun").chmod(0o755)
        (d / "noonix-tv-installer.desktop").write_text("[Desktop Entry]\nType=Application\nName=Noonix TV Installer\nComment=Puts Noonix TV on your LG or Samsung TV\nExec=AppRun\nIcon=noonix-tv-installer\nCategories=Utility;\nX-AppImage-Version=%s\n" % VERSION)
        out = OUT / ("Noonix-TV-Installer-linux-%s.AppImage" % short)
        runtime = get("https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-" + arch)
        subprocess.run([tool, "--comp", "zstd", "--no-appstream", "--runtime-file", runtime, d, out], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=dict(os.environ, ARCH=arch, APPIMAGE_EXTRACT_AND_RUN="1"))
        done(out)
    shutil.rmtree(tmp)


def windows():
    app, d = pyz(), CACHE / "work-windows"
    shutil.rmtree(d, ignore_errors=True)
    (d / "app/python").mkdir(parents=True)
    with zipfile.ZipFile(get("https://www.python.org/ftp/python/%s/python-%s-embed-amd64.zip" % (WINPY, WINPY))) as z:
        z.extractall(d / "app/python")
    shutil.copy(app, d / "app/installer.pyz")
    ico(HERE / "noonix_installer/page/icon.png", d / "icon.ico")
    out = OUT / "Noonix-TV-Installer-windows.exe"
    subprocess.run(["makensis", "-V2", "-NOCD", "-DVERSION=" + VERSION, "-DSRC=" + str(d), "-DOUT=" + str(out), str(HERE / "windows.nsi")], check=True)
    done(out)
    shutil.rmtree(d)


def ico(png, to):
    """windows takes a png inside an .ico as it is"""
    b = png.read_bytes()
    w, h = b[19], b[23]
    to.write_bytes(b"\0\0\1\0\1\0" + bytes([w, h, 0, 0, 1, 0, 32, 0]) + len(b).to_bytes(4, "little") + (22).to_bytes(4, "little") + b)


def macos():
    app, d = pyz(), CACHE / "work-macos"
    shutil.rmtree(d, ignore_errors=True)
    c = d / "Noonix TV Installer.app/Contents"
    (c / "MacOS").mkdir(parents=True)
    res = c / "Resources"
    res.mkdir()
    for arch in ("aarch64", "x86_64"):
        python(arch + "-apple-darwin", res / ("python-" + arch.replace("aarch64", "arm64")))
    shutil.copy(app, res / "installer.pyz")
    (c / "Info.plist").write_text((HERE / "macos/Info.plist").read_text().replace("@VERSION@", VERSION))
    parts = []
    for arch in ("arm64", "x86_64"):
        parts.append(d / arch)
        subprocess.run(["xcrun", "swiftc", "-O", "-target", arch + "-apple-macos12", HERE / "macos/main.swift", "-o", parts[-1]], check=True)
    subprocess.run(["lipo", "-create", *parts, "-output", c / "MacOS/installer"], check=True)
    icons = d / "icon.iconset"
    icons.mkdir()
    for s in (16, 32, 128, 256, 512):
        for k, n in ((1, ""), (2, "@2x")):
            subprocess.run(["sips", "-z", str(s * k), str(s * k), ROOT / "tv/static/icons/icon-512.png", "--out", icons / ("icon_%dx%d%s.png" % (s, s, n))], check=True, stdout=subprocess.DEVNULL)
    subprocess.run(["iconutil", "-c", "icns", icons, "-o", res / "icon.icns"], check=True)
    bundle = c.parent
    subprocess.run(["codesign", "--force", "--deep", "--sign", "-", bundle], check=True)
    out = OUT / "Noonix-TV-Installer-macos.zip"
    out.unlink(missing_ok=True)
    subprocess.run(["ditto", "-c", "-k", "--keepParent", bundle, out], check=True)
    done(out)


if __name__ == "__main__":
    what = [a for a in sys.argv[1:] if a in ("pyz", "linux", "windows", "macos")]
    if not what:
        sys.exit(__doc__)
    for w in what:
        globals()[w]()
