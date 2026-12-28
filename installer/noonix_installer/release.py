"""the newest noonix tv from github, checked against the release's own checksums"""
import hashlib, os, re, urllib.error
from .base import Fail, home, http, load, save

LATEST = "https://github.com/dzeliks/noonix-tv/releases/latest/download/"
KINDS = {"samsung": r"Noonix-TV-(\d[\d.]*)-tizen[\w-]*\.wgt", "lg": r"Noonix-TV-(\d[\d.]*)-webos[\w-]*\.ipk"}
_sums = {}


def find(brand):
    """(version, file name, sha256)"""
    if not _sums:
        try:
            text = http(LATEST + "SHA256SUMS", limit=1 << 20).decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            raise Fail("no_release", why="HTTP %d" % e.code)
        _sums.update((n.lstrip("*"), h) for h, n in re.findall(r"^([0-9a-f]{64})\s+(\S+)$", text, re.M))
    for n, h in _sums.items():
        m = re.fullmatch(KINDS[brand], n)
        if m:
            return m.group(1), n, h
    raise Fail("no_release", why=brand)


def fetch(brand, progress=None):
    """(version, bytes)"""
    ver, name, digest = find(brand)
    data = load("cache/" + name, True)
    if data is None or hashlib.sha256(data).hexdigest() != digest:
        try:
            data = http(LATEST + name, timeout=60, progress=progress)
        except urllib.error.HTTPError as e:
            raise Fail("no_release", why="HTTP %d" % e.code)
        if hashlib.sha256(data).hexdigest() != digest:
            raise Fail("bad_download")
        for old in os.listdir(os.path.join(home(), "cache")) if os.path.isdir(os.path.join(home(), "cache")) else []:
            os.remove(os.path.join(home(), "cache", old))
        save("cache/" + name, data)
    return ver, data
